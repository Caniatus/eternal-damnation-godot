extends Node3D

func _ready() -> void:
	var camera := Camera3D.new()
	add_child(camera)
	camera.position = Vector3(6, 8, 6)
	camera.look_at(Vector3.ZERO)
	camera.current = true
	var light := DirectionalLight3D.new()
	add_child(light)
	light.rotation_degrees = Vector3(-55, -35, 0)
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.mesh = PlaneMesh.new()
	floor_mesh.scale = Vector3(6, 1, 6)
	add_child(floor_mesh)
	var label := Label.new()
	label.text = "Eternal Damnation | Teste técnico - Godot"
	add_child(label)
	label.position = Vector2(20, 20)
