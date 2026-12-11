class_name FateCreator
extends Control
## Fate hero creation (Ruleset.ui_path("creator") under Fate): name, archetype of the pack in play (its stunts and
## abilities), the approach rating array (swap two), three free aspects (high concept, trouble, one more) beside the
## archetype's power aspects, and a live preview. The hero looks like the archetype's sample hero. The rules live in
## CustomFateCore (scripts/rulesets/custom/fate_core.gd); this is only the form (the 5e creator, scripts/character_creator.gd, is untouched).

const GAME := "res://scenes/main.tscn"
const TITLE := "res://scenes/title.tscn"

var rs: CustomFateCore
var archetype := ""
var approaches: Dictionary = {}   # approach -> rating
var aspect_names: Array = ["[PLACEHOLDER] High Concept", "[PLACEHOLDER] Trouble", "[PLACEHOLDER] Aspect"]

var _name: LineEdit
var _arch_pick: OptionButton
var _arch_info: Label
var _ap_buttons: Dictionary = {}
var _swap_from := ""
var _preview: Label
var _summary: Label


func _ready() -> void:
	rs = CustomFateCore.find()
	var pk: Dictionary = rs.pack()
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
	var lscroll := ScrollContainer.new()   # fits the 640x480 frame: the column scrolls, the approach grid is 2 wide
	lscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lscroll.custom_minimum_size = Vector2(230, 0)
	root.add_child(lscroll)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lscroll.add_child(left)
	var title_row := HBoxContainer.new()   # title + "?" (the ruleset's plain-language guide, data "help")
	left.add_child(title_row)
	UIKit.title(title_row, "New hero (%s)" % str(pk.get("name", "Fate")))
	UIKit.help_button(title_row, self, "How %s works" % rs.display_name(), rs.help_text())
	UIKit.label(left, "Name")
	_name = LineEdit.new()
	_name.text = "[PLACEHOLDER]"
	_name.text_changed.connect(func(_t): refresh())
	left.add_child(_name)
	UIKit.label(left, "Archetype")
	_arch_pick = OptionButton.new()
	_arch_pick.clip_text = true
	_arch_pick.fit_to_longest_item = false
	for a in pk.get("archetypes", {}):
		_arch_pick.add_item(str(pk["archetypes"][a].get("name", a)))
		_arch_pick.set_item_metadata(_arch_pick.item_count - 1, a)
	_arch_pick.item_selected.connect(func(i): set_archetype(str(_arch_pick.get_item_metadata(i))))
	left.add_child(_arch_pick)
	_arch_info = UIKit.label(left, "", 11)
	_summary = UIKit.label(left, "", 11)
	var brow := HBoxContainer.new()
	left.add_child(brow)
	UIKit.button(brow, "Back", func(): get_tree().change_scene_to_file(TITLE), 80)
	UIKit.button(brow, "Begin", begin, 110)

	var rscroll := ScrollContainer.new()
	rscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rscroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(rscroll)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rscroll.add_child(right)
	UIKit.label(right, "Approaches (click two to swap ratings)")
	var g := GridContainer.new()
	g.columns = 2
	right.add_child(g)
	for ap in rs.approaches():
		_ap_buttons[ap] = UIKit.button(g, "", _swap.bind(ap), 140)
	UIKit.label(right, "Aspects (high concept, trouble, one more; the archetype's powers are aspects too)")
	for i in 3:
		var le := LineEdit.new()
		le.text = aspect_names[i]
		le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		le.text_changed.connect(func(txt): aspect_names[i] = txt; refresh())
		right.add_child(le)
	_preview = UIKit.label(right, "", 11)
	set_archetype(str(_arch_pick.get_item_metadata(0)) if _arch_pick.item_count > 0 else "")


func arch() -> Dictionary:
	return rs.pack().get("archetypes", {}).get(archetype, {})


func set_archetype(a: String) -> void:
	archetype = a
	var ad := arch()
	var arr: Array = rs.pack().get("approach_array", [3, 2, 2, 1, 1, 0])
	var order: Array = ad.get("approach_order", rs.approaches())
	approaches = {}
	for i in order.size():
		approaches[str(order[i])] = int(arr[i])
	if _arch_pick:
		for i in _arch_pick.item_count:
			if _arch_pick.get_item_metadata(i) == a:
				_arch_pick.select(i)
	refresh()


func _swap(ap: String) -> void:
	if _swap_from == "":
		_swap_from = ap
	else:
		var d: int = int(approaches[_swap_from])
		approaches[_swap_from] = approaches[ap]
		approaches[ap] = d
		_swap_from = ""
	refresh()


func refresh() -> void:
	if _preview == null:
		return
	var ad := arch()
	_arch_info.text = "Stunts: %s\nAbilities: %s\nStress %d\n%s" % [
		", ".join(ad.get("stunts", []).map(func(k): return rs.stunt_name(str(k)))),
		", ".join(ad.get("abilities", []).map(func(k): return str(GameState.abilities_db.get(k, {}).get("name", k)))),
		int(ad.get("stress", 6)), str(ad.get("desc", ""))]
	for ap in _ap_buttons:
		var b: Button = _ap_buttons[ap]
		b.text = "%s%s %s" % ["> " if ap == _swap_from else "", str(ap).capitalize(), rs.dc_text(int(approaches.get(ap, 0)))]
	_preview.text = "Aspects: " + "; ".join(make_def()["fate"]["aspects"])
	_summary.text = "%s the %s\nStress %d   Fate points %d" % [_name.text if _name.text != "" else "Hero", str(ad.get("name", archetype)),
		int(ad.get("stress", 6)), int(rs.pack().get("refresh", 3))]


## The finished units.json-style entry for the player.
func make_def() -> Dictionary:
	var ad := arch()
	var asp: Array = []
	for i in 3:
		var n := str(aspect_names[i]).strip_edges()
		asp.append(n if n != "" else "Aspect %d" % (i + 1))
	asp.append_array(ad.get("aspects", []))
	var sample: Dictionary = GameState.units_db.get(str(ad.get("unit", "")), {})
	var look: Dictionary = sample.get("appearance", Appearance.default_look()).duplicate(true)
	var nm: String = _name.text.strip_edges() if _name else ""
	return {"name": nm if nm != "" else "Hero", "class": str(ad.get("unit", "")), "level": 1,
		"hp": int(ad.get("stress", 6)), "ac": 10, "speed": 9.0, "color": str(sample.get("color", "#e8d27a")),
		"abilities": ad.get("abilities", []).duplicate(), "appearance": look,
		"species": str(sample.get("species", "human")), "stats": approaches.duplicate(),
		"fate": {"archetype": archetype, "approaches": approaches.duplicate(), "aspects": asp,
			"stunts": ad.get("stunts", []).duplicate(), "refresh": int(rs.pack().get("refresh", 3))}}


func begin() -> void:
	var def := make_def()
	GameState.reset()
	GameState.set_player(def)
	get_tree().change_scene_to_file(GAME)
