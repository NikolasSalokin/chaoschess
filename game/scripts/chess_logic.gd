class_name ChessLogic
extends RefCounted
## Шахматная логика ChaosChess без привязки к сцене.
##
## Доска 8x8: board[row][col]; row 0 — сторона чёрных, row 7 — белых.
## Клетка — Vector2i(col, row), col 0 = линия a, row 7 = первая горизонталь белых.
## Фигура — Dictionary {"type": String, "color": int, "moved": bool}; можно
## добавлять свои поля (способности и т.п.).
## Ход — Dictionary:
##   from / to   Vector2i
##   type / color  тип и цвет ходящей фигуры
##   captures    Array[Vector2i] — клетки, откуда снимаются фигуры (обычно [to])
##   promotion   String — тип после превращения ("" если нет)
##   special     "" | "en_passant" | "castling"
##   rook_move   null | [from, to] — ход ладьи при рокировке
##
## Расширение (новые фигуры, карты способностей):
##  - register_piece_type(type, move_gen, attack_gen) — новый тип фигуры;
##  - add_piece_move_generator(sq, gen) — доп. ходы конкретной фигуре (карта/бафф);
##  - extra_move_providers — глобальные доп. ходы (телепорт, своп и т.п.);
##  - rules — флаги-правила модов (например, "pawns_move_backward");
##  - before_move_hooks(move)->bool (false отменяет), after_move_hooks(move),
##    capture_hooks(sq, piece, by_color) — способности на события;
##  - сигналы move_made / game_finished — для UI и способностей.

signal move_made(move: Dictionary)
signal game_finished(result: int, winner: int)

const WHITE := 0
const BLACK := 1

const RESULT_PLAYING := 0
const RESULT_CHECKMATE := 1
const RESULT_STALEMATE := 2

const BACK_RANK := ["rook", "knight", "bishop", "queen", "king", "bishop", "knight", "rook"]
const PROMOTION_TYPES := ["queen", "rook", "bishop", "knight"]

const KNIGHT_DELTAS := [
	Vector2i(1, 2), Vector2i(2, 1), Vector2i(2, -1), Vector2i(1, -2),
	Vector2i(-1, -2), Vector2i(-2, -1), Vector2i(-2, 1), Vector2i(-1, 2),
]
const BISHOP_DIRS := [Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
const ROOK_DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const KING_DELTAS := [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
]

var board: Array = []
var side_to_move: int = WHITE
var en_passant_target = null
var halfmove_clock: int = 0
var fullmove_number: int = 1
var last_result: int = RESULT_PLAYING

## История партии: записи для отката (см. _apply_move). history.pop_back() + _revert_move() — будущий undo.
var history: Array = []

## Генераторы ходов: type -> Callable(sq: Vector2i, piece: Dictionary) -> Array ходов.
var move_generators: Dictionary = {}
## Атаки нестандартных типов: type -> Callable(board, sq, piece, target_sq) -> bool.
var custom_attack_generators: Dictionary = {}

## --- Механики и способности (карты) ---
## Флаги правил, которые читают генераторы ходов (моды, карты).
var rules: Dictionary = {}
## Глобальные доп. генераторы ходов: Callable(logic, sq, piece) -> Array ходов.
var extra_move_providers: Array = []
## Хуки: Callable(move) -> bool; false отменяет ход (до применения).
var before_move_hooks: Array = []
## Хуки после хода: Callable(move).
var after_move_hooks: Array = []
## Хуки взятия: Callable(sq: Vector2i, piece: Dictionary, by_color: int).
var capture_hooks: Array = []


func _init() -> void:
	reset()


# ---------------------------------------------------------------- состояние

func reset() -> void:
	board = []
	for r in 8:
		var row: Array = []
		row.resize(8)
		board.append(row)
	side_to_move = WHITE
	en_passant_target = null
	halfmove_clock = 0
	fullmove_number = 1
	last_result = RESULT_PLAYING
	history = []
	move_generators = {
		"pawn": Callable(self, "_gen_pawn_moves"),
		"knight": Callable(self, "_gen_knight_moves"),
		"bishop": func(sq: Vector2i, piece: Dictionary) -> Array:
			return _gen_sliding_moves(sq, piece, BISHOP_DIRS),
		"rook": func(sq: Vector2i, piece: Dictionary) -> Array:
			return _gen_sliding_moves(sq, piece, ROOK_DIRS),
		"queen": func(sq: Vector2i, piece: Dictionary) -> Array:
			return _gen_sliding_moves(sq, piece, BISHOP_DIRS + ROOK_DIRS),
		"king": Callable(self, "_gen_king_moves"),
	}
	custom_attack_generators = {}
	rules = {}
	extra_move_providers = []
	before_move_hooks = []
	after_move_hooks = []
	capture_hooks = []
	for col in 8:
		place_piece(Vector2i(col, 0), BACK_RANK[col], BLACK)
		place_piece(Vector2i(col, 1), "pawn", BLACK)
		place_piece(Vector2i(col, 6), "pawn", WHITE)
		place_piece(Vector2i(col, 7), BACK_RANK[col], WHITE)


func place_piece(sq: Vector2i, type: String, color: int, moved: bool = false) -> void:
	if not in_bounds(sq):
		return
	board[sq.y][sq.x] = {"type": type, "color": color, "moved": moved}


func get_piece_at(sq: Vector2i):
	if not in_bounds(sq):
		return null
	return board[sq.y][sq.x]


func get_all_pieces() -> Array:
	var out: Array = []
	for row in 8:
		for col in 8:
			var p = board[row][col]
			if p != null:
				out.append({"sq": Vector2i(col, row), "piece": p})
	return out


func get_king_square(color: int) -> Vector2i:
	return _find_king(board, color)


func _find_king(b: Array, color: int) -> Vector2i:
	for row in 8:
		for col in 8:
			var p = b[row][col]
			if p != null and p["type"] == "king" and p["color"] == color:
				return Vector2i(col, row)
	return Vector2i(-1, -1)


static func in_bounds(sq: Vector2i) -> bool:
	return sq.x >= 0 and sq.x < 8 and sq.y >= 0 and sq.y < 8


static func opposite(color: int) -> int:
	return BLACK if color == WHITE else WHITE


func _piece_on(b: Array, sq: Vector2i):
	if sq.x < 0 or sq.x > 7 or sq.y < 0 or sq.y > 7:
		return null
	return b[sq.y][sq.x]


# ---------------------------------------------------------------- регистрация типов

func register_piece_type(type: String, move_generator: Callable, attack_generator: Callable = Callable()) -> void:
	move_generators[type] = move_generator
	if attack_generator.is_valid():
		custom_attack_generators[type] = attack_generator


# ---------------------------------------------------------------- генерация ходов

func get_pseudo_moves(sq: Vector2i) -> Array:
	var piece = get_piece_at(sq)
	if piece == null:
		return []
	var moves: Array = []
	var gen: Callable = move_generators.get(piece["type"])
	if gen != null:
		moves.append_array(gen.call(sq, piece))
	# Доп. ходы от карт/способностей, повешенных на фигуру.
	for extra in piece.get("extra_move_generators", []):
		moves.append_array(extra.call(sq, piece))
	# Глобальные доп. ходы (моды, телепорт и т.п.).
	for provider in extra_move_providers:
		moves.append_array(provider.call(self, sq, piece))
	return moves


## Вешает доп. генератор ходов на конкретную фигуру (карта способности).
func add_piece_move_generator(sq: Vector2i, generator: Callable) -> bool:
	var piece = get_piece_at(sq)
	if piece == null:
		return false
	if not piece.has("extra_move_generators"):
		piece["extra_move_generators"] = []
	piece["extra_move_generators"].append(generator)
	return true


func get_legal_moves(sq: Vector2i) -> Array:
	var piece = get_piece_at(sq)
	if piece == null or piece["color"] != side_to_move:
		return []
	var res: Array = []
	for move in get_pseudo_moves(sq):
		var rec: Dictionary = _apply_move(move)
		var illegal: bool = _is_in_check(board, piece["color"])
		_revert_move(rec)
		if not illegal:
			res.append(move)
	return res


func find_legal_move(from: Vector2i, to: Vector2i, promotion: String = "") -> Dictionary:
	for m in get_legal_moves(from):
		if m["to"] == to and (promotion == "" or m["promotion"] == promotion):
			return m
	return {}


func _base_move(sq: Vector2i, piece: Dictionary, to: Vector2i) -> Dictionary:
	return {
		"from": sq,
		"to": to,
		"type": piece["type"],
		"color": piece["color"],
		"captures": [],
		"promotion": "",
		"special": "",
		"rook_move": null,
	}


func _add_pawn_advance(moves: Array, sq: Vector2i, piece: Dictionary, to: Vector2i, last_row: int) -> void:
	if to.y == last_row:
		for promo in PROMOTION_TYPES:
			var m := _base_move(sq, piece, to)
			m["promotion"] = promo
			moves.append(m)
	else:
		moves.append(_base_move(sq, piece, to))


func _add_pawn_capture(moves: Array, sq: Vector2i, piece: Dictionary, to: Vector2i, last_row: int) -> void:
	if to.y == last_row:
		for promo in PROMOTION_TYPES:
			var m := _base_move(sq, piece, to)
			m["captures"] = [to]
			m["promotion"] = promo
			moves.append(m)
	else:
		var m := _base_move(sq, piece, to)
		m["captures"] = [to]
		moves.append(m)


func _gen_pawn_moves(sq: Vector2i, piece: Dictionary) -> Array:
	var moves: Array = []
	var dir := -1 if piece["color"] == WHITE else 1
	var start_row := 6 if piece["color"] == WHITE else 1
	var last_row := 0 if piece["color"] == WHITE else 7
	var one := sq + Vector2i(0, dir)
	if in_bounds(one) and get_piece_at(one) == null:
		_add_pawn_advance(moves, sq, piece, one, last_row)
		if sq.y == start_row:
			var two := sq + Vector2i(0, dir * 2)
			if get_piece_at(two) == null:
				moves.append(_base_move(sq, piece, two))
	for dc in [-1, 1]:
		var to := sq + Vector2i(dc, dir)
		if not in_bounds(to):
			continue
		var target = get_piece_at(to)
		if target != null and target["color"] != piece["color"]:
			_add_pawn_capture(moves, sq, piece, to, last_row)
		elif target == null and en_passant_target != null and to == en_passant_target:
			var cap_sq: Vector2i = to - Vector2i(0, dir)
			var cap = get_piece_at(cap_sq)
			if cap != null and cap["color"] != piece["color"] and cap["type"] == "pawn":
				var m := _base_move(sq, piece, to)
				m["captures"] = [cap_sq]
				m["special"] = "en_passant"
				moves.append(m)
	return moves


func _gen_knight_moves(sq: Vector2i, piece: Dictionary) -> Array:
	var moves: Array = []
	for d in KNIGHT_DELTAS:
		var to: Vector2i = sq + d
		if not in_bounds(to):
			continue
		var target = get_piece_at(to)
		if target == null:
			moves.append(_base_move(sq, piece, to))
		elif target["color"] != piece["color"]:
			var m := _base_move(sq, piece, to)
			m["captures"] = [to]
			moves.append(m)
	return moves


func _gen_sliding_moves(sq: Vector2i, piece: Dictionary, dirs: Array) -> Array:
	var moves: Array = []
	for d in dirs:
		var to: Vector2i = sq + d
		while in_bounds(to):
			var target = get_piece_at(to)
			if target == null:
				moves.append(_base_move(sq, piece, to))
			else:
				if target["color"] != piece["color"]:
					var m := _base_move(sq, piece, to)
					m["captures"] = [to]
					moves.append(m)
				break
			to += d
	return moves


func _gen_king_moves(sq: Vector2i, piece: Dictionary) -> Array:
	var moves: Array = []
	for d in KING_DELTAS:
		var to: Vector2i = sq + d
		if not in_bounds(to):
			continue
		var target = get_piece_at(to)
		if target == null:
			moves.append(_base_move(sq, piece, to))
		elif target["color"] != piece["color"]:
			var m := _base_move(sq, piece, to)
			m["captures"] = [to]
			moves.append(m)
	moves.append_array(_gen_castling_moves(sq, piece))
	return moves


func _gen_castling_moves(sq: Vector2i, piece: Dictionary) -> Array:
	var moves: Array = []
	if piece["moved"] or sq.x != 4:
		return moves
	var row := sq.y
	if row != 0 and row != 7:
		return moves
	var enemy := opposite(piece["color"])
	if _is_attacked(board, sq, enemy):
		return moves
	# Короткая рокировка: ладья на h, поля f,g пусты, f не под боем.
	var rk = get_piece_at(Vector2i(7, row))
	if rk != null and rk["type"] == "rook" and rk["color"] == piece["color"] and not rk["moved"] \
			and get_piece_at(Vector2i(5, row)) == null and get_piece_at(Vector2i(6, row)) == null \
			and not _is_attacked(board, Vector2i(5, row), enemy):
		var m := _base_move(sq, piece, Vector2i(6, row))
		m["special"] = "castling"
		m["rook_move"] = [Vector2i(7, row), Vector2i(5, row)]
		moves.append(m)
	# Длинная рокировка: ладья на a, поля b,c,d пусты, d не под боем.
	rk = get_piece_at(Vector2i(0, row))
	if rk != null and rk["type"] == "rook" and rk["color"] == piece["color"] and not rk["moved"] \
			and get_piece_at(Vector2i(1, row)) == null and get_piece_at(Vector2i(2, row)) == null \
			and get_piece_at(Vector2i(3, row)) == null \
			and not _is_attacked(board, Vector2i(3, row), enemy):
		var m := _base_move(sq, piece, Vector2i(2, row))
		m["special"] = "castling"
		m["rook_move"] = [Vector2i(0, row), Vector2i(3, row)]
		moves.append(m)
	return moves


# ---------------------------------------------------------------- атаки и шах

func is_in_check(color: int) -> bool:
	return _is_in_check(board, color)


func _is_in_check(b: Array, color: int) -> bool:
	var ksq := _find_king(b, color)
	if ksq == Vector2i(-1, -1):
		return false
	return _is_attacked(b, ksq, opposite(color))


## Атакована ли клетка sq фигурами цвета by_color.
func _is_attacked(b: Array, sq: Vector2i, by_color: int) -> bool:
	# Пешки: вражеская пешка стоит на клетке перед sq по диагонали.
	var pawn_dir := -1 if by_color == WHITE else 1
	for dc in [-1, 1]:
		var p = _piece_on(b, sq - Vector2i(dc, pawn_dir))
		if p != null and p["color"] == by_color and p["type"] == "pawn":
			return true
	# Кони.
	for d in KNIGHT_DELTAS:
		var p = _piece_on(b, sq + d)
		if p != null and p["color"] == by_color and p["type"] == "knight":
			return true
	# Король.
	for d in KING_DELTAS:
		var p = _piece_on(b, sq + d)
		if p != null and p["color"] == by_color and p["type"] == "king":
			return true
	# Диагонали: слон или ферзь.
	for d in BISHOP_DIRS:
		var cur: Vector2i = sq + d
		while in_bounds(cur):
			var p = b[cur.y][cur.x]
			if p != null:
				if p["color"] == by_color and (p["type"] == "bishop" or p["type"] == "queen"):
					return true
				break
			cur += d
	# Прямые: ладья или ферзь.
	for d in ROOK_DIRS:
		var cur: Vector2i = sq + d
		while in_bounds(cur):
			var p = b[cur.y][cur.x]
			if p != null:
				if p["color"] == by_color and (p["type"] == "rook" or p["type"] == "queen"):
					return true
				break
			cur += d
	# Нестандартные типы фигур (способности/моды).
	if not custom_attack_generators.is_empty():
		for row in 8:
			for col in 8:
				var p = b[row][col]
				if p == null or p["color"] != by_color:
					continue
				var gen: Callable = custom_attack_generators.get(p["type"])
				if gen != null and gen.call(b, Vector2i(col, row), p, sq):
					return true
	return false


# ---------------------------------------------------------------- применение хода

## Применяет ход к состоянию (без проверки легальности) и возвращает запись отката.
func _apply_move(move: Dictionary) -> Dictionary:
	var from: Vector2i = move["from"]
	var to: Vector2i = move["to"]
	var piece: Dictionary = board[from.y][from.x]
	var rec := {
		"move": move,
		"captured": [],
		"rook_info": null,
		"prev_ep": en_passant_target,
		"prev_halfmove": halfmove_clock,
		"prev_fullmove": fullmove_number,
		"prev_side": side_to_move,
		"piece_prev_moved": piece["moved"],
		"promoted_from": "",
	}
	for csq in move["captures"]:
		var cap = board[csq.y][csq.x]
		rec["captured"].append({"sq": csq, "piece": cap})
		board[csq.y][csq.x] = null
	board[from.y][from.x] = null
	board[to.y][to.x] = piece
	piece["moved"] = true
	if move["promotion"] != "":
		rec["promoted_from"] = piece["type"]
		piece["type"] = move["promotion"]
	if move["rook_move"] != null:
		var rf: Vector2i = move["rook_move"][0]
		var rt: Vector2i = move["rook_move"][1]
		var rook: Dictionary = board[rf.y][rf.x]
		var prev_moved: bool = rook["moved"]
		board[rf.y][rf.x] = null
		board[rt.y][rt.x] = rook
		rook["moved"] = true
		rec["rook_info"] = {"piece": rook, "prev_moved": prev_moved, "from": rf, "to": rt}
	en_passant_target = null
	if move["type"] == "pawn" and absi(to.y - from.y) == 2:
		en_passant_target = Vector2i(from.x, (from.y + to.y) >> 1)
	if move["type"] == "pawn" or not move["captures"].is_empty():
		halfmove_clock = 0
	else:
		halfmove_clock += 1
	if side_to_move == BLACK:
		fullmove_number += 1
	side_to_move = opposite(side_to_move)
	return rec


func _revert_move(rec: Dictionary) -> void:
	var move: Dictionary = rec["move"]
	var from: Vector2i = move["from"]
	var to: Vector2i = move["to"]
	var piece: Dictionary = board[to.y][to.x]
	piece["moved"] = rec["piece_prev_moved"]
	if rec["promoted_from"] != "":
		piece["type"] = rec["promoted_from"]
	board[to.y][to.x] = null
	board[from.y][from.x] = piece
	for c in rec["captured"]:
		var csq: Vector2i = c["sq"]
		board[csq.y][csq.x] = c["piece"]
	var rinfo = rec["rook_info"]
	if rinfo != null:
		var rf: Vector2i = rinfo["from"]
		var rt: Vector2i = rinfo["to"]
		var rook: Dictionary = rinfo["piece"]
		board[rt.y][rt.x] = null
		board[rf.y][rf.x] = rook
		rook["moved"] = rinfo["prev_moved"]
	en_passant_target = rec["prev_ep"]
	halfmove_clock = rec["prev_halfmove"]
	fullmove_number = rec["prev_fullmove"]
	side_to_move = rec["prev_side"]


func is_legal_move(move: Dictionary) -> bool:
	if not move.has("from"):
		return false
	for m in get_legal_moves(move["from"]):
		if _same_move(m, move):
			return true
	return false


static func _same_move(a: Dictionary, b: Dictionary) -> bool:
	return a["from"] == b["from"] and a["to"] == b["to"] \
		and a["promotion"] == b["promotion"] and a["special"] == b["special"]


## Делает легальный ход, обновляет историю и статус партии.
## Хуки способностей: before_move_hooks могут отменить ход, capture/after — реагируют.
func make_move(move: Dictionary) -> bool:
	if not is_legal_move(move):
		return false
	for hook in before_move_hooks:
		if hook.call(move) == false:
			return false
	var rec: Dictionary = _apply_move(move)
	history.append(rec)
	for c in rec["captured"]:
		for hook in capture_hooks:
			hook.call(c["sq"], c["piece"], move["color"])
	for hook in after_move_hooks:
		hook.call(move)
	last_result = get_result()
	move_made.emit(move)
	if last_result != RESULT_PLAYING:
		var winner := -1
		if last_result == RESULT_CHECKMATE:
			winner = opposite(side_to_move)
		game_finished.emit(last_result, winner)
	return true


## Откат последнего хода партии (задел под undo).
func undo_last_move() -> bool:
	if history.is_empty():
		return false
	var rec: Dictionary = history.pop_back()
	_revert_move(rec)
	last_result = RESULT_PLAYING
	return true


# ---------------------------------------------------------------- статус партии

func get_result() -> int:
	if has_any_legal_move():
		return RESULT_PLAYING
	if is_in_check(side_to_move):
		return RESULT_CHECKMATE
	return RESULT_STALEMATE


func has_any_legal_move() -> bool:
	for row in 8:
		for col in 8:
			var p = board[row][col]
			if p != null and p["color"] == side_to_move:
				if not get_legal_moves(Vector2i(col, row)).is_empty():
					return true
	return false


# ---------------------------------------------------------------- FEN (загрузка позиций)

func load_fen(fen: String) -> void:
	reset()
	var parts := fen.split(" ", false)
	var rows := parts[0].split("/")
	for r in 8:
		for c in 8:
			board[r][c] = null
	var map := {"p": "pawn", "n": "knight", "b": "bishop", "r": "rook", "q": "queen", "k": "king"}
	for r in 8:
		var col := 0
		for ch in rows[r]:
			if ch.is_valid_int():
				col += int(ch)
			else:
				var t: String = map.get(ch.to_lower(), "")
				if t != "" and col < 8:
					var color := WHITE if ch == ch.to_upper() else BLACK
					board[r][col] = {"type": t, "color": color, "moved": true}
					col += 1
	if parts.size() > 1:
		side_to_move = WHITE if parts[1] == "w" else BLACK
	else:
		side_to_move = WHITE
	en_passant_target = null
	if parts.size() > 3 and parts[3] != "-":
		var file_idx := parts[3].unicode_at(0) - "a".unicode_at(0)
		var rank_num := int(parts[3].substr(1))
		en_passant_target = Vector2i(file_idx, 8 - rank_num)
	if parts.size() > 2 and parts[2] != "-":
		for ch in parts[2]:
			var color := WHITE if ch == "K" or ch == "Q" else BLACK
			var row := 7 if color == WHITE else 0
			var king = board[row][4]
			if king != null and king["type"] == "king" and king["color"] == color:
				king["moved"] = false
			var rook_col := 7 if ch == "K" or ch == "k" else 0
			var rook = board[row][rook_col]
			if rook != null and rook["type"] == "rook" and rook["color"] == color:
				rook["moved"] = false
	if parts.size() > 4:
		halfmove_clock = int(parts[4])
	if parts.size() > 5:
		fullmove_number = int(parts[5])
	history = []
	last_result = RESULT_PLAYING


## Сериализует текущую позицию в FEN (зеркало load_fen).
## Используется для ресинхронизации в онлайн-режиме.
func get_fen() -> String:
	var map := {"pawn": "p", "knight": "n", "bishop": "b", "rook": "r", "queen": "q", "king": "k"}
	var rows := []
	for r in 8:
		var s := ""
		var empty := 0
		for c in 8:
			var p = board[r][c]
			if p == null:
				empty += 1
				continue
			if empty > 0:
				s += str(empty)
				empty = 0
			var ch: String = map.get(p["type"], "p")
			s += ch.to_upper() if p["color"] == WHITE else ch
		if empty > 0:
			s += str(empty)
		rows.append(s)
	var side := "w" if side_to_move == WHITE else "b"
	var castle := ""
	var wk = board[7][4]
	if wk != null and wk["type"] == "king" and wk["color"] == WHITE and not wk["moved"]:
		var wr7 = board[7][7]
		var wr0 = board[7][0]
		if wr7 != null and wr7["type"] == "rook" and not wr7["moved"]:
			castle += "K"
		if wr0 != null and wr0["type"] == "rook" and not wr0["moved"]:
			castle += "Q"
	var bk = board[0][4]
	if bk != null and bk["type"] == "king" and bk["color"] == BLACK and not bk["moved"]:
		var br7 = board[0][7]
		var br0 = board[0][0]
		if br7 != null and br7["type"] == "rook" and not br7["moved"]:
			castle += "k"
		if br0 != null and br0["type"] == "rook" and not br0["moved"]:
			castle += "q"
	if castle == "":
		castle = "-"
	var ep := "-"
	if en_passant_target != null:
		ep = String.chr(97 + en_passant_target.x) + str(8 - en_passant_target.y)
	return "/".join(rows) + " " + side + " " + castle + " " + ep \
		+ " " + str(halfmove_clock) + " " + str(fullmove_number)
