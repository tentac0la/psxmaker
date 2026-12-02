class_name Hud
extends CanvasLayer
## Status line, initiative order, combat log, action bar, fade overlay. Built in code.

const LOG_LINES := 7

var _status: Label
var _order: Label
var _log: Label
var _help: Label
var _hover: Label
var _bar: HBoxContainer
var _fade: ColorRect
var _lines: Array = []
var _bar_key := ""   # unit + abilities; rebuild the bar when either changes
var _name_root: Control
var _name_labels: Array = []


func _ready() -> void:
	layer = 5
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_status = _label(root, Vector2(6, 4), 13)
	_order = _label(root, Vector2(470, 4), 11)
	_hover = _label(root, Vector2(6, 22), 11)
	_hover.add_theme_color_override("font_color", Color("#9fe8ff"))
	_log = _label(root, Vector2(6, 330), 10)
	_help = _label(root, Vector2(6, 462), 10)
	_help.add_theme_color_override("font_color", Color("#aaaaaa"))

	_name_root = Control.new()
	_name_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_name_root)

	_bar = HBoxContainer.new()
	_bar.position = Vector2(6, 430)
	_bar.add_theme_constant_override("separation", 4)
	root.add_child(_bar)

	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 0)
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_fade)


func post(text: String) -> void:
	print(text)
	_lines.append(text)
	while _lines.size() > LOG_LINES:
		_lines.pop_front()
	if _log:
		_log.text = "\n".join(_lines)


## Cutscenes: hide everything except the fade overlay.
func set_cinematic(on: bool) -> void:
	for c in _fade.get_parent().get_children():
		if c != _fade:
			c.visible = not on


func set_hover(text: String) -> void:
	_hover.text = text


func fade(to_black: bool, time := 0.25) -> void:
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0 if to_black else 0.0, time)
	await tw.finished


func refresh(main) -> void:
	_draw_unit_labels(main)
	var c: Combat = main.combat
	if main.in_combat() and c.active and c.current:
		var u := c.current
		_status.text = "Round %d - %s's turn | Move %.1fm | Action: %s | Bonus: %s" % [c.round_num, u.display_name,
			u.movement_left, "ready" if u.has_action else "used", "ready" if u.has_bonus else "used"]
		if not u.slots_max.is_empty():
			_status.text += "\nSlots: " + u.slots_text()
		var lines: Array = []
		for o in c.order:
			if o.alive:
				lines.append(("> " if o == u else "  ") + o.display_name)
		_order.text = "\n".join(lines)
		_help.text = "Click: move | 1-6: ability | RMB: cancel | Space: end turn | Esc: menu (items) | Q/E"
		_set_bar(main.acting_unit(), main)
	else:
		var leader: Unit = main.leader()
		_status.text = "Explore | Leader: %s%s" % [leader.display_name if leader else "-", "  [SNEAKING]" if main.sneaking else ""]
		if main.party.any(func(u): return u.can_level_up()):
			_status.text += "   [Level up available - press C]"
		_order.text = ""
		_help.text = "Click: move/talk/attack | 1-4: ability | Tab: leader | Esc menu · C party · I items | F5/F9"
		_set_bar(main.acting_unit(), main)


## Name/HP tags projected from 3D, drawn at UI resolution so they stay readable.
func _draw_unit_labels(main) -> void:
	var units: Array = main.all_units()
	var cam: Camera3D = main.camera_rig.camera
	var scale := Vector2(get_viewport().get_visible_rect().size) / Vector2(main.subviewport.size)
	while _name_labels.size() < units.size():
		var l := _label(_name_root, Vector2.ZERO, 9)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.custom_minimum_size = Vector2(90, 0)
		_name_labels.append(l)
	for i in _name_labels.size():
		var l: Label = _name_labels[i]
		if i >= units.size() or not units[i].visible:
			l.visible = false
			continue
		var u: Unit = units[i]
		l.visible = true
		l.text = u.label_text()
		var col := Color("#9fd0ff")
		if u.faction == "enemy":
			col = Color("#ff8a8a")
		elif u.faction == "neutral":
			col = Color("#e8e0a0")
		l.add_theme_color_override("font_color", col)
		l.position = cam.unproject_position(u.global_position + Vector3(0, 1.7, 0)) * scale - Vector2(45, 12)


func _set_bar(u: Unit, main) -> void:
	var key := "" if u == null else "%s:%s:%s" % [u.get_instance_id(), ",".join(u.abilities), u.slots_used]
	if key == _bar_key:
		for b in _bar.get_children():
			var ab_id: String = b.get_meta("ability")
			b.disabled = u == null or (main.in_combat() and not u.can_use(ab_id)) \
				or (not main.in_combat() and int(GameState.abilities_db.get(ab_id, {}).get("uses", 0)) > 0 and int(u.uses.get(ab_id, 0)) <= 0)
			_label_button(b, u, ab_id)
			b.modulate = Color("#ffe27a") if u and b.get_meta("ability") == main.selected_ability else Color.WHITE
		return
	_bar_key = key
	for b in _bar.get_children():
		b.queue_free()
	if u == null:
		return
	var i := 1
	for ab_id in u.abilities:
		var b := Button.new()
		b.set_meta("index", i)
		_label_button(b, u, ab_id)
		b.add_theme_font_size_override("font_size", 11)
		b.set_meta("ability", ab_id)
		b.pressed.connect(main.select_ability.bind(ab_id))
		b.focus_mode = Control.FOCUS_NONE
		_bar.add_child(b)
		i += 1


func _label_button(b: Button, u: Unit, ab_id: String) -> void:
	var ab: Dictionary = GameState.abilities_db.get(ab_id, {})
	var t := "%d %s" % [int(b.get_meta("index", 0)), ab.get("name", ab_id)]
	if str(ab.get("cost", "action")) == "bonus":
		t += " (B)"
	if ab.has("consumes"):
		t += " x%d" % GameState.count(str(ab["consumes"]))
	elif int(ab.get("slot", 0)) > 0:
		t += " (L%d)" % int(ab["slot"])
	elif int(ab.get("uses", 0)) > 0:
		t += " [%d]" % int(u.uses.get(ab_id, 0))
	b.text = t


func _label(parent: Control, pos: Vector2, size: int) -> Label:
	var l := Label.new()
	l.position = pos
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_constant_override("outline_size", 3)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	parent.add_child(l)
	return l
