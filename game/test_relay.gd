extends SceneTree
## Headless test: two Godot WebSocketPeers pair via the relay and exchange a move.
## Run: godot --headless --script res://test_relay.gd

var host: WebSocketPeer
var guest: WebSocketPeer
var code := ""
var peer_joined := false
var move_received := false
var sync_received := false
var phase := 0
var ticks := 0


func _init() -> void:
	host = WebSocketPeer.new()
	guest = WebSocketPeer.new()
	host.connect_to_url("ws://127.0.0.1:8081")
	guest.connect_to_url("ws://127.0.0.1:8081")


func _process(_delta: float) -> bool:
	ticks += 1
	if ticks > 400:
		print("FAIL: timeout")
		quit(1)
		return true
	host.poll()
	guest.poll()

	match phase:
		0:  # wait for both connected
			if host.get_ready_state() == WebSocketPeer.STATE_OPEN and guest.get_ready_state() == WebSocketPeer.STATE_OPEN:
				print("both connected")
				host.send_text(JSON.stringify({"type": "create"}))
				phase = 1
		1:  # wait for room code
			for m in _drain(host):
				if m.get("type") == "created":
					code = str(m.get("code"))
					print("code: ", code)
					guest.send_text(JSON.stringify({"type": "join", "code": code}))
					phase = 2
		2:  # wait for host peer_joined
			for m in _drain(host):
				if m.get("type") == "peer_joined":
					peer_joined = true
					print("peer_joined received")
					host.send_text(JSON.stringify({"type": "move", "from": [0, 6], "to": [0, 4]}))
					phase = 3
		3:  # guest receives the move
			for m in _drain(guest):
				if m.get("type") == "move":
					move_received = true
					print("move received by guest: ", m)
					guest.send_text(JSON.stringify({"type": "sync_request"}))
					phase = 4
		4:  # host receives sync_request and replies with sync
			for m in _drain(host):
				if m.get("type") == "sync_request":
					print("host received sync_request")
					host.send_text(JSON.stringify({"type": "sync", "fen": "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"}))
					phase = 5
		5:  # guest receives the sync
			for m in _drain(guest):
				if m.get("type") == "sync":
					sync_received = true
					print("sync received by guest: ", m.get("fen"))
					if move_received and sync_received:
						print("PASS")
						quit(0)
					else:
						print("FAIL: missing flags")
						quit(1)
					return true
	return false


func _drain(ws: WebSocketPeer) -> Array:
	var out := []
	while ws.get_available_packet_count() > 0:
		var msg = JSON.parse_string(ws.get_packet().get_string_from_utf8())
		if msg is Dictionary:
			out.append(msg)
	return out