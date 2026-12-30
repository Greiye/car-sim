class_name StreetCarTyreSmoke
extends CPUParticles3D
## Smoke from one wheel while the tyres skid. On grass it turns to dust.

## A StreetCar3D or a SimCar3D.
@export var car: PhysicsBody3D
@export var smoke_color := Color(0.85, 0.86, 0.88)
@export var dust_color := Color(0.5, 0.42, 0.3)
## Optional. The wheel that makes this smoke. Without it, the whole car does.
@export var wheel: Node3D
## Skid level, 0 to 1, at which smoke starts.
@export_range(0.0, 1.0) var threshold := 0.15


func _ready() -> void:
	process_physics_priority = 1


func _physics_process(_delta: float) -> void:
	var skid: float = car.wheel_skid(wheel) if wheel else car.skid
	emitting = skid > threshold
	if not emitting:
		return
	var on_grass: bool = car.surface == StreetCarTuning.Surface.GRASS
	color = dust_color if on_grass else smoke_color
	color.a = lerpf(0.25, 0.7, skid)
