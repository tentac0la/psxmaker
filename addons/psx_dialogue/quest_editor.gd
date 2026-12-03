@tool
extends StoryBase
## Story > Quests: edit data/quests.json. A quest is a number flag (its stage):
## 0 = not started, 1, 2, 3... = journal entries, 99 = done, -1 = failed.
## Move a quest with a flag anywhere (dialogue "Set a story flag: quest_toll = 2", a cutscene step),
## or with automatic rules here ("when this is true, go to stage N").

const PATH := "res://data/quests.json"

var data: Dictionary = {}
var sel := ""
var _list: ItemList
var _new_name: LineEdit
var _form: VBoxContainer
var _problems: RichTextLabel


func _ready() -> void:
	split_offset = 240
	_make_saver(save)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 230
	add_child(left)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_form = VBoxContainer.new()
	_form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_form)
	_heading(left, "Quests")
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(func(i): sel = _list.get_item_metadata(i); _show())
	left.add_child(_list)
	var nr := HBoxContainer.new()
	left.add_child(nr)
	_new_name = LineEdit.new()
	_new_name.placeholder_text = "new_quest"
	_new_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nr.add_child(_new_name)
	_btn(nr, "New", _new_quest)
	_hint(left, "Stages: 1, 2, 3... show in the journal; 99 = done; -1 = failed. Moving a quest is just setting its flag.")
	_heading(left, "Problems")
	_problems = RichTextLabel.new()
	_problems.bbcode_enabled = true
	_problems.fit_content = true
	_problems.custom_minimum_size.y = 80
	left.add_child(_problems)
	_status = _hint(left, "")
	refresh_files()


func refresh_files() -> void:
	if _list == null:
		return
	data = read_json(PATH)
	_list.clear()
	for qid in data:
		if str(qid).begins_with("_"):
			continue
		var i := _list.add_item(str(data[qid].get("name", qid)))
		_list.set_item_metadata(i, qid)
		if qid == sel:
			_list.select(i)
	_refresh_problems()
	_show()


func save() -> void:
	_save_timer.stop()
	write_json(PATH, data)
	_status.text = "Saved."


func _changed(relist := false) -> void:
	_changed_soon()
	_refresh_problems()
	if relist:
		var keep := sel
		_list.clear()
		for qid in data:
			if not str(qid).begins_with("_"):
				var i := _list.add_item(str(data[qid].get("name", qid)))
				_list.set_item_metadata(i, qid)
				if qid == keep:
					_list.select(i)


func _new_quest() -> void:
	var id := AssetImporter.slug(_new_name.text if _new_name.text != "" else "new_quest")
	if not data.has(id):
		data[id] = {"name": id.replace("_", " ").capitalize(), "flag": "quest_" + id,
			"stages": {"1": "[PLACEHOLDER]", "99": "[PLACEHOLDER] Done.", "-1": "[PLACEHOLDER] Failed."}, "auto": []}
	sel = id
	_new_name.text = ""
	_changed(true)
	_show()


func _show() -> void:
	for c in _form.get_children():
		c.queue_free()
	if sel == "" or not data.has(sel):
		_hint(_form, "Pick a quest on the left, or make one.")
		return
	var q: Dictionary = data[sel]
	var r := HBoxContainer.new()
	_form.add_child(r)
	_label(r, "Name in the journal")
	var nm := LineEdit.new()
	nm.text = str(q.get("name", ""))
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nm.text_changed.connect(func(t): q["name"] = t; _changed(true))
	r.add_child(nm)
	var r2 := HBoxContainer.new()
	_form.add_child(r2)
	_label(r2, "Stage flag")
	var fl := LineEdit.new()
	fl.text = str(q.get("flag", "quest_" + sel))
	fl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fl.text_changed.connect(func(t): q["flag"] = t; _changed())
	r2.add_child(fl)
	_hint(_form, "To move this quest from a conversation: When this line shows > Set a story flag > %s = 2." % q.get("flag", ""))

	_heading(_form, "Stages (journal text)")
	var stages: Dictionary = q.get("stages", {})
	q["stages"] = stages
	var keys: Array = stages.keys()
	keys.sort_custom(func(a, b): return _order(int(a)) < _order(int(b)))
	for k in keys:
		var row := HBoxContainer.new()
		_form.add_child(row)
		var tag := Label.new()
		tag.text = {"99": "done", "-1": "failed"}.get(str(k), "stage " + str(k))
		tag.custom_minimum_size.x = 70
		row.add_child(tag)
		var tx := LineEdit.new()
		tx.text = str(stages[k])
		tx.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tx.text_changed.connect(func(t): stages[k] = t; _changed())
		row.add_child(tx)
		_btn(row, "✕", func(): stages.erase(k); _changed(); _show())
	var add := HBoxContainer.new()
	_form.add_child(add)
	_btn(add, "+ next stage", func():
		var n := 1
		while stages.has(str(n)):
			n += 1
		stages[str(n)] = "[PLACEHOLDER]"
		_changed()
		_show())
	if not stages.has("99"):
		_btn(add, "+ done", func(): stages["99"] = "[PLACEHOLDER] Done."; _changed(); _show())
	if not stages.has("-1"):
		_btn(add, "+ failed", func(): stages["-1"] = "[PLACEHOLDER] Failed."; _changed(); _show())

	_heading(_form, "Automatic moves (optional)")
	_hint(_form, "Checked whenever a flag changes. Only moves forward (or to failed).")
	var auto: Array = q.get("auto", [])
	q["auto"] = auto
	var stage_ids: Array = keys
	for i in auto.size():
		var rule: Dictionary = auto[i]
		var row := HBoxContainer.new()
		_form.add_child(row)
		_label(row, "When")
		_suggest_field(row, str(rule.get("when", "")), known_flags(), "e.g. room_c_cleared", func(t): rule["when"] = t; _changed(), true)
		_label(row, "go to")
		_option(row, stage_ids, str(int(rule.get("stage", 0))), func(v): rule["stage"] = int(v); _changed(),
			stage_ids.map(func(k): return {"99": "done", "-1": "failed"}.get(str(k), "stage " + str(k))))
		_btn(row, "✕", func(): auto.remove_at(i); _changed(); _show())
	_btn(_form, "+ automatic move", func(): auto.append({"when": "", "stage": 99}); _changed(); _show())

	_heading(_form, "Delete")
	_btn(_form, "Delete this quest", func():
		var d := ConfirmationDialog.new()
		d.dialog_text = "Delete the quest \"%s\"?" % q.get("name", sel)
		add_child(d)
		d.confirmed.connect(func(): data.erase(sel); sel = ""; _changed(true); _show(); d.queue_free())
		d.canceled.connect(d.queue_free)
		d.popup_centered())


static func _order(n: int) -> int:
	return 1000 if n == 99 else (2000 if n == -1 else n)


func _refresh_problems() -> void:
	var msgs: Array = []
	var flags := {}
	for qid in data:
		if str(qid).begins_with("_"):
			continue
		var q: Dictionary = data[qid]
		var f := str(q.get("flag", ""))
		if f == "":
			msgs.append("%s: no stage flag." % qid)
		elif flags.has(f):
			msgs.append("%s: flag %s is used by another quest." % [qid, f])
		flags[f] = true
		for rule in q.get("auto", []):
			if str(rule.get("when", "")) == "":
				msgs.append("%s: an automatic move has no condition." % qid)
			if not q.get("stages", {}).has(str(int(rule.get("stage", 0)))):
				msgs.append("%s: an automatic move goes to stage %s, which has no text." % [qid, rule.get("stage", "")])
	_problems.text = "[color=#7adf7a]None.[/color]" if msgs.is_empty() else "\n".join(msgs.map(func(m): return "• " + m))
