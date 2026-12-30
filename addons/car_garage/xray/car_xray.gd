class_name CarXray
extends Node
## Lets you see through a car's body to its parts, coloured by condition.
## Add it as a child of a SimCar3D and set `mode`. It works parked or driving.

signal mode_changed(mode: Mode)

enum Mode {
	OFF, ## The car as it normally looks.
	BODY, ## See through the body and wheels to the parts.
	DEEP, ## See through the engine and gearbox casings as well.
}

const GLASS := preload("xray_glass.gdshader")
const OVERLAY := preload("part_overlay.gdshader")
const GOOD := Color(0.15, 0.95, 0.55)
const WORN := Color(1.0, 0.72, 0.1)
const BAD := Color(1.0, 0.16, 0.12)

@export var mode := Mode.OFF:
	set(value):
		if value == mode:
			return
		var opening := mode == Mode.OFF
		mode = value
		if is_node_ready():
			refresh()
			if opening:
				_sweep()
		mode_changed.emit(mode)
@export var body_tint := Color(0.25, 0.65, 1.0)
## Shows where missing parts go. The garage turns this on.
var show_missing := false:
	set(value):
		show_missing = value
		refresh()
var selected := &"":
	set(value):
		if value != selected:
			selected = value
			refresh()
var hovered := &"":
	set(value):
		if value != hovered:
			hovered = value
			refresh()
## A missing part being fitted right now. It is drawn solid.
var handling := &"":
	set(value):
		if value != handling:
			handling = value
			refresh()

var car: SimCar3D
var rig: CarPartsRig
var condition: CarCondition

var _body: Array[MeshInstance3D] = []
var _own_looks: Dictionary[MeshInstance3D, Material] = {}
var _shadows: Dictionary[MeshInstance3D, int] = {}
var _body_glass: ShaderMaterial
# Seats, trim and floor are drawn fainter, so they do not hide the parts.
var _cabin_glass: ShaderMaterial
var _overlays: Dictionary[StringName, ShaderMaterial] = {}
var _glasses: Dictionary[StringName, ShaderMaterial] = {}
var _tween: Tween


func _ready() -> void:
	car = get_parent() as SimCar3D
	if car == null:
		push_error("CarXray must be a child of a SimCar3D.")
		return
	if not car.is_node_ready():
		await car.ready
	condition = CarCondition.of(car)
	if condition == null:
		condition = CarCondition.new()
		condition.name = "Condition"
		car.add_child(condition)
	rig = CarPartsRig.attach(car)
	_find_body()
	_body_glass = _glass(body_tint)
	_cabin_glass = _glass(body_tint)
	_cabin_glass.set_shader_parameter(&"edge", 0.09)
	_cabin_glass.set_shader_parameter(&"fill", 0.002)
	for id in condition.catalog:
		_overlays[id] = ShaderMaterial.new()
		_overlays[id].shader = OVERLAY
		_glasses[id] = _glass(GOOD)
		_glasses[id].set_shader_parameter(&"edge", 0.42 if id.begins_with("wheel_") else 0.8)
	condition.part_changed.connect(func(_id: StringName) -> void: refresh())
	refresh()
	if mode != Mode.OFF:
		_sweep()


static func of(target: Node) -> CarXray:
	for child in target.get_children():
		if child is CarXray:
			return child
	return null


## Green when good, amber when worn and red when bad.
static func colour_of(health: float) -> Color:
	if health > 0.6:
		return WORN.lerp(GOOD, (health - 0.6) / 0.3) if health < 0.9 else GOOD
	return BAD.lerp(WORN, maxf(0.0, health - 0.2) / 0.4)


func cycle() -> void:
	mode = wrapi(mode + 1, 0, Mode.size()) as Mode


func body_meshes() -> Array[MeshInstance3D]:
	return _body


## True when a part is drawn as glass, so clicks should reach what is behind it.
func is_glass(id: StringName) -> bool:
	if mode == Mode.OFF or id == selected:
		return false
	if id.begins_with("wheel_"):
		return true
	return id in CarPartsRig.CASINGS and (mode == Mode.DEEP or selected in CarPartsRig.INSIDE)


## Redraws every part. Called whenever something changes.
func refresh() -> void:
	if rig == null or _body_glass == null:
		return
	var on := mode != Mode.OFF
	for mesh in _body:
		if is_instance_valid(mesh):
			mesh.material_override = _own_looks[mesh] if not on else _cabin_glass if _is_cabin(mesh) else _body_glass
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if on \
					else _shadows[mesh] as GeometryInstance3D.ShadowCastingSetting
	for id in condition.catalog:
		_draw_part(id, on)


func _draw_part(id: StringName, on: bool) -> void:
	var fitted := condition.is_fitted(id) or id == handling
	var health := condition.condition(id)
	var picked := id == selected or id == hovered
	var shown := fitted or show_missing
	var glass := _glasses[id]
	var overlay := _overlays[id]
	var look: Material = null
	if not fitted:
		glass.set_shader_parameter(&"tint", Color(1.0, 0.8, 0.25) if picked else Color(0.35, 0.7, 1.0))
		glass.set_shader_parameter(&"pulse", 0.8 if id == selected else 0.0)
		glass.set_shader_parameter(&"fill", 0.05 if picked else 0.015)
		look = glass
	elif on and is_glass(id):
		glass.set_shader_parameter(&"tint", Color(1.0, 0.8, 0.25) if picked else colour_of(health))
		glass.set_shader_parameter(&"pulse", 0.0)
		glass.set_shader_parameter(&"fill", 0.012)
		look = glass
	overlay.set_shader_parameter(&"wear", clampf(1.0 - health / 0.85, 0.0, 1.0))
	overlay.set_shader_parameter(&"glow", colour_of(health))
	overlay.set_shader_parameter(&"glow_amount", 0.75 if on else 0.0)
	overlay.set_shader_parameter(&"mark_amount", (1.0 if id == selected else 0.6) if picked else 0.0)
	for mesh: MeshInstance3D in rig.meshes[id]:
		if not is_instance_valid(mesh):
			continue
		if not _own_looks.has(mesh):
			_own_looks[mesh] = mesh.material_override
		mesh.visible = shown
		mesh.material_override = look if look else _own_looks[mesh]
		mesh.material_overlay = null if look or not (on or picked or health < 0.85) else overlay


# Everything the car draws that is not one of the garage's parts.
func _find_body() -> void:
	var parts := {}
	for id in rig.meshes:
		for mesh: MeshInstance3D in rig.meshes[id]:
			parts[mesh] = true
	for mesh: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		if parts.has(mesh) or rig.is_ancestor_of(mesh) or mesh in rig.hidden_meshes:
			continue
		_body.append(mesh)
		_own_looks[mesh] = mesh.material_override
		_shadows[mesh] = mesh.cast_shadow


static func _is_cabin(mesh: MeshInstance3D) -> bool:
	var label := String(mesh.name)
	return label.begins_with("Interior") or label.contains("Underside") or label.contains("HoodInterior")


func _glass(tint: Color) -> ShaderMaterial:
	var made := ShaderMaterial.new()
	made.shader = GLASS
	made.set_shader_parameter(&"tint", tint)
	return made


func _sweep() -> void:
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_method(_set_sweep, 0.0, 1.0, 0.9)


func _set_sweep(share: float) -> void:
	for glass: ShaderMaterial in [_body_glass, _cabin_glass]:
		_sweep_glass(glass, share)


func _sweep_glass(glass: ShaderMaterial, share: float) -> void:
	glass.set_shader_parameter(&"sweep", share)
	glass.set_shader_parameter(&"nose", car.to_global(Vector3(0, 0, car.wheels[0].position.z - 1.0)))
	glass.set_shader_parameter(&"way", car.global_basis.z)
	glass.set_shader_parameter(&"reach", car.wheels[2].position.z - car.wheels[0].position.z + 2.0)
