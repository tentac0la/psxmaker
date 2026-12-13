class_name AbilityCommand
extends Control
## The "command" ability menu (system setting ability_menu: "command"): a stack of commands in the lower left.
## Top level: one entry per ability group (an ability's "group", else Attack for weapon attacks, Magic for
## spells, Abilities for the rest), then Items and Other. Choosing a group opens its list beside it; a group of
## one ability picks it at once. Back (Left / Backspace / RMB / B) returns to the top.
## Keys: Up/Down move, Right/Enter choose, Left/Backspace back. Gamepad: D-pad the same. Mouse/touch: click a row.
## The line above the stack shows the row's name, cost and description, or why it can't be used.

signal picked(ability_id: String)
signal items_pressed
signal end_turn_pressed

const ROW := 17.0
const ROOT_W := 112.0
const SUB_W := 184.0
const INFO_H := 34.0
const BOTTOM := 458.0   # above the HUD's help line
const LEFT := 6.0
const ITEMS := "Items"
const OTHER := "Other"
const END_TURN := "End turn"

var entries: Array = []
var selected := ""
var _groups: Array = []      # [[name, [entries]]]
var _level := 0              # 0 = top, 1 = inside a group
var _cur := 0
var _sub_cur := 0
var _font: Font


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var th := ThemeDB.get_project_theme()
	_font = th.default_font if th and th.default_font else ThemeDB.fallback_font   # the menu theme font (Russo One)


## The group an ability is listed under.
static func group_of(ab: Dictionary) -> String:
	if str(ab.get("group", "")) != "":
		return str(ab["group"])
	if ab.get("weapon", false):
		return "Attack"
	if int(ab.get("slot", 0)) > 0 or str(ab.get("stat", "")) == "spell":
		return "Magic"
	return "Abilities"


func set_entries(new_entries: Array, sel: String) -> void:
	var key := JSON.stringify(new_entries.map(func(e): return [e["id"], e["usable"], e["tag"], e["group"]]))
	selected = sel
	if key != str(get_meta("key", "")):
		set_meta("key", key)
		entries = new_entries
		var order: Array = []
		var by: Dictionary = {}
		for e in entries:
			var g := str(e["group"])
			if not by.has(g):
				by[g] = []
				order.append(g)
			by[g].append(e)
		_groups = []
		for g in order:
			_groups.append([g, by[g]])
		if not entries.is_empty():
			_groups.append([ITEMS, []])
			_groups.append([OTHER, [{"id": "", "name": END_TURN, "desc": "", "cost": "", "usable": true, "reason": "",
				"tag": "", "bonus": false, "hotkey": 0, "icon": null, "group": OTHER}]])
		_cur = clampi(_cur, 0, max(_groups.size() - 1, 0))
		if _level == 1 and (_groups.is_empty() or _cur >= _groups.size()):
			_level = 0
		_sub_cur = clampi(_sub_cur, 0, max(_sub().size() - 1, 0))
	visible = not entries.is_empty()
	queue_redraw()


func is_open() -> bool:
	return visible and _level == 1


func _sub() -> Array:
	return _groups[_cur][1] if _cur < _groups.size() else []


func _root_rect() -> Rect2:
	var h := _groups.size() * ROW + 8.0
	return Rect2(LEFT, BOTTOM - h, ROOT_W, h)


func _sub_rect() -> Rect2:
	var h := _sub().size() * ROW + 8.0
	return Rect2(LEFT + ROOT_W + 4.0, BOTTOM - h, SUB_W, h)


func _info_rect() -> Rect2:
	var top := minf(_root_rect().position.y, _sub_rect().position.y if _level == 1 else INF)
	return Rect2(LEFT, top - INFO_H - 4.0, ROOT_W + 4.0 + SUB_W, INFO_H)


func _has_point(p: Vector2) -> bool:
	return visible and (_root_rect().has_point(p) or (_level == 1 and _sub_rect().has_point(p)))


func _choose() -> void:
	if _level == 0:
		if _cur >= _groups.size():
			return
		var g: Array = _groups[_cur]
		if g[0] == ITEMS:
			items_pressed.emit()
			return
		if g[1].size() == 1 and g[0] != OTHER:
			_pick(g[1][0])
			return
		_level = 1
		_sub_cur = 0
		for i in g[1].size():
			if g[1][i]["id"] == selected:
				_sub_cur = i
		Audio.sfx("ui_open")
	else:
		var list := _sub()
		if _sub_cur < list.size():
			_pick(list[_sub_cur])
	queue_redraw()


func _pick(e: Dictionary) -> void:
	if e["name"] == END_TURN and e["id"] == "":
		end_turn_pressed.emit()
		_level = 0
		return
	if not e["usable"]:
		Audio.sfx("miss")
		return
	Audio.sfx("blip")
	picked.emit(str(e["id"]))


## Open the first group with several abilities (screenshots, tests).
func open_first_list() -> void:
	for i in _groups.size():
		if _groups[i][1].size() > 1 and _groups[i][0] != OTHER:
			_level = 0
			_cur = i
			_choose()
			return


func back() -> bool:
	if _level == 1:
		_level = 0
		Audio.sfx("ui_close")
		queue_redraw()
		return true
	return false


func _move(d: int) -> void:
	if _level == 0:
		_cur = wrapi(_cur + d, 0, max(_groups.size(), 1))
	else:
		_sub_cur = wrapi(_sub_cur + d, 0, max(_sub().size(), 1))
	Audio.sfx("ui_move")
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	var p: Vector2
	if event is InputEventMouseMotion or event is InputEventMouseButton:
		p = event.position
	else:
		return
	var rr := _root_rect()
	var sr := _sub_rect()
	if rr.has_point(p):
		var i := clampi(int((p.y - rr.position.y - 4.0) / ROW), 0, _groups.size() - 1)
		if event is InputEventMouseMotion and _level == 0 and i != _cur:
			_cur = i
			queue_redraw()
		elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			if _level == 1 and i == _cur:
				back()
			else:
				_level = 0
				_cur = i
				_choose()
	elif _level == 1 and sr.has_point(p):
		var j := clampi(int((p.y - sr.position.y - 4.0) / ROW), 0, _sub().size() - 1)
		if event is InputEventMouseMotion and j != _sub_cur:
			_sub_cur = j
			queue_redraw()
		elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_sub_cur = j
			_choose()
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		back()
	accept_event()


## Keys and D-pad (before the game's own input). Cancel backs out of a group when no ability is selected.
func _input(event: InputEvent) -> void:
	if not visible or entries.is_empty() or not event.is_pressed():
		return
	var k := -1
	if event is InputEventKey:
		k = event.physical_keycode
	var jb := -1
	if event is InputEventJoypadButton:
		jb = event.button_index
	var done := true
	if k == KEY_UP or jb == JOY_BUTTON_DPAD_UP:
		_move(-1)
	elif k == KEY_DOWN or jb == JOY_BUTTON_DPAD_DOWN:
		_move(1)
	elif (k in [KEY_RIGHT, KEY_ENTER, KEY_KP_ENTER] and not event.is_echo()) or jb == JOY_BUTTON_DPAD_RIGHT:
		_choose()
	elif k in [KEY_LEFT, KEY_BACKSPACE] or jb == JOY_BUTTON_DPAD_LEFT:
		back()
	elif event.is_action_pressed("cancel") and selected == "" and _level == 1 and not event is InputEventMouseButton:
		back()
	else:
		done = false
	if done:
		get_viewport().set_input_as_handled()


func _draw() -> void:
	if entries.is_empty():
		return
	var rr := _root_rect()
	_panel(rr)
	for i in _groups.size():
		var g: Array = _groups[i]
		var y := rr.position.y + 4.0 + i * ROW
		var has_sel: bool = g[1].any(func(e): return e["id"] == selected and selected != "")
		var any_ok: bool = g[0] in [ITEMS, OTHER] or g[1].any(func(e): return e["usable"])
		_row(Rect2(rr.position.x + 3.0, y, rr.size.x - 6.0, ROW), str(g[0]), null, "▸" if g[0] != ITEMS and (g[1].size() > 1 or g[0] == OTHER) else "",
			i == _cur, has_sel, any_ok)
	var info := ""
	var info2 := ""
	var bad := false
	if _level == 1:
		var sr := _sub_rect()
		_panel(sr)
		var list := _sub()
		for j in list.size():
			var e: Dictionary = list[j]
			var tag := str(e["tag"])
			if int(e["hotkey"]) > 0:
				tag = ("%s  [%d]" % [tag, int(e["hotkey"])]).strip_edges()
			_row(Rect2(sr.position.x + 3.0, sr.position.y + 4.0 + j * ROW, sr.size.x - 6.0, ROW), str(e["name"]), e["icon"], tag,
				j == _sub_cur, e["id"] == selected and selected != "", e["usable"])
		if _sub_cur < list.size():
			var e: Dictionary = list[_sub_cur]
			info = "%s  ·  %s" % [e["name"], e["cost"]] if str(e["cost"]) != "" else str(e["name"])
			bad = not e["usable"]
			info2 = ("Can't: " + str(e["reason"])) if bad else str(e["desc"])
	elif _cur < _groups.size():
		var g: Array = _groups[_cur]
		info = str(g[0])
		if g[0] == ITEMS:
			info2 = "Open the bag (potions, scrolls, gear)."
		elif g[1].size() == 1 and g[0] != OTHER:
			var e: Dictionary = g[1][0]
			info = "%s  ·  %s" % [e["name"], e["cost"]]
			bad = not e["usable"]
			info2 = ("Can't: " + str(e["reason"])) if bad else str(e["desc"])
	if info != "":
		var ir := _info_rect()
		_panel(ir)
		draw_string(_font, ir.position + Vector2(6, 13), info, HORIZONTAL_ALIGNMENT_LEFT, ir.size.x - 12.0, 11, Color("#ffd24a"))
		draw_multiline_string(_font, ir.position + Vector2(6, 25), info2, HORIZONTAL_ALIGNMENT_LEFT, ir.size.x - 12.0, 9, 2,
			Color("#ff9a8a") if bad else Color(1, 1, 1, 0.85))


static var _box: StyleBoxFlat
static var _st_cur: StyleBoxFlat
static var _st_sel: StyleBoxFlat


func _panel(r: Rect2) -> void:
	if _box == null:   # the shared menu panel (UIKit.panel_style), slimmer edge for this small menu
		_box = UIKit.panel_style(UIKit.EDGE, 0.85, 0)
		_box.set_border_width_all(2)
		_box.set_corner_radius_all(6)
		_st_cur = StyleBoxFlat.new()   # cursor row: the theme's blue button with a gold edge (like focused buttons)
		_st_cur.bg_color = Color(0.13, 0.28, 0.75)
		_st_cur.border_color = Color(1, 0.84, 0.15)
		_st_cur.set_border_width_all(1)
		_st_cur.set_corner_radius_all(4)
		_st_sel = _st_cur.duplicate()
		_st_sel.bg_color = Color(0.09, 0.2, 0.55, 0.8)
		_st_sel.border_color = Color(0, 0, 0, 0)
	draw_style_box(_box, r.grow(1.0))


func _row(r: Rect2, text: String, icon, tag: String, cursor: bool, sel: bool, ok: bool) -> void:
	if cursor:
		draw_style_box(_st_cur, r)
	elif sel:
		draw_style_box(_st_sel, r)
	var col := Color.WHITE if ok else Color(1, 1, 1, 0.35)
	var x := r.position.x + 4.0
	if cursor:
		draw_string(ThemeDB.fallback_font, Vector2(r.position.x - 1.0, r.position.y + 12.5), "▶", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color.WHITE)
		x += 6.0
	if icon is Texture2D:
		draw_texture_rect(icon, Rect2(x, r.position.y + 1.0, ROW - 2.0, ROW - 2.0), false, Color(1, 1, 1, col.a))
		x += ROW + 1.0
	var tw := _font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x if tag != "" else 0.0
	draw_string(_font, Vector2(x, r.position.y + 12.5), text, HORIZONTAL_ALIGNMENT_LEFT, r.end.x - x - tw - 6.0, 11, col)
	if tag != "":
		draw_string(_font, Vector2(r.end.x - tw - 3.0, r.position.y + 12.0), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color("#9fe8ff") if ok else col)
