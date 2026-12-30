class_name CarMeshBuilder
extends RefCounted
## Makes the part meshes out of turned, cut and bent shapes. One surface per material.

const IRON := &"iron"
const STEEL := &"steel"
const ALLOY := &"alloy"
const BLACK := &"black"
const RUBBER := &"rubber"
const RED := &"red"
const COPPER := &"copper"
const BRIGHT := &"bright"
const LIFT := &"lift"

static var _materials: Dictionary[StringName, StandardMaterial3D] = {}

## Applied to everything added after it is set. Mirrored transforms work too.
var place := Transform3D.IDENTITY

var _points: Dictionary[StringName, PackedVector3Array] = {}
var _normals: Dictionary[StringName, PackedVector3Array] = {}


static func material(key: StringName) -> StandardMaterial3D:
	if _materials.is_empty():
		for row: Array in [
			[IRON, Color(0.30, 0.31, 0.33), 0.55, 0.62], [STEEL, Color(0.55, 0.57, 0.60), 0.85, 0.38],
			[ALLOY, Color(0.72, 0.73, 0.75), 0.7, 0.48], [BLACK, Color(0.055, 0.06, 0.07), 0.1, 0.5],
			[RUBBER, Color(0.03, 0.03, 0.033), 0.0, 0.85], [RED, Color(0.62, 0.05, 0.04), 0.25, 0.35],
			[COPPER, Color(0.72, 0.40, 0.22), 0.8, 0.35], [BRIGHT, Color(0.85, 0.86, 0.88), 0.95, 0.18],
			[LIFT, Color(0.10, 0.20, 0.27), 0.2, 0.5]]:
			var made := StandardMaterial3D.new()
			made.albedo_color = row[1]
			made.metallic = row[2]
			made.roughness = row[3]
			_materials[row[0]] = made
	return _materials[key]


func commit() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for key in _points:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _points[key]
		arrays[Mesh.ARRAY_NORMAL] = _normals[key]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, material(key))
	return mesh


## Box with bevelled edges.
func box(key: StringName, size: Vector3, at: Vector3, turn := Vector3.ZERO, bevel := 0.008) -> void:
	var x := size.x / 2.0
	var y := size.y / 2.0
	var c := minf(bevel, minf(x, y) * 0.9)
	prism(key, PackedVector2Array([Vector2(-x + c, -y), Vector2(x - c, -y), Vector2(x, -y + c),
			Vector2(x, y - c), Vector2(x - c, y), Vector2(-x + c, y), Vector2(-x, y - c),
			Vector2(-x, -y + c)]), size.z, at, turn, bevel)


## Extrudes an outline (counter-clockwise, in XY) along Z, centred on `at`.
func prism(key: StringName, outline: PackedVector2Array, depth: float, at: Vector3,
		turn := Vector3.ZERO, bevel := 0.004) -> void:
	var where := Transform3D(Basis.from_euler(turn * PI / 180.0), at)
	var half := depth / 2.0
	var cut := minf(bevel, half * 0.9)
	var count := outline.size()
	var inner := PackedVector2Array()
	for i in count:
		var before := (outline[i] - outline[posmod(i - 1, count)]).normalized()
		var after := (outline[(i + 1) % count] - outline[i]).normalized()
		var inward := Vector2(-before.y - after.y, before.x + after.x).normalized()
		var lean := maxf(0.5, inward.dot(Vector2(-after.y, after.x)))
		inner.append(outline[i] + inward * cut / lean)
	for i in count:
		var k := (i + 1) % count
		var a := outline[i]
		var b := outline[k]
		var out := Vector3(b.y - a.y, a.x - b.x, 0.0).normalized()
		_quad(key, where, [_v(a, -half + cut), _v(b, -half + cut), _v(b, half - cut),
				_v(a, half - cut)], [out, out, out, out])
		for end: float in [-1.0, 1.0]:
			var slope := (out + Vector3(0.0, 0.0, end)).normalized()
			_quad(key, where, [_v(a, (half - cut) * end), _v(b, (half - cut) * end),
					_v(inner[k], half * end), _v(inner[i], half * end)], [slope, slope, slope, slope])
	var faces := Geometry2D.triangulate_polygon(inner)
	for i in range(0, faces.size(), 3):
		for end: float in [-1.0, 1.0]:
			var out := Vector3(0.0, 0.0, end)
			_tri(key, where, _v(inner[faces[i]], half * end), _v(inner[faces[i + 1]], half * end),
					_v(inner[faces[i + 2]], half * end), out, out, out)


## Spins a profile of (radius, height) points around the Y axis. Edges between points stay sharp.
func lathe(key: StringName, profile: PackedVector2Array, at: Vector3, turn := Vector3.ZERO,
		segments := 32, sweep := TAU) -> void:
	var where := Transform3D(Basis.from_euler(turn * PI / 180.0), at)
	for p in profile.size() - 1:
		var a := profile[p]
		var b := profile[p + 1]
		if a.is_equal_approx(b):
			continue
		var out := Vector2(b.y - a.y, a.x - b.x).normalized()
		for s in segments:
			var from := sweep * s / segments
			var to := sweep * (s + 1) / segments
			var n0 := _around(out, from)
			var n1 := _around(out, to)
			_quad(key, where, [_around(a, from), _around(a, to), _around(b, to), _around(b, from)],
					[n0, n1, n1, n0])


## Cylinder along Y with bevelled rims.
func rod(key: StringName, radius: float, height: float, at: Vector3, turn := Vector3.ZERO,
		segments := 24, bevel := 0.004) -> void:
	var h := height / 2.0
	var c := minf(bevel, minf(radius, h) * 0.8)
	lathe(key, PackedVector2Array([Vector2(0, -h), Vector2(radius - c, -h), Vector2(radius, -h + c),
			Vector2(radius, h - c), Vector2(radius - c, h), Vector2(0, h)]), at, turn, segments)


## Ring with a square section, around Y.
func ring(key: StringName, inside: float, outside: float, height: float, at: Vector3,
		turn := Vector3.ZERO, segments := 40, sweep := TAU) -> void:
	var h := height / 2.0
	var c := minf(0.002, h * 0.5)
	lathe(key, PackedVector2Array([Vector2(inside, -h), Vector2(outside - c, -h),
			Vector2(outside, -h + c), Vector2(outside, h - c), Vector2(outside - c, h),
			Vector2(inside, h), Vector2(inside, -h)]), at, turn, segments, sweep)


## Toothed wheel around Y.
func gear(key: StringName, radius: float, width: float, teeth: int, at: Vector3,
		turn := Vector3.ZERO) -> void:
	var outline := PackedVector2Array()
	for i in teeth * 4:
		var reach := radius if i % 4 < 2 else radius * 0.88
		outline.append(Vector2.from_angle(TAU * (i + (0.2 if i % 2 else 0.0)) / (teeth * 4)) * reach)
	var basis := Basis.from_euler(turn * PI / 180.0) * Basis(Vector3.RIGHT, PI / 2.0)
	prism(key, outline, width, at, basis.get_euler() * 180.0 / PI, 0.002)


## Round pipe through the given points, with the corners rounded off.
func pipe(key: StringName, path: Array[Vector3], radius: float, smooth := true, sides := 14) -> void:
	var points := PackedVector3Array(path)
	if smooth and path.size() > 2:
		var curve := Curve3D.new()
		for i in path.size():
			var pull := Vector3.ZERO
			if i > 0 and i < path.size() - 1:
				pull = (path[i + 1] - path[i - 1]) / 6.0
			curve.add_point(path[i], -pull, pull)
		curve.bake_interval = 0.02
		points = curve.get_baked_points()
	_tube(key, points, radius, sides)


## Coil spring along Y, from 0 up to `height`.
func coil(key: StringName, radius: float, wire: float, height: float, turns: float) -> void:
	var points := PackedVector3Array()
	var count := int(turns * 20.0)
	for i in count + 1:
		var share := float(i) / count
		var angle := share * turns * TAU
		points.append(Vector3(cos(angle) * radius, share * height, sin(angle) * radius))
	_tube(key, points, wire, 8)


func _tube(key: StringName, points: PackedVector3Array, radius: float, sides: int) -> void:
	var side := Vector3.ZERO
	var rings: Array[PackedVector3Array] = []
	for i in points.size():
		var ahead := (points[mini(i + 1, points.size() - 1)] - points[maxi(i - 1, 0)]).normalized()
		if side == Vector3.ZERO:
			side = ahead.cross(Vector3.UP if absf(ahead.y) < 0.9 else Vector3.RIGHT).normalized()
		side = (side - ahead * side.dot(ahead)).normalized()
		var up := side.cross(ahead)
		var outs := PackedVector3Array()
		for s in sides + 1:
			outs.append(side * cos(TAU * s / sides) + up * sin(TAU * s / sides))
		rings.append(outs)
	var here := Transform3D.IDENTITY
	for i in points.size() - 1:
		for s in sides:
			var n := [rings[i][s], rings[i][s + 1], rings[i + 1][s + 1], rings[i + 1][s]]
			_quad(key, here, [points[i] + n[0] * radius, points[i] + n[1] * radius,
					points[i + 1] + n[2] * radius, points[i + 1] + n[3] * radius], n)
	for end in [0, points.size() - 1]:
		var out := (points[end] - points[1 if end == 0 else end - 1]).normalized()
		for s in sides:
			_tri(key, here, points[end], points[end] + rings[end][s] * radius,
					points[end] + rings[end][s + 1] * radius, out, out, out)


static func _v(point: Vector2, z: float) -> Vector3:
	return Vector3(point.x, point.y, z)


static func _around(point: Vector2, angle: float) -> Vector3:
	return Vector3(point.x * cos(angle), point.y, point.x * sin(angle))


func _quad(key: StringName, where: Transform3D, p: Array, n: Array) -> void:
	_tri(key, where, p[0], p[1], p[2], n[0], n[1], n[2])
	_tri(key, where, p[0], p[2], p[3], n[0], n[2], n[3])


# Turns each triangle to face its normals, so mirrored parts come out right.
func _tri(key: StringName, where: Transform3D, a: Vector3, b: Vector3, c: Vector3,
		na: Vector3, nb: Vector3, nc: Vector3) -> void:
	var to := place * where
	a = to * a
	b = to * b
	c = to * c
	var face := (b - a).cross(c - a)
	if face.length_squared() < 1e-16:
		return
	na = (to.basis * na).normalized()
	nb = (to.basis * nb).normalized()
	nc = (to.basis * nc).normalized()
	if not _points.has(key):
		_points[key] = PackedVector3Array()
		_normals[key] = PackedVector3Array()
	if face.dot(na + nb + nc) > 0.0:
		_points[key].append_array([a, c, b])
		_normals[key].append_array([na, nc, nb])
	else:
		_points[key].append_array([a, b, c])
		_normals[key].append_array([na, nb, nc])
