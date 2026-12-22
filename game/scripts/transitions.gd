extends Node
## Переход между сценами: дождь шахматных фигур закрывает экран,
## сцена меняется под вуалью, затем фигуры тают и новая сцена проявляется.

const PIECE_COUNT := 52
const COVER_TIME := 0.4
const REVEAL_TIME := 0.55
const HOLD_FRAMES := 5
const VEIL_COLOR := Color(0.035, 0.045, 0.08)
const SYMBOLS := ["♔", "♕", "♖", "♗", "♘", "♙", "♚", "♛", "♜", "♝", "♞", "♟"]
const WHITE := Color(0.92, 0.92, 0.95)
const ACCENT := Color(0.913, 0.271, 0.376)
const FONT_PATH := "res://assets/fonts/NotoSansSymbols2-Regular.ttf"

var _layer: CanvasLayer
var _veil: ColorRect
var _pieces: Node2D
var _pool: Array[Label] = []
var _rng := RandomNumberGenerator.new()
var _busy := false


func _ready() -> void:
	_rng.randomize()
	_build_overlay()
	_build_pool()


func _build_overlay() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 100
	add_child(_layer)

	_veil = ColorRect.new()
	_veil.color = Color(VEIL_COLOR, 0.0)
	_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	_layer.add_child(_veil)

	_pieces = Node2D.new()
	_layer.add_child(_pieces)


## Пул фигур создаётся один раз; при переходе только переставляются и анимируются.
func _build_pool() -> void:
	var font: Font = load(FONT_PATH)
	for i in PIECE_COUNT:
		var label := Label.new()
		label.text = SYMBOLS[_rng.randi_range(0, SYMBOLS.size() - 1)]
		label.add_theme_font_override("font", font)
		label.add_theme_font_size_override("font_size", 110)
		var tint := WHITE if _rng.randf() < 0.72 else ACCENT
		label.add_theme_color_override("font_color", Color(tint, _rng.randf_range(0.6, 0.95)))
		label.scale = Vector2.ONE * _rng.randf_range(0.5, 1.7)
		label.visible = false
		_pieces.add_child(label)
		_pool.append(label)


## Перезапуск текущей сцены с тем же переходом.
func reload_scene() -> void:
	goto_scene(get_tree().current_scene.scene_file_path)


## Плавный переход на сцену path.
func goto_scene(path: String) -> void:
	if _busy:
		return
	_busy = true

	_spawn_pieces()
	var cover := create_tween()
	cover.tween_property(_veil, "color:a", 1.0, COVER_TIME)
	await cover.finished

	get_tree().change_scene_to_file(path)
	for i in HOLD_FRAMES:
		await get_tree().process_frame

	var reveal := create_tween()
	reveal.tween_property(_veil, "color:a", 0.0, REVEAL_TIME)
	var fade := create_tween()
	fade.tween_property(_pieces, "modulate:a", 0.0, REVEAL_TIME)
	await reveal.finished
	_hide_pieces()

	_busy = false


func _spawn_pieces() -> void:
	_pieces.modulate.a = 1.0
	var vp := get_viewport().get_visible_rect().size
	for label in _pool:
		var size := 110.0 * label.scale.x
		label.visible = true
		label.position = Vector2(
			_rng.randf_range(-size, vp.x + size),
			_rng.randf_range(-vp.y, -size * 2.0)
		)
		var fall := _rng.randf_range(0.7, 1.4)
		var tw := create_tween()
		tw.tween_interval(_rng.randf_range(0.0, 0.4))
		tw.tween_property(label, "position:y", vp.y + size * 2.0, fall) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		tw.parallel().tween_property(label, "rotation_degrees", \
			_rng.randf_range(-30.0, 30.0), fall)


func _hide_pieces() -> void:
	for label in _pool:
		label.visible = false
	_pieces.modulate.a = 1.0