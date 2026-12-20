extends Node
## Сетевой клиент ChaosChess для онлайн-режима.
##
## Подключается к relay-серверу (server/relay.js) по WebSocket, создаёт или
## подключается к комнате по коду и пересылает ходы между игроками.
## Сам сервер не хранит партии — только спаривает игроков и ретранслирует
## JSON-сообщения.
##
## Сигналы:
##   relay_connected / relay_disconnected — состояние сокета;
##   room_created(code)  — хост получил код комнаты;
##   room_joined(code)   — гость успешно подключился;
##   peer_joined         — соперник подключился (хост);
##   peer_left           — соперник отключился;
##   move_received(data) — пришёл ход соперника {from:[x,y], to:[x,y], promotion};
##   sync_request_received — соперник просит полную синхронизацию;
##   sync_received(fen)    — пришла FEN-позиция для ресинхронизации;
##   relay_error(msg)    — ошибка от сервера.

signal relay_connected
signal relay_disconnected
signal room_created(code: String)
signal room_joined(code: String)
signal peer_joined
signal peer_left
signal move_received(data: Dictionary)
signal sync_request_received
signal sync_received(fen: String)
signal relay_error(message: String)

## Адрес relay-сервера по умолчанию (локальная разработка).
## Для игры через интернет задайте переменную окружения CHESS_RELAY_URL
## (например "wss://chess-relay.fly.dev") или поменяйте константу ниже.
const RELAY_URL := "ws://127.0.0.1:8081"


func relay_url() -> String:
	var env := OS.get_environment("CHESS_RELAY_URL")
	return env if env != "" else RELAY_URL

var _ws := WebSocketPeer.new()
var _connected := false
var _pending_type := ""
var _pending_payload := {}
var _room_code := ""


func _ready() -> void:
	set_process(true)


func _process(_delta: float) -> void:
	_ws.poll()
	var state := _ws.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN:
		if not _connected:
			_connected = true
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
			relay_disconnected.emit()


func connect_to_relay(url: String = "") -> void:
	if url == "":
		url = relay_url()
	var err := _ws.connect_to_url(url)
	if err != OK:
		push_warning("relay connect failed: " + str(err))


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


func create_room() -> void:
	_pending_type = "create"
	_flush_pending()


func join_room(code: String) -> void:
	_pending_type = "join"
	_pending_payload = {"code": code}
	_flush_pending()


func send_move(from: Vector2i, to: Vector2i, promotion: String) -> void:
	_send_raw("move", {
		"from": [from.x, from.y],
		"to": [to.x, to.y],
		"promotion": promotion,
	})


func send_sync(fen: String) -> void:
	_send_raw("sync", {"fen": fen})


func request_sync() -> void:
	_send_raw("sync_request", {})


func connected() -> bool:
	return _connected


func close() -> void:
	_ws.close()
	_connected = false
	_pending_type = ""
	_pending_payload = {}
	_room_code = ""


func room_code() -> String:
	return _room_code


func _handle(msg: Dictionary) -> void:
	match msg.get("type", ""):
		"created":
			_room_code = str(msg.get("code", ""))
			room_created.emit(_room_code)
		"joined":
			_room_code = str(msg.get("code", ""))
			room_joined.emit(_room_code)
		"peer_joined":
			peer_joined.emit()
		"peer_left":
			peer_left.emit()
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
			relay_error.emit(str(msg.get("error", "")))