extends Control
## BRP character creation (Ruleset.ui_path("creator") under BRP): roll the seven characteristics,
## pick a profession, spend profession points on its skills and personal points (INT x 10) on any.
## The rules live in CustomPercentile (scripts/rulesets/custom/percentile.gd: roll_characteristics, professions,
## skill_points, build_character), the custom ruleset's percentile family;
## this is only the form. The 5e creator (scripts/character_creator.gd) is untouched.

const GAME := "res://scenes/main.tscn"
const TITLE := "res://scenes/title.tscn"

var rs: CustomPercentile
var _rows := {}          # skill id -> {label, name, prof}
var _rows_prof := "\u0000"
var stats: Dictionary = {}
var prof := ""
var alloc: Dictionary = {}        # skill -> points spent
var spent_prof := 0
var spent_personal := 0

var _name: LineEdit
var _stats_label: Label
var _prof_pick: OptionButton
var _points: Label
var _skills_box: VBoxContainer
var _derived: Label


func _ready() -> void:
	var cr := Rules.ruleset as RulesetCustom
	if cr == null or cr.family() != "percentile":
		cr = RulesetCustom.new()
		cr.use_system("brp")
	rs = cr._pc
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color("#0c0c14")
	UIKit.backdrop(bg)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var root := HBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 16)
	add_child(root)
	var lscroll := ScrollContainer.new()   # small screens: the column scrolls instead of running off the bottom
	lscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lscroll.custom_minimum_size = Vector2(250, 0)
	root.add_child(lscroll)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lscroll.add_child(left)
	var title_row := HBoxContainer.new()   # title + "?" (the ruleset's plain-language guide, data "help")
	left.add_child(title_row)
	UIKit.title(title_row, "New investigator (BRP)")
	UIKit.help_button(title_row, self, "How %s works" % rs.display_name(), rs.help_text())
	UIKit.label(left, "Name")
	_name = LineEdit.new()
	_name.text = "[PLACEHOLDER]"
	left.add_child(_name)
	_stats_label = UIKit.label(left, "", 12)
	UIKit.button(left, "Roll characteristics", reroll)
	_derived = UIKit.label(left, "", 11)
	UIKit.label(left, "Profession")
	_prof_pick = OptionButton.new()
	for pid in rs.professions():
		_prof_pick.add_item(str(rs.professions()[pid].get("name", pid)))
		_prof_pick.set_item_metadata(_prof_pick.item_count - 1, pid)
	_prof_pick.item_selected.connect(func(i): pick_profession(str(_prof_pick.get_item_metadata(i))))
	left.add_child(_prof_pick)
	var brow := HBoxContainer.new()
	left.add_child(brow)
	UIKit.button(brow, "Back", func(): get_tree().change_scene_to_file(TITLE), 80)
	UIKit.button(brow, "Begin", begin, 110)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(right)
	_points = UIKit.label(right, "", 12)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(scroll)
	_skills_box = VBoxContainer.new()
	_skills_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_skills_box)
	reroll()
	if _prof_pick.item_count > 0:
		pick_profession(str(_prof_pick.get_item_metadata(0)))


func reroll() -> void:
	stats = rs.roll_characteristics()
	_clear_alloc()


func pick_profession(pid: String) -> void:
	prof = pid
	_clear_alloc()


func _clear_alloc() -> void:
	alloc = {}
	spent_prof = 0
	spent_personal = 0
	_refresh()


func pools() -> Dictionary:
	var p := rs.skill_points(stats)
	return {"profession": int(p["profession"]) - spent_prof, "personal": int(p["personal"]) - spent_personal}


func is_prof_skill(sk: String) -> bool:
	return sk in rs.professions().get(prof, {}).get("skills", [])


## +step (or -step) on a skill: profession points first for its own skills, then personal points.
func change(sk: String, dir: int) -> bool:
	var step := int(rs.creation().get("step", 5))
	var cap := int(rs.creation().get("skill_cap", 75))
	var left := pools()
	var cur := int(alloc.get(sk, 0))
	if dir > 0:
		if rs.base_for(stats, sk) + cur + step > cap:
			return false
		if is_prof_skill(sk) and int(left["profession"]) >= step:
			spent_prof += step
		elif int(left["personal"]) >= step:
			spent_personal += step
		else:
			return false
		alloc[sk] = cur + step
	else:
		if cur < step:
			return false
		if spent_personal >= step:   # give back personal points first
			spent_personal -= step
		else:
			spent_prof -= step
		alloc[sk] = cur - step
	_refresh()
	return true


func _refresh() -> void:
	if _stats_label == null:
		return
	var parts: Array = []
	for ch in rs.characteristics():
		parts.append("%s %d" % [str(ch).to_upper(), int(stats.get(ch, 0))])
	_stats_label.text = "  ".join(parts.slice(0, 4)) + "\n" + "  ".join(parts.slice(4))
	var hp := ceili((int(stats.get("con", 10)) + int(stats.get("siz", 10))) / 2.0)
	_derived.text = "HP %d   SAN %d   Damage bonus %s" % [hp, mini(int(stats.get("pow", 10)) * 5, 99), "computed in play"]
	var left := pools()
	_points.text = "Profession points left %d   Personal points (INT x10) left %d" % [left["profession"], left["personal"]]
	# Rows are built once per profession and only their numbers change afterwards: rebuilding ~60
	# rows of buttons on every +/- click made the creator lag.
	if _rows_prof != prof or _rows.is_empty():
		for c in _skills_box.get_children():
			c.queue_free()
		_rows.clear()
		_rows_prof = prof
		var ids: Array = rs.skill_table().keys()
		ids.sort_custom(func(a, b): return (str(int(not is_prof_skill(a))) + a) < (str(int(not is_prof_skill(b))) + b))   # profession skills first
		for sk in ids:
			if sk == "bite":
				continue
			var row := HBoxContainer.new()
			_skills_box.add_child(row)
			UIKit.button(row, "-", change.bind(sk, -1), 28)
			UIKit.button(row, "+", change.bind(sk, 1), 28)
			_rows[sk] = {"label": UIKit.label(row, ""), "name": rs.check_label(sk), "prof": is_prof_skill(sk)}
	for sk in _rows:
		var r: Dictionary = _rows[sk]
		(r["label"] as Label).text = "%s%s  %d%%" % ["* " if r["prof"] else "  ", r["name"], rs.base_for(stats, sk) + int(alloc.get(sk, 0))]


func build() -> Dictionary:
	return rs.build_character(_name.text if _name else "[PLACEHOLDER]", stats, prof, alloc)


## Test helper: spend every point on the profession's skills in turn, return the definition.
func auto_build(pid: String) -> Dictionary:
	pick_profession(pid)
	var sks: Array = rs.professions()[pid].get("skills", [])
	var guard := 0
	while guard < 400 and (int(pools()["profession"]) > 0 or int(pools()["personal"]) > 0):
		var any := false
		for sk in sks:
			any = change(str(sk), 1) or any
		guard += 1
		if not any:
			break
	return build()


func begin() -> void:
	var def := build()
	GameState.reset()
	GameState.set_player(def)
	get_tree().change_scene_to_file(GAME)
