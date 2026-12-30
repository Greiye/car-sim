class_name CrashDamage
extends Node
## Lets hard hits hurt a SimCar3D: a weaker engine, bent wheels and burst tyres.
## Remove the node for a car that cannot be damaged.

## Sent after a hit that did damage, and after a repair.
signal changed

@export var car: SimCar3D
## Off: hits do nothing. Damage already done stays until repair().
@export var enabled := true
## Hits softer than this, in m/s, do nothing.
@export var min_impact := 5.0
## A hit this hard does full damage.
@export var full_impact := 20.0
## A hit this hard next to a wheel bursts its tyre.
@export var burst_impact := 11.0
@export var max_bend_degrees := 7.0
## The engine never drops below this, so the car can always limp home.
@export_range(0.0, 1.0) var min_engine_health := 0.3


func _ready() -> void:
	car.bumped.connect(_on_bumped)


## 0 is untouched and 1 is a wreck.
func amount() -> float:
	var worst := 1.0 - car.engine_health
	for wheel in car.corners:
		worst = maxf(worst, 1.0 if wheel.burst else absf(wheel.bend) / deg_to_rad(max_bend_degrees))
	return worst


## Mends everything, or one wheel (0 to 3: front left, front right, rear left, rear right).
func repair(wheel_index := -1) -> void:
	if wheel_index < 0:
		car.engine_health = 1.0
	for i in 4:
		if wheel_index < 0 or wheel_index == i:
			car.corners[i].bend = 0.0
			_set_burst(car.corners[i], false)
	changed.emit()


func burst_tyre(wheel_index: int) -> void:
	_set_burst(car.corners[wheel_index], true)
	changed.emit()


func _on_bumped(impact_speed: float, _collider: Object) -> void:
	if not enabled or impact_speed < min_impact:
		return
	var harm := clampf((impact_speed - min_impact) / (full_impact - min_impact), 0.0, 1.0)
	var point := car.bump_point
	if point.z < car.corners[0].rest.z:
		car.engine_health = maxf(min_engine_health, car.engine_health - harm * 0.7)
	var nearest: SimWheel = car.corners[0]
	for wheel in car.corners:
		if wheel.rest.distance_to(point) < nearest.rest.distance_to(point):
			nearest = wheel
	if nearest.rest.distance_to(point) < 1.3:
		# The hit pushes the wheel in towards the middle of the car.
		var limit := deg_to_rad(max_bend_degrees)
		var inward := signf(nearest.rest.x) * signf(-point.z)
		nearest.bend = clampf(nearest.bend + inward * harm * limit, -limit, limit)
		if impact_speed > burst_impact:
			_set_burst(nearest, true)
	changed.emit()


func _set_burst(wheel: SimWheel, to: bool) -> void:
	wheel.burst = to
	var tyre := wheel.node.get_node_or_null(^"Spin/Tyre") as Node3D
	if tyre:
		tyre.visible = not to
