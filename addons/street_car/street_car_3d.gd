class_name StreetCar3D
extends CharacterBody3D
## Drop-in arcade car. The front faces -Z and the origin is on the ground.

## Sent when the car hits something, with the closing speed in m/s.
signal bumped(impact_speed: float, collider: Object)

const PAVEMENT_GROUP := &"car_pavement"
const GRASS_GROUP := &"car_grass"
## Lighter touches than this, such as scraping along a wall, do not send bumped.
const MIN_BUMP_SPEED := 1.5
const DEFAULT_KEYS := {
	&"car_left": [KEY_A, KEY_LEFT],
	&"car_right": [KEY_D, KEY_RIGHT],
	&"car_throttle": [KEY_W, KEY_UP],
	&"car_brake": [KEY_S, KEY_DOWN],
	&"car_handbrake": [KEY_SPACE],
	&"car_nitrous": [KEY_SHIFT],
	&"car_shift_up": [KEY_E],
	&"car_shift_down": [KEY_Q],
}

@export var tuning: StreetCarTuning
## On: the car reads the car_* input actions. Off: your code sets the *_input values.
@export var player_controlled := true
## Weather. 1 is dry, 0.8 is wet and 0.62 is snow.
@export_range(0.1, 1.5) var grip_scale := 1.0
## Used to work out how far the car shoves a RigidBody3D.
@export var mass := 1200.0

@export_group("Looks")
## Tilts to match the ground. Collision stays upright.
@export var visual: Node3D
@export var front_wheels: Array[Node3D]
@export var rear_wheels: Array[Node3D]
@export var wheel_radius := 0.353

## -1 is full left and 1 is full right.
var steer_input := 0.0
var throttle_input := 0.0
## Brakes, then reverses once the car has stopped.
var brake_input := 0.0
var handbrake_input := false
## Extra engine pull. The Nitrous node sets it. 1 is none.
var power_boost := 1.0

## Forward speed in m/s, negative in reverse.
var speed: float:
	get: return -velocity.dot(global_basis.z)
## Sideways slide in m/s. Tyre noise and smoke suit values above about 2.
var slip: float:
	get: return absf(velocity.dot(global_basis.x))
## How hard the tyres are skidding, 0 to 1. The effects read this.
var skid: float:
	get:
		if not is_on_floor():
			return 0.0
		var locked := 0.4 if handbrake_input and absf(speed) > 3.0 else 0.0
		return maxf(locked, clampf((slip - 1.6) / 5.0, 0.0, 1.0))
## Speed at which the camera reaches its widest view.
var top_speed: float:
	get: return tuning.top_speed
var surface := StreetCarTuning.Surface.ROAD

var _sim := StreetCarSim.new()
var _wheel_spin := 0.0
var _platform_layers := 0
@onready var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")


func _ready() -> void:
	if tuning == null:
		tuning = StreetCarTuning.new()
	add_missing_actions()
	_platform_layers = platform_floor_layers
	platform_on_leave = CharacterBody3D.PLATFORM_ON_LEAVE_DO_NOTHING


func _physics_process(delta: float) -> void:
	if player_controlled:
		steer_input = Input.get_axis(&"car_left", &"car_right")
		throttle_input = Input.get_action_strength(&"car_throttle")
		brake_input = Input.get_action_strength(&"car_brake")
		handbrake_input = Input.is_action_pressed(&"car_handbrake")

	var ground_normal := _read_ground()
	if is_on_floor():
		_drive(delta)
	velocity.y -= _gravity * delta
	var before := velocity
	move_and_slide()
	_resolve_hits(before)
	_update_visual(delta, ground_normal)


## Puts the car at a new place, stopped. Only the yaw of the transform is used.
func reset_to(where: Transform3D) -> void:
	global_position = where.origin
	global_rotation = Vector3(0.0, where.basis.get_euler().y, 0.0)
	velocity = Vector3.ZERO
	_sim.steer = 0.0
	reset_physics_interpolation()


## Lets the car work before the project has any input set up. Actions that you
## define in Project Settings > Input Map are left alone.
static func add_missing_actions() -> void:
	for action: StringName in DEFAULT_KEYS:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action, 0.12)
		for key: Key in DEFAULT_KEYS[action]:
			var event := InputEventKey.new()
			event.physical_keycode = key
			InputMap.action_add_event(action, event)
		match action:
			&"car_left": _add_axis(action, JOY_AXIS_LEFT_X, -1.0)
			&"car_right": _add_axis(action, JOY_AXIS_LEFT_X, 1.0)
			&"car_throttle": _add_axis(action, JOY_AXIS_TRIGGER_RIGHT, 1.0)
			&"car_brake": _add_axis(action, JOY_AXIS_TRIGGER_LEFT, 1.0)
			&"car_handbrake": _add_button(action, JOY_BUTTON_A)
			&"car_nitrous": _add_button(action, JOY_BUTTON_X)
			&"car_shift_up": _add_button(action, JOY_BUTTON_RIGHT_SHOULDER)
			&"car_shift_down": _add_button(action, JOY_BUTTON_LEFT_SHOULDER)


## Skid level of one wheel, 0 to 1. This car slides as a whole, so all wheels match.
func wheel_skid(_wheel: Node3D) -> float:
	return skid


## Reads a floor body's surface from its groups.
static func surface_of(ground: Object) -> StreetCarTuning.Surface:
	if ground is Node:
		if ground.is_in_group(GRASS_GROUP):
			return StreetCarTuning.Surface.GRASS
		if ground.is_in_group(PAVEMENT_GROUP):
			return StreetCarTuning.Surface.PAVEMENT
	return StreetCarTuning.Surface.ROAD


func _drive(delta: float) -> void:
	_sim.tuning = tuning
	_sim.power_boost = power_boost
	_sim.heading = global_rotation.y + PI / 2.0
	_sim.velocity = Vector2(velocity.x, -velocity.z)
	_sim.step(delta, -clampf(steer_input, -1.0, 1.0), clampf(throttle_input, 0.0, 1.0),
			clampf(brake_input, 0.0, 1.0), handbrake_input, surface, grip_scale)
	global_rotation.y = _sim.heading - PI / 2.0
	velocity.x = _sim.velocity.x
	velocity.z = -_sim.velocity.y


func _read_ground() -> Vector3:
	var from := global_position + Vector3.UP
	var query := PhysicsRayQueryParameters3D.create(
			from, from + Vector3.DOWN * 2.0, collision_mask, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return Vector3.UP
	surface = surface_of(hit.collider)
	return hit.normal


# move_and_slide stops the car dead against a wall. This gives it the bounce,
# the nudge to its heading and the shove to loose objects.
func _resolve_hits(before: Vector3) -> void:
	var flat := Vector3(before.x, 0.0, before.z)
	var restore_speed := false
	platform_floor_layers = _platform_layers
	var shoved: Array[RigidBody3D] = []
	for i in get_slide_collision_count():
		var hit := get_slide_collision(i)
		# One collision can hold the floor and a wall together, so check every contact.
		for contact in hit.get_collision_count():
			var body := hit.get_collider(contact) as RigidBody3D
			var is_loose := body != null and not body.freeze
			# A loose object must not stop the car, whatever part of the car it touches.
			if is_loose:
				restore_speed = true
				# Godot can take a crate under the nose for a moving platform, and a flying
				# one would carry the car up with it.
				platform_floor_layers = 0
				velocity.y = minf(velocity.y, maxf(before.y, 0.0))
			var normal := hit.get_normal(contact)
			if normal.angle_to(Vector3.UP) <= floor_max_angle or normal.y < -0.7:
				continue
			normal = Vector3(normal.x, 0.0, normal.z).normalized()
			var closing := -(flat - hit.get_collider_velocity(contact)).dot(normal)
			if closing <= 0.0 or body in shoved:
				continue
			restore_speed = true
			var point := hit.get_position(contact)
			if is_loose:
				shoved.append(body)
				var impulse := 1.15 * closing * mass * body.mass / (mass + body.mass)
				flat += normal * impulse / mass
				body.apply_impulse(-normal * impulse, point - body.global_position)
			else:
				flat += normal * closing * 1.25
			var along := clampf((point - global_position).dot(-global_basis.z), -1.25, 1.25)
			var twist := -normal.dot(global_basis.x) * along * closing * 0.012
			rotation.y += clampf(twist, -0.12, 0.12)
			if closing > MIN_BUMP_SPEED:
				bumped.emit(closing, hit.get_collider(contact))
	if restore_speed:
		velocity.x = flat.x
		velocity.z = flat.z


func _update_visual(delta: float, ground_normal: Vector3) -> void:
	if visual:
		var up := (global_basis.inverse() * ground_normal).normalized()
		var tilt := Basis(Quaternion(Vector3.UP, up))
		visual.basis = visual.basis.orthonormalized().slerp(tilt, 1.0 - exp(-12.0 * delta))
	_wheel_spin = wrapf(_wheel_spin - speed / wheel_radius * delta, -PI, PI)
	for wheel in front_wheels:
		turn_wheel(wheel, _wheel_spin, _sim.steer * 0.5)
	for wheel in rear_wheels:
		turn_wheel(wheel, _wheel_spin, 0.0)


## Steers a wheel node and rolls its child called Spin, so the brake caliper stays put.
## A wheel without that child rolls as a whole.
static func turn_wheel(wheel: Node3D, roll: float, steer: float) -> void:
	var rolling := wheel.get_node_or_null(^"Spin") as Node3D
	if rolling:
		wheel.rotation = Vector3(0.0, steer, 0.0)
		rolling.rotation = Vector3(roll, 0.0, 0.0)
	else:
		wheel.rotation = Vector3(roll, steer, 0.0)


static func _add_axis(action: StringName, axis: JoyAxis, direction: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = axis
	event.axis_value = direction
	InputMap.action_add_event(action, event)


static func _add_button(action: StringName, index: JoyButton) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = index
	InputMap.action_add_event(action, event)
