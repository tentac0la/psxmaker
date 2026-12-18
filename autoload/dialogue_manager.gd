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
##       "speaker": "...", "text": "...", "portrait": "guard:angry" (or "#hex"; see scripts/portraits.gd),
##       "stage": {"left": "player", "right": "guard:angry"} or "clear"   # VN figures above the box
##       "if": "flag" | "!flag", "else": "other_node",    # node-level condition
##       "from": ["ranger", "rogue"],   # spoken by the first of these in the party (else the player);
##                                     # sets speaker + portrait, so one line works whoever's along
##       "set": {"flag": value},                           # applied when shown
##       "event": {"type": "leave", "group": "raiders"}   # that group walks off and is gone from the room for good
##       "next": "node_id",                                # if no choices
##       "choices": [{"text": "...", "next": "...", "if": "flag", "set": {...}}],
##       "event": {"type": "...", ...}                     # fired when conversation ends
##       "xp": 50, "add": {"approval_wizard": 1}           # XP for the party / add to numeric flags
##       "approve": {"wizard": 2, "paladin": -1}           # companion approval (only those in the party react)
##       "give": {"gold": 30, "healing_potion": 1}         # items into the party's bag
##   }}
##
## Conditions ("if") use the full condition language: "a and not b", "gold >= 50".
## Skill checks on a choice:
##   {"text": "Talk them down.", "check": {"skill": "persuasion", "dc": 14, "who": "best"},
##   advantage: "advantage_if": "party_class_druid or party_class_ranger" (any condition) rolls with advantage.
##   group: "who": "all" - every party member rolls and all must succeed (sneaking past together).
##   contested: "check": {"skill": "persuasion", "vs": {"unit": "lizardfolk_chief", "stat": "cha"}}: the DC is their roll
##   (d20 + that stat's modifier, rolled when you pick it).
##    "success": "node_a", "failure": "node_b", "xp": 25}
## Top level "redirect": [{"if": "<cond>", "to": "<other dialogue id>"}]: the first that holds plays instead.
## Rule modules see every line: hooks "dialogue_line" (ctx.node, as shown), "dialogue_choice" (ctx.choice, when
## picked) and "dialogue_text" (ctx.text, may be rewritten: slot filling such as the cellar's {verse_1}).
##   who: "best" (highest bonus in the party, default), "leader", "player", or a unit id ("wizard").
##   skill can also be a stat ("str") or a save ("save_wis").
##   "dc" may name a difficulty instead of a number: "easy", "medium", "hard" (the ruleset's difficulty_dc).
##   "partial": node for a mixed result when the ruleset has one (PbtA 7-9); without it, a partial counts as success.

signal finished
signal event_triggered(event: Dictionary)

var active := false
## Who/what the conversation is with, set by whoever starts it: {"unit": Unit, "room": id, "object": name}.
## Generated dialogues (a stub file with "generated": "<kind>") are built from it.
var context: Dictionary = {}
var last_check: Dictionary = {}
var last_choice: Dictionary = {}   # the choice picked last (scripts/event_runner.gd reads its "_option")
var _nodes: Dictionary = {}
var _pending_events: Array = []

var _panel: PanelContainer
var _portrait: ColorRect
var _portrait_img: TextureRect
var _stage: Dictionary = {}   # "left"/"right" -> portrait spec
var _stage_rects: Dictionary = {}
var _speaker: Label
var _text: Label
var _choices: VBoxContainer


func _ready() -> void:
	layer = 10
	_build_ui()
	_panel.visible = false


func start(dialogue_id: String) -> void:
	var data := GameState.load_json("res://data/dialogue/%s.json" % dialogue_id)
	for r in data.get("redirect", []):   # [{"if": "met_martha", "to": "martha_again"}]
		if r is Dictionary and GameState.check(str(r.get("if", ""))):
			data = GameState.load_json("res://data/dialogue/%s.json" % str(r.get("to", "")))
			break
	if data.is_empty():
		push_error("Dialogue not found: " + dialogue_id)
		finished.emit()
		return
	if str(data.get("generated", "")).begins_with("noir_"):
		data = NoirStory.build(str(data["generated"]), data, context)
	elif str(data.get("generated", "")).begins_with("worldgen_"):   # generated campaign people (scripts/worldgen/worldgen_talk.gd)
		data = WorldgenTalk.build(str(data["generated"]), data, context)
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
	if n.has("from"):
		n = n.duplicate()
		var who := pick_speaker(n["from"])
		n["speaker"] = str(GameState.player_def.get("name", "")) if who == "player" else str(GameState.units_db.get(who, {}).get("name", who))
		n["portrait"] = who
	_apply_set(n.get("set", {}))
	_apply_add(n.get("add", {}))
	Rules.emit_sync("dialogue_line", {"node": n})
	GameState.approve(n.get("approve", {}))
	if n.has("xp"):
		GameState.add_xp(int(n["xp"]))
	for k in n.get("give", {}):   # {"gold": 30, "healing_potion": 1}
		GameState.add_item(k, int(n["give"][k]))
	for k in n.get("take", {}):   # {"lizardfolk_tools": 1}: handed over (quest items, payments)
		for i in int(n["take"][k]):
			GameState.remove_item(k)
	if n.has("event"):
		_pending_events.append(n["event"])
	if n.has("check"):   # a check on the line itself, no choice: a passive one (no roll) or a rolled one
		var c: Dictionary = n["check"]
		if c.has("passive"):
			var pu := _roller(c)
			var passed := passive_check(pu, c)
			var to := str(n.get("success" if passed else "failure", n.get("next", "")))
			if not passed and not n.has("failure") and str(n.get("text", "")) == "":
				to = str(n.get("next", ""))
			if str(n.get("text", "")) == "":   # a pure gate: go straight on
				_show(to)
				return
			n = n.duplicate()
			n.erase("choices")
			n["next"] = to
			if not passed:
				n["text"] = ""
				_show(to)
				return
		else:
			_speaker.text = str(n.get("speaker", ""))
			_text.text = _fill(str(n.get("text", "")))
			await _roll_check(n)
			return

	Audio.sfx("blip")
	_speaker.text = str(n.get("speaker", ""))
	_text.text = _fill(str(n.get("text", "")))
	var cps := float(Settings.get_value("text_speed"))
	if cps > 0.0 and _text.text.length() > 0:
		_text.visible_ratio = 0.0
		var tw := create_tween()
		tw.tween_property(_text, "visible_ratio", 1.0, _text.text.length() / cps)
	else:
		_text.visible_ratio = 1.0
	_set_stage(n)
	var pr := Portraits.resolve(str(n.get("portrait", "")), str(n.get("speaker", "")))
	_portrait.color = pr["color"]
	_portrait_img.texture = pr["texture"]
	# One rule for every game: a portrait only when there's a picture (drawn art or the speaker's sprite face).
	# Narration and talking objects show the text alone.
	_portrait.visible = pr["texture"] != null
	_light_stage(str(pr["id"]))

	for c in _choices.get_children():
		c.queue_free()
	var choices: Array = n.get("choices", [])
	var shown := 0
	for choice in choices:
		if choice.has("if") and not GameState.check(str(choice["if"])):
			continue
		var label := _fill(str(choice.get("text", "...")))
		if choice.has("check"):
			var c: Dictionary = choice["check"]
			var roller := _roller(c)
			if c.has("vs"):
				label = "[%s vs %s] %s" % [Rules.pretty(str(c.get("skill", "str"))), _vs_name(c), label]
			else:
				label = "[%s %s%s] %s" % [Rules.pretty(str(c.get("skill", "str"))), Rules.ruleset.dc_text(dc_of(c)),
					", advantage" if c.has("advantage_if") and GameState.check(str(c["advantage_if"])) else "", label]
			if roller:
				label += "   (%s %s)" % [roller.display_name, Rules.ruleset.bonus_text(roller.check_bonus(str(c.get("skill", "str"))))]
		_add_button(label, _on_choice.bind(choice))
		shown += 1
	if shown == 0:
		_add_button("[Continue]", _on_choice.bind({"next": n.get("next", "")}))


## A check's DC: a number, or a named difficulty the ruleset turns into one ("hard").
static func dc_of(c: Dictionary) -> int:
	var d = c.get("dc", 10)
	if d is String and not str(d).is_valid_int():
		return Rules.ruleset.difficulty_dc(str(d))
	return int(d)


## Slot filling by rule modules ("dialogue_text" hook); plain text passes through.
func _fill(t: String) -> String:
	if not "{" in t:
		return t
	return str(Rules.emit_sync("dialogue_text", {"text": t})["text"])


func _on_choice(choice: Dictionary) -> void:
	last_choice = choice
	_apply_set(choice.get("set", {}))
	_apply_add(choice.get("add", {}))
	Rules.emit_sync("dialogue_choice", {"choice": choice})
	GameState.approve(choice.get("approve", {}))
	if choice.has("check"):
		await _roll_check(choice)
		return
	_show(str(choice.get("next", "")))


## A passive check: no roll. The roller's check bonus + the check's "passive" base against its dc
## (Disco Elysium: skill + 6; 5e passive Perception: 10 + modifier). Usable from dialogue and cutscenes.
func passive_check(u: Unit, c: Dictionary) -> bool:
	if u == null:
		return false
	return int(c.get("passive", 0)) + u.check_bonus(str(c.get("skill", "str"))) >= dc_of(c)


func _vs_name(c: Dictionary) -> String:
	return str(GameState.units_db.get(str(c["vs"].get("unit", "")), {}).get("name", c["vs"].get("unit", "")))


## Contested check: the other side's roll, from the ruleset (5e: d20 + their stat modifier).
func _vs_roll(c: Dictionary) -> int:
	var st: Dictionary = GameState.units_db.get(str(c["vs"].get("unit", "")), {}).get("stats", {})
	return Rules.ruleset.opposed_roll(st, str(c["vs"].get("stat", "cha")))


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
	var dc := dc_of(c)
	if c.has("vs"):   # contested: the other side rolls d20 + their stat modifier
		dc = _vs_roll(c)
	for b in _choices.get_children():
		b.queue_free()
	var adv: bool = c.has("advantage_if") and GameState.check(str(c["advantage_if"]))
	var r: Dictionary = {"roll": 1, "bonus": 0, "total": 1, "success": false, "dc": dc}
	if u:
		r = await Rules.ruleset.check_def(u, c, dc, adv)   # await: a ruleset may open its own check screen (Majestic's dice-pool picker)
	last_check = r
	_speaker.text = "%s - %s check" % [u.display_name if u else "?", Rules.pretty(skill)]
	_text.visible_ratio = 1.0
	for i in 12:   # spinning die
		Audio.sfx("dice")
		_text.text = "%s\n\n[ %d ]" % [Rules.ruleset.dc_text(dc), randi_range(1, Rules.ruleset.die_faces())]
		await get_tree().create_timer(0.05).timeout
	var ok: bool = r["success"]
	_text.visible_ratio = 1.0
	_text.text = "%s%s\n\n%s   %s" % [Rules.ruleset.dc_text(dc), "  (advantage)" if adv else "", Rules.ruleset.roll_text(r), Rules.ruleset.result_text(r)]
	if str(c.get("who", "")) == "all":   # group check: everyone rolls, all must pass (sneaking past as a party)
		var lines: Array = []
		var results: Array = []
		for m in GameState.party_ref.filter(func(pu): return pu.alive):
			var mr: Dictionary = Rules.check(m, skill, dc, adv)
			results.append(mr)
			lines.append("%s %s %s" % [m.display_name, Rules.ruleset.roll_text_short(mr), "ok" if mr["success"] else "X"])
		ok = Rules.ruleset.group_success(results)   # 5e: everyone must pass
		_speaker.text = "Everyone - %s check" % Rules.pretty(skill)
		_text.text = "%s   %s\n%s" % [Rules.ruleset.dc_text(dc), "SUCCESS" if ok else "FAILURE", "\n".join(lines)]
	if r.has("note"):   # ruleset remark (shoes: a skill learned)
		_text.text += "\n" + str(r["note"])
	_text.add_theme_color_override("font_color", Color("#7aff8a") if ok else Color("#ff7a7a"))
	if ok and choice.has("xp"):
		GameState.add_xp(int(choice["xp"]))
	if u:
		Rules.ruleset.after_check(u, skill, r)   # consequences of the roll (fitd: a desperate position costs stress)
	var next := str(choice.get("success" if ok else "failure", choice.get("next", "")))
	if str(r.get("branch", "")) != "" and choice.has(str(r["branch"])):   # PbtA 7-9: "partial"
		next = str(choice[str(r["branch"])])
	_add_button("[Continue]", func():
		_text.remove_theme_color_override("font_color")
		_show(next))


func _apply_add(values: Dictionary) -> void:
	for k in values:
		GameState.add_flag(k, int(values[k]))
		_announce_watched(str(k), int(values[k]))


## adventures.json "watch_flags": {"heist_alarm": {"label": "Alarm"}}: changes are posted to the HUD
## and the value is listed in the journal (pause menu).
func _announce_watched(flag: String, delta: int) -> void:
	var w = GameState.adventures().get(GameState.adventure, {}).get("watch_flags", {})
	if not w is Dictionary or not w.has(flag) or delta == 0:
		return
	var scene = get_tree().current_scene
	if scene and "hud" in scene and scene.hud:
		scene.hud.post("%s %s: %d" % [str(w[flag].get("label", flag)), "rises" if delta > 0 else "falls", int(GameState.flags.get(flag, 0))])


func _apply_set(values: Dictionary) -> void:
	for k in values:
		GameState.set_flag(k, values[k])


## "stage": {"left": spec, "right": spec} puts figures up ("" takes one down); "clear" empties it.
func _set_stage(n: Dictionary) -> void:
	if not n.has("stage"):
		return
	var st = n["stage"]
	if str(st) == "clear":
		_stage.clear()
	elif st is Dictionary:
		for side in ["left", "right"]:
			if st.has(side):
				if str(st[side]) == "":
					_stage.erase(side)
				else:
					_stage[side] = str(st[side])
	for side in ["left", "right"]:
		var r: TextureRect = _stage_rects[side]
		r.visible = _stage.has(side)
		if r.visible:
			r.texture = Portraits.resolve(_stage[side], "", true)["texture"]


## The figure who is speaking is lit; the other is dimmed. A staged figure follows expression changes.
## First of `ids` travelling with the player; "player" if none of them is.
static func pick_speaker(ids) -> String:
	var party: Array = GameState.party_ids()
	for i in ids:
		if str(i) in party:
			return str(i)
	return "player"


func _light_stage(speaker_id: String) -> void:
	for side in _stage:
		var r: TextureRect = _stage_rects[side]
		var sid := str(_stage[side]).split(":")[0]
		var talking := sid == speaker_id
		r.modulate = Color.WHITE if talking or speaker_id == "" else Color(0.45, 0.45, 0.5)


func _end() -> void:
	active = false
	_panel.visible = false
	_stage.clear()
	for side in _stage_rects:
		_stage_rects[side].visible = false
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
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART   # long choices wrap inside the box (wide N64 font)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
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
	_portrait_img = TextureRect.new()
	_portrait_img.set_anchors_preset(Control.PRESET_FULL_RECT)
	_portrait_img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_portrait_img.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_portrait.add_child(_portrait_img)
	# VN stage: two big figures standing on the dialogue box, left and right
	for side in ["left", "right"]:
		var r := TextureRect.new()
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		r.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		r.anchor_top = 1.0
		r.anchor_bottom = 1.0
		r.offset_top = -150 - 230
		r.offset_bottom = -150
		if side == "left":
			r.offset_left = 24
			r.offset_right = 24 + 200
		else:
			r.anchor_left = 1.0
			r.anchor_right = 1.0
			r.offset_left = -24 - 200
			r.offset_right = -24
			r.flip_h = true   # face the other side
		r.visible = false
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(r)
		move_child(r, 0)   # behind the box
		_stage_rects[side] = r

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
