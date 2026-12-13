@tool
extends StoryBase
## Story > Quests: staged quests, one file each in data/quests/<id>.json (format: top of scripts/quest_book.gd).
## Stages hold objectives (each ticks when its condition holds); when all are ticked the stage's
## "on complete" runs and the quest moves to the next stage, or completes. Events move quests too
## (Start quest, Advance quest stage, Complete quest, Fail quest). The older flag-number quests
## (data/quests.json) are on the "Flag quests" tab.

const DIR := "res://data/quests"
const FORMAT := 1

var data: Dictionary = {}
var sel := ""
var _list: ItemList
var _new_name: LineEdit
var _form: VBoxContainer
var _problems: RichTextLabel
var _flags: Array = []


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
	_heading(left, "Quests (staged)")
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(func(i): _pick(str(_list.get_item_metadata(i))))
	left.add_child(_list)
	var nr := HBoxContainer.new()
	left.add_child(nr)
	_new_name = LineEdit.new()
	_new_name.placeholder_text = "new_quest"
	_new_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nr.add_child(_new_name)
	_btn(nr, "New", _new_quest)
	_hint(left, "Conditions can test quest_<id>: 1.. = stage number, 99 = done, -1 = failed.")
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
	_flags = known_flags()
	_relist()
	_pick(sel)


func _relist() -> void:
	_list.clear()
	for id in GameData.file_ids(DIR, "json"):
		var q := read_json("%s/%s.json" % [DIR, id]) if id != sel else data
		var i := _list.add_item("%s  (%s)" % [str(q.get("name", id)), id])
		_list.set_item_metadata(i, id)
		if id == sel:
			_list.select(i)


func _pick(id: String) -> void:
	if _save_timer and not _save_timer.is_stopped():
		save()
	sel = id
	data = read_json("%s/%s.json" % [DIR, id]) if id != "" else {}
	_refresh_problems()
	_show()


func save() -> void:
	_save_timer.stop()
	if sel == "" or data.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(DIR)
	data["format"] = FORMAT
	write_json("%s/%s.json" % [DIR, sel], data)
	_status.text = "Saved."


func _changed(relist := false) -> void:
	_changed_soon()
	_refresh_problems()
	if relist:
		_relist()


static func new_quest_data(id: String) -> Dictionary:
	return {"format": FORMAT, "name": id.replace("_", " ").capitalize(), "desc": "[PLACEHOLDER]", "start_if": "",
		"stages": [{"id": "start", "text": "[PLACEHOLDER]", "objectives": [{"text": "[PLACEHOLDER]", "done_if": ""}],
			"on_complete": {"next_stage": ""}}],
		"fail_if": "", "rewards": {"gold": 0, "xp": 0}}


func _new_quest() -> void:
	var id := AssetImporter.slug(_new_name.text if _new_name.text != "" else "new_quest")
	if not FileAccess.file_exists("%s/%s.json" % [DIR, id]):
		DirAccess.make_dir_recursive_absolute(DIR)
		write_json("%s/%s.json" % [DIR, id], new_quest_data(id))
	_new_name.text = ""
	sel = id
	refresh_files()


func _row(label: String) -> HBoxContainer:
	var r := HBoxContainer.new()
	_form.add_child(r)
	var l := _label(r, label)
	l.custom_minimum_size.x = 110
	return r


func _text(parent: Control, d: Dictionary, key: String, hint := "", relist := false) -> LineEdit:
	var e := LineEdit.new()
	e.text = str(d.get(key, ""))
	e.placeholder_text = hint
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.text_changed.connect(func(t): d[key] = t; _changed(relist))
	parent.add_child(e)
	return e


func _show() -> void:
	for c in _form.get_children():
		c.queue_free()
	if sel == "" or data.is_empty():
		_hint(_form, "Pick a quest on the left, or make one.")
		return
	var q := data
	_text(_row("Name"), q, "name", "journal title", true)
	_text(_row("Description"), q, "desc")
	_suggest_field(_row("Starts when"), str(q.get("start_if", "")), _flags, "empty: an event starts it", func(t): q["start_if"] = t; _changed(), true)
	_suggest_field(_row("Fails when"), str(q.get("fail_if", "")), _flags, "optional condition", func(t): q["fail_if"] = t; _changed(), true)

	var stages: Array = q.get("stages", [])
	q["stages"] = stages
	var ids: Array = [""]
	for st in stages:
		ids.append(str(st.get("id", "")))
	for si in stages.size():
		var st: Dictionary = stages[si]
		_heading(_form, "Stage %d" % (si + 1))
		var r := _row("Id")
		var id_edit := _text(r, st, "id", "stage id")
		# Redraw once the id is done, so the "Then go to" dropdowns list renamed/new ids (G8).
		var old_id := str(st.get("id", ""))
		var redraw := func(_t = null):
			if str(st.get("id", "")) != old_id:
				_show.call_deferred()
		id_edit.focus_exited.connect(redraw)
		id_edit.text_submitted.connect(redraw)
		_btn(r, "▲", func(): _move(stages, si, -1))
		_btn(r, "▼", func(): _move(stages, si, 1))
		_btn(r, "✕", func(): stages.remove_at(si); _changed(); _show())
		_text(_row("Journal text"), st, "text")
		var objs: Array = st.get("objectives", [])
		st["objectives"] = objs
		for oi in objs.size():
			var o: Dictionary = objs[oi]
			var orow := _row("  Objective")
			_text(orow, o, "text", "what to do")
			_label(orow, "done if")
			_suggest_field(orow, str(o.get("done_if", "")), _flags, "condition (empty: an event advances it)", func(t): o["done_if"] = t; _changed(), true)
			_btn(orow, "✕", func(): objs.remove_at(oi); _changed(); _show())
		_btn(_form, "+ objective", func(): objs.append({"text": "[PLACEHOLDER]", "done_if": ""}); _changed(); _show())
		var oc: Dictionary = st.get("on_complete", {})
		st["on_complete"] = oc
		var nr := _row("Then go to")
		_option(nr, ids, str(oc.get("next_stage", "")), func(v): oc["next_stage"] = str(v); _changed(), ["(complete the quest)"] + ids.slice(1))
		_reward_rows(oc, "  On complete")
	_btn(_form, "+ stage", func():
		var n := stages.size() + 1
		stages.append({"id": "stage_%d" % n, "text": "[PLACEHOLDER]", "objectives": [], "on_complete": {"next_stage": ""}})
		_changed()
		_show())
	_heading(_form, "Rewards (when the quest completes)")
	var rw: Dictionary = q.get("rewards", {})
	q["rewards"] = rw
	_reward_rows(rw, "  Rewards")
	_heading(_form, "Delete")
	_btn(_form, "Delete this quest", func():
		var d := ConfirmationDialog.new()
		d.dialog_text = "Delete the quest file %s.json?" % sel
		add_child(d)
		d.confirmed.connect(func():
			DirAccess.remove_absolute(ProjectSettings.globalize_path("%s/%s.json" % [DIR, sel]))
			sel = ""
			data = {}
			refresh_files()
			d.queue_free())
		d.canceled.connect(d.queue_free)
		d.popup_centered())


## gold / xp spin boxes, item rows ("give") and flags to set ("set", JSON).
func _reward_rows(r: Dictionary, label: String) -> void:
	var row := _row(label)
	_label(row, "gold")
	_spin(row, float(r.get("gold", 0)), -99999, 99999, 1, func(v): r["gold"] = int(v); _changed())
	_label(row, "xp")
	_spin(row, float(r.get("xp", 0)), 0, 99999, 1, func(v): r["xp"] = int(v); _changed())
	var give: Dictionary = r.get("give", {})
	var items: Array = GameData.content("items").keys().filter(func(k): return not str(k).begins_with("_"))
	items.sort()
	for it in give.keys():
		var gr := _row("    give")
		_option(gr, items, str(it), func(v):
			var n = give[it]
			give.erase(it)
			give[str(v)] = n
			_changed()
			_show())
		_spin(gr, float(give[it]), 1, 999, 1, func(v): give[it] = int(v); _changed())
		_btn(gr, "✕", func(): give.erase(it); _changed(); _show())
	var add := _row("")
	_btn(add, "+ give item", func():
		if not items.is_empty():
			give[items[0]] = 1
			r["give"] = give
			_changed()
			_show())
	var setr := _row("    set flags")
	var e := LineEdit.new()
	e.text = JSON.stringify(r.get("set", {}))
	e.tooltip_text = "JSON, e.g. {\"door_open\": true, \"counter\": 2}"
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.text_changed.connect(func(t):
		var v = JSON.parse_string(t)
		if v is Dictionary:
			if v.is_empty():
				r.erase("set")
			else:
				r["set"] = v
			_changed())
	setr.add_child(e)


func _move(arr: Array, i: int, d: int) -> void:
	var j := i + d
	if j < 0 or j >= arr.size():
		return
	var t = arr[i]
	arr[i] = arr[j]
	arr[j] = t
	_changed()
	_show()


func _refresh_problems() -> void:
	var msgs: Array = QuestBook.problems(sel, data, GameData.content("items")) if sel != "" else []
	_problems.text = "[color=#7adf7a]None.[/color]" if msgs.is_empty() else "\n".join(msgs.map(func(m): return "• " + m))


func selftest() -> String:
	_new_name.text = "selftest_staged"
	_new_quest()
	data["stages"].append({"id": "two", "text": "x", "objectives": [{"text": "y", "done_if": "room_c_cleared"}], "on_complete": {}})
	data["stages"][0]["on_complete"]["next_stage"] = "two"
	_show()
	save()
	var back := read_json("%s/selftest_staged.json" % DIR)
	var ok: bool = back.get("stages", []).size() == 2 and QuestBook.problems("selftest_staged", back, GameData.content("items")).is_empty()
	DirAccess.remove_absolute(ProjectSettings.globalize_path("%s/selftest_staged.json" % DIR))
	sel = ""
	refresh_files()
	return "ok" if ok else "FAIL %s" % back
