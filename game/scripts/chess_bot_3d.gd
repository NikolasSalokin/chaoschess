extends RefCounted

## Шахматный бот для трёхмерных шахмат 8x8x8: альфа-бета с quiescence-поиском
## и уровнями сложности. Работает поверх chess_logic_3d.gd.

const Logic := preload("res://scripts/chess_logic_3d.gd")

const INF_SCORE := 1.0e9
const MATE := 1.0e6
const MAX_PLY := 24
const MAX_QUIESCENCE_PLY := 8
const DELTA_MARGIN := 200.0

## Уровни сложности: чем выше — тем глубже поиск и меньше случайности.
enum Difficulty { EASY, MEDIUM, HARD }

## Имена уровней (для меню и сохранения в GameState).
const DIFFICULTY_NAMES := {
	Difficulty.EASY: "easy",
	Difficulty.MEDIUM: "medium",
	Difficulty.HARD: "hard",
}

## Подписи уровней для интерфейса.
const DIFFICULTY_LABELS := {
	Difficulty.EASY: "Лёгкий",
	Difficulty.MEDIUM: "Средний",
	Difficulty.HARD: "Сложный",
}

## Пресеты сложности. Глубина/время — сила поиска; eval_noise (сантипешки)
## и random_move_chance (0..1) добавляют слабым уровням человеческие ошибки.
## В 3D ветвление больше, поэтому лимиты времени щедрее, чем в 2D-боте.
const DIFFICULTY_PRESETS := {
	Difficulty.EASY: {
		"depth": 1,
		"time_limit_ms": 500,
		"use_quiescence": false,
		"eval_noise": 90.0,
		"random_move_chance": 0.25,
	},
	Difficulty.MEDIUM: {
		"depth": 2,
		"time_limit_ms": 1500,
		"use_quiescence": true,
		"eval_noise": 20.0,
		"random_move_chance": 0.0,
	},
	Difficulty.HARD: {
		"depth": 3,
		"time_limit_ms": 4000,
		"use_quiescence": true,
		"eval_noise": 0.0,
		"random_move_chance": 0.0,
	},
}

## Текущая сложность (значение enum Difficulty). Меняется через set_difficulty().
var difficulty: int = Difficulty.HARD

## Глубина основного поиска (задаётся пресетом сложности).
var depth := 3
## Мягкий лимит времени на ход, мс. Поиск прерывается, если не успевает.
var time_limit_ms := 4000
## Доигрывать взятия в quiescence-поиске (без этого бот «зевает» размены).
var use_quiescence := true
## Разброс оценки при выборе хода, сантипешки (0 — строгий выбор).
var eval_noise := 0.0
## Шанс [0..1] сыграть случайный легальный ход.
var random_move_chance := 0.0
## Глубина, которую поиск реально успел завершить в прошлом choose_move (0 — не было поиска).
var last_depth_reached := 0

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
var _rng := RandomNumberGenerator.new()

# Эвристики упорядочивания ходов (killer + history), сбрасываются на каждом ходу.
var _killers: Array = []       # [ply] -> [key1, key2]
var _history: Dictionary = {}  # key хода -> бонус за отсечения


func _init(level = Difficulty.HARD) -> void:
	_rng.randomize()
	set_difficulty(level)


## Устанавливает сложность бота. level — значение enum Difficulty или его имя
## ("easy", "medium", "hard", регистр не важен). Пресет сбрасывает depth,
## time_limit_ms, use_quiescence, eval_noise и random_move_chance.
func set_difficulty(level) -> void:
	var id := _resolve_difficulty(level)
	if id < 0:
		push_warning("ChessBot3D: неизвестная сложность «%s»" % [str(level)])
		return
	difficulty = id
	var preset: Dictionary = DIFFICULTY_PRESETS[id]
	depth = preset["depth"]
	time_limit_ms = preset["time_limit_ms"]
	use_quiescence = preset["use_quiescence"]
	eval_noise = preset["eval_noise"]
	random_move_chance = preset["random_move_chance"]


## Имя текущего уровня сложности: "easy", "medium" или "hard".
func get_difficulty_name() -> String:
	return DIFFICULTY_NAMES.get(difficulty, "")


func _resolve_difficulty(level) -> int:
	if level is int:
		return level if DIFFICULTY_PRESETS.has(level) else -1
	if level is StringName:
		level = String(level)
	if level is String:
		var key: String = str(level).strip_edges().to_lower()
		for id in DIFFICULTY_NAMES:
			if DIFFICULTY_NAMES[id] == key:
				return id
	return -1


func register_piece_value(type: String, value: float) -> void:
	piece_values[type] = value


## Возвращает лучший ход для стороны, которая сейчас ходит.
## Если ходов нет — пустой словарь.
func choose_move(logic) -> Dictionary:
	_deadline_ms = Time.get_ticks_msec() + time_limit_ms
	_aborted = false
	last_depth_reached = 0
	_killers.clear()
	for i in MAX_PLY:
		_killers.append([-1, -1])
	_history.clear()
	var root_moves := _legal_moves_for(logic)
	if root_moves.is_empty():
		return {}
	# Слабый уровень иногда играет случайный легальный ход.
	if random_move_chance > 0.0 and _rng.randf() < random_move_chance:
		return root_moves[_rng.randi_range(0, root_moves.size() - 1)]
	_order_moves(logic, root_moves)
	var best_move: Dictionary = root_moves[0]
	var best_key := -1
	for d in range(1, maxi(depth, 1) + 1):
		var result := _search_root(logic, d, best_key)
		if _aborted:
			break
		if not result.is_empty():
			best_move = result["move"]
			best_key = _move_key(best_move)
			last_depth_reached = d
	return best_move


func _search_root(logic, search_depth: int, first_key: int = -1) -> Dictionary:
	var moves := _legal_moves_for(logic)
	if moves.is_empty():
		return {}
	_order_moves(logic, moves, -1, first_key)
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
		if eval_noise > 0.0:
			score += _rng.randf_range(-eval_noise, eval_noise)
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
	if ply >= MAX_PLY:
		return _evaluate(logic)
	if search_depth <= 0:
		# На горизонте доигрываем взятия; если королю шах — ищем ответы,
		# чтобы видеть мат на последнем полуходе (продление в шахе).
		if not logic.is_in_check(logic.side_to_move):
			if use_quiescence:
				return _quiescence(logic, alpha, beta, ply)
			return _evaluate(logic)
	var moves := _legal_moves_for(logic)
	if moves.is_empty():
		if logic.is_in_check(logic.side_to_move):
			return -MATE + ply
		return 0.0
	_order_moves(logic, moves, ply)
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
			_note_cutoff(m, ply, search_depth)
			break
	return best


## Quiescence: доигрываем только взятия и превращения, чтобы не «зевать» размены.
func _quiescence(logic, alpha: float, beta: float, ply: int) -> float:
	if Time.get_ticks_msec() >= _deadline_ms:
		_aborted = true
		return _evaluate(logic)
	var stand := _evaluate(logic)
	var best := stand
	if best >= beta:
		return best
	if best > alpha:
		alpha = best
	if ply >= MAX_QUIESCENCE_PLY:
		return best
	var moves := _legal_captures(logic)
	if moves.is_empty():
		return best
	_order_moves(logic, moves)
	for m in moves:
		if Time.get_ticks_msec() >= _deadline_ms:
			_aborted = true
			return best
		# Delta pruning: даже с запасом взятие не дотянет до alpha — пропускаем.
		var gain := _capture_gain(logic, m)
		if stand + gain + DELTA_MARGIN < alpha:
			continue
		var rec: Dictionary = logic._apply_move(m)
		var score: float = -_quiescence(logic, -beta, -alpha, ply + 1)
		logic._revert_move(rec)
		if _aborted:
			return best
		if score > best:
			best = score
		if best > alpha:
			alpha = best
		if alpha >= beta:
			break
	return best


## Материальная выгода взятия/превращения в сантипешках (для delta pruning).
func _capture_gain(logic, m: Dictionary) -> float:
	var gain := 0.0
	for csq in m["captures"]:
		var cap = logic.get_piece_at(csq)
		if cap != null:
			gain += piece_values.get(cap["type"], default_piece_value)
	if m["promotion"] != "":
		gain += piece_values.get(m["promotion"], default_piece_value)
	return gain


# ---------------------------------------------------------------- оценка

func _evaluate(logic) -> float:
	var score := 0.0
	for z in 8:
		for y in 8:
			for x in 8:
				var p = logic.board[z][y][x]
				if p == null:
					continue
				var v: float = piece_values.get(p["type"], default_piece_value)
				var pst := _pst(p["type"], x, y, z, p["color"])
				if p["color"] == Logic.WHITE:
					score += v + pst
				else:
					score -= v + pst
	return score if logic.side_to_move == Logic.WHITE else -score


func _pst(type: String, x: int, y: int, z: int, color: int) -> float:
	var table: Array
	match type:
		"pawn": table = PST_PAWN
		"knight": table = PST_KNIGHT
		"bishop": table = PST_BISHOP
		"rook": table = PST_ROOK
		"queen": table = PST_QUEEN
		"king": table = PST_KING
		_: return 0.0
	var r: int = y if color == Logic.WHITE else 7 - y
	var val: float = float(table[r][x])
	# В 3D фигурам полезно держаться ближе к середине по высоте: меньше
	# слоёв до маневра в любую сторону.
	if type != "pawn" and type != "king":
		val += (3.5 - absf(float(z) - 3.5)) * 4.0
	return val


# ---------------------------------------------------------------- генерация ходов

func _legal_moves_for(logic) -> Array:
	var side: int = logic.side_to_move
	var enemy: int = Logic.opposite(side)
	var ksq: Vector3i = logic.get_king_square(side)
	# Оптимизация: обычные фигуры без связок и не в шахе заведомо ходят легально.
	# При кастомных генераторах атак — консервативно проверяем каждый ход.
	var standard: bool = logic.custom_attack_generators.is_empty()
	var in_check := false
	var pinned: Dictionary = {}
	if standard:
		in_check = logic._is_attacked(logic.board, ksq, enemy)
		if not in_check:
			pinned = _find_pinned(logic, ksq, side, enemy)
	var out: Array = []
	for z in 8:
		for y in 8:
			for x in 8:
				var p = logic.board[z][y][x]
				if p == null or p["color"] != side:
					continue
				var from := Vector3i(x, y, z)
				var maybe_pinned: bool = pinned.has(from)
				for m in logic.get_pseudo_moves(from):
					if standard and not in_check and m["type"] != "king" \
							and not maybe_pinned and m["special"] != "en_passant":
						out.append(m)
						continue
					var rec: Dictionary = logic._apply_move(m)
					var new_ksq: Vector3i = m["to"] if m["type"] == "king" else ksq
					var illegal: bool = logic._is_attacked(logic.board, new_ksq, enemy)
					logic._revert_move(rec)
					if not illegal:
						out.append(m)
	return out


func _legal_captures(logic) -> Array:
	var side: int = logic.side_to_move
	var enemy: int = Logic.opposite(side)
	var ksq: Vector3i = logic.get_king_square(side)
	var standard: bool = logic.custom_attack_generators.is_empty()
	var in_check := false
	var pinned: Dictionary = {}
	if standard:
		in_check = logic._is_attacked(logic.board, ksq, enemy)
		if not in_check:
			pinned = _find_pinned(logic, ksq, side, enemy)
	var out: Array = []
	for z in 8:
		for y in 8:
			for x in 8:
				var p = logic.board[z][y][x]
				if p == null or p["color"] != side:
					continue
				var from := Vector3i(x, y, z)
				var maybe_pinned: bool = pinned.has(from)
				for m in logic.get_pseudo_moves(from):
					if m["captures"].is_empty() and m["promotion"] == "":
						continue
					if standard and not in_check and m["type"] != "king" \
							and not maybe_pinned and m["special"] != "en_passant":
						out.append(m)
						continue
					var rec: Dictionary = logic._apply_move(m)
					var new_ksq: Vector3i = m["to"] if m["type"] == "king" else ksq
					var illegal: bool = logic._is_attacked(logic.board, new_ksq, enemy)
					logic._revert_move(rec)
					if not illegal:
						out.append(m)
	return out


## Клетки своих фигур, прикрывающих короля от вражеских слона/ладьи/ферзя (связки).
## Направления — все 18 линий ферзя: 6 осей и 12 рёберных диагоналей.
func _find_pinned(logic, ksq: Vector3i, side: int, enemy: int) -> Dictionary:
	var pinned: Dictionary = {}
	var dirs: Array = Logic.QUEEN_DIRS_3D
	for d in dirs:
		var cur: Vector3i = ksq + d
		var blocker := Vector3i(-1, -1, -1)
		while Logic.in_bounds(cur):
			var p = logic.board[cur.z][cur.y][cur.x]
			if p != null:
				if blocker == Vector3i(-1, -1, -1):
					if p["color"] != side:
						break
					blocker = cur
				else:
					if p["color"] == enemy:
						var t: String = p["type"]
						var axis: bool = absi(d.x) + absi(d.y) + absi(d.z) == 1
						if t == "queen" or (not axis and t == "bishop") or (axis and t == "rook"):
							pinned[blocker] = true
					break
			cur += d
	return pinned


## Упорядочивание ходов: PV → взятия (MVV-LVA) → превращения → killer → history.
## ply < 0 — корень или quiescence (killer/history не используются).
func _order_moves(logic, moves: Array, ply: int = -1, preferred_key: int = -1) -> void:
	var killer1 := -1
	var killer2 := -1
	if ply >= 0 and ply < _killers.size():
		var k: Array = _killers[ply]
		killer1 = k[0]
		killer2 = k[1]
	var scored: Array = []
	for m in moves:
		var s := 0.0
		var key := _move_key(m)
		if key == preferred_key:
			s += 100000.0
		var tactical := false
		for csq in m["captures"]:
			var cap = logic.get_piece_at(csq)
			if cap != null:
				s += piece_values.get(cap["type"], default_piece_value) * 10.0
				s -= piece_values.get(m["type"], default_piece_value)
				tactical = true
		if m["promotion"] != "":
			s += piece_values.get(m["promotion"], default_piece_value)
			tactical = true
		if not tactical:
			if key == killer1:
				s += 900.0
			elif key == killer2:
				s += 800.0
			else:
				s += minf(_history.get(key, 0.0), 600.0)
		scored.append({"s": s, "m": m})
	scored.sort_custom(func(a, b) -> bool: return a["s"] > b["s"])
	moves.clear()
	for e in scored:
		moves.append(e["m"])


func _move_key(m: Dictionary) -> int:
	var f: Vector3i = m["from"]
	var t: Vector3i = m["to"]
	var fi: int = f.z * 64 + f.y * 8 + f.x
	var ti: int = t.z * 64 + t.y * 8 + t.x
	return fi * 512 + ti


## Запоминает тихий ход, вызвавший отсечение: killer для глубины ply и history-бонус.
func _note_cutoff(m: Dictionary, ply: int, search_depth: int) -> void:
	if not m["captures"].is_empty() or m["promotion"] != "":
		return
	var key := _move_key(m)
	if ply >= 0 and ply < _killers.size():
		var k: Array = _killers[ply]
		if k[0] != key:
			k[1] = k[0]
			k[0] = key
	_history[key] = minf(_history.get(key, 0.0) + float(search_depth) * float(search_depth), 600.0)


# ---------------------------------------------------------------- позиционные таблицы
# Записаны «как на доске»: строка 0 — 8-я горизонталь (тыл чёрных), строка 7 — 1-я (тыл белых).
# Для белых берётся как есть, для чёрных зеркалится по вертикали. Слой z
# учитывается отдельно в _pst().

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
