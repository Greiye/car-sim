class_name StreetCarSkidMarks
extends MultiMeshInstance3D
## Rubber left on the ground by skidding wheels. The oldest marks go first.

const MIN_LENGTH := 0.25
## A longer gap than this means the car was moved, so the mark is broken.
const MAX_LENGTH := 2.0
const LIFT := 0.02

## A StreetCar3D or a SimCar3D.
@export var car: PhysicsBody3D
@export var wheels: Array[Node3D]
@export var width := 0.22
@export var color := Color(0.03, 0.03, 0.035)
@export_range(0.0, 1.0) var opacity := 0.6
## How many pieces of mark to keep. At speed a piece is about half a metre.
@export var max_pieces := 1200

var _next := 0
# The end of each wheel's current mark, or null when that wheel is not marking.
var _ends: Array = []


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	process_physics_priority = 1
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3.ONE * -50000.0, Vector3.ONE * 100000.0)
	_ends.resize(wheels.size())

	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.roughness = 1.0
	var piece := PlaneMesh.new()
	piece.size = Vector2.ONE
	piece.material = material
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = piece
	multimesh.instance_count = max_pieces
	multimesh.visible_instance_count = 0


func clear() -> void:
	multimesh.visible_instance_count = 0
	_next = 0
	_ends.fill(null)


func _physics_process(_delta: float) -> void:
	var can_mark: bool = car.surface != StreetCarTuning.Surface.GRASS
	for i in wheels.size():
		var skid: float = car.wheel_skid(wheels[i])
		var hit := _ground_under(wheels[i]) if can_mark and skid > 0.05 else {}
		if hit.is_empty():
			_ends[i] = null
			continue
		var here: Vector3 = hit.position + hit.normal * LIFT
		if _ends[i] == null:
			_ends[i] = here
			continue
		var length := here.distance_to(_ends[i])
		if length < MIN_LENGTH:
			continue
		if length < MAX_LENGTH:
			_add_piece(_ends[i], here, hit.normal, skid)
		_ends[i] = here


func _add_piece(from: Vector3, to: Vector3, normal: Vector3, skid: float) -> void:
	var along := to - from
	var side := normal.cross(along).normalized() * width
	var placed := Transform3D(Basis(side, normal, along), (from + to) / 2.0)
	multimesh.set_instance_transform(_next, placed)
	multimesh.set_instance_color(_next, Color(color, opacity * lerpf(0.35, 1.0, skid)))
	multimesh.visible_instance_count = maxi(multimesh.visible_instance_count, _next + 1)
	_next = (_next + 1) % max_pieces


func _ground_under(wheel: Node3D) -> Dictionary:
	var from := wheel.global_position + Vector3.UP * 0.3
	var query := PhysicsRayQueryParameters3D.create(
			from, from + Vector3.DOWN * 1.2, car.collision_mask, [car.get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(query)
