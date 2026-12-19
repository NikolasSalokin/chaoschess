extends Control

@onready var _settings_panel: PanelContainer = $SettingsPanel


func _ready() -> void:
	$Center/VBox/StartButton.pressed.connect(_on_start_pressed)
	$Center/VBox/SettingsButton.pressed.connect(_on_settings_pressed)
	$Center/VBox/ExitButton.pressed.connect(_on_exit_pressed)
	$SettingsPanel/PanelVBox/CloseButton.pressed.connect(_on_settings_close)
	_settings_panel.visible = false


func _on_start_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/main.tscn")


func _on_settings_pressed() -> void:
	_settings_panel.visible = true


func _on_settings_close() -> void:
	_settings_panel.visible = false


func _on_exit_pressed() -> void:
	get_tree().quit()