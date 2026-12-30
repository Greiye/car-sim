class_name DemoArea
extends Node3D
## A city block with a road round it, built from Poly Haven models. See demo/CREDITS.md.

const MODELS := "res://demo/area/models/%s.gltf"
const GROUND := "res://demo/area/ground/%s_%s.jpg"
## Half the size of the road square, and of the block in the middle.
const ROAD := 60.0
const BLOCK := Vector2(31.0, 22.0)
const BLOCK_CENTER := Vector3(0, 0, -5)
const KERB := 0.12


func _ready() -> void:
	_lay_ground()
	_put_up_buildings()
	_line_the_street()
	_paint_lines()
	_scatter_loose_things()


func _lay_ground() -> void:
	var asphalt := surface("clean_asphalt", 0.2, Color(0.95, 0.95, 1.0))
	var paving := surface("concrete_pavement", 0.4)
	var grass := surface("leafy_grass", 0.25, Color(0.5, 0.62, 0.42))
	block(Vector3(0, -0.6, 0), Vector3(500, 1, 500), grass, StreetCar3D.GRASS_GROUP)
	block(Vector3(0, -0.54, 0), Vector3(134, 1, 134), paving, StreetCar3D.PAVEMENT_GROUP)
	block(Vector3(0, -0.5, 0), Vector3(ROAD * 2, 1, ROAD * 2), asphalt)
	block(BLOCK_CENTER + Vector3(0, KERB - 0.5, 0), Vector3(BLOCK.x * 2, 1, BLOCK.y * 2),
			paving, StreetCar3D.PAVEMENT_GROUP)
	block(Vector3(-46, 0, 0), Vector3(7, 0.5, 14), paving, &"", Vector3(10, 0, 0))


func _put_up_buildings() -> void:
	var plain := StandardMaterial3D.new()
	plain.albedo_color = Color(0.06, 0.065, 0.07)
	block(BLOCK_CENTER + Vector3(0, 6.7 + KERB, 0), Vector3(53.8, 13.4, 35.8), plain)
	var front: PackedScene = load(MODELS % "apartments_front")
	for side in 4:
		var turn := side * PI / 2.0
		var out := 18.0 if side % 2 == 0 else 27.0
		var pieces := 3 if side % 2 == 0 else 2
		for i in pieces:
			var piece := front.instantiate() as Node3D
			var along := (i - (pieces - 1) / 2.0) * 18.0
			piece.position = BLOCK_CENTER + Vector3.UP * KERB \
					+ Vector3(along, 0, out).rotated(Vector3.UP, turn)
			piece.rotation.y = turn
			add_child(piece)


func _line_the_street() -> void:
	for i in 7:
		var at := -54.0 + i * 18.0
		for side in 4:
			var turn := side * PI / 2.0
			prop("street_lamp_01", Vector3(at, -0.04, 62).rotated(Vector3.UP, turn), turn, 1.4,
					Vector3(0.3, 5, 0.3))
			var far := 70.0 + 5.0 * sin(i * 5.1 + side)
			var spot := Vector3(at + 9.0 + 3.0 * sin(i * 2.3 + side * 4.0), -0.1, far)
			prop("jacaranda_tree", spot.rotated(Vector3.UP, turn), i * 1.7 + side, 0.9,
					Vector3(0.7, 6, 0.7))
	for i in 14:
		prop("concrete_road_barrier", Vector3(-15 + i * 1.62, 0, -50), 0.0)
	for i in 3:
		prop("covered_car", Vector3(-12 + i * 9.0, 0, 20.5), PI / 2.0)
	for x in [-29.5, 29.5]:
		prop("fire_hydrant", Vector3(x, KERB, 15.5), 0.0)
		prop("utility_box_01", Vector3(x, KERB, -10), PI / 2.0 * signf(x))


func _paint_lines() -> void:
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color(0.8, 0.8, 0.76)
	paint.roughness = 0.7
	var dash := BoxMesh.new()
	dash.size = Vector3(0.14, 0.01, 2.4)
	dash.material = paint
	var places: Array[Transform3D] = []
	for side in 4:
		var turn := Basis(Vector3.UP, side * PI / 2.0)
		for i in 15:
			places.append(Transform3D(turn, turn * Vector3(45, 0.001, -42 + i * 6)))
		# An unbroken line along the edge of the road.
		for i in 49:
			places.append(Transform3D(turn, turn * Vector3(59.2, 0.001, -57.6 + i * 2.4)))
	var lines := MultiMesh.new()
	lines.transform_format = MultiMesh.TRANSFORM_3D
	lines.mesh = dash
	lines.instance_count = places.size()
	for i in places.size():
		lines.set_instance_transform(i, places[i])
	var node := MultiMeshInstance3D.new()
	node.multimesh = lines
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)


func _scatter_loose_things() -> void:
	var tyre := CylinderShape3D.new()
	tyre.radius = 0.3
	tyre.height = 0.17
	for stack in 5:
		for i in 4:
			loose("old_tyre", Vector3(36 + stack * 0.75, 0.1 + i * 0.18, -34), tyre, 9.0,
					Basis(Vector3.RIGHT, PI / 2.0))
	var crate := BoxShape3D.new()
	crate.size = Vector3(0.75, 0.64, 1.62)
	for i in 9:
		loose("wooden_crate_02", Vector3(36 + (i % 3), 0.33 + (i / 3) * 0.65, -20), crate, 25.0,
				Basis.from_scale(Vector3.ONE * 1.4))


## A ground material laid in world space, so blocks of any size match up.
func surface(texture: String, tiles_per_metre: float, tint := Color.WHITE) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = tint
	material.albedo_texture = load(GROUND % [texture, "diffuse"])
	material.normal_enabled = true
	material.normal_texture = load(GROUND % [texture, "nor_gl"])
	material.roughness_texture = load(GROUND % [texture, "rough"])
	material.uv1_triplanar = true
	material.uv1_world_triplanar = true
	material.uv1_scale = Vector3.ONE * tiles_per_metre
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return material


func block(at: Vector3, size: Vector3, material: Material, group := &"",
		degrees := Vector3.ZERO) -> void:
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	mesh.mesh.size = size
	mesh.material_override = material
	var body := solid(at, size)
	body.rotation_degrees = degrees
	if group:
		body.add_to_group(group)
	body.add_child(mesh)


## A fixed model. It collides as a box of the given size, or as its own outline.
func prop(model: String, at: Vector3, turn: float, size := 1.0, box := Vector3.ZERO) -> void:
	var looks := (load(MODELS % model) as PackedScene).instantiate() as Node3D
	looks.scale = Vector3.ONE * size
	var middle := Vector3(0, box.y / 2.0, 0)
	if box == Vector3.ZERO:
		var mesh := looks.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		box = mesh.get_aabb().size * size
		middle = mesh.get_aabb().get_center() * size
	var body := solid(at, box, middle)
	body.rotation.y = turn
	body.add_child(looks)


func solid(at: Vector3, size: Vector3, middle := Vector3.ZERO) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	shape.position = middle
	body.position = at
	body.add_child(shape)
	add_child(body)
	return body


func loose(model: String, at: Vector3, shape: Shape3D, weight: float, looks_basis: Basis) -> void:
	var body := RigidBody3D.new()
	var outline := CollisionShape3D.new()
	outline.shape = shape
	var looks := (load(MODELS % model) as PackedScene).instantiate() as Node3D
	looks.basis = looks_basis
	body.position = at
	body.mass = weight
	body.add_child(outline)
	body.add_child(looks)
	add_child(body)
