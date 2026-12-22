extends Control

const ACCENT := Color(0.913, 0.271, 0.376)
const ACCENT_DARK := Color(0.70, 0.19, 0.28)

@onready var _wip_panel: PanelContainer = $WipPanel
@onready var _wip_label: Label = $WipPanel/PanelVBox/WipLabel

var _lobby: Control
var _lobby_status: Label
var _lobby_code: LineEdit
var _lobby_server: LineEdit
var _connect_timer: SceneTreeTimer


func _ready() -> void:
	_apply_fonts()
	_connect_buttons()
	_wip_panel.visible = false
	_build_lobby()
	Net.peer_joined.connect(_on_peer_joined)
	Net.room_joined.connect(_on_room_joined)
	Net.room_created.connect(_on_room_created)
	Net.relay_error.connect(_on_relay_error)
	Net.peer_left.connect(_on_lobby_peer_left)
	Net.relay_disconnected.connect(_on_lobby_relay_disconnected)


func _apply_fonts() -> void:
	var black := _load_font("res://assets/fonts/NotoSans-Black.ttf")
	var bold := _load_font("res://assets/fonts/NotoSans-Bold.ttf")
	var title := $UI/Title as Label
	if black != null:
		title.add_theme_font_override("font", black)
	title.add_theme_font_size_override("font_size", 48)
	title.add_theme_color_override("font_color", Color.WHITE)
	title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	title.add_theme_constant_override("shadow_offset_x", 3)
	title.add_theme_constant_override("shadow_offset_y", 3)
	for btn_name: String in ["BotButton", "LocalButton", "OnlineButton", "BackButton"]:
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


func _connect_buttons() -> void:
	$UI/BotButton.pressed.connect(_on_bot_pressed)
	$UI/LocalButton.pressed.connect(_on_local_pressed)
	$UI/OnlineButton.pressed.connect(_on_online_pressed)
	$UI/BackButton.pressed.connect(_on_back_pressed)
	$WipPanel/PanelVBox/CloseButton.pressed.connect(_on_wip_close)


func _style_panel() -> void:
	_wip_panel.add_theme_stylebox_override("panel", _panel_stylebox())


func _panel_stylebox() -> StyleBoxFlat:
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
	return sb


func _flat(color: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 28.0
	sb.content_margin_right = 28.0
	sb.content_margin_top = 12.0
	sb.content_margin_bottom = 12.0
	return sb


func _on_bot_pressed() -> void:
	GameState.mode = "bot"
	get_tree().change_scene_to_file("res://scenes/difficulty_menu.tscn")


func _on_local_pressed() -> void:
	GameState.mode = "local"
	get_tree().change_scene_to_file(GameState.main_scene_path())


func _on_online_pressed() -> void:
	_lobby_status.text = "Создайте комнату или подключитесь по коду."
	_lobby_code.text = ""
	_lobby.visible = true


func _on_back_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/menu.tscn")


func _show_wip(text: String) -> void:
	_wip_label.text = text
	_wip_panel.visible = true


func _on_wip_close() -> void:
	_wip_panel.visible = false


# ---------------------------------------------------------------- онлайн-лобби

func _build_lobby() -> void:
	_lobby = Control.new()
	_lobby.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_lobby.mouse_filter = Control.MOUSE_FILTER_STOP
	_lobby.visible = false
	add_child(_lobby)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_lobby.add_child(center)

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_theme_stylebox_override("panel", _panel_stylebox())
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Онлайн-игра"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 30)
	vbox.add_child(title)

	var server_row := HBoxContainer.new()
	server_row.add_theme_constant_override("separation", 8)
	vbox.add_child(server_row)
	var server_label := Label.new()
	server_label.text = "Сервер:"
	server_label.add_theme_font_size_override("font_size", 16)
	server_row.add_child(server_label)
	_lobby_server = LineEdit.new()
	_lobby_server.placeholder_text = "wss://… (пусто = локальный)"
	_lobby_server.custom_minimum_size = Vector2(320, 0)
	_lobby_server.add_theme_font_size_override("font_size", 16)
	server_row.add_child(_lobby_server)

	_lobby_status = Label.new()
	_lobby_status.text = "Создайте комнату или подключитесь по коду."
	_lobby_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lobby_status.add_theme_font_size_override("font_size", 16)
	_lobby_status.add_theme_color_override("font_color", Color(0.85, 0.86, 0.92))
	vbox.add_child(_lobby_status)

	var code_row := HBoxContainer.new()
	code_row.add_theme_constant_override("separation", 8)
	vbox.add_child(code_row)
	var code_label := Label.new()
	code_label.text = "Код комнаты:"
	code_label.add_theme_font_size_override("font_size", 16)
	code_row.add_child(code_label)
	_lobby_code = LineEdit.new()
	_lobby_code.placeholder_text = "ABC123"
	_lobby_code.custom_minimum_size = Vector2(160, 0)
	_lobby_code.add_theme_font_size_override("font_size", 16)
	code_row.add_child(_lobby_code)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 10)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(btn_row)
	var create_btn := Button.new()
	create_btn.text = "Создать комнату"
	create_btn.custom_minimum_size = Vector2(180, 44)
	create_btn.add_theme_font_size_override("font_size", 16)
	create_btn.pressed.connect(_on_create_pressed)
	btn_row.add_child(create_btn)
	var join_btn := Button.new()
	join_btn.text = "Подключиться"
	join_btn.custom_minimum_size = Vector2(160, 44)
	join_btn.add_theme_font_size_override("font_size", 16)
	join_btn.pressed.connect(_on_join_pressed)
	btn_row.add_child(join_btn)

	var back_btn := Button.new()
	back_btn.text = "Назад"
	back_btn.custom_minimum_size = Vector2(160, 40)
	back_btn.add_theme_font_size_override("font_size", 16)
	back_btn.pressed.connect(_on_lobby_back)
	vbox.add_child(back_btn)


func _on_lobby_back() -> void:
	Net.close()
	_lobby.visible = false


func _on_create_pressed() -> void:
	_lobby_status.text = "Подключение к серверу…"
	_connect_timer = get_tree().create_timer(15.0)
	_connect_timer.timeout.connect(_on_connect_timeout)
	Net.connect_to_relay(_lobby_server.text.strip_edges())
	Net.create_room()


func _on_join_pressed() -> void:
	var code := _lobby_code.text.strip_edges().to_upper()
	if code.is_empty():
		_lobby_status.text = "Введите код комнаты."
		return
	_lobby_status.text = "Подключение к серверу…"
	_connect_timer = get_tree().create_timer(15.0)
	_connect_timer.timeout.connect(_on_connect_timeout)
	Net.connect_to_relay(_lobby_server.text.strip_edges())
	Net.join_room(code)


func _on_connect_timeout() -> void:
	if _lobby.visible and not Net.connected():
		_lobby_status.text = "Не удалось подключиться к серверу."


func _on_room_created(code: String) -> void:
	_lobby_status.text = "Код комнаты: " + code + "\nОжидание соперника…"


func _on_peer_joined() -> void:
	_start_online("white")


func _on_room_joined(_code: String) -> void:
	_start_online("black")


func _on_relay_error(msg: String) -> void:
	_lobby_status.text = "Ошибка: " + msg


func _on_lobby_peer_left() -> void:
	if _lobby.visible:
		_lobby_status.text = "Соперник отключился."
		Net.close()


func _on_lobby_relay_disconnected() -> void:
	if _lobby.visible:
		_lobby_status.text = "Соединение с сервером потеряно."
		Net.close()


func _start_online(color: String) -> void:
	GameState.mode = "online"
	GameState.my_color = color
	_lobby.visible = false
	get_tree().change_scene_to_file(GameState.main_scene_path())