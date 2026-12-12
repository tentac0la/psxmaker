extends Node
## Named input actions with keyboard/mouse/gamepad defaults, plus rebinding.
## Gameplay code checks actions (event.is_action_pressed("end_turn")), never raw keys.
## Rebinds are saved by Settings (user://settings.cfg) and reapplied at startup.

# action -> [events...]; key ints = keyboard, "mouse:N" = mouse button, "joy:N" = gamepad button,
# "axis:A:+/-" = gamepad stick direction
const DEFAULTS := {
	"select":        ["mouse:1", "joy:0"],
	"cancel":        ["mouse:2", "joy:1"],
	"menu":          [KEY_ESCAPE, "joy:6"],
	"party":         [KEY_C],
	"inventory":     [KEY_I],
	"journal":       [KEY_J],
	"end_turn":      [KEY_SPACE, "joy:3"],
	"rotate_left":   [KEY_Q, "joy:9"],
	"rotate_right":  [KEY_E, "joy:10"],
	"zoom_in":       ["mouse:4"],
	"zoom_out":      ["mouse:5"],
	"next_leader":   [KEY_TAB, "joy:4"],
	"sneak":         [KEY_Z, "joy:2"],
	"reveal":        [KEY_ALT, "joy:7"],   # hold: highlight everything usable on screen (Tab is next_leader)
	"reveal_toggle": [],                   # touch bar eye button: reveal on/off
	"ability_1":     [KEY_1], "ability_2": [KEY_2], "ability_3": [KEY_3],
	"ability_4":     [KEY_4], "ability_5": [KEY_5], "ability_6": [KEY_6],
	"ability_prev":  ["joy:13"],
	"ability_next":  ["joy:14"],
	"ability_menu":  [KEY_R, "joy:8"],   # opens the radial ability wheel (systems with "ability_menu": "radial")
	"quicksave":     [KEY_F5],
	"quickload":     [KEY_F9],
	"dev":           [KEY_F1],
	"screenshot":    [KEY_F12],
	"cursor_left":   ["axis:0:-"], "cursor_right": ["axis:0:+"],
	"cursor_up":     ["axis:1:-"], "cursor_down":  ["axis:1:+"],
}
## Shown in Settings -> Controls (others are fixed).
const REBINDABLE := ["menu", "party", "inventory", "journal", "end_turn", "rotate_left", "rotate_right",
	"next_leader", "sneak", "reveal", "ability_1", "ability_2", "ability_3", "ability_4", "ability_5", "ability_6", "ability_menu", "quicksave", "quickload"]
const CURSOR_SPEED := 420.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for action in DEFAULTS:
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.25)
		for e in DEFAULTS[action]:
			InputMap.action_add_event(action, _event(e))


func _event(spec) -> InputEvent:
	if spec is int:
		var k := InputEventKey.new()
		k.physical_keycode = spec
		return k
	var s := str(spec)
	if s.begins_with("mouse:"):
		var m := InputEventMouseButton.new()
		m.button_index = int(s.get_slice(":", 1))
		return m
	if s.begins_with("joy:"):
		var j := InputEventJoypadButton.new()
		j.button_index = int(s.get_slice(":", 1))
		return j
	var a := InputEventJoypadMotion.new()
	a.axis = int(s.get_slice(":", 1))
	a.axis_value = 1.0 if s.get_slice(":", 2) == "+" else -1.0
	return a


## The keyboard key bound to an action, as text ("Space").
func key_name(action: String) -> String:
	for e in InputMap.action_get_events(action):
		if e is InputEventKey:
			return OS.get_keycode_string(e.physical_keycode)
	return "-"


## Replace an action's keyboard binding (mouse / gamepad bindings stay).
func rebind(action: String, keycode: int) -> void:
	for e in InputMap.action_get_events(action):
		if e is InputEventKey:
			InputMap.action_erase_event(action, e)
	var k := InputEventKey.new()
	k.physical_keycode = keycode
	InputMap.action_add_event(action, k)


func bindings() -> Dictionary:
	var out := {}
	for a in REBINDABLE:
		for e in InputMap.action_get_events(a):
			if e is InputEventKey:
				out[a] = e.physical_keycode
	return out


## Gamepad stick drives the mouse cursor, so every mouse interaction works on a pad.
func _process(delta: float) -> void:
	var v := Input.get_vector("cursor_left", "cursor_right", "cursor_up", "cursor_down")
	if v.length() > 0.05:
		var vp := get_viewport()
		vp.warp_mouse(vp.get_mouse_position() + v * CURSOR_SPEED * delta)
