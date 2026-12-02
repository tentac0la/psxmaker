class_name DevOverlay
extends CanvasLayer
## F1: developer tools for testing branches. Not for players: remove the F1 binding
## (or gate it behind OS.is_debug_build()) before shipping.
##   Flags: list, set "name=value" (true/false/number/text), evaluate a condition.
##   Party: +XP, heal, +gold.   Rules: shove mode toggle.   Clash: fire one now.   Rooms: jump.

var main
var _flags: ItemList
var _set_edit: LineEdit
var _eval_edit: LineEdit
var _eval_out: Label
var _shove_btn: Button
var _clash_pick: OptionButton
var _room_pick: OptionButton
var _note: Label


func _ready() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_build()


func toggle() -> void:
	visible = not visible
	if visible:
		refresh()


func refresh() -> void:
	_flags.clear()
	var keys: Array = GameState.flags.keys()
	keys.sort()
	for k in keys:
		_flags.add_item("%s = %s" % [k, GameState.flags[k]])
	_flags.add_item("-- party_xp = %d   gold = %d" % [GameState.party_xp, GameState.gold])
	if Rules.modules.has("shove"):
		_shove_btn.text = "Shove mode: %s (toggle)" % Rules.modules["shove"].mode()
	_clash_pick.clear()
	if Rules.modules.has("clash"):
		for cid in Rules.modules["clash"].clashes:
			if not cid.begins_with("_"):
				_clash_pick.add_item(cid)
	_room_pick.clear()
	for r in GameData.file_ids("res://rooms", "tscn"):
		_room_pick.add_item(r)


func _set_flag() -> void:
	var t := _set_edit.text.strip_edges()
	if "=" not in t:
		_note.text = "Use name=value"
		return
	var k := t.get_slice("=", 0).strip_edges()
	var v := t.get_slice("=", 1).strip_edges()
	var val: Variant = v
	if v == "true" or v == "false":
		val = v == "true"
	elif v.is_valid_int():
		val = int(v)
	elif v.is_valid_float():
		val = float(v)
	GameState.set_flag(k, val)
	_note.text = "Set %s" % k
	refresh()


func _eval() -> void:
	_eval_out.text = "=> %s" % Rules.eval(_eval_edit.text)


func _fire_clash() -> void:
	if not Rules.modules.has("clash") or _clash_pick.item_count == 0:
		return
	var cid := _clash_pick.get_item_text(_clash_pick.selected)
	var m = Rules.modules["clash"]
	var d: Dictionary = m.clashes[cid]
	var as_: Array = m._find(main, str(d.get("a", "party")), true)
	var bs: Array = m._find(main, str(d.get("b", "")), false)
	if as_.is_empty() or bs.is_empty():
		_note.text = "Clash needs %s and %s in this room." % [d.get("a"), d.get("b")]
		return
	visible = false
	await m.run(cid, as_[0], bs[0], main)


func _build() -> void:
	var panel := PanelContainer.new()
	panel.position = Vector2(8, 8)
	panel.custom_minimum_size = Vector2(330, 440)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.05, 0.08, 0.95)
	style.border_color = Color("#ff6aff")
	style.set_border_width_all(1)
	style.set_content_margin_all(6)
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)
	var col := VBoxContainer.new()
	panel.add_child(col)
	var title := Label.new()
	title.text = "DEV (F1)"
	title.add_theme_color_override("font_color", Color("#ff6aff"))
	col.add_child(title)
	_flags = ItemList.new()
	_flags.custom_minimum_size.y = 120
	_flags.add_theme_font_size_override("font_size", 10)
	col.add_child(_flags)
	_set_edit = _line(col, "flag=value", _set_flag, "Set")
	_eval_edit = _line(col, "condition, e.g. gold >= 50 and !bandits_paid", _eval, "Eval")
	_eval_out = Label.new()
	_eval_out.add_theme_font_size_override("font_size", 11)
	col.add_child(_eval_out)
	var row := HBoxContainer.new()
	col.add_child(row)
	for pair in [["+300 XP", func(): GameState.add_xp(300); refresh()], ["+2700 XP", func(): GameState.add_xp(2700); refresh()],
			["Heal", func(): for u in main.party: u.long_rest()], ["+100g", func(): GameState.add_item("gold", 100); refresh()],
			["Validate", func():
				var probs := DataValidator.validate()
				_note.text = "Data OK" if probs.is_empty() else "%d problems (see Output):\n%s" % [probs.size(), "\n".join(probs.slice(0, 4))]
				for x in probs: print("[data] ", x)]]:
		var b := Button.new()
		b.text = pair[0]
		b.add_theme_font_size_override("font_size", 11)
		b.pressed.connect(pair[1])
		row.add_child(b)
	_shove_btn = Button.new()
	_shove_btn.add_theme_font_size_override("font_size", 11)
	_shove_btn.pressed.connect(func():
		var m = Rules.modules.get("shove")
		if m:
			m.set_mode("5e" if m.mode() == "bg3" else "bg3")
			for u in main.all_units():
				u.recalc_stats()
		refresh())
	col.add_child(_shove_btn)
	var crow := HBoxContainer.new()
	col.add_child(crow)
	_clash_pick = OptionButton.new()
	_clash_pick.add_theme_font_size_override("font_size", 11)
	crow.add_child(_clash_pick)
	var fire := Button.new()
	fire.text = "Fire clash"
	fire.add_theme_font_size_override("font_size", 11)
	fire.pressed.connect(_fire_clash)
	crow.add_child(fire)
	var rrow := HBoxContainer.new()
	col.add_child(rrow)
	_room_pick = OptionButton.new()
	_room_pick.add_theme_font_size_override("font_size", 11)
	rrow.add_child(_room_pick)
	var go := Button.new()
	go.text = "Go to room"
	go.add_theme_font_size_override("font_size", 11)
	go.pressed.connect(func():
		visible = false
		main.combat.abort()
		main.load_room(_room_pick.get_item_text(_room_pick.selected), "start"))
	rrow.add_child(go)
	_note = Label.new()
	_note.add_theme_font_size_override("font_size", 11)
	_note.modulate = Color(1, 0.8, 1)
	col.add_child(_note)


func _line(parent: Control, hint: String, cb: Callable, btn: String) -> LineEdit:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var e := LineEdit.new()
	e.placeholder_text = hint
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.add_theme_font_size_override("font_size", 11)
	e.text_submitted.connect(func(_t): cb.call())
	row.add_child(e)
	var b := Button.new()
	b.text = btn
	b.add_theme_font_size_override("font_size", 11)
	b.pressed.connect(cb)
	row.add_child(b)
	return e
