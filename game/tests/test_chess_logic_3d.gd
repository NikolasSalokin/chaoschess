extends SceneTree
## Тесты трёхмерной шахматной логики (8x8x8). Запуск:
##   godot --headless --path game -s res://tests/test_chess_logic_3d.gd

const Logic3D := preload("res://scripts/chess_logic_3d.gd")

var _fail := 0
var _checks := 0


func _init() -> void:
	_test_initial()
	_test_pawn_moves()
	_test_pawn_captures()
	_test_knight()
	_test_bishop()
	_test_rook()
	_test_queen()
	_test_king()
	_test_check_and_checkmate()
	_test_stalemate()
	_test_promotion()
	_test_make_and_undo()
	_test_fen_roundtrip()

	if _fail == 0:
		print("OK: все %d проверок прошли" % _checks)
		quit(0)
	else:
		print("ПРОВАЛ: %d из %d проверок" % [_fail, _checks])
		quit(1)


func _check(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_fail += 1
		print("  FAIL: " + msg)


func _dirs_of(moves: Array) -> Dictionary:
	var dirs := {}
	for m in moves:
		var d: Vector3i = m["to"] - m["from"]
		dirs[Vector3i(signi(d.x), signi(d.y), signi(d.z))] = true
	return dirs


func _has_move(moves: Array, to: Vector3i) -> bool:
	for m in moves:
		if m["to"] == to:
			return true
	return false


func _test_initial() -> void:
	var logic = Logic3D.new()
	var pieces: Array = logic.get_all_pieces()
	_check(pieces.size() == 32, "на старте 32 фигуры")
	var all_on_z0 := true
	var white := 0
	var black := 0
	for entry in pieces:
		var sq: Vector3i = entry["sq"]
		if sq.z != 0:
			all_on_z0 = false
		if entry["piece"]["color"] == Logic3D.WHITE:
			white += 1
		else:
			black += 1
	_check(all_on_z0, "все фигуры на нижнем слое z=0")
	_check(white == 16 and black == 16, "по 16 фигур каждого цвета")
	_check(logic.get_piece_at(Vector3i(4, 7, 0))["type"] == "king", "белый король на e1 (4,7,0)")
	_check(logic.get_piece_at(Vector3i(4, 0, 0))["type"] == "king", "чёрный король на e8 (4,0,0)")
	_check(logic.get_result() == Logic3D.RESULT_PLAYING, "стартовая позиция — игра идёт")
	# 16 пешек + 14 коней + 14 ладей + 28 слонов + 21 ферзь + 6 король = 99:
	# фигуры могут уходить вверх по пустым слоям z.
	var total := 0
	for entry in pieces:
		if entry["piece"]["color"] == Logic3D.WHITE:
			total += logic.get_legal_moves(entry["sq"]).size()
	_check(total == 99, "у белых на старте 99 легальных ходов (получено %d)" % total)


func _test_pawn_moves() -> void:
	var logic = Logic3D.new()
	logic.clear_board()
	logic.place_piece(Vector3i(4, 6, 0), "pawn", Logic3D.WHITE)
	var moves: Array = logic.get_pseudo_moves(Vector3i(4, 6, 0))
	_check(moves.size() == 2, "пешка на старте имеет 2 хода (вперёд и вверх), получено %d" % moves.size())
	_check(_has_move(moves, Vector3i(4, 5, 0)), "пешка ходит вперёд (0,-1,0)")
	_check(_has_move(moves, Vector3i(4, 6, 1)), "пешка ходит вверх (0,0,+1)")
	# Занятая клетка впереди блокирует ход вперёд, но не вверх.
	logic.place_piece(Vector3i(4, 5, 0), "pawn", Logic3D.BLACK)
	moves = logic.get_pseudo_moves(Vector3i(4, 6, 0))
	_check(not _has_move(moves, Vector3i(4, 5, 0)), "занятая клетка впереди блокирует ход")
	_check(_has_move(moves, Vector3i(4, 6, 1)), "ход вверх остаётся при блоке впереди")
	# Чёрная пешка идёт в +y.
	logic.clear_board()
	logic.place_piece(Vector3i(4, 1, 0), "pawn", Logic3D.BLACK)
	moves = logic.get_pseudo_moves(Vector3i(4, 1, 0))
	_check(_has_move(moves, Vector3i(4, 2, 0)), "чёрная пешка ходит вперёд (+y)")
	_check(_has_move(moves, Vector3i(4, 1, 1)), "чёрная пешка ходит вверх (+z)")


func _test_pawn_captures() -> void:
	var logic = Logic3D.new()
	logic.clear_board()
	logic.place_piece(Vector3i(3, 3, 3), "pawn", Logic3D.WHITE)
	var targets := [
		Vector3i(2, 2, 3), Vector3i(4, 2, 3),
		Vector3i(2, 2, 4), Vector3i(4, 2, 4),
		Vector3i(3, 2, 4),
	]
	for t in targets:
		logic.place_piece(t, "pawn", Logic3D.BLACK)
	var moves: Array = logic.get_pseudo_moves(Vector3i(3, 3, 3))
	_check(moves.size() == 7, "пешка: 5 взятий + 2 хода вперёд/вверх (получено %d)" % moves.size())
	var all_caps := true
	for t in targets:
		var found := false
		for m in moves:
			if m["to"] == t:
				found = m["captures"] == [t]
		if not found:
			all_caps = false
	_check(all_caps, "пешка бьёт по всем 5 диагоналям: (±1,dir,0), (±1,dir,+1), (0,dir,+1)")
	_check(_has_move(moves, Vector3i(3, 2, 3)) and _has_move(moves, Vector3i(3, 3, 4)), "ходы вперёд и вверх есть")
	var adv_are_captures := false
	for m in moves:
		if m["to"] == Vector3i(3, 2, 3) or m["to"] == Vector3i(3, 3, 4):
			if not m["captures"].is_empty():
				adv_are_captures = true
	_check(not adv_are_captures, "ходы вперёд/вверх не считаются взятием")


func _test_knight() -> void:
	var logic = Logic3D.new()
	logic.clear_board()
	logic.place_piece(Vector3i(3, 3, 3), "knight", Logic3D.WHITE)
	var moves: Array = logic.get_pseudo_moves(Vector3i(3, 3, 3))
	_check(moves.size() == 24, "конь из центра (3,3,3) имеет 24 хода (получено %d)" % moves.size())
	var ok := true
	for m in moves:
		var d: Vector3i = m["to"] - m["from"]
		var comps := [absi(d.x), absi(d.y), absi(d.z)]
		comps.sort()
		if comps != [0, 1, 2]:
			ok = false
	_check(ok, "все ходы коня — перестановки (0,1,2)")
	# Из угла (0,0,0) — 6 ходов (все в положительном октанте).
	logic.clear_board()
	logic.place_piece(Vector3i(0, 0, 0), "knight", Logic3D.WHITE)
	_check(logic.get_pseudo_moves(Vector3i(0, 0, 0)).size() == 6, "конь из угла (0,0,0) имеет 6 ходов")


func _test_bishop() -> void:
	var logic = Logic3D.new()
	logic.clear_board()
	logic.place_piece(Vector3i(3, 3, 3), "bishop", Logic3D.WHITE)
	var moves: Array = logic.get_pseudo_moves(Vector3i(3, 3, 3))
	var dirs := _dirs_of(moves)
	_check(dirs.size() == 12, "слон из центра имеет 12 направлений (получено %d)" % dirs.size())
	var ok := true
	for m in moves:
		var d: Vector3i = m["to"] - m["from"]
		var a := absi(d.x)
		var b := absi(d.y)
		var c := absi(d.z)
		var zero: int = int(d.x == 0) + int(d.y == 0) + int(d.z == 0)
		if not (zero == 1 and ((a == b) or (a == c) or (b == c))):
			ok = false
	_check(ok, "слон ходит только по рёберным диагоналям (одна координата 0, две равны)")
	# Блокировка: своя фигура на (4,4,3) обрывает диагональ (1,1,0).
	logic.place_piece(Vector3i(4, 4, 3), "pawn", Logic3D.WHITE)
	moves = logic.get_pseudo_moves(Vector3i(3, 3, 3))
	_check(not _has_move(moves, Vector3i(4, 4, 3)) and not _has_move(moves, Vector3i(5, 5, 3)), "своя фигура блокирует диагональ слона")


func _test_rook() -> void:
	var logic = Logic3D.new()
	logic.clear_board()
	logic.place_piece(Vector3i(3, 3, 3), "rook", Logic3D.WHITE)
	var moves: Array = logic.get_pseudo_moves(Vector3i(3, 3, 3))
	var dirs := _dirs_of(moves)
	_check(dirs.size() == 6, "ладья из центра имеет 6 направлений-осей (получено %d)" % dirs.size())
	_check(moves.size() == 21, "ладья из центра обходит 7+7+7=21 клетку (получено %d)" % moves.size())


func _test_queen() -> void:
	var logic = Logic3D.new()
	logic.clear_board()
	logic.place_piece(Vector3i(3, 3, 3), "queen", Logic3D.WHITE)
	var moves: Array = logic.get_pseudo_moves(Vector3i(3, 3, 3))
	var dirs := _dirs_of(moves)
	_check(dirs.size() == 18, "ферзь из центра имеет 18 направлений (6 осей + 12 рёбер, получено %d)" % dirs.size())


func _test_king() -> void:
	var logic = Logic3D.new()
	logic.clear_board()
	logic.place_piece(Vector3i(3, 3, 3), "king", Logic3D.WHITE)
	var moves: Array = logic.get_pseudo_moves(Vector3i(3, 3, 3))
	_check(moves.size() == 26, "король из центра имеет 26 ходов (получено %d)" % moves.size())
	_check(_dirs_of(moves).size() == 26, "все 26 направлений короля различны")


func _test_check_and_checkmate() -> void:
	# Простой шах: белая ладья бьёт чёрного короля по оси x.
	var logic = Logic3D.new()
	logic.clear_board()
	logic.place_piece(Vector3i(0, 7, 0), "rook", Logic3D.WHITE)
	logic.place_piece(Vector3i(4, 7, 0), "king", Logic3D.BLACK)
	logic.side_to_move = Logic3D.BLACK
	_check(logic.is_in_check(Logic3D.BLACK), "ладья по оси x даёт шах")
	_check(logic.get_result() == Logic3D.RESULT_PLAYING, "при шахе с выходом это не мат")

	# Мат: чёрный король в углу (7,7,7), все 7 соседних клеток под боем,
	# и сам король под боем нескольких фигур. (6,6,6) держит конь — пространственная
	# диагональ (1,1,1) слону недоступна, это направление единорога.
	logic.clear_board()
	logic.place_piece(Vector3i(7, 7, 7), "king", Logic3D.BLACK)
	logic.place_piece(Vector3i(0, 7, 7), "rook", Logic3D.WHITE)
	logic.place_piece(Vector3i(7, 0, 7), "rook", Logic3D.WHITE)
	logic.place_piece(Vector3i(7, 7, 0), "rook", Logic3D.WHITE)
	logic.place_piece(Vector3i(0, 0, 7), "bishop", Logic3D.WHITE)
	logic.place_piece(Vector3i(0, 7, 0), "bishop", Logic3D.WHITE)
	logic.place_piece(Vector3i(7, 0, 0), "bishop", Logic3D.WHITE)
	logic.place_piece(Vector3i(4, 5, 6), "knight", Logic3D.WHITE)
	logic.side_to_move = Logic3D.BLACK
	_check(logic.is_in_check(Logic3D.BLACK), "чёрный король в шахе")
	var king_moves: Array = logic.get_legal_moves(Vector3i(7, 7, 7))
	_check(king_moves.is_empty(), "у чёрного короля нет легальных ходов (получено %d)" % king_moves.size())
	_check(logic.get_result() == Logic3D.RESULT_CHECKMATE, "позиция — мат")
	_check(not logic.has_any_legal_move(), "у чёрных нет ни одного легального хода")


func _test_stalemate() -> void:
	# Пат: чёрный король (7,7,7) не в шахе, но все 7 соседних клеток под боем.
	var logic = Logic3D.new()
	logic.clear_board()
	logic.place_piece(Vector3i(0, 0, 0), "king", Logic3D.WHITE)
	logic.place_piece(Vector3i(6, 7, 0), "rook", Logic3D.WHITE)
	logic.place_piece(Vector3i(0, 6, 7), "rook", Logic3D.WHITE)
	logic.place_piece(Vector3i(0, 7, 6), "rook", Logic3D.WHITE)
	logic.place_piece(Vector3i(7, 6, 0), "rook", Logic3D.WHITE)
	logic.place_piece(Vector3i(4, 5, 7), "knight", Logic3D.WHITE)
	logic.place_piece(Vector3i(4, 5, 6), "knight", Logic3D.WHITE)
	logic.place_piece(Vector3i(7, 7, 7), "king", Logic3D.BLACK)
	logic.side_to_move = Logic3D.BLACK
	_check(not logic.is_in_check(Logic3D.BLACK), "чёрный король не в шахе")
	_check(logic.get_legal_moves(Vector3i(7, 7, 7)).is_empty(), "у чёрного короля нет легальных ходов")
	_check(not logic.has_any_legal_move(), "у чёрных нет ни одного легального хода")
	_check(logic.get_result() == Logic3D.RESULT_STALEMATE, "позиция — пат")


func _test_promotion() -> void:
	var logic = Logic3D.new()
	logic.clear_board()
	# Белая пешка на предпоследнем ряду — 4 хода превращения вперёд.
	logic.place_piece(Vector3i(0, 1, 0), "pawn", Logic3D.WHITE)
	var moves: Array = logic.get_pseudo_moves(Vector3i(0, 1, 0))
	var promos := 0
	for m in moves:
		if m["to"] == Vector3i(0, 0, 0) and m["promotion"] != "":
			promos += 1
	_check(promos == 4, "пешка на (0,1,0) имеет 4 варианта превращения на (0,0,0), получено %d" % promos)
	# Превращение при движении вверх на последнем ряду (любой z).
	logic.clear_board()
	logic.place_piece(Vector3i(3, 0, 2), "pawn", Logic3D.WHITE)
	moves = logic.get_pseudo_moves(Vector3i(3, 0, 2))
	var up_promos := 0
	for m in moves:
		if m["to"] == Vector3i(3, 0, 3) and m["promotion"] != "":
			up_promos += 1
	_check(up_promos == 4, "пешка на (3,0,2) превращается при ходе вверх на (3,0,3)")
	# Чёрная пешка превращается на y=7.
	logic.clear_board()
	logic.place_piece(Vector3i(0, 6, 0), "pawn", Logic3D.BLACK)
	moves = logic.get_pseudo_moves(Vector3i(0, 6, 0))
	var black_promos := 0
	for m in moves:
		if m["to"] == Vector3i(0, 7, 0) and m["promotion"] != "":
			black_promos += 1
	_check(black_promos == 4, "чёрная пешка превращается на y=7")
	# Превращение в ферзя через make_move.
	logic.clear_board()
	logic.place_piece(Vector3i(0, 1, 0), "pawn", Logic3D.WHITE)
	var pm: Dictionary = logic.find_legal_move(Vector3i(0, 1, 0), Vector3i(0, 0, 0), "queen")
	_check(not pm.is_empty(), "ход с превращением в ферзя найден")
	_check(logic.make_move(pm), "ход с превращением применён")
	_check(logic.get_piece_at(Vector3i(0, 0, 0))["type"] == "queen", "пешка стала ферзём")


func _test_make_and_undo() -> void:
	var logic = Logic3D.new()
	var move: Dictionary = logic.find_legal_move(Vector3i(1, 7, 0), Vector3i(2, 5, 0))
	_check(not move.is_empty(), "ход коня b1->c3 найден")
	_check(logic.make_move(move), "ход коня применён")
	_check(logic.side_to_move == Logic3D.BLACK, "после хода белых ход чёрных")
	_check(logic.history.size() == 1, "история содержит 1 ход")
	_check(logic.get_piece_at(Vector3i(1, 7, 0)) == null, "клетка b1 пуста")
	_check(logic.get_piece_at(Vector3i(2, 5, 0))["type"] == "knight", "конь стоит на c3")
	_check(logic.undo_last_move(), "откат хода выполнен")
	_check(logic.side_to_move == Logic3D.WHITE, "после отката ход белых")
	_check(logic.get_piece_at(Vector3i(1, 7, 0))["type"] == "knight", "конь вернулся на b1")
	_check(logic.get_piece_at(Vector3i(2, 5, 0)) == null, "клетка c3 снова пуста")


func _test_fen_roundtrip() -> void:
	var logic = Logic3D.new()
	var move: Dictionary = logic.find_legal_move(Vector3i(4, 6, 0), Vector3i(4, 5, 0))
	_check(logic.make_move(move), "ход пешки для FEN применён")
	var fen: String = logic.get_fen()
	_check(fen.split(" ")[0].split("|").size() == 8, "FEN: 8 слоёв")
	var copy = Logic3D.new()
	copy.load_fen(fen)
	_check(copy.side_to_move == Logic3D.BLACK, "FEN: сторона хода чёрных")
	_check(copy.get_all_pieces().size() == 32, "FEN: 32 фигуры")
	_check(copy.get_piece_at(Vector3i(4, 6, 0)) == null, "FEN: e2 пуста")
	var p = copy.get_piece_at(Vector3i(4, 5, 0))
	_check(p != null and p["type"] == "pawn" and p["color"] == Logic3D.WHITE,
		"FEN: белая пешка на e3")
	# Ход на другой слой и превращение переживают сериализацию.
	copy.place_piece(Vector3i(0, 0, 3), "queen", Logic3D.BLACK)
	var fen2: String = copy.get_fen()
	var copy2 = Logic3D.new()
	copy2.load_fen(fen2)
	var q = copy2.get_piece_at(Vector3i(0, 0, 3))
	_check(q != null and q["type"] == "queen" and q["color"] == Logic3D.BLACK,
		"FEN: чёрный ферзь на слое 3")
	_check(copy2.side_to_move == Logic3D.BLACK, "FEN: сторона хода сохранилась")
	# Загрузка FEN сбрасывает историю.
	_check(copy2.history.is_empty(), "FEN: история очищена")
