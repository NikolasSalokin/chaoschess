extends SceneTree
## Интеграционный тест онлайн-режима в 3D: лобби, ход/приём по сети, sync.
## Требует запущенный relay. Запуск:
##   PORT=18082 node server/relay.js &
##   CHESS_RELAY_URL=ws://127.0.0.1:18082 godot --headless --path game -s res://tests/test_online_3d.gd

const Logic := preload("res://scripts/chess_logic_3d.gd")

var _fail := 0
var _checks := 0
var _gs
var _net
var _peer := WebSocketPeer.new()
var _peer_msgs: Array = []
var _net_events: Array = []


func _init() -> void:
	await process_frame
	_gs = root.get_node_or_null("GameState")
	_net = root.get_node_or_null("Net")
	_check(_gs != null, "автолоад GameState доступен")
	_check(_net != null, "автолоад Net доступен")
	if _gs == null or _net == null:
		_finish()
		return
	var url := OS.get_environment("CHESS_RELAY_URL")
	if url == "":
		url = "ws://127.0.0.1:18082"

	_net.room_created.connect(_on_net_event.bind("room_created"))
	_net.peer_joined.connect(func() -> void: _net_events.append({"t": "peer_joined"}))

	# 1. Лобби для 3D теперь открывается (без заглушки WIP).
	_gs.variant = "3d"
	var gm = load("res://scenes/game_mode.tscn").instantiate()
	root.add_child(gm)
	await process_frame
	await process_frame
	gm._on_online_pressed()
	await process_frame
	_check(gm._lobby.visible, "лобби онлайн открывается для 3d")
	_check(not gm._wip_panel.visible, "заглушка WIP не показана для 3d")
	root.remove_child(gm)
	gm.queue_free()
	await process_frame

	# 2. Поднимаем соперника (сырой WebSocket) и создаём комнату через Net.
	_peer.connect_to_url(url)
	await _wait_peer_open(5.0)
	_check(_peer.get_ready_state() == WebSocketPeer.STATE_OPEN, "тестовый соперник подключился к relay")
	_net.connect_to_relay(url)
	_net.create_room("white")
	var code := await _wait_room_code(5.0)
	_check(code != "", "комната создана (код %s)" % code)
	if code != "":
		_peer.send_text(JSON.stringify({"type": "join", "code": code}))
	await _wait_event("peer_joined", 5.0)
	_check(_has_event("peer_joined"), "Net получил peer_joined")

	# 3. Сцена 3D в онлайн-режиме: цвет, камера, отправка хода.
	_gs.mode = "online"
	_gs.variant = "3d"
	_gs.my_color = "white"
	var main = load("res://scenes/main_3d.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	_check(main._my_color == Logic.WHITE, "цвет игрока взят из GameState (белые)")
	_check(absf(main._yaw) < 0.001, "камера белых не развёрнута")
	var move: Dictionary = main._logic.find_legal_move(Vector3i(4, 6, 0), Vector3i(4, 5, 0))
	_check(not move.is_empty(), "ход пешки найден")
	if not move.is_empty():
		main._do_move(move)
	var sent := await _wait_peer_type("move", 5.0)
	_check(not sent.is_empty(), "соперник получил move")
	if not sent.is_empty():
		var f: Array = sent.get("from", [])
		var t: Array = sent.get("to", [])
		_check(f.size() == 3 and t.size() == 3
			and int(f[0]) == 4 and int(f[1]) == 6 and int(f[2]) == 0
			and int(t[0]) == 4 and int(t[1]) == 5 and int(t[2]) == 0,
			"координаты 3D в move ([x,y,z]): %s" % str(sent))
	await _wait_idle(main, 3.0)

	# 4. Ход соперника применяется в 3D-логике.
	_peer.send_text(JSON.stringify({"type": "move", "from": [4, 1, 0], "to": [4, 2, 0], "promotion": ""}))
	await _wait_history(main, 2, 5.0)
	_check(main._logic.history.size() == 2, "ход соперника применён")
	_check(main._logic.side_to_move == Logic.WHITE, "снова ход белых")
	await _wait_idle(main, 3.0)

	# 5. sync_request → соперник получает FEN с 8 слоями.
	_peer.send_text(JSON.stringify({"type": "sync_request"}))
	var sync_msg := await _wait_peer_type("sync", 5.0)
	_check(not sync_msg.is_empty(), "sync отправлен по запросу соперника")
	if not sync_msg.is_empty():
		var fen := str(sync_msg.get("fen", ""))
		_check(fen.split(" ")[0].split("|").size() == 8, "sync FEN: 8 слоёв")
		var l = Logic.new()
		l.load_fen(fen)
		_check(l.side_to_move == Logic.WHITE and l.get_all_pieces().size() == 32,
			"sync FEN читается и совпадает с позицией")

	# 6. sync_received → позиция заменяется, фигуры пересобираются.
	var l2 = Logic.new()
	l2.clear_board()
	l2.place_piece(Vector3i(0, 0, 0), "king", Logic.WHITE)
	l2.place_piece(Vector3i(7, 7, 7), "king", Logic.BLACK)
	l2.side_to_move = Logic.BLACK
	_peer.send_text(JSON.stringify({"type": "sync", "fen": l2.get_fen()}))
	await _wait_sync(main, 2, 5.0)
	_check(main._logic.side_to_move == Logic.BLACK, "sync: сторона хода загружена")
	_check(main._logic.get_all_pieces().size() == 2, "sync: в позиции 2 фигуры")
	_check(main._piece_nodes.size() == 2, "sync: фигуры пересобраны")
	main.queue_free()
	await process_frame

	# 7. Чёрный игрок: камера развёрнута, ходить может только в свой ход.
	_gs.my_color = "black"
	var main_b = load("res://scenes/main_3d.tscn").instantiate()
	root.add_child(main_b)
	await process_frame
	await process_frame
	_check(main_b._my_color == Logic.BLACK, "цвет игрока — чёрные")
	_check(absf(main_b._yaw - PI) < 0.001, "камера чёрных развёрнута на 180°")
	# Сейчас ход чёрных; белая фигура не должна выбираться.
	main_b._on_square_clicked(Vector3i(0, 0, 0))
	_check(main_b._selected == Vector3i(-1, -1, -1), "чёрный игрок не может выбрать белую фигуру")
	main_b.queue_free()
	await process_frame

	_net.close()
	_peer.close()
	_finish()


func _finish() -> void:
	if _fail == 0:
		print("OK: все %d проверок онлайн-3D прошли" % _checks)
		quit(0)
	else:
		print("ПРОВАЛ: %d из %d проверок" % [_fail, _checks])
		quit(1)


func _check(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_fail += 1
		print("  FAIL: " + msg)


func _on_net_event(code: String, color: String, kind: String) -> void:
	_net_events.append({"t": kind, "code": code, "color": color})


func _has_event(kind: String) -> bool:
	for e in _net_events:
		if e.get("t", "") == kind:
			return true
	return false


func _poll_peer() -> void:
	_peer.poll()
	while _peer.get_available_packet_count() > 0:
		var raw := _peer.get_packet().get_string_from_utf8()
		var msg = JSON.parse_string(raw)
		if msg is Dictionary:
			_peer_msgs.append(msg)


func _wait_peer_open(timeout: float) -> void:
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	while Time.get_ticks_msec() < deadline:
		_poll_peer()
		if _peer.get_ready_state() == WebSocketPeer.STATE_OPEN:
			return
		await create_timer(0.03).timeout


func _wait_room_code(timeout: float) -> String:
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	while Time.get_ticks_msec() < deadline:
		for e in _net_events:
			if e.get("t", "") == "room_created":
				return str(e.get("code", ""))
		await process_frame
	return ""


func _wait_event(kind: String, timeout: float) -> void:
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if _has_event(kind):
			return
		await process_frame


func _wait_peer_type(kind: String, timeout: float) -> Dictionary:
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	while Time.get_ticks_msec() < deadline:
		_poll_peer()
		for m in _peer_msgs:
			if m.get("type", "") == kind:
				_peer_msgs.erase(m)
				return m
		await create_timer(0.03).timeout
	return {}


func _wait_history(main: Node, count: int, timeout: float) -> void:
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if main._logic.history.size() >= count:
			return
		await create_timer(0.03).timeout


func _wait_idle(main: Node, timeout: float) -> void:
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if not main._busy:
			return
		await create_timer(0.03).timeout


func _wait_sync(main: Node, pieces: int, timeout: float) -> void:
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if main._logic.get_all_pieces().size() == pieces and main._piece_nodes.size() == pieces:
			return
		await create_timer(0.03).timeout
