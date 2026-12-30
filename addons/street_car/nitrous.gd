class_name Nitrous
extends Node
## A tank of extra power for either car. Hold car_nitrous to use it. Sliding refills it.

@export var car: PhysicsBody3D
## Engine pull while it is running, as a multiple of normal.
@export_range(1.0, 3.0) var strength := 1.6
## Seconds that a full tank lasts.
@export var duration := 3.0
## Seconds of hard sliding that fill an empty tank. 0 never refills it.
@export var refill_time := 5.0
## Slides slower than this, in m/s, do not count.
@export var refill_min_speed := 8.0

## How full the tank is, 0 to 1.
var charge := 1.0
## Set this from code when the car's player_controlled is off.
var nitrous_input := false
var active := false


func _ready() -> void:
	# Run before the car, so the power arrives in the same tick.
	process_physics_priority = -1


func _physics_process(delta: float) -> void:
	if car.player_controlled:
		nitrous_input = Input.is_action_pressed(&"car_nitrous")
	active = nitrous_input and charge > 0.0 and car.throttle_input > 0.0
	car.power_boost = strength if active else 1.0
	if active:
		charge = maxf(0.0, charge - delta / duration)
	elif refill_time > 0.0 and car.speed > refill_min_speed:
		charge = minf(1.0, charge + car.skid * delta / refill_time)
