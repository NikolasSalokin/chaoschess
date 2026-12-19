extends SceneTree
## Тесты шахматной логики. Запуск:
##   godot --headless --path game -s res://tests/test_chess_logic.gd

const Logic := preload("res://scripts/chess_logic.gd")

const KIWIPETE := "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1"
const EP_POS := "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1"

var _fail := 0
var _checks := 0


func _init() -> void:
	_test_initial()
	_test_perft_initial()
	_test_kiwipete()
	_test_en_passant_position()
	_test_fools_mate()
	_test_castling()
	_test_en_passant()
	_test_promotion()
	_test_mate_and_stalemate()
	_test_pin()
	_test_extension_hooks()
	_test_custom_piece_type()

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


func _perft(logic, depth: int) -> int:
	if depth == 0:
		return 1
	var total := 0
	for entry in logic.get_all_pieces():
		if entry["piece"]["color"] != logic.side_to_move:
			continue
		for m in logic.get_legal_moves(entry["sq"]):
			var rec: Dictionary = logic._apply_move(m)
			total += _perft(logic, depth - 1)
			logic._revert_move(rec)
	return total


func _count_moves(logic) -> int:
	var n := 0
	for entry in logic.get_all_pieces():
		if entry["piece"]["color"] == logic.side_to_move:
			n += logic.get_legal_moves(entry["sq"]).size()
	return n


func _test_initial() -> void:
	print("Тест: стартовая позиция")
	var logic = Logic.new()
	_check(logic.side_to_move == Logic.WHITE, "первый ход у белых")
	_check(logic.get_king_square(Logic.WHITE) == Vector2i(4, 7), "белый король на e1")
	_check(logic.get_king_square(Logic.BLACK) == Vector2i(4, 0), "чёрный король на e8")
	_check(_count_moves(logic) == 20, "20 легальных ходов в начале")
	_check(logic.get_result() == Logic.RESULT_PLAYING, "партия идёт")
	_check(logic.get_piece_at(Vector2i(0, 7))["type"] == "rook", "ладья a1")


func _test_perft_initial() -> void:
	print("Тест: perft стартовой позиции")
	var logic = Logic.new()
	_check(_perft(logic, 1) == 20, "perft(1) = 20")
	_check(_perft(logic, 2) == 400, "perft(2) = 400")
	_check(_perft(logic, 3) == 8902, "perft(3) = 8902")


func _test_kiwipete() -> void:
	print("Тест: Kiwipete (рокировки, связки)")
	var logic = Logic.new()
	logic.load_fen(KIWIPETE)
	_check(_count_moves(logic) == 48, "perft(1) = 48")
	_check(_perft(logic, 2) == 2039, "perft(2) = 2039")
	var castles := 0
	for m in logic.get_legal_moves(Vector2i(4, 7)):
		if m["special"] == "castling":
			castles += 1
	_check(castles == 2, "обе рокировки доступны")


func _test_en_passant_position() -> void:
	print("Тест: позиция 3 (взятие на проходе)")
	var logic = Logic.new()
	logic.load_fen(EP_POS)
	_check(_perft(logic, 1) == 14, "perft(1) = 14")
	_check(_perft(logic, 2) == 191, "perft(2) = 191")
	_check(_perft(logic, 3) == 2812, "perft(3) = 2812")


func _test_fools_mate() -> void:
	print("Тест: мат в 4 хода (fool's mate)")
	var logic = Logic.new()
	_check(logic.make_move(logic.find_legal_move(Vector2i(5, 6), Vector2i(5, 5))), "1. f3")
	_check(logic.make_move(logic.find_legal_move(Vector2i(4, 1), Vector2i(4, 3))), "1... e5")
	_check(logic.make_move(logic.find_legal_move(Vector2i(6, 6), Vector2i(6, 4))), "2. g4")
	_check(logic.make_move(logic.find_legal_move(Vector2i(3, 0), Vector2i(7, 4))), "2... Qh4#")
	_check(logic.last_result == Logic.RESULT_CHECKMATE, "мат")
	_check(logic.history.size() == 4, "4 хода в истории")
	_check(logic.undo_last_move(), "откат последнего хода")
	_check(logic.last_result == Logic.RESULT_PLAYING, "после отката игра идёт")
	_check(logic.side_to_move == Logic.BLACK, "ход снова у чёрных")


func _test_castling() -> void:
	print("Тест: рокировка")
	var logic = Logic.new()
	logic.load_fen(KIWIPETE)
	var m := logic.find_legal_move(Vector2i(4, 7), Vector2i(6, 7))
	_check(m.get("special", "") == "castling", "короткая рокировка найдена")
	_check(logic.make_move(m), "рокировка сделана")
	_check(logic.get_piece_at(Vector2i(6, 7))["type"] == "king", "король на g1")
	_check(logic.get_piece_at(Vector2i(5, 7))["type"] == "rook", "ладья на f1")
	_check(logic.get_piece_at(Vector2i(7, 7)) == null, "h1 пуста")
	logic.undo_last_move()
	_check(logic.get_piece_at(Vector2i(4, 7))["type"] == "king", "откат: король на e1")
	_check(logic.get_piece_at(Vector2i(7, 7))["type"] == "rook", "откат: ладья на h1")
	# Длинная рокировка на пустой доске.
	logic.load_fen("4k3/8/8/8/8/8/8/R3K3 w Q - 0 1")
	var q := logic.find_legal_move(Vector2i(4, 7), Vector2i(2, 7))
	_check(q.get("special", "") == "castling", "длинная рокировка найдена")
	logic.make_move(q)
	_check(logic.get_piece_at(Vector2i(2, 7))["type"] == "king", "король на c1")
	_check(logic.get_piece_at(Vector2i(3, 7))["type"] == "rook", "ладья на d1")
	# Рокировка сквозь битое поле запрещена.
	logic.load_fen("4k3/8/8/8/8/5r2/8/R3K2R w KQ - 0 1")
	_check(logic.find_legal_move(Vector2i(4, 7), Vector2i(6, 7)).is_empty(), "сквозь шах — нельзя")
	_check(not logic.find_legal_move(Vector2i(4, 7), Vector2i(2, 7)).is_empty(), "длинная можно")


func _test_en_passant() -> void:
	print("Тест: взятие на проходе")
	var logic = Logic.new()
	logic.load_fen("4k3/3p4/8/4P3/8/8/8/4K3 b - - 0 1")
	_check(logic.make_move(logic.find_legal_move(Vector2i(3, 1), Vector2i(3, 3))), "d7-d5")
	_check(logic.en_passant_target == Vector2i(3, 2), "поле ep = d6")
	var ep := logic.find_legal_move(Vector2i(4, 3), Vector2i(3, 2))
	_check(ep.get("special", "") == "en_passant", "взятие на проходе найдено")
	_check(logic.make_move(ep), "взятие сделано")
	_check(logic.get_piece_at(Vector2i(3, 3)) == null, "чёрная пешка снята")
	_check(logic.get_piece_at(Vector2i(3, 2))["color"] == Logic.WHITE, "белая пешка на d6")
	# Право на ep живёт один ход.
	logic.load_fen("4k3/3p4/8/4P3/8/8/8/4K3 b - - 0 1")
	logic.make_move(logic.find_legal_move(Vector2i(3, 1), Vector2i(3, 3)))
	logic.make_move(logic.find_legal_move(Vector2i(4, 7), Vector2i(3, 7)))
	_check(logic.find_legal_move(Vector2i(4, 3), Vector2i(3, 2)).is_empty(), "ep истёк")


func _test_promotion() -> void:
	print("Тест: превращение пешки")
	var logic = Logic.new()
	logic.load_fen("4k3/P7/8/8/8/8/8/4K3 w - - 0 1")
	var promos := 0
	for m in logic.get_legal_moves(Vector2i(0, 1)):
		if m["to"] == Vector2i(0, 0):
			promos += 1
	_check(promos == 4, "4 варианта превращения")
	var q := logic.find_legal_move(Vector2i(0, 1), Vector2i(0, 0), "queen")
	_check(not q.is_empty(), "превращение в ферзя найдено")
	logic.make_move(q)
	_check(logic.get_piece_at(Vector2i(0, 0))["type"] == "queen", "на a8 ферзь")
	_check(logic.history.size() == 1, "ход записан")


func _test_mate_and_stalemate() -> void:
	print("Тест: мат и пат")
	var logic = Logic.new()
	logic.load_fen("R5k1/5ppp/8/8/8/8/8/6K1 b - - 0 1")
	_check(logic.is_in_check(Logic.BLACK), "чёрные под шахом")
	_check(logic.get_result() == Logic.RESULT_CHECKMATE, "мат на последней горизонтали")
	logic.load_fen("7k/5K2/6Q1/8/8/8/8/8 b - - 0 1")
	_check(not logic.is_in_check(Logic.BLACK), "пат: не под шахом")
	_check(logic.get_result() == Logic.RESULT_STALEMATE, "пат")


func _test_pin() -> void:
	print("Тест: связка")
	var logic = Logic.new()
	logic.load_fen("4r1k1/8/8/8/8/8/4R3/4K3 w - - 0 1")
	var moves: Array = logic.get_legal_moves(Vector2i(4, 6))
	_check(moves.size() == 6, "у связанной ладьи 6 ходов по линии e")
	for m in moves:
		_check(m["to"].x == 4, "ход остаётся на линии e")


func _test_extension_hooks() -> void:
	print("Тест: хуки способностей")
	var logic = Logic.new()
	logic.load_fen("4k3/8/8/8/8/8/8/1N2K3 w - - 0 1")
	var base: int = logic.get_legal_moves(Vector2i(1, 7)).size()
	var gen := func(sq: Vector2i, piece: Dictionary) -> Array:
		return [logic._base_move(sq, piece, Vector2i(1, 6))]
	_check(logic.add_piece_move_generator(Vector2i(1, 7), gen), "генератор повешен")
	var after: int = logic.get_legal_moves(Vector2i(1, 7)).size()
	_check(after == base + 1, "доп. ход появился (b1-b2)")
	var veto := func(_move: Dictionary) -> bool:
		return false
	logic.before_move_hooks.append(veto)
	_check(not logic.make_move(logic.find_legal_move(Vector2i(1, 7), Vector2i(1, 6))), "хук отменил ход")
	logic.before_move_hooks.clear()
	var fired := [0]
	logic.after_move_hooks.append(func(_move: Dictionary) -> void:
		fired[0] += 1)
	_check(logic.make_move(logic.find_legal_move(Vector2i(1, 7), Vector2i(1, 6))), "ход без вето")
	_check(fired[0] == 1, "хук после хода сработал")


func _test_custom_piece_type() -> void:
	print("Тест: свой тип фигуры (амазонка)")
	var logic = Logic.new()
	logic.load_fen("4k3/8/8/8/8/8/8/3QK3 w - - 0 1")
	logic.register_piece_type("amazon",
		func(sq: Vector2i, piece: Dictionary) -> Array:
			return logic._gen_sliding_moves(sq, piece, Logic.BISHOP_DIRS + Logic.ROOK_DIRS) \
				+ logic._gen_knight_moves(sq, piece))
	logic.get_piece_at(Vector2i(3, 7))["type"] = "amazon"
	_check(logic.get_legal_moves(Vector2i(3, 7)).size() == 21, "амазонка: 17 + 4 хода")
