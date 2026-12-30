class_name CarPartCatalog
extends RefCounted
## The parts of a front-engined, rear-wheel-drive car. Parts at a wheel end in _fl, _fr, _rl or _rr.

const CORNERS: Array[StringName] = [&"fl", &"fr", &"rl", &"rr"]
const CORNER_NAMES: Array[String] = ["front left", "front right", "rear left", "rear right"]


static func corner(kind: String, index: int) -> StringName:
	return StringName(kind + "_" + CORNERS[index])


## Every part by id, in the order the garage lists them.
static func build() -> Dictionary[StringName, CarPartInfo]:
	var all: Dictionary[StringName, CarPartInfo] = {}
	_add(all, &"air_filter", "Air filter", "Engine", 30, 2, Vector3.UP,
			"Cleans the air going into the engine. A clogged one costs some power.")
	_add(all, &"cylinder_head", "Cylinder head", "Engine", 520, 8, Vector3.UP,
			"Valves and camshafts. A worn head loses a lot of power.",
			[&"air_filter"], [&"engine_block", &"pistons"])
	_add(all, &"pistons", "Pistons and crankshaft", "Engine", 780, 6, Vector3.UP,
			"Turn burning fuel into motion. The biggest effect on power.",
			[&"cylinder_head"], [&"engine_block"])
	_add(all, &"engine_block", "Engine block", "Engine", 1400, 6, Vector3.UP,
			"The casting that holds the engine together.", [&"radiator"])
	_add(all, &"alternator", "Alternator and belt", "Engine", 180, 3, Vector3.UP,
			"Charges the battery. If it fails, the battery slowly goes flat.",
			[], [&"engine_block"])
	_add(all, &"battery", "Battery", "Engine", 110, 2, Vector3.UP,
			"Starts the car. No charge, no start.")
	_add(all, &"radiator", "Radiator and fan", "Engine", 170, 4, Vector3.UP,
			"Cools the engine. If it is weak, hard driving overheats and wears the engine.")
	_add(all, &"exhaust", "Exhaust", "Engine", 240, 5, Vector3.DOWN,
			"Carries burnt gas away. A leaky one costs a little power.", [], [&"cylinder_head"])
	_add(all, &"fuel_tank", "Fuel tank", "Engine", 210, 4, Vector3.DOWN,
			"Feeds the engine. The car does not run without it.")

	_add(all, &"clutch", "Clutch", "Drivetrain", 230, 6, Vector3.BACK,
			"Joins the engine to the gearbox. A worn one slips when you accelerate.",
			[&"gearbox"], [&"engine_block"])
	_add(all, &"gearbox", "Gearbox", "Drivetrain", 950, 6, Vector3.DOWN,
			"Five gears and reverse. A worn one changes gear slowly.",
			[&"exhaust"], [&"clutch"])
	_add(all, &"differential", "Differential and half-shafts", "Drivetrain", 620, 6, Vector3.DOWN,
			"Splits the drive between the rear wheels. A worn one lets one wheel spin.")
	_add(all, &"driveshaft", "Driveshaft", "Drivetrain", 190, 6, Vector3.DOWN,
			"Takes the drive from the gearbox to the rear axle.",
			[], [&"gearbox", &"differential"])
	_add(all, &"steering_rack", "Steering rack", "Steering", 260, 4, Vector3.UP,
			"Turns the front wheels. A worn one is slow and turns less far.", [], [], true)

	for i in 4:
		var at := CORNER_NAMES[i]
		var group := at.capitalize() + " wheel"
		var wheel := corner("wheel", i)
		var pads := corner("pads", i)
		var disc := corner("disc", i)
		var strut := corner("strut", i)
		var arm := corner("arm", i)
		_add(all, wheel, "Wheel, " + at, group, 140, 5, Vector3.RIGHT,
				"Tyre and rim. Grip falls as the tread wears.", [], [disc, strut], true)
		_add(all, pads, "Brake caliper, " + at, group, 90, 2, Vector3.RIGHT,
				"Caliper and pads. Worn pads take longer to stop the car.", [wheel], [disc])
		_add(all, disc, "Brake disc, " + at, group, 80, 1, Vector3.RIGHT,
				"The pads squeeze this to stop the wheel.", [wheel], [arm])
		_add(all, strut, "Spring and damper, " + at, group, 160, 3, Vector3.RIGHT,
				"Holds the car up and stops it bouncing.", [wheel], [arm], true)
		_add(all, arm, "Control arm, " + at, group, 90, 3, Vector3.DOWN,
				"Holds the wheel in line. A worn one wanders and loses grip.", [wheel], [], true)
	return all


static func _add(all: Dictionary[StringName, CarPartInfo], id: StringName, label: String,
		group: String, price: int, bolts: int, way_out: Vector3, about: String,
		behind: Array[StringName] = [], mounts_on: Array[StringName] = [],
		needed_to_roll := false) -> void:
	var info := CarPartInfo.new()
	info.id = id
	info.label = label
	info.group = group
	info.price = price
	info.bolts = bolts
	info.way_out = way_out
	info.about = about
	info.behind = behind
	info.mounts_on = mounts_on
	info.needed_to_roll = needed_to_roll
	all[id] = info
