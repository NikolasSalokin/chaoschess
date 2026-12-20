extends RefCounted

## Прототипный шахматный бот: альфа-бета с quiescence-поиском.
## Работает поверх chess_logic.gd, поэтому автоматически видит новые типы фигур
## (для них можно задать ценность через register_piece_value).

const Logic := preload("res://scripts/chess_logic.gd")

const INF_SCORE := 1.0e9
const MATE := 1.0e6
const MAX_PLY := 24

## Глубина основного поиска (1–2 для прототипа, 3+ заметно медленнее в GDScript).
var depth := 3
## Мягкий лимит времени на ход, мс. Поиск прерывается, если не успевает.
var time_limit_ms := 900

## Ценность фигур в сантипешках. Новые типы можно добавлять.
var piece_values: Dictionary = {
	"pawn": 100.0,
	"knight": 320.0,
	"bishop": 330.0,
	"rook": 500.0,
	"queen": 900.0,
	"king": 20000.0,
}
var default_piece_value := 300.0

var _deadline_ms := 0
var _aborted := false


func register_piece_value(type: String, value: float) -> void:
	piece_values[type] = value


## Возвращает лучший ход для стороны, которая сейчас ходит.
## Если ходов нет — пустой словарь.
func choose_move(logic) -> Dictionary:
	_deadline_ms = Time.get_ticks_msec() + time_limit_ms
	_aborted = false
	var root_moves := _legal_moves_for(logic)
	if root_moves.is_empty():
		return {}
	_order_moves(logic, root_moves)
	var best_move: Dictionary = root_moves[0]
	for d in range(1, depth + 1):
		var result := _search_root(logic, d)
		if _aborted:
			break
		if not result.is_empty():
			best_move = result["move"]
	return best_move


func _search_root(logic, search_depth: int) -> Dictionary:
	var moves := _legal_moves_for(logic)
	if moves.is_empty():
		return {}
	_order_moves(logic, moves)
	var best_move: Dictionary = moves[0]
	var best_score := -INF_SCORE
	var alpha := -INF_SCORE
	var beta := INF_SCORE
	for m in moves:
		if Time.get_ticks_msec() >= _deadline_ms:
			_aborted = true
			return {}
		var rec: Dictionary = logic._apply_move(m)
		var score: float = -_negamax(logic, search_depth - 1, -beta, -alpha, 1)
		logic._revert_move(rec)
		if score > best_score:
			best_score = score
			best_move = m
		if score > alpha:
			alpha = score
	return {"move": best_move, "score": best_score}


func _negamax(logic, search_depth: int, alpha: float, beta: float, ply: int) -> float:
	if Time.get_ticks_msec() >= _deadline_ms:
		_aborted = true
		return _evaluate(logic)
	if search_depth <= 0:
		return _quiescence(logic, alpha, beta, ply)
	var moves := _legal_moves_for(logic)
	if moves.is_empty():
		if logic.is_in_check(logic.side_to_move):
			return -MATE + ply
		return 0.0
	_order_moves(logic, moves)
	var best := -INF_SCORE
	for m in moves:
		var rec: Dictionary = logic._apply_move(m)
		var score: float = -_negamax(logic, search_depth - 1, -beta, -alpha, ply + 1)
		logic._revert_move(rec)
		if _aborted:
			return best if best > -INF_SCORE else _evaluate(logic)
		if score > best:
			best = score
		if best > alpha:
			alpha = best
		if alpha >= beta:
			break
	return best


## Quiescence: доигрываем только взятия и превращения, чтобы не «зевать» размены.
func _quiescence(logic, alpha: float, beta: float, ply: int) -> float:
	if Time.get_ticks_msec() >= _deadline_ms:
		_aborted = true
		return _evaluate(logic)
	var stand := _evaluate(logic)
	if stand >= beta:
		return beta
	if stand > alpha:
		alpha = stand
	if ply >= MAX_PLY:
		return alpha
	var moves := _legal_captures(logic)
	if moves.is_empty():
		return alpha
	_order_moves(logic, moves)
	for m in moves:
		var rec: Dictionary = logic._apply_move(m)
		var score: float = -_quiescence(logic, -beta, -alpha, ply + 1)
		logic._revert_move(rec)
		if _aborted:
			return alpha
		if score >= beta:
			return beta
		if score > alpha:
			alpha = score
	return alpha


# ---------------------------------------------------------------- оценка

func _evaluate(logic) -> float:
	var score := 0.0
	for row in 8:
		for col in 8:
			var p = logic.board[row][col]
			if p == null:
				continue
			var v: float = piece_values.get(p["type"], default_piece_value)
			var pst := _pst(p["type"], row, col, p["color"])
			if p["color"] == Logic.WHITE:
				score += v + pst
			else:
				score -= v + pst
	return score if logic.side_to_move == Logic.WHITE else -score


func _pst(type: String, row: int, col: int, color: int) -> float:
	var table: Array
	match type:
		"pawn": table = PST_PAWN
		"knight": table = PST_KNIGHT
		"bishop": table = PST_BISHOP
		"rook": table = PST_ROOK
		"queen": table = PST_QUEEN
		"king": table = PST_KING
		_: return 0.0
	var r: int = row if color == Logic.WHITE else 7 - row
	return float(table[r][col])


# ---------------------------------------------------------------- генерация ходов

func _legal_moves_for(logic) -> Array:
	var out: Array = []
	for row in 8:
		for col in 8:
			var p = logic.board[row][col]
			if p != null and p["color"] == logic.side_to_move:
				out.append_array(logic.get_legal_moves(Vector2i(col, row)))
	return out


func _legal_captures(logic) -> Array:
	var out: Array = []
	for row in 8:
		for col in 8:
			var p = logic.board[row][col]
			if p != null and p["color"] == logic.side_to_move:
				for m in logic.get_legal_moves(Vector2i(col, row)):
					if not m["captures"].is_empty() or m["promotion"] != "":
						out.append(m)
	return out


## Упорядочивание ходов: сначала взятия (MVV-LVA), затем превращения и рокировка.
func _order_moves(logic, moves: Array) -> void:
	var scored: Array = []
	for m in moves:
		var s := 0.0
		for csq in m["captures"]:
			var cap = logic.get_piece_at(csq)
			if cap != null:
				s += piece_values.get(cap["type"], default_piece_value) * 10.0
				s -= piece_values.get(m["type"], default_piece_value)
		if m["promotion"] != "":
			s += piece_values.get(m["promotion"], default_piece_value)
		if m["special"] == "castling":
			s += 40.0
		scored.append({"s": s, "m": m})
	scored.sort_custom(func(a, b) -> bool: return a["s"] > b["s"])
	moves.clear()
	for e in scored:
		moves.append(e["m"])


# ---------------------------------------------------------------- позиционные таблицы
# Записаны «как на доске»: строка 0 — 8-я горизонталь (тыл чёрных), строка 7 — 1-я (тыл белых).
# Для белых берётся как есть, для чёрных зеркалится по вертикали.

const PST_PAWN := [
	[0, 0, 0, 0, 0, 0, 0, 0],
	[50, 50, 50, 50, 50, 50, 50, 50],
	[10, 10, 20, 30, 30, 20, 10, 10],
	[5, 5, 10, 25, 25, 10, 5, 5],
	[0, 0, 0, 20, 20, 0, 0, 0],
	[5, -5, -10, 0, 0, -10, -5, 5],
	[5, 10, 10, -20, -20, 10, 10, 5],
	[0, 0, 0, 0, 0, 0, 0, 0],
]

const PST_KNIGHT := [
	[-50, -40, -30, -30, -30, -30, -40, -50],
	[-40, -20, 0, 0, 0, 0, -20, -40],
	[-30, 0, 10, 15, 15, 10, 0, -30],
	[-30, 5, 15, 20, 20, 15, 5, -30],
	[-30, 0, 15, 20, 20, 15, 0, -30],
	[-30, 5, 10, 15, 15, 10, 5, -30],
	[-40, -20, 0, 5, 5, 0, -20, -40],
	[-50, -40, -30, -30, -30, -30, -40, -50],
]

const PST_BISHOP := [
	[-20, -10, -10, -10, -10, -10, -10, -20],
	[-10, 0, 0, 0, 0, 0, 0, -10],
	[-10, 0, 5, 10, 10, 5, 0, -10],
	[-10, 5, 5, 10, 10, 5, 5, -10],
	[-10, 0, 10, 10, 10, 10, 0, -10],
	[-10, 10, 10, 10, 10, 10, 10, -10],
	[-10, 5, 0, 0, 0, 0, 5, -10],
	[-20, -10, -10, -10, -10, -10, -10, -20],
]

const PST_ROOK := [
	[0, 0, 0, 0, 0, 0, 0, 0],
	[5, 10, 10, 10, 10, 10, 10, 5],
	[-5, 0, 0, 0, 0, 0, 0, -5],
	[-5, 0, 0, 0, 0, 0, 0, -5],
	[-5, 0, 0, 0, 0, 0, 0, -5],
	[-5, 0, 0, 0, 0, 0, 0, -5],
	[-5, 0, 0, 0, 0, 0, 0, -5],
	[0, 0, 0, 5, 5, 0, 0, 0],
]

const PST_QUEEN := [
	[-20, -10, -10, -5, -5, -10, -10, -20],
	[-10, 0, 0, 0, 0, 0, 0, -10],
	[-10, 0, 5, 5, 5, 5, 0, -10],
	[-5, 0, 5, 5, 5, 5, 0, -5],
	[0, 0, 5, 5, 5, 5, 0, -5],
	[-10, 5, 5, 5, 5, 5, 0, -10],
	[-10, 0, 5, 0, 0, 0, 0, -10],
	[-20, -10, -10, -5, -5, -10, -10, -20],
]

const PST_KING := [
	[-30, -40, -40, -50, -50, -40, -40, -30],
	[-30, -40, -40, -50, -50, -40, -40, -30],
	[-30, -40, -40, -50, -50, -40, -40, -30],
	[-30, -40, -40, -50, -50, -40, -40, -30],
	[-20, -30, -30, -40, -40, -30, -30, -20],
	[-10, -20, -20, -20, -20, -20, -20, -10],
	[20, 20, 0, 0, 0, 0, 20, 20],
	[20, 30, 10, 0, 0, 10, 30, 20],
]