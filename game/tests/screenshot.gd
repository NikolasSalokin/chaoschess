extends SceneTree
## Скриншот 3D-сцены для наглядности: godot --path game -s res://tests/screenshot.gd

func _init() -> void:
	await process_frame
	var scene = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame
	await process_frame
	var vp: Viewport = scene.get_viewport()
	var img: Image = vp.get_texture().get_image()
	img.save_png("user://screenshot.png")
	print("OK: screenshot saved")
	quit(0)