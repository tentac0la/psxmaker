class_name AbilityRadial
extends Control
## The "radial" ability menu (system setting ability_menu: "radial"): a large translucent wheel over the
## whole screen, one slice per ability with its icon (or a coloured disc with its initials). The hovered slice's
## name, cost, description (or why it can't be used) show in the middle.
## Opens with the ability_menu action (R / right stick click) or the button left behind in the corner.
## Mouse: hover + click. Keys: arrows step, 1-9 pick, Enter confirms, Esc / RMB / R close.
## Gamepad: stick aims, A confirms, B closes. Touch: tap a slice; tap outside closes.

signal picked(ability_id: String)

const R_OUT := 200.0
const R_IN := 78.0
const GAP := 0.025
const MAX_SLICES := 12

var entries: Array = []   # [{id, name, desc, cost, usable, reason, tag, bonus, hotkey, icon, group}]
var selected := ""
var _hover := -1
var _font: Font
var _open_btn: Button


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	var th := ThemeDB.get_project_theme()
	_font = th.default_font if th and th.default_font else ThemeDB.fallback_font   # the menu theme font, like every other menu


## The small button that stays in the corner while the wheel is closed (mouse and touch open it here).
func make_open_button(parent: Control) -> Button:
	_open_btn = Button.new()
	_open_btn.text = "Abilities [%s]" % Controls.key_name("ability_menu")
	_open_btn.focus_mode = Control.FOCUS_NONE
	_open_btn.add_theme_font_size_override("font_size", 11)
	_open_btn.position = Vector2(6, 480 - 30)
	_open_btn.size = Vector2(110, 24)
	_open_btn.pressed.connect(open)
	parent.add_child(_open_btn)
	return _open_btn


func set_entries(new_entries: Array, sel: String) -> void:
	entries = new_entries.slice(0, MAX_SLICES)
	selected = sel
	if _open_btn:
		_open_btn.visible = not entries.is_empty() and not visible
		var nm := ""
		for e in entries:
			if e["id"] == sel:
				nm = str(e["name"])
		_open_btn.text = ("%s [%s]" % [nm, Controls.key_name("ability_menu")]) if nm != "" else "Abilities [%s]" % Controls.key_name("ability_menu")
	if visible:
		queue_redraw()


func open() -> void:
	if entries.is_empty():
		return
	visible = true
	_hover = -1
	for i in entries.size():
		if entries[i]["id"] == selected:
			_hover = i
	if _open_btn:
		_open_btn.visible = false
	Audio.sfx("ui_open")
	queue_redraw()


func close() -> void:
	if not visible:
		return
	visible = false
	if _open_btn:
		_open_btn.visible = not entries.is_empty()
	Audio.sfx("ui_close")


func is_open() -> bool:
	return visible


func center() -> Vector2:
	return size / 2.0


func slot_at(p: Vector2) -> int:
	var d := p - center()
	var n := entries.size()
	if n == 0 or d.length() < R_IN or d.length() > R_OUT + 30.0:
		return -1
	var a := fposmod(d.angle() + PI / 2.0 + PI / n, TAU)
	return int(a / (TAU / n)) % n


func _confirm(i: int) -> void:
	if i < 0 or i >= entries.size():
		return
	if not entries[i]["usable"]:
		_hover = i
		queue_redraw()
		Audio.sfx("miss")
		return
	close()
	picked.emit(str(entries[i]["id"]))


func _set_hover(i: int) -> void:
	if i != _hover:
		_hover = i
		if i >= 0:
			Audio.sfx("ui_move")
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_set_hover(slot_at(event.position))
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			var s := slot_at(event.position)
			if s < 0:
				close()   # a tap outside the wheel
			else:
				_confirm(s)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			close()
		accept_event()
	elif event is InputEventScreenTouch and event.pressed:
		var s := slot_at(event.position)
		if s < 0:
			close()
		else:
			_confirm(s)
		accept_event()


## Keys and gamepad while open (before the game's own input).
func _input(event: InputEvent) -> void:
	if not visible:
		return
	var n := entries.size()
	var handled := true
	if event is InputEventJoypadMotion and (event.axis == JOY_AXIS_LEFT_X or event.axis == JOY_AXIS_LEFT_Y):
		var v := Vector2(Input.get_joy_axis(event.device, JOY_AXIS_LEFT_X), Input.get_joy_axis(event.device, JOY_AXIS_LEFT_Y))
		if v.length() > 0.5 and n > 0:
			var a := fposmod(v.angle() + PI / 2.0 + PI / n, TAU)
			_set_hover(int(a / (TAU / n)) % n)
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode >= KEY_1 and event.physical_keycode <= KEY_9:
		_confirm(event.physical_keycode - KEY_1)
	elif event is InputEventKey and event.pressed and event.physical_keycode in [KEY_RIGHT, KEY_DOWN]:
		_set_hover(wrapi(_hover + 1, 0, max(n, 1)))
	elif event is InputEventKey and event.pressed and event.physical_keycode in [KEY_LEFT, KEY_UP]:
		_set_hover(wrapi(_hover - 1, 0, max(n, 1)))
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode in [KEY_ENTER, KEY_KP_ENTER]:
		_confirm(_hover)
	elif event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_A:
		_confirm(_hover)
	elif event.is_action_pressed("ability_menu") or event.is_action_pressed("menu") \
			or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B):
		close()
	elif event is InputEventKey or event is InputEventJoypadButton:
		handled = event.is_pressed()   # swallow other presses while the wheel is up
	else:
		handled = false
	if handled:
		get_viewport().set_input_as_handled()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.45))
	var c := center()
	var n := entries.size()
	if n == 0:
		return
	var step := TAU / n
	draw_circle(c, R_OUT + 6.0, Color(0.02, 0.02, 0.05, 0.55))
	for i in n:
		var e: Dictionary = entries[i]
		var a0 := -PI / 2.0 - step / 2.0 + i * step + GAP
		var a1 := a0 + step - 2.0 * GAP
		var ok: bool = e["usable"]
		var sel: bool = e["id"] == selected
		var fill := Color(0.09, 0.09, 0.14, 0.72)
		if i == _hover:
			fill = Color(0.72, 0.57, 0.16, 0.85) if ok else Color(0.4, 0.2, 0.2, 0.8)
		elif sel:
			fill = Color(0.45, 0.36, 0.12, 0.8)
		if not ok and i != _hover:
			fill = Color(0.05, 0.05, 0.07, 0.6)
		var pts := PackedVector2Array()
		var segs := 16
		var r_out := R_OUT + (10.0 if i == _hover else 0.0)
		for k in segs + 1:
			var a := lerpf(a0, a1, float(k) / segs)
			pts.append(c + Vector2(cos(a), sin(a)) * r_out)
		for k in range(segs, -1, -1):
			var a := lerpf(a0, a1, float(k) / segs)
			pts.append(c + Vector2(cos(a), sin(a)) * R_IN)
		draw_colored_polygon(pts, fill)
		pts.append(pts[0])
		draw_polyline(pts, Color("#5a8ad8") if e["bonus"] else Color(1, 1, 1, 0.22), 1.5)
		var mid := (a0 + a1) / 2.0
		var dir := Vector2(cos(mid), sin(mid))
		var at := c + dir * ((R_IN + r_out) / 2.0)
		var alpha := 1.0 if ok else 0.35
		var ic: Texture2D = e["icon"]
		var isz := clampf(step * (R_IN + R_OUT) / 2.0 * 0.55, 22.0, 44.0)
		if ic:
			draw_texture_rect(ic, Rect2(at - Vector2(isz, isz) / 2.0, Vector2(isz, isz)), false, Color(1, 1, 1, alpha))
		else:
			draw_circle(at, isz / 2.0, disc_color(str(e["id"])) * Color(1, 1, 1, alpha))
			draw_arc(at, isz / 2.0, 0, TAU, 24, Color(1, 1, 1, 0.5 * alpha), 1.5)
			_text(at, AbilityFx.initials(str(e["name"])), 13, Color(1, 1, 1, alpha))
		if i < 9:
			_text(c + dir * (R_IN + 11.0), str(i + 1), 9, Color("#e8d27a") if ok else Color(1, 1, 1, 0.3))
		if str(e["tag"]) != "":
			_text(c + dir * (r_out - 12.0), str(e["tag"]), 9, Color("#9fe8ff") if ok else Color(1, 1, 1, 0.3))
	draw_circle(c, R_IN - 3.0, Color(0.03, 0.03, 0.06, 0.88))
	var show := _hover if _hover >= 0 else entries.map(func(x): return x["id"]).find(selected)
	if show >= 0:
		var e: Dictionary = entries[show]
		_text(c + Vector2(0, -38), str(e["name"]), 13, Color("#ffd24a"))
		_text(c + Vector2(0, -22), str(e["cost"]), 10, Color("#9fe8ff"))
		var body := str(e["desc"]) if e["usable"] else "Can't: " + str(e["reason"])
		_para(c + Vector2(-R_IN + 12.0, -10.0), body, 9, (R_IN - 12.0) * 2.0, 5, Color(1, 1, 1, 0.9) if e["usable"] else Color("#ff9a8a"))
	else:
		_text(c, "Pick an ability", 11, Color(1, 1, 1, 0.7))


## A steady colour per ability for the initials disc.
static func disc_color(id: String) -> Color:
	return Color.from_hsv(float(hash(id) % 360) / 360.0, 0.5, 0.62)


func _text(at: Vector2, s: String, sz: int, col: Color) -> void:
	var w := _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
	draw_string_outline(_font, at + Vector2(-w / 2.0, sz / 2.5), s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, 3, Color(0, 0, 0, 0.9))
	draw_string(_font, at + Vector2(-w / 2.0, sz / 2.5), s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, col)


func _para(at: Vector2, s: String, sz: int, width: float, max_lines: int, col: Color) -> void:
	draw_multiline_string(_font, at + Vector2(0, sz), s, HORIZONTAL_ALIGNMENT_CENTER, width, sz, max_lines, col)
