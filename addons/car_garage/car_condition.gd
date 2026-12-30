class_name CarCondition
extends Node
## The state of every part of one car, and the link between the car and your other modules.
## Add it as a child of a SimCar3D. Worn, broken or missing parts change how that car drives.
## It never edits the car's own tuning resource; the car gets a private copy.

## A part's condition moved by a noticeable step, or it was fitted or removed.
signal part_changed(id: StringName)
signal part_removed(id: StringName)
signal part_fitted(id: StringName)
## Repaired on the bench or swapped for a new one.
signal part_restored(id: StringName, cost: int)
signal part_broke(id: StringName)

const SAVE_VERSION := 1
const STEP := 0.02
const REPAIR_PRICE_SHARE := 0.4
const REPAIR_LOSS := 0.08
const NORMAL_HEAT := 90.0
const HOT := 112.0

## 0 turns wear off. 1 wears a set of tyres out in about 100 km of calm driving.
@export_range(0.0, 50.0) var wear_scale := 1.0
## 0 turns crash damage off.
@export_range(0.0, 5.0) var crash_scale := 1.0

## Set this to take payment. It gets (cost: int, reason: String) and returns true if paid.
## Left unset, work is free.
var charge := Callable()
## Every CarPartInfo by id.
var catalog := CarPartCatalog.build()
var car: SimCar3D
## Degrees Celsius. Above 112 the engine loses power and wears quickly.
var temperature := NORMAL_HEAT

# id -> [fitted, condition 0 to 1, best condition a repair can reach]
var _state: Dictionary[StringName, Array] = {}
var _base: SimCarTuning
var _tuned: SimCarTuning
var _corner_tuning: Array[SimCarTuning] = []
var _announced: Dictionary[StringName, float] = {}
var _dirty := false
var _since_wear := 0.0


func _init() -> void:
	for id in catalog:
		_state[id] = [true, 1.0, 1.0]
		_announced[id] = 1.0


func _ready() -> void:
	car = get_parent() as SimCar3D
	if car == null:
		push_error("CarCondition must be a child of a SimCar3D.")
		set_physics_process(false)
		return
	if not car.is_node_ready():
		await car.ready
	car.bumped.connect(_on_bumped)
	car.gear_changed.connect(func(_gear: int) -> void: _wear(&"clutch", 0.0006 * wear_scale))
	# Crashes are handled here, part by part, so the simpler damage node stands down.
	for node in car.get_children():
		if node is CrashDamage:
			node.enabled = false
			node.repair()
	_adopt_tuning(car.tuning)


## The condition node of a car, or null.
static func of(target: Node) -> CarCondition:
	for child in target.get_children():
		if child is CarCondition:
			return child
	return null


#region Reading

func is_fitted(id: StringName) -> bool:
	return _state[id][0]


## 0 is broken and 1 is new.
func condition(id: StringName) -> float:
	return _state[id][1]


## How well a part does its job: its condition, or 0 when it is missing.
func health(id: StringName) -> float:
	return condition(id) if is_fitted(id) else 0.0


## Average health of the whole car.
func overall() -> float:
	var total := 0.0
	for id in _state:
		total += health(id)
	return total / _state.size()


## Parts that stop the engine from running.
func why_no_start() -> Array[StringName]:
	var reasons: Array[StringName] = []
	for id: StringName in [&"engine_block", &"pistons", &"cylinder_head", &"battery", &"fuel_tank"]:
		if health(id) <= 0.02:
			reasons.append(id)
	return reasons


## Parts without which the car cannot stand on its wheels.
func why_no_roll() -> Array[StringName]:
	var reasons: Array[StringName] = []
	for id in catalog:
		if catalog[id].needed_to_roll and not is_fitted(id):
			reasons.append(id)
	return reasons


## Parts in the way of removing this one.
func blocks_removal(id: StringName) -> Array[StringName]:
	var found: Array[StringName] = []
	for other in catalog:
		if is_fitted(other) and (other in catalog[id].behind or id in catalog[other].mounts_on):
			found.append(other)
	return found


## Parts to take off before fitting this one.
func blocks_fitting(id: StringName) -> Array[StringName]:
	return catalog[id].behind.filter(is_fitted)


## Parts that must go on before this one.
func missing_mounts(id: StringName) -> Array[StringName]:
	return catalog[id].mounts_on.filter(func(other: StringName) -> bool:
		return not is_fitted(other))


## Everything that has to come off to remove this part, in order, ending with the part.
func removal_plan(id: StringName) -> Array[StringName]:
	var plan: Array[StringName] = []
	_plan_removal(id, plan)
	return plan


## The next missing part to put on when refitting everything, or an empty name.
func next_to_fit() -> StringName:
	for id in catalog:
		if is_fitted(id) or not missing_mounts(id).is_empty() or not blocks_fitting(id).is_empty():
			continue
		# Skip a part that would be in the way of another missing one.
		var in_the_way := catalog.keys().any(func(other: StringName) -> bool:
			return not is_fitted(other) and id in catalog[other].behind)
		if not in_the_way:
			return id
	return &""


func _plan_removal(id: StringName, plan: Array[StringName]) -> void:
	for other in blocks_removal(id):
		if other not in plan:
			_plan_removal(other, plan)
	if id not in plan:
		plan.append(id)

#endregion
#region Working on parts

func remove(id: StringName) -> bool:
	if not is_fitted(id) or not blocks_removal(id).is_empty():
		return false
	_state[id][0] = false
	part_removed.emit(id)
	_changed(id)
	return true


func fit(id: StringName) -> bool:
	if is_fitted(id) or not blocks_fitting(id).is_empty() or not missing_mounts(id).is_empty():
		return false
	_state[id][0] = true
	part_fitted.emit(id)
	_changed(id)
	return true


## Best condition a repair can still reach. Each repair lowers it.
func repair_limit(id: StringName) -> float:
	return maxf(0.0, _state[id][2] - REPAIR_LOSS)


func repair_cost(id: StringName) -> int:
	var gain := maxf(0.0, repair_limit(id) - condition(id))
	return ceili(catalog[id].price * REPAIR_PRICE_SHARE * gain)


func can_repair(id: StringName) -> bool:
	return not is_fitted(id) and repair_limit(id) > condition(id) + 0.01


## Mends a part that is off the car.
func repair(id: StringName) -> bool:
	if not can_repair(id):
		return false
	var cost := repair_cost(id)
	if not _pay(cost, "Repair: " + catalog[id].label):
		return false
	_state[id][2] = repair_limit(id)
	_state[id][1] = _state[id][2]
	part_restored.emit(id, cost)
	_changed(id)
	return true


## Swaps a part that is off the car for a new one.
func replace(id: StringName) -> bool:
	if is_fitted(id) or not _pay(catalog[id].price, "New part: " + catalog[id].label):
		return false
	_state[id][1] = 1.0
	_state[id][2] = 1.0
	part_restored.emit(id, catalog[id].price)
	_changed(id)
	return true


func _pay(cost: int, reason: String) -> bool:
	return cost <= 0 or not charge.is_valid() or bool(charge.call(cost, reason))

#endregion
#region Damage

## Takes condition off one part. 1 breaks a new part.
func damage(id: StringName, amount: float) -> void:
	if amount <= 0.0 or not is_fitted(id) or condition(id) <= 0.0:
		return
	_state[id][1] = maxf(0.0, condition(id) - amount)
	_dirty = true
	if condition(id) <= 0.0:
		part_broke.emit(id)
	if absf(_announced[id] - condition(id)) >= STEP or condition(id) <= 0.0:
		_announced[id] = condition(id)
		part_changed.emit(id)


## Damages the parts near a point in the world, for bullets, blasts and rams.
func damage_at(where: Vector3, amount: float, radius := 0.7) -> void:
	var point := car.to_local(where)
	for id in catalog:
		var away := CarPartsRig.rough_place(car, id).distance_to(point)
		damage(id, amount * clampf(1.0 - away / radius, 0.0, 1.0))


## Sets a part's condition directly, for used cars and tests.
func set_condition(id: StringName, value: float) -> void:
	_state[id][1] = clampf(value, 0.0, 1.0)
	_changed(id)


func _on_bumped(impact_speed: float, _collider: Object) -> void:
	if impact_speed < 4.0 or crash_scale <= 0.0:
		return
	damage_at(car.to_global(car.bump_point), (impact_speed - 3.0) / 14.0 * crash_scale, 1.2)

#endregion
#region Saving

## Plain data that survives JSON, for a save file or a player profile.
func to_dict() -> Dictionary:
	var parts := {}
	for id in _state:
		parts[String(id)] = {"fitted": _state[id][0], "condition": snappedf(_state[id][1], 0.0001),
				"limit": snappedf(_state[id][2], 0.0001)}
	return {"version": SAVE_VERSION, "parts": parts}


## Loads what to_dict() made. Unknown parts are skipped and missing ones count as new.
func from_dict(data: Dictionary) -> void:
	var parts: Dictionary = data.get("parts", {})
	for id in _state:
		var saved: Dictionary = parts.get(String(id), {})
		_state[id] = [bool(saved.get("fitted", true)),
				clampf(float(saved.get("condition", 1.0)), 0.0, 1.0),
				clampf(float(saved.get("limit", 1.0)), 0.0, 1.0)]
		_changed(id)

#endregion
#region Driving

# Keeps the car's tuning as the healthy numbers and gives the car copies to wear down.
func _adopt_tuning(tuning: SimCarTuning) -> void:
	if tuning != _tuned:
		_base = tuning
	_tuned = _base.duplicate()
	car.tuning = _tuned
	_corner_tuning.clear()
	for wheel in car.corners:
		var own: SimCarTuning = _base.duplicate()
		_corner_tuning.append(own)
		wheel.tuning = own
	apply()


## Works out the car's tuning from the state of its parts.
func apply() -> void:
	_dirty = false
	if _tuned == null:
		return
	var power := 0.0
	if why_no_start().is_empty():
		power = _effect(&"engine_block", 0.6) * _effect(&"pistons", 0.35) \
				* _effect(&"cylinder_head", 0.5) * _effect(&"air_filter", 0.85) \
				* _effect(&"exhaust", 0.88)
		if temperature > HOT:
			power *= 0.6
	_tuned.peak_torque = _base.peak_torque * power
	# With the engine off nothing keeps it turning.
	_tuned.idle_rpm = _base.idle_rpm if power > 0.0 else 30.0

	var joined := is_fitted(&"clutch") and is_fitted(&"engine_block") and is_fitted(&"pistons") \
			and health(&"gearbox") > 0.0 and health(&"driveshaft") > 0.0 \
			and health(&"differential") > 0.0
	_tuned.clutch_torque = _base.clutch_torque * _effect(&"clutch", 0.2) if joined else 0.0
	_tuned.shift_time = _base.shift_time * lerpf(4.0, 1.0, _effect(&"gearbox", 0.0))
	_tuned.diff_lock = _base.diff_lock * _effect(&"differential", 0.0)
	_tuned.max_steer_degrees = _base.max_steer_degrees * _effect(&"steering_rack", 0.6)
	_tuned.steer_speed = _base.steer_speed * _effect(&"steering_rack", 0.35)

	var brakes := [0.0, 0.0]
	for i in 4:
		var disc := CarPartCatalog.corner("disc", i)
		var pads := CarPartCatalog.corner("pads", i)
		if health(disc) > 0.0 and health(pads) > 0.0:
			brakes[i / 2] += _effect(disc, 0.6) * _effect(pads, 0.25) / 2.0
		_apply_corner(i)
	var front: float = _base.front_brake_share * brakes[0]
	var rear: float = (1.0 - _base.front_brake_share) * brakes[1]
	_tuned.brake_torque = _base.brake_torque * (front + rear)
	_tuned.front_brake_share = front / (front + rear) if front + rear > 0.0 else 0.5
	_tuned.handbrake_torque = _base.handbrake_torque * brakes[1]


func _apply_corner(i: int) -> void:
	var wheel := car.corners[i]
	var own := _corner_tuning[i]
	var strut := CarPartCatalog.corner("strut", i)
	var grip := _base.front_grip if wheel.is_front else _base.rear_grip
	var spring := _base.front_spring if wheel.is_front else _base.rear_spring
	wheel.grip = grip * _effect(CarPartCatalog.corner("wheel", i), 0.55) \
			* _effect(CarPartCatalog.corner("arm", i), 0.85)
	wheel.spring = spring * _effect(strut, 0.75)
	wheel.burst = health(CarPartCatalog.corner("wheel", i)) <= 0.0
	own.bump_damping = _base.bump_damping * _effect(strut, 0.12)
	own.rebound_damping = _base.rebound_damping * _effect(strut, 0.12)


# Parts work fully down to 80% condition, then fade to `worst` when broken.
func _effect(id: StringName, worst: float) -> float:
	return lerpf(worst, 1.0, minf(1.0, health(id) / 0.8))


func _physics_process(delta: float) -> void:
	if _tuned == null:
		return
	if car.corners[0].tuning != _corner_tuning[0]:
		# Something called car.use_tuning(), so start again from the new numbers.
		_adopt_tuning(car.tuning)
	if car.freeze:
		return
	# Parts wear slowly, so ten times a second is plenty.
	_since_wear += delta
	if _since_wear < 0.1:
		return
	if wear_scale > 0.0:
		_wear_by_driving(_since_wear)
	_heat(_since_wear)
	_since_wear = 0.0
	if _dirty:
		apply()


func _wear_by_driving(delta: float) -> void:
	var km := absf(car.speed) * delta / 1000.0 * wear_scale
	var time := delta * wear_scale
	var work := clampf(car.throttle_input, 0.0, 1.0) * car.engine_rpm / _base.redline_rpm
	var stopping := clampf(car.brake_input, 0.0, 1.0) * absf(car.speed) / 30.0
	for i in 4:
		var wheel := car.corners[i]
		var skid := car.wheel_skid(car.wheels[i])
		var hop := maxf(0.0, wheel.load / wheel.static_load - 1.8)
		_wear(CarPartCatalog.corner("wheel", i), km * 0.01 + skid * time * 0.004)
		_wear(CarPartCatalog.corner("pads", i), stopping * time * 0.0025)
		_wear(CarPartCatalog.corner("disc", i), stopping * time * 0.001)
		_wear(CarPartCatalog.corner("strut", i), km * 0.002 + hop * time * 0.02)
		_wear(CarPartCatalog.corner("arm", i), km * 0.001 + hop * time * 0.01)
	if car.tuning.peak_torque > 0.0:
		var dust := 3.0 if not is_fitted(&"air_filter") else 1.0
		_wear(&"air_filter", km * 0.006)
		_wear(&"pistons", work * time * 0.0001 * dust)
		_wear(&"cylinder_head", work * time * 0.0001 * dust)
		_wear(&"clutch", work * time * 0.0001)
		_wear(&"gearbox", km * 0.001)
		_wear(&"differential", km * 0.001)
		_wear(&"battery", time * lerpf(0.004, 0.0, minf(1.0, health(&"alternator") / 0.3)))


func _heat(delta: float) -> void:
	var work := clampf(car.throttle_input, 0.0, 1.0) * car.engine_rpm / _base.redline_rpm
	var weak := 1.0 - minf(1.0, health(&"radiator") / 0.5)
	var goal := NORMAL_HEAT + weak * (15.0 + 70.0 * work)
	if car.tuning.peak_torque <= 0.0:
		goal = 20.0
	var was_hot := temperature > HOT
	temperature = lerpf(goal, temperature, exp(-delta / 25.0))
	if temperature > HOT:
		_wear(&"cylinder_head", delta * 0.004)
		_wear(&"pistons", delta * 0.002)
	if was_hot != (temperature > HOT):
		_dirty = true


func _wear(id: StringName, amount: float) -> void:
	damage(id, amount)


func _changed(id: StringName) -> void:
	_announced[id] = condition(id)
	apply()
	part_changed.emit(id)

#endregion
