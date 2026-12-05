class_name FateRollPicker
extends CanvasLayer
## Fate roll screen for dialogue checks (RulesetFate.check_def). Roll 4dF + approach (+ stunt); then invoke
## aspects (1 fate point each: +2, or reroll the dice) and confirm. Test runs (auto) invoke only what turns a
## miss into a success and confirm at once.

signal picked(result: Dictionary)

static var auto := false

var rs: RulesetFate
var unit
var what := ""
var dc := 10
var adv := false
var _r: Dictionary = {}
var _info: Label
var _aspect_box: VBoxContainer
var _ok_btn: Button


func pick(u, check_id: String, difficulty: int, advantage: bool) -> Dictionary:
	rs = Rules.ruleset as RulesetFate
	unit = u
	what = rs.approach_for(check_id)
	dc = difficulty
	adv = advantage
	layer = 30
	_r = rs.roll_for(u, what, "", advantage)
	if auto:
		rs.auto_invoke(u, _r, dc)
		_confirm.call_deferred()
	else:
		_build()
	return await picked


func _build() -> void:
	Audio.sfx("dice")
	var col := UIKit.panel(self, Vector2(440, 300))
	UIKit.title(col, "%s - %s (%s)" % [unit.display_name, what.capitalize(), rs.dc_text(dc)], 14)
	_info = UIKit.label(col, "", 11)
	UIKit.label(col, "Invoke an aspect (1 fate point): +2, or reroll")
	_aspect_box = VBoxContainer.new()
	col.add_child(_aspect_box)
	_ok_btn = UIKit.button(col, "Confirm", _confirm, 100)
	_refresh()


func _refresh() -> void:
	var res := rs.finish(unit, _r, dc)
	_info.text = "%s\n%s   (fate points %d)" % [str(res["detail"]), rs.result_text(res), rs.fate_points(unit)]
	for c in _aspect_box.get_children():
		c.queue_free()
	for a in rs.aspects_of(unit):
		var row := HBoxContainer.new()
		_aspect_box.add_child(row)
		var used: bool = a in _r["invokes"]
		var can: bool = rs.fate_points(unit) > 0 and not used
		UIKit.label(row, str(a), 11).custom_minimum_size.x = 200
		UIKit.button(row, "+2", func(): rs.invoke(unit, _r, str(a)); _refresh(), 50).disabled = not can
		UIKit.button(row, "Reroll", func(): rs.reroll(unit, _r, str(a)); _refresh(), 70).disabled = not can


func _confirm() -> void:
	picked.emit(rs.finish(unit, _r, dc))
