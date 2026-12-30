class_name CarRayMesh
extends RefCounted
## Finds where a ray hits a mesh, without physics bodies. Triangles are kept in small boxed
## groups, so a detailed car body stays quick to test.

const GROUP := 48 * 3

var _faces: PackedVector3Array
var _boxes: Array[AABB] = []


func _init(mesh: Mesh) -> void:
	_faces = mesh.get_faces()
	for start in range(0, _faces.size(), GROUP):
		var box := AABB(_faces[start], Vector3.ZERO)
		for i in range(start, mini(start + GROUP, _faces.size())):
			box = box.expand(_faces[i])
		_boxes.append(box.grow(0.0005))


## Distance along `way` to the first hit, or INF. Both are in the mesh's space.
func hit(from: Vector3, way: Vector3) -> float:
	var nearest := INF
	for k in _boxes.size():
		if not _boxes[k].has_point(from) and _boxes[k].intersects_ray(from, way) == null:
			continue
		for i in range(k * GROUP, mini((k + 1) * GROUP, _faces.size()), 3):
			var at: Variant = Geometry3D.ray_intersects_triangle(from, way,
					_faces[i], _faces[i + 1], _faces[i + 2])
			if at != null:
				nearest = minf(nearest, (at - from).dot(way) / way.length_squared())
	return nearest
