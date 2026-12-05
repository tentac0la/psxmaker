@tool
extends StoryBase
## Story > Campaigns: edit data/campaigns.json, adventures chained into chapters (format: scripts/campaign.gd,
## README "Campaigns"). Left: the campaigns (New / Copy / Delete) and their Problems. Right: name, blurb, credit,
## start and ending; the chapters in order (adventure, title, intro, carry overrides, next options with a checked
## condition field); the campaign's carry rules; a read-only outline of the flow; ▶ Play campaign / ▶ Play from chapter.
## Editor-only: reads data files directly (no game autoloads).

const PATH := "res://data/campaigns.json"
const CARRY_HELP := "party / companions: true = carry when the next chapter has the same ruleset+system (else rebuilt from its adventure), \"always\", or false. level: true, \"reset\" or a number. items: all / none / list. flags: all / none / names or prefix*."

var data: Dictionary = {}
var sel := ""
var _list: ItemList
var _new_name: LineEdit
var _form: VBoxContainer
var _problems: RichTextLabel
var _outline: Label
var problem_list: Array = []
var _flags_cache: Array = []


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
	_heading(left, "Campaigns")
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(func(i): sel = _list.get_item_metadata(i); _show())
	left.add_child(_list)
	var nr := HBoxContainer.new()
	left.add_child(nr)
	_new_name = LineEdit.new()
	_new_name.placeholder_text = "new_campaign"
	_new_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nr.add_child(_new_name)
	_btn(nr, "New", func(): new_campaign(_new_name.text, false))
	_btn(nr, "Copy", func(): new_campaign(_new_name.text, true))
	_hint(left, "A campaign chains adventures (Story > Adventures) into chapters. It shows under Campaigns on the title screen.")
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
	if data.is_empty():
		data = {"_doc": "Campaigns: see README 'Campaigns'."}
	_flags_cache = []
	_relist()
	_refresh_problems()
	_show()


func _relist() -> void:
	_list.clear()
	for cid in data:
		if str(cid).begins_with("_") or not data[cid] is Dictionary:
			continue
		var i := _list.add_item(str(data[cid].get("name", cid)))
		_list.set_item_metadata(i, cid)
		if cid == sel:
			_list.select(i)


func save() -> void:
	_save_timer.stop()
	write_json(PATH, data)
	_status.text = "Saved." if problem_list.is_empty() else "Saved (with %d problem(s))." % problem_list.size()


func _changed(relist := false, rebuild := false) -> void:
	_changed_soon()
	_refresh_problems()
	if relist:
		_relist()
	if rebuild:
		_show.call_deferred()


## New (blank, starting at the first adventure) or Copy (of the selected one). Returns the new id.
func new_campaign(name: String, copy: bool) -> String:
	var id := AssetImporter.slug(name if name != "" else "new_campaign")
	while data.has(id):
		id += "_2"
	if copy and data.has(sel):
		data[id] = (data[sel] as Dictionary).duplicate(true)
		data[id]["name"] = str(data[id].get("name", sel)) + " (copy)"
	else:
		var first := ""
		for a in adventures():
			first = a
			break
		data[id] = {"name": id.replace("_", " ").capitalize(), "desc": "", "credit": "", "start": first,
			"ending": {"title": "The End", "text": ""}, "carry": Campaign.CARRY_DEFAULT.duplicate(true),
			"chapters": [{"adventure": first, "title": "Chapter 1", "intro": "", "next": [{"to": Campaign.END, "label": ""}]}]}
	sel = id
	_new_name.text = ""
	_changed(true)
	_show()
	return id


func delete_campaign(id: String) -> void:
	data.erase(id)
	if sel == id:
		sel = ""
	_changed(true)
	_show()


func adventures() -> Array:
	var advs := GameData.table("adventures")
	return advs.keys().filter(func(k): return not str(k).begins_with("_") and advs[k] is Dictionary)


func _all_flags() -> Array:
	if _flags_cache.is_empty():
		_flags_cache = known_flags()
		var advs := GameData.table("adventures")
		for a in advs:
			if advs[a] is Dictionary:
				for f in advs[a].get("flags", {}):
					if not f in _flags_cache:
						_flags_cache.append(f)
	return _flags_cache


func _show() -> void:
	if _form == null:
		return
	for c in _form.get_children():
		c.queue_free()
	if sel == "" or not data.has(sel):
		_hint(_form, "Pick a campaign on the left, or make one.")
		return
	var c: Dictionary = data[sel]
	var advs := adventures()
	var adv_tab := GameData.table("adventures")
	var labels: Array = advs.map(func(a): return "%s  [%s]" % [str(adv_tab[a].get("name", a)), str(adv_tab[a].get("ruleset", "")) if str(adv_tab[a].get("system", "")) == "" else "custom:" + str(adv_tab[a]["system"])])

	var top := HBoxContainer.new()
	_form.add_child(top)
	_label(top, "Name")
	var nm := LineEdit.new()
	nm.text = str(c.get("name", ""))
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nm.text_changed.connect(func(t): c["name"] = t; _changed(true))
	top.add_child(nm)
	_btn(top, "▶ Play campaign", func(): play(""))
	_btn(top, "Delete", func(): delete_campaign(sel))
	_label(_form, "Blurb (the context: who the party is and what they're doing)")
	var ds := TextEdit.new()
	ds.text = str(c.get("desc", ""))
	ds.custom_minimum_size.y = 48
	ds.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	ds.text_changed.connect(func(): c["desc"] = ds.text; _changed())
	_form.add_child(ds)
	var cr := LineEdit.new()
	cr.text = str(c.get("credit", ""))
	cr.placeholder_text = "Campaign credit (the chapters' adventure credits are added on the end card)"
	cr.text_changed.connect(func(t): c["credit"] = t; _changed())
	_form.add_child(cr)
	var sr := HBoxContainer.new()
	_form.add_child(sr)
	_label(sr, "Starts with")
	var chap_advs: Array = Campaign.chapters(c).map(func(ch): return str(ch.get("adventure", "")))
	_option(sr, chap_advs, Campaign.start_of(c), func(v): c["start"] = str(v); _changed(false, true))
	if not c.get("ending", {}) is Dictionary:
		c["ending"] = {}
	var en: Dictionary = c["ending"]
	_label(sr, "Ending card")
	var et := LineEdit.new()
	et.text = str(en.get("title", ""))
	et.placeholder_text = "The End"
	et.text_changed.connect(func(t): en["title"] = t; _changed())
	sr.add_child(et)
	var ex := LineEdit.new()
	ex.text = str(en.get("text", ""))
	ex.placeholder_text = "ending text"
	ex.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ex.text_changed.connect(func(t): en["text"] = t; _changed())
	sr.add_child(ex)

	_heading(_form, "Carry rules (between every pair of chapters)")
	_hint(_form, CARRY_HELP)
	if not c.get("carry", {}) is Dictionary:
		c["carry"] = {}
	_carry_form(_form, c["carry"], false)

	_heading(_form, "Chapters (in order)")
	if not c.get("chapters", []) is Array:
		c["chapters"] = []
	var chs: Array = c["chapters"]
	var targets: Array = chap_advs + [Campaign.END]
	for i in chs.size():
		if not chs[i] is Dictionary:
			continue
		var ch: Dictionary = chs[i]
		var box := VBoxContainer.new()
		_form.add_child(box)
		box.add_child(HSeparator.new())
		var r1 := HBoxContainer.new()
		box.add_child(r1)
		_label(r1, "%d." % (i + 1))
		_option(r1, advs, str(ch.get("adventure", "")), func(v): ch["adventure"] = str(v); _changed(false, true), labels)
		var tt := LineEdit.new()
		tt.text = str(ch.get("title", ""))
		tt.placeholder_text = "Chapter title"
		tt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tt.text_changed.connect(func(t): ch["title"] = t; _changed())
		r1.add_child(tt)
		_btn(r1, "↑", func():
			if i > 0:
				chs.insert(i - 1, chs.pop_at(i))
				_changed(false, true))
		_btn(r1, "✕", func(): chs.remove_at(i); _changed(false, true))
		_btn(r1, "▶ Play from here", func(): play(str(ch.get("adventure", ""))))
		var it := TextEdit.new()
		it.text = str(ch.get("intro", ""))
		it.placeholder_text = "Intro on the chapter card: one or two sentences of context."
		it.custom_minimum_size.y = 40
		it.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
		it.text_changed.connect(func(): ch["intro"] = it.text; _changed())
		box.add_child(it)
		_label(box, "Next (first option whose condition holds; several true 'choice' options = the player picks)")
		if not ch.get("next", []) is Array:
			ch["next"] = []
		var nx: Array = ch["next"]
		for j in nx.size():
			if not nx[j] is Dictionary:
				continue
			var o: Dictionary = nx[j]
			var orow := HBoxContainer.new()
			box.add_child(orow)
			_label(orow, "  →")
			_option(orow, targets, str(o.get("to", Campaign.END)), func(v): o["to"] = str(v); _changed(false, true))
			_label(orow, "if")
			var on_cond := func(t):
				if str(t).strip_edges() == "":
					o.erase("if")
				else:
					o["if"] = str(t)
				_changed()
			var cond := _suggest_field(orow, str(o.get("if", "")), _all_flags(), "always (or e.g. heist_cheese and gold >= 10)", on_cond, true)
			cond.custom_minimum_size.x = 200
			var err := Campaign.condition_error(str(o.get("if", "")))
			if err != "":
				cond.add_theme_color_override("font_color", Color("#e06060"))
				cond.tooltip_text = err
			var lb := LineEdit.new()
			lb.text = str(o.get("label", ""))
			lb.placeholder_text = "label"
			lb.custom_minimum_size.x = 140
			lb.text_changed.connect(func(t): o["label"] = t; _changed())
			orow.add_child(lb)
			var cb := CheckBox.new()
			cb.text = "choice"
			cb.button_pressed = bool(o.get("choice", false))
			cb.toggled.connect(func(on):
				if on:
					o["choice"] = true
				else:
					o.erase("choice")
				_changed(false, true))
			orow.add_child(cb)
			_btn(orow, "✕", func(): nx.remove_at(j); _changed(false, true))
		_btn(box, "+ next option", func(): nx.append({"to": Campaign.END, "label": ""}); _changed(false, true))
		var ov := CheckBox.new()
		ov.text = "Own carry rules when entering this chapter"
		ov.button_pressed = ch.has("carry")
		ov.toggled.connect(func(on):
			if on:
				ch["carry"] = {}
			else:
				ch.erase("carry")
			_changed(false, true))
		box.add_child(ov)
		if ch.get("carry", null) is Dictionary:
			_carry_form(box, ch["carry"], true)
	_btn(_form, "+ chapter", func():
		var used: Array = Campaign.chapters(c).map(func(x): return str(x.get("adventure", "")))
		var free: Array = advs.filter(func(a): return not a in used)
		chs.append({"adventure": free[0] if not free.is_empty() else "", "title": "Chapter %d" % (chs.size() + 1), "intro": "",
			"next": [{"to": Campaign.END, "label": ""}]})
		_changed(false, true))

	_heading(_form, "Flow (read-only)")
	_outline = Label.new()
	_outline.text = Campaign.outline(c)
	_outline.add_theme_font_size_override("font_size", 12)
	_form.add_child(_outline)


## The carry form. override: only keys set here change the campaign's rules ("(inherit)" removes the key).
func _carry_form(parent: Control, carry: Dictionary, override: bool) -> void:
	var g := GridContainer.new()
	g.columns = 4
	parent.add_child(g)
	var inherit: Array = ["(inherit)"] if override else []
	var choices := {
		"party": ["true", "always", "false"], "companions": ["true", "always", "false"],
		"level": ["true", "reset", "1", "2", "3", "4", "5", "6", "7", "8", "9", "10"], "xp": ["true", "false"], "gold": ["true", "false"]}
	for k in ["party", "companions", "level", "xp", "gold"]:
		_label(g, k)
		var opts: Array = inherit + choices[k]
		var cur: String = _carry_str(carry[k]) if carry.has(k) else ("(inherit)" if override else _carry_str(Campaign.CARRY_DEFAULT[k]))
		_option(g, opts, cur, func(v): _set_carry(carry, k, str(v)))
	for k in ["items", "flags"]:
		_label(g, k)
		var e := LineEdit.new()
		var v = carry.get(k, "" if override else Campaign.CARRY_DEFAULT[k])
		e.text = ", ".join(v.map(func(x): return str(x))) if v is Array else str(v)
		e.placeholder_text = "(inherit)" if override else "all / none / a, b, prefix*"
		e.custom_minimum_size.x = 160
		e.text_changed.connect(func(t):
			var s := str(t).strip_edges()
			if s == "":
				carry.erase(k)
			elif s in ["all", "none"]:
				carry[k] = s
			else:
				carry[k] = Array(s.split(",", false)).map(func(x): return str(x).strip_edges())
			_changed())
		g.add_child(e)


static func _carry_str(v: Variant) -> String:
	if v is bool:
		return "true" if v else "false"
	if v is float:
		return str(int(v))
	return str(v)


func _set_carry(carry: Dictionary, k: String, v: String) -> void:
	if v == "(inherit)":
		carry.erase(k)
	elif v == "true" or v == "false":
		carry[k] = v == "true"
	elif v.is_valid_int():
		carry[k] = int(v)
	else:
		carry[k] = v
	_changed(false, true)


func _refresh_problems() -> void:
	if _problems == null:
		return
	problem_list = []
	var advs := GameData.table("adventures")
	var items := GameData.table("items")
	items.merge(GameData.content("items"))
	for cid in data:
		if str(cid).begins_with("_") or not data[cid] is Dictionary:
			continue
		problem_list.append_array(Campaign.problems(str(cid), data[cid], advs, items, _all_flags()))
	_problems.text = "None." if problem_list.is_empty() else "• " + "\n• ".join(problem_list)
	if _outline and is_instance_valid(_outline) and data.has(sel):
		_outline.text = Campaign.outline(data[sel])


## ▶ Play campaign ("" = from its start) / ▶ Play from chapter (an adventure id).
func play(from_adv: String) -> void:
	if sel == "":
		return
	save()
	var key := "editor/run/main_run_args"
	var old := str(ProjectSettings.get_setting(key, ""))
	ProjectSettings.set_setting(key, "-- --campaign %s%s" % [sel, (" --chapter " + from_adv) if from_adv != "" else ""])
	EditorInterface.play_custom_scene("res://scenes/main.tscn")
	await get_tree().create_timer(3.0).timeout
	ProjectSettings.set_setting(key, old)


## godot --headless --editor --path . -- --psx-campaign-selftest: build, edit, check and save a campaign through the
## panel's own functions, then put data/campaigns.json back. Returns the failures ([] = OK).
func selftest() -> Array:
	var fails: Array = []
	var expect := func(cond: bool, what: String): if not cond: fails.append(what)
	var before := FileAccess.get_file_as_string(PATH)
	refresh_files()
	expect.call(data.has("sampler"), "sampler not listed")
	sel = "sampler"
	_show()
	expect.call(_form.get_child_count() > 5, "form not built")
	_refresh_problems()
	expect.call(problem_list.is_empty(), "sampler has problems: %s" % str(problem_list))
	var ol := Campaign.outline(data["sampler"])
	expect.call(ol.contains("THE END") and ol.contains("if heist_cheese"), "outline: " + ol)
	var cid := new_campaign("selftest_campaign", false)
	var c: Dictionary = data[cid]
	expect.call(Campaign.chapters(c).size() == 1, "new campaign has no chapter")
	var copy := new_campaign("selftest_copy", true)
	expect.call(data[copy].get("chapters", []).size() == 1, "copy lost chapters")
	delete_campaign(copy)
	expect.call(not data.has(copy), "delete failed")
	# problems: a bad condition, a missing adventure, an unknown flag, an unreachable chapter and a loop with no exit
	c["chapters"] = [
		{"adventure": "mouse_heist", "title": "A", "next": [{"to": "island", "if": "heist_cheese and (", "label": ""}]},
		{"adventure": "island", "title": "B", "next": [{"to": "mouse_heist", "if": "no_such_flag_xyz"}]},
		{"adventure": "no_such_adventure", "title": "C", "next": [{"to": "end"}]}]
	c["start"] = "mouse_heist"
	_refresh_problems()
	var txt := "\n".join(problem_list)
	expect.call(txt.contains("doesn't parse"), "bad condition not caught")
	expect.call(txt.contains("isn't in adventures.json"), "missing adventure not caught")
	expect.call(txt.contains("no_such_flag_xyz"), "unknown flag not caught")
	expect.call(txt.contains("can't be reached"), "unreachable chapter not caught")
	expect.call(txt.contains("never reach"), "loop without exit not caught")
	c["chapters"][0]["next"][0]["if"] = "heist_cheese"
	c["chapters"][1]["next"] = [{"to": "end"}]
	c["chapters"].remove_at(2)
	sel = cid
	_show()
	_refresh_problems()
	var mine: Array = problem_list.filter(func(x): return str(x).contains(cid))
	expect.call(mine.is_empty(), "fixed campaign still has problems: %s" % str(mine))
	save()
	var back := read_json(PATH)
	expect.call(back.has(cid) and back[cid]["chapters"].size() == 2, "save didn't write the campaign")
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string(before)
	f.close()
	refresh_files()
	return fails
