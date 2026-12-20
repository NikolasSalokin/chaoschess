extends Control

const ACCENT := Color(0.913, 0.271, 0.376)
const ACCENT_DARK := Color(0.70, 0.19, 0.28)

@onready var _wip_panel: PanelContainer = $WipPanel
@onready var _wip_label: Label = $WipPanel/PanelVBox/WipLabel


func _ready() -> void:
	_apply_fonts()
	_connect_buttons()
	_wip_panel.visible = false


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
	_wip_panel.add_theme_stylebox_override("panel", sb)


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
	get_tree().change_scene_to_file("res://scenes/main.tscn")


func _on_local_pressed() -> void:
	GameState.mode = "local"
	get_tree().change_scene_to_file("res://scenes/main.tscn")


func _on_online_pressed() -> void:
	_show_wip("Онлайн в разработке")


func _on_back_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/menu.tscn")


func _show_wip(text: String) -> void:
	_wip_label.text = text
	_wip_panel.visible = true


func _on_wip_close() -> void:
	_wip_panel.visible = false