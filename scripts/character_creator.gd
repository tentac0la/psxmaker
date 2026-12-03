extends Control
## Character creator: identity, class, point-buy abilities, extra skills, and look
## (stacked LPC layers with live, animated preview). "Begin" stores the result in
## GameState.player_def and starts the game. The player takes the place of the
## companion who shares their class (see GameState.party_ids()).

const GAME := "res://scenes/main.tscn"
const TITLE := "res://scenes/title.tscn"
const POINTS := 27
const COST := {8: 0, 9: 1, 10: 2, 11: 3, 12: 4, 13: 5, 14: 7, 15: 9}
const EXTRA_SKILLS := 2
## Point-buy spreads per class (27 points each), used by "Recommended".
const PRESETS := {
	"fighter": {"str": 15, "dex": 13, "con": 14, "int": 8, "wis": 12, "cha": 10},
	"ranger": {"str": 10, "dex": 15, "con": 14, "int": 8, "wis": 13, "cha": 12},
	"wizard": {"str": 8, "dex": 14, "con": 14, "int": 15, "wis": 12, "cha": 10},
	"cleric": {"str": 13, "dex": 10, "con": 14, "int": 8, "wis": 15, "cha": 12},
}
const DIRS := ["down", "left", "up", "right"]
const PREVIEW_ANIMS := ["idle", "walk", "slash", "spellcast"]

var look: Dictionary = {}
var stats: Dictionary = {}
var cls := "fighter"
var extra_skills: Array = []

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
var _species_info: Label
var _skin_row: HBoxContainer


func _ready() -> void:
	look = Appearance.default_look()
	cls = "fighter"
	stats = PRESETS[cls].duplicate()
	_build()
	_refresh_all()


# --- Rules ---------------------------------------------------------------------------

func points_left() -> int:
	var used := 0
	for st in Unit.STATS:
		used += int(COST[int(stats[st])])
	return POINTS - used


func class_skills() -> Array:
	return GameState.classes_db.get(cls, {}).get("skills", [])


## The finished character as a units.json-style entry.
func build_def() -> Dictionary:
	var companion: Dictionary = GameState.units_db.get(cls, {})
	var nm := _name.text.strip_edges()
	return {
		"name": nm if nm != "" else "Hero", "class": cls, "level": 1, "stats": stats.duplicate(),
		"skills": extra_skills.duplicate(), "ac": 10, "color": "#e8d27a",
		"equipment": companion.get("equipment", {}).duplicate(), "appearance": look.duplicate(true),
		"species": str(look.get("species", "human")),
		"speed": float(Appearance.species(str(look.get("species", ""))).get("speed", 9.0)),
		"resists": Appearance.species(str(look.get("species", ""))).get("resists", []).duplicate(),
	}


func begin() -> void:
	GameState.reset()
	GameState.set_player(build_def())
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
	var c: Dictionary = GameState.classes_db.get(cls, {})
	_class_info.text = "Hit die d%d   Saves: %s\nSkills: %s\nSpellcasting: %s" % [int(c.get("hit_die", 8)),
		", ".join(c.get("saves", [])).to_upper(), ", ".join(c.get("skills", []).map(func(k): return Rules.pretty(k))),
		str(c.get("spell_stat", "")).to_upper() if str(c.get("spell_stat", "")) != "" else "none"]
	_refresh_summary()


func _refresh_stats() -> void:
	for st in Unit.STATS:
		var v := int(stats[st])
		_stat_labels[st].text = "%s  %2d  (%+d)   cost %d" % [st.to_upper(), v, Rules.mod(v), int(COST[v])]
	_points_label.text = "Points left: %d / %d" % [points_left(), POINTS]
	_refresh_summary()


func _refresh_skills() -> void:
	var cs := class_skills()
	extra_skills = extra_skills.filter(func(k): return k not in cs)
	for k in _skill_boxes:
		var b: CheckBox = _skill_boxes[k]
		b.set_pressed_no_signal(k in cs or k in extra_skills)
		b.disabled = k in cs or (k not in extra_skills and extra_skills.size() >= EXTRA_SKILLS)
	_skills_note.text = "Class skills are fixed. Pick %d more (%d chosen)." % [EXTRA_SKILLS, extra_skills.size()]
	_refresh_summary()


func _refresh_summary() -> void:
	if _summary == null:
		return
	var ok := points_left() >= 0
	_begin.disabled = not ok
	_summary.text = "%s the %s   HP %d   %s" % [_name.text if _name.text != "" else "Hero",
		GameState.classes_db.get(cls, {}).get("name", cls),
		int(GameState.classes_db.get(cls, {}).get("hit_die", 8)) + Rules.mod(int(stats["con"])),
		"" if ok else "(too many points spent)"]


func _change_stat(st: String, d: int) -> void:
	var v := int(stats[st]) + d
	if v < 8 or v > 15:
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
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 200
	root.add_child(left)
	UIKit.title(left, "New character")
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
	for c in GameState.classes_db:
		if not c.begins_with("_"):
			_class_pick.add_item(str(GameState.classes_db[c].get("name", c)))
			_class_pick.set_item_metadata(_class_pick.item_count - 1, c)
	_class_pick.item_selected.connect(func(i):
		cls = _class_pick.get_item_metadata(i)
		stats = PRESETS.get(cls, stats).duplicate()
		_refresh_stats()
		_refresh_skills()
		_refresh_class())
	idt.add_child(_class_pick)
	_class_info = UIKit.label(idt, "", 11)
	UIKit.label(idt, "Your character replaces the companion of the same class.", 11).modulate = Color(1, 1, 1, 0.6)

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
	UIKit.button(ab, "Recommended for class", func(): stats = PRESETS.get(cls, stats).duplicate(); _refresh_stats())
	UIKit.label(ab, "27-point buy: scores 8-15. 14 costs 7, 15 costs 9.", 11).modulate = Color(1, 1, 1, 0.6)

	var sk := ScrollContainer.new()
	sk.name = "Skills"
	tabs.add_child(sk)
	var skc := VBoxContainer.new()
	sk.add_child(skc)
	_skills_note = UIKit.label(skc, "", 11)
	var grid := GridContainer.new()
	grid.columns = 2
	skc.add_child(grid)
	var names: Array = Rules.data.get("skills", {}).keys()
	names.sort()
	for k in names:
		var b := CheckBox.new()
		b.text = "%s (%s)" % [Rules.pretty(k), str(Rules.data["skills"][k]).to_upper()]
		b.add_theme_font_size_override("font_size", 11)
		b.toggled.connect(func(on):
			if on and k not in extra_skills:
				extra_skills.append(k)
			elif not on:
				extra_skills.erase(k)
			_refresh_skills())
		grid.add_child(b)
		_skill_boxes[k] = b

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
