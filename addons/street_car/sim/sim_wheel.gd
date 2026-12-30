class_name SimWheel
extends RefCounted
## One corner of SimCar3D: spring, damper, tyre and brake.

const BURST_RADIUS := 0.8
const BURST_GRIP := 0.4
const BURST_DRAG := 12.0

var tuning: SimCarTuning
var node: Node3D
var is_front := false
## Centre of the resting wheel, in the car's space.
var rest := Vector3.ZERO
## Load on this wheel when the car stands still.
var static_load := 0.0
var spring := 0.0
var grip := 1.0

var angle := 0.0
var spin := 0.0
## Turning speed in radians per second.
var spin_speed := 0.0
## Damage. The angle of a bent wheel in radians, positive to the left.
var bend := 0.0
## A burst tyre runs on the rim: lower, with little grip and a lot of drag.
var burst := false

var grounded := false
var surface := StreetCarTuning.Surface.ROAD
## Spring compression from full droop, in metres.
var compression := 0.0
var load := 0.0
## Slip as a multiple of the slip with the most grip. Above 1 the tyre is sliding.
var slip := 0.0
var slip_speed := 0.0
## Wheelspin is positive and lock-up is negative, on the same scale as slip.
var slip_forward := 0.0

# Contact patch, fixed for one physics tick.
var _arm := Vector3.ZERO
var _normal := Vector3.UP
var _forward := Vector3.FORWARD
var _side := Vector3.RIGHT
var _up_dot := 1.0
var _grip_now := 1.0
var _radius_now := 0.33
# How far the tread has been dragged from the wheel, forwards and sideways.
var _stretch := Vector2.ZERO
var _brake := 0.0
var _rolling := 0.0


func radius() -> float:
	return tuning.wheel_radius * (BURST_RADIUS if burst else 1.0)


## Distance the wheel drops from rest when it is off the ground.
func droop() -> float:
	return static_load / spring


## Finds the ground and sets up the contact patch for this tick.
func find_ground(space: PhysicsDirectSpaceState3D, query: PhysicsRayQueryParameters3D,
		body: Transform3D, mass_center: Vector3, grip_scale: float) -> void:
	var up := body.basis.y
	_radius_now = radius()
	var lift := 0.35
	var reach := lift + droop() + radius()
	query.from = body * rest + up * lift
	query.to = query.from - up * reach
	var hit := space.intersect_ray(query)
	grounded = not hit.is_empty() and hit.normal.dot(up) > 0.3
	if not grounded:
		compression = 0.0
		load = 0.0
		slip = 0.0
		slip_forward = 0.0
		slip_speed = 0.0
		_stretch = Vector2.ZERO
		return
	compression = reach - query.from.distance_to(hit.position)
	_normal = hit.normal
	_up_dot = _normal.dot(up)
	_arm = hit.position - mass_center
	var heading := (-body.basis.z).rotated(up, angle)
	_side = heading.cross(_normal).normalized()
	_forward = _normal.cross(_side)
	surface = StreetCar3D.surface_of(hit.collider)
	_grip_now = grip * grip_scale * tuning.surface_grip(surface)
	if burst:
		_grip_now *= BURST_GRIP


## Sets the braking for this tick, in newton metres.
func set_brake(torque: float) -> void:
	_brake = torque
	var rolling := tuning.rolling_resistance
	if surface == StreetCarTuning.Surface.GRASS:
		rolling = tuning.grass_rolling_resistance
	if burst:
		rolling *= BURST_DRAG
	_rolling = rolling * load * radius() if grounded else 0.5


## Works out the spring and tyre force and turns the wheel. Returns the force on the car.
func step(delta: float, velocity: Vector3, turning: Vector3, other_compression: float,
		anti_roll: float, drive_torque: float, use_abs: bool) -> Vector3:
	var force := Vector3.ZERO
	var road_torque := 0.0
	if grounded:
		var patch := velocity + turning.cross(_arm)
		var closing := -patch.dot(_normal) / _up_dot
		compression += closing * delta
		var damping := tuning.bump_damping if closing > 0.0 else tuning.rebound_damping
		var push := compression * spring + closing * damping
		push += (compression - other_compression) * anti_roll
		var over := compression - droop() - tuning.bump_travel
		if over > 0.0:
			push += over * spring * 6.0
		load = maxf(push, 0.0) if compression > 0.0 else 0.0
		var tyre := _tyre_force(delta, patch)
		force = _normal * load + _forward * tyre.x + _side * tyre.y
		road_torque = tyre.x * _radius_now

	spin_speed += (drive_torque - road_torque) / tuning.wheel_inertia * delta
	var brake := _brake
	if use_abs and slip_forward < -1.1 and absf(patch_speed(velocity)) > 2.0:
		brake = 0.0
	# Brakes can only stop a wheel, never turn it backwards.
	spin_speed = move_toward(spin_speed, 0.0, (brake + _rolling) / tuning.wheel_inertia * delta)
	return force


func patch_speed(velocity: Vector3) -> float:
	return velocity.dot(_forward)


func arm() -> Vector3:
	return _arm


# The tread stretches as it is dragged and relaxes as the tyre rolls. At speed this
# settles at the usual slip ratio and slip angle. At rest it is a spring, so the car parks.
func _tyre_force(delta: float, patch: Vector3) -> Vector2:
	var road_speed := patch.dot(_forward)
	var tread_speed := spin_speed * _radius_now
	var drag := Vector2(tread_speed - road_speed, -patch.dot(_side))
	slip_speed = drag.length()
	var rolling := maxf(absf(road_speed), absf(tread_speed))
	_stretch = (_stretch + drag * delta) / (1.0 + rolling * delta / tuning.relaxation)

	var scaled := Vector2(_stretch.x / tuning.peak_slip_ratio,
			_stretch.y / tuning.peak_slip_angle) / tuning.relaxation
	# A tyre that has almost stopped sliding grips again.
	var most := lerpf(1.0, 10.0, clampf(slip_speed / 3.0, 0.0, 1.0))
	slip = scaled.length()
	if slip > most:
		_stretch *= most / slip
		scaled *= most / slip
		slip = most
	slip_forward = scaled.x
	if slip < 0.0001:
		return Vector2.ZERO

	# Magic Formula shape, scaled so the peak sits at a slip of 1.
	var shape := tuning.falloff
	var amount := sin(shape * atan(tan(PI / (2.0 * shape)) * slip)) if shape > 1.0 else minf(slip, 1.0)
	var loaded := log(maxf(load, 1.0) / static_load) / log(2.0)
	var friction := _grip_now * clampf(1.0 - tuning.load_sensitivity * loaded, 0.5, 1.3)
	var limit := friction * load
	var result := scaled / slip * amount * limit
	# Rubber damping. It stops a parked car from rocking on its tyres.
	result += drag * load * 0.05 * clampf(1.0 - rolling / 3.0, 0.0, 1.0)
	return result.limit_length(limit)
