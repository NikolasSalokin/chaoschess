extends Control

const ACCENT := Color(0.913, 0.271, 0.376)
const ACCENT_DARK := Color(0.70, 0.19, 0.28)

@onready var _subtitle: Label = $UI/Subtitle


func _ready() -> void:
	_apply_fonts()
	_connect_buttons()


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
	_subtitle.add_theme_font_size_override("font_size", 16)
	for btn_name: String in ["ClassicButton", "ThreeDButton", "DlcButton", "BackButton"]:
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


func _load_font(path: String) -> FontFile:
	if ResourceLoader.exists(path):
		var res := load(path)
		if res is FontFile:
			return res
	push_warning("Font not found: " + path)
	return null


func _flat(color: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 28.0
	sb.content_margin_right = 28.0
	sb.content_margin_top = 12.0
	sb.content_margin_bottom = 12.0
	return sb


func _connect_buttons() -> void:
	$UI/ClassicButton.pressed.connect(_on_classic_pressed)
	$UI/ThreeDButton.pressed.connect(_on_threed_pressed)
	$UI/DlcButton.pressed.connect(_on_dlc_pressed)
	$UI/BackButton.pressed.connect(_on_back_pressed)


func _on_classic_pressed() -> void:
	GameState.variant = "classic"
	get_tree().change_scene_to_file("res://scenes/game_mode.tscn")


func _on_threed_pressed() -> void:
	GameState.variant = "3d"
	get_tree().change_scene_to_file("res://scenes/game_mode.tscn")


func _on_dlc_pressed() -> void:
	GameState.variant = "dlc"
	get_tree().change_scene_to_file("res://scenes/game_mode.tscn")


func _on_back_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/menu.tscn")