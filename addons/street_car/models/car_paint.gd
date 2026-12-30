@tool
class_name CarPaint
extends Node3D
## Paints the car model below it. Each car gets its own colours.

@export var color := Color(0.6, 0.02, 0.03):
	set(value):
		color = value
		_paint()
## Lower panels, mirrors and trim.
@export var trim_color := Color(0.02, 0.02, 0.025):
	set(value):
		trim_color = value
		_paint()
## 0 is plain paint and 1 is metal flake.
@export_range(0.0, 1.0) var metallic := 0.35:
	set(value):
		metallic = value
		_paint()

var _paints := {}


func _ready() -> void:
	for node: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		for i in node.mesh.get_surface_count():
			var source := node.mesh.surface_get_material(i) as StandardMaterial3D
			if source == null or not source.resource_name.begins_with("Paint"):
				continue
			var part := source.resource_name.substr(0, 7)
			if part not in _paints:
				var paint := source.duplicate() as StandardMaterial3D
				paint.albedo_texture = null
				paint.metallic_texture = null
				paint.roughness_texture = null
				paint.normal_enabled = false
				paint.roughness = 0.3
				paint.clearcoat_enabled = true
				paint.clearcoat = 1.0
				paint.clearcoat_roughness = 0.04
				_paints[part] = paint
			node.set_surface_override_material(i, _paints[part])
	_paint()


func _paint() -> void:
	for part: String in _paints:
		_paints[part].albedo_color = color if part == "Paint 1" else trim_color
		_paints[part].metallic = metallic
