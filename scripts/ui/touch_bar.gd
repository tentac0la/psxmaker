class_name TouchBar
extends CanvasLayer
## On-screen buttons for touch devices, placed in the space outside the 640x480 game area
## (left/right bars in landscape, top/bottom in portrait). Each button sends the same input
## action a key would (see autoload/controls.gd), so the game handles it exactly like the keyboard.
## Shown when the device has a touchscreen, or with `-- --touch-ui` for testing on desktop.

const BUTTONS_A := [   # left / top bar: turn flow and camera
	["End turn", "end_turn"], ["Cancel", "cancel"], ["Next", "next_leader"], ["Sneak", "sneak"],
	["Turn L", "rotate_left"], ["Turn R", "rotate_right"], ["Zoom +", "zoom_in"], ["Zoom -", "zoom_out"],
]
const BUTTONS_B := [   # right / bottom bar: menus and system
	["Menu", "menu"], ["Party", "party"], ["Bag", "inventory"], ["Journal", "journal"],
	["Save", "quicksave"], ["Load", "quickload"], ["Dev", "dev"], ["Shot", "screenshot"],
]

var _a: GridContainer
var _b: GridContainer


func _ready() -> void:
	layer = 50
	_a = _bar(BUTTONS_A)
	_b = _bar(BUTTONS_B)


func _bar(defs: Array) -> GridContainer:
	var g := GridContainer.new()
	g.add_theme_constant_override("h_separation", 4)
	g.add_theme_constant_override("v_separation", 4)
	for d in defs:
		var b := Button.new()
		b.text = d[0]
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 12)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var action: String = d[1]
		b.pressed.connect(func(): _send(action))
		g.add_child(b)
	add_child(g)
	return g


func _send(action: String) -> void:
	for pressed in [true, false]:
		var ev := InputEventAction.new()
		ev.action = action
		ev.pressed = pressed
		Input.parse_input_event(ev)


## game: the rect the game is drawn in; whole: the visible screen. Fills the leftover space.
func layout(game: Rect2, whole: Rect2) -> void:
	var landscape := whole.size.x - game.size.x >= whole.size.y - game.size.y
	if landscape:
		var w := game.position.x - whole.position.x
		_place(_a, Rect2(whole.position.x, whole.position.y, w, whole.size.y), 1)
		_place(_b, Rect2(game.end.x, whole.position.y, whole.end.x - game.end.x, whole.size.y), 1)
	else:
		var h := game.position.y - whole.position.y
		_place(_a, Rect2(whole.position.x, whole.position.y, whole.size.x, h), 4)
		_place(_b, Rect2(whole.position.x, game.end.y, whole.size.x, whole.end.y - game.end.y), 4)


func _place(g: GridContainer, r: Rect2, cols: int) -> void:
	g.visible = r.size.x >= 24 and r.size.y >= 24
	g.columns = cols if r.size.x >= 60 * cols else 1
	g.position = r.position + Vector2(4, 4)
	g.size = r.size - Vector2(8, 8)
