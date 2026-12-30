class_name CarPartsRig
extends Node3D
## The mechanical parts inside a car, placed from its four wheel nodes. They follow the
## suspension, steering, wheels and engine, so the X-ray view works while driving too.

const M := preload("car_mesh_builder.gd")
## Parts show through these when they are drawn as glass.
const CASINGS: Array[StringName] = [&"engine_block", &"cylinder_head", &"gearbox", &"differential"]
## Parts that sit inside a casing.
const INSIDE: Array[StringName] = [&"pistons", &"clutch"]
## The real crankshaft is a blur, so the parts turn this much slower.
const SLOW_MOTION := 0.04

## Simple meshes in the car's model that these parts replace.
const STAND_INS: Array[StringName] = [&"Engine", &"Axles"]

const _THROW := 0.038
const _ROD := 0.13
const _BORES: Array[float] = [-0.15, -0.05, 0.05, 0.15]
const _PHASES: Array[float] = [0.0, PI, PI, 0.0]

var car: SimCar3D
## id -> the node that holds a part. It moves when the part comes off.
var holders: Dictionary[StringName, Node3D] = {}
## id -> every mesh of a part. For wheels these are the car's own meshes.
var meshes: Dictionary[StringName, Array] = {}
## id -> bolt meshes, in the order they come out.
var bolts: Dictionary[StringName, Array] = {}
## Meshes of the car's model that these parts stand in for.
var hidden_meshes: Array[MeshInstance3D] = []
## Lets the garage run the engine while the car is parked.
var show_rpm := 0.0

# The crankshaft's centre. The rest of the engine bay is placed around it.
var _engine := Vector3.ZERO
var _front := 0.0
var _rear := 0.0
var _track := 0.8
var _radius := 0.33
var _hubs: Array[Node3D] = []
var _discs: Array[Node3D] = []
var _strut_tops: Array[Node3D] = []
var _coils: Array[Node3D] = []
var _dampers: Array[Node3D] = []
var _arms: Array[Node3D] = []
var _half_shafts: Array[Node3D] = []
var _tie_rods: Array[Node3D] = []
var _crank: Node3D
var _pistons: Array[Node3D] = []
var _rods: Array[Node3D] = []
var _gear_shafts: Array[Node3D] = []
var _fan: Node3D
var _shaft: Node3D
var _crank_angle := 0.0
var _shaft_angle := 0.0
var _bolt_mesh: ArrayMesh


## Builds the parts for a car and adds them to it.
static func attach(to: SimCar3D) -> CarPartsRig:
	for child in to.get_children():
		if child is CarPartsRig:
			return child
	var rig := CarPartsRig.new()
	rig.name = "GarageParts"
	rig.car = to
	to.add_child(rig)
	return rig


## Roughly where a part is in the car's space. Works without a rig, for crash damage.
static func rough_place(of: SimCar3D, id: StringName) -> Vector3:
	var name := String(id)
	for i in 4:
		if name.ends_with("_" + CarPartCatalog.CORNERS[i]):
			return of.wheels[i].position
	var rear := of.wheels[2].position.z
	var engine := engine_place(of)
	match id:
		&"radiator": return engine + Vector3(0.0, 0.05, -0.38)
		&"battery": return engine + Vector3(-0.45, 0.2, -0.05)
		&"air_filter": return engine + Vector3(0.46, 0.24, -0.05)
		&"steering_rack": return Vector3(0.0, 0.44, of.wheels[0].position.z + 0.12)
		&"cylinder_head": return engine + Vector3(0.0, 0.35, 0.0)
		&"clutch": return engine + Vector3(0.0, 0.0, 0.28)
		&"gearbox": return engine + Vector3(0.0, 0.0, 0.6)
		&"driveshaft": return Vector3(0.0, 0.33, (engine.z + 0.9 + rear) / 2.0)
		&"fuel_tank": return Vector3(0.3, 0.33, rear - 0.58)
		&"differential": return Vector3(0.0, 0.35, rear)
		&"exhaust": return Vector3(-0.2, 0.25, rear + 0.3)
	return engine + Vector3(0.0, 0.1, 0.0)


## Centre of the crankshaft: where the car's model has its engine, or just ahead of the axle.
static func engine_place(of: SimCar3D) -> Vector3:
	var ahead := -0.42
	var visual := of.get_node_or_null(^"Visual")
	var block := visual.find_child("Engine", true, false) as MeshInstance3D if visual else null
	if block:
		var middle := of.global_transform.affine_inverse() * block.global_transform \
				* block.get_aabb().get_center()
		return Vector3(0.0, 0.3, middle.z)
	return Vector3(0.0, 0.3, of.wheels[0].position.z + ahead)


func _ready() -> void:
	_front = (car.wheels[0].position.z + car.wheels[1].position.z) / 2.0
	_rear = (car.wheels[2].position.z + car.wheels[3].position.z) / 2.0
	_track = absf(car.wheels[1].position.x)
	_radius = car.tuning.wheel_radius if car.tuning else 0.33
	_engine = engine_place(car)
	_hide_stand_ins()
	_make_bolt()
	_make_engine()
	_make_engine_bay()
	_make_drivetrain()
	_make_exhaust()
	_make_steering()
	for i in 4:
		_make_corner(i)
	pose(0.0)


func _physics_process(delta: float) -> void:
	pose(delta)


## Middle of a part in world space.
func middle_of(id: StringName) -> Vector3:
	var total := AABB()
	var first := true
	for mesh: MeshInstance3D in meshes[id]:
		var part := mesh.global_transform * mesh.get_aabb()
		total = part if first else total.merge(part)
		first = false
	return total.get_center()


## Which way a part comes off, in world space.
func way_out(id: StringName, way: Vector3) -> Vector3:
	if way.x != 0.0 and to_local(holders[id].global_position).x < 0.0:
		way.x = -way.x
	return global_basis * way


## Slides a part away from its place by a distance in world space.
func set_offset(id: StringName, offset: Vector3) -> void:
	for mesh: MeshInstance3D in meshes[id]:
		if not mesh.has_meta(&"home"):
			mesh.set_meta(&"home", mesh.position)
		var parent := mesh.get_parent() as Node3D
		mesh.position = mesh.get_meta(&"home") + parent.global_basis.inverse() * offset


#region Movement

## Puts every moving part where the car's wheels and engine are now.
func pose(delta: float) -> void:
	var rpm := show_rpm if car.freeze else (car.engine_rpm if car.tuning.idle_rpm > 100.0 else 0.0)
	_crank_angle = fposmod(_crank_angle + rpm * TAU / 60.0 * SLOW_MOTION * delta, TAU)
	_crank.rotation.z = -_crank_angle
	_fan.rotation.z = -_crank_angle * 2.0
	for i in 4:
		var angle := _crank_angle + _PHASES[i]
		var pin := Vector3(sin(angle), cos(angle), 0.0) * _THROW
		var top := pin.y + sqrt(_ROD * _ROD - pin.x * pin.x)
		_pistons[i].position.y = top
		_rods[i].position = Vector3(pin.x, pin.y, _BORES[i])
		_rods[i].rotation.z = asin(pin.x / _ROD)
	_gear_shafts[0].rotation.z = -_crank_angle
	_gear_shafts[1].rotation.z = _crank_angle * 2.0

	var turning := 0.0
	for i in 4:
		var wheel := car.wheels[i]
		var spin := 0.0
		if i < car.corners.size():
			spin = car.corners[i].spin
			turning += car.corners[i].spin_speed / 2.0 if i > 1 else 0.0
		_hubs[i].position = wheel.position
		_hubs[i].rotation.y = wheel.rotation.y
		_discs[i].rotation.x = spin
		_pose_suspension(i)
	_shaft_angle = fposmod(_shaft_angle + turning * SLOW_MOTION * 4.0 * delta, TAU)
	_shaft.rotation.z = -_shaft_angle


func _pose_suspension(i: int) -> void:
	var side := _side(i)
	var hub := _hubs[i].position
	var foot := hub + Vector3(-side * 0.15, 0.03, 0.0)
	var top := _strut_tops[i].position
	var length := top.distance_to(foot)
	var stand := _upright(foot, top)
	_dampers[i].transform = Transform3D(stand, foot)
	_coils[i].transform = Transform3D(stand * Basis.from_scale(Vector3(1.0, (length - 0.18) / 0.25, 1.0)),
			foot + stand.y * 0.13)
	var ball := hub + Vector3(-side * 0.13, -0.11, 0.0)
	_aim(_arms[i], ball)
	if i < 2:
		_aim(_tie_rods[i], hub + _hubs[i].basis * Vector3(-side * 0.13, 0.03, 0.12))
	else:
		_aim(_half_shafts[i - 2], hub + Vector3(-side * 0.1, 0.0, 0.0))


# Points a node's X axis at a place, stretching it to reach. Built 1 m long.
func _aim(node: Node3D, at: Vector3) -> void:
	var parent := node.get_parent() as Node3D
	var way := at - node.position - parent.position
	var x := way.normalized()
	var z := x.cross(Vector3.UP).normalized()
	node.basis = Basis(x, z.cross(x), z) * Basis.from_scale(Vector3(way.length(), 1.0, 1.0))


static func _upright(from: Vector3, to: Vector3) -> Basis:
	var y := (to - from).normalized()
	var z := Vector3.RIGHT.cross(y).normalized()
	return Basis(y.cross(z), y, z)


func _side(i: int) -> float:
	return signf(car.wheels[i].position.x)

#endregion
#region Building

func _holder(id: StringName, at := Vector3.ZERO, parent: Node3D = self) -> Node3D:
	var node := Node3D.new()
	node.name = String(id).to_pascal_case()
	node.position = at
	parent.add_child(node)
	holders[id] = node
	meshes[id] = []
	bolts[id] = []
	return node


func _show(id: StringName, build: CarMeshBuilder, parent: Node3D = null) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.mesh = build.commit()
	(parent if parent else holders[id]).add_child(mesh)
	meshes[id].append(mesh)
	return mesh


func _pivot(parent: Node3D, at := Vector3.ZERO) -> Node3D:
	var node := Node3D.new()
	node.position = at
	parent.add_child(node)
	return node


func _hide_stand_ins() -> void:
	var visual := car.get_node_or_null(^"Visual")
	if visual == null:
		return
	for label in STAND_INS:
		var mesh := visual.find_child(label, true, false) as MeshInstance3D
		if mesh:
			hidden_meshes.append(mesh)
			mesh.hide()


func _make_bolt() -> void:
	var build := M.new()
	var hexagon := PackedVector2Array()
	for i in 6:
		hexagon.append(Vector2.from_angle(TAU * i / 6.0) * 0.009)
	build.prism(M.BRIGHT, hexagon, 0.009, Vector3(0, 0.0045, 0), Vector3(90, 0, 0), 0.0015)
	build.rod(M.BRIGHT, 0.012, 0.002, Vector3(0, 0.001, 0), Vector3.ZERO, 16, 0.0005)
	build.rod(M.STEEL, 0.005, 0.028, Vector3(0, -0.014, 0), Vector3.ZERO, 10, 0.001)
	_bolt_mesh = build.commit()


## Adds bolts whose heads face `out`, in the space of the part's holder.
func _bolt(id: StringName, places: Array, out: Vector3) -> void:
	for at: Vector3 in places:
		var bolt := MeshInstance3D.new()
		bolt.mesh = _bolt_mesh
		bolt.basis = Basis(Quaternion(Vector3.UP, out.normalized()))
		bolt.position = at
		bolt.set_meta(&"home", at)
		holders[id].add_child(bolt)
		bolts[id].append(bolt)


## Winds one bolt in (0) or out (1).
func turn_bolt(id: StringName, index: int, out: float) -> void:
	var bolt: MeshInstance3D = bolts[id][index]
	bolt.visible = out < 1.0
	bolt.position = bolt.get_meta(&"home") + bolt.basis.y * out * 0.04
	bolt.rotate_object_local(Vector3.UP, 0.35 if out > 0.0 and out < 1.0 else 0.0)


func _make_engine() -> void:
	var at := _engine
	var block := _holder(&"engine_block", at)
	var build := M.new()
	build.prism(M.IRON, PackedVector2Array([Vector2(-0.12, -0.07), Vector2(0.12, -0.07),
			Vector2(0.125, 0.05), Vector2(0.095, 0.1), Vector2(0.095, 0.24), Vector2(-0.095, 0.24),
			Vector2(-0.095, 0.1), Vector2(-0.125, 0.05)]), 0.45, Vector3.ZERO, Vector3.ZERO, 0.006)
	for z: float in [-0.2, -0.1, 0.0, 0.1, 0.2]:
		for side: float in [-1.0, 1.0]:
			build.box(M.IRON, Vector3(0.022, 0.13, 0.016), Vector3(side * 0.1, 0.165, z))
			build.box(M.IRON, Vector3(0.016, 0.11, 0.018), Vector3(side * 0.124, -0.01, z))
	for z in _BORES:
		build.rod(M.STEEL, 0.02, 0.012, Vector3(0.098, 0.17, z), Vector3(0, 0, 90))
		build.ring(M.BRIGHT, 0.041, 0.046, 0.003, Vector3(0, 0.2415, z))
		build.rod(M.BLACK, 0.041, 0.002, Vector3(0, 0.241, z), Vector3.ZERO, 32, 0.0005)
	# Sump, oil filter and engine mounts.
	build.prism(M.BLACK, PackedVector2Array([Vector2(-0.075, -0.15), Vector2(0.075, -0.15),
			Vector2(0.105, -0.075), Vector2(-0.105, -0.075)]), 0.42, Vector3.ZERO, Vector3.ZERO, 0.01)
	build.rod(M.RED, 0.036, 0.085, Vector3(-0.16, 0.0, -0.12), Vector3(0, 0, 80))
	for side: float in [-1.0, 1.0]:
		build.box(M.BLACK, Vector3(0.13, 0.03, 0.07), Vector3(side * 0.18, -0.01, 0.02), Vector3(0, 0, side * -20))
		build.rod(M.RUBBER, 0.034, 0.04, Vector3(side * 0.24, -0.045, 0.02))
	_show(&"engine_block", build)
	_bolt(&"engine_block", [Vector3(0.24, -0.02, 0.0), Vector3(0.24, -0.02, 0.04),
			Vector3(-0.24, -0.02, 0.0), Vector3(-0.24, -0.02, 0.04),
			Vector3(0.2, 0.02, 0.02), Vector3(-0.2, 0.02, 0.02)], Vector3.UP)

	var pistons := _holder(&"pistons", at)
	_crank = _pivot(pistons)
	build = M.new()
	build.rod(M.STEEL, 0.022, 0.5, Vector3.ZERO, Vector3(90, 0, 0))
	for i in 4:
		var way := Vector3(sin(_PHASES[i]), cos(_PHASES[i]), 0.0)
		build.rod(M.BRIGHT, 0.02, 0.05, way * _THROW + Vector3(0, 0, _BORES[i]), Vector3(90, 0, 0))
		for end: float in [-0.024, 0.024]:
			build.box(M.IRON, Vector3(0.052, 0.125, 0.014), Vector3(0, -way.y * 0.012, _BORES[i] + end))
	build.rod(M.BLACK, 0.072, 0.03, Vector3(0, 0, -0.25), Vector3(90, 0, 0), 36)
	build.rod(M.BRIGHT, 0.025, 0.036, Vector3(0, 0, -0.252), Vector3(90, 0, 0))
	_show(&"pistons", build, _crank)
	for i in 4:
		var piston := _pivot(pistons, Vector3(0, 0, _BORES[i]))
		build = M.new()
		build.lathe(M.ALLOY, PackedVector2Array([Vector2(0, -0.022), Vector2(0.036, -0.022),
				Vector2(0.039, -0.018), Vector2(0.039, 0.008), Vector2(0.036, 0.008), Vector2(0.036, 0.011),
				Vector2(0.039, 0.011), Vector2(0.039, 0.015), Vector2(0.036, 0.015), Vector2(0.036, 0.018),
				Vector2(0.039, 0.018), Vector2(0.039, 0.026), Vector2(0.037, 0.028), Vector2(0.024, 0.028),
				Vector2(0.02, 0.024), Vector2(0, 0.024)]), Vector3.ZERO)
		_show(&"pistons", build, piston)
		_pistons.append(piston)
		var rod := _pivot(pistons)
		build = M.new()
		build.box(M.STEEL, Vector3(0.018, _ROD - 0.03, 0.012), Vector3(0, _ROD / 2.0, 0))
		build.ring(M.STEEL, 0.02, 0.031, 0.02, Vector3.ZERO, Vector3(90, 0, 0))
		build.ring(M.STEEL, 0.009, 0.016, 0.018, Vector3(0, _ROD, 0), Vector3(90, 0, 0), 20)
		_show(&"pistons", build, rod)
		_rods.append(rod)
	_bolt(&"pistons", [Vector3(0.05, -0.05, -0.2), Vector3(-0.05, -0.05, -0.2),
			Vector3(0.05, -0.05, 0.0), Vector3(-0.05, -0.05, 0.0), Vector3(0.05, -0.05, 0.2),
			Vector3(-0.05, -0.05, 0.2)], Vector3.DOWN)

	_holder(&"cylinder_head", at)
	build = M.new()
	build.box(M.ALLOY, Vector3(0.21, 0.085, 0.45), Vector3(0, 0.285, 0))
	build.prism(M.RED, PackedVector2Array([Vector2(-0.1, 0.33), Vector2(0.1, 0.33), Vector2(0.095, 0.375),
			Vector2(0.07, 0.392), Vector2(-0.07, 0.392), Vector2(-0.095, 0.375)]), 0.44, Vector3.ZERO)
	for x: float in [-0.055, -0.03, 0.03, 0.055]:
		build.box(M.RED, Vector3(0.008, 0.008, 0.38), Vector3(x, 0.394, 0), Vector3.ZERO, 0.002)
	for z in _BORES:
		build.rod(M.BLACK, 0.014, 0.034, Vector3(0, 0.402, z))
		build.pipe(M.BLACK, [Vector3(0, 0.415, z), Vector3(0.05, 0.42, z), Vector3(0.11, 0.38, z - 0.02)], 0.005)
	build.rod(M.BLACK, 0.026, 0.018, Vector3(-0.05, 0.402, -0.18))
	# Cam pulleys and the timing cover.
	for x: float in [-0.052, 0.052]:
		build.gear(M.STEEL, 0.045, 0.016, 24, Vector3(x, 0.315, -0.24), Vector3(90, 0, 0))
	# Intake manifold.
	build.rod(M.ALLOY, 0.042, 0.42, Vector3(0.27, 0.33, 0), Vector3(90, 0, 0))
	for z in _BORES:
		build.pipe(M.ALLOY, [Vector3(0.1, 0.285, z), Vector3(0.17, 0.29, z), Vector3(0.25, 0.32, z)], 0.021)
	build.rod(M.BLACK, 0.034, 0.05, Vector3(0.27, 0.33, -0.23), Vector3(90, 0, 0))
	_show(&"cylinder_head", build)
	var places := []
	for z: float in [-0.2, -0.07, 0.07, 0.2]:
		for x: float in [-0.084, 0.084]:
			places.append(Vector3(x, 0.386, z))
	_bolt(&"cylinder_head", places, Vector3.UP)


func _make_engine_bay() -> void:
	var engine := _engine
	_holder(&"alternator", engine)
	var build := M.new()
	var hub := Vector3(0.185, 0.12, -0.16)
	build.lathe(M.ALLOY, PackedVector2Array([Vector2(0, -0.06), Vector2(0.045, -0.06), Vector2(0.06, -0.045),
			Vector2(0.06, 0.045), Vector2(0.045, 0.06), Vector2(0, 0.06)]), hub, Vector3(90, 0, 0))
	build.ring(M.COPPER, 0.05, 0.0615, 0.035, hub, Vector3(90, 0, 0))
	build.rod(M.BLACK, 0.03, 0.022, hub + Vector3(0, 0, -0.09), Vector3(90, 0, 0))
	build.box(M.IRON, Vector3(0.07, 0.03, 0.05), Vector3(0.125, 0.12, -0.16))
	# Belt around the crankshaft and alternator pulleys.
	var belt: Array[Vector3] = []
	var tilt := Vector2(hub.x, hub.y).angle()
	for k in 13:
		belt.append(Vector3(0, 0, -0.25) + _dir(tilt + PI / 2.0 + PI * k / 12.0) * 0.074)
	for k in 13:
		belt.append(Vector3(hub.x, hub.y, -0.25) + _dir(tilt - PI / 2.0 + PI * k / 12.0) * 0.032)
	belt.append(belt[0])
	build.pipe(M.RUBBER, belt, 0.006, false, 6)
	_show(&"alternator", build)
	_bolt(&"alternator", [Vector3(0.13, 0.136, -0.175), Vector3(0.13, 0.136, -0.145),
			Vector3(0.185, 0.182, -0.16)], Vector3.UP)

	_holder(&"air_filter", engine + Vector3(0.46, 0.24, -0.06))
	build = M.new()
	build.box(M.BLACK, Vector3(0.2, 0.09, 0.19), Vector3(0, -0.05, 0), Vector3.ZERO, 0.014)
	build.box(M.ALLOY, Vector3(0.208, 0.014, 0.198), Vector3.ZERO)
	build.box(M.BLACK, Vector3(0.2, 0.045, 0.19), Vector3(0, 0.028, 0), Vector3.ZERO, 0.014)
	for z in 5:
		build.box(M.BLACK, Vector3(0.15, 0.008, 0.01), Vector3(0, 0.053, -0.06 + z * 0.03), Vector3.ZERO, 0.002)
	build.pipe(M.RUBBER, [Vector3(-0.09, 0.02, 0.03), Vector3(-0.17, 0.06, -0.06), Vector3(-0.19, 0.09, -0.16)], 0.032)
	_show(&"air_filter", build)
	_bolt(&"air_filter", [Vector3(0.08, 0.05, -0.075), Vector3(0.08, 0.05, 0.075)], Vector3.UP)

	_holder(&"battery", engine + Vector3(-0.45, 0.2, -0.05))
	build = M.new()
	build.box(M.BLACK, Vector3(0.175, 0.15, 0.24), Vector3.ZERO, Vector3.ZERO, 0.01)
	build.box(M.IRON, Vector3(0.18, 0.03, 0.245), Vector3(0, 0.062, 0))
	build.rod(M.BRIGHT, 0.012, 0.03, Vector3(-0.05, 0.09, -0.08))
	build.rod(M.BRIGHT, 0.012, 0.03, Vector3(-0.05, 0.09, 0.08))
	build.box(M.RED, Vector3(0.04, 0.02, 0.04), Vector3(-0.05, 0.095, -0.08))
	build.pipe(M.RED, [Vector3(-0.05, 0.1, -0.08), Vector3(-0.1, 0.1, -0.1), Vector3(-0.13, 0.03, -0.13)], 0.007)
	build.pipe(M.RUBBER, [Vector3(-0.05, 0.1, 0.08), Vector3(-0.1, 0.1, 0.1), Vector3(-0.13, 0.0, 0.12)], 0.007)
	_show(&"battery", build)
	_bolt(&"battery", [Vector3(0.06, 0.077, -0.09), Vector3(0.06, 0.077, 0.09)], Vector3.UP)

	var radiator := _holder(&"radiator", engine + Vector3(0.0, 0.05, -0.38))
	build = M.new()
	build.box(M.BLACK, Vector3(0.66, 0.03, 0.05), Vector3(0, 0.15, 0))
	build.box(M.BLACK, Vector3(0.66, 0.03, 0.05), Vector3(0, -0.15, 0))
	for k in 34:
		build.box(M.ALLOY, Vector3(0.005, 0.28, 0.034), Vector3(-0.305 + k * 0.0185, 0, 0), Vector3.ZERO, 0.001)
	for k in 12:
		build.box(M.STEEL, Vector3(0.62, 0.003, 0.026), Vector3(0, -0.125 + k * 0.0227, 0), Vector3.ZERO, 0.001)
	build.ring(M.BLACK, 0.125, 0.14, 0.04, Vector3(0, 0, 0.05), Vector3(90, 0, 0))
	for k in 3:
		build.box(M.BLACK, Vector3(0.26, 0.01, 0.006), Vector3(0, 0, 0.066), Vector3(0, 0, k * 60))
	build.pipe(M.RUBBER, [Vector3(-0.27, 0.13, 0.03), Vector3(-0.22, 0.17, 0.09), Vector3(-0.08, 0.22, 0.16)], 0.018)
	build.pipe(M.RUBBER, [Vector3(0.27, -0.13, 0.03), Vector3(0.24, -0.13, 0.1), Vector3(0.12, -0.07, 0.17)], 0.018)
	_show(&"radiator", build)
	_fan = _pivot(radiator, Vector3(0, 0, 0.05))
	build = M.new()
	build.rod(M.BLACK, 0.032, 0.03, Vector3.ZERO, Vector3(90, 0, 0))
	for k in 7:
		var way := _dir(TAU * k / 7.0)
		build.box(M.BLACK, Vector3(0.1, 0.045, 0.004), way * 0.072, Vector3(24, 0, 360.0 * k / 7.0), 0.001)
	_show(&"radiator", build, _fan)
	_bolt(&"radiator", [Vector3(-0.3, 0.165, 0), Vector3(-0.1, 0.165, 0), Vector3(0.1, 0.165, 0),
			Vector3(0.3, 0.165, 0)], Vector3.UP)

	_holder(&"fuel_tank", Vector3(0.3, 0.33, _rear - 0.58))
	build = M.new()
	build.box(M.BLACK, Vector3(0.42, 0.2, 0.42), Vector3.ZERO, Vector3.ZERO, 0.035)
	for x: float in [-0.12, 0.12]:
		build.box(M.STEEL, Vector3(0.035, 0.006, 0.45), Vector3(x, -0.102, 0), Vector3.ZERO, 0.002)
	build.rod(M.ALLOY, 0.05, 0.02, Vector3(0.05, 0.105, 0))
	build.pipe(M.BLACK, [Vector3(0.15, 0.05, 0.19), Vector3(0.25, 0.15, 0.25), Vector3(0.36, 0.38, 0.32)], 0.022)
	_show(&"fuel_tank", build)
	_bolt(&"fuel_tank", [Vector3(-0.12, -0.105, -0.21), Vector3(-0.12, -0.105, 0.21),
			Vector3(0.12, -0.105, -0.21), Vector3(0.12, -0.105, 0.21)], Vector3.DOWN)


func _make_drivetrain() -> void:
	var engine := _engine
	_holder(&"clutch", engine + Vector3(0, 0, 0.275))
	var build := M.new()
	build.gear(M.IRON, 0.135, 0.014, 60, Vector3(0, 0, -0.028), Vector3(90, 0, 0))
	build.ring(M.COPPER, 0.07, 0.115, 0.01, Vector3(0, 0, -0.012), Vector3(90, 0, 0))
	build.lathe(M.STEEL, PackedVector2Array([Vector2(0.035, 0.03), Vector2(0.06, 0.03), Vector2(0.11, 0.012),
			Vector2(0.12, 0.0), Vector2(0.12, -0.006), Vector2(0.035, -0.006)]), Vector3.ZERO, Vector3(90, 0, 0), 36)
	for k in 12:
		var way := _dir(TAU * k / 12.0)
		build.box(M.BRIGHT, Vector3(0.05, 0.01, 0.004), way * 0.06 + Vector3(0, 0, 0.027), Vector3(0, 0, 30.0 * k), 0.001)
	_show(&"clutch", build)
	var places := []
	for k in 6:
		places.append(_dir(TAU * (k + 0.5) / 6.0) * 0.108 + Vector3(0, 0, 0.014))
	_bolt(&"clutch", places, Vector3.BACK)

	# The gearbox, from the bell housing to the tail.
	var gearbox := _holder(&"gearbox", engine + Vector3(0, 0, 0.24))
	build = M.new()
	build.lathe(M.ALLOY, PackedVector2Array([Vector2(0.145, 0.0), Vector2(0.165, 0.0), Vector2(0.165, 0.014),
			Vector2(0.15, 0.018), Vector2(0.145, 0.08), Vector2(0.1, 0.16), Vector2(0.09, 0.165)]),
			Vector3.ZERO, Vector3(90, 0, 0), 40)
	build.prism(M.ALLOY, PackedVector2Array([Vector2(-0.065, -0.115), Vector2(0.065, -0.115), Vector2(0.09, -0.08),
			Vector2(0.09, 0.05), Vector2(0.06, 0.08), Vector2(-0.06, 0.08), Vector2(-0.09, 0.05),
			Vector2(-0.09, -0.08)]), 0.3, Vector3(0, 0, 0.31))
	for z: float in [0.19, 0.27, 0.35, 0.43]:
		build.box(M.ALLOY, Vector3(0.192, 0.12, 0.01), Vector3(0, -0.015, z), Vector3.ZERO, 0.003)
	build.lathe(M.ALLOY, PackedVector2Array([Vector2(0.075, 0.46), Vector2(0.055, 0.5), Vector2(0.045, 0.62),
			Vector2(0.05, 0.63), Vector2(0.05, 0.65), Vector2(0.0, 0.65)]), Vector3.ZERO, Vector3(90, 0, 0))
	build.rod(M.BLACK, 0.012, 0.1, Vector3(0, 0.12, 0.42), Vector3(-12, 0, 0))
	build.box(M.BLACK, Vector3(0.36, 0.025, 0.06), Vector3(0, -0.125, 0.42))
	_show(&"gearbox", build)
	for k in 2:
		var shaft := _pivot(gearbox, Vector3(0, 0.02 if k == 0 else -0.06, 0.3))
		build = M.new()
		build.rod(M.BRIGHT, 0.011, 0.3, Vector3.ZERO, Vector3(90, 0, 0), 14)
		var sizes: Array[float] = [0.034, 0.041, 0.048, 0.053, 0.057]
		for g in 5:
			var radius := sizes[g] if k == 0 else 0.084 - sizes[g]
			build.gear(M.STEEL, radius, 0.022, 14 + g * 3, Vector3(0, 0, -0.11 + g * 0.055), Vector3(90, 0, 0))
		_show(&"gearbox", build, shaft)
		_gear_shafts.append(shaft)
	places = []
	for k in 6:
		places.append(_dir(TAU * (k + 0.25) / 6.0) * 0.157 + Vector3(0, 0, 0.017))
	_bolt(&"gearbox", places, Vector3.BACK)

	var tail := engine + Vector3(0, 0, 0.9)
	var axle := Vector3(0, _radius, _rear)
	var nose := axle + Vector3(0, 0, -0.17)
	var length := tail.distance_to(nose)
	var shaft_holder := _holder(&"driveshaft", (tail + nose) / 2.0)
	shaft_holder.rotation.x = -asin((nose.y - tail.y) / length)
	_shaft = _pivot(shaft_holder)
	build = M.new()
	build.rod(M.STEEL, 0.034, length - 0.14, Vector3.ZERO, Vector3(90, 0, 0))
	for end: float in [-1.0, 1.0]:
		var z := end * (length / 2.0 - 0.045)
		build.box(M.IRON, Vector3(0.075, 0.03, 0.05), Vector3(0, 0, z - end * 0.02))
		build.rod(M.BRIGHT, 0.011, 0.08, Vector3(0, 0, z))
		build.rod(M.BRIGHT, 0.011, 0.08, Vector3(0, 0, z), Vector3(0, 0, 90))
		build.rod(M.IRON, 0.048, 0.014, Vector3(0, 0, end * (length / 2.0 - 0.008)), Vector3(90, 0, 0))
	_show(&"driveshaft", build, _shaft)
	for end: float in [-1.0, 1.0]:
		places = []
		for k in 3:
			places.append(_dir(TAU * k / 3.0) * 0.038 + Vector3(0, 0, end * (length / 2.0 - 0.016)))
		_bolt(&"driveshaft", places, Vector3(0, 0, -end))

	var differential := _holder(&"differential", axle)
	build = M.new()
	build.lathe(M.IRON, PackedVector2Array([Vector2(0, -0.09), Vector2(0.05, -0.09), Vector2(0.1, -0.05),
			Vector2(0.115, 0.0), Vector2(0.1, 0.05), Vector2(0.05, 0.09), Vector2(0, 0.09)]), Vector3.ZERO, Vector3(0, 0, 90))
	build.lathe(M.IRON, PackedVector2Array([Vector2(0.085, -0.07), Vector2(0.05, -0.12), Vector2(0.045, -0.155),
			Vector2(0.0, -0.155)]), Vector3.ZERO, Vector3(90, 0, 0))
	build.rod(M.ALLOY, 0.09, 0.016, Vector3(0, 0, 0.105), Vector3(90, 0, 0), 10)
	build.box(M.BLACK, Vector3(0.5, 0.04, 0.05), Vector3(0, 0.1, 0.03))
	_show(&"differential", build)
	build = M.new()
	build.gear(M.BRIGHT, 0.082, 0.02, 34, Vector3(0.03, 0, 0), Vector3(0, 0, 90))
	build.gear(M.BRIGHT, 0.032, 0.03, 11, Vector3(0, 0, -0.085), Vector3(90, 0, 0))
	_show(&"differential", build)
	for side: float in [-1.0, 1.0]:
		var half := _pivot(differential, Vector3(side * 0.09, 0, 0))
		build = M.new()
		build.rod(M.STEEL, 0.016, 1.0, Vector3(0.5, 0, 0), Vector3(0, 0, 90))
		for x: float in [0.1, 0.86]:
			for k in 4:
				build.rod(M.RUBBER, 0.044 - absf(k - 1.5) * 0.005, 0.034, Vector3(x + k * 0.03, 0, 0), Vector3(0, 0, 90))
		_show(&"differential", build, half)
		_half_shafts.append(half)
	places = []
	for k in 4:
		places.append(_dir(TAU * (k + 0.5) / 4.0) * 0.075 + Vector3(0, 0, 0.113))
	_bolt(&"differential", places, Vector3.BACK)
	_bolt(&"differential", [Vector3(-0.22, 0.12, 0.03), Vector3(0.22, 0.12, 0.03)], Vector3.UP)
	# Match _half_shafts to the wheel order: left first.
	if _side(2) > 0.0:
		_half_shafts.reverse()


func _make_exhaust() -> void:
	_holder(&"exhaust")
	var build := M.new()
	var head := _engine + Vector3(-0.1, 0.285, 0)
	var join := _engine + Vector3(-0.23, -0.06, 0.2)
	for z in _BORES:
		build.pipe(M.COPPER, [head + Vector3(0, 0, z), head + Vector3(-0.07, -0.01, z),
				head + Vector3(-0.115, -0.1, z * 0.7 + 0.04), join], 0.018)
	var under := 0.17
	build.pipe(M.STEEL, [join, Vector3(-0.25, under, _engine.z + 0.36), Vector3(-0.27, under, _engine.z + 0.6),
			Vector3(-0.27, under, _rear - 0.5), Vector3(-0.28, under, _rear - 0.28),
			Vector3(-0.28, 0.24, _rear), Vector3(-0.28, 0.27, _rear + 0.24)], 0.026)
	build.lathe(M.BRIGHT, PackedVector2Array([Vector2(0.026, -0.15), Vector2(0.06, -0.1), Vector2(0.06, 0.1),
			Vector2(0.026, 0.15)]), Vector3(-0.27, under, _engine.z + 1.05), Vector3(90, 0, 0))
	build.box(M.STEEL, Vector3(0.62, 0.13, 0.17), Vector3(-0.02, 0.28, _rear + 0.31), Vector3.ZERO, 0.045)
	for x: float in [-0.27, 0.23]:
		build.pipe(M.BRIGHT, [Vector3(x, 0.27, _rear + 0.38), Vector3(x, 0.27, _rear + 0.52)], 0.03, false, 20)
	_show(&"exhaust", build)
	var places := []
	for z in _BORES:
		places.append(head + Vector3(-0.012, 0.028, z))
	_bolt(&"exhaust", places, Vector3.LEFT)
	_bolt(&"exhaust", [Vector3(-0.02, 0.215, _rear + 0.31)], Vector3.DOWN)


func _make_steering() -> void:
	var at := Vector3(0.0, 0.45, _front + 0.12)
	var rack := _holder(&"steering_rack", at)
	var build := M.new()
	build.rod(M.ALLOY, 0.026, 0.52, Vector3.ZERO, Vector3(0, 0, 90))
	build.rod(M.ALLOY, 0.034, 0.09, Vector3(-0.19, 0.03, 0))
	for side: float in [-1.0, 1.0]:
		build.box(M.IRON, Vector3(0.04, 0.03, 0.08), Vector3(side * 0.13, -0.02, 0))
		for k in 5:
			build.rod(M.RUBBER, 0.03 - absf(k - 2) * 0.003, 0.012, Vector3(side * (0.27 + k * 0.015), 0, 0), Vector3(0, 0, 90))
	build.pipe(M.STEEL, [Vector3(-0.19, 0.06, 0.0), Vector3(-0.1, 0.09, 0.1), Vector3(0.0, 0.1, 0.22)], 0.011, false)
	_show(&"steering_rack", build)
	for i in 2:
		var tie := _pivot(rack, Vector3(_side(i) * 0.33, 0, 0))
		build = M.new()
		build.rod(M.STEEL, 0.009, 1.0, Vector3(0.5, 0, 0), Vector3(0, 0, 90), 12)
		build.rod(M.BLACK, 0.02, 0.035, Vector3(0.97, 0, 0))
		_show(&"steering_rack", build, tie)
		_tie_rods.append(tie)
	_bolt(&"steering_rack", [Vector3(-0.13, 0.005, -0.028), Vector3(-0.13, 0.005, 0.028),
			Vector3(0.13, 0.005, -0.028), Vector3(0.13, 0.005, 0.028)], Vector3.UP)


func _make_corner(i: int) -> void:
	var side := _side(i)
	# Built with +X pointing away from the car, then mirrored for the left side.
	var mirror := Transform3D(Basis.from_scale(Vector3(side, 1, 1)), Vector3.ZERO)
	var front := i < 2
	var hub := _pivot(self, car.wheels[i].position)
	_hubs.append(hub)
	var size := 0.16 if front else 0.145

	var disc_id := CarPartCatalog.corner("disc", i)
	var disc := _holder(disc_id, Vector3.ZERO, hub)
	var spinner := _pivot(disc)
	_discs.append(spinner)
	var build := M.new()
	build.place = mirror
	for x: float in [-0.066, -0.05]:
		build.ring(M.BRIGHT, size * 0.58, size, 0.007, Vector3(x, 0, 0), Vector3(0, 0, 90), 48)
	for k in 24:
		var way := Vector3(0, cos(TAU * k / 24.0), sin(TAU * k / 24.0))
		build.box(M.IRON, Vector3(0.01, size * 0.36, 0.004), Vector3(-0.058, 0, 0) + way * size * 0.78,
				Vector3(360.0 * k / 24.0, 0, 0), 0.001)
	build.rod(M.IRON, size * 0.56, 0.05, Vector3(-0.04, 0, 0), Vector3(0, 0, 90), 36)
	build.rod(M.STEEL, 0.032, 0.03, Vector3(-0.005, 0, 0), Vector3(0, 0, 90))
	_show(disc_id, build, spinner)
	_bolt(disc_id, [mirror * Vector3(-0.014, 0.055, 0)], mirror.basis * Vector3.RIGHT)

	var pads_id := CarPartCatalog.corner("pads", i)
	_holder(pads_id, Vector3.ZERO, hub)
	build = M.new()
	var toward := -1.0 if front else 1.0
	# Front calipers sit ahead of the axle, clear of the steering, and rear ones behind it.
	build.place = mirror * Transform3D(Basis(Vector3.RIGHT, 0.0 if toward > 0.0 else PI), Vector3.ZERO)
	var arc := PackedVector2Array()
	for k in 9:
		arc.append(Vector2.from_angle(lerpf(-0.55, 0.55, k / 8.0)) * (size + 0.022))
	for k in 9:
		arc.append(Vector2.from_angle(lerpf(0.55, -0.55, k / 8.0)) * size * 0.66)
	# The outline's X runs along the car, away from the axle.
	for x: float in [-0.087, -0.029]:
		build.prism(M.RED, arc, 0.026, Vector3(x, 0, 0), Vector3(0, -90, 0), 0.006)
	var bridge := PackedVector2Array()
	for k in 9:
		bridge.append(Vector2.from_angle(lerpf(-0.45, 0.45, k / 8.0)) * (size + 0.024))
	for k in 9:
		bridge.append(Vector2.from_angle(lerpf(0.45, -0.45, k / 8.0)) * (size + 0.006))
	build.prism(M.RED, bridge, 0.06, Vector3(-0.058, 0, 0), Vector3(0, -90, 0), 0.003)
	for x: float in [-0.071, -0.045]:
		build.box(M.BLACK, Vector3(0.007, 0.09, 0.05), Vector3(x, 0, size * 0.86), Vector3.ZERO, 0.002)
	for y: float in [-0.035, 0.035]:
		build.rod(M.STEEL, 0.02, 0.022, Vector3(-0.105, y, size * 0.86), Vector3(0, 0, 90))
	_show(pads_id, build)
	_bolt(pads_id, [mirror * Vector3(-0.1, 0.07, toward * size * 0.8),
			mirror * Vector3(-0.1, -0.07, toward * size * 0.8)], mirror.basis * Vector3.LEFT)

	var strut_id := CarPartCatalog.corner("strut", i)
	var top := car.wheels[i].position + Vector3(-side * 0.21, 0.44, 0.0)
	var strut := _holder(strut_id)
	var cap := _pivot(strut, top)
	_strut_tops.append(cap)
	build = M.new()
	build.rod(M.BLACK, 0.066, 0.016, Vector3(0, 0.0, 0))
	build.rod(M.IRON, 0.058, 0.012, Vector3(0, -0.03, 0))
	build.rod(M.BLACK, 0.024, 0.03, Vector3(0, 0.02, 0))
	_show(strut_id, build, cap)
	var damper := _pivot(strut)
	_dampers.append(damper)
	build = M.new()
	build.rod(M.BLACK, 0.026, 0.24, Vector3(0, 0.1, 0))
	build.rod(M.IRON, 0.062, 0.01, Vector3(0, 0.125, 0))
	build.rod(M.BRIGHT, 0.011, 0.2, Vector3(0, 0.3, 0), Vector3.ZERO, 14)
	build.box(M.IRON, Vector3(0.05, 0.07, 0.06), Vector3(0, -0.01, 0))
	_show(strut_id, build, damper)
	var spring := _pivot(strut)
	_coils.append(spring)
	build = M.new()
	build.coil(M.RED, 0.052, 0.0065, 0.25, 6.5)
	_show(strut_id, build, spring)
	var places := []
	for k in 3:
		places.append(top + Vector3(cos(TAU * k / 3.0), 0, sin(TAU * k / 3.0)) * 0.05 + Vector3(0, 0.008, 0))
	_bolt(strut_id, places, Vector3.UP)

	var arm_id := CarPartCatalog.corner("arm", i)
	var arm_at := car.wheels[i].position + Vector3(-side * (_track - 0.36), -0.13, 0.0)
	var arm := _holder(arm_id, arm_at)
	var swing := _pivot(arm)
	_arms.append(swing)
	build = M.new()
	for z: float in [-0.14, 0.14]:
		build.pipe(M.IRON, [Vector3(0, 0, z), Vector3(0.45, 0, z * 0.75), Vector3(1.0, 0, 0)], 0.015)
		build.rod(M.RUBBER, 0.024, 0.05, Vector3(0, 0, z), Vector3(90, 0, 0))
	build.box(M.IRON, Vector3(0.12, 0.012, 0.2), Vector3(0.45, 0, 0))
	build.rod(M.BLACK, 0.024, 0.04, Vector3(0.98, 0.01, 0))
	_show(arm_id, build, swing)
	# The upright that everything at this wheel bolts to.
	var upright := _pivot(hub)
	build = M.new()
	build.place = mirror
	build.box(M.IRON, Vector3(0.035, 0.22, 0.05), Vector3(-0.115, -0.01, 0))
	build.rod(M.IRON, 0.045, 0.05, Vector3(-0.1, 0, 0), Vector3(0, 0, 90))
	if front:
		build.box(M.IRON, Vector3(0.025, 0.03, 0.13), Vector3(-0.12, 0.03, 0.065))
	_show(arm_id, build, upright)
	_bolt(arm_id, [Vector3(0, 0.024, -0.14), Vector3(0, 0.024, 0.14), Vector3(side * 0.02, 0.024, 0.0)], Vector3.UP)

	_adopt_wheel(i, hub, mirror)


# Uses the car's own rim and tyre as the wheel part, and hides the brakes that came with them.
func _adopt_wheel(i: int, hub: Node3D, mirror: Transform3D) -> void:
	var id := CarPartCatalog.corner("wheel", i)
	_holder(id, Vector3.ZERO, hub)
	for mesh: MeshInstance3D in car.wheels[i].find_children("*", "MeshInstance3D", true, false):
		var label := String(mesh.name).to_lower()
		if "disc" in label or "brake" in label or "caliper" in label or "pad" in label:
			hidden_meshes.append(mesh)
			mesh.hide()
		else:
			meshes[id].append(mesh)
	var places := []
	for k in 5:
		places.append(mirror * Vector3(0.03, cos(TAU * k / 5.0) * 0.05, sin(TAU * k / 5.0) * 0.05))
	_bolt(id, places, mirror.basis * Vector3.RIGHT)


static func _dir(angle: float) -> Vector3:
	return Vector3(cos(angle), sin(angle), 0.0)

#endregion
