extends SceneTree
## Headless test: ChessLogic get_fen/load_fen round-trip.
## Run: godot --headless --script res://test_fen.gd

const Logic := preload("res://scripts/chess_logic.gd")


func _init() -> void:
	var ok := true
	var logic := Logic.new()

	# 1. Стартовая позиция.
	var fen0 := logic.get_fen()
	var expect0 := "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"
	if fen0 != expect0:
		print("FAIL start fen: ", fen0)
		ok = false
	else:
		print("PASS start fen: ", fen0)

	# 2. Round-trip: load_fen(get_fen()) сохраняет позицию.
	logic.load_fen(fen0)
	var fen1 := logic.get_fen()
	if fen1 != fen0:
		print("FAIL round-trip: ", fen1)
		ok = false
	else:
		print("PASS round-trip")

	# 3. Round-trip на середине партии (позиция после 1.e4 e5 2.Nf3 Nc6, ход чёрных).
	logic.load_fen("r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 3 3")
	var nd4 := logic.find_legal_move(Vector2i(2, 2), Vector2i(3, 4))  # Nd4
	if nd4.is_empty():
		print("FAIL: Nd4 not legal in test position")
		ok = false
	else:
		logic.make_move(nd4)
		var fen2 := logic.get_fen()
		logic.load_fen(fen2)
		var fen3 := logic.get_fen()
		if fen2 != fen3:
			print("FAIL mid-game round-trip: ", fen2, " vs ", fen3)
			ok = false
		else:
			print("PASS mid-game round-trip: ", fen2)

	# 4. Рокировка: после O-O права исчезают, позиция корректна.
	logic.load_fen("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1")
	var moves := [
		[Vector2i(4, 6), Vector2i(4, 4)],  # 1.e4
		[Vector2i(4, 1), Vector2i(4, 3)],  # 1...e5
		[Vector2i(6, 7), Vector2i(5, 5)],  # 2.Nf3
		[Vector2i(1, 0), Vector2i(2, 2)],  # 2...Nc6
		[Vector2i(5, 7), Vector2i(2, 4)],  # 3.Bc4
		[Vector2i(3, 1), Vector2i(3, 2)],  # 3...d6
		[Vector2i(4, 7), Vector2i(6, 7)],  # 4.O-O
	]
	for m: Array in moves:
		var mv := logic.find_legal_move(m[0], m[1])
		if mv.is_empty():
			print("FAIL: illegal move in castling test: ", m)
			ok = false
			break
		logic.make_move(mv)
	if ok:
		var fen4 := logic.get_fen()
		if not fen4.begins_with("r1bqkbnr/ppp2ppp/2np4/4p3/2B1P3/5N2/PPPP1PPP/RNBQ1RK1 b"):
			print("FAIL castling fen: ", fen4)
			ok = false
		elif not fen4.ends_with(" kq - 1 4"):
			print("FAIL castling rights/clock: ", fen4)
			ok = false
		else:
			print("PASS castling: ", fen4)

	if ok:
		print("ALL PASS")
		quit(0)
	else:
		print("SOME FAILED")
		quit(1)