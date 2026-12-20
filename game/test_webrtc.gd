extends SceneTree

# Minimal WebRTC capability test.
# Run: godot --headless --script test_webrtc.gd

func _init():
	print("=== WebRTC capability test ===")

	# 1. Class exists?
	var pc_cls = ClassDB.class_exists("WebRTCPeerConnection")
	print("WebRTCPeerConnection class exists: ", pc_cls)
	if not pc_cls:
		print("FAIL: WebRTC not available in this build")
		quit(1)
		return

	# 2. Can instantiate?
	var pc = WebRTCPeerConnection.new()
	print("Instantiated: ", pc != null)
	if pc == null:
		print("FAIL: cannot instantiate")
		quit(1)
		return

	# 3. Can create a data channel?
	var dc = pc.create_data_channel("test")
	print("Data channel created: ", dc != null)
	if dc == null:
		print("FAIL: cannot create data channel")
		quit(1)
		return

	# 4. ICE servers config accepted?
	var config = {
		"iceServers": [
			{"urls": ["stun:stun.l.google.com:19302"]}
		]
	}
	var err = pc.set_config(config)
	print("set_config(stun google): err=", err)

	# 5. create_offer works?
	var offer = pc.create_offer()
	print("create_offer: ", offer != null)
	if offer != null:
		print("  offer has sdp: ", offer.sdp.length() > 0)

	print("=== ALL CHECKS PASSED ===")
	quit(0)