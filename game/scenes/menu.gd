extends Control

const ACCENT := Color(0.913, 0.271, 0.376)
const ACCENT_DARK := Color(0.70, 0.19, 0.28)
const PANEL := Color(0.145, 0.150, 0.285)

@onready var _settings_panel: PanelContainer = $SettingsPanel


func _ready() -> void:
	$Center/VBox/StartButton.pressed.connect(_on_start_pressed)
	$Center/VBox/SettingsButton.pressed.connect(_on_settings_pressed)
	$Center/VBox/ExitButton.pressed.connect(_on_exit_pressed)
	$SettingsPanel/PanelVBox/CloseButton.pressed.connect(_on_settings_close)
	_settings_panel.visible = false
	for btn: Button in [$Center/VBox/StartButton, $Center/VBox/SettingsButton, $Center/VBox/ExitButton]:
		_style_button(btn)
	_style_panel(_settings_panel)


func _on_start_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/main.tscn")


func _on_settings_pressed() -> void:
	_settings_panel.visible = true


func _on_settings_close() -> void:
	_settings_panel.visible = false


func _on_exit_pressed() -> void:
	get_tree().quit()


func _style_button(btn: Button) -> void:
	btn.add_theme_font_size_override("font_size", 20)
	btn.add_theme_color_override("font_color", Color(0.94, 0.94, 0.96))
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", Color.WHITE)
	btn.add_theme_stylebox_override("normal", _flat(PANEL))
	btn.add_theme_stylebox_override("hover", _flat(ACCENT))
	btn.add_theme_stylebox_override("pressed", _flat(ACCENT_DARK))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


func _style_panel(panel: PanelContainer) -> void:
	var sb := _flat(Color(0.105, 0.110, 0.215, 0.98))
	sb.set_corner_radius_all(12)
	sb.border_width_left = 2.0
	sb.border_width_top = 2.0
	sb.border_width_right = 2.0
	sb.border_width_bottom = 2.0
	sb.border_color = ACCENT
	sb.shadow_size = 10.0
	sb.shadow_color = Color(0, 0, 0, 0.55)
	panel.add_theme_stylebox_override("panel", sb)


func _flat(color: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 28.0
	sb.content_margin_right = 28.0
	sb.content_margin_top = 12.0
	sb.content_margin_bottom = 12.0
	return sb