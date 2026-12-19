extends Node3D

const BOARD_PATH := "res://assets/models/board/board.glb"
const WHITE_DIR := "res://assets/models/white/"
const BLACK_DIR := "res://assets/models/black/"
const CELL := 0.04
const PIECE_Y := 0.0132
const OUTLINE_SHADER := "res://shaders/piece_outline.gdshader"

# Тяжёлые фигуры по порядку от a до h.
const BACK_RANK := ["rook", "knight", "bishop", "queen", "king", "bishop", "knight", "rook"]

var _board: Node3D
var _outline_mat: ShaderMaterial
var _pause_layer: CanvasLayer


func _ready() -> void:
	_place_board()
	_place_armies()
	_darken_board()
	var cam := $Camera3D as Camera3D
	cam.look_at(Vector3(0.0, 0.02, 0.0))
	$MenuLayer/MenuButton.pressed.connect(_on_menu_pressed)


func _on_menu_pressed() -> void:
	_toggle_pause()


func _toggle_pause() -> void:
	if _pause_layer == null:
		_build_pause()
		_pause_layer.visible = true
	else:
		_pause_layer.visible = not _pause_layer.visible


func _build_pause() -> void:
	_pause_layer = CanvasLayer.new()
	_pause_layer.layer = 10
	add_child(_pause_layer)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(_on_dim_click)
	_pause_layer.add_child(dim)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_layer.add_child(center)
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.105, 0.110, 0.215, 0.98)
	sb.set_corner_radius_all(12)
	sb.border_width_left = 2.0
	sb.border_width_top = 2.0
	sb.border_width_right = 2.0
	sb.border_width_bottom = 2.0
	sb.border_color = Color(0.913, 0.271, 0.376)
	sb.shadow_size = 10.0
	sb.shadow_color = Color(0, 0, 0, 0.55)
	sb.content_margin_left = 24.0
	sb.content_margin_right = 24.0
	sb.content_margin_top = 20.0
	sb.content_margin_bottom = 20.0
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)
	var title := Label.new()
	title.text = "Пауза"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	vbox.add_child(title)
	vbox.add_child(_pause_button("Начать заново", _restart))
	vbox.add_child(_pause_button("Настройки", _settings))
	vbox.add_child(_pause_button("В главное меню", _to_menu))


func _pause_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(240, 44)
	b.add_theme_font_size_override("font_size", 18)
	b.add_theme_color_override("font_color", Color(0.94, 0.94, 0.96))
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.145, 0.150, 0.285)
	normal.set_corner_radius_all(10)
	b.add_theme_stylebox_override("normal", normal)
	var hover := StyleBoxFlat.new()
	hover.bg_color = Color(0.913, 0.271, 0.376)
	hover.set_corner_radius_all(10)
	b.add_theme_stylebox_override("hover", hover)
	var pressed := StyleBoxFlat.new()
	pressed.bg_color = Color(0.70, 0.19, 0.28)
	pressed.set_corner_radius_all(10)
	b.add_theme_stylebox_override("pressed", pressed)
	b.pressed.connect(cb)
	return b


func _on_dim_click(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_pause_layer.visible = false


func _restart() -> void:
	get_tree().reload_current_scene()


func _to_menu() -> void:
	get_tree().change_scene_to_file("res://scenes/menu.tscn")


func _settings() -> void:
	var cc := CenterContainer.new()
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_layer.add_child(cc)
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.105, 0.110, 0.215, 0.98)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(20.0)
	panel.add_theme_stylebox_override("panel", sb)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)
	var lbl := Label.new()
	lbl.text = "Настройки в разработке"
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 18)
	vbox.add_child(lbl)
	var close := _pause_button("Закрыть", func() -> void: cc.queue_free())
	vbox.add_child(close)
	cc.add_child(panel)


func _place_board() -> void:
	_board = load(BOARD_PATH).instantiate()
	add_child(_board)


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
	_mattify(piece)
	_add_outline(piece)
	add_child(piece)

# Обводка: дубликат меша с шейдером, который раздувает его по нормалям
# и рисует тёмным (inverted hull). Даёт контур каждой фигуре.
func _add_outline(node: Node) -> void:
	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(node, meshes)
	for mi in meshes:
		var outline := MeshInstance3D.new()
		outline.mesh = mi.mesh
		outline.material_override = _get_outline_material()
		mi.add_child(outline)

func _collect_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	for child in node.get_children():
		if child is MeshInstance3D:
			out.append(child)
		_collect_meshes(child, out)

func _get_outline_material() -> ShaderMaterial:
	if _outline_mat == null:
		_outline_mat = ShaderMaterial.new()
		_outline_mat.shader = load(OUTLINE_SHADER)
	return _outline_mat

# Затемняет светлые клетки доски, чтобы белые фигуры не сливались.
func _darken_board() -> void:
	_darken_node(_board)


func _darken_node(node: Node) -> void:
	for child in node.get_children():
		if child is MeshInstance3D:
			var mi := child as MeshInstance3D
			var mesh := mi.mesh
			if mesh:
				for i in mesh.get_surface_count():
					var mat: Material = mesh.surface_get_material(i)
					if mat is StandardMaterial3D:
						var sm := (mat as StandardMaterial3D).duplicate()
						if sm.albedo_color.get_luminance() > 0.45:
							sm.albedo_color = Color(sm.albedo_color.r * 0.5, sm.albedo_color.g * 0.42, sm.albedo_color.b * 0.34, 1)
						mi.set_surface_override_material(i, sm)
		_darken_node(child)

# Убирает «блестящий» вид: делает материалы фигур матовыми.
func _mattify(node: Node) -> void:
	for child in node.get_children():
		if child is MeshInstance3D:
			var mi := child as MeshInstance3D
			var mesh := mi.mesh
			if mesh:
				for i in mesh.get_surface_count():
					var mat: Material = mesh.surface_get_material(i)
					if mat is StandardMaterial3D:
						var sm := (mat as StandardMaterial3D).duplicate()
						sm.roughness = 0.8
						sm.metallic = 0.0
						mi.set_surface_override_material(i, sm)
		_mattify(child)
