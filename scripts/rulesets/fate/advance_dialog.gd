extends CanvasLayer
## Fate milestone (Ruleset.ui_path("level_up")): spend growth to raise an approach by one or learn a stunt.

signal done

var unit
var _title: Label
var _body: Label
var _ap: OptionButton
var _stunt: OptionButton
var _col: VBoxContainer


func _ready() -> void:
	layer = 25
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_col = UIKit.panel(self, Vector2(420, 280))
	_title = UIKit.title(_col, "", 14)
	_body = UIKit.label(_col, "", 11)
	UIKit.label(_col, "Approach")
	_ap = OptionButton.new()
	_col.add_child(_ap)
	UIKit.button(_col, "Raise approach +1", func(): _apply("approach"), 160)
	UIKit.label(_col, "Stunt")
	_stunt = OptionButton.new()
	_col.add_child(_stunt)
	UIKit.button(_col, "Learn stunt", func(): _apply("stunt"), 160)
	UIKit.button(_col, "Close", func(): visible = false; done.emit(), 70)


func open(u) -> void:
	unit = u
	var rs := Rules.ruleset as RulesetFate
	_title.text = "%s - growth %d" % [u.display_name, rs.growth(u)]
	_body.text = "\n".join(rs.sheet_lines(u))
	_ap.clear()
	for a in rs.fate_block(u).get("approaches", {}):
		_ap.add_item("%s %+d" % [str(a).capitalize(), rs.rating(u, str(a))])
		_ap.set_item_metadata(_ap.item_count - 1, a)
	_stunt.clear()
	var tab := rs.stunt_table()
	for sid in tab:
		if sid not in rs.stunts_of(u):
			_stunt.add_item(str(tab[sid].get("name", sid)))
			_stunt.set_item_metadata(_stunt.item_count - 1, sid)
	visible = true


func _apply(kind: String) -> void:
	var rs := Rules.ruleset as RulesetFate
	var opt: OptionButton = _ap if kind == "approach" else _stunt
	var what := str(opt.get_item_metadata(opt.selected)) if opt.selected >= 0 else ""
	if rs.advance(unit, kind, what):
		Audio.sfx("blip")
	open(unit)
