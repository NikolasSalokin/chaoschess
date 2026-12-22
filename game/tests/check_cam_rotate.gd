extends SceneTree
## Проверка: после хода в локальной 3D-игре камера поворачивается к стороне
## следующего игрока. Запуск: godot --headless --path game -s res://tests/check_cam_rotate.gd

const Logic := preload("res://scripts/chess_logic.gd")

var _fail := 0


func _init() -> void:
	await process_frame
	var scene = load("res://scenes/main_3d.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame
	var yaw0: float = scene._yaw
	print("начальный yaw: ", yaw0)
	# В 3D-логике белые пешки стоят на y=6, z=0.
	# Найдём легальный ход любой белой пешки и применим.
	var moved := false
	for x in 8:
		var sq := Vector3i(x, 6, 0)
		var piece = scene._logic.get_piece_at(sq)
		if piece != null and piece["color"] == 0:
			var moves: Array = scene._logic.get_legal_moves(sq)
			if not moves.is_empty():
				scene._do_move(moves[0])
				moved = true
				break
	if not moved:
		print("ПРОВАЛ: не нашли ход")
		quit(1)
		return
	# Дождёмся tween (0.6 с) и конца анимации хода.
	await create_timer(1.5).timeout
	var yaw1: float = scene._yaw
	print("yaw после хода: ", yaw1)
	# После хода белых теперь ход чёрных: камера должна быть со стороны чёрных (yaw ≈ PI).
	var diff := absf(wrapf(yaw1 - PI, -PI, PI))
	if diff > 0.05:
		_fail += 1
		print("  FAIL: yaw не равен PI (diff=", diff, ")")
	else:
		print("OK: камера повернулась к стороне чёрных")
	# Второй ход (чёрных) — камера должна вернуться к yaw ≈ 0.
	for entry in scene._logic.get_all_pieces():
		var sq: Vector3i = entry["sq"]
		var piece = entry["piece"]
		if piece["color"] == 1:
			var moves: Array = scene._logic.get_legal_moves(sq)
			if not moves.is_empty():
				scene._do_move(moves[0])
				break
	await create_timer(1.5).timeout
	var yaw2: float = scene._yaw
	print("yaw после второго хода: ", yaw2)
	if absf(wrapf(yaw2, -PI, PI)) > 0.05:
		_fail += 1
		print("  FAIL: yaw не вернулся к 0")
	else:
		print("OK: камера вернулась к стороне белых")
	if _fail == 0:
		print("OK: все проверки камеры прошли")
		quit(0)
	else:
		print("ПРОВАЛ: ", _fail)
		quit(1)