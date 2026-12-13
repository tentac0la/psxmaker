extends CanvasLayer
## Custom systems' level up (Ruleset.ui_path("level_up")): gain the next level when XP allows, then spend the
## grants advancement.per_level gives (stat points, skill ranks, picks from advancement.pick_list) one at a time.

signal done

var unit
var _title: Label
var _body: Label
var _advance: Button
var _rows: Dictionary = {}   # kind -> [row, OptionButton]


func _ready() -> void:
	layer = 25
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	var col := UIKit.panel(self, Vector2(440, 320))
	_title = UIKit.title(col, "", 14)
	_body = UIKit.label(col, "", 11)
	_advance = UIKit.button(col, "Gain a level", func():
		if (Rules.ruleset as RulesetCustom).advance(unit):
			Audio.slot("level_up")
		open(unit), 160)
	for kind in ["stat_points", "skill_ranks", "picks"]:
		var row := HBoxContainer.new()
		col.add_child(row)
		UIKit.label(row, {"stat_points": "Raise stat", "skill_ranks": "Add rank", "picks": "Pick"}[kind]).custom_minimum_size.x = 90
		var ob := OptionButton.new()
		ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(ob)
		UIKit.button(row, "Spend", func(): _spend(kind), 70)
		_rows[kind] = [row, ob]
	var brow := HBoxContainer.new()   # advancement.purchase: spend XP on a new pick or an upgrade
	col.add_child(brow)
	UIKit.label(brow, "Spend XP").custom_minimum_size.x = 90
	var bob := OptionButton.new()
	bob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brow.add_child(bob)
	UIKit.button(brow, "Buy", func():
		if bob.selected >= 0:
			var p: Array = bob.get_item_metadata(bob.selected)
			if (Rules.ruleset as RulesetCustom).buy(unit, str(p[0]), str(p[1]), int(p[2])):
				Audio.slot("level_up")
			open(unit), 70)
	_rows["buy"] = [brow, bob]
	UIKit.button(col, "Close", func(): visible = false; done.emit(), 70)


func open(u) -> void:
	unit = u
	var rs := Rules.ruleset as RulesetCustom
	var g := rs.unspent(u)
	_title.text = "%s - level %d" % [u.display_name, u.level]
	_body.text = "\n".join(rs.sheet_lines(u))
	_advance.visible = rs.xp_reached(u)
	var buys: Array = rs.purchases(u)
	_rows["buy"][0].visible = not buys.is_empty()
	_rows["buy"][1].clear()
	for p in buys:
		_rows["buy"][1].add_item("%s - %d XP left" % [p[3], rs.xp_available(u)])
		_rows["buy"][1].set_item_metadata(_rows["buy"][1].item_count - 1, p)
	for kind in _rows:
		if kind == "buy":
			continue
		var row: HBoxContainer = _rows[kind][0]
		var ob: OptionButton = _rows[kind][1]
		row.visible = int(g.get(kind, 0)) > 0
		ob.clear()
		for o in options(u, kind):
			ob.add_item("%s (%d left)" % [o[1], int(g.get(kind, 0))])
			ob.set_item_metadata(ob.item_count - 1, o[0])
	visible = true


## [[id, label]] a grant of `kind` can go to.
static func options(u, kind: String) -> Array:
	var rs := Rules.ruleset as RulesetCustom
	var out: Array = []
	match kind:
		"stat_points":
			for s in rs._list("stats"):
				if rs.stat_value(u, str(s["id"])) < int(s.get("max", 99)):
					out.append([str(s["id"]), "%s %d" % [s.get("name", s["id"]), rs.stat_value(u, str(s["id"]))]])
		"skill_ranks":
			for s in rs._list("skills"):
				out.append([str(s["id"]), "%s %d" % [s.get("name", s["id"]), int(u.rs.get("skill_ranks", {}).get(s["id"], 0))]])
		"picks":
			for e in rs.pick_list(str(rs._adv().get("pick_list", ""))).get("entries", []):
				if not str(e.get("id", "")) in u.rs.get("picks", []):
					out.append([str(e["id"]), str(e.get("name", e["id"]))])
	return out


func _spend(kind: String) -> void:
	var ob: OptionButton = _rows[kind][1]
	if ob.selected < 0:
		return
	if (Rules.ruleset as RulesetCustom).spend_grant(unit, kind, str(ob.get_item_metadata(ob.selected))):
		Audio.sfx("blip")
	open(unit)
