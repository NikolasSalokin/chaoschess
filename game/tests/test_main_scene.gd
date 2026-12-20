extends SceneTree
## Интеграционный тест 3D-сцены: клики по клеткам, ходы, анимация, рокировка,
## взятие на проходе, превращение, шах/мат.
## Запуск: godot --headless --path game -s res://tests/test_main_scene.gd

const Logic := preload("res://scripts/chess_logic.gd")

var _fail := 0
var _checks := 0
var _main: Node3D


func _init() -> void:
	await process_frame
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	await process_frame
	await process_frame
	await _test_initial()
	await _test_click_and_move()
	await _test_castling()
	await _test_en_passant()
	await _test_promotion()
	await _test_checkmate()
	await _test_camera_rotation()
	if _fail == 0:
		print("OK: все %d проверок сцены прошли" % _checks)
		quit(0)
	else:
		print("ПРОВАЛ: %d из %d проверок сцены" % [_fail, _checks])
		quit(1)


func _check(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_fail += 1
		print("  FAIL: " + msg)


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _seq(from: Vector2i, to: Vector2i) -> void:
	_main._on_square_clicked(from)
	_main._on_square_clicked(to)


func _test_initial() -> void:
	print("Сцена: стартовая позиция")
	_check(_main._piece_nodes.size() == 32, "32 фигуры на сцене")
	_check(_main._turn_label.text == "Ход белых", "подпись хода")
	_check(_main._markers.get_child_count() == 0, "маркеров нет")
	var cam := _main.get_node("Camera3D") as Camera3D
	for sq in [Vector2i(0, 0), Vector2i(4, 7), Vector2i(7, 4), Vector2i(4, 4), Vector2i(6, 2)]:
		var screen := cam.unproject_position(_main._square_to_world(sq))
		_check(_main._pick_square(screen) == sq, "луч в клетку %s" % str(sq))
	_check(_main._pick_square(Vector2(-500, -500)) == Vector2i(-1, -1), "клик мимо доски")


func _test_click_and_move() -> void:
	print("Сцена: выбор, подсветка, ход")
	_main._on_square_clicked(Vector2i(4, 6))
	_check(_main._selected == Vector2i(4, 6), "пешка e2 выбрана")
	_check(_main._legal_moves.size() == 2, "у пешки e2 два хода")
	_check(_main._markers.get_child_count() == 3, "подсветка: клетка + 2 точки")
	_main._on_square_clicked(Vector2i(4, 6))
	_check(_main._selected == Vector2i(-1, -1), "повторный клик снимает выбор")
	_check(_main._markers.get_child_count() == 0, "маркеры убраны")
	_main._on_square_clicked(Vector2i(0, 0))
	_check(_main._selected == Vector2i(-1, -1), "чужая фигура не выбирается")
	_seq(Vector2i(4, 6), Vector2i(4, 4))
	_check(_main._busy, "идёт анимация хода")
	await _wait(0.5)
	_check(not _main._busy, "анимация завершена")
	_check(_main._logic.get_piece_at(Vector2i(4, 4))["type"] == "pawn", "логика: пешка на e4")
	_check(not _main._piece_nodes.has(Vector2i(4, 6)), "узла на e2 больше нет")
	_check(_main._piece_nodes.has(Vector2i(4, 4)), "узел пешки на e4")
	var n: Node3D = _main._piece_nodes[Vector2i(4, 4)]
	_check(n.position.is_equal_approx(_main._square_to_world(Vector2i(4, 4))), "пешка доехала точно")
	_check(_main._turn_label.text == "Ход чёрных", "ход перешёл к чёрным")
	_check(_main._last_markers.get_child_count() == 2, "подсветка последнего хода")


func _test_castling() -> void:
	print("Сцена: рокировка (1.e4 e5 2.Nf3 Nc6 3.Bc4 Bc5 4.O-O)")
	await _seq_wait(Vector2i(4, 1), Vector2i(4, 3))
	await _seq_wait(Vector2i(6, 7), Vector2i(5, 5))
	await _seq_wait(Vector2i(1, 0), Vector2i(2, 2))
	await _seq_wait(Vector2i(5, 7), Vector2i(2, 4))
	await _seq_wait(Vector2i(5, 0), Vector2i(2, 3))
	_main._on_square_clicked(Vector2i(4, 7))
	var has_castle := false
	for m in _main._legal_moves:
		if m["special"] == "castling" and m["to"] == Vector2i(6, 7):
			has_castle = true
	_check(has_castle, "короткая рокировка в списке ходов")
	_main._on_square_clicked(Vector2i(6, 7))
	await _wait(0.5)
	_check(_main._logic.get_piece_at(Vector2i(6, 7))["type"] == "king", "король на g1")
	_check(_main._logic.get_piece_at(Vector2i(5, 7))["type"] == "rook", "ладья на f1")
	_check(not _main._piece_nodes.has(Vector2i(7, 7)), "h1 пуста (узел ладьи переехал)")
	_check(_main._piece_nodes.has(Vector2i(6, 7)), "узел короля на g1")
	_check(_main._piece_nodes.has(Vector2i(5, 7)), "узел ладьи на f1")
	_check(_main._logic.history.size() == 7, "7 ходов сделано")


func _seq_wait(from: Vector2i, to: Vector2i) -> void:
	_seq(from, to)
	await _wait(0.45)


func _test_en_passant() -> void:
	print("Сцена: взятие на проходе")
	_load("4k3/3p4/8/4P3/8/8/8/4K3 b - - 0 1")
	await _seq_wait(Vector2i(3, 1), Vector2i(3, 3))
	_check(_main._logic.en_passant_target == Vector2i(3, 2), "поле ep = d6")
	_main._on_square_clicked(Vector2i(4, 3))
	var ep_found := false
	for m in _main._legal_moves:
		if m["special"] == "en_passant" and m["to"] == Vector2i(3, 2):
			ep_found = true
	_check(ep_found, "взятие на проходе в списке")
	_main._on_square_clicked(Vector2i(3, 2))
	await _wait(0.5)
	_check(_main._logic.get_piece_at(Vector2i(3, 3)) == null, "чёрная пешка снята (логика)")
	_check(not _main._piece_nodes.has(Vector2i(3, 3)), "узел снятой пешки удалён")
	_check(_main._piece_nodes.has(Vector2i(3, 2)), "белая пешка на d6")
	_check(_main._logic.get_piece_at(Vector2i(3, 2))["color"] == Logic.WHITE, "цвет на d6")


func _test_promotion() -> void:
	print("Сцена: превращение пешки")
	_load("4k3/P7/8/8/8/8/8/4K3 w - - 0 1")
	_main._on_square_clicked(Vector2i(0, 1))
	_main._on_square_clicked(Vector2i(0, 0))
	_check(_main._promotion_layer != null, "открылся попап превращения")
	_check(_main._legal_moves.size() == 4, "у пешки a7 4 превращения")
	var qm: Dictionary = _main._logic.find_legal_move(Vector2i(0, 1), Vector2i(0, 0), "queen")
	_main._choose_promotion(qm)
	_check(_main._promotion_layer == null, "попап закрыт")
	await _wait(0.7)
	_check(_main._logic.get_piece_at(Vector2i(0, 0))["type"] == "queen", "логика: ферзь на a8")
	_check(_main._piece_nodes.has(Vector2i(0, 0)), "узел ферзя на a8")
	_check(_main._piece_nodes.size() == 3, "на доске 3 фигуры")
	_check(_main._turn_label.text == "Ход чёрных — шах!", "подпись: шах чёрным")
	_check(_main._status_markers.get_child_count() == 1, "подсветка короля под шахом")
	_check(not _main._game_over, "игра продолжается")


func _test_checkmate() -> void:
	print("Сцена: мат")
	_load("6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1")
	await _seq_wait(Vector2i(0, 7), Vector2i(0, 0))
	_check(_main._logic.last_result == Logic.RESULT_CHECKMATE, "логика: мат")
	_check(_main._game_over, "флаг конца партии")
	_check(_main._turn_label.text == "Партия окончена", "подпись конца")
	var layer20 := false
	for c in _main.get_children():
		if c is CanvasLayer and c.layer == 20:
			layer20 = true
	_check(layer20, "оверлей результата показан")
	_check(_main._status_markers.get_child_count() == 1, "король под матом подсвечен")


func _test_camera_rotation() -> void:
	print("Сцена: переворот камеры в локальном режиме")
	_load("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1")
	var cam := _main.get_node("Camera3D") as Camera3D
	_main._apply_camera(0, false)
	_check(abs(cam.rotation.y) < 0.01, "камера у белых")
	_seq(Vector2i(4, 6), Vector2i(4, 4))
	await _wait(1.0)
	_check(abs(cam.rotation.y - PI) < 0.01, "после хода белых камера у чёрных")
	_seq(Vector2i(4, 1), Vector2i(4, 3))
	await _wait(1.0)
	_check(abs(cam.rotation.y) < 0.01, "после хода чёрных камера у белых")
	_main._apply_camera(0, false)


func _load(fen: String) -> void:
	_main._logic.load_fen(fen)
	_main._rebuild_pieces()
	_main._game_over = false
	_main._busy = false
	_main._update_status()
