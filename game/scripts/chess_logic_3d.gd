class_name ChessLogic3D
extends RefCounted
## Трёхмерная шахматная логика ChaosChess (Raumschach-стиль).
##
## Доска 8x8x8: board[z][y][x].
## Клетка — Vector3i(x, y, z):
##   x — файл 0..7 (a..h),
##   y — ряд 0..7 (0 — сторона чёрных, 7 — белых),
##   z — слой 0..7 (0 — нижний, 7 — верхний).
## Обе армии стартуют на нижнем слое z = 0, как в обычных шахматах.
## Фигура — Dictionary {"type": String, "color": int, "moved": bool}.
## Ход — Dictionary:
##   from / to   Vector3i
##   type / color  тип и цвет ходящей фигуры
##   captures    Array[Vector3i] — клетки, откуда снимаются фигуры (обычно [to])
##   promotion   String — тип после превращения ("" если нет)
##   special     String — "" (пока нет спецходов)
##   rook_move   null — оставлено для совместимости с 2D-форматом хода
##
## Правила (Raumschach):
##  - ладья — по 6 направлениям-осям;
##  - слон — по 12 рёберным диагоналям в плоскостях xy, xz, yz;
##  - ферзь — ладья + слон (18 направлений);
##  - конь — (2,1,0) во всех перестановках и знаках (24 хода);
##  - король — 1 шаг в любом из 26 направлений;
##  - пешка — вперёд по y (к стороне противника) или вверх на слой +z,
##    бьёт по диагоналям (±1,dir,0), (±1,dir,+1), (0,dir,+1);
##    превращение на последнем ряду (белые y=0, чёрные y=7) на любом z;
##    без двойного хода, взятия на проходе и рокировки.

signal move_made(move: Dictionary)
signal game_finished(result: int, winner: int)

const WHITE := 0
const BLACK := 1

const RESULT_PLAYING := 0
const RESULT_CHECKMATE := 1
const RESULT_STALEMATE := 2

const BACK_RANK := ["rook", "knight", "bishop", "queen", "king", "bishop", "knight", "rook"]
const PROMOTION_TYPES := ["queen", "rook", "bishop", "knight"]

## 6 осей: ±x, ±y, ±z.
const ROOK_DIRS_3D := [
	Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
	Vector3i(0, 1, 0), Vector3i(0, -1, 0),
	Vector3i(0, 0, 1), Vector3i(0, 0, -1),
]

## 12 рёбер: диагонали в плоскостях xy, xz, yz.
const BISHOP_DIRS_3D := [
	Vector3i(1, 1, 0), Vector3i(1, -1, 0), Vector3i(-1, 1, 0), Vector3i(-1, -1, 0),
	Vector3i(1, 0, 1), Vector3i(1, 0, -1), Vector3i(-1, 0, 1), Vector3i(-1, 0, -1),
	Vector3i(0, 1, 1), Vector3i(0, 1, -1), Vector3i(0, -1, 1), Vector3i(0, -1, -1),
]

## Ферзь: ладья + слон (18 направлений).
const QUEEN_DIRS_3D := ROOK_DIRS_3D + BISHOP_DIRS_3D

var board: Array = []
var side_to_move: int = WHITE
var halfmove_clock: int = 0
var fullmove_number: int = 1
var last_result: int = RESULT_PLAYING

## История партии: записи для отката (см. _apply_move).
var history: Array = []

## Генераторы ходов: type -> Callable(sq: Vector3i, piece: Dictionary) -> Array ходов.
var move_generators: Dictionary = {}
## Атаки нестандартных типов: type -> Callable(board, sq, piece, target_sq) -> bool.
var custom_attack_generators: Dictionary = {}

## --- Механики и способности (карты) ---
var rules: Dictionary = {}
var extra_move_providers: Array = []
var before_move_hooks: Array = []
var after_move_hooks: Array = []
var capture_hooks: Array = []


func _init() -> void:
	reset()


# ---------------------------------------------------------------- состояние

func reset() -> void:
	_alloc_board()
	side_to_move = WHITE
	halfmove_clock = 0
	fullmove_number = 1
	last_result = RESULT_PLAYING
	history = []
	move_generators = {
		"pawn": Callable(self, "_gen_pawn_moves"),
		"knight": Callable(self, "_gen_knight_moves"),
		"bishop": func(sq: Vector3i, piece: Dictionary) -> Array:
			return _gen_sliding_moves(sq, piece, BISHOP_DIRS_3D),
		"rook": func(sq: Vector3i, piece: Dictionary) -> Array:
			return _gen_sliding_moves(sq, piece, ROOK_DIRS_3D),
		"queen": func(sq: Vector3i, piece: Dictionary) -> Array:
			return _gen_sliding_moves(sq, piece, QUEEN_DIRS_3D),
		"king": Callable(self, "_gen_king_moves"),
	}
	custom_attack_generators = {}
	rules = {}
	extra_move_providers = []
	before_move_hooks = []
	after_move_hooks = []
	capture_hooks = []
	for col in 8:
		place_piece(Vector3i(col, 0, 0), BACK_RANK[col], BLACK)
		place_piece(Vector3i(col, 1, 0), "pawn", BLACK)
		place_piece(Vector3i(col, 6, 0), "pawn", WHITE)
		place_piece(Vector3i(col, 7, 0), BACK_RANK[col], WHITE)


## Пустая доска без фигур (для тестовых позиций).
func clear_board() -> void:
	_alloc_board()
	side_to_move = WHITE
	halfmove_clock = 0
	fullmove_number = 1
	last_result = RESULT_PLAYING
	history = []


func _alloc_board() -> void:
	board = []
	for z in 8:
		var layer: Array = []
		for y in 8:
			var row: Array = []
			row.resize(8)
			layer.append(row)
		board.append(layer)


func place_piece(sq: Vector3i, type: String, color: int, moved: bool = false) -> void:
	if not in_bounds(sq):
		return
	board[sq.z][sq.y][sq.x] = {"type": type, "color": color, "moved": moved}


func get_piece_at(sq: Vector3i):
	if not in_bounds(sq):
		return null
	return board[sq.z][sq.y][sq.x]


## Сериализует позицию в строку для синхронизации в онлайне:
## 8 слоёв через "|", в каждом слое 8 рядов (y=0..7) через "/", фигуры —
## буквы как в FEN (заглавные — белые), затем сторона хода, halfmove, fullmove.
func get_fen() -> String:
	var map := {"pawn": "p", "knight": "n", "bishop": "b", "rook": "r", "queen": "q", "king": "k"}
	var layers := []
	for z in 8:
		var rows := []
		for y in 8:
			var s := ""
			var empty := 0
			for x in 8:
				var p = board[z][y][x]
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
		layers.append("/".join(rows))
	var side := "w" if side_to_move == WHITE else "b"
	return "|".join(layers) + " " + side + " " + str(halfmove_clock) + " " + str(fullmove_number)


## Зеркало get_fen(): загружает позицию из строки синхронизации.
func load_fen(fen: String) -> void:
	reset()
	clear_board()
	var parts := fen.strip_edges().split(" ", false)
	if parts.is_empty():
		return
	var layers := parts[0].split("|")
	var map := {"p": "pawn", "n": "knight", "b": "bishop", "r": "rook", "q": "queen", "k": "king"}
	for z in mini(layers.size(), 8):
		var rows := layers[z].split("/")
		for y in mini(rows.size(), 8):
			var x := 0
			for ch in rows[y]:
				if ch.is_valid_int():
					x += int(ch)
				else:
					var t: String = map.get(ch.to_lower(), "")
					if t != "" and x < 8:
						var color := WHITE if ch == ch.to_upper() else BLACK
						board[z][y][x] = {"type": t, "color": color, "moved": true}
						x += 1
	if parts.size() > 1:
		side_to_move = WHITE if parts[1] == "w" else BLACK
	if parts.size() > 2:
		halfmove_clock = int(parts[2])
	if parts.size() > 3:
		fullmove_number = int(parts[3])
	history = []
	last_result = RESULT_PLAYING


func get_all_pieces() -> Array:
	var out: Array = []
	for z in 8:
		for y in 8:
			for x in 8:
				var p = board[z][y][x]
				if p != null:
					out.append({"sq": Vector3i(x, y, z), "piece": p})
	return out


func get_king_square(color: int) -> Vector3i:
	return _find_king(board, color)


func _find_king(b: Array, color: int) -> Vector3i:
	for z in 8:
		for y in 8:
			for x in 8:
				var p = b[z][y][x]
				if p != null and p["type"] == "king" and p["color"] == color:
					return Vector3i(x, y, z)
	return Vector3i(-1, -1, -1)


static func in_bounds(sq: Vector3i) -> bool:
	return sq.x >= 0 and sq.x < 8 and sq.y >= 0 and sq.y < 8 and sq.z >= 0 and sq.z < 8


static func opposite(color: int) -> int:
	return BLACK if color == WHITE else WHITE


func _piece_on(b: Array, sq: Vector3i):
	if sq.x < 0 or sq.x > 7 or sq.y < 0 or sq.y > 7 or sq.z < 0 or sq.z > 7:
		return null
	return b[sq.z][sq.y][sq.x]


# ---------------------------------------------------------------- регистрация типов

func register_piece_type(type: String, move_generator: Callable, attack_generator: Callable = Callable()) -> void:
	move_generators[type] = move_generator
	if attack_generator.is_valid():
		custom_attack_generators[type] = attack_generator


# ---------------------------------------------------------------- генерация ходов

func get_pseudo_moves(sq: Vector3i) -> Array:
	var piece = get_piece_at(sq)
	if piece == null:
		return []
	var moves: Array = []
	var gen: Callable = move_generators.get(piece["type"])
	if gen != null:
		moves.append_array(gen.call(sq, piece))
	for extra in piece.get("extra_move_generators", []):
		moves.append_array(extra.call(sq, piece))
	for provider in extra_move_providers:
		moves.append_array(provider.call(self, sq, piece))
	return moves


func add_piece_move_generator(sq: Vector3i, generator: Callable) -> bool:
	var piece = get_piece_at(sq)
	if piece == null:
		return false
	if not piece.has("extra_move_generators"):
		piece["extra_move_generators"] = []
	piece["extra_move_generators"].append(generator)
	return true


func get_legal_moves(sq: Vector3i) -> Array:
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


func find_legal_move(from: Vector3i, to: Vector3i, promotion: String = "") -> Dictionary:
	for m in get_legal_moves(from):
		if m["to"] == to and (promotion == "" or m["promotion"] == promotion):
			return m
	return {}


func _base_move(sq: Vector3i, piece: Dictionary, to: Vector3i) -> Dictionary:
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


func _pawn_forward(color: int) -> int:
	return -1 if color == WHITE else 1


## Клетки, которые бьёт пешка цвета color с клетки sq (смещения).
func _pawn_capture_offsets(color: int) -> Array:
	var dir := _pawn_forward(color)
	return [
		Vector3i(-1, dir, 0), Vector3i(1, dir, 0),
		Vector3i(-1, dir, 1), Vector3i(1, dir, 1),
		Vector3i(0, dir, 1),
	]


func _add_pawn_advance(moves: Array, sq: Vector3i, piece: Dictionary, to: Vector3i, last_row: int) -> void:
	if to.y == last_row:
		for promo in PROMOTION_TYPES:
			var m := _base_move(sq, piece, to)
			m["promotion"] = promo
			moves.append(m)
	else:
		moves.append(_base_move(sq, piece, to))


func _add_pawn_capture(moves: Array, sq: Vector3i, piece: Dictionary, to: Vector3i, last_row: int) -> void:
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


func _gen_pawn_moves(sq: Vector3i, piece: Dictionary) -> Array:
	var moves: Array = []
	var dir := _pawn_forward(piece["color"])
	var last_row := 0 if piece["color"] == WHITE else 7
	# Вперёд по y.
	var one := sq + Vector3i(0, dir, 0)
	if in_bounds(one) and get_piece_at(one) == null:
		_add_pawn_advance(moves, sq, piece, one, last_row)
	# Вверх на слой +z (всегда, если пусто).
	var up := sq + Vector3i(0, 0, 1)
	if in_bounds(up) and get_piece_at(up) == null:
		_add_pawn_advance(moves, sq, piece, up, last_row)
	# Взятия по диагоналям.
	for off in _pawn_capture_offsets(piece["color"]):
		var to: Vector3i = sq + off
		if not in_bounds(to):
			continue
		var target = get_piece_at(to)
		if target != null and target["color"] != piece["color"]:
			_add_pawn_capture(moves, sq, piece, to, last_row)
	return moves


func _gen_knight_moves(sq: Vector3i, piece: Dictionary) -> Array:
	var moves: Array = []
	for d in _knight_deltas():
		var to: Vector3i = sq + d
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


func _gen_sliding_moves(sq: Vector3i, piece: Dictionary, dirs: Array) -> Array:
	var moves: Array = []
	for d in dirs:
		var to: Vector3i = sq + d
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


func _gen_king_moves(sq: Vector3i, piece: Dictionary) -> Array:
	var moves: Array = []
	for d in _king_deltas():
		var to: Vector3i = sq + d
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


static var _knight_cache: Array = []
static var _king_cache: Array = []

## 24 перестановки (±2, ±1, 0).
static func _knight_deltas() -> Array:
	if _knight_cache.is_empty():
		for ax in 3:
			for bx in 3:
				if ax == bx:
					continue
				var cx: int = 3 - ax - bx
				for sa in [1, -1]:
					for sb in [1, -1]:
						var v := [0, 0, 0]
						v[ax] = 2 * sa
						v[bx] = 1 * sb
						_knight_cache.append(Vector3i(v[0], v[1], v[2]))
	return _knight_cache


## 26 направлений: все комбинации -1..1 кроме нулевой.
static func _king_deltas() -> Array:
	if _king_cache.is_empty():
		for dz in [-1, 0, 1]:
			for dy in [-1, 0, 1]:
				for dx in [-1, 0, 1]:
					if dx == 0 and dy == 0 and dz == 0:
						continue
					_king_cache.append(Vector3i(dx, dy, dz))
	return _king_cache


# ---------------------------------------------------------------- атаки и шах

func is_in_check(color: int) -> bool:
	return _is_in_check(board, color)


func _is_in_check(b: Array, color: int) -> bool:
	var ksq := _find_king(b, color)
	if ksq == Vector3i(-1, -1, -1):
		return false
	return _is_attacked(b, ksq, opposite(color))


## Атакована ли клетка sq фигурами цвета by_color.
func _is_attacked(b: Array, sq: Vector3i, by_color: int) -> bool:
	# Пешки: вражеская пешка стоит так, что sq — её клетка взятия.
	for off in _pawn_capture_offsets(by_color):
		var p = _piece_on(b, sq - off)
		if p != null and p["color"] == by_color and p["type"] == "pawn":
			return true
	# Кони.
	for d in _knight_deltas():
		var p = _piece_on(b, sq + d)
		if p != null and p["color"] == by_color and p["type"] == "knight":
			return true
	# Король.
	for d in _king_deltas():
		var p = _piece_on(b, sq + d)
		if p != null and p["color"] == by_color and p["type"] == "king":
			return true
	# Рёберные диагонали: слон или ферзь.
	for d in BISHOP_DIRS_3D:
		var cur: Vector3i = sq + d
		while in_bounds(cur):
			var p = b[cur.z][cur.y][cur.x]
			if p != null:
				if p["color"] == by_color and (p["type"] == "bishop" or p["type"] == "queen"):
					return true
				break
			cur += d
	# Оси: ладья или ферзь.
	for d in ROOK_DIRS_3D:
		var cur: Vector3i = sq + d
		while in_bounds(cur):
			var p = b[cur.z][cur.y][cur.x]
			if p != null:
				if p["color"] == by_color and (p["type"] == "rook" or p["type"] == "queen"):
					return true
				break
			cur += d
	# Нестандартные типы фигур.
	if not custom_attack_generators.is_empty():
		for z in 8:
			for y in 8:
				for x in 8:
					var p = b[z][y][x]
					if p == null or p["color"] != by_color:
						continue
					var gen: Callable = custom_attack_generators.get(p["type"])
					if gen != null and gen.call(b, Vector3i(x, y, z), p, sq):
						return true
	return false


# ---------------------------------------------------------------- применение хода

## Применяет ход к состоянию (без проверки легальности) и возвращает запись отката.
func _apply_move(move: Dictionary) -> Dictionary:
	var from: Vector3i = move["from"]
	var to: Vector3i = move["to"]
	var piece: Dictionary = board[from.z][from.y][from.x]
	var rec := {
		"move": move,
		"captured": [],
		"prev_halfmove": halfmove_clock,
		"prev_fullmove": fullmove_number,
		"prev_side": side_to_move,
		"piece_prev_moved": piece["moved"],
		"promoted_from": "",
	}
	for csq in move["captures"]:
		var cap = board[csq.z][csq.y][csq.x]
		rec["captured"].append({"sq": csq, "piece": cap})
		board[csq.z][csq.y][csq.x] = null
	board[from.z][from.y][from.x] = null
	board[to.z][to.y][to.x] = piece
	piece["moved"] = true
	if move["promotion"] != "":
		rec["promoted_from"] = piece["type"]
		piece["type"] = move["promotion"]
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
	var from: Vector3i = move["from"]
	var to: Vector3i = move["to"]
	var piece: Dictionary = board[to.z][to.y][to.x]
	piece["moved"] = rec["piece_prev_moved"]
	if rec["promoted_from"] != "":
		piece["type"] = rec["promoted_from"]
	board[to.z][to.y][to.x] = null
	board[from.z][from.y][from.x] = piece
	for c in rec["captured"]:
		var csq: Vector3i = c["sq"]
		board[csq.z][csq.y][csq.x] = c["piece"]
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
	for z in 8:
		for y in 8:
			for x in 8:
				var p = board[z][y][x]
				if p != null and p["color"] == side_to_move:
					if not get_legal_moves(Vector3i(x, y, z)).is_empty():
						return true
	return false
