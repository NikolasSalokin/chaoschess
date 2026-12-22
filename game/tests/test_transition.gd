extends SceneTree
## Проверка автолоада Transitions: дождь фигур, вуаль, смена сцены.
## Запуск: godot --headless --path game -s res://tests/test_transition.gd

var _fail := 0


func _init() -> void:
	await process_frame
	var tr = root.get_node_or_null("Transitions")
	_check(tr != null, "автолоад Transitions доступен")
	if tr == null:
		_finish()
		return

	# Оверлей построен в _ready.
	_check(tr._layer != null, "CanvasLayer построен")
	_check(tr._veil != null, "вуаль построена")
	_check(tr._pieces != null, "контейнер фигур построен")
	_check(tr._veil.color.a == 0.0, "вуаль изначально прозрачна")

	# В -s контексте стартовая сцена не загружается — загружаем меню сами.
	change_scene_to_file("res://scenes/menu.tscn")
	await process_frame
	await process_frame
	_check(current_scene != null, "сцена меню загружена")

	# Запускаем переход на ту же сцену (menu -> menu), чтобы не менять стейт.
	var current_path: String = current_scene.scene_file_path
	_check(current_path != "", "текущая сцена имеет путь")
	tr.goto_scene(current_path)

	# Дожидаемся конца перехода (cover 0.4 + reveal 0.55 + hold + запас).
	await create_timer(1.8).timeout

	_check(tr._busy == false, "после перехода _busy сброшен")
	_check(tr._veil.color.a < 0.05, "вуаль снова прозрачна (a=%.3f)" % tr._veil.color.a)
	var visible := 0
	for label in tr._pool:
		if label.visible:
			visible += 1
	_check(visible == 0, "фигуры скрыты (%d видимых)" % visible)
	_check(tr._pool.size() > 0, "пул фигур построен (%d)" % tr._pool.size())

	if _fail == 0:
		print("OK: все проверки перехода прошли")
		quit(0)
	else:
		print("ПРОВАЛ: %d проверок" % _fail)
		quit(1)


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  ok: " + msg)
	else:
		_fail += 1
		print("  FAIL: " + msg)


func _finish() -> void:
	print("ПРОВАЛ: автолоад недоступен")
	quit(1)