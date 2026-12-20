extends SceneTree
## Тесты бота. Запуск:
##   godot --headless --path game -s res://tests/test_bot.gd

const Logic := preload("res://scripts/chess_logic.gd")
const Bot := preload("res://scripts/chess_bot.gd")

var _fail := 0
var _checks := 0


func _init() -> void:
	_test_initial()
	_test_mate_in_one()
	_test_self_play()
	_test_black_to_move()
	if _fail == 0:
		print("OK: все %d проверок бота прошли" % _checks)
		quit(0)
	else:
		print("ПРОВАЛ: %d из %d проверок" % [_fail, _checks])
		quit(1)


func _check(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_fail += 1
		print("  FAIL: " + msg)


func _test_initial() -> void:
	print("Тест: бот находит легальный ход в начале")
	var logic = Logic.new()
	var bot = Bot.new()
	bot.time_limit_ms = 600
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
	print("Тест: бот находит мат в 1")
	var logic = Logic.new()
	logic.load_fen("6k1/5ppp/8/8/8/8/5PPP/R5K1 w - - 0 1")
	var bot = Bot.new()
	bot.time_limit_ms = 600
	var move: Dictionary = bot.choose_move(logic)
	_check(not move.is_empty(), "ход найден")
	if not move.is_empty():
		_check(move["from"] == Vector2i(0, 7) and move["to"] == Vector2i(0, 0),
			"выбран Ra8 (получено %s -> %s)" % [move["from"], move["to"]])
		_check(logic.make_move(move), "ход применяется")
		_check(logic.last_result == Logic.RESULT_CHECKMATE, "получился мат")


func _test_self_play() -> void:
	print("Тест: бот против бота (несколько полуходов)")
	var logic = Logic.new()
	var bot = Bot.new()
	bot.time_limit_ms = 250
	for i in 4:
		var move: Dictionary = bot.choose_move(logic)
		if move.is_empty():
			break
		_check(logic.is_legal_move(move), "полуход %d легален" % i)
		_check(logic.make_move(move), "полуход %d применён" % i)
	_check(logic.history.size() > 0, "партия сыграна")
	_check(logic.last_result == Logic.RESULT_PLAYING, "игра продолжается")


func _test_black_to_move() -> void:
	print("Тест: бот играет за чёрных")
	var logic = Logic.new()
	logic.load_fen("rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1")
	var bot = Bot.new()
	bot.time_limit_ms = 300
	var move: Dictionary = bot.choose_move(logic)
	_check(not move.is_empty(), "ход найден")
	if not move.is_empty():
		_check(move["color"] == Logic.BLACK, "цвет хода — чёрные")
		_check(logic.is_legal_move(move), "ход легален")
		_check(logic.make_move(move), "ход применяется")