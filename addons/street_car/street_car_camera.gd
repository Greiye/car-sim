class_name StreetCarCamera
extends Camera3D
## Optional chase camera. Set target to the car; it need not be the car's child.

## A StreetCar3D or a SimCar3D.
@export var target: PhysicsBody3D
@export var distance := 6.4
@export var height := 2.75
@export var follow_speed := 5.5
@export var base_fov := 56.0
## Extra field of view at top speed.
@export var speed_fov := 13.0

var _yaw := 0.0


func _ready() -> void:
	top_level = true
	process_physics_priority = 1
	if target:
		snap()


## Jumps straight behind the car. Call it after StreetCar3D.reset_to().
func snap() -> void:
	_yaw = target.global_rotation.y
	_place(1.0)
	reset_physics_interpolation()


func _physics_process(delta: float) -> void:
	if target:
		_place(1.0 - exp(-follow_speed * delta))


func _place(weight: float) -> void:
	var car_yaw := target.global_rotation.y
	var goal := car_yaw
	if absf(target.speed) > 4.0:
		# Look partly where the car is going, so slides show.
		var travel: Vector3 = target.velocity * signf(target.speed)
		goal += angle_difference(car_yaw, atan2(-travel.x, -travel.z)) * 0.45
	_yaw = lerp_angle(_yaw, goal, weight)
	var pace := clampf(target.speed / target.top_speed, 0.0, 1.0) if target.tuning else 0.0
	var ahead := Vector3(-sin(_yaw), 0.0, -cos(_yaw))
	var ground := target.global_position
	look_at_from_position(ground - ahead * (distance + pace * 1.2) + Vector3.UP * height,
			ground + ahead * 6.0 + Vector3.UP * 1.15)
	fov = lerpf(fov, base_fov + pace * speed_fov, weight)
