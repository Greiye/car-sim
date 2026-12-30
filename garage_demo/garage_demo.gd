extends Node3D
## A workshop beside a test road. Drive in, stop on the lift and press G.
## Also shows how another module can save the car, take payment and cause damage.

const SAVE_PATH := "user://garage_demo_car.json"

var money := 2500
var _waiting := false

@onready var car: SimCar3D = $SimCar
@onready var condition: CarCondition = $SimCar/Condition
@onready var xray: CarXray = $SimCar/Xray
@onready var garage: CarGarage = $CarGarage
@onready var hud: Label = $Hud


func _ready() -> void:
	_build_place()
	# Payment: the garage asks, your player module decides.
	condition.charge = func(cost: int, _reason: String) -> bool:
		if cost > money:
			return false
		money -= cost
		return true
	garage.money_text = func() -> String: return "$%d" % money
	garage.car_waiting.connect(func(found: SimCar3D) -> void: _waiting = found != null)
	garage.opened.connect(func(_car: SimCar3D) -> void:
		hud.hide()
		$Yard.hide())
	garage.closed.connect(func(_car: SimCar3D) -> void:
		hud.show()
		$Yard.show()
		save_car())
	if FileAccess.file_exists(SAVE_PATH):
		load_car()
	else:
		wear_out()


## A tired used car, so there is something to do.
func wear_out() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 4
	for id in condition.catalog:
		condition.set_condition(id, random.randf_range(0.55, 1.0))
	for id: StringName in [&"pads_fl", &"pads_fr", &"pistons", &"clutch", &"strut_rl"]:
		condition.set_condition(id, random.randf_range(0.1, 0.3))


func save_car() -> void:
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	file.store_string(JSON.stringify({"money": money, "car": condition.to_dict()}))


func load_car() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if data is Dictionary:
		money = int(data.get("money", money))
		condition.from_dict(data.get("car", {}))


func _process(_delta: float) -> void:
	if garage.is_open():
		return
	hud.text = "%d km/h   gear %s   %d rpm   engine %d°C   car %d%%" % [
			roundi(absf(car.speed) * 3.6), {-1: "R", 0: "N"}.get(car.gear, str(car.gear)),
			car.engine_rpm, condition.temperature, roundi(condition.overall() * 100.0)]
	hud.text += "\nWASD or arrows, Space handbrake, X X-ray, R reset, N new wreck"
	if _waiting:
		hud.text += "\nPress G to work on the car"


func _unhandled_key_input(event: InputEvent) -> void:
	if garage.is_open() or not event.is_pressed() or event.is_echo():
		return
	match event.physical_keycode:
		KEY_X: xray.cycle()
		KEY_N: wear_out()
		KEY_R:
			car.reset_to(Transform3D(Basis.IDENTITY, Vector3(0, 0.05, 12)))
			$Camera.snap()


func _build_place() -> void:
	var asphalt := _paint(Color(0.2, 0.21, 0.22), 0.95)
	var wall := _paint(Color(0.50, 0.53, 0.55), 0.9)
	var trim := _paint(Color(0.13, 0.17, 0.21), 0.7)
	var concrete := StandardMaterial3D.new()
	concrete.albedo_texture = preload("textures/concrete_floor_worn_001_color.jpg")
	concrete.normal_enabled = true
	concrete.normal_texture = preload("textures/concrete_floor_worn_001_normal.jpg")
	concrete.roughness_texture = preload("textures/concrete_floor_worn_001_rough.jpg")
	concrete.uv1_triplanar = true
	concrete.uv1_world_triplanar = true
	concrete.uv1_scale = Vector3.ONE * 0.3
	_block(Vector3(0, -0.51, 0), Vector3(300, 1, 300), asphalt)
	_block(Vector3(0, -0.5, 0), Vector3(12, 1, 12), concrete)
	# The workshop is open at the back, where the car drives in.
	_block(Vector3(0, 2.2, -5.9), Vector3(12, 4.4, 0.2), wall)
	_block(Vector3(-5.9, 2.2, 0), Vector3(0.2, 4.4, 12), wall)
	_block(Vector3(5.9, 2.2, 0), Vector3(0.2, 4.4, 12), wall)
	_block(Vector3(0, 4.5, 0), Vector3(12, 0.2, 12), wall)
	_block(Vector3(0, 0.55, -5.78), Vector3(11.6, 1.1, 0.04), trim)
	_block(Vector3(-5.78, 0.55, 0), Vector3(0.04, 1.1, 11.8), trim)
	_block(Vector3(5.78, 0.55, 0), Vector3(0.04, 1.1, 11.8), trim)
	for i in 14:
		var crate := RigidBody3D.new()
		crate.mass = 40.0
		_fill(crate, Vector3.ONE * 1.1, _paint(Color(0.72, 0.48, 0.24), 0.8))
		crate.position = Vector3(30 + (i % 7) * 1.3, 0.6 + (i / 7) * 1.2, 20)
		$Yard.add_child(crate)
	_block(Vector3(0, 0.6, 90), Vector3(40, 1.2, 1), wall)


func _block(at: Vector3, size: Vector3, look: Material) -> void:
	var body := StaticBody3D.new()
	body.position = at
	_fill(body, size, look)
	add_child(body)


func _fill(body: PhysicsBody3D, size: Vector3, look: Material) -> void:
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	mesh.mesh.size = size
	mesh.material_override = look
	body.add_child(mesh)


func _paint(colour: Color, rough: float) -> StandardMaterial3D:
	var look := StandardMaterial3D.new()
	look.albedo_color = colour
	look.roughness = rough
	return look
