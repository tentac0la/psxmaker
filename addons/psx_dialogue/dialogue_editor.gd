@tool
extends HSplitContainer
## The Dialogue tab: write conversations with boxes and dropdowns. Saves to data/dialogue/<id>.json
## (same format the game reads; see autoload/dialogue_manager.gd), automatically, as you type.
##
##   Conversations | Lines of the open conversation | The selected line: who, what, choices, effects

const DIR := "res://data/dialogue/"
const END := "(end conversation)"
const NEW_LINE := "+ new line..."
const EVENTS := [["Nothing", ""], ["Start a fight", "start_combat"], ["Open a shop", "open_shop"],
	["Make camp", "camp"], ["Play a cutscene", "cutscene"], ["Start a clash", "clash"],
	["Go to another room", "travel"], ["Chapter title card", "chapter"],
	["Companion joins (recruit)", "recruit"], ["Choose the party", "party_select"],
	["Allies join you", "allies"], ["Allies leave", "dismiss_allies"], ["A group walks off (leave)", "leave"], ["Heal the party", "heal_party"],
	["End the adventure", "end_adventure"]]

var plugin: EditorPlugin
var file_id := ""
var data: Dictionary = {}
var sel := ""

var _files: Tree   # conversations grouped by their "folder" field (editor-only; the game ignores it)
var _folder_edit: LineEdit
var _rules_pick: OptionButton
var _rs_cache := {}   # rules spec -> Ruleset (cleared when files are re-read)
var _inferred = null   # "<ruleset>" or "custom:<system>" from the adventure that uses this file ("" = rules.json); null = not looked up yet
var _new_name: LineEdit
var _problems: RichTextLabel
var _lines: ItemList
var _title: Label
var _form: VBoxContainer
var _save_timer: Timer
var _status: Label


func _ready() -> void:
	split_offset = 210
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 200
	add_child(left)
	var rest := HSplitContainer.new()
	rest.split_offset = 300
	add_child(rest)
	var mid := VBoxContainer.new()
	mid.custom_minimum_size.x = 260
	rest.add_child(mid)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rest.add_child(scroll)
	_form = VBoxContainer.new()
	_form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_form)

	_heading(left, "Conversations")
	_files = Tree.new()
	_files.hide_root = true
	_files.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_files.item_selected.connect(func():
		var it := _files.get_selected()
		if it and it.get_metadata(0) != null and str(it.get_metadata(0)) != file_id:
			open_file(str(it.get_metadata(0))))
	left.add_child(_files)
	var nr := HBoxContainer.new()
	left.add_child(nr)
	_new_name = LineEdit.new()
	_new_name.placeholder_text = "new_conversation"
	_new_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nr.add_child(_new_name)
	_btn(nr, "New", _new_file)
	_hint(left, "Give a conversation to a character: select their Unit in a room and type its name in 'dialogue'.")
	_heading(left, "Problems")
	_problems = RichTextLabel.new()
	_problems.bbcode_enabled = true
	_problems.custom_minimum_size.y = 120
	_problems.fit_content = true
	left.add_child(_problems)

	_title = _heading(mid, "Lines")
	var fr := HBoxContainer.new()
	mid.add_child(fr)
	_label(fr, "Folder")
	_folder_edit = LineEdit.new()
	_folder_edit.placeholder_text = "(none) e.g. Feast for Flies"
	_folder_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_folder_edit.text_submitted.connect(func(_t): _set_folder())
	_folder_edit.focus_exited.connect(_set_folder)
	fr.add_child(_folder_edit)
	var rr := HBoxContainer.new()
	mid.add_child(rr)
	_label(rr, "Rules")
	_rules_pick = OptionButton.new()
	_rules_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rules_pick.tooltip_text = "Whose skills a check can roll. Normally the adventure that uses this conversation decides."
	_rules_pick.item_selected.connect(func(i): _set_rules(str(_rules_pick.get_item_metadata(i))))
	rr.add_child(_rules_pick)
	_lines = ItemList.new()
	_lines.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_lines.item_selected.connect(func(i): select_line(_lines.get_item_metadata(i)))
	mid.add_child(_lines)
	var lr := HFlowContainer.new()
	mid.add_child(lr)
	_btn(lr, "+ Line", func(): select_line(_add_line()))
	_btn(lr, "Copy", _copy_line)
	_btn(lr, "Delete", _delete_line)
	_btn(lr, "Make first", func(): if sel != "": data["start"] = sel; _changed(true))
	_btn(lr, "Test in game", _test)
	_status = _hint(mid, "")

	_save_timer = Timer.new()
	_save_timer.one_shot = true
	_save_timer.wait_time = 0.6
	_save_timer.timeout.connect(save)
	add_child(_save_timer)
	refresh_files()


# --- Files -------------------------------------------------------------------------------

func refresh_files() -> void:
	_rs_cache.clear()
	if _files == null:
		return
	_files.clear()
	var root := _files.create_item()
	var ids: Array = Array(GameData.file_ids(DIR, "json"))
	ids.sort()
	var by_folder := {}
	for id in ids:
		var f := folder_of(id)
		if not by_folder.has(f):
			by_folder[f] = []
		by_folder[f].append(id)
	var names: Array = by_folder.keys()
	names.sort_custom(func(a, b): return a != "" and (b == "" or a.naturalnocasecmp_to(b) < 0))   # loose files last
	for f in names:
		var parent := root
		if f != "":
			parent = _files.create_item(root)
			parent.set_text(0, "%s (%d)" % [f, by_folder[f].size()])
			parent.set_selectable(0, false)
			parent.collapsed = file_id == "" or folder_of(file_id) != f
		for id in by_folder[f]:
			var it := _files.create_item(parent)
			it.set_text(0, id)
			it.set_metadata(0, id)
			if id == file_id:
				it.select(0)


## A conversation's folder: its "folder" field ("" = loose, listed at the bottom).
func folder_of(id: String) -> String:
	var d = JSON.parse_string(FileAccess.get_file_as_string(DIR + id + ".json"))
	return str(d.get("folder", "")) if d is Dictionary else ""


func _set_folder() -> void:
	if file_id == "" or _folder_edit == null:
		return
	var f := _folder_edit.text.strip_edges()
	if f == str(data.get("folder", "")):
		return
	if f == "":
		data.erase("folder")
	else:
		data["folder"] = f
	save()
	refresh_files()


func open_file(id: String) -> void:
	if _save_timer.time_left > 0.0:
		save()
	file_id = id
	var d = JSON.parse_string(FileAccess.get_file_as_string(DIR + id + ".json"))
	data = d if d is Dictionary else {}
	if not data.has("nodes"):
		data["nodes"] = {}
	sel = str(data.get("start", ""))
	if not data["nodes"].has(sel):
		sel = data["nodes"].keys()[0] if not data["nodes"].is_empty() else ""
	_title.text = "Lines in \"%s\"" % id
	if _folder_edit:
		_folder_edit.text = str(data.get("folder", ""))
	_inferred = null   # looked up when a check needs it (it scans the rooms)
	_fill_rules_pick()
	_refresh_lines()
	_show_line()


func _new_file() -> void:
	var id := AssetImporter.slug(_new_name.text if _new_name.text != "" else "new_conversation")
	if FileAccess.file_exists(DIR + id + ".json"):
		open_file(id)
		return
	data = {"start": "start", "nodes": {"start": {"speaker": "", "text": "[PLACEHOLDER]"}}}
	if file_id != "" and str(data.get("folder", "")) == "" and folder_of(file_id) != "":
		data["folder"] = folder_of(file_id)   # new conversations go in the folder you're working in
	file_id = id
	save()
	_new_name.text = ""
	refresh_files()
	open_file(id)


func save() -> void:
	_save_timer.stop()
	if file_id == "":
		return
	StoryBase.stamp_format(DIR + file_id + ".json", data)
	var f := FileAccess.open(DIR + file_id + ".json", FileAccess.WRITE)
	f.store_string(JSON.stringify(AssetImporter._intify(data), "\t", false) + "\n")
	f.close()
	if _status:
		_status.text = "Saved."


## Every edit lands here: save shortly after typing stops.
func _changed(relist := false) -> void:
	_status.text = "Saving..."
	_save_timer.start()
	if relist:
		_refresh_lines()
	else:
		_refresh_problems()
		_relabel(sel)


# --- Lines list --------------------------------------------------------------------------

## The ruleset this dialogue's checks use: its own "ruleset" field (dialogues for another system's
## adventure), else the active one in rules.json.
func _ruleset() -> Ruleset:
	var spec := _rules_spec()
	if _rs_cache.has(spec):
		return _rs_cache[spec]
	var bits := spec.split(":")
	var r: Ruleset
	if spec == "" or not Ruleset.exists(bits[0]):
		r = Ruleset.active()
	else:
		r = Ruleset.create(GameData.table("rules"), bits[0])
		if bits.size() > 1 and r.has_method("use_system"):
			r.use_system(bits[1])
	_rs_cache[spec] = r
	return r


## The file's own "ruleset"/"system", else the adventure's that uses it.
func _rules_spec() -> String:
	if _inferred == null:
		_inferred = infer_rules(file_id)
		_fill_rules_pick()
	if data.has("ruleset"):
		var rs := str(data["ruleset"])
		return rs + (":" + str(data["system"]) if data.has("system") else ("" if rs != "custom" or str(_inferred).split(":")[0] != "custom" else ":" + str(_inferred).split(":")[1]))
	return str(_inferred)


## Rules of the first adventure that plays this conversation (its rooms' units/objects, or a mention in the adventure).
static func infer_rules(id: String) -> String:
	var advs := GameData.table("adventures")
	for c in PlaytestLaunch.candidates(id):
		var a = advs.get(c["adventure"], null)
		if a is Dictionary:
			var rs := str(a.get("ruleset", ""))
			if rs == "custom" and str(a.get("system", "")) != "":
				return "custom:" + str(a["system"])
			return rs
	return ""


func _fill_rules_pick() -> void:
	if _rules_pick == null:
		return
	_rules_pick.clear()
	var auto_label: String = "Auto (from the adventure that uses it)" if _inferred == null else \
		("Auto: " + (_inferred if _inferred != "" else "rules.json (no adventure uses it yet)"))
	var opts: Array = [["", auto_label]]
	for rid in Ruleset.ids():
		if rid == "custom":
			for sid in RulesetCustom.system_ids():
				opts.append(["custom:" + sid, "System: " + sid])
		else:
			opts.append([rid, Ruleset.name_for(rid)])
	var cur := (str(data.get("ruleset", "")) + (":" + str(data["system"]) if data.has("system") else "")) if data.has("ruleset") else ""
	for o in opts:
		_rules_pick.add_item(o[1])
		_rules_pick.set_item_metadata(_rules_pick.item_count - 1, o[0])
		if o[0] == cur:
			_rules_pick.select(_rules_pick.item_count - 1)


func _set_rules(spec: String) -> void:
	data.erase("ruleset")
	data.erase("system")
	if spec != "":
		var bits := spec.split(":")
		data["ruleset"] = bits[0]
		if bits.size() > 1:
			data["system"] = bits[1]
	_changed()
	_show_line()


func nodes() -> Dictionary:
	return data.get("nodes", {})


func _line_label(id: String) -> String:
	var n: Dictionary = nodes().get(id, {})
	var who := str(n.get("speaker", ""))
	var txt := str(n.get("text", "")).replace("\n", " ")
	var star := "★ " if id == str(data.get("start", "")) else ""
	if txt == "" and n.has("if"):
		txt = "(checks: %s)" % n["if"]
	return "%s%s: %s%s" % [star, id, (who + " — ") if who != "" else "", txt.left(48)]


func _refresh_lines() -> void:
	_lines.clear()
	var bad := _refresh_problems()
	for id in nodes():
		var i := _lines.add_item(_line_label(id))
		_lines.set_item_metadata(i, id)
		if bad.has(id):
			_lines.set_item_custom_fg_color(i, Color("#ff7a6a"))
		if id == sel:
			_lines.select(i)


func _relabel(id: String) -> void:
	for i in _lines.item_count:
		if _lines.get_item_metadata(i) == id:
			_lines.set_item_text(i, _line_label(id))


func select_line(id: String) -> void:
	sel = id
	_refresh_lines()
	_show_line()


func _add_line(base := "line") -> String:
	var n := 1
	while nodes().has("%s_%d" % [base, n]):
		n += 1
	var id := "%s_%d" % [base, n]
	var prev: Dictionary = nodes().get(sel, {})
	nodes()[id] = {"speaker": prev.get("speaker", ""), "portrait": prev.get("portrait", ""), "text": ""}
	_changed(true)
	return id


func _copy_line() -> void:
	if sel == "":
		return
	var id := _add_line(sel)
	nodes()[id] = nodes()[sel].duplicate(true)
	select_line(id)


func _delete_line() -> void:
	if sel == "" or nodes().size() <= 1:
		return
	var d := ConfirmationDialog.new()
	d.dialog_text = "Delete the line \"%s\"? Anything that pointed to it will point nowhere (shown under Problems)." % sel
	add_child(d)
	d.confirmed.connect(func():
		nodes().erase(sel)
		if data.get("start", "") == sel:
			data["start"] = nodes().keys()[0]
		sel = str(data["start"])
		_changed(true)
		_show_line()
		d.queue_free())
	d.canceled.connect(d.queue_free)
	d.popup_centered()


func _rename(old: String, new_id: String) -> void:
	new_id = AssetImporter.slug(new_id)
	if new_id == old or new_id == "" or nodes().has(new_id):
		return
	var out := {}
	for k in nodes():   # keep order
		out[new_id if k == old else k] = nodes()[k]
	data["nodes"] = out
	if data.get("start", "") == old:
		data["start"] = new_id
	for n in out.values():
		for key in ["next", "else"]:
			if n.get(key, "") == old:
				n[key] = new_id
		for c in n.get("choices", []):
			for key in ["next", "success", "failure", "partial"]:
				if c.get(key, "") == old:
					c[key] = new_id
	sel = new_id
	_changed(true)


# --- The form for one line -----------------------------------------------------------------

func _show_line() -> void:
	for c in _form.get_children():
		c.queue_free()
	if sel == "" or not nodes().has(sel):
		_hint(_form, "Pick a conversation on the left, then a line." if file_id == "" else "This conversation has no lines yet: click + Line.")
		return
	var n: Dictionary = nodes()[sel]

	var top := HBoxContainer.new()
	_form.add_child(top)
	_label(top, "Line name")
	var idf := LineEdit.new()
	idf.text = sel
	idf.custom_minimum_size.x = 180
	idf.tooltip_text = "Only you see this. Press Enter to rename; links to it update."
	idf.text_submitted.connect(func(t): _rename(sel, t))
	top.add_child(idf)

	# Who and what
	_heading(_form, "Who says it")
	var who := HBoxContainer.new()
	_form.add_child(who)
	var sp := _suggest_field(who, str(n.get("speaker", "")), _known("speaker"), "Name shown in the box (blank = narration)",
		func(t): _put(n, "speaker", t))
	sp.custom_minimum_size.x = 220
	# portrait: id or id:expression, with a live thumbnail
	var face := TextureRect.new()
	face.custom_minimum_size = Vector2(48, 48)
	face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	face.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var show_face := func():
		Portraits.clear_cache()
		face.texture = Portraits.resolve(str(n.get("portrait", "")), str(n.get("speaker", "")))["texture"]
	var pf := _suggest_field(who, str(n.get("portrait", "")), _portrait_specs(), "portrait (blank = by speaker name)",
		func(t): _put(n, "portrait", t); show_face.call())
	pf.custom_minimum_size.x = 170
	pf.tooltip_text = "guard, guard:angry, player... Pictures: art/portraits/<id>/<expression>.png. No picture: a close-up of the character's sprite."
	who.add_child(face)
	show_face.call()
	# VN stage (optional): figures left/right above the box
	var stg := HBoxContainer.new()
	_form.add_child(stg)
	var stage: Dictionary = n.get("stage", {}) if n.get("stage", {}) is Dictionary else {}
	_label(stg, "Stage: left")
	_suggest_field(stg, str(stage.get("left", "")), _portrait_specs(), "(unchanged)", func(t): _stage_put(n, "left", t))
	_label(stg, "right")
	_suggest_field(stg, str(stage.get("right", "")), _portrait_specs(), "(unchanged)", func(t): _stage_put(n, "right", t))
	var clr := CheckBox.new()
	clr.text = "Clear stage"
	clr.button_pressed = str(n.get("stage", "")) == "clear"
	clr.toggled.connect(func(on): (_put(n, "stage", "clear") if on else _put(n, "stage", "")))
	stg.add_child(clr)
	# "from": whoever of these companions is in the party says it (overrides speaker + portrait)
	var fr := HBoxContainer.new()
	_form.add_child(fr)
	_label(fr, "Or: said by whoever's along")
	var ff := _suggest_field(fr, ", ".join(n.get("from", [])), _companion_ids(), "ranger, rogue, monk (first one in the party; else the player)",
		func(t):
			var ids: Array = Array(t.split(",", false)).map(func(x): return str(x).strip_edges()).filter(func(x): return x != "")
			_put(n, "from", ids if not ids.is_empty() else ""), true)
	ff.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ff.tooltip_text = "Companion ids in order of preference. The first one travelling with the player says this line, with their name and face."
	_heading(_form, "What they say")
	var tx := TextEdit.new()
	tx.text = str(n.get("text", ""))
	tx.custom_minimum_size.y = 90
	tx.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	tx.text_changed.connect(func(): _put(n, "text", tx.text))
	_form.add_child(tx)

	# Choices or next
	_heading(_form, "Then")
	var choices: Array = n.get("choices", [])
	if choices.is_empty():
		var row := HBoxContainer.new()
		_form.add_child(row)
		_label(row, "Go to")
		_target(row, str(n.get("next", "")), func(t): _put(n, "next", t))
		_btn(_form, "+ Give the player choices instead", func():
			n.erase("next")
			n["choices"] = [{"text": "", "next": ""}]
			_changed(true)
			_show_line())
	else:
		for ci in choices.size():
			_choice_box(n, ci)
		_btn(_form, "+ Another choice", func(): choices.append({"text": "", "next": ""}); _changed(); _show_line())

	# Only if
	_heading(_form, "Only show this line if... (optional)")
	var cond := HBoxContainer.new()
	_form.add_child(cond)
	_cond_field(cond, n, "if")
	if str(n.get("if", "")) != "":
		var er := HBoxContainer.new()
		_form.add_child(er)
		_label(er, "Otherwise go to")
		_target(er, str(n.get("else", "")), func(t): _put(n, "else", t))

	# Effects
	_heading(_form, "When this line shows")
	_flag_rows(_form, n, "set", "Set a story flag", "true")
	_flag_rows(_form, n, "add", "Add to a number (counters)", "1")
	_flag_rows(_form, n, "approve", "Companion approval (only those in the party react): companion id, +/- amount", "1")
	_reward_row(_form, n)
	_give_rows(_form, n)
	_give_rows(_form, n, "take")

	_heading(_form, "When the conversation ends here")
	_event_box(_form, n)


func _choice_box(n: Dictionary, ci: int) -> void:
	var choices: Array = n["choices"]
	var c: Dictionary = choices[ci]
	var box := PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = Color(1, 1, 1, 0.04)
	st.set_border_width_all(1)
	st.border_color = Color(1, 1, 1, 0.12)
	st.set_content_margin_all(6)
	box.add_theme_stylebox_override("panel", st)
	_form.add_child(box)
	var v := VBoxContainer.new()
	box.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	_label(head, "Choice %d" % (ci + 1)).add_theme_color_override("font_color", Color("#e8d27a"))
	head.add_child(Control.new())
	head.get_child(-1).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn(head, "↑", func(): if ci > 0: choices.insert(ci - 1, choices.pop_at(ci)); _changed(); _show_line())
	_btn(head, "↓", func(): if ci < choices.size() - 1: choices.insert(ci + 1, choices.pop_at(ci)); _changed(); _show_line())
	_btn(head, "✕", func():
		choices.remove_at(ci)
		if choices.is_empty():
			n.erase("choices")
		_changed(true)
		_show_line())
	var t := LineEdit.new()
	t.text = str(c.get("text", ""))
	t.placeholder_text = "What the player can say"
	t.text_changed.connect(func(s): _put(c, "text", s))
	v.add_child(t)
	var cr := HBoxContainer.new()
	v.add_child(cr)
	_label(cr, "Only if")
	_cond_field(cr, c, "if")

	var chk := CheckBox.new()
	chk.text = "Roll a skill check"
	chk.button_pressed = c.has("check")
	v.add_child(chk)
	chk.toggled.connect(func(on):
		if on:
			c["check"] = {"skill": "persuasion", "dc": 12}
			c["success"] = str(c.get("next", ""))
			c["failure"] = ""
			c.erase("next")
		else:
			c["next"] = str(c.get("success", ""))
			for k in ["check", "success", "failure"]:
				c.erase(k)
		_changed(true)
		_show_line())
	if c.has("check"):
		var ck: Dictionary = c["check"]
		var r1 := HBoxContainer.new()
		v.add_child(r1)
		_label(r1, "Skill")
		var sk := OptionButton.new()
		var rs := _ruleset()   # the skills/stats/saves come from this dialogue's ruleset
		var stat_ids := rs.stats()
		for o in rs.check_ids():
			sk.add_item(str(o).capitalize() if not o in stat_ids else o.to_upper())
			sk.set_item_metadata(sk.item_count - 1, o)
			if o == ck.get("skill", ""):
				sk.select(sk.item_count - 1)
		if sk.selected < 0 and str(ck.get("skill", "")) != "":   # another ruleset's id (a BRP adventure's): keep it, don't silently change it
			sk.add_item("%s (other ruleset)" % ck["skill"])
			sk.set_item_metadata(sk.item_count - 1, str(ck["skill"]))
			sk.select(sk.item_count - 1)
		sk.item_selected.connect(func(i): ck["skill"] = sk.get_item_metadata(i); _changed())
		r1.add_child(sk)
		_label(r1, "Difficulty")
		var dc := SpinBox.new()
		dc.min_value = 5
		dc.max_value = 30
		dc.value = int(ck.get("dc", 12))
		dc.tooltip_text = rs.dc_hint()
		dc.value_changed.connect(func(x): ck["dc"] = int(x); _changed())
		r1.add_child(dc)
		_label(r1, "Who rolls")
		var wh := OptionButton.new()
		var whos := [["Best in party", "best"], ["Party leader", "leader"], ["The player", "player"], ["Everyone (all must pass)", "all"]]
		for u in GameData.table("start").get("companions", []):
			whos.append([str(GameData.content("units").get(u, {}).get("name", u)), u])
		for w in whos:
			wh.add_item(w[0])
			wh.set_item_metadata(wh.item_count - 1, w[1])
			if w[1] == ck.get("who", "best"):
				wh.select(wh.item_count - 1)
		wh.item_selected.connect(func(i):
			if wh.get_item_metadata(i) == "best":
				ck.erase("who")
			else:
				ck["who"] = wh.get_item_metadata(i)
			_changed())
		r1.add_child(wh)
		var rv := HBoxContainer.new()
		v.add_child(rv)
		var opp := CheckBox.new()
		opp.text = "Opposed by"
		opp.tooltip_text = "Contested: instead of a fixed Difficulty, they roll d20 + their ability modifier."
		opp.button_pressed = ck.has("vs")
		rv.add_child(opp)
		opp.toggled.connect(func(on):
			if on:
				ck["vs"] = {"unit": "", "stat": "cha"}
			else:
				ck.erase("vs")
			_changed()
			_show_line())
		if ck.has("vs"):
			var vs: Dictionary = ck["vs"]
			_pick_row(rv, "", vs, "unit", GameData.content("units").keys().filter(func(k): return not str(k).begins_with("_")))
			_pick_row(rv, "using", vs, "stat", Array(_ruleset().stats()))
			dc.editable = false
			dc.tooltip_text = "Not used: the opponent rolls."
		var r2 := HBoxContainer.new()
		v.add_child(r2)
		_label(r2, "Pass → ")
		_target(r2, str(c.get("success", "")), func(x): _put(c, "success", x))
		_label(r2, "  Fail → ")
		_target(r2, str(c.get("failure", "")), func(x): _put(c, "failure", x))
		if _ruleset().has_partial_results():   # PbtA 7-9: mixed result
			_label(r2, "  Partial → ")
			_target(r2, str(c.get("partial", "")), func(x): _put(c, "partial", x))
	else:
		var r := HBoxContainer.new()
		v.add_child(r)
		_label(r, "Go to")
		_target(r, str(c.get("next", "")), func(x): _put(c, "next", x))
	_flag_rows(v, c, "set", "Picking it sets a flag", "true")
	_flag_rows(v, c, "approve", "Companions who approve (+) or disapprove (-) of this choice", "1")
	_reward_row(v, c)


# --- Field helpers ---------------------------------------------------------------------------

## Store a value; "" removes the key so the JSON stays clean.
func _put(d: Dictionary, key: String, value) -> void:
	if value is String and value == "":
		d.erase(key)
	else:
		d[key] = value
	_changed(key in ["next", "else", "success", "failure"])


## Dropdown of lines to jump to, "(end conversation)", and "+ new line...".
func _target(parent: Control, current: String, on_pick: Callable) -> void:
	var ob := OptionButton.new()
	ob.custom_minimum_size.x = 240
	ob.fit_to_longest_item = false
	ob.clip_text = true
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ob.add_item(END)
	ob.set_item_metadata(0, "")
	for id in nodes():
		ob.add_item(_line_label(id).left(60))
		ob.set_item_metadata(ob.item_count - 1, id)
		if id == current:
			ob.select(ob.item_count - 1)
	if current != "" and not nodes().has(current):
		ob.add_item("⚠ missing: " + current)
		ob.set_item_metadata(ob.item_count - 1, current)
		ob.select(ob.item_count - 1)
	ob.add_item(NEW_LINE)
	ob.set_item_metadata(ob.item_count - 1, NEW_LINE)
	ob.item_selected.connect(func(i):
		var v: String = ob.get_item_metadata(i)
		if v == NEW_LINE:
			var from := sel
			var id := _add_line()
			sel = from
			on_pick.call(id)
			select_line(id)   # jump straight to writing it
		else:
			on_pick.call(v))
	parent.add_child(ob)


func _portrait_specs() -> Array:
	var out: Array = []
	for id in Portraits.known_ids():
		out.append(id)
		for e in Portraits.expressions(id):
			if e != "neutral":
				out.append("%s:%s" % [id, e])
	return out


func _stage_put(n: Dictionary, side: String, spec: String) -> void:
	var st: Dictionary = n.get("stage", {}) if n.get("stage", {}) is Dictionary else {}
	if spec == "":
		st.erase(side)
	else:
		st[side] = spec
	if st.is_empty():
		n.erase("stage")
	else:
		n["stage"] = st
	_changed()


func _cond_field(parent: Control, d: Dictionary, key: String) -> void:
	var e := _suggest_field(parent, str(d.get(key, "")), _known_flags(), "e.g.  met_guard   or   !bandits_paid   or   gold >= 20",
		func(t): _put(d, key, t), true)
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.tooltip_text = "A flag name means 'if it's set'. ! means 'not'. Combine with and / or. Numbers: gold >= 20, approval_wizard > 3."


## LineEdit + a ▾ menu of known values. insert=true appends (for conditions) instead of replacing.
func _suggest_field(parent: Control, text: String, options: Array, hint: String, on_change: Callable, insert := false) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.placeholder_text = hint
	e.text_changed.connect(on_change)
	parent.add_child(e)
	if not options.is_empty():
		var m := MenuButton.new()
		m.text = "▾"
		m.tooltip_text = "Pick one that's already used"
		for o in options:
			m.get_popup().add_item(str(o))
		m.get_popup().index_pressed.connect(func(i):
			var o := m.get_popup().get_item_text(i)
			e.text = (e.text + (" and " if e.text.strip_edges() != "" else "") + o) if insert else o
			on_change.call(e.text))
		parent.add_child(m)
	return e


func _flag_rows(parent: Control, d: Dictionary, key: String, title: String, default_value: String) -> void:
	var flags: Dictionary = d.get(key, {})
	_hint(parent, title)
	for f in flags.keys():
		var r := HBoxContainer.new()
		parent.add_child(r)
		var name_e := _suggest_field(r, str(f), _known_flags(), "flag_name", func(_t): pass)
		name_e.custom_minimum_size.x = 200
		_label(r, "=")
		var val := LineEdit.new()
		val.text = JSON.stringify(flags[f])
		val.custom_minimum_size.x = 70
		r.add_child(val)
		var commit := func(_t = null):
			var nf := name_e.text.strip_edges()
			var parsed = JSON.parse_string(val.text)
			flags.erase(f)
			if nf != "":
				flags[nf] = parsed if parsed != null else val.text
			d[key] = flags
			if flags.is_empty():
				d.erase(key)
			_changed()
		name_e.text_submitted.connect(commit)
		name_e.focus_exited.connect(commit)
		val.text_submitted.connect(commit)
		val.focus_exited.connect(commit)
		_btn(r, "✕", func(): flags.erase(f); d[key] = flags; if flags.is_empty(): d.erase(key); _changed(); _show_line())
	_btn(parent, "+ " + title.to_lower(), func():
		var nf := "new_flag"
		var i := 1
		while flags.has(nf):
			i += 1
			nf = "new_flag_%d" % i
		flags[nf] = JSON.parse_string(default_value)
		d[key] = flags
		_changed()
		_show_line())


func _reward_row(parent: Control, d: Dictionary) -> void:
	var r := HBoxContainer.new()
	parent.add_child(r)
	_label(r, "XP for the party")
	var xp := SpinBox.new()
	xp.max_value = 5000
	xp.step = 5
	xp.value = int(d.get("xp", 0))
	xp.value_changed.connect(func(v): _put(d, "xp", int(v)) if v > 0 else _put(d, "xp", ""))
	r.add_child(xp)


func _give_rows(parent: Control, d: Dictionary, key := "give") -> void:
	var give: Dictionary = d.get(key, {})
	_hint(parent, "Give the party items or gold" if key == "give" else "Take items or gold from the party (quest items, payment)")
	var items: Array = ["gold"] + GameData.table("items").keys().filter(func(k): return not str(k).begins_with("_"))
	for it in give.keys():
		var r := HBoxContainer.new()
		parent.add_child(r)
		var ob := OptionButton.new()
		for x in items:
			ob.add_item(str(GameData.table("items").get(x, {}).get("name", x)) if x != "gold" else "Gold")
			ob.set_item_metadata(ob.item_count - 1, x)
			if x == it:
				ob.select(ob.item_count - 1)
		r.add_child(ob)
		var q := SpinBox.new()
		q.min_value = 1
		q.max_value = 9999
		q.value = int(give[it])
		r.add_child(q)
		ob.item_selected.connect(func(i):
			var cnt: int = give[it]
			give.erase(it)
			give[ob.get_item_metadata(i)] = cnt
			_changed()
			_show_line())
		q.value_changed.connect(func(v): give[it] = int(v); _changed())
		_btn(r, "✕", func(): give.erase(it); if give.is_empty(): d.erase(key); _changed(); _show_line())
	_btn(parent, "+ give something" if key == "give" else "+ take something", func():
		give["gold"] = int(give.get("gold", 0)) + 10
		d[key] = give
		_changed()
		_show_line())


func _event_box(parent: Control, n: Dictionary) -> void:
	var ev: Dictionary = n.get("event", {})
	var ob := OptionButton.new()
	for e in EVENTS:
		ob.add_item(e[0])
		ob.set_item_metadata(ob.item_count - 1, e[1])
		if e[1] == ev.get("type", ""):
			ob.select(ob.item_count - 1)
	parent.add_child(ob)
	ob.item_selected.connect(func(i):
		var t: String = ob.get_item_metadata(i)
		if t == "":
			n.erase("event")
		else:
			n["event"] = {"type": t}
		_changed()
		_show_line())
	match str(ev.get("type", "")):
		"leave":
			var lr := HBoxContainer.new()
			parent.add_child(lr)
			_label(lr, "Group")
			_suggest_field(lr, str(ev.get("group", "")), _room_groups(), "the 'group' on the Units that walk off", func(t): _put(ev, "group", t))
		"start_combat":
			var r := HBoxContainer.new()
			parent.add_child(r)
			_label(r, "Group")
			_suggest_field(r, str(ev.get("group", "")), _room_groups(), "the 'group' on the enemy Units", func(t): _put(ev, "group", t))
			_label(r, "Also set flag")
			_suggest_field(r, str(ev.get("flag", "")), _known_flags(), "optional, e.g. bandits_hostile", func(t): _put(ev, "flag", t))
			var sur := CheckBox.new()
			sur.text = "We strike first (they start Surprised)"
			sur.button_pressed = ev.get("surprise", false)
			sur.toggled.connect(func(on): _put(ev, "surprise", true if on else ""))
			parent.add_child(sur)
		"recruit":
			_pick_row(parent, "Companion", ev, "unit", _companion_ids())
			_hint(parent, "Joins the party if there's room, else waits at camp. Their copy in this room leaves with you.")
		"allies":
			_pick_row(parent, "Who", ev, "unit", GameData.content("units").keys().filter(func(k): return not str(k).begins_with("_")))
			var r := HBoxContainer.new()
			parent.add_child(r)
			_label(r, "How many")
			var cnt := SpinBox.new()
			cnt.min_value = 1
			cnt.max_value = 6
			cnt.value = int(ev.get("count", 1))
			cnt.value_changed.connect(func(x): _put(ev, "count", int(x)))
			r.add_child(cnt)
			_hint(parent, "Computer-run helpers: follow you between rooms and fight on your side. Copies of them in this room come along.")
		"dismiss_allies":
			_hint(parent, "All allies leave.")
		"heal_party":
			var r := HBoxContainer.new()
			parent.add_child(r)
			_label(r, "Heal")
			_suggest_field(r, str(ev.get("amount", "4d4+4")), ["2d4+2", "4d4+4", "8d4+8"], "dice", func(t): _put(ev, "amount", t))
			_label(r, "Once per character, remembered as")
			_suggest_field(r, str(ev.get("once", "")), [], "optional, e.g. healing_pool", func(t): _put(ev, "once", t))
		"party_select":
			_hint(parent, "Opens the party screen (at camp, after the talk).")
		"end_adventure":
			var r := HBoxContainer.new()
			parent.add_child(r)
			_label(r, "Title")
			_suggest_field(r, str(ev.get("title", "")), [], "The End", func(t): _put(ev, "title", t))
			_label(r, "Line")
			_suggest_field(r, str(ev.get("text", "")), [], "[PLACEHOLDER]", func(t): _put(ev, "text", t)).size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_hint(parent, "Shows the ending card and the credits, then goes back to the title screen. Flags stay in the save.")
		"open_shop":
			_pick_row(parent, "Shop", ev, "shop", GameData.table("shops").keys().filter(func(k): return not str(k).begins_with("_")))
		"cutscene":
			_pick_row(parent, "Cutscene", ev, "id", Array(GameData.file_ids("res://data/cutscenes/", "json")))
		"clash":
			_pick_row(parent, "Clash", ev, "id", GameData.table("clashes").keys().filter(func(k): return not str(k).begins_with("_")))
		"travel":
			_pick_row(parent, "Room", ev, "room", Array(GameData.file_ids("res://rooms/", "tscn")))
			var r := HBoxContainer.new()
			parent.add_child(r)
			_label(r, "Arrive at spawn")
			_suggest_field(r, str(ev.get("spawn", "")), [], "start", func(t): _put(ev, "spawn", t))
			var r2 := HBoxContainer.new()
			parent.add_child(r2)
			_label(r2, "Card text")
			_suggest_field(r2, str(ev.get("text", "")), [], "optional, e.g. Next morning...", func(t): _put(ev, "text", t)).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		"chapter":
			var r := HBoxContainer.new()
			parent.add_child(r)
			_label(r, "Title")
			_suggest_field(r, str(ev.get("title", "")), [], "Chapter 2", func(t): _put(ev, "title", t))
			_label(r, "Line")
			_suggest_field(r, str(ev.get("text", "")), [], "[PLACEHOLDER]", func(t): _put(ev, "text", t)).size_flags_horizontal = Control.SIZE_EXPAND_FILL


## Companions the player can have (units with a class).
func _companion_ids() -> Array:
	var u: Dictionary = GameData.content("units")
	return u.keys().filter(func(k): return u[k] is Dictionary and u[k].has("class"))


func _pick_row(parent: Control, label: String, d: Dictionary, key: String, options: Array) -> void:
	var r := HBoxContainer.new()
	parent.add_child(r)
	_label(r, label)
	var ob := OptionButton.new()
	ob.add_item("(choose)")
	ob.set_item_metadata(0, "")
	for o in options:
		ob.add_item(str(o))
		ob.set_item_metadata(ob.item_count - 1, str(o))
		if str(o) == str(d.get(key, "")):
			ob.select(ob.item_count - 1)
	ob.item_selected.connect(func(i): _put(d, key, ob.get_item_metadata(i)))
	r.add_child(ob)


# --- What's already used (for the ▾ menus) ----------------------------------------------------

func _all_dialogue() -> Array:
	var out: Array = []
	for id in GameData.file_ids(DIR, "json"):
		var d = JSON.parse_string(FileAccess.get_file_as_string(DIR + id + ".json"))
		if d is Dictionary:
			out.append(d)
	if file_id != "":
		out.append(data)
	return out


func _known(field: String) -> Array:
	var seen := {}
	for d in _all_dialogue():
		for n in d.get("nodes", {}).values():
			var v := str(n.get(field, ""))
			if v != "":
				seen[v] = true
	var out := seen.keys()
	out.sort()
	return out


func _known_flags() -> Array:
	var seen := {}
	var word := RegEx.create_from_string("[A-Za-z_][A-Za-z0-9_]*")
	var skip := ["and", "or", "not", "true", "false"]
	for d in _all_dialogue():
		for n in d.get("nodes", {}).values():
			var parts: Array = [n] + n.get("choices", [])
			for p in parts:
				for key in ["set", "add"]:
					for f in p.get(key, {}):
						seen[f] = true
				for m in word.search_all(str(p.get("if", ""))):
					if not m.get_string() in skip:
						seen[m.get_string()] = true
			if n.get("event", {}).has("flag"):
				seen[str(n["event"]["flag"])] = true
	for u in GameData.table("start").get("companions", []):
		seen["approval_" + str(u)] = true
	seen["gold"] = true
	var out := seen.keys()
	out.sort()
	return out


func _room_groups() -> Array:
	var seen := {}
	var rx := RegEx.create_from_string("group = \"([^\"]+)\"")
	for f in GameData.file_ids("res://rooms/", "tscn"):
		for m in rx.search_all(FileAccess.get_file_as_string("res://rooms/%s.tscn" % f)):
			seen[m.get_string(1)] = true
	return seen.keys()


# --- Problems ---------------------------------------------------------------------------------

## Returns {line id: true} for lines with a problem, and fills the Problems box.
func _refresh_problems() -> Dictionary:
	var bad := {}
	var msgs: Array = []
	if file_id == "":
		_problems.text = ""
		return bad
	if not nodes().has(str(data.get("start", ""))):
		msgs.append("No first line (select one and click Make first).")
	var reached := {str(data.get("start", "")): true}
	for id in nodes():
		var n: Dictionary = nodes()[id]
		var links: Array = [["next", n], ["else", n]]
		for c in n.get("choices", []):
			links += [["next", c], ["success", c], ["failure", c], ["partial", c]]
			if str(c.get("text", "")).strip_edges() == "":
				msgs.append("%s: a choice has no text." % id)
				bad[id] = true
			var sk := str(c.get("check", {}).get("skill", ""))
			if c.has("check") and not _ruleset().is_check_id(sk):
				msgs.append("%s: unknown skill '%s'." % [id, sk])
				bad[id] = true
		for l in links:
			var t := str(l[1].get(l[0], ""))
			if t != "":
				reached[t] = true
				if not nodes().has(t):
					msgs.append("%s: goes to '%s', which doesn't exist." % [id, t])
					bad[id] = true
		for it in n.get("give", {}):
			if it != "gold" and not GameData.table("items").has(it):
				msgs.append("%s: gives unknown item '%s'." % [id, it])
				bad[id] = true
		if n.get("event", {}).get("type", "") == "start_combat" and str(n["event"].get("group", "")) == "":
			msgs.append("%s: fight has no group." % id)
			bad[id] = true
	for id in nodes():
		if not reached.has(id):
			msgs.append("[color=#aaaaaa]%s: nothing leads here yet.[/color]" % id)
	_problems.text = "[color=#7adf7a]None.[/color]" if msgs.is_empty() else "\n".join(msgs.map(func(m): return "• " + m))
	return bad


# --- Test ----------------------------------------------------------------------------------

func _test() -> void:
	if file_id == "":
		return
	save()
	# Play the game straight into this conversation (main.gd reads "--talk <id>"), in the adventure and
	# room where it is used: a talk prop / unit naming it, or a unit whose units.json "dialogue" is it.
	PlaytestLaunch.launch(self, file_id, "--talk " + file_id)


# --- Small UI helpers -------------------------------------------------------------------------

func _heading(parent: Control, text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", Color("#e8d27a"))
	parent.add_child(l)
	return l


func _label(parent: Control, text: String) -> Label:
	var l := Label.new()
	l.text = text
	parent.add_child(l)
	return l


func _hint(parent: Control, text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", 11)
	l.modulate = Color(1, 1, 1, 0.65)
	if parent is HBoxContainer:   # beside a field: take the leftover width, or autowrap squeezes it to one letter per line
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.custom_minimum_size.x = 160
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	parent.add_child(l)
	return l


func _btn(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


# --- Self-test: godot --headless --editor --path . -- --psx-dialogue-selftest ---------------------

func selftest_steps() -> void:
	await get_tree().create_timer(2.0).timeout
	refresh_files()
	print("[dlg-selftest] files: ", GameData.file_ids(DIR, "json").size(), " folders: ", _files.get_root().get_child_count())
	for id in GameData.file_ids(DIR, "json"):   # open + save must not change existing files
		var before = JSON.parse_string(FileAccess.get_file_as_string(DIR + id + ".json"))
		open_file(id)
		for n in nodes():
			select_line(n)   # builds every form
		save()
		var after = JSON.parse_string(FileAccess.get_file_as_string(DIR + id + ".json"))
		print("[dlg-selftest] round trip %s: %s" % [id, "same" if JSON.stringify(before) == JSON.stringify(after) else "CHANGED"])
	_new_name.text = "selftest_talk"
	_new_file()
	nodes()["start"]["speaker"] = "Guard"
	nodes()["start"]["text"] = "[PLACEHOLDER] Halt."
	nodes()["start"]["choices"] = [{"text": "Bluff", "check": {"skill": "deception", "dc": 13}, "success": "", "failure": ""}]
	var ok_id := _add_line()
	nodes()["start"]["choices"][0]["success"] = ok_id
	nodes()[ok_id]["text"] = "[PLACEHOLDER] Go on."
	nodes()[ok_id]["event"] = {"type": "start_combat"}
	_rename(ok_id, "let_in")
	select_line("start")
	save()
	var probs := _problems.get_parsed_text()
	var back = JSON.parse_string(FileAccess.get_file_as_string(DIR + "selftest_talk.json"))
	print("[dlg-selftest] saved: success=%s, problems=%s" % [back["nodes"]["start"]["choices"][0]["success"], probs.replace("\n", " | ")])
	print("[dlg-selftest] form children: ", _form.get_child_count())
	DirAccess.remove_absolute(ProjectSettings.globalize_path(DIR + "selftest_talk.json"))
