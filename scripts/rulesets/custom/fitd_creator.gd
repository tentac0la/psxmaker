extends Control
## Forged in the Dark character creation (CustomFitdCore.ui_path("creator")): name, playbook, a special ability,
## a vice, a crew type and the starting action dots. The rules live in the ruleset (build_character,
## creation_dots_used); this is only the form. The 5e creator (scripts/character_creator.gd) is untouched.

const GAME := "res://scenes/main.tscn"
const TITLE := "res://scenes/title.tscn"

var rs: CustomFitdCore
var playbook := ""
var dots: Dictionary = {}      # action -> dots
var special := ""
var vice := "hunger"
var crew := ""

var _name: LineEdit
var _info: Label
var _special_pick: OptionButton
var _crew_info: Label
var _left: Label
var _rows: Dictionary = {}     # action -> Label
var _summary: Label
var _begin: Button


func _ready() -> void:
	rs = CustomFitdCore.find()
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
	# both columns scroll and share the width: long pick-list text used to widen the left one until the
	# right one was a few pixels wide and its wrapping labels drew one letter per row
	var lscroll := ScrollContainer.new()
	lscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lscroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lscroll.size_flags_stretch_ratio = 1.4
	root.add_child(lscroll)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lscroll.add_child(left)
	var title_row := HBoxContainer.new()   # title + "?" (the ruleset's plain-language guide, data "help")
	left.add_child(title_row)
	UIKit.title(title_row, "New character (Forged in the Dark)")
	UIKit.help_button(title_row, self, "How %s works" % rs.display_name(), rs.help_text())
	UIKit.label(left, "Name")
	_name = LineEdit.new()
	_name.text = "[PLACEHOLDER]"
	_name.text_changed.connect(func(_t): _refresh())
	left.add_child(_name)
	UIKit.label(left, "Playbook")
	var pick := _picker()
	var pbs: Dictionary = rs.class_table()
	for pid in pbs:
		pick.add_item(str(pbs[pid].get("name", pid)))
		pick.set_item_metadata(pick.item_count - 1, pid)
	pick.item_selected.connect(func(i): pick_playbook(str(pick.get_item_metadata(i))))
	left.add_child(pick)
	_info = UIKit.label(left, "", 11)
	UIKit.label(left, "Special ability")
	_special_pick = _picker()
	_special_pick.item_selected.connect(func(i): special = str(_special_pick.get_item_metadata(i)); _refresh())
	left.add_child(_special_pick)
	UIKit.label(left, "Vice")
	var vp := _picker()
	for v in rs.vices():
		vp.add_item(str(v).capitalize())
		vp.set_item_metadata(vp.item_count - 1, v)
	vp.item_selected.connect(func(i): vice = str(vp.get_item_metadata(i)))
	left.add_child(vp)
	UIKit.label(left, "Crew type")
	var cp := _picker()
	var crews: Dictionary = rs.t("crews")
	for cid in crews:
		if not str(cid).begins_with("_"):
			cp.add_item(str(crews[cid].get("name", cid)))
			cp.set_item_metadata(cp.item_count - 1, cid)
	cp.item_selected.connect(func(i): pick_crew(str(cp.get_item_metadata(i))))
	left.add_child(cp)
	_crew_info = UIKit.label(left, "", 11)
	_summary = UIKit.label(left, "", 11)
	var brow := HBoxContainer.new()
	left.add_child(brow)
	UIKit.button(brow, "Back", func(): get_tree().change_scene_to_file(TITLE), 80)
	_begin = UIKit.button(brow, "Begin", begin, 110)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.custom_minimum_size.x = 220
	root.add_child(right)
	_left = UIKit.label(right, "", 12)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)
	for a in rs.stats():
		UIKit.label(box, str(a).to_upper(), 11)
		for act in rs.attributes()[a]:
			var row := HBoxContainer.new()
			box.add_child(row)
			UIKit.button(row, "-", change.bind(str(act), -1), 28)
			UIKit.button(row, "+", change.bind(str(act), 1), 28)
			var rl := UIKit.label(row, "")
			rl.autowrap_mode = TextServer.AUTOWRAP_OFF   # "Hunt  ●●○" never needs wrapping; wrapping in a row squeezes it to one letter
			rl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_rows[str(act)] = rl
	if cp.item_count > 0:
		pick_crew(str(cp.get_item_metadata(0)))
	if pick.item_count > 0:
		pick_playbook(str(pick.get_item_metadata(0)))


## A pick list that clips long entries instead of stretching the column.
func _picker() -> OptionButton:
	var o := OptionButton.new()
	o.clip_text = true
	o.fit_to_longest_item = false
	o.custom_minimum_size.x = 120
	return o


func pick_crew(cid: String) -> void:
	crew = cid
	var cd: Dictionary = rs.t("crews").get(cid, {})
	if _crew_info:
		_crew_info.text = "%s\n%s" % [cd.get("desc", ""), cd.get("ability", "")]


func pick_playbook(pid: String) -> void:
	playbook = pid
	var pb: Dictionary = rs.class_table().get(pid, {})
	dots = pb.get("dots", {}).duplicate()
	if _info:
		var dots: Dictionary = pb.get("dots", {})
		var parts: Array = dots.keys().map(func(k): return "%s %s" % [str(k).capitalize(), "*".repeat(int(dots[k]))])
		_info.text = "%s\nStarting dots: %s\nXP: %s" % [pb.get("desc", ""), ", ".join(parts), pb.get("xp", "")]
	if _special_pick:
		_special_pick.clear()
		for sid in pb.get("specials", {}):
			_special_pick.add_item("%s - %s" % [pb["specials"][sid].get("name", sid), pb["specials"][sid].get("desc", "")])
			_special_pick.set_item_metadata(_special_pick.item_count - 1, sid)
	special = str(_special_pick.get_item_metadata(0)) if _special_pick and _special_pick.item_count > 0 else ""
	_refresh()


## +1 / -1 on an action, within the playbook's own dots and the creation limits.
func change(act: String, d: int) -> bool:
	var base_dots: int = int(rs.class_table().get(playbook, {}).get("dots", {}).get(act, 0))
	var v: int = int(dots.get(act, 0)) + d
	if v < base_dots or v > int(rs.r().get("max_creation_dots", 2)):
		return false
	if d > 0 and rs.creation_dots_used(dots) >= int(rs.r().get("creation_dots", 7)):
		return false
	dots[act] = v
	_refresh()
	return true


func dots_left() -> int:
	return int(rs.r().get("creation_dots", 7)) - rs.creation_dots_used(dots)


func _refresh() -> void:
	if _left == null:
		return
	for act in _rows:
		var n: int = int(dots.get(act, 0))
		_rows[act].text = "%s  %s" % [str(act).capitalize(), "*".repeat(n) if n > 0 else "-"]
	_left.text = "Action dots: %d of %d placed (max %d per action at creation)" % [rs.creation_dots_used(dots),
		int(rs.r().get("creation_dots", 7)), int(rs.r().get("max_creation_dots", 2))]
	_begin.disabled = dots_left() != 0
	_summary.text = "" if dots_left() == 0 else "(place %d more action dots)" % dots_left()


func build() -> Dictionary:
	return rs.build_character(_name.text if _name else "Hero", playbook, dots, special, vice)


## Test helper: fill the remaining dots (lowest-first within the limits) and return the definition.
func auto_build(pid: String) -> Dictionary:
	pick_playbook(pid)
	var guard := 0
	while dots_left() > 0 and guard < 200:
		for act in rs.actions():
			if dots_left() > 0:
				change(str(act), 1)
		guard += 1
	return build()


func begin() -> void:
	var def := build()
	GameState.reset()
	GameState.set_player(def)
	GameState.set_flag("fitd_crew", crew)
	get_tree().change_scene_to_file(GAME)
