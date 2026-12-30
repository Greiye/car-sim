class_name StreetCarTuning
extends Resource
## Handling numbers for a street car. The defaults are the Prompt Street car.
## Units are metres, seconds and radians.

enum Surface { GRASS, PAVEMENT, ROAD }

@export_group("Engine and brakes")
## Speed at which engine pull reaches zero. Drag settles the car a little below it.
@export var top_speed := 31.0
@export var acceleration := 14.0
@export var braking := 21.0
@export var reverse_acceleration := 7.0
@export var reverse_top_speed := 8.0
## Pull while the throttle is stopping a car that is rolling backwards.
@export var reverse_recovery := 18.0
## Slowdown with no pedal pressed.
@export var coast_braking := 1.6
@export var handbrake_braking := 6.0
## Slowdown per m/s of speed.
@export var drag := 0.06

@export_group("Grip and steering")
## Sideways grip on dry road.
@export var grip := 17.0
@export_range(0.0, 1.0) var handbrake_grip := 0.5
## Low-speed turning circle radius at full lock.
@export var turn_radius := 5.2
## How quickly the wheels follow the input, in full locks per second.
@export var steer_speed := 6.0
## Turn-rate limit as a multiple of grip. Above 1 lets the car slide.
@export var turn_limit := 1.12
@export var handbrake_turn_limit := 2.3
## How quickly sideways sliding dies out while the tyres have grip to spare.
@export var slide_recovery := 9.0

@export_group("Drift")
## On: tapping the brake while turning starts a drift. The throttle keeps it going.
@export var brake_to_drift := false
## Below this speed the brake only brakes.
@export var drift_min_speed := 11.0
## Grip left in a drift. More throttle uses more of it up, so it widens the angle.
@export_range(0.0, 1.0) var drift_grip := 0.5
@export var drift_turn_limit := 1.9

@export_group("Surfaces")
@export var pavement_grip := 0.92
@export var pavement_drag := 0.1
@export var grass_grip := 0.68
@export var grass_drag := 0.55


func surface_grip(surface: Surface) -> float:
	match surface:
		Surface.PAVEMENT: return pavement_grip
		Surface.GRASS: return grass_grip
	return 1.0


func surface_drag(surface: Surface) -> float:
	match surface:
		Surface.PAVEMENT: return pavement_drag
		Surface.GRASS: return grass_drag
	return 0.0
