extends Node3D


func _ready() -> void:
	var cam := $Camera3D as Camera3D
	cam.look_at(Vector3(0.0, 0.02, 0.0))
