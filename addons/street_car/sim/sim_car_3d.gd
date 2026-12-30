class_name SimCar3D
extends RigidBody3D
## Drop-in simulation car: sprung wheels, slipping tyres, engine, clutch, gearbox and
## limited-slip differential. The front faces -Z and the origin is on the ground.
## It takes the same inputs as StreetCar3D and works with the same effects and camera.

## Sent when the body hits something, with the change in speed in m/s.
signal bumped(impact_speed: float, collider: Object)
signal gear_changed(gear: int)

## Easy adds stability control. Simulation turns every aid off and gives you the gears.
enum Aids { EASY, NORMAL, SIMULATION }

const RPM := 60.0 / TAU
const AIR_DENSITY := 1.2
## The tyres need shorter steps than the physics tick. This many are taken per tick.
const STEPS := 8
const MIN_BUMP_SPEED := 1.0

@export var tuning: SimCarTuning
## On: the car reads the car_* input actions. Off: your code sets the *_input values.
@export var player_controlled := true
## Weather. 1 is dry, 0.8 is wet and 0.62 is snow.
@export_range(0.1, 1.5) var grip_scale := 1.0

@export_group("Driving aids")
## On: gears change themselves, and the brake reverses once the car has stopped.
@export var automatic := true
@export var anti_lock_brakes := true
@export var traction_control := true
## Brakes single wheels to stop a slide before it becomes a spin.
@export var stability_control := false
## Eases the steering lock at speed and steers into slides. Turn it off for a wheel.
@export var steering_help := true

@export_group("Wheels")
## Front left, front right, rear left, rear right. Their places in the scene set the
## wheelbase and track.
@export var wheels: Array[Node3D]

## -1 is full left and 1 is full right.
var steer_input := 0.0
var throttle_input := 0.0
var brake_input := 0.0
var handbrake_input := false
## Extra engine pull. The Nitrous node sets it. 1 is none.
var power_boost := 1.0
## 1 is healthy. CrashDamage lowers it.
var engine_health := 1.0

## 0 is neutral and -1 is reverse.
var gear := 1
var engine_rpm := 850.0
var surface := StreetCarTuning.Surface.ROAD
## Same as linear_velocity. The camera and effects read it from either car.
var velocity: Vector3:
	get: return linear_velocity
## Forward speed in m/s, negative in reverse.
var speed: float:
	get: return -linear_velocity.dot(global_basis.z)
## Sideways slide in m/s.
var slip: float:
	get: return absf(linear_velocity.dot(global_basis.x))
## How hard the worst tyre is skidding, 0 to 1.
var skid: float:
	get:
		var worst := 0.0
		for wheel in corners:
			worst = maxf(worst, _skid_of(wheel))
		return worst
## Speed at which the camera reaches its widest view.
var top_speed := 50.0
## Live state of each wheel, for telemetry: load, slip, compression, spin_speed.
var corners: Array[SimWheel] = []
## Where the last bump landed, in the car's space.
var bump_point := Vector3.ZERO

var _steer := 0.0
var _engine_speed := 90.0
var _shift_left := 0.0
var _shift_wait := 0.0
var _bump_wait := 0.0
var _last_velocity := Vector3.ZERO
var _wheelbase := 2.7
# Share of the drive torque that goes to each wheel.
var _shares := PackedFloat32Array()
var _ray := PhysicsRayQueryParameters3D.new()


func _ready() -> void:
	if tuning == null:
		tuning = SimCarTuning.new()
	StreetCar3D.add_missing_actions()
	custom_integrator = true
	can_sleep = false
	contact_monitor = true
	max_contacts_reported = 4
	_ray.exclude = [get_rid()]
	use_tuning(tuning)


func _physics_process(_delta: float) -> void:
	if not player_controlled:
		return
	steer_input = Input.get_axis(&"car_left", &"car_right")
	throttle_input = Input.get_action_strength(&"car_throttle")
	brake_input = Input.get_action_strength(&"car_brake")
	handbrake_input = Input.is_action_pressed(&"car_handbrake")
	if not automatic:
		if Input.is_action_just_pressed(&"car_shift_up"):
			shift(1)
		if Input.is_action_just_pressed(&"car_shift_down"):
			shift(-1)


func is_on_floor() -> bool:
	return corners.any(func(wheel: SimWheel) -> bool: return wheel.grounded)


## Turns this into another car. Call it again after changing numbers on the same tuning.
func use_tuning(to: SimCarTuning) -> void:
	tuning = to
	mass = tuning.mass
	inertia = tuning.inertia
	gear = clampi(gear, -1, tuning.gear_ratios.size())
	_engine_speed = tuning.idle_rpm / RPM
	_build_corners()


## Sets all the driving aids at once.
func use_aids(level: Aids) -> void:
	automatic = level != Aids.SIMULATION
	anti_lock_brakes = level != Aids.SIMULATION
	traction_control = level != Aids.SIMULATION
	steering_help = level != Aids.SIMULATION
	stability_control = level == Aids.EASY


## Skid level of one wheel node, 0 to 1.
func wheel_skid(node: Node3D) -> float:
	for wheel in corners:
		if wheel.node == node:
			return _skid_of(wheel)
	return 0.0


## Changes gear by the given number of steps. Reverse needs the car to be nearly stopped.
func shift(steps: int) -> void:
	_set_gear(clampi(gear + steps, -1, tuning.gear_ratios.size()))


## Puts the car at a new place, stopped. Only the yaw of the transform is used.
func reset_to(where: Transform3D) -> void:
	global_transform = Transform3D(Basis(Vector3.UP, where.basis.get_euler().y), where.origin)
	linear_velocity = Vector3.ZERO
	_last_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_steer = 0.0
	_engine_speed = tuning.idle_rpm / RPM
	gear = 1
	for wheel in corners:
		wheel.spin_speed = 0.0
	reset_physics_interpolation()


func _build_corners() -> void:
	var front_z := (wheels[0].position.z + wheels[1].position.z) / 2.0
	var rear_z := (wheels[2].position.z + wheels[3].position.z) / 2.0
	_wheelbase = rear_z - front_z
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, tuning.mass_height,
			lerpf(rear_z, front_z, tuning.front_weight))
	var weight := tuning.mass * float(ProjectSettings.get_setting("physics/3d/default_gravity"))
	corners.clear()
	_shares.clear()
	for i in 4:
		var wheel := SimWheel.new()
		wheel.tuning = tuning
		wheel.node = wheels[i]
		wheel.is_front = i < 2
		wheel.rest = Vector3(wheels[i].position.x, tuning.wheel_radius, wheels[i].position.z)
		var share := tuning.front_weight if wheel.is_front else 1.0 - tuning.front_weight
		wheel.static_load = weight * share / 2.0
		wheel.spring = tuning.front_spring if wheel.is_front else tuning.rear_spring
		wheel.grip = tuning.front_grip if wheel.is_front else tuning.rear_grip
		corners.append(wheel)
		var drive := tuning.front_drive if wheel.is_front else 1.0 - tuning.front_drive
		_shares.append(drive / 2.0)


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	var delta := state.step
	var body := state.transform
	var mass_center := body * center_of_mass
	_report_bumps(state)

	var forward_speed := -state.linear_velocity.dot(body.basis.z)
	var throttle := clampf(throttle_input, 0.0, 1.0)
	var brake := clampf(brake_input, 0.0, 1.0)
	if automatic:
		_choose_gear(delta, forward_speed, throttle, brake)
		if gear < 0:
			var pedal := throttle
			throttle = brake
			brake = pedal
		# Hold the car still when no pedal is pressed.
		if throttle <= 0.0 and absf(forward_speed) < 0.6:
			brake = 1.0
	_shift_left = maxf(0.0, _shift_left - delta)
	_update_steering(delta, state, mass_center)

	_ray.collision_mask = collision_mask
	for wheel in corners:
		wheel.find_ground(state.get_space_state(), _ray, body, mass_center, grip_scale)
		var share := tuning.front_brake_share if wheel.is_front else 1.0 - tuning.front_brake_share
		var torque := brake * tuning.brake_torque * share / 2.0
		if handbrake_input and not wheel.is_front:
			torque += tuning.handbrake_torque
		wheel.set_brake(torque)
		if wheel.grounded:
			surface = wheel.surface
	if stability_control and forward_speed > 6.0:
		throttle *= _catch_slide(state, forward_speed)

	_simulate(state, throttle, brake)
	engine_rpm = _engine_speed * RPM
	_move_wheels(delta)


# Brakes the outside front wheel, which pulls the nose back towards the direction of travel.
# Returns how much of the throttle to keep.
func _catch_slide(state: PhysicsDirectBodyState3D, forward_speed: float) -> float:
	var slide := atan2(state.linear_velocity.dot(state.transform.basis.x), forward_speed)
	var excess := absf(slide) - 0.06
	if excess <= 0.0:
		return 1.0
	var outside := corners[1] if slide > 0.0 else corners[0]
	outside.set_brake(minf(excess * 12.0, 1.0) * tuning.brake_torque * 0.4)
	return clampf(1.0 - excess * 10.0, 0.0, 1.0)


func _simulate(state: PhysicsDirectBodyState3D, throttle: float, brake: float) -> void:
	var step := state.step / STEPS
	var basis_now := state.transform.basis
	var linear := state.linear_velocity
	var angular := state.angular_velocity
	var use_abs := anti_lock_brakes and brake > 0.0 and not handbrake_input
	var torques := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
	for i in STEPS:
		_drive_wheels(step, throttle, torques)
		var force := state.total_gravity * tuning.mass
		var moment := Vector3.ZERO
		var air := 0.5 * AIR_DENSITY * linear.length()
		force -= linear * air * tuning.drag_area
		force -= basis_now.y * air * linear.length() * tuning.downforce_area
		# Read all four first, so left and right see the same moment.
		var heights := [corners[1].compression, corners[0].compression,
				corners[3].compression, corners[2].compression]
		for k in 4:
			var wheel := corners[k]
			var bar := tuning.front_anti_roll if wheel.is_front else tuning.rear_anti_roll
			var push := wheel.step(step, linear, angular, heights[k], bar, torques[k], use_abs)
			force += push
			moment += wheel.arm().cross(push)
		linear += force / tuning.mass * step
		# Turn in the car's own axes, where the inertia is three plain numbers.
		var turn := angular * basis_now
		var push_turn := moment * basis_now - turn.cross(tuning.inertia * turn)
		turn += push_turn / tuning.inertia * step
		angular = basis_now * turn
	state.linear_velocity = linear
	_last_velocity = linear
	state.angular_velocity = angular


# Engine, clutch, gearbox and differentials. Fills in the drive torque for each wheel.
func _drive_wheels(step: float, throttle: float, torques: PackedFloat32Array) -> void:
	var rpm := _engine_speed * RPM
	var ratio := tuning.total_ratio(gear)
	var shaft_speed := 0.0
	var wheel_response := 0.0
	var spinning := 0.0
	for k in 4:
		shaft_speed += corners[k].spin_speed * _shares[k] * ratio
		wheel_response += _shares[k] * _shares[k] / tuning.wheel_inertia
		if _shares[k] > 0.0:
			spinning = maxf(spinning, corners[k].slip_forward * signf(ratio))

	if _shift_left > 0.0:
		throttle = 0.0
	if traction_control and gear != 0:
		throttle *= clampf(2.2 - spinning * 1.2, 0.0, 1.0)
	var engine_torque := tuning.torque_at(rpm) * throttle * power_boost * engine_health
	if rpm > tuning.redline_rpm:
		engine_torque = 0.0
	engine_torque -= tuning.engine_drag * rpm / tuning.redline_rpm * (1.0 - throttle)
	if rpm < tuning.idle_rpm:
		engine_torque += (tuning.idle_rpm - rpm) * 0.6

	# The clutch slips while pulling away, so the engine never stalls.
	var clutch := 0.0
	if gear != 0 and _shift_left <= 0.0:
		var biting := tuning.idle_rpm * 1.1
		clutch = 1.0
		if shaft_speed * RPM < tuning.idle_rpm * 2.0:
			clutch = clampf((rpm - biting) / (tuning.idle_rpm * 2.0), 0.0, 1.0)
	var response := 1.0 / tuning.engine_inertia + ratio * ratio * wheel_response
	var clutch_torque := (_engine_speed - shaft_speed) / (response * step) * 0.5
	var clutch_limit := tuning.clutch_torque * clutch
	clutch_torque = clampf(clutch_torque, -clutch_limit, clutch_limit)
	_engine_speed = maxf(0.0,
			_engine_speed + (engine_torque - clutch_torque) / tuning.engine_inertia * step)

	var axle_torque := clutch_torque * ratio
	for k in [0, 2]:
		var torque: float = axle_torque * _shares[k]
		var bias := 0.0
		if _shares[k] > 0.0 and tuning.diff_lock > 0.0:
			var apart := corners[k].spin_speed - corners[k + 1].spin_speed
			var limit := tuning.diff_lock * (60.0 + absf(torque) * 2.0)
			bias = clampf(apart * tuning.wheel_inertia / step * 0.25, -limit, limit)
		torques[k] = torque - bias
		torques[k + 1] = torque + bias


func _choose_gear(delta: float, forward_speed: float, throttle: float, brake: float) -> void:
	_shift_wait = maxf(0.0, _shift_wait - delta)
	if absf(forward_speed) < 1.0:
		if brake > 0.0 and throttle <= 0.0 and gear >= 0:
			# Only a stopped car goes into reverse.
			if forward_speed < 0.3:
				_set_gear(-1)
		elif throttle > 0.0 and gear <= 0:
			_set_gear(1)
	if gear < 1 or _shift_wait > 0.0 or _shift_left > 0.0 or not is_on_floor():
		return
	# Judge by road speed, so wheelspin does not trigger a change.
	var wheel_rpm := absf(forward_speed) / tuning.wheel_radius * RPM
	var up_at := lerpf(0.42, 0.93, throttle) * tuning.redline_rpm
	var down_at := lerpf(0.2, 0.5, throttle) * tuning.redline_rpm
	var can_rise := gear < tuning.gear_ratios.size() and throttle > 0.0
	if can_rise and wheel_rpm * tuning.total_ratio(gear) > up_at:
		_set_gear(gear + 1)
	elif gear > 1 and wheel_rpm * tuning.total_ratio(gear) < down_at:
		if wheel_rpm * tuning.total_ratio(gear - 1) < up_at * 0.92:
			_set_gear(gear - 1)


func _set_gear(to: int) -> void:
	if to == gear or (to < 0 and speed > 1.5) or (to > 0 and gear <= 0 and speed < -1.5):
		return
	_shift_left = tuning.shift_time if gear != 0 and to != 0 else 0.0
	_shift_wait = 0.6
	gear = to
	gear_changed.emit(gear)


func _update_steering(delta: float, state: PhysicsDirectBodyState3D, mass_center: Vector3) -> void:
	var lock := deg_to_rad(tuning.max_steer_degrees)
	# From here on, left is positive, as it is for the wheels.
	var target := -clampf(steer_input, -1.0, 1.0) * lock
	if steering_help:
		var body := state.transform
		var rear := body * corners[2].rest.lerp(corners[3].rest, 0.5)
		var travel := state.linear_velocity + state.angular_velocity.cross(rear - mass_center)
		var ahead := -travel.dot(body.basis.z)
		if ahead > 4.0:
			var corner := atan(_wheelbase * tuning.front_grip * grip_scale * 9.8 / (ahead * ahead))
			var useful := minf(lock, corner + atan(tuning.peak_slip_angle))
			var slide := atan2(-travel.dot(body.basis.x), ahead)
			target = clampf(target / lock * useful + slide * 0.7, -lock, lock)
	_steer = move_toward(_steer, target, tuning.steer_speed * lock * delta)

	# The inside wheel follows a tighter circle, so it turns further.
	for wheel in corners:
		wheel.angle = wheel.bend
		if wheel.is_front and absf(_steer) > 0.001:
			var radius := _wheelbase / tan(_steer)
			wheel.angle += atan(_wheelbase / (radius + wheel.rest.x))


func _move_wheels(delta: float) -> void:
	for wheel in corners:
		wheel.spin = wrapf(wheel.spin - wheel.spin_speed * delta, -PI, PI)
		var height := minf(wheel.compression - wheel.droop(), tuning.bump_travel + 0.05)
		wheel.node.position = wheel.rest + Vector3.UP * height
		StreetCar3D.turn_wheel(wheel.node, wheel.spin, wheel.angle)


func _skid_of(wheel: SimWheel) -> float:
	if not wheel.grounded:
		return 0.0
	return clampf((wheel.slip - 1.1) / 2.0, 0.0, 1.0) * clampf(wheel.slip_speed / 3.0, 0.0, 1.0)


func _report_bumps(state: PhysicsDirectBodyState3D) -> void:
	_bump_wait = maxf(0.0, _bump_wait - state.step)
	if _bump_wait > 0.0 or state.get_contact_count() == 0:
		return
	# Whatever changed the speed since the last tick was a collision.
	var change := (state.linear_velocity - _last_velocity).length()
	if change > MIN_BUMP_SPEED:
		_bump_wait = 0.15
		# A flat hit touches in several places, so take the middle of them.
		var middle := Vector3.ZERO
		for i in state.get_contact_count():
			middle += state.get_contact_local_position(i) / state.get_contact_count()
		bump_point = state.transform.affine_inverse() * middle
		bumped.emit.call_deferred(change, state.get_contact_collider_object(0))
