class_name StreetCarSound
extends Node3D
## Engine and tyre sound. Both are made in code, so there are no audio files.
## To use recordings instead, set your own looping stream on the Engine or Tyres node.

const RATE := 22050
const ENGINE_HZ := 60.0
const SILENT_DB := -60.0
const PADDING := 8

# Shared by every car, so the sounds are only made once.
static var _engine_loop: AudioStreamWAV
static var _tyre_loop: AudioStreamWAV

## A StreetCar3D or a SimCar3D.
@export var car: PhysicsBody3D
@export var engine: AudioStreamPlayer3D
@export var tyres: AudioStreamPlayer3D
@export_range(-40.0, 12.0) var engine_volume_db := -8.0
@export_range(-40.0, 12.0) var tyre_volume_db := -10.0
## For StreetCar3D, which has no real gears: speed covered by each one, in m/s.
@export var gear_span := 7.0
@export var gears := 5

var _load := 0.0
var _squeal := 0.0


func _ready() -> void:
	process_physics_priority = 1
	if engine.stream == null:
		if _engine_loop == null:
			_engine_loop = _make_engine_loop()
		engine.stream = _engine_loop
	if tyres.stream == null:
		if _tyre_loop == null:
			_tyre_loop = _make_tyre_loop()
		tyres.stream = _tyre_loop
	engine.volume_db = engine_volume_db - 9.0
	tyres.volume_db = SILENT_DB
	engine.play()
	tyres.play()


func _physics_process(delta: float) -> void:
	var pitch := _engine_note() / ENGINE_HZ
	var quick := 1.0 - exp(-18.0 * delta)
	engine.pitch_scale = lerpf(engine.pitch_scale, pitch, quick)
	_load = lerpf(_load, car.throttle_input, quick)
	engine.volume_db = engine_volume_db + lerpf(-9.0, 0.0, _load)

	_squeal = lerpf(_squeal, car.skid, quick)
	var on_grass: bool = car.surface == StreetCarTuning.Surface.GRASS
	tyres.pitch_scale = 0.4 if on_grass else lerpf(0.9, 1.1, _squeal)
	tyres.volume_db = maxf(SILENT_DB, tyre_volume_db + linear_to_db(_squeal))


# Pitch of the engine in Hz.
func _engine_note() -> float:
	if car is SimCar3D:
		# A four-cylinder engine fires twice per turn.
		return car.engine_rpm / 30.0
	var speed := absf(car.speed)
	var gear := mini(gears - 1, int(speed / gear_span))
	var revs := (speed - gear * gear_span) / gear_span
	return 52.0 + gear * 7.0 + revs * 48.0


# Eight turns of a rough four-stroke note, each a little louder or softer than the last.
static func _make_engine_loop() -> AudioStreamWAV:
	var random := RandomNumberGenerator.new()
	random.seed = 7
	var turn := PackedFloat32Array()
	turn.resize(roundi(RATE / (ENGINE_HZ / 2.0)))
	for i in turn.size():
		var angle := TAU * i / turn.size()
		for n in range(1, 21):
			# Even harmonics carry the note. Odd ones, an octave down, add the burble.
			var level := 1.0 / n if n % 2 == 0 else 0.45 / n
			turn[i] += sin(angle * n + n * n * 0.7) * level / (1.0 + pow(n / 12.0, 4.0))
	var strengths := PackedFloat32Array()
	for k in 8:
		strengths.append(random.randf_range(0.8, 1.0))
	var samples := PackedFloat32Array()
	for k in 8:
		for i in turn.size():
			# Blend between turns, because a sudden step in volume clicks.
			var strength := lerpf(strengths[k], strengths[(k + 1) % 8], float(i) / turn.size())
			samples.append(turn[i] * strength)
	return _to_loop(samples)


# Noise squeezed into a narrow band, with a second band above it for the squeal.
static func _make_tyre_loop() -> AudioStreamWAV:
	var random := RandomNumberGenerator.new()
	random.seed = 11
	var samples := PackedFloat32Array()
	samples.resize(RATE)
	for band: Vector3 in [Vector3(950.0, 5.0, 1.0), Vector3(1450.0, 14.0, 0.8)]:
		var w := TAU * band.x / RATE
		var alpha := sin(w) / (2.0 * band.y)
		var x1 := 0.0
		var x2 := 0.0
		var y1 := 0.0
		var y2 := 0.0
		random.seed = 11
		var noise := PackedFloat32Array()
		for i in RATE:
			noise.append(random.randf_range(-1.0, 1.0))
		# The first lap settles the filter, so the end of the loop meets the start.
		for i in RATE * 2:
			var x := noise[i % RATE]
			var y := (alpha * (x - x2) + 2.0 * cos(w) * y1 - (1.0 - alpha) * y2) / (1.0 + alpha)
			x2 = x1
			x1 = x
			y2 = y1
			y1 = y
			if i >= RATE:
				samples[i - RATE] += y * band.z * sqrt(band.y)
	return _to_loop(samples)


static func _to_loop(samples: PackedFloat32Array) -> AudioStreamWAV:
	var peak := 0.0
	for value in samples:
		peak = maxf(peak, absf(value))
	# Godot smooths between samples and reads a little past both loop points, so the
	# sound carries on for a few samples each side. Without that, every loop clicks.
	var data := PackedByteArray()
	data.resize((samples.size() + PADDING * 2) * 2)
	for i in samples.size() + PADDING * 2:
		var value := samples[posmod(i - PADDING, samples.size())]
		data.encode_s16(i * 2, roundi(value / peak * 30000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = data
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = PADDING
	wav.loop_end = PADDING + samples.size()
	return wav
