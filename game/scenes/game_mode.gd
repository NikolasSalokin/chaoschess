extends Control

const ACCENT := Color(0.913, 0.271, 0.376)
const ACCENT_DARK := Color(0.70, 0.19, 0.28)

@onready var _wip_panel: PanelContainer = $WipPanel
@onready var _wip_label: Label = $WipPanel/PanelVBox/WipLabel

var _lobby: Control
var _lobby_status: Label
var _lobby_code: LineEdit
var _lobby_server: LineEdit
var _lobby_server_row: Control
var _lobby_room_box: VBoxContainer
var _lobby_code_big: Label
var _lobby_quick_btn: Button
var _lobby_create_btn: Button
var _lobby_join_btn: Button
var _lobby_color: OptionButton
var _lobby_details_btn: Button
var _connect_timer: SceneTreeTimer
var _quick_searching := false
var _host_color := "white"


func _ready() -> void:
	_apply_fonts()
	_connect_buttons()
	_wip_panel.visible = false
	_build_lobby()
	Net.peer_joined.connect(_on_peer_joined)
	Net.room_joined.connect(_on_room_joined)
	Net.room_created.connect(_on_room_created)
	Net.match_queued.connect(_on_match_queued)
	Net.match_found.connect(_on_match_found)
	Net.relay_error.connect(_on_relay_error)
	Net.peer_left.connect(_on_lobby_peer_left)
	Net.peer_disconnected.connect(_on_lobby_peer_disconnected)
	Net.peer_rejoined.connect(_on_lobby_peer_rejoined)
	Net.reconnecting.connect(_on_lobby_reconnecting)
	Net.rejoined.connect(_on_lobby_rejoined)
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


func _style_lobby_button(btn: Button, font_size: int = 16) -> void:
	var bold := _load_font("res://assets/fonts/NotoSans-Bold.ttf")
	if bold != null:
		btn.add_theme_font_override("font", bold)
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_color_override("font_color", Color(0.94, 0.94, 0.96))
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_stylebox_override("normal", _flat(Color(0.145, 0.150, 0.285)))
	btn.add_theme_stylebox_override("hover", _flat(ACCENT))
	btn.add_theme_stylebox_override("pressed", _flat(ACCENT_DARK))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


func _on_bot_pressed() -> void:
	GameState.mode = "bot"
	get_tree().change_scene_to_file("res://scenes/difficulty_menu.tscn")


func _on_local_pressed() -> void:
	GameState.mode = "local"
	get_tree().change_scene_to_file(GameState.main_scene_path())


func _on_online_pressed() -> void:
	if GameState.variant == "3d":
		_show_wip("Онлайн в 3D пока недоступен —\nдоступны обычные шахматы.")
		return
	_reset_lobby()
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
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Онлайн-игра"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 30)
	vbox.add_child(title)

	_lobby_status = Label.new()
	_lobby_status.text = "Найди соперника или сыграй по коду комнаты."
	_lobby_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lobby_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lobby_status.custom_minimum_size = Vector2(380, 0)
	_lobby_status.add_theme_font_size_override("font_size", 16)
	_lobby_status.add_theme_color_override("font_color", Color(0.85, 0.86, 0.92))
	vbox.add_child(_lobby_status)

	# Быстрый подбор соперника.
	_lobby_quick_btn = Button.new()
	_lobby_quick_btn.text = "Найти соперника"
	_lobby_quick_btn.custom_minimum_size = Vector2(380, 50)
	_lobby_quick_btn.pressed.connect(_on_quick_pressed)
	_style_lobby_button(_lobby_quick_btn, 19)
	vbox.add_child(_lobby_quick_btn)

	var sep := Label.new()
	sep.text = "— или по коду комнаты —"
	sep.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sep.add_theme_font_size_override("font_size", 14)
	sep.add_theme_color_override("font_color", Color(0.62, 0.64, 0.73))
	vbox.add_child(sep)

	# Выбор цвета при создании комнаты.
	var color_row := HBoxContainer.new()
	color_row.alignment = BoxContainer.ALIGNMENT_CENTER
	color_row.add_theme_constant_override("separation", 10)
	vbox.add_child(color_row)
	var color_label := Label.new()
	color_label.text = "Ваш цвет:"
	color_label.add_theme_font_size_override("font_size", 16)
	color_row.add_child(color_label)
	_lobby_color = OptionButton.new()
	_lobby_color.add_item("Белые")
	_lobby_color.add_item("Чёрные")
	_lobby_color.add_item("Случайно")
	_lobby_color.selected = 0
	_lobby_color.custom_minimum_size = Vector2(150, 36)
	_lobby_color.add_theme_font_size_override("font_size", 16)
	color_row.add_child(_lobby_color)

	# Присоединение по коду.
	var join_row := HBoxContainer.new()
	join_row.alignment = BoxContainer.ALIGNMENT_CENTER
	join_row.add_theme_constant_override("separation", 8)
	vbox.add_child(join_row)
	_lobby_code = LineEdit.new()
	_lobby_code.placeholder_text = "Код комнаты"
	_lobby_code.custom_minimum_size = Vector2(200, 40)
	_lobby_code.max_length = 8
	_lobby_code.add_theme_font_size_override("font_size", 18)
	_lobby_code.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lobby_code.text_changed.connect(_on_code_text_changed)
	_lobby_code.text_submitted.connect(_on_code_submitted)
	join_row.add_child(_lobby_code)
	_lobby_join_btn = Button.new()
	_lobby_join_btn.text = "Присоединиться"
	_lobby_join_btn.custom_minimum_size = Vector2(170, 40)
	_lobby_join_btn.pressed.connect(_on_join_pressed)
	_style_lobby_button(_lobby_join_btn, 16)
	join_row.add_child(_lobby_join_btn)

	_lobby_create_btn = Button.new()
	_lobby_create_btn.text = "Создать комнату"
	_lobby_create_btn.custom_minimum_size = Vector2(380, 44)
	_lobby_create_btn.pressed.connect(_on_create_pressed)
	_style_lobby_button(_lobby_create_btn, 16)
	vbox.add_child(_lobby_create_btn)

	# Код созданной комнаты + копирование.
	_lobby_room_box = VBoxContainer.new()
	_lobby_room_box.add_theme_constant_override("separation", 8)
	_lobby_room_box.visible = false
	vbox.add_child(_lobby_room_box)
	_lobby_code_big = Label.new()
	_lobby_code_big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lobby_code_big.add_theme_font_size_override("font_size", 38)
	var black := _load_font("res://assets/fonts/NotoSans-Black.ttf")
	if black != null:
		_lobby_code_big.add_theme_font_override("font", black)
	_lobby_code_big.add_theme_color_override("font_color", Color.WHITE)
	_lobby_room_box.add_child(_lobby_code_big)
	var copy_row := HBoxContainer.new()
	copy_row.alignment = BoxContainer.ALIGNMENT_CENTER
	copy_row.add_theme_constant_override("separation", 8)
	_lobby_room_box.add_child(copy_row)
	var copy_code_btn := Button.new()
	copy_code_btn.text = "Копировать код"
	copy_code_btn.custom_minimum_size = Vector2(175, 36)
	copy_code_btn.pressed.connect(_on_copy_code)
	_style_lobby_button(copy_code_btn, 14)
	copy_row.add_child(copy_code_btn)
	var copy_invite_btn := Button.new()
	copy_invite_btn.text = "Копировать приглашение"
	copy_invite_btn.custom_minimum_size = Vector2(225, 36)
	copy_invite_btn.pressed.connect(_on_copy_invite)
	_style_lobby_button(copy_invite_btn, 14)
	copy_row.add_child(copy_invite_btn)

	# Дополнительно: адрес сервера (по умолчанию скрыт).
	_lobby_details_btn = Button.new()
	_lobby_details_btn.text = "Дополнительно ▾"
	_lobby_details_btn.flat = true
	_lobby_details_btn.custom_minimum_size = Vector2(380, 30)
	_lobby_details_btn.add_theme_font_size_override("font_size", 14)
	_lobby_details_btn.add_theme_color_override("font_color", Color(0.62, 0.64, 0.73))
	_lobby_details_btn.pressed.connect(_on_details_pressed)
	vbox.add_child(_lobby_details_btn)

	_lobby_server_row = HBoxContainer.new()
	_lobby_server_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_lobby_server_row.add_theme_constant_override("separation", 8)
	_lobby_server_row.visible = false
	vbox.add_child(_lobby_server_row)
	var server_label := Label.new()
	server_label.text = "Сервер:"
	server_label.add_theme_font_size_override("font_size", 14)
	_lobby_server_row.add_child(server_label)
	_lobby_server = LineEdit.new()
	_lobby_server.placeholder_text = "wss://… (пусто = по умолчанию)"
	_lobby_server.custom_minimum_size = Vector2(300, 0)
	_lobby_server.add_theme_font_size_override("font_size", 14)
	_lobby_server_row.add_child(_lobby_server)

	var back_btn := Button.new()
	back_btn.text = "Назад"
	back_btn.custom_minimum_size = Vector2(160, 40)
	back_btn.pressed.connect(_on_lobby_back)
	_style_lobby_button(back_btn, 16)
	vbox.add_child(back_btn)


func _reset_lobby() -> void:
	_quick_searching = false
	_host_color = "white"
	_lobby_status.text = "Найди соперника или сыграй по коду комнаты."
	_lobby_quick_btn.text = "Найти соперника"
	_lobby_room_box.visible = false
	_lobby_code_big.text = ""
	_lobby_code.text = ""
	_lobby_code.editable = true
	_lobby_join_btn.disabled = false
	_lobby_create_btn.disabled = false
	_lobby_color.disabled = false


func _on_lobby_back() -> void:
	Net.close()
	_reset_lobby()
	_lobby.visible = false


func _on_details_pressed() -> void:
	_lobby_server_row.visible = not _lobby_server_row.visible
	_lobby_details_btn.text = "Дополнительно ▴" if _lobby_server_row.visible else "Дополнительно ▾"


func _start_connecting(status_text: String) -> void:
	_lobby_status.text = status_text
	_connect_timer = get_tree().create_timer(15.0)
	_connect_timer.timeout.connect(_on_connect_timeout)
	Net.connect_to_relay(_lobby_server.text.strip_edges())


func _on_quick_pressed() -> void:
	if _quick_searching:
		_quick_searching = false
		_lobby_quick_btn.text = "Найти соперника"
		Net.cancel_match()
		Net.close()
		_lobby_status.text = "Поиск отменён."
		return
	_quick_searching = true
	_lobby_quick_btn.text = "Отменить поиск"
	_start_connecting("Подключение к серверу…")
	Net.find_match()


func _selected_color() -> String:
	match _lobby_color.selected:
		1:
			return "black"
		2:
			return "random"
		_:
			return "white"


func _on_create_pressed() -> void:
	_start_connecting("Подключение к серверу…")
	Net.create_room(_selected_color())


func _on_join_pressed() -> void:
	var code := _lobby_code.text.strip_edges().to_upper()
	if code.is_empty():
		_lobby_status.text = "Введите код комнаты."
		return
	_start_connecting("Подключение к серверу…")
	Net.join_room(code)


func _on_code_text_changed(new_text: String) -> void:
	var upper := new_text.to_upper()
	if upper != new_text:
		_lobby_code.set_text(upper)
		_lobby_code.caret_column = upper.length()


func _on_code_submitted(_text: String) -> void:
	_on_join_pressed()


func _on_copy_code() -> void:
	if _lobby_code_big.text == "":
		return
	DisplayServer.clipboard_set(_lobby_code_big.text)
	_lobby_status.text = "Код скопирован в буфер обмена."


func _on_copy_invite() -> void:
	if _lobby_code_big.text == "":
		return
	var text := "Сыграем в ChaosChess? Код комнаты: " + _lobby_code_big.text
	var server := _lobby_server.text.strip_edges()
	if server != "":
		text += "\nСервер: " + server
	DisplayServer.clipboard_set(text)
	_lobby_status.text = "Приглашение скопировано в буфер обмена."


func _on_connect_timeout() -> void:
	if _lobby.visible and not Net.connected():
		_lobby_status.text = "Не удалось подключиться к серверу."
		if _quick_searching:
			_quick_searching = false
			_lobby_quick_btn.text = "Найти соперника"


func _on_room_created(code: String, color: String) -> void:
	_host_color = color if color != "" else "white"
	_lobby_code_big.text = code
	_lobby_room_box.visible = true
	_lobby_status.text = "Ожидание соперника…"
	_lobby_code.editable = false
	_lobby_join_btn.disabled = true
	_lobby_create_btn.disabled = true
	_lobby_color.disabled = true


func _on_match_queued() -> void:
	_lobby_status.text = "Ищем соперника…"


func _on_match_found(_code: String, color: String) -> void:
	_quick_searching = false
	_start_online(color)


func _on_peer_joined() -> void:
	_start_online(_host_color)


func _on_room_joined(_code: String, color: String) -> void:
	_start_online(color)


func _on_relay_error(msg: String) -> void:
	_lobby_status.text = "Ошибка: " + msg
	if _quick_searching:
		_quick_searching = false
		_lobby_quick_btn.text = "Найти соперника"


func _on_lobby_peer_left() -> void:
	if _lobby.visible:
		_lobby_status.text = "Соперник отключился."
		Net.close()
		_lobby_room_box.visible = false
		_lobby_code.editable = true
		_lobby_join_btn.disabled = false
		_lobby_create_btn.disabled = false
		_lobby_color.disabled = false


func _on_lobby_peer_disconnected() -> void:
	if _lobby.visible:
		_lobby_status.text = "Соперник переподключется… (ждём до 60 с)"


func _on_lobby_peer_rejoined() -> void:
	if _lobby.visible:
		_lobby_status.text = "Соперник вернулся."


func _on_lobby_reconnecting() -> void:
	if _lobby.visible:
		_lobby_status.text = "Переподключение…"


func _on_lobby_rejoined(_color: String) -> void:
	if _lobby.visible:
		_lobby_status.text = "Соединение восстановлено."


func _on_lobby_relay_disconnected() -> void:
	if _lobby.visible:
		_lobby_status.text = "Соединение с сервером потеряно."
		Net.close()
		if _quick_searching:
			_quick_searching = false
			_lobby_quick_btn.text = "Найти соперника"


func _start_online(color: String) -> void:
	GameState.mode = "online"
	GameState.my_color = color
	_lobby.visible = false
	get_tree().change_scene_to_file(GameState.main_scene_path())
