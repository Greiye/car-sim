extends Node3D
## Both cars on a city block, with loose tyres and crates to hit.

const CARS := {
	"Saloon": "",
	"Sports car": "res://addons/street_car/sim/cars/sports.tres",
	"Muscle car": "res://addons/street_car/sim/cars/muscle.tres",
	"Rally car": "res://addons/street_car/sim/cars/rally.tres",
	"Hatchback": "res://addons/street_car/sim/cars/hatch.tres",
}
const COLORS: Array[Color] = [
	Color(0.02, 0.12, 0.45),
	Color(0.85, 0.35, 0.02),
	Color(0.03, 0.03, 0.035),
	Color(0.42, 0.44, 0.48),
	Color(0.7, 0.55, 0.02),
]
const HELP := """WASD or arrows drive, Space handbrake, Shift nitrous, R reset and repair
Tab arcade or simulation, C car type, V driving aids, X wet or dry road
E and Q change gear when the aids are off"""

var active := 0
var car_type := 0
var aids := SimCar3D.Aids.NORMAL
var wet := false

@onready var camera: StreetCarCamera = $Camera
@onready var hud: Label = $Hud
@onready var cars: Array[PhysicsBody3D] = [$StreetCar, $SimCar]
@onready var starts := cars.map(func(each: Node3D) -> Transform3D: return each.global_transform)


func _process(_delta: float) -> void:
	var car := cars[active]
	var line := "%s   %d km/h   nitrous %d%%" % [
		"Arcade car" if active == 0 else CARS.keys()[car_type],
		roundi(absf(car.speed) * 3.6), roundi(car.get_node(^"Nitrous").charge * 100.0)]
	if car is SimCar3D:
		var gear: String = {-1: "R", 0: "N"}.get(car.gear, str(car.gear))
		line += "   gear %s   %d rpm   damage %d%%   aids: %s" % [gear, car.engine_rpm,
				roundi(car.get_node(^"CrashDamage").amount() * 100.0),
				SimCar3D.Aids.find_key(aids).to_lower()]
	hud.text = line + ("   wet" if wet else "") + "\n" + HELP


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	match event.physical_keycode:
		KEY_R:
			cars[active].reset_to(starts[active])
			$SimCar/CrashDamage.repair()
			camera.snap()
		KEY_TAB:
			drive(1 - active)
		KEY_C:
			choose_car((car_type + 1) % CARS.size())
		KEY_V:
			aids = (aids + 1) % SimCar3D.Aids.size() as SimCar3D.Aids
			$SimCar.use_aids(aids)
		KEY_X:
			wet = not wet
			for car in cars:
				car.grip_scale = 0.75 if wet else 1.0


func choose_car(type: int) -> void:
	car_type = type
	var path: String = CARS.values()[type]
	$SimCar.use_tuning(load(path) if path else SimCarTuning.new())
	$SimCar/CrashDamage.repair()
	$SimCar/Visual/Body.color = COLORS[type]
	if active == 0:
		drive(1)


func drive(index: int) -> void:
	var parked := cars[active]
	parked.player_controlled = false
	parked.steer_input = 0.0
	parked.throttle_input = 0.0
	parked.brake_input = 0.0
	parked.handbrake_input = true
	parked.get_node(^"Nitrous").nitrous_input = false
	active = index
	cars[active].player_controlled = true
	camera.target = cars[active]
	camera.snap()
