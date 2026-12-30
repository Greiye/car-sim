extends Node3D
## The two-post lift around the car: posts that stand still, or the arms that rise.

const M := preload("../parts/car_mesh_builder.gd")

@export var moving := false


func _ready() -> void:
	var build := M.new()
	for side: float in [-1.0, 1.0]:
		if moving:
			build.box(M.BLACK, Vector3(0.14, 0.5, 0.26), Vector3(side * 1.52, 0.3, 0))
			for z: float in [-1.0, 1.0]:
				build.pipe(M.IRON, [Vector3(side * 1.45, 0.09, z * 0.08), Vector3(side * 0.72, 0.09, z * 0.95)], 0.035, false, 8)
				build.rod(M.RUBBER, 0.055, 0.05, Vector3(side * 0.72, 0.13, z * 0.95))
		else:
			build.box(M.LIFT, Vector3(0.2, 2.7, 0.3), Vector3(side * 1.68, 1.35, 0), Vector3.ZERO, 0.02)
			build.box(M.IRON, Vector3(0.44, 0.025, 0.6), Vector3(side * 1.72, 0.0125, 0))
	var mesh := MeshInstance3D.new()
	mesh.mesh = build.commit()
	add_child(mesh)
