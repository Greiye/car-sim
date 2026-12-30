class_name StreetCarSim
extends RefCounted
## The car's driving maths on a flat plane, with no nodes or collisions.
## x is east, y is north and heading is counter-clockwise from east.
## StreetCar3D wraps this. Use it directly for a 2D game or a server.

var tuning := StreetCarTuning.new()
var velocity := Vector2.ZERO
var heading := 0.0
## Current wheel position, -1 (full right) to 1 (full left).
var steer := 0.0
var forward_speed := 0.0
## Sideways speed, positive to the left.
var side_speed := 0.0
## Extra engine pull, for nitrous. 1 is none.
var power_boost := 1.0
var drifting := false

var _drift_time := 0.0


## Advances heading and velocity by delta. The caller moves the car.
## steer_input is 1 for left and -1 for right. grip_scale is the weather: 1 dry, 0.62 snow.
func step(delta: float, steer_input: float, throttle: float, brake: float, handbrake: bool,
		surface := StreetCarTuning.Surface.ROAD, grip_scale := 1.0) -> void:
	var t := tuning
	var grip := t.grip * grip_scale * t.surface_grip(surface)
	if handbrake:
		grip *= t.handbrake_grip
	var traction := 0.3 + 0.7 * grip_scale

	_split_velocity()
	_update_drift(delta, steer_input, throttle, brake)
	if drifting and not handbrake:
		grip *= lerpf(0.85, t.drift_grip, throttle)
	var speed := absf(forward_speed)
	steer = move_toward(steer, steer_input, t.steer_speed * delta)
	var limit := t.handbrake_turn_limit if handbrake else t.turn_limit
	if drifting and not handbrake:
		limit = t.drift_turn_limit
	var turn_rate := minf(speed / t.turn_radius, grip * limit / maxf(speed, 4.0))
	heading += steer * turn_rate * signf(forward_speed) * delta

	var accel := 0.0
	if throttle > 0.0:
		var pull := t.reverse_recovery
		if forward_speed >= -0.5:
			pull = t.acceleration * power_boost
			pull *= 1.0 - pow(speed / (t.top_speed * sqrt(power_boost)), 1.6)
		accel += throttle * pull * traction
	if brake > 0.0:
		if forward_speed > 0.5:
			accel -= brake * t.braking * traction
		elif forward_speed > -t.reverse_top_speed:
			accel -= brake * t.reverse_acceleration
	var rolling := clampf(forward_speed, -1.0, 1.0)
	accel -= forward_speed * (t.drag + t.surface_drag(surface))
	if handbrake:
		accel -= rolling * t.handbrake_braking
	if throttle <= 0.0 and brake <= 0.0:
		accel -= rolling * t.coast_braking

	# The nose has turned but the car still travels the old way; the tyres close the gap.
	_split_velocity()
	forward_speed += accel * delta
	var max_change := grip * 1.25 * delta
	side_speed += clampf(-side_speed * t.slide_recovery * delta, -max_change, max_change)
	if absf(side_speed) > 2.2:
		forward_speed -= signf(forward_speed) * absf(side_speed) * 0.5 * delta
	velocity = Vector2(forward_speed, side_speed).rotated(heading)


# A drift starts on a tap of the brake in a corner. It ends when the car is straight again,
# slow, or off the throttle.
func _update_drift(delta: float, steer_input: float, throttle: float, brake: float) -> void:
	if not tuning.brake_to_drift or forward_speed < tuning.drift_min_speed * 0.6:
		drifting = false
		return
	_drift_time += delta
	if not drifting:
		var turning := absf(steer_input) > 0.3 and forward_speed > tuning.drift_min_speed
		drifting = brake > 0.2 and turning
		_drift_time = 0.0
	elif _drift_time > 0.5:
		drifting = throttle > 0.1 and absf(side_speed) > 1.2


func _split_velocity() -> void:
	var local := velocity.rotated(-heading)
	forward_speed = local.x
	side_speed = local.y
