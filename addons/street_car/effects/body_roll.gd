class_name StreetCarBodyRoll
extends Node3D
## Leans whatever is under this node in corners and pitches it under braking.
## It only moves the model. The handling and collision do not change.

const MAX_ACCELERATION := 22.0

@export var car: StreetCar3D
## Degrees of lean for each m/s² of cornering.
@export var roll := 0.28
## Degrees of pitch for each m/s² of braking or acceleration.
@export var pitch := 0.14
@export var stiffness := 110.0
## Lower values let the body rock for longer.
@export var damping := 13.0

var _last_velocity := Vector3.ZERO
var _lean := Vector2.ZERO
var _lean_speed := Vector2.ZERO


func _ready() -> void:
	# Run after the car, so the lean uses this tick's movement.
	process_physics_priority = 1


func _physics_process(delta: float) -> void:
	var push := (car.velocity - _last_velocity) / delta
	_last_velocity = car.velocity
	push.y = 0.0
	push = (car.global_basis.inverse() * push).limit_length(MAX_ACCELERATION)
	if not car.is_on_floor():
		push = Vector3.ZERO
	var target := Vector2(-push.z * pitch, push.x * roll)
	_lean_speed += ((target - _lean) * stiffness - _lean_speed * damping) * delta
	_lean += _lean_speed * delta
	rotation = Vector3(deg_to_rad(_lean.x), 0.0, deg_to_rad(_lean.y))
