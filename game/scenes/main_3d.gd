extends Node3D
## Трёхмерные шахматы 8x8x8 (Raumschach-стиль): полупрозрачные слои,
## орбитальная камера, выбор клетки лучом.

const Logic := preload("res://scripts/chess_logic_3d.gd")
const Bot := preload("res://scripts/chess_bot_3d.gd")

const WHITE_DIR := "res://assets/models/white/"
const BLACK_DIR := "res://assets/models/black/"
const CELL := 0.04
const OUTLINE_SHADER := "res://shaders/piece_outline.gdshader"
const LAYER_SHADER := "res://shaders/layer_board.gdshader"
const OUTLINE_WIDTHS := {
	"pawn": 0.0028,
	"bishop": 0.0028,
	"knight": 0.0028,
	"rook": 0.0028,
	"queen": 0.0028,
	"king": 0.0028,
}
const MOVE_TIME := 0.25
const BOT_MOVE_TIME := 0.7  # ход бота анимируем медленнее, чтобы был сопоставим с ходом игрока
const PROMOTION_NAMES := {"queen": "Ферзь", "rook": "Ладья", "bishop": "Слон", "knight": "Конь"}

const LAYER_H := 0.05       # расстояние между слоями = высоте фигуры (50 мм)
const PLATE_T := 0.004      # высота плоскости нижнего слоя
const BOARD_HALF := CELL * 4.0
const PIECE_HEIGHT := 0.052
const MARKER_LIFT := 0.0004
const CANDLE_X := 0.26

# Орбитальная камера.
const CAM_TARGET := Vector3(0.0, 0.18, 0.0)
const CAM_MIN_DIST := 0.45
const CAM_MAX_DIST := 2.2
const CAM_MIN_PITCH := 0.05
const CAM_MAX_PITCH := 1.45
const CAM_DEFAULT_DIST := 0.85
const CAM_DEFAULT_PITCH := 0.49

var _logic: Logic
var _outline_mats: Dictionary = {}
var _pause_layer: CanvasLayer

var _bot: RefCounted
var _bot_color := -1
var _my_color := -1                 # цвет игрока в онлайн-режиме

var _piece_nodes: Dictionary = {}      # Vector3i(x, y, z) -> Node3D
var _selected := Vector3i(-1, -1, -1)
var _legal_moves: Array = []
var _busy := false
var _game_over := false

var _markers: Node3D
var _last_markers: Node3D
var _status_markers: Node3D
var _mat_move: StandardMaterial3D
var _mat_capture: StandardMaterial3D
var _mat_selected: StandardMaterial3D
var _mat_check: StandardMaterial3D
var _mat_last: StandardMaterial3D
var _mat_hover: StandardMaterial3D
var _turn_label: Label
var _promotion_layer: CanvasLayer

var _yaw := 0.0
var _pitch := CAM_DEFAULT_PITCH
var _cam_dist := CAM_DEFAULT_DIST
var _orbiting := false
var _cam_tween: Tween

# Свечи по бокам доски (как в 2D-сцене).
var _candle_lights: Array[OmniLight3D] = []
var _candle_flames: Array[Node3D] = []
var _flicker_t := 0.0

# Управление: подсветка клетки под курсором и выбранный рабочий слой.
var _hover_sq := Vector3i(-1, -1, -1)
var _hover_marker: MeshInstance3D
var _active_layer := -1             # -1 = все слои
var _layer_mats: Array[ShaderMaterial] = []
var _hint_label: Label


func _ready() -> void:
	_logic = Logic.new()
	_place_layers()
	_place_armies()
	_place_candles()
	_init_markers()
	_build_hud()
	_update_camera()
	$MenuLayer/MenuButton.pressed.connect(_on_menu_pressed)
	if GameState.mode == "bot":
		_bot = Bot.new(GameState.bot_difficulty)
		_bot_color = Logic.BLACK
	elif GameState.mode == "online":
		_my_color = Logic.WHITE if GameState.my_color == "white" else Logic.BLACK
		_yaw = 0.0 if _my_color == Logic.WHITE else PI
		_update_camera()
		Net.move_received.connect(_on_move_received)
		Net.peer_left.connect(_on_peer_left)
		Net.relay_disconnected.connect(_on_peer_left)
		Net.sync_request_received.connect(_on_sync_request)
		Net.sync_received.connect(_on_sync_received)
		Net.peer_disconnected.connect(_on_peer_disconnected)
		Net.peer_rejoined.connect(_on_peer_rejoined)
		Net.reconnecting.connect(_on_reconnecting)
		Net.rejoined.connect(_on_rejoined)
	_update_status()
	_maybe_bot_turn()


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
	panel.add_theme_stylebox_override("panel", _panel_style())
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


func _to_menu() -> void:
	Net.close()
	GameState.mode = "local"
	get_tree().change_scene_to_file("res://scenes/menu.tscn")


# ---------------------------------------------------------------- слои и фигуры

func _place_layers() -> void:
	# Тёмное основание под нижним слоем (верх на высоте PLATE_T).
	var base := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(BOARD_HALF * 2.0 + 0.02, 0.008, BOARD_HALF * 2.0 + 0.02)
	base.mesh = bm
	var base_mat := StandardMaterial3D.new()
	base_mat.albedo_color = Color(0.09, 0.07, 0.06)
	base_mat.roughness = 0.85
	base.material_override = base_mat
	# Немного утоплено: верх на 0.0034, а не на 0.004 — иначе верх основания
	# совпадает с плоскостью слоя 0 (y=PLATE_T) и они сливаются (z-fighting).
	base.position = Vector3(0.0, -0.0006, 0.0)
	add_child(base)
	var shader := load(LAYER_SHADER)
	for z in 8:
		var mi := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(BOARD_HALF * 2.0, BOARD_HALF * 2.0)
		mi.mesh = pm
		var mat := ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter("parity_offset", float(z % 2))
		_layer_mats.append(mat)
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = Vector3(0.0, _layer_top_y(z), 0.0)
		add_child(mi)


func _layer_top_y(z: int) -> float:
	return float(z) * LAYER_H + PLATE_T


## Свечи по бокам доски — та же модель, что в обычной 2D-сцене:
## тёплый антуражный свет с мерцанием.
func _place_candles() -> void:
	var wax := StandardMaterial3D.new()
	wax.albedo_color = Color(0.93, 0.88, 0.78)
	wax.roughness = 0.55
	var holder_mat := StandardMaterial3D.new()
	holder_mat.albedo_color = Color(0.55, 0.40, 0.20)
	holder_mat.metallic = 0.85
	holder_mat.roughness = 0.35
	var wick_mat := StandardMaterial3D.new()
	wick_mat.albedo_color = Color(0.08, 0.05, 0.03)
	wick_mat.roughness = 0.9
	var flame_mat := StandardMaterial3D.new()
	flame_mat.albedo_color = Color(1.0, 0.55, 0.15)
	flame_mat.emission_enabled = true
	flame_mat.emission = Color(1.0, 0.55, 0.15)
	flame_mat.emission_energy_multiplier = 3.0
	flame_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flame_mat.alpha = 0.75
	var core_mat := StandardMaterial3D.new()
	core_mat.albedo_color = Color(1.0, 0.85, 0.45)
	core_mat.emission_enabled = true
	core_mat.emission = Color(1.0, 0.85, 0.45)
	core_mat.emission_energy_multiplier = 6.0
	for x in [-CANDLE_X, CANDLE_X]:
		var root := Node3D.new()
		root.position = Vector3(x, 0.0, 0.0)
		add_child(root)
		var base := MeshInstance3D.new()
		var bm := CylinderMesh.new()
		bm.top_radius = 0.030
		bm.bottom_radius = 0.034
		bm.height = 0.010
		base.mesh = bm
		base.material_override = holder_mat
		base.position = Vector3(0, 0.005, 0)
		root.add_child(base)
		var stem := MeshInstance3D.new()
		var stm := CylinderMesh.new()
		stm.top_radius = 0.006
		stm.bottom_radius = 0.006
		stm.height = 0.045
		stem.mesh = stm
		stem.material_override = holder_mat
		stem.position = Vector3(0, 0.0325, 0)
		root.add_child(stem)
		var tray := MeshInstance3D.new()
		var tm := CylinderMesh.new()
		tm.top_radius = 0.020
		tm.bottom_radius = 0.010
		tm.height = 0.008
		tray.mesh = tm
		tray.material_override = holder_mat
		tray.position = Vector3(0, 0.059, 0)
		root.add_child(tray)
		var stick := MeshInstance3D.new()
		var sm := CylinderMesh.new()
		sm.top_radius = 0.015
		sm.bottom_radius = 0.019
		sm.height = 0.095
		stick.mesh = sm
		stick.material_override = wax
		stick.position = Vector3(0, 0.1105, 0)
		root.add_child(stick)
		var melt := MeshInstance3D.new()
		var mm := SphereMesh.new()
		mm.radius = 0.0155
		mm.height = 0.011
		melt.mesh = mm
		melt.material_override = wax
		melt.position = Vector3(0, 0.157, 0)
		root.add_child(melt)
		for i in 3:
			var drip := MeshInstance3D.new()
			var dm := SphereMesh.new()
			dm.radius = 0.0035
			dm.height = 0.006
			drip.mesh = dm
			drip.material_override = wax
			var ang: float = float(i) * 2.1 + x
			drip.position = Vector3(cos(ang) * 0.017, 0.10 + float(i) * 0.018, sin(ang) * 0.017)
			drip.scale = Vector3(1.0, 1.8, 1.0)
			root.add_child(drip)
		var wick := MeshInstance3D.new()
		var wm := CylinderMesh.new()
		wm.top_radius = 0.0012
		wm.bottom_radius = 0.0012
		wm.height = 0.010
		wick.mesh = wm
		wick.material_override = wick_mat
		wick.position = Vector3(0, 0.163, 0)
		root.add_child(wick)
		var flame := Node3D.new()
		flame.position = Vector3(0, 0.166, 0)
		root.add_child(flame)
		var glow := MeshInstance3D.new()
		var gm := SphereMesh.new()
		gm.radius = 0.006
		gm.height = 0.016
		glow.mesh = gm
		glow.material_override = flame_mat
		flame.add_child(glow)
		var core := MeshInstance3D.new()
		var cm := SphereMesh.new()
		cm.radius = 0.0032
		cm.height = 0.009
		core.mesh = cm
		core.material_override = core_mat
		core.position = Vector3(0, -0.001, 0)
		flame.add_child(core)
		var light := OmniLight3D.new()
		light.position = Vector3(0, 0.172, 0)
		light.light_color = Color(1.0, 0.72, 0.42)
		light.light_energy = 0.8
		light.omni_range = 1.3
		root.add_child(light)
		_candle_lights.append(light)
		_candle_flames.append(flame)


func _process(delta: float) -> void:
	_flicker_t += delta
	for i in _candle_lights.size():
		var w := sin(_flicker_t * 8.0 + i * 2.7) * 0.6 + sin(_flicker_t * 19.0 + i * 1.1) * 0.4
		_candle_lights[i].light_energy = 0.8 + 0.18 * w
		_candle_flames[i].scale = Vector3.ONE * (1.0 + 0.18 * w)
	_update_hover()


func _place_armies() -> void:
	for entry in _logic.get_all_pieces():
		_spawn_piece(entry["piece"]["type"], entry["piece"]["color"], entry["sq"])


## Пересобирает фигуры по текущему состоянию логики (ресинхронизация в онлайне).
func _rebuild_pieces() -> void:
	for sq in _piece_nodes.keys():
		var n: Node3D = _piece_nodes[sq]
		if is_instance_valid(n):
			n.queue_free()
	_piece_nodes.clear()
	_deselect()
	_clear_children(_last_markers)
	_place_armies()


func _spawn_piece(piece_type: String, color: int, sq: Vector3i) -> Node3D:
	var dir := WHITE_DIR if color == Logic.WHITE else BLACK_DIR
	var suffix := "_white.glb" if color == Logic.WHITE else "_black.glb"
	var piece: Node3D = load(dir + piece_type + suffix).instantiate()
	piece.position = _square_to_world(sq)
	_mattify(piece)
	add_child(piece)
	_add_pick_collision(piece, sq.z)
	_add_outline(piece, piece_type)
	_piece_nodes[sq] = piece
	return piece


## Точный выбор фигуры лучом: trimesh-коллизия по настоящим мешам
## (AABB-колонки цепляли соседние фигуры). Слой коллизии = номер слоя доски.
func _add_pick_collision(piece: Node3D, z: int) -> void:
	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(piece, meshes)
	var body := StaticBody3D.new()
	body.name = "PickBody"
	body.collision_layer = 1 << z
	body.collision_mask = 0
	body.set_meta("piece", piece)
	piece.add_child(body)
	var inv := piece.global_transform.affine_inverse()
	for mi in meshes:
		if mi.mesh == null:
			continue
		var shape := mi.mesh.create_trimesh_shape()
		if shape == null:
			continue
		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.transform = inv * mi.global_transform
		body.add_child(cs)


func _square_to_world(sq: Vector3i) -> Vector3:
	return Vector3(
		(float(sq.x) - 3.5) * CELL,
		_layer_top_y(sq.z),
		(float(sq.y) - 3.5) * CELL
	)


func _add_outline(node: Node, piece_type: String) -> void:
	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(node, meshes)
	for mi in meshes:
		var outline := MeshInstance3D.new()
		outline.mesh = mi.mesh
		outline.material_override = _get_outline_material(piece_type)
		mi.add_child(outline)


func _collect_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	for child in node.get_children():
		if child is MeshInstance3D:
			out.append(child)
		_collect_meshes(child, out)


func _get_outline_material(piece_type: String) -> ShaderMaterial:
	if not _outline_mats.has(piece_type):
		var mat := ShaderMaterial.new()
		mat.shader = load(OUTLINE_SHADER)
		mat.set_shader_parameter("outline_width", OUTLINE_WIDTHS.get(piece_type, 0.0028))
		_outline_mats[piece_type] = mat
	return _outline_mats[piece_type]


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


# ---------------------------------------------------------------- интерфейс

func _panel_style() -> StyleBoxFlat:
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
	return sb


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	_turn_label = Label.new()
	_turn_label.add_theme_font_size_override("font_size", 20)
	_turn_label.add_theme_color_override("font_color", Color(0.94, 0.94, 0.98))
	_turn_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	_turn_label.add_theme_constant_override("outline_size", 6)
	_turn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	layer.add_child(_turn_label)
	_turn_label.anchor_left = 1.0
	_turn_label.anchor_right = 1.0
	_turn_label.offset_left = -360.0
	_turn_label.offset_right = -16.0
	_turn_label.offset_top = 16.0
	_turn_label.offset_bottom = 52.0
	_hint_label = Label.new()
	_hint_label.add_theme_font_size_override("font_size", 14)
	_hint_label.add_theme_color_override("font_color", Color(0.75, 0.78, 0.9))
	_hint_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	_hint_label.add_theme_constant_override("outline_size", 4)
	layer.add_child(_hint_label)
	_hint_label.anchor_top = 1.0
	_hint_label.anchor_bottom = 1.0
	_hint_label.offset_left = 16.0
	_hint_label.offset_right = 720.0
	_hint_label.offset_top = -38.0
	_hint_label.offset_bottom = -12.0
	_update_hint()


func _update_hint() -> void:
	var layer_text := "все слои" if _active_layer < 0 else "слой %d" % (_active_layer + 1)
	_hint_label.text = "ЛКМ — выбор · ПКМ — вращение · колесо — масштаб · стрелки — поворот · 1–8 — слой (сейчас: %s)" % layer_text


func _init_markers() -> void:
	_last_markers = Node3D.new()
	add_child(_last_markers)
	_status_markers = Node3D.new()
	add_child(_status_markers)
	_markers = Node3D.new()
	add_child(_markers)
	_mat_move = _marker_material(Color(0.25, 0.95, 0.50, 0.9))
	_mat_capture = _marker_material(Color(0.95, 0.30, 0.25, 0.85))
	_mat_selected = _marker_material(Color(1.0, 0.85, 0.25, 0.45))
	_mat_check = _marker_material(Color(1.0, 0.15, 0.15, 0.6))
	_mat_last = _marker_material(Color(0.95, 0.80, 0.30, 0.20))
	_mat_hover = _marker_material(Color(0.90, 0.95, 1.0, 0.28))
	_hover_marker = MeshInstance3D.new()
	var hmesh := BoxMesh.new()
	hmesh.size = Vector3(CELL * 0.92, 0.0005, CELL * 0.92)
	_hover_marker.mesh = hmesh
	_hover_marker.material_override = _mat_hover
	_hover_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_hover_marker.visible = false
	add_child(_hover_marker)


func _marker_material(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _clear_children(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


func _marker_pos(sq: Vector3i) -> Vector3:
	return Vector3(
		(float(sq.x) - 3.5) * CELL,
		_layer_top_y(sq.z) + MARKER_LIFT,
		(float(sq.y) - 3.5) * CELL
	)


func _add_square_marker(parent: Node3D, sq: Vector3i, mat: Material, size: float) -> void:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(size, 0.0006, size)
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = _marker_pos(sq)
	parent.add_child(mi)


func _add_dot_marker(parent: Node3D, sq: Vector3i, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.005
	mesh.bottom_radius = 0.005
	mesh.height = 0.0008
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = _marker_pos(sq)
	parent.add_child(mi)


func _add_ring_marker(parent: Node3D, sq: Vector3i, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var mesh := TorusMesh.new()
	mesh.inner_radius = 0.0125
	mesh.outer_radius = 0.0165
	mesh.rings = 24
	mesh.ring_segments = 8
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = _marker_pos(sq) + Vector3(0.0, 0.0018, 0.0)
	parent.add_child(mi)


# ---------------------------------------------------------------- камера и ввод

func _update_camera() -> void:
	var cam := $Camera3D as Camera3D
	var offset := Vector3(
		sin(_yaw) * cos(_pitch),
		sin(_pitch),
		cos(_yaw) * cos(_pitch)
	) * _cam_dist
	cam.position = CAM_TARGET + offset
	cam.look_at(CAM_TARGET, Vector3.UP)


## Локальная игра: после каждого хода камера плавно поворачивается к доске
## стороной того, кто сейчас ходит (после хода белых — стороной чёрных).
func _auto_rotate_camera() -> void:
	if GameState.mode == "online":
		return
	var target := PI if _logic.side_to_move == Logic.BLACK else 0.0
	var diff := wrapf(target - _yaw, -PI, PI)
	if absf(diff) < 0.001:
		return
	if _cam_tween != null and _cam_tween.is_valid():
		_cam_tween.kill()
	_cam_tween = create_tween()
	_cam_tween.tween_method(_apply_camera_yaw, _yaw, _yaw + diff, 0.6) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _apply_camera_yaw(y: float) -> void:
	_yaw = y
	_update_camera()


func _stop_camera_tween() -> void:
	if _cam_tween != null and _cam_tween.is_valid():
		_cam_tween.kill()


## Рабочий слой: выбираются фигуры только на нём, плита подсвечивается.
## -1 — все слои (по умолчанию).
func _set_active_layer(z: int) -> void:
	_active_layer = z
	for i in _layer_mats.size():
		_layer_mats[i].set_shader_parameter("alpha", 0.22 if i == z else 0.10)
	_update_hint()
	_update_hover()


## Клетка под курсором: подсветка до клика, чтобы было видно, что выберется.
func _update_hover() -> void:
	if _hover_marker == null:
		return
	if _orbiting or _busy or _game_over or _promotion_layer != null \
			or (_pause_layer != null and _pause_layer.visible):
		_hover_marker.visible = false
		_hover_sq = Vector3i(-1, -1, -1)
		return
	var sq := _pick_square(get_viewport().get_mouse_position())
	_hover_sq = sq
	if sq == Vector3i(-1, -1, -1):
		_hover_marker.visible = false
		return
	_hover_marker.position = Vector3(
		(float(sq.x) - 3.5) * CELL,
		_layer_top_y(sq.z) + 0.0002,
		(float(sq.y) - 3.5) * CELL
	)
	_hover_marker.visible = true


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_orbiting = mb.pressed
			return
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_stop_camera_tween()
			_cam_dist = clampf(_cam_dist * 0.9, CAM_MIN_DIST, CAM_MAX_DIST)
			_update_camera()
			return
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_stop_camera_tween()
			_cam_dist = clampf(_cam_dist * 1.1, CAM_MIN_DIST, CAM_MAX_DIST)
			_update_camera()
			return
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			if _busy or _game_over or _promotion_layer != null:
				return
			if _pause_layer != null and _pause_layer.visible:
				return
			var sq := _pick_square(mb.position)
			if sq == Vector3i(-1, -1, -1):
				if _selected != Vector3i(-1, -1, -1):
					_deselect()
				return
			_on_square_clicked(sq)
	elif event is InputEventMouseMotion:
		if _orbiting:
			var mm := event as InputEventMouseMotion
			_stop_camera_tween()
			_yaw -= mm.relative.x * 0.008
			_pitch = clampf(_pitch + mm.relative.y * 0.008, CAM_MIN_PITCH, CAM_MAX_PITCH)
			_update_camera()
	elif event is InputEventKey:
		var key := event as InputEventKey
		if not key.pressed:
			return
		match key.keycode:
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8:
				var z: int = key.keycode - KEY_1
				_set_active_layer(-1 if z == _active_layer else z)
			KEY_0:
				_set_active_layer(-1)
			KEY_LEFT:
				_stop_camera_tween()
				_yaw += 0.1
				_update_camera()
			KEY_RIGHT:
				_stop_camera_tween()
				_yaw -= 0.1
				_update_camera()
			KEY_UP:
				_stop_camera_tween()
				_pitch = clampf(_pitch + 0.06, CAM_MIN_PITCH, CAM_MAX_PITCH)
				_update_camera()
			KEY_DOWN:
				_stop_camera_tween()
				_pitch = clampf(_pitch - 0.06, CAM_MIN_PITCH, CAM_MAX_PITCH)
				_update_camera()


## Выбор клетки лучом: фигуры (AABB), клетки-цели легальных ходов, затем
## ближайшая плоскость слоя в пределах доски. Если выбранная фигура
## перекрывает свою же клетку-цель (например, ход «вперёд» от камеры),
## приоритет у клетки-цели.
func _pick_square(mouse_pos: Vector2) -> Vector3i:
	var cam := $Camera3D as Camera3D
	var origin := cam.project_ray_origin(mouse_pos)
	var dir := cam.project_ray_normal(mouse_pos)
	var piece_sq := Vector3i(-1, -1, -1)
	var piece_t := INF
	var space_state := get_world_3d().direct_space_state
	if space_state != null:
		var query := PhysicsRayQueryParameters3D.create(origin, origin + dir * 10.0)
		query.collision_mask = (1 << _active_layer) if _active_layer >= 0 else 0xFF
		query.collide_with_areas = false
		var hit := space_state.intersect_ray(query)
		if not hit.is_empty():
			var body: Object = hit["collider"]
			if body != null and body.has_meta("piece"):
				var pnode: Node3D = body.get_meta("piece")
				for sq in _piece_nodes.keys():
					if _piece_nodes[sq] == pnode:
						piece_sq = sq
						piece_t = origin.distance_to(hit["position"])
						break
	var target_sq := Vector3i(-1, -1, -1)
	var target_t := INF
	if _selected != Vector3i(-1, -1, -1):
		for m in _legal_moves:
			var to: Vector3i = m["to"]
			var top := _layer_top_y(to.z)
			var box := AABB(
				Vector3((float(to.x) - 3.5) * CELL - CELL * 0.5, top - 0.004, (float(to.y) - 3.5) * CELL - CELL * 0.5),
				Vector3(CELL, 0.008, CELL)
			)
			var hit = box.intersects_ray(origin, dir)
			if hit != null:
				var hit_v: Vector3 = hit
				var t := origin.distance_to(hit_v)
				if t < target_t:
					target_t = t
					target_sq = to
	if target_sq != Vector3i(-1, -1, -1):
		if piece_sq == Vector3i(-1, -1, -1) or piece_sq == _selected \
				or piece_sq == target_sq or target_t <= piece_t + 0.01:
			return target_sq
	if piece_sq != Vector3i(-1, -1, -1):
		return piece_sq
	if absf(dir.y) < 0.0001:
		return Vector3i(-1, -1, -1)
	if _active_layer >= 0:
		var plane_y := _layer_top_y(_active_layer)
		var t := (plane_y - origin.y) / dir.y
		if t < 0.0:
			return Vector3i(-1, -1, -1)
		var hit := origin + dir * t
		if absf(hit.x) > BOARD_HALF or absf(hit.z) > BOARD_HALF:
			return Vector3i(-1, -1, -1)
		var col := int(round(hit.x / CELL + 3.5))
		var row := int(round(hit.z / CELL + 3.5))
		if col < 0 or col > 7 or row < 0 or row > 7:
			return Vector3i(-1, -1, -1)
		return Vector3i(col, row, _active_layer)
	var best_t := INF
	for z in 8:
		var plane_y := _layer_top_y(z)
		var t := (plane_y - origin.y) / dir.y
		if t < 0.0 or t >= best_t:
			continue
		var hit := origin + dir * t
		if absf(hit.x) > BOARD_HALF or absf(hit.z) > BOARD_HALF:
			continue
		var col := int(round(hit.x / CELL + 3.5))
		var row := int(round(hit.z / CELL + 3.5))
		if col < 0 or col > 7 or row < 0 or row > 7:
			continue
		best_t = t
		piece_sq = Vector3i(col, row, z)
	return piece_sq


func _on_square_clicked(sq: Vector3i) -> void:
	if _selected != Vector3i(-1, -1, -1):
		if sq == _selected:
			_deselect()
			return
		var matches: Array = []
		for m in _legal_moves:
			if m["to"] == sq:
				matches.append(m)
		if not matches.is_empty():
			if matches.size() > 1 and matches[0]["promotion"] != "":
				_open_promotion(matches)
			else:
				_do_move(matches[0])
			return
	var piece = _logic.get_piece_at(sq)
	if piece != null and piece["color"] == _logic.side_to_move and _can_control(piece["color"]):
		_select(sq)
	else:
		_deselect()


func _can_control(color: int) -> bool:
	if GameState.mode != "online":
		return true
	return color == _my_color


func _select(sq: Vector3i) -> void:
	_selected = sq
	_legal_moves = _logic.get_legal_moves(sq)
	_clear_children(_markers)
	_add_square_marker(_markers, sq, _mat_selected, 0.037)
	var seen := {}
	for m in _legal_moves:
		var to: Vector3i = m["to"]
		if seen.has(to):
			continue
		seen[to] = true
		if not m["captures"].is_empty():
			_add_ring_marker(_markers, to, _mat_capture)
		else:
			_add_dot_marker(_markers, to, _mat_move)


func _deselect() -> void:
	_selected = Vector3i(-1, -1, -1)
	_legal_moves = []
	_clear_children(_markers)


# ---------------------------------------------------------------- ход и анимация

func _do_move(move: Dictionary, dur: float = MOVE_TIME, send: bool = true) -> void:
	if _busy:
		return
	_busy = true
	_deselect()
	_clear_children(_last_markers)
	var from: Vector3i = move["from"]
	var to: Vector3i = move["to"]
	var color: int = move["color"]
	var promote_to: String = move["promotion"]
	if not _logic.make_move(move):
		_busy = false
		return
	if send and GameState.mode == "online":
		Net.send_move(move["from"], move["to"], move["promotion"])

	for csq in move["captures"]:
		var cnode: Node3D = _piece_nodes.get(csq)
		if cnode == null:
			continue
		_piece_nodes.erase(csq)
		var ct := create_tween()
		ct.tween_interval(dur * 0.45)
		ct.tween_property(cnode, "scale", Vector3(0.01, 0.01, 0.01), dur * 0.35)
		ct.tween_callback(cnode.queue_free)

	var node: Node3D = _piece_nodes.get(from)
	if node == null:
		push_error("ChaosChess 3D: нет узла фигуры на клетке " + str(from))
		_busy = false
		return
	_piece_nodes.erase(from)
	_piece_nodes[to] = node
	var body := node.get_node_or_null("PickBody") as StaticBody3D
	if body != null:
		body.collision_layer = 1 << to.z
	var tw := create_tween()
	tw.tween_property(node, "position", _square_to_world(to), dur) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	_show_last_move(from, to)
	await tw.finished

	if promote_to != "":
		var old: Node3D = _piece_nodes.get(to)
		if old != null:
			_piece_nodes.erase(to)
			old.queue_free()
		var fresh := _spawn_piece(promote_to, color, to)
		fresh.scale = Vector3(0.15, 0.15, 0.15)
		var pt := create_tween()
		pt.tween_property(fresh, "scale", Vector3.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	_busy = false
	_check_game_end()
	_update_status()
	_auto_rotate_camera()
	_maybe_bot_turn()


func _show_last_move(from: Vector3i, to: Vector3i) -> void:
	_add_square_marker(_last_markers, from, _mat_last, 0.036)
	_add_square_marker(_last_markers, to, _mat_last, 0.036)


func _update_status() -> void:
	var side: int = _logic.side_to_move
	var text: String
	if GameState.mode == "online":
		text = "Ваш ход" if side == _my_color else "Ход соперника"
	else:
		text = "Ход белых" if side == Logic.WHITE else "Ход чёрных"
	_clear_children(_status_markers)
	if _logic.is_in_check(side):
		text += " — шах!"
		var ksq: Vector3i = _logic.get_king_square(side)
		if ksq != Vector3i(-1, -1, -1):
			_add_square_marker(_status_markers, ksq, _mat_check, 0.038)
	if _game_over:
		text = "Партия окончена"
	_turn_label.text = text


# ---------------------------------------------------------------- бот

func _maybe_bot_turn() -> void:
	if _bot == null or _game_over or _busy:
		return
	if _logic.side_to_move != _bot_color:
		return
	_bot_move()


func _bot_move() -> void:
	_busy = true
	_turn_label.text = "Бот думает…"
	await get_tree().process_frame
	if not is_inside_tree():
		return
	var move: Dictionary = _bot.choose_move(_logic)
	_busy = false
	if _game_over:
		return
	if move.is_empty():
		_update_status()
		return
	_do_move(move, BOT_MOVE_TIME)


# ---------------------------------------------------------------- онлайн

func _on_move_received(data: Dictionary) -> void:
	var from_arr: Array = data.get("from", [])
	var to_arr: Array = data.get("to", [])
	if from_arr.size() < 3 or to_arr.size() < 3:
		return
	var from := Vector3i(int(from_arr[0]), int(from_arr[1]), int(from_arr[2]))
	var to := Vector3i(int(to_arr[0]), int(to_arr[1]), int(to_arr[2]))
	var promo: String = str(data.get("promotion", ""))
	var move := _logic.find_legal_move(from, to, promo)
	if move.is_empty():
		# Рассинхрон: просим у соперника полную позицию.
		Net.request_sync()
		return
	_do_move(move, MOVE_TIME, false)


func _on_sync_request() -> void:
	if _logic != null:
		Net.send_sync(_logic.get_fen())


func _on_sync_received(fen: String) -> void:
	if _logic == null or fen.is_empty():
		return
	_logic.load_fen(fen)
	_game_over = false
	_rebuild_pieces()
	_update_status()


func _on_peer_left() -> void:
	if _game_over:
		return
	_game_over = true
	_deselect()
	_build_disconnect_overlay()


## Соперник оборвался, но может вернуться в течение 60 с (relay держит комнату).
func _on_peer_disconnected() -> void:
	if _game_over or _turn_label == null:
		return
	_turn_label.text = "Соперник переподключется…"


func _on_peer_rejoined() -> void:
	if _game_over:
		return
	_update_status()
	Net.request_sync()


func _on_reconnecting() -> void:
	if _game_over or _turn_label == null:
		return
	_turn_label.text = "Переподключение…"


func _on_rejoined(_color: String) -> void:
	if _game_over:
		return
	_update_status()


func _build_disconnect_overlay() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dim)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel_style())
	center.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	panel.add_child(vbox)
	var title := Label.new()
	title.text = "Соперник отключился"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	vbox.add_child(title)
	vbox.add_child(_pause_button("В главное меню", _to_menu))


# ---------------------------------------------------------------- конец партии

func _check_game_end() -> void:
	if _logic.last_result == Logic.RESULT_PLAYING:
		return
	_game_over = true
	_build_result(_logic.last_result)


func _build_result(result: int) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dim)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel_style())
	center.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	panel.add_child(vbox)
	var title := Label.new()
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 30)
	var sub := Label.new()
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 18)
	if result == Logic.RESULT_CHECKMATE:
		title.text = "Мат!"
		sub.text = "Победили белые" if Logic.opposite(_logic.side_to_move) == Logic.WHITE else "Победили чёрные"
	else:
		title.text = "Пат"
		sub.text = "Ничья"
	vbox.add_child(title)
	vbox.add_child(sub)
	vbox.add_child(_pause_button("Начать заново", _restart))
	vbox.add_child(_pause_button("В главное меню", _to_menu))


# ---------------------------------------------------------------- превращение пешки

func _open_promotion(moves: Array) -> void:
	_promotion_layer = CanvasLayer.new()
	_promotion_layer.layer = 25
	add_child(_promotion_layer)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(_on_promotion_dim)
	_promotion_layer.add_child(dim)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_promotion_layer.add_child(center)
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_theme_stylebox_override("panel", _panel_style())
	center.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)
	var title := Label.new()
	title.text = "Превращение пешки"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	vbox.add_child(title)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	vbox.add_child(row)
	for m in moves:
		var ptype: String = m["promotion"]
		var b := _pause_button(PROMOTION_NAMES.get(ptype, ptype), _choose_promotion.bind(m))
		b.custom_minimum_size = Vector2(120, 46)
		row.add_child(b)


func _on_promotion_dim(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_cancel_promotion()


func _cancel_promotion() -> void:
	if _promotion_layer != null:
		_promotion_layer.queue_free()
		_promotion_layer = null


func _choose_promotion(move: Dictionary) -> void:
	_cancel_promotion()
	_do_move(move)


# ---------------------------------------------------------------- неподдерживаемые режимы

