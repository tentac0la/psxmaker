class_name Hud
extends CanvasLayer
## Status line, initiative order, combat log, action bar, fade overlay. Built in code.

const LOG_LINES := 5

var _status: Label
var _order: Label
var _log: RichTextLabel
var _help: Label
var _hover: Label
var _wheel: AbilityWheel            # the small hotbar wheel: the menu when the system names none
var _radial: AbilityRadial          # ability_menu "radial"
var _radial_btn: Button
var _command: AbilityCommand        # ability_menu "command"
var _menu_style := ""
var _root: Control
var _fade: ColorRect
var _lines: Array = []
var _bar_key := ""   # unit + abilities; rebuild the bar when either changes
var _name_root: Control
var _name_labels: Array = []
var _party_box: VBoxContainer
var _party_key := ""
var _party_slots: Array = []   # [{unit, frame, tex, hp}]


func _ready() -> void:
	layer = 5
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	var top := VBoxContainer.new()   # status + hover stack, so a multi-line status never runs into the hover line
	top.position = Vector2(6, 4)
	top.add_theme_constant_override("separation", 1)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top)
	_status = _label(top, Vector2.ZERO, 12)
	var pill := UIKit.panel_style(UIKit.EDGE, 0.7, 3)   # a small translucent pill like the rest of the HUD
	pill.set_border_width_all(1)
	pill.set_corner_radius_all(6)
	pill.content_margin_left = 6
	pill.content_margin_right = 6
	_status.add_theme_stylebox_override("normal", pill)
	_order = _label(root, Vector2(470, 4), 11)
	var opill: StyleBoxFlat = pill.duplicate()
	_order.add_theme_stylebox_override("normal", opill)
	_hover = _label(top, Vector2.ZERO, 11)
	_hover.add_theme_color_override("font_color", Color("#9fe8ff"))
	_log = RichTextLabel.new()   # top center: newest line brightest
	_log.bbcode_enabled = true
	_log.fit_content = true
	_log.scroll_active = false
	_log.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_log.position = Vector2(150, 46)   # under the status lines, between them and the turn order
	_log.size = Vector2(320, 0)   # fit_content grows it with the lines
	_log.add_theme_font_size_override("normal_font_size", 10)
	_log.add_theme_constant_override("outline_size", 3)
	_log.add_theme_color_override("font_outline_color", Color.BLACK)
	var lpill := UIKit.panel_style(Color(0, 0, 0, 0), 0.45, 4)
	lpill.set_border_width_all(0)
	_log.add_theme_stylebox_override("normal", lpill)
	root.add_child(_log)
	_help = _label(root, Vector2(128, 462), 10)
	_help.add_theme_color_override("font_color", UIKit.HELP)
	_help.size = Vector2(640 - 128 - 6, 14)
	_help.clip_text = true   # never runs off the right edge
	_help.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	_name_root = Control.new()
	_name_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_name_root)

	_party_box = VBoxContainer.new()   # portraits down the left edge
	_party_box.position = Vector2(6, 64)
	_party_box.add_theme_constant_override("separation", 3)
	root.add_child(_party_box)

	_wheel = AbilityWheel.new()
	_wheel.position = Vector2(6, 480 - _wheel.size.y - 4)
	root.add_child(_wheel)
	_root = root

	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 0)
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_fade)


var _log_fade: Tween


func post(text: String) -> void:
	print(text)
	_lines.append(text)
	while _lines.size() > LOG_LINES:
		_lines.pop_front()
	if _log:
		var out: Array = []
		for i in _lines.size():
			var a := 0.45 + 0.55 * float(i + 1) / _lines.size()
			out.append("[center][color=#%s]%s[/color][/center]" % [Color(1, 1, 1, a).to_html(true), str(_lines[i]).replace("[", "[lb]")])
		_log.text = "".join(out)
		# the log sits over the playfield: show it, then let it fade after a few quiet seconds
		if _log_fade:
			_log_fade.kill()
		_log.modulate.a = 1.0
		if not _log.is_inside_tree():
			return
		_log_fade = _log.create_tween()
		_log_fade.tween_property(_log, "modulate:a", 0.0, 0.8).set_delay(5.0)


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
	# keyboard/mouse hints: not on touch screens, not under dialogue or a menu
	_help.visible = not (main.touch_bar and main.touch_bar.visible) and not Dialogue.active and not get_tree().paused
	_order.visible = _order.text != ""
	_log.visible = _log.text != ""
	_name_root.visible = not Dialogue.active   # name tags would print over the dialogue box
	_refresh_party(main)
	var c: Combat = main.combat
	if main.in_combat() and c.active and c.current:
		var u := c.current
		_status.text = "Round %d · %s · Move %.1fm · Action %s · Bonus %s" % [c.round_num, u.display_name,
			u.movement_left, "ready" if u.has_action else "used", "ready" if u.has_bonus else "used"]
		if not u.slots_max.is_empty():
			_status.text += "\nSlots: " + u.slots_text()
		var rs_line := Rules.ruleset.hud_line(u)   # ruleset meters (Lancer: heat, structure, stress)
		if rs_line != "":
			_status.text += "\n" + rs_line
		var lines: Array = []
		for o in c.order:
			if o.alive:
				lines.append(("› " if o == u else "  ") + o.display_name)
		_order.text = "\n".join(lines)
		_help.text = {"radial": "%s: abilities · 1-6 · RMB cancel · Space end turn" % Controls.key_name("ability_menu"),
			"command": "Arrows: commands · 1-6 · RMB cancel · Space end turn"}.get(_menu_style,
			"1-6: ability · RMB cancel · Space end turn · Esc menu")
		_set_bar(main.acting_unit(), main)
	else:
		var leader: Unit = main.leader()
		_status.text = "%s%s" % [leader.display_name if leader else "-", "  · Sneaking" if main.sneaking else ""]
		if main.party.any(func(u): return u.can_level_up()):
			_status.text += "   [Level up available - press C]"
		_order.text = ""
		_help.text = "Tab leader · %s show usable · Esc menu · C party · I items" % Controls.key_name("reveal")
		_set_bar(main.acting_unit(), main)


## Name/HP tags projected from 3D, drawn at UI resolution so they stay readable.
var _exit_labels: Array = []


## Signposts: exits with a "label" get readable text over their circle (drawn at screen resolution).
func _draw_exit_labels(main) -> void:
	var exits: Array = main.room.exits.filter(func(e): return str(e.get("label", "")) != "") if main.room else []
	var cam: Camera3D = main.camera_rig.camera
	var scale: Vector2 = main.game_rect().size / Vector2(main.subviewport.size)
	while _exit_labels.size() < exits.size():
		var l := _label(_name_root, Vector2.ZERO, 12)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.custom_minimum_size = Vector2(160, 0)
		l.add_theme_color_override("font_color", Color("#9fe8ff"))
		l.add_theme_constant_override("outline_size", 4)
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
		_exit_labels.append(l)
	for i in _exit_labels.size():
		var l: Label = _exit_labels[i]
		if i >= exits.size() or main.in_combat():
			l.visible = false
			continue
		var p: Vector3 = exits[i]["pos"] + Vector3(0, 0.9, 0)
		l.visible = not cam.is_position_behind(p)
		l.text = "→ " + str(exits[i]["label"])
		l.position = cam.unproject_position(p) * scale - Vector2(80, 10)


func _draw_unit_labels(main) -> void:
	_draw_exit_labels(main)
	var units: Array = main.all_units()
	var cam: Camera3D = main.camera_rig.camera
	var scale: Vector2 = main.game_rect().size / Vector2(main.subviewport.size)
	# exploring: party tags only while the reveal key is held (the portraits show HP); in a fight everyone is tagged
	var party_tags: bool = main.in_combat() or main.reveal_on()
	var placed: Array = []   # Rect2s already used this frame, so bunched-up tags stack instead of overprinting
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
		if u.base.has("model") and u.faction == "neutral":   # still pretending to be scenery (awakened trees)
			l.visible = false
			continue
		if u.faction == "party" and not party_tags:
			l.visible = false
			continue
		l.visible = true
		l.text = u.label_text()
		var col := Color("#9fd0ff")
		if u.faction == "enemy":
			col = Color("#ff8a8a")
		elif u.faction == "neutral":
			col = Color("#e8e0a0")
		l.add_theme_color_override("font_color", col)
		var pos: Vector2 = cam.unproject_position(u.global_position + Vector3(0, 1.7, 0)) * scale - Vector2(45, 12)
		var w := minf(90.0, l.get_theme_font("font").get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x + 4.0)
		var r := Rect2(pos + Vector2(45 - w / 2.0, 0), Vector2(w, 11))
		for k in 6:   # nudge up past any tag it would overlap
			var hit := false
			for o in placed:
				if r.intersects(o):
					r.position.y = o.position.y - 11.0
					hit = true
			if not hit:
				break
		placed.append(r)
		l.position = Vector2(pos.x, r.position.y)


## The system's ability menu: "radial" (default), "command" or "wheel" (the old small wheel). `-- --ability-menu <style>` overrides it.
func menu_style() -> String:
	var args := OS.get_cmdline_user_args()
	var at := args.find("--ability-menu")
	if at >= 0 and at + 1 < args.size():
		return args[at + 1]
	return Rules.ruleset.ability_menu()


func _use_style(style: String, main) -> void:
	_menu_style = style
	if style == "radial" and _radial == null:
		_radial = AbilityRadial.new()
		_radial_btn = _radial.make_open_button(_root)
		_root.add_child(_radial)
		_root.move_child(_radial, _fade.get_index())   # over the HUD, under the fade
		_radial.picked.connect(main.select_ability)
	if style == "command" and _command == null:
		_command = AbilityCommand.new()
		_root.add_child(_command)
		_root.move_child(_command, _fade.get_index())
		_command.picked.connect(main.select_ability)
		_command.items_pressed.connect(func(): if not main.busy: main.pause_menu.open(PauseMenu.TAB_INVENTORY))
		_command.end_turn_pressed.connect(main._player_end_turn)
	_wheel.visible = style not in ["radial", "command"]
	if _radial:
		_radial_btn.visible = style == "radial"
		if style != "radial":
			_radial.close()
	if _command:
		_command.visible = style == "command"


## The ability_menu action: open (or close) the radial wheel. False when the system has no radial menu.
func toggle_ability_menu() -> bool:
	if _menu_style != "radial" or _radial == null:
		return false
	if _radial.is_open():
		_radial.close()
	else:
		_radial.open()
	return true


## One row per ability for the radial / command menus.
func menu_entries(u: Unit, main) -> Array:
	var out: Array = []
	var bar := u.hotbar()
	var in_fight: bool = main.in_combat()
	for ab_id in u.abilities:
		var ab: Dictionary = GameState.abilities_db.get(ab_id, {})
		var reason := u.use_block_reason(ab_id, in_fight)
		var cost := str({"bonus": "Bonus action", "free": "Free", "full": "Action + bonus"}.get(str(ab.get("cost", "action")), "Action"))
		if int(ab.get("slot", 0)) > 0:
			cost += " · level %d slot" % int(ab["slot"])
		if float(ab.get("range", 1.5)) > 0.0:
			cost += " · %s m" % str(snappedf(float(ab.get("range", 1.5)), 0.1))
		out.append({"id": ab_id, "name": str(ab.get("name", ab_id)), "desc": str(ab.get("desc", "")), "cost": cost,
			"usable": reason == "", "reason": reason, "tag": _tag(u, ab_id, ab), "bonus": str(ab.get("cost", "action")) == "bonus",
			"hotkey": bar.find(ab_id) + 1, "icon": AbilityFx.icon(ab), "group": AbilityCommand.group_of(ab)})
	return out


func _tag(u: Unit, ab_id: String, ab: Dictionary) -> String:
	if ab.has("consumes"):
		return "x%d" % GameState.count(str(ab["consumes"]))
	if int(ab.get("slot", 0)) > 0:
		return "L%d" % int(ab["slot"])
	if ab.has("pool"):
		return "%d" % int(u.uses.get(str(ab["pool"]), 0))
	if int(ab.get("uses", 0)) > 0:
		return "%d" % int(u.uses.get(ab_id, 0))
	return ""


func _set_bar(u: Unit, main) -> void:
	if _wheel.picked.get_connections().is_empty():
		_wheel.picked.connect(main.select_ability)
	var style := menu_style()
	if style != _menu_style or (style == "radial" and _radial == null) or (style == "command" and _command == null):
		_use_style(style, main)
	if style in ["radial", "command"]:
		var entries: Array = menu_entries(u, main) if u != null else []
		if style == "radial":
			_radial.set_entries(entries, main.selected_ability)
			if entries.is_empty():
				_radial.close()
		else:
			_command.set_entries(entries, main.selected_ability)
		return
	if u == null:
		_wheel.set_slots([], [], [], [], "")
		return
	var ids := u.hotbar()
	var usable: Array = []
	var tags: Array = []
	var bonus: Array = []
	for ab_id in ids:
		var ab: Dictionary = GameState.abilities_db.get(ab_id, {})
		usable.append(u.can_use(ab_id) if main.in_combat() else u.use_block_reason(ab_id, false) == "")
		bonus.append(str(ab.get("cost", "action")) == "bonus")
		var t := ""
		if ab.has("consumes"):
			t = "x%d" % GameState.count(str(ab["consumes"]))
		elif int(ab.get("slot", 0)) > 0:
			t = "L%d" % int(ab["slot"])
		elif ab.has("pool"):
			t = "%d" % int(u.uses.get(str(ab["pool"]), 0))
		elif int(ab.get("uses", 0)) > 0:
			t = "%d" % int(u.uses.get(ab_id, 0))
		tags.append(t)
	_wheel.set_slots(ids, usable, tags, bonus, main.selected_ability)


## Party portraits: face, HP bar; gold frame = leader (or whose turn it is), grey = downed.
## Click one to lead with them. Faces come from Portraits (drawn art or the sprite's face).
func _refresh_party(main) -> void:
	var key := ",".join(main.party.map(func(u): return str(u.get_instance_id())))
	if key != _party_key:
		_party_key = key
		for c in _party_box.get_children():
			c.queue_free()
		_party_slots.clear()
		for u in main.party:
			var frame := Panel.new()
			frame.custom_minimum_size = Vector2(40, 46)
			frame.mouse_filter = Control.MOUSE_FILTER_STOP
			frame.tooltip_text = u.display_name
			frame.gui_input.connect(func(e): if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT: main.set_leader(u))
			var tex := TextureRect.new()
			tex.position = Vector2(2, 2)
			tex.size = Vector2(36, 36)
			tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tex.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var pr: Dictionary = Portraits.resolve(portrait_id(u))
			tex.texture = pr["texture"]
			if tex.texture == null:
				tex.modulate = pr["color"]
			frame.add_child(tex)
			var hp := ProgressBar.new()
			hp.show_percentage = false
			hp.position = Vector2(2, 40)
			hp.size = Vector2(36, 4)
			hp.mouse_filter = Control.MOUSE_FILTER_IGNORE
			frame.add_child(hp)
			_party_box.add_child(frame)
			_party_slots.append({"unit": u, "frame": frame, "tex": tex, "hp": hp})
	var current: Unit = main.combat.current if main.in_combat() and main.combat.active else main.leader()
	for s in _party_slots:
		var u: Unit = s["unit"]
		var hp: ProgressBar = s["hp"]
		hp.max_value = max(1, u.max_hp)
		hp.value = u.hp
		hp.modulate = Color("#e04040") if u.hp * 3 <= u.max_hp else Color("#50d060")
		(s["tex"] as TextureRect).self_modulate = Color(1, 1, 1) if u.alive else Color(0.35, 0.35, 0.35)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0, 0, 0, 0.6)
		sb.set_border_width_all(2)
		sb.border_color = Color("#ffd24a") if u == current else Color("#30303a")
		(s["frame"] as Panel).add_theme_stylebox_override("panel", sb)


## Which portrait a unit uses: the creator character is "player", others their units.json id.
static func portrait_id(u: Unit) -> String:
	return "player" if u.unit_id == "player" else u.unit_id


func _label(parent: Control, pos: Vector2, size: int) -> Label:
	var l := Label.new()
	l.position = pos
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_constant_override("outline_size", 3)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	parent.add_child(l)
	return l
