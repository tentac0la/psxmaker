class_name TouchBar
extends CanvasLayer
## On-screen buttons for touch devices, in the space outside the 640x480 game area, laid out like an
## N64 pad split in two: left hand has L, the yellow C cluster and Z; right hand has R, big blue A,
## green B and the red Start. Each button sends the same input action as its key (autoload/controls.gd).
## Shown when the device has a touchscreen, or with `-- --touch-ui` to test on desktop.

const BLUE := Color("#2d4fd8")
const GREEN := Color("#1f9a3a")
const YELLOW := Color("#f2c418")
const RED := Color("#d8282e")
const GRAY := Color("#8a8e9c")

# [label, action, shape ("round"/"pill"), colour, centre x, centre y, width, height]
# in a 1 x 2 design box: a side bar in landscape, each half of the area under the game in portrait.
const LEFT := [
	["L  Turn", "rotate_left", "pill", GRAY, 0.5, 0.12, 0.84, 0.15],
	["Zoom+", "zoom_in", "round", YELLOW, 0.5, 0.52, 0.3, 0.3],
	["Party", "party", "round", YELLOW, 0.2, 0.8, 0.3, 0.3],
	["Bag", "inventory", "round", YELLOW, 0.8, 0.8, 0.3, 0.3],
	["Zoom-", "zoom_out", "round", YELLOW, 0.5, 1.08, 0.3, 0.3],
	["Z  Sneak", "sneak", "pill", GRAY, 0.5, 1.42, 0.84, 0.15],
	["Journal", "journal", "pill", GRAY, 0.27, 1.8, 0.46, 0.13],
	["Shot", "screenshot", "pill", GRAY, 0.75, 1.8, 0.4, 0.13],
]
const RIGHT := [
	["Turn  R", "rotate_right", "pill", GRAY, 0.5, 0.12, 0.84, 0.15],
	["Next", "next_leader", "pill", YELLOW, 0.36, 0.36, 0.46, 0.13],
	["", "reveal_toggle", "round", GRAY, 0.83, 0.36, 0.17, 0.17],   # open-eye icon: highlight usable things
	["A\nSkills", "ability_menu", "round", BLUE, 0.62, 0.74, 0.5, 0.5],   # in a fight: "A End turn" (see _process)
	["B\nBack", "cancel", "round", GREEN, 0.28, 1.12, 0.36, 0.36],
	["Start", "menu", "round", RED, 0.66, 1.42, 0.26, 0.26],
	["Save", "quicksave", "pill", GRAY, 0.2, 1.8, 0.3, 0.13],
	["Load", "quickload", "pill", GRAY, 0.5, 1.8, 0.3, 0.13],
	["Dev", "dev", "pill", GRAY, 0.8, 1.8, 0.3, 0.13],
]

var _left: Control
var _right: Control
var _a: Button          # the big A: Skills while exploring, End turn in a fight
var _next: Button
var _fight := true   # forces the first _process to set the explore labels


func _ready() -> void:
	layer = 50
	_left = _bar(LEFT)
	_right = _bar(RIGHT)


func _bar(defs: Array) -> Control:
	var root := Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	var bg := ColorRect.new()   # PS2-style backdrop filling this bar's margin
	bg.name = "Backdrop"
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit.backdrop(bg)
	root.add_child(bg)
	for d in defs:
		var b := Button.new()
		b.text = d[0]
		b.focus_mode = Control.FOCUS_NONE
		b.set_meta("def", d)
		var action: String = d[1]
		b.pressed.connect(func(): _send(str(b.get_meta("action", action))))
		if action == "ability_menu":
			_a = b
		elif action == "next_leader":
			_next = b
		elif action == "dev" and not (OS.has_feature("editor") or "--dev" in OS.get_cmdline_user_args()):
			b.visible = false   # dev tools are for the editor / --dev builds only
		if action == "reveal_toggle":
			b.tooltip_text = "Show usable things"
			b.toggle_mode = true
			var eye := EyeIcon.new()
			eye.set_anchors_preset(Control.PRESET_FULL_RECT)
			eye.mouse_filter = Control.MOUSE_FILTER_IGNORE
			b.add_child(eye)
		root.add_child(b)
	return root


func _process(_d: float) -> void:
	var m := get_parent()
	var fight: bool = m != null and m.has_method("in_combat") and m.in_combat()
	if fight == _fight or _a == null:
		return
	_fight = fight
	_a.text = "A\nEnd turn" if fight else "A\nSkills"
	_a.set_meta("action", "end_turn" if fight else "ability_menu")
	if _next:
		_next.text = "Next" if fight else "Leader"


func _send(action: String) -> void:
	for pressed in [true, false]:
		var ev := InputEventAction.new()
		ev.action = action
		ev.pressed = pressed
		Input.parse_input_event(ev)


## game: the rect the game is drawn in; whole: the visible screen. Fills the leftover space.
func layout(game: Rect2, whole: Rect2) -> void:
	if whole.size.x - game.size.x >= whole.size.y - game.size.y:   # landscape: bars left and right
		_place(_left, Rect2(whole.position.x, whole.position.y, game.position.x - whole.position.x, whole.size.y), false)
		_place(_right, Rect2(game.end.x, whole.position.y, whole.end.x - game.end.x, whole.size.y), false)
	else:                                                          # portrait: bars above and below
		_place(_left, Rect2(whole.position.x, game.end.y, whole.size.x / 2.0, whole.end.y - game.end.y), false)
		_place(_right, Rect2(whole.position.x + whole.size.x / 2.0, game.end.y, whole.size.x / 2.0, whole.end.y - game.end.y), false)


func _place(root: Control, r: Rect2, sideways: bool) -> void:
	root.visible = r.size.x >= 40 and r.size.y >= 40
	# fit the 1 x 2 design box (2 x 1 when sideways) inside r, centred
	var box := Vector2(2, 1) if sideways else Vector2(1, 2)
	var unit := minf(r.size.x / box.x, r.size.y / box.y)
	var origin := r.position + (r.size - box * unit) / 2.0
	var bg := root.get_node("Backdrop") as ColorRect
	bg.position = r.position
	bg.size = r.size
	for b in root.get_children():
		if not b.has_meta("def"):
			continue
		var d: Array = b.get_meta("def")
		var c := Vector2(d[4], d[5])
		var s := Vector2(d[6], d[7])
		if sideways:
			c = Vector2(c.y, c.x)
			if d[2] == "round":
				s = Vector2(s.y, s.x)
		var size := s * unit
		if d[2] == "round":
			size = Vector2.ONE * minf(size.x, size.y)
		(b as Button).position = origin + c * unit - size / 2.0
		(b as Button).size = size
		_style(b as Button, d[3], d[2] == "round", size)


func _style(b: Button, col: Color, round: bool, size: Vector2) -> void:
	var radius := int(minf(size.x, size.y) / 2.0)
	for state in ["normal", "hover", "pressed", "focus"]:
		var st := StyleBoxFlat.new()
		st.bg_color = col.darkened(0.25) if state == "pressed" else (col.lightened(0.12) if state == "hover" else col)
		st.border_color = col.darkened(0.55)
		st.set_border_width_all(2)
		st.border_width_bottom = 2 if state == "pressed" else 5
		st.set_corner_radius_all(radius if round else int(size.y / 2.0))
		st.anti_aliasing = true
		b.add_theme_stylebox_override(state, st)
	b.add_theme_font_size_override("font_size", clampi(int(minf(size.x, size.y) * (0.22 if round else 0.4)), 9, 20))
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color(1, 1, 1, 0.8))


## Open eye drawn with lines (no icon font needed): almond outline and an iris.
class EyeIcon extends Control:
	func _draw() -> void:
		var c := size / 2.0
		var w := minf(size.x, size.y) * 0.36
		var pts := PackedVector2Array()
		for i in 25:
			var t := float(i) / 24.0 * TAU
			pts.append(c + Vector2(cos(t) * w, sin(t) * w * 0.55))
		draw_polyline(pts, Color.WHITE, 2.0, true)
		draw_circle(c, w * 0.32, Color.WHITE)
		draw_circle(c, w * 0.14, Color(0.15, 0.15, 0.2))
	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			queue_redraw()
