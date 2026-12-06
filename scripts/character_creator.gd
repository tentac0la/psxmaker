extends Control
## Character creator: identity, class, point-buy abilities, extra skills, and look
## (stacked LPC layers with live, animated preview). "Begin" stores the result in
## GameState.player_def and starts the game. The player takes the place of the
## companion who shares their class (see GameState.party_ids()).

const GAME := "res://scenes/main.tscn"
const TITLE := "res://scenes/title.tscn"
## Score method, tabs, picks, classes and HP come from the ruleset (Rules.ruleset.creator_*()):
## 5e = 27-point buy + Origin + Skills; PbtA = standard array + a Playbook tab of picks.
const DIRS := ["down", "left", "up", "right"]
const PREVIEW_ANIMS := ["idle", "walk", "slash", "spellcast"]

var look: Dictionary = {}
var stats: Dictionary = {}
var cls := ""
var picks: Dictionary = {}   # ruleset picks tab: pick id -> option id
var _scores: Dictionary = {}   # Rules.ruleset.creator_scores()
var _tabs: PackedStringArray = []
var _picks_box: VBoxContainer
var extra_skills: Array = []
var background := "soldier"
var bonus_two := "str"     # background: +2 to this...
var bonus_one := "con"     # ...and +1 to this (or +1 to all three)
var bonus_spread := false
var deity := "none"
var first_choice := ""     # the class's level-1 pick (fighting style, divine order...)

var _name: LineEdit
var _class_pick: OptionButton
var _class_info: Label
var _points_label: Label
var _stat_labels: Dictionary = {}
var _skill_boxes: Dictionary = {}
var _skills_note: Label
var _option_labels: Dictionary = {}
var _preview: TextureRect
var _preview_mat: ShaderMaterial
var _dir := 0
var _anim_i := 0
var _t := 0.0
var _begin: Button
var _summary: Label
var _choice_pick: OptionButton
var _choice_label: Label
var _bg_pick: OptionButton
var _bg_info: Label
var _two_pick: OptionButton
var _one_pick: OptionButton
var _spread: CheckBox
var _deity_pick: OptionButton
var _deity_info: Label
var _species_info: Label
var _skin_row: HBoxContainer
var _comp_id: LineEdit
var _comp_camp: CheckBox
var _comp_status: Label


func _ready() -> void:
	look = Appearance.default_look()
	var adv_sp := str(GameState.load_json("res://data/adventures.json").get(GameState.next_adventure, {}).get("species", ""))
	if adv_sp != "" and not Appearance.species(adv_sp).is_empty():   # an adventure can start you as a mouse
		Appearance.apply_species(look, adv_sp)
	_scores = Rules.ruleset.creator_scores()
	_tabs = Rules.ruleset.creator_tabs()
	cls = Rules.ruleset.default_class()
	stats = preset(cls)
	_build()
	_refresh_all()


# --- Rules ---------------------------------------------------------------------------

func classes() -> Dictionary:
	return Rules.ruleset.creator_classes()


func array_mode() -> bool:
	return str(_scores.get("mode", "")) == "array"


func has_tab(t: String) -> bool:
	return t in _tabs


func cost(v: int) -> int:
	var c: Dictionary = _scores.get("cost", {})
	return int(c.get(v, c.get(str(v), 0)))


## Point buy: points left (negative = overspent). Array: 0 when the scores are exactly the array, else -1.
func points_left() -> int:
	if array_mode():
		var want: Array = _scores.get("array", []).map(func(x): return int(x))
		var have: Array = Unit.STATS.map(func(st): return int(stats[st]))
		want.sort()
		have.sort()
		return 0 if want == have else -1
	var used := 0
	for st in Unit.STATS:
		used += cost(int(stats[st]))
	return int(_scores.get("points", 27)) - used


## Recommended point-buy scores for a class (classes.json "preset").
func preset(c: String) -> Dictionary:
	var p: Dictionary = classes().get(c, {}).get("preset", {"str": 10, "dex": 14, "con": 14, "int": 10, "wis": 12, "cha": 13})
	var out := {}
	for st in Unit.STATS:
		out[st] = int(p.get(st, 10))
	return out


func class_skills() -> Array:
	return classes().get(cls, {}).get("skills", [])


func bg() -> Dictionary:
	return GameState.backgrounds_db.get(background, {})


## Point-buy scores plus the background's bonuses.
func final_stats() -> Dictionary:
	var out := stats.duplicate()
	if not has_tab("Origin"):
		return out
	var allowed: Array = bg().get("abilities", [])
	if bonus_spread:
		for st in allowed:
			out[st] = int(out[st]) + 1
	else:
		if bonus_two in allowed:
			out[bonus_two] = int(out[bonus_two]) + 2
		if bonus_one in allowed and bonus_one != bonus_two:
			out[bonus_one] = int(out[bonus_one]) + 1
	return out


## The finished character as a units.json-style entry.
func build_def() -> Dictionary:
	var nm := _name.text.strip_edges()
	var feat := str(bg().get("feat", "")) if has_tab("Origin") else ""
	var def := {
		"name": nm if nm != "" else "Hero", "class": cls, "level": 1, "stats": final_stats(),
		"skills": extra_skills.duplicate() + bg().get("skills", []).filter(func(k): return k not in class_skills()),
		"ac": 10, "color": "#e8d27a", "background": background, "deity": deity,
		"feats": [feat] if feat != "" else [], "choices": [first_choice] if first_choice != "" else [],
		"equipment": classes().get(cls, {}).get("equipment", {}).duplicate(), "appearance": look.duplicate(true),
		"species": str(look.get("species", "human")),
		"speed": float(Appearance.species(str(look.get("species", ""))).get("speed", 9.0)),
		"resists": Appearance.species(str(look.get("species", ""))).get("resists", []).duplicate(),
		# the creator's own inputs, so "Load" can bring this character back for editing
		"_creator": {"stats": stats.duplicate(), "bonus_two": bonus_two, "bonus_one": bonus_one, "spread": bonus_spread,
			"extra_skills": extra_skills.duplicate(), "picks": picks.duplicate()},
	}
	if not has_tab("Origin"):   # systems without 5e backgrounds/feats/deities
		for k in ["background", "deity", "feats"]:
			def.erase(k)
	Rules.ruleset.creator_finish(def, picks)
	return def


# --- Companions (editor runs only) ---------------------------------------------------------
## Build a character here and save it into data/units.json as a recruitable companion: it shows up in
## the party lists, Story > Adventures, the camp roster and the "Companion joins" dialogue event.

func _companion_tools(parent: Control) -> void:
	UIKit.label(parent, "Companion (editor only)", 11)
	var r := HBoxContainer.new()
	parent.add_child(r)
	_comp_id = LineEdit.new()
	_comp_id.placeholder_text = "companion id"
	_comp_id.tooltip_text = "Short id, e.g. sister_maren. Saving over an existing id replaces it."
	_comp_id.custom_minimum_size.x = 120
	r.add_child(_comp_id)
	UIKit.button(r, "Save", save_companion, 60)
	var r2 := HBoxContainer.new()
	parent.add_child(r2)
	var load_pick := OptionButton.new()
	load_pick.add_item("Load companion...")
	load_pick.set_item_metadata(0, "")
	for uid in GameState.units_db:
		var u = GameState.units_db[uid]
		if u is Dictionary and u.has("class") and uid != "player":
			load_pick.add_item(str(u.get("name", uid)))
			load_pick.set_item_metadata(load_pick.item_count - 1, uid)
	load_pick.item_selected.connect(func(i):
		if str(load_pick.get_item_metadata(i)) != "":
			load_companion(str(load_pick.get_item_metadata(i)))
		load_pick.select(0))
	r2.add_child(load_pick)
	_comp_camp = CheckBox.new()
	_comp_camp.text = "At camp (main story)"
	_comp_camp.tooltip_text = "Also add them to start.json's roster: already recruited, waiting at camp."
	parent.add_child(_comp_camp)
	_comp_status = UIKit.label(parent, "", 10)


func save_companion() -> void:
	var id := AssetImporter.slug(_comp_id.text if _comp_id.text.strip_edges() != "" else _name.text)
	if id == "" or id == "player":
		_comp_status.text = "Give them an id."
		return
	var def := build_def()
	if deity == "none" or not has_tab("Origin"):
		def.erase("deity")
	var all: Dictionary = GameState.load_json("res://data/units.json")
	var existed: bool = all.has(id)
	all[id] = def
	StoryBase.write_json("res://data/units.json", all)
	GameState.units_db[id] = def
	if _comp_camp.button_pressed:
		var st: Dictionary = GameState.load_json("res://data/start.json")
		var roster: Array = st.get("roster", [])
		if id not in roster:
			roster.append(id)
			st["roster"] = roster
			StoryBase.write_json("res://data/start.json", st)
	_comp_id.text = id
	_comp_status.text = "%s %s as '%s'. Their portrait is made from this look." % [def["name"], "updated" if existed else "saved", id]


## Bring a companion back into the creator: everything for ones saved here; class, origin, name and
## look (stats from their sheet) for older ones.
func load_companion(id: String) -> void:
	var d: Dictionary = GameState.units_db.get(id, {})
	if d.is_empty():
		return
	cls = str(d.get("class", cls))
	background = str(d.get("background", background))
	deity = str(d.get("deity", "none"))
	_name.text = str(d.get("name", ""))
	_comp_id.text = id
	if d.has("appearance"):
		look = d["appearance"].duplicate(true)
	var cr: Dictionary = d.get("_creator", {})
	if not cr.is_empty():
		stats = cr["stats"].duplicate()
		bonus_two = str(cr.get("bonus_two", bonus_two))
		bonus_one = str(cr.get("bonus_one", bonus_one))
		bonus_spread = bool(cr.get("spread", false))
		extra_skills = cr.get("extra_skills", []).duplicate()
		picks = cr.get("picks", {}).duplicate()
	else:
		stats = preset(cls)
	first_choice = str(d.get("choices", [""])[0]) if not d.get("choices", []).is_empty() else ""
	for i in _class_pick.item_count:
		if _class_pick.get_item_metadata(i) == cls:
			_class_pick.select(i)
	if has_tab("Origin"):
		for i in _bg_pick.item_count:
			if _bg_pick.get_item_metadata(i) == background:
				_bg_pick.select(i)
		_spread.button_pressed = bonus_spread
	_refresh_all()
	if has_tab("Origin"):
		_refresh_origin()
	_comp_status.text = "Loaded '%s'." % id + ("" if not cr.is_empty() else " Ability scores reset to the class preset (made before the creator could save them).")


func begin() -> void:
	GameState.reset()
	var def := build_def()
	var start_items: Dictionary = def.get("start_items", {})   # ruleset picks (PbtA gear)
	def.erase("start_items")
	GameState.set_player(def)
	for k in start_items:
		GameState.add_item(str(k), int(start_items[k]))
	if deity != "none" and has_tab("Origin"):
		GameState.set_flag("deity_" + deity, true)   # dialogue can check it: "if": "deity_dawn"
	get_tree().change_scene_to_file(GAME)


# --- Preview -------------------------------------------------------------------------

func _process(delta: float) -> void:
	_t += delta
	var fd := Appearance.frame_def()
	var anim: String = PREVIEW_ANIMS[_anim_i]
	var a: Dictionary = fd["anims"].get(anim, fd["anims"]["idle"])
	var first := int(a.get("first", 0))
	var count := int(a["frames"]) - first
	var f := first + int(_t * float(a.get("fps", 8))) % count
	var row := int(a["row"]) + (int(SpriteAnimator.DIR_ROWS[DIRS[_dir]]) if int(a.get("dirs", 1)) == 4 else 0)
	var at := _preview.texture as AtlasTexture
	at.region = Rect2(f * 64, row * 64, 64, 64)


func _refresh_look() -> void:
	var ls := Appearance.layers(look)
	(_preview.texture as AtlasTexture).atlas = ls[0][0] if not ls.is_empty() else null
	Appearance.canvas_material(look, _preview_mat)
	for slot in _option_labels:
		var o := Appearance.option(slot, str(look.get(slot, "")))
		_option_labels[slot].text = str(o.get("name", look.get(slot, "")))
	_option_labels["body_type"].text = str(Appearance.catalogue()["body_types"][look["body_type"]]["name"])
	var sp := Appearance.species(str(look.get("species", "")))
	_option_labels["species"].text = str(sp.get("name", "?"))
	_species_info.text = "Height x%.2f   Speed %.1f m%s\n%s" % [float(sp.get("scale", 1.0)), float(sp.get("speed", 9)),
		("   Resists " + ", ".join(sp.get("resists", []))) if not sp.get("resists", []).is_empty() else "", str(sp.get("traits", ""))]
	if _skin_row and _skin_row.get_meta("species", "") != str(look.get("species", "")):
		_fill_swatches(_skin_row, "skin", sp.get("skin", Appearance.catalogue()["palettes"]["skin"]))
		_skin_row.set_meta("species", str(look.get("species", "")))


func _cycle_option(slot: String, dir: int) -> void:
	if slot == "body_type":
		var ids: Array = Appearance.catalogue()["body_types"].keys()
		look["body_type"] = ids[wrapi(ids.find(look["body_type"]) + dir, 0, ids.size())]
	elif slot == "species":
		var ids: Array = Appearance.catalogue().get("species", {}).keys().filter(func(k): return not k.begins_with("_"))
		Appearance.apply_species(look, ids[wrapi(ids.find(look.get("species", "")) + dir, 0, ids.size())])
	else:
		var opts: Array = Appearance.catalogue()["options"][slot]
		var i := opts.map(func(o): return o["id"]).find(look.get(slot, ""))
		look[slot] = opts[wrapi(i + dir, 0, opts.size())]["id"]
	Audio.sfx("blip")
	_refresh_look()


func _set_color(group: String, hex: String) -> void:
	look["colors"][group] = hex
	_refresh_look()


# --- Refresh -------------------------------------------------------------------------

func _refresh_all() -> void:
	_refresh_look()
	_refresh_stats()
	_refresh_skills()
	_refresh_class()


func _refresh_class() -> void:
	var c: Dictionary = classes().get(cls, {})
	if _class_pick:   # keep the dropdown on the actual class (it showed the first entry at start)
		for i in _class_pick.item_count:
			if _class_pick.get_item_metadata(i) == cls and _class_pick.selected != i:
				_class_pick.select(i)
	if _choice_pick:
		var opts: Array = c.get("levels", {}).get("1", {}).get("choose", [])
		_choice_pick.clear()
		for o in opts:
			_choice_pick.add_item("%s - %s" % [o.get("name", o["id"]), o.get("desc", "")])
			_choice_pick.set_item_metadata(_choice_pick.item_count - 1, o["id"])
		_choice_pick.visible = not opts.is_empty()
		_choice_label.visible = not opts.is_empty()
		if not opts.any(func(o): return o["id"] == first_choice):
			first_choice = opts[0]["id"] if not opts.is_empty() else ""
		for i in _choice_pick.item_count:
			if _choice_pick.get_item_metadata(i) == first_choice:
				_choice_pick.select(i)
	_class_info.text = Rules.ruleset.class_summary(c)
	_refresh_picks()
	_refresh_summary()


func _refresh_stats() -> void:
	for st in Unit.STATS:
		var v := int(stats[st])
		if array_mode():
			_stat_labels[st].text = "%s  %2d  (%+d)" % [st.to_upper(), v, Rules.ruleset.stat_mod(v)]
		else:
			_stat_labels[st].text = "%s  %2d  (%+d)   cost %d" % [st.to_upper(), v, Rules.ruleset.stat_mod(v), cost(v)]
	if array_mode():
		_points_label.text = "Assign %s (each once)%s" % [", ".join(_scores.get("array", []).map(func(x): return str(int(x)))),
			"" if points_left() == 0 else "   - a value is used twice"]
	else:
		_points_label.text = "Points left: %d / %d" % [points_left(), int(_scores.get("points", 27))]
	_refresh_summary()


func _refresh_skills() -> void:
	if _skills_note == null:
		return
	var cs := class_skills()
	extra_skills = extra_skills.filter(func(k): return k not in cs)
	for k in _skill_boxes:
		var b: CheckBox = _skill_boxes[k]
		b.set_pressed_no_signal(k in cs or k in extra_skills)
		b.disabled = k in cs or (k not in extra_skills and extra_skills.size() >= int(_scores.get("extra_skills", 0)))
	_skills_note.text = "Class skills are fixed. Pick %d more (%d chosen)." % [int(_scores.get("extra_skills", 0)), extra_skills.size()]
	_refresh_summary()


func _refresh_summary() -> void:
	if _summary == null:
		return
	var ok := points_left() >= 0
	_begin.disabled = not ok
	var fs := final_stats()
	var needs_god: bool = has_tab("Origin") and cls in ["cleric", "paladin"] and deity == "none"
	_summary.text = "%s the %s%s   %s %d\n%s%s" % [_name.text if _name.text != "" else "Hero",
		(str(bg().get("name", "")) + " ") if has_tab("Origin") else "", classes().get(cls, {}).get("name", cls),
		Rules.ruleset.health_label(), Rules.ruleset.starting_hp(classes().get(cls, {}), fs),
		"" if ok else ("(each array value once) " if array_mode() else "(too many points spent) "), "(clerics and paladins serve a god: pick one in Origin)" if needs_god else ""]
	_begin.disabled = not ok or needs_god


func _change_stat(st: String, d: int) -> void:
	if array_mode():   # step through the array's values
		var vals: Array = _scores.get("array", []).map(func(x): return int(x))
		vals.sort()
		var i := vals.find(int(stats[st]))
		stats[st] = vals[wrapi(i + d, 0, vals.size())]
		Audio.sfx("blip")
		_refresh_stats()
		return
	var v := int(stats[st]) + d
	if v < int(_scores.get("min", 8)) or v > int(_scores.get("max", 15)):
		return
	var old := int(stats[st])
	stats[st] = v
	if points_left() < 0:
		stats[st] = old
		return
	Audio.sfx("blip")
	_refresh_stats()


# --- Build UI ------------------------------------------------------------------------

func _build() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color("#0c0c14")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var root := HBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 12
	root.offset_top = 10
	root.offset_right = -12
	root.offset_bottom = -10
	root.add_theme_constant_override("separation", 12)
	add_child(root)

	# left: preview
	var lscroll := ScrollContainer.new()   # the preview column scrolls instead of running off the 480 px frame
	lscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lscroll.custom_minimum_size.x = 210
	root.add_child(lscroll)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 200
	lscroll.add_child(left)
	var title_row := HBoxContainer.new()   # title + "?" (the ruleset's plain-language guide, data "help")
	left.add_child(title_row)
	UIKit.title(title_row, "New character")
	UIKit.help_button(title_row, self, "How %s works" % Rules.ruleset.display_name(), Rules.ruleset.help_text())
	var frame := PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = Color("#1a1a26")
	st.border_color = Color("#5a5a72")
	st.set_border_width_all(1)
	frame.add_theme_stylebox_override("panel", st)
	left.add_child(frame)
	_preview = TextureRect.new()
	_preview.custom_minimum_size = Vector2(192, 192)
	_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_preview.texture = AtlasTexture.new()
	_preview_mat = ShaderMaterial.new()
	_preview.material = _preview_mat
	frame.add_child(_preview)
	var prow := HBoxContainer.new()
	left.add_child(prow)
	UIKit.button(prow, "<", func(): _dir = wrapi(_dir + 1, 0, 4), 32)
	UIKit.button(prow, "Pose", func(): _anim_i = wrapi(_anim_i + 1, 0, PREVIEW_ANIMS.size()); _t = 0.0, 90)
	UIKit.button(prow, ">", func(): _dir = wrapi(_dir - 1, 0, 4), 32)
	_summary = UIKit.label(left, "", 11)
	left.add_child(Control.new())
	var brow := HBoxContainer.new()
	left.add_child(brow)
	UIKit.button(brow, "Back", func(): get_tree().change_scene_to_file(TITLE), 80)
	_begin = UIKit.button(brow, "Begin", begin, 110)
	if OS.has_feature("editor"):   # authoring: run from the editor, the creator can make companions too
		_companion_tools(left)

	# right: tabs
	var tabs := TabContainer.new()
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(tabs)

	var idt := VBoxContainer.new()
	idt.name = "Identity"
	tabs.add_child(idt)
	UIKit.label(idt, "Name")
	_name = LineEdit.new()
	_name.placeholder_text = "Hero"
	_name.max_length = 20
	_name.text_changed.connect(func(_t2): _refresh_summary())
	idt.add_child(_name)
	_option_row(idt, "Body", "body_type")
	_option_row(idt, "Species", "species")
	_species_info = UIKit.label(idt, "", 11)
	UIKit.label(idt, "Class")
	_class_pick = OptionButton.new()
	for c in classes():
		if not c.begins_with("_"):
			_class_pick.add_item(str(classes()[c].get("name", c)))
			_class_pick.set_item_metadata(_class_pick.item_count - 1, c)
	_class_pick.item_selected.connect(func(i):
		cls = _class_pick.get_item_metadata(i)
		stats = preset(cls)
		_refresh_stats()
		_refresh_skills()
		_refresh_class())
	idt.add_child(_class_pick)
	_class_info = UIKit.label(idt, "", 11)
	_choice_label = UIKit.label(idt, "Level 1 pick")
	_choice_pick = OptionButton.new()
	_choice_pick.item_selected.connect(func(i): first_choice = _choice_pick.get_item_metadata(i))
	idt.add_child(_choice_pick)
	UIKit.label(idt, "Your character replaces the companion of the same class.", 11).modulate = Color(1, 1, 1, 0.6)

	if has_tab("Origin"):
		_build_origin(tabs)
	if has_tab("Picks"):
		var pk := ScrollContainer.new()
		pk.name = Rules.ruleset.creator_picks_title()
		tabs.add_child(pk)
		_picks_box = VBoxContainer.new()
		_picks_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pk.add_child(_picks_box)

	var ab := VBoxContainer.new()
	ab.name = "Abilities"
	tabs.add_child(ab)
	_points_label = UIKit.label(ab, "")
	for s in Unit.STATS:
		var row := HBoxContainer.new()
		ab.add_child(row)
		UIKit.button(row, "-", _change_stat.bind(s, -1), 28)
		UIKit.button(row, "+", _change_stat.bind(s, 1), 28)
		var l := UIKit.label(row, "")
		l.autowrap_mode = TextServer.AUTOWRAP_OFF
		_stat_labels[s] = l
	UIKit.button(ab, "Recommended for class", func(): stats = preset(cls); _refresh_stats())
	UIKit.label(ab, str(_scores.get("note", "27-point buy: scores 8-15. 14 costs 7, 15 costs 9.")), 11).modulate = Color(1, 1, 1, 0.6)

	if has_tab("Skills"):
		_build_skills(tabs)
	_build_look(tabs)


func _build_skills(tabs: TabContainer) -> void:
	var sk := ScrollContainer.new()
	sk.name = "Skills"
	tabs.add_child(sk)
	var skc := VBoxContainer.new()
	sk.add_child(skc)
	_skills_note = UIKit.label(skc, "", 11)
	var grid := GridContainer.new()
	grid.columns = 2
	skc.add_child(grid)
	var names: Array = Rules.ruleset.skills().keys()
	names.sort()
	for k in names:
		var b := CheckBox.new()
		b.text = "%s (%s)" % [Rules.pretty(k), str(Rules.ruleset.skills()[k]).to_upper()]
		b.add_theme_font_size_override("font_size", 11)
		b.toggled.connect(func(on):
			if on and k not in extra_skills:
				extra_skills.append(k)
			elif not on:
				extra_skills.erase(k)
			_refresh_skills())
		grid.add_child(b)
		_skill_boxes[k] = b


func _build_look(tabs: TabContainer) -> void:
	var lk := ScrollContainer.new()
	lk.name = "Look"
	tabs.add_child(lk)
	var lkc := VBoxContainer.new()
	lk.add_child(lkc)
	for slot in ["head", "ears", "horns", "tail", "hair", "shirt", "armor", "legs", "feet"]:
		_option_row(lkc, slot.capitalize(), slot)
	var pal: Dictionary = Appearance.catalogue().get("palettes", {})
	for pair in [["skin", "skin", "Skin"], ["hair", "hair", "Hair color"], ["horns", "horns", "Horn color"], ["cloth1", "cloth", "Shirt color"], ["cloth2", "cloth", "Legs and feet"], ["armor", "armor", "Armor tint"]]:
		var r := _swatches(lkc, pair[2], pair[0], pal.get(pair[1], []))
		if pair[0] == "skin":
			_skin_row = r


func _option_row(parent: Control, label: String, slot: String) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var l := UIKit.label(row, label)
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	l.custom_minimum_size.x = 90
	UIKit.button(row, "<", _cycle_option.bind(slot, -1), 28)
	var v := UIKit.label(row, "")
	v.autowrap_mode = TextServer.AUTOWRAP_OFF
	v.custom_minimum_size.x = 110
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_option_labels[slot] = v
	UIKit.button(row, ">", _cycle_option.bind(slot, 1), 28)


func _swatches(parent: Control, label: String, group: String, colors: Array) -> HBoxContainer:
	var l := UIKit.label(parent, label, 11)
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	parent.add_child(row)
	_fill_swatches(row, group, colors)
	return row


func _fill_swatches(row: HBoxContainer, group: String, colors: Array) -> void:
	for c in row.get_children():
		c.queue_free()
	for hex in colors:
		var b := Button.new()
		b.custom_minimum_size = Vector2(22, 18)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(str(hex))
		sb.set_border_width_all(1)
		sb.border_color = Color("#000000")
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", sb)
		b.add_theme_stylebox_override("pressed", sb)
		b.pressed.connect(_set_color.bind(group, str(hex)))
		row.add_child(b)


# --- Origin: background, its ability bonuses and feat, deity ---------------------------------

func _build_origin(tabs: TabContainer) -> void:
	var o := VBoxContainer.new()
	o.name = "Origin"
	tabs.add_child(o)
	UIKit.label(o, "Background")
	_bg_pick = OptionButton.new()
	for id in GameState.backgrounds_db:
		if not id.begins_with("_"):
			_bg_pick.add_item(str(GameState.backgrounds_db[id].get("name", id)))
			_bg_pick.set_item_metadata(_bg_pick.item_count - 1, id)
			if id == background:
				_bg_pick.select(_bg_pick.item_count - 1)
	_bg_pick.item_selected.connect(func(i): background = _bg_pick.get_item_metadata(i); _refresh_origin())
	o.add_child(_bg_pick)
	_bg_info = UIKit.label(o, "", 11)
	var r := HBoxContainer.new()
	o.add_child(r)
	UIKit.label(r, "+2 to").autowrap_mode = TextServer.AUTOWRAP_OFF
	_two_pick = OptionButton.new()
	_two_pick.item_selected.connect(func(i): bonus_two = _two_pick.get_item_metadata(i); _refresh_origin())
	r.add_child(_two_pick)
	UIKit.label(r, " +1 to").autowrap_mode = TextServer.AUTOWRAP_OFF
	_one_pick = OptionButton.new()
	_one_pick.item_selected.connect(func(i): bonus_one = _one_pick.get_item_metadata(i); _refresh_origin())
	r.add_child(_one_pick)
	_spread = CheckBox.new()
	_spread.text = "Instead, +1 to all three"
	_spread.toggled.connect(func(on): bonus_spread = on; _refresh_origin())
	o.add_child(_spread)
	UIKit.label(o, "Deity")
	_deity_pick = OptionButton.new()
	for id in GameState.deities_db:
		if not id.begins_with("_"):
			_deity_pick.add_item(str(GameState.deities_db[id].get("name", id)))
			_deity_pick.set_item_metadata(_deity_pick.item_count - 1, id)
	_deity_pick.item_selected.connect(func(i): deity = _deity_pick.get_item_metadata(i); _refresh_origin())
	o.add_child(_deity_pick)
	_deity_info = UIKit.label(o, "", 11)
	UIKit.label(o, "Gods are yours to write in data/deities.json.", 11).modulate = Color(1, 1, 1, 0.6)
	_refresh_origin()


func _refresh_origin() -> void:
	var b := bg()
	var allowed: Array = b.get("abilities", [])
	if bonus_two not in allowed and not allowed.is_empty():
		bonus_two = allowed[0]
	if (bonus_one not in allowed or bonus_one == bonus_two) and allowed.size() > 1:
		bonus_one = allowed[1] if allowed[0] == bonus_two else allowed[0]
	for pair in [[_two_pick, bonus_two], [_one_pick, bonus_one]]:
		var ob: OptionButton = pair[0]
		ob.clear()
		for st in allowed:
			ob.add_item(st.to_upper())
			ob.set_item_metadata(ob.item_count - 1, st)
			if st == pair[1]:
				ob.select(ob.item_count - 1)
		ob.disabled = bonus_spread
	var feat: Dictionary = GameState.feats_db.get(str(b.get("feat", "")), {})
	_bg_info.text = "Skills: %s\nOrigin feat: %s - %s\n%s" % [", ".join(b.get("skills", []).map(func(k): return Rules.pretty(k))),
		feat.get("name", "-"), feat.get("desc", ""), str(b.get("desc", ""))]
	for i in _deity_pick.item_count:
		if _deity_pick.get_item_metadata(i) == deity:
			_deity_pick.select(i)
	var d: Dictionary = GameState.deities_db.get(deity, {})
	_deity_info.text = ("Domains: %s\n" % ", ".join(d.get("domains", [])) if not d.get("domains", []).is_empty() else "") + str(d.get("desc", ""))
	_refresh_summary()


# --- Ruleset picks (PbtA: drive, gear...) ------------------------------------------------------

func _refresh_picks() -> void:
	if _picks_box == null:
		return
	for c in _picks_box.get_children():
		c.queue_free()
	for pk in Rules.ruleset.creator_picks(cls):
		var pid := str(pk.get("id", ""))
		var opts: Array = pk.get("options", [])
		if opts.is_empty():
			continue
		if not opts.any(func(o): return str(o.get("id", "")) == str(picks.get(pid, ""))):
			picks[pid] = str(opts[0].get("id", ""))
		UIKit.label(_picks_box, str(pk.get("label", pid)))
		var ob := OptionButton.new()
		for o in opts:
			ob.add_item(str(o.get("name", o.get("id", ""))))
			ob.set_item_metadata(ob.item_count - 1, str(o.get("id", "")))
			if str(o.get("id", "")) == str(picks[pid]):
				ob.select(ob.item_count - 1)
		_picks_box.add_child(ob)
		var info := UIKit.label(_picks_box, "", 11)
		var show := func():
			for o in opts:
				if str(o.get("id", "")) == str(picks[pid]):
					info.text = str(o.get("desc", ""))
		show.call()
		ob.item_selected.connect(func(i): picks[pid] = str(ob.get_item_metadata(i)); show.call(); _refresh_summary())
