extends SceneTree
## Интеграционный тест 3D-режима с ботом: человек ходит белыми, бот отвечает.
## Запуск: godot --headless --path game -s res://tests/test_bot_3d_scene.gd

const Logic := preload("res://scripts/chess_logic_3d.gd")

var _fail := 0
var _checks := 0
var _main: Node3D


func _init() -> void:
	await process_frame
	var gs = root.get_node_or_null("GameState")
	_check(gs != null, "автолоад GameState доступен")
	if gs != null:
		gs.mode = "bot"
		gs.variant = "3d"
		gs.bot_difficulty = "easy"
	_main = load("res://scenes/main_3d.tscn").instantiate()
	root.add_child(_main)
	await process_frame
	await process_frame
	_check(_main._bot != null, "бот создан")
	_check(_main._bot_color == Logic.BLACK, "бот играет за чёрных")
	if gs != null and _main._bot != null:
		_check(_main._bot.get_difficulty_name() == gs.bot_difficulty, "сложность бота взята из GameState")
	await _test_human_move_and_bot_reply()
	if _fail == 0:
		print("OK: все %d проверок 3D-режима с ботом прошли" % _checks)
		quit(0)
	else:
		print("ПРОВАЛ: %d из %d проверок" % [_fail, _checks])
		quit(1)


func _check(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_fail += 1
		print("  FAIL: " + msg)


func _test_human_move_and_bot_reply() -> void:
	print("Сцена 3D: ход человека и ответ бота")
	_check(_main._logic.side_to_move == Logic.WHITE, "первыми ходят белые")
	var move: Dictionary = _main._logic.find_legal_move(Vector3i(4, 6, 0), Vector3i(4, 5, 0))
	_check(not move.is_empty(), "e2-e3 (вперёд на слой 0) найден")
	if move.is_empty():
		return
	_main._do_move(move)
	var waited := 0.0
	while waited < 8.0 and (_main._logic.history.size() < 2 or _main._busy):
		await create_timer(0.1).timeout
		waited += 0.1
	_check(_main._logic.history.size() == 2, "бот сделал ответный ход")
	_check(_main._logic.side_to_move == Logic.WHITE, "снова ход белых")
	_check(_main._busy == false, "сцена не занята после хода бота")
	_check(_main._logic.last_result == Logic.RESULT_PLAYING, "игра продолжается")
