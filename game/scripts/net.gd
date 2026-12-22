extends Node
## Сетевой клиент ChaosChess для онлайн-режима.
##
## Подключается к relay-серверу (server/relay.js) по WebSocket, создаёт или
## подключается к комнате по коду (или встаёт в очередь быстрого подбора) и
## пересылает ходы между игроками. Сам сервер не хранит партии — только
## спаривает игроков и ретранслирует JSON-сообщения.
##
## Сигналы:
##   relay_connected / relay_disconnected — состояние сокета;
##   room_created(code, color) — хост получил код комнаты и свой цвет;
##   room_joined(code, color)  — гость успешно подключился, его цвет;
##   match_queued              — поставлен в очередь быстрого подбора;
##   match_found(code, color)  — быстрый подбор нашёл соперника;
##   peer_joined               — соперник подключился (хост);
##   peer_left                 — соперник отключился (окончательно);
##   peer_disconnected         — соперник пропал, сервер ждёт его возврата 60с;
##   peer_rejoined             — соперник вернулся;
##   reconnecting / rejoined(color) — авто-переподключение нашего сокета;
##   move_received(data)       — пришёл ход соперника {from:[x,y], to:[x,y], promotion};
##   sync_request_received     — соперник просит полную синхронизацию;
##   sync_received(fen)        — пришла FEN-позиция для ресинхронизации;
##   relay_error(msg)          — ошибка от сервера.

signal relay_connected
signal relay_disconnected
signal room_created(code: String, color: String)
signal room_joined(code: String, color: String)
signal match_queued
signal match_found(code: String, color: String)
signal peer_joined
signal peer_left
signal peer_disconnected
signal peer_rejoined
signal reconnecting
signal rejoined(color: String)
signal move_received(data: Dictionary)
signal sync_request_received
signal sync_received(fen: String)
signal relay_error(message: String)

## Адрес relay-сервера по умолчанию (локальная разработка).
## Для игры через интернет задайте переменную окружения CHESS_RELAY_URL
## (например "wss://chess-relay.fly.dev") или поменяйте константу ниже.
const RELAY_URL := "ws://127.0.0.1:8081"

const RECONNECT_GRACE_MS := 60000
const RECONNECT_INTERVAL_MS := 2000


func relay_url() -> String:
	var env := OS.get_environment("CHESS_RELAY_URL")
	return env if env != "" else RELAY_URL

var _ws := WebSocketPeer.new()
var _connected := false
var _pending_type := ""
var _pending_payload := {}
var _room_code := ""
var _room_token := ""
var _my_color := ""
var _url := ""
var _reconnecting := false
var _reconnect_deadline_ms := 0
var _next_reconnect_ms := 0


func _ready() -> void:
	set_process(true)


func _process(_delta: float) -> void:
	_ws.poll()
	var state := _ws.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN:
		if not _connected:
			_connected = true
			if _reconnecting:
				_send_raw("rejoin", {"code": _room_code, "token": _room_token})
			else:
				relay_connected.emit()
				_flush_pending()
		while _ws.get_available_packet_count() > 0:
			var raw := _ws.get_packet()
			var msg = JSON.parse_string(raw.get_string_from_utf8())
			if msg is Dictionary:
				_handle(msg)
	elif state == WebSocketPeer.STATE_CLOSED:
		if _connected:
			_connected = false
			_on_socket_closed()
		elif _reconnecting:
			_try_reconnect_if_due()


func connect_to_relay(url: String = "") -> void:
	if url == "":
		url = relay_url()
	_url = url
	_reconnecting = false
	_pending_type = ""
	_pending_payload = {}
	_connected = false
	if _ws.get_ready_state() != WebSocketPeer.STATE_CLOSED:
		_ws.close()
	_ws = WebSocketPeer.new()
	var err := _ws.connect_to_url(url)
	if err != OK:
		push_warning("relay connect failed: " + str(err))


func _on_socket_closed() -> void:
	if _room_code != "" and _room_token != "":
		if not _reconnecting:
			_reconnecting = true
			var now := Time.get_ticks_msec()
			_reconnect_deadline_ms = now + RECONNECT_GRACE_MS
			_next_reconnect_ms = now + RECONNECT_INTERVAL_MS
			reconnecting.emit()
	else:
		relay_disconnected.emit()


func _try_reconnect_if_due() -> void:
	var now := Time.get_ticks_msec()
	if now >= _reconnect_deadline_ms:
		_reconnecting = false
		_clear_room_state()
		relay_disconnected.emit()
		return
	if now < _next_reconnect_ms:
		return
	_next_reconnect_ms = now + RECONNECT_INTERVAL_MS
	_ws = WebSocketPeer.new()
	var err := _ws.connect_to_url(_url)
	if err != OK:
		push_warning("relay reconnect failed: " + str(err))


func _flush_pending() -> void:
	if _pending_type != "" and _connected:
		_send_raw(_pending_type, _pending_payload)
		_pending_type = ""
		_pending_payload = {}


func _send_raw(type: String, payload: Dictionary) -> void:
	var msg := {"type": type}
	for k in payload:
		msg[k] = payload[k]
	_ws.send_text(JSON.stringify(msg))


func create_room(color: String = "white") -> void:
	_pending_type = "create"
	_pending_payload = {"color": color}
	_flush_pending()


func join_room(code: String) -> void:
	_pending_type = "join"
	_pending_payload = {"code": code}
	_flush_pending()


func find_match() -> void:
	_pending_type = "quick"
	_pending_payload = {}
	_flush_pending()


func cancel_match() -> void:
	if _pending_type == "quick":
		_pending_type = ""
		_pending_payload = {}
	if _connected:
		_send_raw("cancel_quick", {})


func send_move(from, to, promotion: String) -> void:
	# from/to — Vector2i (2D) или Vector3i (3D): в JSON уходит [x,y] или [x,y,z].
	var from_arr: Array = [from.x, from.y]
	var to_arr: Array = [to.x, to.y]
	if from is Vector3i:
		from_arr.append(from.z)
	if to is Vector3i:
		to_arr.append(to.z)
	_send_raw("move", {
		"from": from_arr,
		"to": to_arr,
		"promotion": promotion,
	})


func send_sync(fen: String) -> void:
	_send_raw("sync", {"fen": fen})


func request_sync() -> void:
	_send_raw("sync_request", {})


func connected() -> bool:
	return _connected


func close() -> void:
	if _connected and _room_code != "":
		_send_raw("leave", {})
	_ws.close()
	_connected = false
	_reconnecting = false
	_pending_type = ""
	_pending_payload = {}
	_clear_room_state()


func _clear_room_state() -> void:
	_room_code = ""
	_room_token = ""
	_my_color = ""


func room_code() -> String:
	return _room_code


func my_color() -> String:
	return _my_color


func _handle(msg: Dictionary) -> void:
	match msg.get("type", ""):
		"created":
			_room_code = str(msg.get("code", ""))
			_room_token = str(msg.get("token", ""))
			_my_color = str(msg.get("color", "white"))
			room_created.emit(_room_code, _my_color)
		"joined":
			_room_code = str(msg.get("code", ""))
			_room_token = str(msg.get("token", ""))
			_my_color = str(msg.get("color", "black"))
			room_joined.emit(_room_code, _my_color)
		"queued":
			match_queued.emit()
		"matched":
			_room_code = str(msg.get("code", ""))
			_room_token = str(msg.get("token", ""))
			_my_color = str(msg.get("color", "white"))
			match_found.emit(_room_code, _my_color)
		"peer_joined":
			peer_joined.emit()
		"peer_left":
			peer_left.emit()
		"peer_disconnected":
			peer_disconnected.emit()
		"peer_rejoined":
			peer_rejoined.emit()
		"rejoined":
			_reconnecting = false
			_room_code = str(msg.get("code", _room_code))
			_room_token = str(msg.get("token", _room_token))
			_my_color = str(msg.get("color", _my_color))
			rejoined.emit(_my_color)
		"move":
			var data := {}
			for k in ["from", "to", "promotion"]:
				if msg.has(k):
					data[k] = msg[k]
			move_received.emit(data)
		"sync_request":
			sync_request_received.emit()
		"sync":
			sync_received.emit(str(msg.get("fen", "")))
		"error":
			var err := str(msg.get("error", ""))
			relay_error.emit(err)
			if _reconnecting:
				_reconnecting = false
				_clear_room_state()
				relay_disconnected.emit()
