@tool
extends StoryBase
## A Story database tab: one table (units, items, statuses, shops, classes, animations) as a searchable list and a
## form. The source picker switches between 5e (data/<table>.json) and each data system that has the table
## (data/systems/<id>/<table>.json). Fields come from `fields` ([key, kind, hint]); everything else on an
## entry is kept and editable as JSON under "Other fields". Saves as you edit, back to the file it came from.
## Kinds: text, long, int, float, bool, color, enum:a|b|c, ref:<what>, refs:<what>, map:<what> (id -> number),
## json. <what>: items, abilities, statuses, sprites, dialogue, sfx, animations, units, music.

signal opened(id: String)

var table := ""                 # "units"
var title := ""
var fields: Array = []          # [[key, kind, hint], ...]
var notes := ""                 # hint under the list
var core_only := false          # 5e only (classes, animations)
var make_extra: Callable        # optional: func(form: VBoxContainer, entry: Dictionary) -> void, after the fields

var source := ""                # "" = 5e, else a system id
var sel := ""
var data: Dictionary = {}
var _src: OptionButton
var _filter: LineEdit
var _list: ItemList
var _form: VBoxContainer
var _new_name: LineEdit
var _ref_cache: Dictionary = {}


func setup(p_table: String, p_title: String, p_fields: Array, p_notes := "", p_core_only := false) -> void:
	table = p_table
	title = p_title
	fields = p_fields
	notes = p_notes
	core_only = p_core_only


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
	_heading(left, title)
	_src = OptionButton.new()
	_src.item_selected.connect(func(i): open_source(str(_src.get_item_metadata(i))))
	left.add_child(_src)
	_filter = LineEdit.new()
	_filter.placeholder_text = "Search..."
	_filter.text_changed.connect(func(_t): _relist())
	left.add_child(_filter)
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(func(i): sel = str(_list.get_item_metadata(i)); _show())
	left.add_child(_list)
	var nr := HBoxContainer.new()
	left.add_child(nr)
	_new_name = LineEdit.new()
	_new_name.placeholder_text = "new_id"
	_new_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nr.add_child(_new_name)
	_btn(nr, "New", func(): _new_entry(false))
	_btn(nr, "Copy", func(): _new_entry(true)).tooltip_text = "New entry copied from the selected one"
	if notes != "":
		_hint(left, notes)
	_status = _hint(left, "")
	refresh_files()


func path_for(src: String) -> String:
	return "res://data/%s.json" % table if src == "" else "res://data/systems/%s/%s.json" % [src, table]


func sources() -> Array:
	var out: Array = [""]
	if core_only:
		return out
	for id in RulesetCustom.system_ids():
		if FileAccess.file_exists(path_for(str(id))):
			out.append(str(id))
	return out


func refresh_files() -> void:
	if _src == null:
		return
	_ref_cache.clear()
	_src.clear()
	for s in sources():
		_src.add_item("5e (data/%s.json)" % table if s == "" else str(s))
		_src.set_item_metadata(_src.item_count - 1, s)
	open_source(source if sources().has(source) else "", sel)


func open_source(src: String, keep := "") -> void:
	if _save_timer and not _save_timer.is_stopped():
		save()
	source = src
	data = read_json(path_for(src))
	sel = keep if data.has(keep) else ""
	for i in _src.item_count:
		if str(_src.get_item_metadata(i)) == src:
			_src.select(i)
	_relist()
	_show()


## Open an entry from another tab (links).
func open_entry(src: String, id: String) -> void:
	open_source(src, id)


func _relist() -> void:
	_list.clear()
	var f := _filter.text.strip_edges().to_lower()
	var ids: Array = data.keys().filter(func(k): return not str(k).begins_with("_") and data[k] is Dictionary)
	ids.sort()
	for id in ids:
		var nm := str(data[id].get("name", id))
		if f != "" and not (f in str(id).to_lower() or f in nm.to_lower()):
			continue
		var i := _list.add_item("%s  (%s)" % [nm, id])
		_list.set_item_metadata(i, id)
		if id == sel:
			_list.select(i)


func save() -> void:
	_save_timer.stop()
	if data.is_empty():
		return
	write_json(path_for(source), data)
	if _status:
		_status.text = "Saved " + path_for(source).trim_prefix("res://")


## A new unit in a system's file gets that system's ruleset/system keys (I4), taken from a sibling unit,
## so it no longer has to be copied (with its hidden fields) to get them. Files whose units carry no such
## keys (the system is implied by the file) stay as they are.
func _stamp_system(e: Dictionary) -> void:
	var best: Dictionary = {}
	for k in data:
		var u = data[k]
		if u is Dictionary and (u.has("system") or (u.has("ruleset") and not best.has("ruleset"))):
			best = u
			if u.has("system"):
				break
	for key in ["ruleset", "system"]:
		if best.has(key):
			e[key] = str(best[key])

func _changed(relist := false) -> void:
	_changed_soon()
	if relist:
		_relist()


func _new_entry(copy: bool) -> void:
	var id := AssetImporter.slug(_new_name.text if _new_name.text != "" else "new_" + table.trim_suffix("s"))
	if source != "" and not id.begins_with(source + "_"):
		id = source + "_" + id   # a system's ids start with its id (the validator checks it)
	while data.has(id):
		id += "_2"
	var e: Dictionary = data[sel].duplicate(true) if copy and data.has(sel) else {}
	e["name"] = id.trim_prefix(source + "_").replace("_", " ").capitalize() if not copy else str(e.get("name", id))
	if not copy and table == "units" and source != "":
		_stamp_system(e)
	data[id] = e
	sel = id
	_new_name.text = ""
	_changed(true)
	_show()


var _head: Label


func _show() -> void:
	for c in _form.get_children():
		c.queue_free()
	if sel == "" or not data.has(sel) or not data[sel] is Dictionary:
		_empty_state(_form, "Pick an entry on the left, or make one.")
		return
	var e: Dictionary = data[sel]
	_head = _heading(_form, "%s  (%s)" % [str(e.get("name", sel)), sel])
	var known := {}
	for f in fields:
		known[str(f[0])] = true
		_field_row(e, f)
	if make_extra.is_valid():
		make_extra.call(_form, e)
	_other_fields(e, known)
	_heading(_form, "")
	_btn(_form, "Delete " + sel, func():
		data.erase(sel)
		sel = ""
		_changed(true)
		_show())
	opened.emit(sel)


func _row(label: String, hint := "") -> HBoxContainer:
	var r := HBoxContainer.new()
	_form.add_child(r)
	var l := _label(r, label)
	l.custom_minimum_size.x = 130
	if hint != "":
		l.tooltip_text = hint
		r.tooltip_text = hint
	return r


func _put(e: Dictionary, key: String, v) -> void:
	if (v is String and v == "") or (v is Array and v.is_empty()) or (v is Dictionary and v.is_empty()):
		e.erase(key)
	else:
		e[key] = v
	if key == "name" and is_instance_valid(_head):
		_head.text = "%s  (%s)" % [str(e.get("name", sel)), sel]
	_changed(key == "name")


func _field_row(e: Dictionary, f: Array) -> void:
	var key: String = f[0]
	var kind: String = f[1]
	var hint: String = f[2] if f.size() > 2 else ""
	var r := _row(key.replace("_", " ").capitalize(), hint)
	if kind == "text" or kind == "long":
		var le := LineEdit.new()
		le.text = str(e.get(key, ""))
		le.placeholder_text = hint
		le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		le.text_changed.connect(func(t): _put(e, key, t))
		r.add_child(le)
	elif kind == "int" or kind == "float":
		var has := e.has(key)
		var cb := CheckBox.new()
		cb.button_pressed = has
		cb.tooltip_text = "Set (unticked = not in the file: the game's default)"
		r.add_child(cb)
		var sp := _spin(r, float(e.get(key, 0)), -100000, 100000, 1.0 if kind == "int" else 0.05, func(v):
			if cb.button_pressed:
				e[key] = int(v) if kind == "int" else v
				_changed())
		sp.editable = has
		cb.toggled.connect(func(on):
			sp.editable = on
			if on:
				e[key] = int(sp.value) if kind == "int" else sp.value
			else:
				e.erase(key)
			_changed())
	elif kind == "bool":
		var cb := CheckBox.new()
		cb.button_pressed = bool(e.get(key, false))
		cb.toggled.connect(func(on): _put(e, key, on if on else ""))
		r.add_child(cb)
	elif kind == "color":
		var cp := ColorPickerButton.new()
		cp.color = Color(str(e.get(key, "#808080")))
		cp.custom_minimum_size.x = 60
		cp.color_changed.connect(func(c): e[key] = "#" + c.to_html(false); _changed())
		r.add_child(cp)
		_btn(r, "✕", func(): e.erase(key); _changed(); _show())
	elif kind.begins_with("enum:"):
		var opts: Array = [""] + Array(kind.trim_prefix("enum:").split("|"))
		_option(r, opts, str(e.get(key, "")), func(v): _put(e, key, str(v)), ["(not set)"] + opts.slice(1))
	elif kind.begins_with("ref:"):
		_suggest_field(r, str(e.get(key, "")), refs(kind.trim_prefix("ref:")), hint, func(t): _put(e, key, t))
		_ref_extras(r, kind.trim_prefix("ref:"), func(): return str(e.get(key, "")))
	elif kind.begins_with("refs:"):
		var cur: Array = e.get(key, []) if e.get(key) is Array else []
		var le := _suggest_field(r, ", ".join(cur.map(func(x): return str(x))), refs(kind.trim_prefix("refs:")), hint, func(t):
			_put(e, key, Array(t.split(",", false)).map(func(x): return x.strip_edges()).filter(func(x): return x != "")))
		le.tooltip_text = "Comma-separated ids; ▾ adds one"
		_list_append_menu(le)
	elif kind.begins_with("map:"):
		_map_rows(e, key, kind.trim_prefix("map:"), r)
	else:   # json
		_json_box(r, e.get(key), func(v): _put(e, key, v if v != null else ""))


## ▾ on a refs field appends ", id" instead of replacing.
func _list_append_menu(le: LineEdit) -> void:
	var m: MenuButton = le.get_parent().get_child(le.get_index() + 1) if le.get_index() + 1 < le.get_parent().get_child_count() else null
	if m == null:
		return
	for c in m.get_popup().index_pressed.get_connections():
		m.get_popup().index_pressed.disconnect(c["callable"])
	m.get_popup().index_pressed.connect(func(i):
		var o := m.get_popup().get_item_text(i)
		le.text = (le.text + ", " + o) if le.text.strip_edges() != "" else o
		le.text_changed.emit(le.text))


## Extra buttons beside a single reference: ▶ for sounds and music.
func _ref_extras(r: HBoxContainer, what: String, cur: Callable) -> void:
	if what == "sfx" or what == "music":
		_btn(r, "▶", func(): preview_audio(what, str(cur.call())))


## id -> number rows (loot, shop stock): a picker, a number and ✕ per row, plus "+ add".
func _map_rows(e: Dictionary, key: String, what: String, header: HBoxContainer) -> void:
	var m: Dictionary = e.get(key, {}) if e.get(key) is Dictionary else {}
	var add := MenuButton.new()
	add.text = "+ add ▾"
	add.flat = false
	for id in refs(what):
		add.get_popup().add_item(str(id))
	add.get_popup().index_pressed.connect(func(i):
		var mm: Dictionary = e.get(key, {}) if e.get(key) is Dictionary else {}
		mm[add.get_popup().get_item_text(i)] = 1
		e[key] = mm
		_changed()
		_show())
	header.add_child(add)
	for id in m.keys():
		var r := HBoxContainer.new()
		var pad := Control.new()
		pad.custom_minimum_size.x = 140
		r.add_child(pad)
		_form.add_child(r)
		var l := _label(r, str(id))
		l.custom_minimum_size.x = 160
		var k := str(id)
		_spin(r, float(m[id]), -1, 100000, 1, func(v): m[k] = int(v); _changed())
		if what == "items":
			var price = GameData.content("items").get(k, {}).get("price", null)
			var pl := _label(r, ("price %s" % str(AssetImporter._intify(price))) if price != null else ("" if k == "gold" else "no price"))
			pl.modulate = Color(1, 1, 1, 0.65)
		_btn(r, "✕", func():
			m.erase(k)
			_put(e, key, m)
			_show())


func _json_box(r: HBoxContainer, value, on_ok: Callable) -> void:
	var te := TextEdit.new()
	te.text = JSON.stringify(AssetImporter._intify(value) if value is Dictionary or value is Array else value, "\t") if value != null else ""
	te.custom_minimum_size = Vector2(0, clampf(te.get_line_count() * 18 + 12, 36, 220))
	te.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	te.placeholder_text = "JSON"
	te.text_changed.connect(func():
		if te.text.strip_edges() == "":
			on_ok.call(null)
			te.modulate = Color.WHITE
			return
		var j := JSON.new()
		if j.parse(te.text) == OK:
			te.modulate = Color.WHITE
			on_ok.call(j.data)
		else:
			te.modulate = Color(1, 0.6, 0.6))
	r.add_child(te)


## Every key the form has no widget for, as one JSON object (kept as is unless you edit it).
func _other_fields(e: Dictionary, known: Dictionary) -> void:
	var rest := {}
	for k in e:
		if not known.has(str(k)):
			rest[k] = e[k]
	_heading(_form, "Other fields")
	var r := HBoxContainer.new()
	_form.add_child(r)
	_json_box(r, rest, func(v):
		if not v is Dictionary:
			return
		for k in e.keys():
			if not known.has(str(k)) and not v.has(k):
				e.erase(k)
		for k in v:
			if not known.has(str(k)):
				e[k] = v[k]
		_changed())


## Ids for a picker kind (cached until the next refresh).
func refs(what: String) -> Array:
	if _ref_cache.has(what):
		return _ref_cache[what]
	var out: Array = []
	match what:
		"dialogue":
			out = Array(GameData.file_ids("res://data/dialogue", "json"))
		"sfx", "music":
			out = GameData.table("audio").get(what, {}).keys()
		"animations", "sprites":
			out = GameData.table(what).keys()
		"items":
			out = GameData.content("items").keys()
			out.append("gold")
		_:
			out = GameData.content(what).keys()
	out = out.filter(func(k): return not str(k).begins_with("_"))
	out.sort()
	_ref_cache[what] = out
	return out


var _player: AudioStreamPlayer


func preview_audio(what: String, id: String) -> void:
	if _player == null:
		_player = AudioStreamPlayer.new()
		add_child(_player)
	_player.stop()
	var path := str(GameData.table("audio").get(what, {}).get(id, {}).get("file", ""))
	if path != "" and ResourceLoader.exists(path):
		_player.stream = load(path)
		_player.play()


## --psx-system-selftest: open the first source, make a copy of the first entry, render, save, read back, delete.
func selftest() -> Array:
	var fails: Array = []
	open_source("")
	var ids: Array = data.keys().filter(func(k): return not str(k).begins_with("_") and data[k] is Dictionary)
	var before := FileAccess.get_file_as_string(path_for(""))
	if not ids.is_empty():
		sel = str(ids[0])
		_show()
	_new_name.text = "selftest_entry"
	_new_entry(not ids.is_empty())
	await get_tree().process_frame
	save()
	if not read_json(path_for("")).has("selftest_entry"):
		fails.append("%s: new entry not saved" % table)
	data.erase("selftest_entry")
	sel = ""
	save()
	if before != "" and FileAccess.get_file_as_string(path_for("")) != before and not read_json(path_for("")).has("selftest_entry"):
		pass   # formatting may differ; the entry is gone
	if read_json(path_for("")).has("selftest_entry"):
		fails.append("%s: entry not deleted" % table)
	if before != "":
		var f := FileAccess.open(path_for(""), FileAccess.WRITE)
		f.store_string(before)
		f.close()
	_show()
	return fails
