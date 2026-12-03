class_name AbilityWheel
extends Control
## The acting character's hotbar as a compact 6-slot wheel (keys 1-6 go clockwise from the top).
## Segment states: ready, used up / can't now (dim), selected (gold), bonus action (blue rim).
## The label above the wheel names the hovered or selected ability.

signal picked(ability_id: String)

const SLOTS := 6
const R_OUT := 60.0
const R_IN := 15.0
const GAP := 0.05   # radians between segments

var ids: Array = []           # ability id per slot ("" = empty)
var usable: Array = []        # bool per slot
var tags: Array = []          # small text per slot ("x2", "L1", "[1]")
var bonus: Array = []         # bool per slot (bonus action)
var selected := ""
var _hover := -1
var _font: Font
var _title: Label


func _init() -> void:
	custom_minimum_size = Vector2(R_OUT * 2 + 8, R_OUT * 2 + 8)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_STOP
	_font = ThemeDB.fallback_font
	_title = Label.new()
	_title.position = Vector2(0, -16)
	_title.add_theme_font_size_override("font_size", 10)
	_title.add_theme_constant_override("outline_size", 3)
	_title.add_theme_color_override("font_outline_color", Color.BLACK)
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_title)


func set_slots(new_ids: Array, new_usable: Array, new_tags: Array, new_bonus: Array, sel: String) -> void:
	ids = new_ids
	usable = new_usable
	tags = new_tags
	bonus = new_bonus
	selected = sel
	_update_title()
	queue_redraw()


func center() -> Vector2:
	return size / 2.0


## Segment under a point (local coordinates), or -1.
func slot_at(p: Vector2) -> int:
	var d := p - center()
	if d.length() < R_IN or d.length() > R_OUT:
		return -1
	var a := fposmod(d.angle() + PI / 2.0 + PI / SLOTS, TAU)   # 0 = top
	return int(a / (TAU / SLOTS)) % SLOTS


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var h := slot_at(event.position)
		if h != _hover:
			_hover = h
			_update_title()
			queue_redraw()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var s := slot_at(event.position)
		if s >= 0 and s < ids.size() and str(ids[s]) != "":
			picked.emit(str(ids[s]))
			accept_event()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT and _hover != -1:
		_hover = -1
		_update_title()
		queue_redraw()


func _update_title() -> void:
	var id := ""
	if _hover >= 0 and _hover < ids.size():
		id = str(ids[_hover])
	if id == "":
		id = selected
	if id == "":
		_title.text = ""
		return
	var ab: Dictionary = GameState.abilities_db.get(id, {})
	var cost := str(ab.get("cost", "action"))
	_title.text = "%s · %s" % [ab.get("name", id), {"bonus": "bonus action", "free": "free"}.get(cost, "action")]


func _draw() -> void:
	var c := center()
	var step := TAU / SLOTS
	draw_circle(c, R_OUT + 2.0, Color(0, 0, 0, 0.55))
	for i in SLOTS:
		var a0 := -PI / 2.0 - step / 2.0 + i * step + GAP
		var a1 := a0 + step - 2.0 * GAP
		var has: bool = i < ids.size() and str(ids[i]) != ""
		var ok: bool = has and i < usable.size() and usable[i]
		var sel: bool = has and str(ids[i]) == selected
		var fill := Color("#1c1c28")
		if sel:
			fill = Color("#b8922a")
		elif i == _hover and has:
			fill = Color("#34344a")
		if has and not ok and not sel:
			fill = fill.darkened(0.45)
		var pts := PackedVector2Array()
		var n := 10
		for k in n + 1:
			var a := lerpf(a0, a1, float(k) / n)
			pts.append(c + Vector2(cos(a), sin(a)) * R_OUT)
		for k in range(n, -1, -1):
			var a := lerpf(a0, a1, float(k) / n)
			pts.append(c + Vector2(cos(a), sin(a)) * R_IN)
		draw_colored_polygon(pts, fill)
		var rim := Color("#5a8ad8") if has and i < bonus.size() and bonus[i] else Color(1, 1, 1, 0.18)
		pts.append(pts[0])
		draw_polyline(pts, rim, 1.0)
		var mid := (a0 + a1) / 2.0
		var txt_col := Color.WHITE if ok or sel else Color(1, 1, 1, 0.35)
		# number near the rim, short name in the middle, uses/slot tag inside
		var dir := Vector2(cos(mid), sin(mid))
		_text(c + dir * (R_IN + 6.0), str(i + 1), 7, Color("#e8d27a") if has else Color(1, 1, 1, 0.25))
		if has:
			var nm := str(GameState.abilities_db.get(str(ids[i]), {}).get("name", ids[i]))
			_text(c + dir * 36.0, _short(nm), 8, txt_col)
			if i < tags.size() and str(tags[i]) != "":
				_text(c + dir * (R_OUT - 8.0), str(tags[i]), 7, Color("#9fe8ff") if ok else txt_col)
	draw_circle(c, R_IN - 2.0, Color("#101018"))


## Fit a name into a wedge: first word, cut to 7 letters ("Cunning Action: Dash" -> "Dash").
static func _short(name: String) -> String:
	var n := name.split(":")[-1].strip_edges() if ":" in name else name
	n = n.split(" (")[0]
	var words := n.split(" ")
	var best: String = words[0] if words.size() == 1 or words[0].length() > 3 else words[0] + " " + words[1]
	return best.left(7)


func _text(at: Vector2, s: String, sz: int, col: Color) -> void:
	var w := _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
	draw_string_outline(_font, at + Vector2(-w / 2.0, sz / 2.5), s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, 3, Color(0, 0, 0, 0.9))
	draw_string(_font, at + Vector2(-w / 2.0, sz / 2.5), s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, col)
