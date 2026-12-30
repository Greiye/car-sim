class_name SimCarTuning
extends Resource
## Numbers for the simulation car. The defaults are a 150 hp rear-wheel-drive saloon.
## The cars folder has a sports car, a muscle car, a rally car and a front-drive hatchback.
## Units are SI: kilograms, metres, newtons and newton metres.

@export_group("Body")
@export var mass := 1250.0
## Height of the centre of mass above the ground. Lower means less roll.
@export var mass_height := 0.5
## Share of the weight on the front wheels.
@export_range(0.3, 0.7) var front_weight := 0.53
## Resistance to pitching, turning and rolling, in kg m².
@export var inertia := Vector3(1800.0, 2000.0, 520.0)
## Drag coefficient times frontal area, in m².
@export var drag_area := 0.68
## Lift coefficient times area. Above 0 presses the car down at speed.
@export var downforce_area := 0.0

@export_group("Suspension")
@export var front_spring := 32000.0
@export var rear_spring := 29000.0
## Damping while the wheel moves up.
@export var bump_damping := 2100.0
## Damping while the wheel moves down.
@export var rebound_damping := 3200.0
## A stiffer front bar gives understeer. A stiffer rear bar gives oversteer.
@export var front_anti_roll := 14000.0
@export var rear_anti_roll := 7000.0
## How far a wheel can rise from its resting place before the bump stop.
@export var bump_travel := 0.1

@export_group("Tyres")
@export var front_grip := 1.05
@export var rear_grip := 1.08
## Sideways slip with the most grip, as the tangent of the slip angle.
@export var peak_slip_angle := 0.14
## Wheelspin or lock-up with the most grip, as a share of road speed.
@export var peak_slip_ratio := 0.1
## Shape past the peak. 1 keeps all the grip, 1.4 keeps 81% and 1.6 keeps 59%.
@export_range(1.0, 1.9) var falloff := 1.4
## Grip lost each time the load on a tyre doubles.
@export var load_sensitivity := 0.1
## Distance a tyre rolls while it builds up force.
@export var relaxation := 0.3
@export var wheel_radius := 0.353
@export var wheel_inertia := 1.2
@export var rolling_resistance := 0.013

@export_group("Surfaces")
@export var pavement_grip := 0.92
@export var grass_grip := 0.55
@export var grass_rolling_resistance := 0.07

@export_group("Engine")
@export var peak_torque := 240.0
@export var peak_torque_rpm := 4200.0
## Optional. Share of peak torque (0 to 1) from 0 rpm to the redline.
@export var torque_curve: Curve
@export var idle_rpm := 850.0
@export var redline_rpm := 6800.0
@export var engine_inertia := 0.16
## Engine braking at the redline.
@export var engine_drag := 55.0

@export_group("Transmission")
@export var gear_ratios := PackedFloat32Array([3.6, 2.12, 1.45, 1.1, 0.87])
@export var reverse_ratio := 3.4
@export var final_drive := 3.9
@export var shift_time := 0.22
@export var clutch_torque := 480.0
## 0 is rear-wheel drive, 1 is front-wheel drive and 0.4 is a typical four-wheel drive.
@export_range(0.0, 1.0) var front_drive := 0.0
## Limited-slip differential: 0 is open and 1 is nearly locked.
@export_range(0.0, 1.0) var diff_lock := 0.35

@export_group("Brakes and steering")
## Total for all four wheels with the pedal fully down.
@export var brake_torque := 5600.0
@export_range(0.0, 1.0) var front_brake_share := 0.66
## For each rear wheel.
@export var handbrake_torque := 1800.0
@export var max_steer_degrees := 34.0
## Full locks per second.
@export var steer_speed := 3.5


func surface_grip(surface: StreetCarTuning.Surface) -> float:
	match surface:
		StreetCarTuning.Surface.PAVEMENT: return pavement_grip
		StreetCarTuning.Surface.GRASS: return grass_grip
	return 1.0


## Full-throttle torque at the crankshaft.
func torque_at(rpm: float) -> float:
	if torque_curve:
		return peak_torque * torque_curve.sample_baked(clampf(rpm / redline_rpm, 0.0, 1.0))
	var span := peak_torque_rpm if rpm < peak_torque_rpm else redline_rpm - peak_torque_rpm
	var away := (rpm - peak_torque_rpm) / span
	return peak_torque * maxf(0.0, 1.0 - 0.3 * away * away)


## Gear 0 is neutral and -1 is reverse.
func total_ratio(gear: int) -> float:
	if gear == 0:
		return 0.0
	if gear < 0:
		return -reverse_ratio * final_drive
	return gear_ratios[gear - 1] * final_drive
