extends Node3D

const BOARD_PATH := "res://assets/models/board/board.glb"
const WHITE_DIR := "res://assets/models/white/"
const BLACK_DIR := "res://assets/models/black/"
const CELL := 0.04
const PIECE_Y := 0.0132

# Тяжёлые фигуры по порядку от a до h.
const BACK_RANK := ["rook", "knight", "bishop", "queen", "king", "bishop", "knight", "rook"]


func _ready() -> void:
	_place_board()
	_place_armies()
	var cam := $Camera3D as Camera3D
	cam.look_at(Vector3(0.0, 0.02, 0.0))


func _place_board() -> void:
	var board: Node3D = load(BOARD_PATH).instantiate()
	add_child(board)


func _place_armies() -> void:
	# Белые: ряды 6 (пешки) и 7 (тяжёлые). Чёрные: ряды 1 и 0.
	for col: int in 8:
		_spawn_piece(WHITE_DIR + BACK_RANK[col] + "_white.glb", col, 7)
		_spawn_piece(WHITE_DIR + "pawn_white.glb", col, 6)
		_spawn_piece(BLACK_DIR + "pawn_black.glb", col, 1)
		_spawn_piece(BLACK_DIR + BACK_RANK[col] + "_black.glb", col, 0)


func _spawn_piece(path: String, col: int, row: int) -> void:
	var piece: Node3D = load(path).instantiate()
	piece.position = Vector3((col - 3.5) * CELL, PIECE_Y, (row - 3.5) * CELL)
	add_child(piece)
