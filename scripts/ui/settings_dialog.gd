class_name SettingsDialog
extends CanvasLayer
## Volumes, display, accessibility, rules, and key rebinding. Changes apply and save at once.

signal closed

var _rebinding := ""
var _key_buttons: Dictionary = {}
var _note: Label


func _ready() -> void:
	layer = 27
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	var col := UIKit.panel(self, Vector2(560, 420))
	UIKit.title(col, "Settings")
	var tabs := TabContainer.new()
	tabs.custom_minimum_size.y = 300
	col.add_child(tabs)

	var gen := VBoxContainer.new()
	gen.name = "General"
	tabs.add_child(gen)
	for pair in [["master", "Master volume"], ["music", "Music"], ["sfx", "Sound effects"], ["ui", "Interface sounds"]]:
		_slider(gen, pair[0], pair[1])
	_check(gen, "fullscreen", "Fullscreen")
	var ts := HBoxContainer.new()
	gen.add_child(ts)
	_row_label(UIKit.label(ts, "Text speed"))
	var ob := OptionButton.new()
	for t in [["Instant", 0.0], ["Fast", 120.0], ["Normal", 60.0], ["Slow", 30.0]]:
		ob.add_item(t[0])
		ob.set_item_metadata(ob.item_count - 1, t[1])
		if float(Settings.get_value("text_speed")) == t[1]:
			ob.select(ob.item_count - 1)
	ob.item_selected.connect(func(i): Settings.set_value("text_speed", ob.get_item_metadata(i)))
	ts.add_child(ob)

	var acc := VBoxContainer.new()
	acc.name = "Visuals & rules"
	tabs.add_child(acc)
	_check(acc, "wobble", "PS1 vertex wobble (turn off if it causes motion sickness)")
	_check(acc, "dither", "Dither / color banding")
	var sh := HBoxContainer.new()
	acc.add_child(sh)
	_row_label(UIKit.label(sh, "Shove rule"))
	var so := OptionButton.new()
	so.add_item("BG3 (bonus action, STR distance)")
	so.add_item("5e (costs the action, 1.5 m)")
	so.select(0 if Settings.get_value("shove_mode") == "bg3" else 1)
	so.item_selected.connect(func(i): Settings.set_value("shove_mode", "bg3" if i == 0 else "5e"))
	sh.add_child(so)

	var keys := ScrollContainer.new()
	keys.name = "Controls"
	tabs.add_child(keys)
	var kcol := VBoxContainer.new()
	keys.add_child(kcol)
	for action in Controls.REBINDABLE:
		var row := HBoxContainer.new()
		kcol.add_child(row)
		var l := UIKit.label(row, action.capitalize())
		_row_label(l)
		var b := UIKit.button(row, Controls.key_name(action), _start_rebind.bind(action), 120)
		_key_buttons[action] = b
	UIKit.label(kcol, "Gamepad: stick = cursor, A select, B cancel, X sneak, Y end turn, shoulders rotate, D-pad abilities, right stick click ability wheel, Start menu.", 11)

	_note = UIKit.label(col, "", 11)
	UIKit.button(col, "Done", func(): visible = false; closed.emit())


func open() -> void:
	visible = true


func _row_label(l: Label) -> void:
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	l.custom_minimum_size.x = 170


func _slider(parent: Control, key: String, text: String) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var l := UIKit.label(row, text)
	_row_label(l)
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = float(Settings.get_value(key))
	s.custom_minimum_size.x = 220
	s.value_changed.connect(func(v): Settings.set_value(key, v))
	row.add_child(s)


func _check(parent: Control, key: String, text: String) -> void:
	var c := CheckBox.new()
	c.text = text
	c.add_theme_font_size_override("font_size", 12)
	c.button_pressed = bool(Settings.get_value(key))
	c.toggled.connect(func(on): Settings.set_value(key, on))
	parent.add_child(c)


func _start_rebind(action: String) -> void:
	_rebinding = action
	_note.text = "Press a key for %s (Esc cancels)..." % action.capitalize()


func _input(event: InputEvent) -> void:
	if not visible or _rebinding == "" or not (event is InputEventKey and event.pressed):
		return
	get_viewport().set_input_as_handled()
	if event.physical_keycode != KEY_ESCAPE:
		Controls.rebind(_rebinding, event.physical_keycode)
		Settings.set_value("keys", Controls.bindings())
		_key_buttons[_rebinding].text = Controls.key_name(_rebinding)
	_note.text = ""
	_rebinding = ""


func _unhandled_input(event: InputEvent) -> void:
	if visible and _rebinding == "" and (event.is_action_pressed("menu") or event.is_action_pressed("cancel")):
		visible = false
		closed.emit()
		get_viewport().set_input_as_handled()
