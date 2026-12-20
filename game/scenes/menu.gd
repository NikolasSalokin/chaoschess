extends Control

const TEX_CELL := 64
const BOARD_CELLS := 32
const ACCENT := Color(0.913, 0.271, 0.376)
const ACCENT_DARK := Color(0.70, 0.19, 0.28)

@onready var _bg: ColorRect = $Bg
@onready var _board: Node2D = $Board
@onready var _pieces: Node2D = $Board/Pieces
@onready var _ui: Control = $UI
@onready var _settings_panel: PanelContainer = $SettingsPanel

var _board_sprite: Sprite2D
var _piece_labels: Array[Label] = []
var _cell := 64.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	var vp := get_viewport().get_visible_rect().size
	_cell = min(vp.x, vp.y) / 9.0
	_apply_fonts()
	_build_board()
	_build_pieces()
	_connect_buttons()
	_settings_panel.visible = false


func _process(_delta: float) -> void:
	var vp := get_viewport().get_visible_rect().size
	var cell: float = min(vp.x, vp.y) / 9.0
	var board_px: float = BOARD_CELLS * cell
	var offset := get_global_mouse_position() - vp / 2.0
	# Фон с запасом, чтобы параллакс не открывал края окна.
	_bg.size = vp * 1.4
	_bg.position = -vp * 0.2 + offset * -0.01
	# Шахматное поле крупнее окна: центрируем и масштабируем под текущий размер клетки.
	_board.position = (vp - Vector2(board_px, board_px)) / 2.0 + offset * -0.035
	_board_sprite.scale = Vector2.ONE * (cell / TEX_CELL)
	if abs(cell - _cell) > 0.5:
		_cell = cell
		for piece in _piece_labels:
			piece.add_theme_font_size_override("font_size", int(cell * 0.72))


func _apply_fonts() -> void:
	var black := _load_font("res://assets/fonts/NotoSans-Black.ttf")
	var bold := _load_font("res://assets/fonts/NotoSans-Bold.ttf")
	var title := $UI/Title as Label
	if black != null:
		title.add_theme_font_override("font", black)
	title.add_theme_font_size_override("font_size", 84)
	title.add_theme_color_override("font_color", Color.WHITE)
	title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	title.add_theme_constant_override("shadow_offset_x", 4)
	title.add_theme_constant_override("shadow_offset_y", 4)
	for btn_name: String in ["StartButton", "SettingsButton", "ExitButton"]:
		var btn := $UI.get_node(btn_name) as Button
		if bold != null:
			btn.add_theme_font_override("font", bold)
		btn.add_theme_font_size_override("font_size", 22)
		btn.add_theme_color_override("font_color", Color(0.94, 0.94, 0.96))
		btn.add_theme_color_override("font_hover_color", Color.WHITE)
		btn.add_theme_stylebox_override("normal", _flat(Color(0.145, 0.150, 0.285)))
		btn.add_theme_stylebox_override("hover", _flat(ACCENT))
		btn.add_theme_stylebox_override("pressed", _flat(ACCENT_DARK))
		btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_style_panel()


func _load_font(path: String) -> FontFile:
	if ResourceLoader.exists(path):
		var res := load(path)
		if res is FontFile:
			return res
	push_warning("Font not found: " + path)
	return null


func _build_board() -> void:
	var img := Image.create_empty(BOARD_CELLS * TEX_CELL, BOARD_CELLS * TEX_CELL, false, Image.FORMAT_RGBA8)
	for y: int in BOARD_CELLS:
		for x: int in BOARD_CELLS:
			var c := Color(1, 1, 1, 0.045) if (x + y) % 2 == 0 else Color(0, 0, 0, 0.10)
			for py: int in TEX_CELL:
				for px: int in TEX_CELL:
					img.set_pixel(x * TEX_CELL + px, y * TEX_CELL + py, c)
	var tex := ImageTexture.create_from_image(img)
	_board_sprite = Sprite2D.new()
	_board_sprite.texture = tex
	_board_sprite.centered = false
	_board.add_child(_board_sprite)


func _build_pieces() -> void:
	var defs := [
		["♘", Color(0.9, 0.9, 0.92, 0.85), "hop", 0.55],
		["♞", ACCENT, "hop", 0.55],
		["♜", Color(0.9, 0.9, 0.92, 0.85), "run", 0.45],
		["♖", ACCENT, "run", 0.45],
		["♗", Color(0.9, 0.9, 0.92, 0.85), "hop", 0.6],
		["♝", ACCENT, "hop", 0.6],
		["♕", Color(0.9, 0.9, 0.92, 0.85), "hop", 0.8],
		["♛", ACCENT, "hop", 0.8],
	]
	var symbols_font := _load_font("res://assets/fonts/NotoSansSymbols2-Regular.ttf")
	for def in defs:
		var piece := Label.new()
		piece.text = def[0]
		piece.add_theme_font_size_override("font_size", int(_cell * 0.72))
		piece.add_theme_color_override("font_color", def[1])
		if symbols_font != null:
			piece.add_theme_font_override("font", symbols_font)
		_pieces.add_child(piece)
		piece.position = _square_center(_random_square()) - piece.size / 2.0
		_piece_labels.append(piece)
		_animate(piece, def[2], def[3])


func _random_square() -> Vector2i:
	var vp := get_viewport().get_visible_rect().size
	var cols: int = max(1, int(vp.x / _cell) - 2)
	var rows: int = max(1, int(vp.y / _cell) - 2)
	var x0: int = (BOARD_CELLS - cols) / 2
	var y0: int = (BOARD_CELLS - rows) / 2
	return Vector2i(_rng.randi_range(x0, x0 + cols - 1), _rng.randi_range(y0, y0 + rows - 1))


func _square_center(sq: Vector2i) -> Vector2:
	return (Vector2(sq) + Vector2(0.5, 0.5)) * _cell


func _animate(piece: Label, style: String, speed: float) -> void:
	if style == "run":
		_run(piece, speed)
	else:
		_hop(piece, speed)


func _hop(piece: Label, speed: float) -> void:
	var from := piece.position + piece.size / 2.0
	var to := _square_center(_random_square())
	var tw := create_tween()
	tw.tween_method(_hop_step.bind(piece, from, to), 0.0, 1.0, speed)
	tw.tween_callback(_hop_done.bind(piece, speed))


func _hop_step(t: float, piece: Label, from: Vector2, to: Vector2) -> void:
	var pos := from.lerp(to, t)
	pos.y -= sin(t * PI) * _cell * 0.55
	piece.position = pos - piece.size / 2.0
	piece.scale = Vector2.ONE * (1.0 + 0.18 * sin(t * PI))


func _hop_done(piece: Label, speed: float) -> void:
	await get_tree().create_timer(_rng.randf_range(0.3, 1.1)).timeout
	if is_inside_tree():
		_hop(piece, speed)


func _run(piece: Label, speed: float) -> void:
	var from := piece.position + piece.size / 2.0
	var to := _run_target(from)
	var tw := create_tween()
	tw.tween_method(_run_step.bind(piece, from, to), 0.0, 1.0, speed)
	tw.tween_callback(_run_done.bind(piece, speed))


func _run_step(t: float, piece: Label, from: Vector2, to: Vector2) -> void:
	piece.position = from.lerp(to, t) - piece.size / 2.0


func _run_done(piece: Label, speed: float) -> void:
	await get_tree().create_timer(_rng.randf_range(0.3, 1.1)).timeout
	if is_inside_tree():
		_run(piece, speed)


func _run_target(from: Vector2) -> Vector2:
	var sq := Vector2i(int(from.x / _cell), int(from.y / _cell))
	var dir := _rng.randi_range(0, 3)
	var dist := _rng.randi_range(2, 6)
	match dir:
		0: sq.x += dist
		1: sq.x -= dist
		2: sq.y += dist
		3: sq.y -= dist
	return _square_center(_clamp_square(sq))


func _clamp_square(sq: Vector2i) -> Vector2i:
	var vp := get_viewport().get_visible_rect().size
	var cols: int = max(1, int(vp.x / _cell) - 2)
	var rows: int = max(1, int(vp.y / _cell) - 2)
	var x0: int = (BOARD_CELLS - cols) / 2
	var y0: int = (BOARD_CELLS - rows) / 2
	return Vector2i(clamp(sq.x, x0, x0 + cols - 1), clamp(sq.y, y0, y0 + rows - 1))


func _connect_buttons() -> void:
	$UI/StartButton.pressed.connect(_on_start_pressed)
	$UI/SettingsButton.pressed.connect(_on_settings_pressed)
	$UI/ExitButton.pressed.connect(_on_exit_pressed)
	$SettingsPanel/PanelVBox/CloseButton.pressed.connect(_on_settings_close)


func _style_panel() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.105, 0.110, 0.215, 0.98)
	sb.set_corner_radius_all(12)
	sb.border_width_left = 2.0
	sb.border_width_top = 2.0
	sb.border_width_right = 2.0
	sb.border_width_bottom = 2.0
	sb.border_color = ACCENT
	sb.shadow_size = 10.0
	sb.shadow_color = Color(0, 0, 0, 0.55)
	_settings_panel.add_theme_stylebox_override("panel", sb)


func _flat(color: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 28.0
	sb.content_margin_right = 28.0
	sb.content_margin_top = 12.0
	sb.content_margin_bottom = 12.0
	return sb


func _on_start_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/variant_menu.tscn")


func _on_settings_pressed() -> void:
	_settings_panel.visible = true


func _on_settings_close() -> void:
	_settings_panel.visible = false


func _on_exit_pressed() -> void:
	get_tree().quit()