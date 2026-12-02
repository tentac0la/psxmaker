class_name GameOverScreen
extends CanvasLayer
## Shown when the whole party is down. Deliberately plain so it's easy to restyle:
## change the constants below, or replace _build() with your own scene
## (keep the three actions: load, restart, quit).

const TITLE := "GAME OVER"
const SUBTITLE := "The party has fallen."
const TITLE_COLOR := Color("#c83a3a")
const BACKDROP := Color(0, 0, 0, 0.85)
const FADE_SECONDS := 1.2

var main
var _root: Control
var _load_btn: Button


func _ready() -> void:
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_build()


func show_screen() -> void:
	visible = true
	get_tree().paused = true
	_load_btn.disabled = not GameState.has_save()
	_root.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(_root, "modulate:a", 1.0, FADE_SECONDS)


func hide_screen() -> void:
	visible = false
	get_tree().paused = false


func _build() -> void:
	_root = ColorRect.new()
	(_root as ColorRect).color = BACKDROP
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	center.add_child(col)

	var t := Label.new()
	t.text = TITLE
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_size_override("font_size", 40)
	t.add_theme_color_override("font_color", TITLE_COLOR)
	col.add_child(t)
	var st := Label.new()
	st.text = SUBTITLE
	st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	st.modulate = Color(1, 1, 1, 0.75)
	col.add_child(st)
	col.add_child(Control.new())

	_load_btn = _button(col, "Load last save", func():
		hide_screen()
		main.load_saved_game(""))
	_button(col, "Restart", func():
		hide_screen()
		GameState.reset()
		get_tree().change_scene_to_file("res://scenes/title.tscn"))
	_button(col, "Quit", func(): get_tree().quit())


func _button(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(220, 0)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b
