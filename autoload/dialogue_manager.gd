extends CanvasLayer
## Minimal JSON-driven dialogue box (portrait, speaker, text, choices, flags, events).
##
## The rest of the game only touches three things, so this can be swapped for
## Dialogic 2 or Ink later without touching gameplay code:
##   Dialogue.start(id)            -> begin a conversation
##   signal finished               -> conversation closed
##   signal event_triggered(dict)  -> gameplay hook, e.g. {"type":"start_combat","group":"bandits"}
##
## Node format (data/dialogue/<id>.json):
##   "start": "node_id",
##   "nodes": { "node_id": {
##       "speaker": "...", "text": "...", "portrait": "#hex",
##       "if": "flag" | "!flag", "else": "other_node",    # node-level condition
##       "set": {"flag": value},                           # applied when shown
##       "next": "node_id",                                # if no choices
##       "choices": [{"text": "...", "next": "...", "if": "flag", "set": {...}}],
##       "event": {"type": "...", ...}                     # fired when conversation ends
##       "xp": 50, "add": {"approval_wizard": 1}           # XP for the party / add to numeric flags
##       "give": {"gold": 30, "healing_potion": 1}         # items into the party's bag
##   }}
##
## Conditions ("if") use the full condition language: "a and not b", "gold >= 50".
## Skill checks on a choice:
##   {"text": "Talk them down.", "check": {"skill": "persuasion", "dc": 14, "who": "best"},
##    "success": "node_a", "failure": "node_b", "xp": 25}
##   who: "best" (highest bonus in the party, default), "leader", "player", or a unit id ("wizard").
##   skill can also be a stat ("str") or a save ("save_wis").

signal finished
signal event_triggered(event: Dictionary)

var active := false
var last_check: Dictionary = {}
var _nodes: Dictionary = {}
var _pending_events: Array = []

var _panel: PanelContainer
var _portrait: ColorRect
var _speaker: Label
var _text: Label
var _choices: VBoxContainer


func _ready() -> void:
	layer = 10
	_build_ui()
	_panel.visible = false


func start(dialogue_id: String) -> void:
	var data := GameState.load_json("res://data/dialogue/%s.json" % dialogue_id)
	if data.is_empty():
		push_error("Dialogue not found: " + dialogue_id)
		finished.emit()
		return
	start_data(data)


## Run a conversation built in code (lock / trap menus, cutscene lines). Same format as the files.
func start_data(data: Dictionary) -> void:
	_nodes = data.get("nodes", {})
	_pending_events.clear()
	active = true
	_panel.visible = true
	_show(str(data.get("start", "")))


func _show(node_id: String) -> void:
	if node_id == "" or not _nodes.has(node_id):
		_end()
		return
	var n: Dictionary = _nodes[node_id]
	if n.has("if") and not GameState.check(str(n["if"])):
		_show(str(n.get("else", "")))
		return
	_apply_set(n.get("set", {}))
	_apply_add(n.get("add", {}))
	if n.has("xp"):
		GameState.add_xp(int(n["xp"]))
	for k in n.get("give", {}):   # {"gold": 30, "healing_potion": 1}
		GameState.add_item(k, int(n["give"][k]))
	if n.has("event"):
		_pending_events.append(n["event"])

	Audio.sfx("blip")
	_speaker.text = str(n.get("speaker", ""))
	_text.text = str(n.get("text", ""))
	var cps := float(Settings.get_value("text_speed"))
	if cps > 0.0 and _text.text.length() > 0:
		_text.visible_ratio = 0.0
		var tw := create_tween()
		tw.tween_property(_text, "visible_ratio", 1.0, _text.text.length() / cps)
	else:
		_text.visible_ratio = 1.0
	_portrait.color = Color(str(n.get("portrait", "#444444")))

	for c in _choices.get_children():
		c.queue_free()
	var choices: Array = n.get("choices", [])
	var shown := 0
	for choice in choices:
		if choice.has("if") and not GameState.check(str(choice["if"])):
			continue
		var label := str(choice.get("text", "..."))
		if choice.has("check"):
			var c: Dictionary = choice["check"]
			var roller := _roller(c)
			label = "[%s DC %d] %s" % [Rules.pretty(str(c.get("skill", "str"))), int(c.get("dc", 10)), label]
			if roller:
				label += "   (%s %+d)" % [roller.display_name, roller.check_bonus(str(c.get("skill", "str")))]
		_add_button(label, _on_choice.bind(choice))
		shown += 1
	if shown == 0:
		_add_button("[Continue]", _on_choice.bind({"next": n.get("next", "")}))


func _on_choice(choice: Dictionary) -> void:
	_apply_set(choice.get("set", {}))
	_apply_add(choice.get("add", {}))
	if choice.has("check"):
		await _roll_check(choice)
		return
	_show(str(choice.get("next", "")))


func _roller(c: Dictionary) -> Unit:
	var party: Array = GameState.party_ref.filter(func(u): return u.alive)
	if party.is_empty():
		return null
	var who := str(c.get("who", "best"))
	var skill := str(c.get("skill", "str"))
	if who == "leader":
		return party[0]
	if who != "best":
		for u in party:
			if u.unit_id == who:
				return u
	var best: Unit = party[0]
	for u in party:
		if u.check_bonus(skill) > best.check_bonus(skill):
			best = u
	return best


## Visible d20 roll inside the dialogue box, then branch.
func _roll_check(choice: Dictionary) -> void:
	var c: Dictionary = choice["check"]
	var u := _roller(c)
	var skill := str(c.get("skill", "str"))
	var dc := int(c.get("dc", 10))
	for b in _choices.get_children():
		b.queue_free()
	var r: Dictionary = Rules.check(u, skill, dc) if u else {"roll": 1, "bonus": 0, "total": 1, "success": false}
	last_check = r
	_speaker.text = "%s - %s check" % [u.display_name if u else "?", Rules.pretty(skill)]
	_text.visible_ratio = 1.0
	for i in 12:   # spinning die
		Audio.sfx("dice")
		_text.text = "DC %d\n\n[ %d ]" % [dc, randi_range(1, 20)]
		await get_tree().create_timer(0.05).timeout
	var ok: bool = r["success"]
	_text.visible_ratio = 1.0
	_text.text = "DC %d\n\n[ %d ] %+d = %d   %s" % [dc, r["roll"], r["bonus"], r["total"], "SUCCESS" if ok else "FAILURE"]
	_text.add_theme_color_override("font_color", Color("#7aff8a") if ok else Color("#ff7a7a"))
	if ok and choice.has("xp"):
		GameState.add_xp(int(choice["xp"]))
	var next := str(choice.get("success" if ok else "failure", choice.get("next", "")))
	_add_button("[Continue]", func():
		_text.remove_theme_color_override("font_color")
		_show(next))


func _apply_add(values: Dictionary) -> void:
	for k in values:
		GameState.add_flag(k, int(values[k]))


func _apply_set(values: Dictionary) -> void:
	for k in values:
		GameState.set_flag(k, values[k])


func _end() -> void:
	active = false
	_panel.visible = false
	finished.emit()
	for ev in _pending_events:
		event_triggered.emit(ev)
	_pending_events.clear()


## Used by the smoke test to pick a choice without clicking.
func debug_choose(index: int) -> void:
	var buttons := _choices.get_children().filter(func(b): return not b.is_queued_for_deletion())
	if index < buttons.size():
		buttons[index].pressed.emit()


func _add_button(label: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = label
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_size_override("font_size", 12)
	b.custom_minimum_size.y = 0
	b.pressed.connect(cb)
	_choices.add_child(b)


func _build_ui() -> void:
	_panel = PanelContainer.new()
	_panel.anchor_left = 0.0
	_panel.anchor_right = 1.0
	_panel.anchor_top = 1.0
	_panel.anchor_bottom = 1.0
	_panel.offset_left = 8
	_panel.offset_right = -8
	_panel.offset_top = -150
	_panel.offset_bottom = -8
	_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN   # extra choices push the box upward, not off-screen
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_panel)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_panel.add_child(row)

	_portrait = ColorRect.new()
	_portrait.custom_minimum_size = Vector2(96, 128)
	row.add_child(_portrait)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)

	_speaker = Label.new()
	_speaker.add_theme_font_size_override("font_size", 14)
	_speaker.add_theme_color_override("font_color", Color("#e8d27a"))
	col.add_child(_speaker)

	_text = Label.new()
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.add_theme_font_size_override("font_size", 12)
	_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(_text)

	_choices = VBoxContainer.new()
	col.add_child(_choices)
