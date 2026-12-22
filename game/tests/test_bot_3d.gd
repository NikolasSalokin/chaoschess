extends SceneTree
## Тесты 3D-бота. Запуск:
##   godot --headless --path game -s res://tests/test_bot_3d.gd

const Logic := preload("res://scripts/chess_logic_3d.gd")
const Bot := preload("res://scripts/chess_bot_3d.gd")

var _fail := 0
var _checks := 0


func _init() -> void:
	_test_initial()
	_test_mate_in_one()
	_test_self_play()
	_test_black_to_move()
	_test_difficulty_presets()
	_test_difficulty_depth()
	_test_mate_in_one_all_difficulties()
	_test_easy_random_move_legal()
	if _fail == 0:
		print("OK: все %d проверок 3D-бота прошли" % _checks)
		quit(0)
	else:
		print("ПРОВАЛ: %d из %d проверок" % [_fail, _checks])
		quit(1)


func _check(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_fail += 1
		print("  FAIL: " + msg)


## Позиция с матом в 1: белые ладьи/кони запирают чёрного короля в (7,7,7),
## ладья (0,0,7) уходит по x на (7,0,7) или по y на (0,7,7) — мат.
func _mate_in_one_position() -> Logic:
	var logic = Logic.new()
	logic.clear_board()
	logic.place_piece(Vector3i(0, 0, 0), "king", Logic.WHITE)
	logic.place_piece(Vector3i(0, 0, 7), "rook", Logic.WHITE)
	logic.place_piece(Vector3i(6, 7, 0), "rook", Logic.WHITE)
	logic.place_piece(Vector3i(0, 7, 6), "rook", Logic.WHITE)
	logic.place_piece(Vector3i(7, 6, 0), "rook", Logic.WHITE)
	logic.place_piece(Vector3i(4, 5, 7), "knight", Logic.WHITE)
	logic.place_piece(Vector3i(4, 5, 6), "knight", Logic.WHITE)
	logic.place_piece(Vector3i(7, 7, 7), "king", Logic.BLACK)
	logic.side_to_move = Logic.WHITE
	return logic


func _test_initial() -> void:
	print("Тест: 3D-бот находит легальный ход в начале")
	var logic = Logic.new()
	var bot = Bot.new()
	bot.time_limit_ms = 800
	var t0 := Time.get_ticks_msec()
	var move: Dictionary = bot.choose_move(logic)
	var dt := Time.get_ticks_msec() - t0
	_check(not move.is_empty(), "ход найден")
	if not move.is_empty():
		_check(logic.is_legal_move(move), "ход легален")
	_check(dt < 3000, "уложился в разумное время (%d мс)" % dt)
	print("  время на ход: %d мс" % dt)
	_check(logic.make_move(move), "ход применяется")


func _test_mate_in_one() -> void:
	print("Тест: 3D-бот находит мат в 1")
	var logic = _mate_in_one_position()
	_check(not logic.is_in_check(Logic.BLACK), "до хода чёрные не в шахе")
	var bot = Bot.new()
	bot.time_limit_ms = 1500
	var move: Dictionary = bot.choose_move(logic)
	_check(not move.is_empty(), "ход найден")
	if not move.is_empty():
		_check(move["from"] == Vector3i(0, 0, 7),
			"выбран ход ладьёй с (0,0,7) (получено %s -> %s)" % [move["from"], move["to"]])
		_check(logic.make_move(move), "ход применяется")
		_check(logic.last_result == Logic.RESULT_CHECKMATE, "получился мат")


func _test_self_play() -> void:
	print("Тест: 3D-бот против бота (несколько полуходов)")
	var logic = Logic.new()
	var bot = Bot.new()
	bot.time_limit_ms = 300
	for i in 4:
		var move: Dictionary = bot.choose_move(logic)
		if move.is_empty():
			break
		_check(logic.is_legal_move(move), "полуход %d легален" % i)
		_check(logic.make_move(move), "полуход %d применён" % i)
	_check(logic.history.size() > 0, "партия сыграна")
	_check(logic.last_result == Logic.RESULT_PLAYING, "игра продолжается")


func _test_black_to_move() -> void:
	print("Тест: 3D-бот играет за чёрных")
	var logic = Logic.new()
	var first: Dictionary = logic.find_legal_move(Vector3i(4, 6, 0), Vector3i(4, 5, 0))
	_check(not first.is_empty(), "ход белой пешки найден")
	if not first.is_empty():
		_check(logic.make_move(first), "ход белой пешки применён")
	var bot = Bot.new()
	bot.time_limit_ms = 400
	var move: Dictionary = bot.choose_move(logic)
	_check(not move.is_empty(), "ход найден")
	if not move.is_empty():
		_check(move["color"] == Logic.BLACK, "цвет хода — чёрные")
		_check(logic.is_legal_move(move), "ход легален")
		_check(logic.make_move(move), "ход применяется")


func _test_difficulty_presets() -> void:
	print("Тест: пресеты сложности 3D-бота")
	var bot = Bot.new()
	_check(bot.difficulty == Bot.Difficulty.HARD, "по умолчанию HARD")
	_check(bot.get_difficulty_name() == "hard", "имя по умолчанию hard")
	_check(bot.depth == 3 and bot.time_limit_ms == 4000, "параметры HARD по умолчанию")
	_check(bot.use_quiescence and bot.eval_noise == 0.0 and bot.random_move_chance == 0.0,
		"эвристики HARD по умолчанию")

	bot.set_difficulty(Bot.Difficulty.EASY)
	_check(bot.difficulty == Bot.Difficulty.EASY and bot.get_difficulty_name() == "easy",
		"enum EASY установлен")
	_check(bot.depth == 1 and bot.time_limit_ms == 500 and not bot.use_quiescence,
		"параметры EASY")
	_check(bot.eval_noise > 0.0 and bot.random_move_chance > 0.0, "EASY добавляет шум/случайность")

	bot.set_difficulty("Medium")
	_check(bot.difficulty == Bot.Difficulty.MEDIUM and bot.get_difficulty_name() == "medium",
		"строка Medium (регистр не важен)")
	_check(bot.depth == 2 and bot.time_limit_ms == 1500 and bot.use_quiescence,
		"параметры MEDIUM")
	_check(bot.eval_noise == 20.0 and bot.random_move_chance == 0.0, "шум MEDIUM")

	bot.set_difficulty(&"easy")
	_check(bot.difficulty == Bot.Difficulty.EASY, "StringName easy")

	var preset_before: Dictionary = Bot.DIFFICULTY_PRESETS[Bot.Difficulty.EASY].duplicate()
	bot.set_difficulty("impossible")
	bot.set_difficulty(99)
	_check(bot.difficulty == Bot.Difficulty.EASY, "неверные значения не меняют сложность")
	_check(bot.depth == preset_before["depth"] and bot.time_limit_ms == preset_before["time_limit_ms"],
		"неверные значения не меняют параметры")

	var easy_bot = Bot.new("easy")
	_check(easy_bot.difficulty == Bot.Difficulty.EASY, "конструктор принимает строку")
	var hard_bot = Bot.new(Bot.Difficulty.HARD)
	_check(hard_bot.difficulty == Bot.Difficulty.HARD, "конструктор принимает enum")


## Позиция с малым числом фигур — на ней глубину можно проверить без таймаута.
func _sparse_position() -> Logic:
	var logic = Logic.new()
	logic.clear_board()
	logic.place_piece(Vector3i(0, 0, 0), "king", Logic.WHITE)
	logic.place_piece(Vector3i(0, 0, 7), "rook", Logic.WHITE)
	logic.place_piece(Vector3i(7, 7, 7), "king", Logic.BLACK)
	logic.side_to_move = Logic.WHITE
	return logic


func _test_difficulty_depth() -> void:
	print("Тест: глубина поиска по уровням сложности")
	for level in [Bot.Difficulty.EASY, Bot.Difficulty.MEDIUM, Bot.Difficulty.HARD]:
		var logic = _sparse_position()
		var bot = Bot.new(level)
		bot.random_move_chance = 0.0
		var move: Dictionary = bot.choose_move(logic)
		_check(not move.is_empty(), "уровень %s: ход найден" % level)
		if not move.is_empty():
			_check(logic.is_legal_move(move), "уровень %s: ход легален" % level)
		_check(bot.last_depth_reached == bot.depth,
			"уровень %s: достигнута глубина %d (получено %d)" % [level, bot.depth, bot.last_depth_reached])


func _test_mate_in_one_all_difficulties() -> void:
	print("Тест: мат в 1 на всех уровнях сложности")
	for level in [Bot.Difficulty.EASY, Bot.Difficulty.MEDIUM, Bot.Difficulty.HARD]:
		var logic = _mate_in_one_position()
		var bot = Bot.new(level)
		# Отключаем случайный ход у лёгкого уровня — проверяем именно поиск.
		bot.random_move_chance = 0.0
		var move: Dictionary = bot.choose_move(logic)
		_check(not move.is_empty(), "уровень %s: ход найден" % level)
		if not move.is_empty():
			_check(move["from"] == Vector3i(0, 0, 7),
				"уровень %s: выбран ход ладьёй с (0,0,7) (получено %s -> %s)" % [level, move["from"], move["to"]])
			_check(logic.make_move(move) and logic.last_result == Logic.RESULT_CHECKMATE,
				"уровень %s: получился мат" % level)


func _test_easy_random_move_legal() -> void:
	print("Тест: случайный ход лёгкого уровня легален")
	var logic = Logic.new()
	var bot = Bot.new(Bot.Difficulty.EASY)
	bot.random_move_chance = 1.0
	for i in 5:
		logic = Logic.new()
		var move: Dictionary = bot.choose_move(logic)
		_check(not move.is_empty(), "случайный ход %d найден" % i)
		_check(bot.last_depth_reached == 0, "при случайном ходе поиск не запускался")
		if not move.is_empty():
			_check(logic.is_legal_move(move), "случайный ход %d легален" % i)
