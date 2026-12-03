class_name LevelUpDialog
extends CanvasLayer
## Shown from the Party tab when a character has enough XP. Lists what the next
## level grants, offers the level's choice (if any) and ability score increase
## (if any), then applies it.

signal done

var unit: Unit
var _title: Label
var _body: RichTextLabel
var _choice: OptionButton
var _choice_label: Label
var _asi: OptionButton
var _asi_label: Label
var _choice_ids: Array = []
var _asi_ids: Array = []   # stat ids, then "feat:<id>" entries


func _ready() -> void:
	layer = 25
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_build()


func open(u: Unit) -> void:
	unit = u
	var p := u.next_level_preview()
	_title.text = "%s  -  %s level %d -> %d" % [u.display_name, u.class_def().get("name", u.cls), u.level, u.level + 1]
	var lines: Array = ["Max HP +%d" % p["hp_gain"]]
	var new_prof := Rules.proficiency(u.level + 1)
	if new_prof > u.proficiency():
		lines.append("Proficiency bonus +%d -> +%d" % [u.proficiency(), new_prof])
	for a in p["abilities"]:
		lines.append("New ability: [b]%s[/b]" % ItemRules.ability_name(a))
	for st in p["passives"]:
		lines.append("New passive: [b]%s[/b] - %s" % [ItemRules.status_name(st), GameState.statuses_db.get(st, {}).get("desc", "")])
	var nt: Dictionary = u.class_def().get("slots", {})
	if nt.has(str(u.level + 1)) and nt[str(u.level + 1)].map(func(n): return int(n)) != u.slots_max:
		lines.append("Spell slots: " + "  ".join(nt[str(u.level + 1)].map(func(n): return str(int(n)))))
	for a in u.abilities:   # damage scaling kicks in
		var sc: Dictionary = GameState.abilities_db.get(a, {}).get("scale", {})
		if sc.has(str(u.level + 1)):
			lines.append("%s improves to %s" % [ItemRules.ability_name(a), sc[str(u.level + 1)]])
	_body.text = "\n".join(lines)

	_choice.clear()
	_choice_ids = []
	for opt in p["choose"]:
		_choice.add_item("%s - %s" % [opt.get("name", opt["id"]), opt.get("desc", "")])
		_choice_ids.append(opt["id"])
	_choice.visible = not _choice_ids.is_empty()
	_choice_label.visible = _choice.visible

	_asi.clear()
	_asi_ids = []
	for st in Unit.STATS:
		_asi.add_item("%s  %d -> %d" % [st.to_upper(), u.scores[st], u.scores[st] + int(Rules.data.get("asi_amount", 2))])
		_asi_ids.append(st)
	for fid in u.available_feats():   # or a feat instead
		var f: Dictionary = GameState.feats_db[fid]
		_asi.add_item("Feat: %s - %s" % [f.get("name", fid), f.get("desc", "")])
		_asi_ids.append("feat:" + fid)
	_asi.visible = p["asi"]
	_asi_label.visible = p["asi"]
	visible = true


func confirm() -> void:
	var choice_id: String = _choice_ids[_choice.selected] if not _choice_ids.is_empty() else ""
	var stat: String = _asi_ids[_asi.selected] if _asi.visible else ""
	unit.level_up(choice_id, stat)
	Audio.sfx("level_up")
	visible = false
	done.emit()


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(460, 300)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#14141c")
	style.border_color = Color("#e8d27a")
	style.set_border_width_all(2)
	style.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	panel.add_child(col)
	var head := Label.new()
	head.text = "LEVEL UP"
	head.add_theme_font_size_override("font_size", 22)
	head.add_theme_color_override("font_color", Color("#ffd23f"))
	col.add_child(head)
	_title = Label.new()
	col.add_child(_title)
	_body = RichTextLabel.new()
	_body.bbcode_enabled = true
	_body.custom_minimum_size.y = 110
	_body.add_theme_font_size_override("normal_font_size", 12)
	_body.add_theme_font_size_override("bold_font_size", 12)
	col.add_child(_body)
	_choice_label = Label.new()
	_choice_label.text = "Choose one:"
	col.add_child(_choice_label)
	_choice = OptionButton.new()
	col.add_child(_choice)
	_asi_label = Label.new()
	_asi_label.text = "Ability score increase (or a feat):"
	col.add_child(_asi_label)
	_asi = OptionButton.new()
	col.add_child(_asi)
	var row := HBoxContainer.new()
	col.add_child(row)
	var ok := Button.new()
	ok.text = "Confirm"
	ok.pressed.connect(confirm)
	row.add_child(ok)
	var cancel := Button.new()
	cancel.text = "Not now"
	cancel.pressed.connect(func(): visible = false; done.emit())
	row.add_child(cancel)
