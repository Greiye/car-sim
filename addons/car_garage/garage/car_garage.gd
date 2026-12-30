class_name CarGarage
extends Node3D
## A place to look inside a car and work on it. Put it in a level and drive a car onto it,
## or call open(car). The origin is on the floor and the car parks facing -Z.

signal opened(car: SimCar3D)
signal closed(car: SimCar3D)
## A car has stopped on the garage and can be worked on, or has left it (null).
signal car_waiting(car: SimCar3D)
signal part_selected(id: StringName)
## The car could not leave, because these parts are missing.
signal cannot_leave(missing: Array[StringName])

const SPIN := 0.006

## Opens the garage when a car has stopped on it.
@export var enter_action := &"car_garage"
@export var lift_height := 1.35
## Seconds to turn one bolt.
@export var bolt_time := 0.28
## In X-ray, everything further from the car than this is darkened. Keep it inside your walls.
@export var view_radius := 5.6
## The money shown in the panel. Set it from your own player module, or leave it empty.
var money_text := Callable()

var car: SimCar3D
var condition: CarCondition
var xray: CarXray
var rig: CarPartsRig
var selected := &"":
	set = select
var lifted := false
var engine_running := false
var hood_open := false

var _waiting: SimCar3D
var _camera: Camera3D
var _backdrop: MeshInstance3D
var _camera_before: Camera3D
var _was_player := false
var _height := 0.0
# Parts still to be worked on, in order: [id, true to fit].
var _jobs: Array = []
var _bolts_done := 0.0
var _sliding := false
var _holding := false
var _yaw := 0.7
var _pitch := 0.32
var _distance := 5.4
var _look := Vector3.ZERO
var _look_goal := Vector3.ZERO
var _shapes: Dictionary[Mesh, CarRayMesh] = {}

@onready var _bay: Area3D = $Bay
@onready var _lift: Node3D = $Lift
@onready var _posts: Node3D = $Posts
@onready var _panel: CarGaragePanel = $Panel


func _ready() -> void:
	add_to_group(&"car_garage")
	if not InputMap.has_action(enter_action):
		InputMap.add_action(enter_action)
		var key := InputEventKey.new()
		key.physical_keycode = KEY_G
		InputMap.action_add_event(enter_action, key)
	_camera = Camera3D.new()
	_camera.top_level = true
	_camera.fov = 50.0
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(0.5, 0.5, 0.0)
	lamp.light_energy = 0.7
	lamp.omni_range = 7.0
	lamp.light_specular = 0.3
	_camera.add_child(lamp)
	_camera.hide()
	_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_camera)
	_backdrop = MeshInstance3D.new()
	var tub := CylinderMesh.new()
	tub.top_radius = view_radius
	tub.bottom_radius = view_radius
	tub.height = 4.2
	_backdrop.mesh = tub
	_backdrop.position.y = tub.height / 2.0 + 0.006
	var dim := ShaderMaterial.new()
	dim.shader = preload("../xray/xray_backdrop.gdshader")
	dim.render_priority = -10
	_backdrop.material_override = dim
	_backdrop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_backdrop.hide()
	add_child(_backdrop)
	_panel.garage = self
	_panel.hide()


func is_open() -> bool:
	return car != null


## Parks a car here and starts work on it.
func open(which: SimCar3D) -> void:
	if car or which == null:
		return
	car = which
	_waiting = null
	_was_player = car.player_controlled
	car.player_controlled = false
	car.steer_input = 0.0
	car.throttle_input = 0.0
	car.brake_input = 0.0
	car.reset_to(global_transform)
	car.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	car.freeze = true
	xray = CarXray.of(car)
	if xray == null:
		xray = CarXray.new()
		xray.name = "Xray"
		car.add_child(xray)
	condition = xray.condition
	rig = xray.rig
	xray.show_missing = true
	_set_sound(false)
	_camera_before = get_viewport().get_camera_3d()
	_camera.make_current()
	_camera.show()
	_look = _car_middle()
	_look_goal = _look
	_place_camera(1.0)
	condition.part_changed.connect(_on_part_changed)
	xray.mode_changed.connect(_on_view_changed)
	_on_view_changed(xray.mode)
	_panel.show()
	_panel.refresh()
	opened.emit(car)


## Lowers the car and hands it back. Returns false if it has no wheels to stand on.
func close() -> bool:
	if car == null:
		return true
	var missing := condition.why_no_roll()
	if not missing.is_empty():
		cannot_leave.emit(missing)
		_panel.say("Fit these before you leave: " + ", ".join(names_of(missing)))
		return false
	stop_work()
	select(&"")
	xray.hovered = &""
	xray.show_missing = false
	condition.part_changed.disconnect(_on_part_changed)
	xray.mode_changed.disconnect(_on_view_changed)
	_backdrop.hide()
	_posts.show()
	_set_sound(true)
	engine_running = false
	hood_open = false
	_swing_hood(0.0)
	rig.show_rpm = 0.0
	lifted = false
	_height = 0.0
	_lift.position.y = 0.0
	car.reset_to(global_transform)
	car.freeze = false
	car.player_controlled = _was_player
	if is_instance_valid(_camera_before):
		_camera_before.make_current()
		if _camera_before is StreetCarCamera:
			_camera_before.snap()
	_panel.hide()
	_camera.hide()
	var done := car
	car = null
	closed.emit(done)
	return true


func names_of(ids: Array[StringName]) -> PackedStringArray:
	var names := PackedStringArray()
	for id in ids:
		names.append(condition.catalog[id].label)
	return names


#region Working

func select(id: StringName) -> void:
	if id == selected or car == null:
		return
	if not _jobs.is_empty() and _holding:
		stop_work()
	selected = id
	xray.selected = id
	_look_goal = _car_middle() if id == &"" else rig.middle_of(id)
	if id != &"":
		_distance = minf(_distance, 2.6)
	_panel.refresh()
	_panel.reveal(id)
	part_selected.emit(id)


## Takes a part off, along with anything in the way.
func remove_part(id: StringName) -> void:
	stop_work()
	for each in condition.removal_plan(id):
		_jobs.append([each, false])
	_panel.refresh()


func fit_part(id: StringName) -> void:
	stop_work()
	var blocked := condition.blocks_fitting(id)
	var needed := condition.missing_mounts(id)
	if not blocked.is_empty():
		_panel.say("Take off first: " + ", ".join(names_of(blocked)))
	elif not needed.is_empty():
		_panel.say("Fit first: " + ", ".join(names_of(needed)))
	else:
		_jobs.append([id, true])
	_panel.refresh()


## Puts every missing part back on, in a working order.
func fit_everything() -> void:
	stop_work()
	var trial := CarCondition.new()
	trial.catalog = condition.catalog
	trial.from_dict(condition.to_dict())
	while true:
		var id := trial.next_to_fit()
		if id == &"" or not trial.fit(id):
			break
		_jobs.append([id, true])
	trial.free()
	_panel.refresh()


## Drops the work in hand. Half-turned bolts go back to where they were.
func stop_work() -> void:
	if _sliding:
		return
	if not _jobs.is_empty():
		_show_bolts(_jobs[0][0], 0.0 if condition.is_fitted(_jobs[0][0]) else 1.0)
	_jobs.clear()
	xray.handling = &""
	_bolts_done = 0.0
	if _panel.visible:
		_panel.refresh()


func is_working() -> bool:
	return not _jobs.is_empty()


## The part being worked on, whether it is going on, and how far along it is.
func work_status() -> Dictionary:
	if _jobs.is_empty():
		return {}
	return {"id": _jobs[0][0], "fitting": _jobs[0][1], "left": _jobs.size(),
			"share": _bolts_done / maxf(1.0, rig.bolts[_jobs[0][0]].size())}


func repair_part(id: StringName) -> void:
	if not condition.repair(id):
		_panel.say("Not enough money." if condition.can_repair(id) else "Past repair. Fit a new one.")
	_panel.refresh()


func replace_part(id: StringName) -> void:
	if not condition.replace(id):
		_panel.say("Not enough money.")
	_panel.refresh()


func toggle_lift() -> void:
	lifted = not lifted
	_panel.refresh()


## Runs the parked engine, so you can watch it turn.
func toggle_engine() -> void:
	var stopped_by := condition.why_no_start()
	if not engine_running and not stopped_by.is_empty():
		_panel.say("The engine will not start. Check: " + ", ".join(names_of(stopped_by)))
		return
	engine_running = not engine_running
	rig.show_rpm = 850.0 if engine_running else 0.0
	_set_sound(engine_running)
	_panel.refresh()


## Swings the hood up or down, if the car's model has a node named BodyHood.
func toggle_hood() -> void:
	hood_open = not hood_open
	var tween := create_tween().set_trans(Tween.TRANS_CUBIC)
	tween.tween_method(_swing_hood, 0.0 if hood_open else 1.0, 1.0 if hood_open else 0.0, 0.6)
	_panel.refresh()


func has_hood() -> bool:
	return car.find_child("BodyHood", true, false) != null


func _swing_hood(share: float) -> void:
	var hood := car.find_child("BodyHood", true, false) as MeshInstance3D if car else null
	if hood == null:
		return
	if not hood.has_meta(&"home"):
		hood.set_meta(&"home", hood.transform)
	var home: Transform3D = hood.get_meta(&"home")
	# The hinge is at the node's origin. Lift whichever end is away from it.
	var way := -signf(hood.get_aabb().get_center().z)
	var hinge := Transform3D(Basis.IDENTITY, home.origin)
	var turn := hinge * Transform3D(Basis(Vector3.RIGHT, way * share * 1.05)) * hinge.affine_inverse()
	hood.transform = turn * home
	for lining: Node3D in hood.get_parent().find_children("BodyHood*", "Node3D", false, false):
		if lining != hood and not lining.name.contains("Under"):
			if not lining.has_meta(&"home"):
				lining.set_meta(&"home", lining.transform)
			lining.transform = turn * lining.get_meta(&"home")


func _process(delta: float) -> void:
	if car == null:
		_watch_bay()
		return
	_move_lift(delta)
	_work(delta)
	if selected != &"":
		_look_goal = rig.middle_of(selected)
	elif not _sliding:
		_look_goal = _car_middle()
	_place_camera(1.0 - exp(-7.0 * delta))


func _work(delta: float) -> void:
	if _jobs.is_empty() or _sliding:
		return
	var id: StringName = _jobs[0][0]
	var fitting: bool = _jobs[0][1]
	var count: int = rig.bolts[id].size()
	if fitting and _bolts_done == 0.0 and xray.handling != id:
		# The part slides into place first, then the bolts go in.
		_slide(id, true)
		return
	_bolts_done = minf(count, _bolts_done + delta / bolt_time)
	_show_bolts(id, 1.0 - _bolts_done / count if fitting else _bolts_done / count)
	_panel.show_progress()
	if _bolts_done >= count:
		if fitting:
			_finish(id, true)
		else:
			_slide(id, false)


func _slide(id: StringName, fitting: bool) -> void:
	_sliding = true
	var way := rig.way_out(id, condition.catalog[id].way_out) * 0.7
	if fitting:
		xray.handling = id
	var tween := create_tween().set_trans(Tween.TRANS_CUBIC)
	tween.set_ease(Tween.EASE_OUT if fitting else Tween.EASE_IN)
	tween.tween_method(func(share: float) -> void: rig.set_offset(id, way * share),
			1.0 if fitting else 0.0, 0.0 if fitting else 1.0, 0.45)
	tween.tween_callback(func() -> void:
		_sliding = false
		rig.set_offset(id, Vector3.ZERO)
		if not fitting:
			_finish(id, false)
		else:
			_show_bolts(id, 1.0))


func _finish(id: StringName, fitting: bool) -> void:
	_jobs.pop_front()
	_bolts_done = 0.0
	if fitting:
		condition.fit(id)
	else:
		if engine_running:
			toggle_engine()
		condition.remove(id)
	xray.handling = &""
	_show_bolts(id, 0.0 if fitting else 1.0)
	_panel.refresh()


func _show_bolts(id: StringName, out: float) -> void:
	var count: int = rig.bolts[id].size()
	for i in count:
		rig.turn_bolt(id, i, clampf(out * count - i, 0.0, 1.0))


func _on_part_changed(_id: StringName) -> void:
	_panel.refresh()


func _on_view_changed(mode: CarXray.Mode) -> void:
	_backdrop.visible = mode != CarXray.Mode.OFF
	# The posts would block the view from the side.
	_posts.visible = mode == CarXray.Mode.OFF
	_panel.refresh()

#endregion
#region Car and camera

func _watch_bay() -> void:
	var found: SimCar3D = null
	for body in _bay.get_overlapping_bodies():
		if body is SimCar3D and body.player_controlled and absf(body.speed) < 1.0:
			found = body
	if found != _waiting:
		_waiting = found
		car_waiting.emit(found)
	if _waiting and Input.is_action_just_pressed(enter_action):
		open(_waiting)


func _move_lift(delta: float) -> void:
	var goal := lift_height if lifted else 0.0
	if is_equal_approx(_height, goal):
		return
	_height = move_toward(_height, goal, delta * 0.9)
	_lift.position.y = _height
	car.global_position = global_position + global_basis.y * _height
	# The wheels hang down once they leave the floor.
	var hang := clampf(_height / 0.15, 0.0, 1.0)
	for i in 4:
		var wheel := car.corners[i]
		car.wheels[i].position = wheel.rest - Vector3.UP * minf(0.09, wheel.droop()) * hang


func _car_middle() -> Vector3:
	return car.global_position + car.global_basis.y * 0.55


func _place_camera(weight: float) -> void:
	_look = _look.lerp(_look_goal, weight)
	var way := Vector3(sin(_yaw) * cos(_pitch), sin(_pitch), -cos(_yaw) * cos(_pitch))
	var at := _look + global_basis * way * _distance
	at.y = maxf(at.y, global_position.y + 0.12)
	# Stay inside the walls and under the roof.
	var sight := PhysicsRayQueryParameters3D.create(_look, at + (at - _look).normalized() * 0.3)
	sight.exclude = [car.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(sight)
	if hit:
		at = hit.position - (at - _look).normalized() * 0.3
	# Keep the car clear of the panel on the left.
	_camera.look_at_from_position(at, _look)
	_camera.h_offset = -0.12 * _distance


func _set_sound(on: bool) -> void:
	for player: AudioStreamPlayer3D in car.find_children("*", "AudioStreamPlayer3D", true, false):
		player.stream_paused = not on

#endregion
#region Mouse and keys

func _unhandled_input(event: InputEvent) -> void:
	if car == null:
		return
	if event is InputEventMouseMotion:
		if event.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
			_yaw += event.relative.x * SPIN
			_pitch = clampf(_pitch + event.relative.y * SPIN, -1.2, 1.45)
		elif not _holding:
			xray.hovered = pick(event.position)
	elif event is InputEventMouseButton:
		_mouse_button(event)
	elif event is InputEventKey and event.pressed and not event.echo:
		_key(event.physical_keycode)
	else:
		return
	get_viewport().set_input_as_handled()


func _mouse_button(event: InputEventMouseButton) -> void:
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			_distance = maxf(0.6, _distance * 0.9)
		MOUSE_BUTTON_WHEEL_DOWN:
			_distance = minf(8.0, _distance * 1.1)
		MOUSE_BUTTON_LEFT:
			if not event.pressed:
				if _holding:
					_holding = false
					stop_work()
				return
			var id := pick(event.position)
			if id == &"" or id != selected:
				select(id)
			elif _jobs.is_empty():
				# Hold the button on the chosen part to work on it.
				_holding = true
				if condition.is_fitted(id) and condition.blocks_removal(id).is_empty():
					remove_part(id)
				elif condition.is_fitted(id):
					_panel.say("Take off first: " + ", ".join(names_of(condition.blocks_removal(id))))
				else:
					fit_part(id)


func _key(code: Key) -> void:
	match code:
		KEY_X: xray.cycle()
		KEY_L: toggle_lift()
		KEY_E: toggle_engine()
		KEY_H: toggle_hood()
		KEY_ESCAPE:
			if selected != &"":
				select(&"")
			else:
				close()
	if car:
		_panel.refresh()


## The part under a point on the screen, or an empty name.
func pick(at: Vector2) -> StringName:
	var from := _camera.project_ray_origin(at)
	var way := _camera.project_ray_normal(at)
	var best := &""
	var nearest := INF
	var best_glass := &""
	var nearest_glass := INF
	for id in rig.meshes:
		var see_through := xray.is_glass(id) or not condition.is_fitted(id)
		for mesh: MeshInstance3D in rig.meshes[id]:
			var away := _hit(mesh, from, way)
			if see_through and away < nearest_glass:
				nearest_glass = away
				best_glass = id
			elif not see_through and away < nearest:
				nearest = away
				best = id
	if xray.mode == CarXray.Mode.OFF:
		# The body is solid, so it hides what is behind it.
		for mesh in xray.body_meshes():
			if mesh.is_visible_in_tree() and _hit(mesh, from, way) < minf(nearest, nearest_glass):
				return &""
		return best if nearest < nearest_glass else best_glass
	return best if best != &"" else best_glass


func _hit(node: MeshInstance3D, from: Vector3, way: Vector3) -> float:
	if node.mesh == null or not node.visible:
		return INF
	var into := node.global_transform.affine_inverse()
	var start := into * from
	var heading := into.basis * way
	if node.get_aabb().grow(0.01).intersects_ray(start, heading) == null:
		return INF
	if not _shapes.has(node.mesh):
		_shapes[node.mesh] = CarRayMesh.new(node.mesh)
	# The heading keeps its length, so the result is in world metres.
	return _shapes[node.mesh].hit(start, heading)

#endregion
