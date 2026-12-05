@tool
extends StoryBase
## Story > Systems: edit a data-driven rule system, data/systems/<id>/system.json (docs/system_format.md,
## played by the `custom` ruleset). One form per section of the format, a table of result bands with
## live odds, a dice tester, and the same Problems the game's validator reports.
## Editor-only: reads files with GameData (no autoloads); the ruleset object is a private RulesetCustom.

const DIR := "res://data/systems/"
const RESULTS := ["critical", "success", "partial", "fail", "fumble"]
const SLOTS := ["weapon", "ranged", "shield", "armor", "accessory"]
## Saved key order: the top level, then any record's known fields in this order, then the rest A-Z.
const TOP_ORDER := ["_doc", "format", "meta", "stats", "skills", "tags", "resolution", "band_on", "bands", "difficulty",
	"resources", "harm", "combat", "trackers", "tracker_flag_prefix", "advancement", "classes", "backgrounds", "creator", "text"]
const FIELD_ORDER := ["_doc", "id", "name", "label", "result", "values", "min", "max", "max_dc", "mod", "default", "start",
	"role", "refresh", "who", "hud", "spend", "on", "effect", "cost", "amount", "stat", "roll_mod", "auto", "text", "desc",
	"version", "author", "licence", "credit", "source_url", "family", "die", "dice", "direction", "max_steps", "success_on",
	"min_dice", "advantage", "base_target", "modifiers", "trained", "rank", "gear_field", "statuses", "mode", "ladder",
	"hint", "opposed", "hp", "base_hp", "skill", "skills", "equipment", "preset", "levels", "abilities", "picks"]

var sid := ""
var data: Dictionary = {}
var _rs := RulesetCustom.new()
var _list: ItemList
var _new_name: LineEdit
var _form: VBoxContainer
var _scroll: ScrollContainer
var _problems: RichTextLabel
var _odds: VBoxContainer
var _odds_target := 10
var _tester_out: RichTextLabel
var _tester := {"check": "", "trained": true, "rank": 0, "stat": 10, "extra": 0, "rung": 1, "target": 10, "adv": 0, "n": 1000}
var _content := {}   # abilities/items/statuses/units, read once per refresh
var problem_list: Array = []


func _ready() -> void:
	split_offset = 240
	_make_saver(save)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 230
	add_child(left)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)
	_form = VBoxContainer.new()
	_form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_form)
	_heading(left, "Systems")
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(func(i): open_system(str(_list.get_item_metadata(i))))
	left.add_child(_list)
	var nr := HBoxContainer.new()
	left.add_child(nr)
	_new_name = LineEdit.new()
	_new_name.placeholder_text = "new_system"
	_new_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nr.add_child(_new_name)
	_btn(nr, "New", func(): new_system(_new_name.text, false))
	_btn(nr, "Copy", func(): new_system(_new_name.text, true)).tooltip_text = "Duplicate the selected system under the new name"
	_hint(left, "A system is the rules of a tabletop RPG as data. Adventures pick one: \"ruleset\": \"custom\", \"system\": \"<id>\".")
	_heading(left, "Problems")
	_problems = RichTextLabel.new()
	_problems.bbcode_enabled = true
	_problems.fit_content = true
	_problems.custom_minimum_size.y = 120
	left.add_child(_problems)
	_status = _hint(left, "")
	refresh_files()


func refresh_files() -> void:
	if _list == null:
		return
	for t in ["abilities", "items", "statuses", "units"]:
		_content[t] = GameData.content(t)
	_relist()
	if sid != "" and not FileAccess.file_exists(_path(sid)):
		sid = ""
	if sid == "" and _list.item_count > 0:
		sid = str(_list.get_item_metadata(0))
	open_system(sid)


func _relist() -> void:
	_list.clear()
	for id in RulesetCustom.system_ids():
		var i := _list.add_item(id)
		_list.set_item_metadata(i, id)
		if id == sid:
			_list.select(i)


static func _path(id: String) -> String:
	return DIR + id + "/system.json"


func open_system(id: String) -> void:
	sid = id
	data = read_json(_path(id)) if id != "" else {}
	if not data.is_empty():
		_upgrade(data)
	_refresh_problems()
	_show()


## Format 1 -> 2 in memory (classes/backgrounds keyed by id -> lists); written on the next save.
static func _upgrade(d: Dictionary) -> void:
	for key in RulesetCustom.KEYED_LISTS:
		var v = d.get(key, [])
		if v is Dictionary:
			var arr: Array = []
			for k in v:
				var rec: Dictionary = {"id": str(k)}
				rec.merge(v[k])
				arr.append(rec)
			d[key] = arr
	d["format"] = 2


static func blank(id: String) -> Dictionary:
	return {"format": 2,
		"meta": {"name": id.replace("_", " ").capitalize(), "version": "1.0", "author": "", "licence": "", "credit": "", "source_url": ""},
		"stats": [], "skills": [{"id": "act", "name": "Act", "text": "Do something risky."}], "tags": [],
		"resolution": {"family": "pool_keep", "die": 6, "dice": 1, "max_steps": 2, "advantage": "modifier",
			"modifiers": {"trained": 1, "rank": "none", "stat": "none", "gear_field": "", "statuses": true}},
		"band_on": "value",
		"bands": [{"result": "success", "label": "SUCCESS", "min": 5}, {"result": "partial", "label": "PARTIAL", "min": 3, "max": 4},
			{"result": "fail", "label": "FAILURE", "max": 2}],
		"difficulty": {"mode": "ladder", "ladder": [{"max_dc": 7, "mod": 1, "label": "Easy"}, {"max_dc": 12, "mod": 0, "label": "Standard"},
			{"max_dc": 99, "mod": -1, "label": "Hard"}], "hint": "", "opposed": 10},
		"resources": [{"id": "hp", "name": "HP", "role": "hp"}],
		"harm": {"hp_field": "hp", "armor_field": "armor", "armor_max": 2, "armor_mode": "steps", "wounded_at": 0.5, "wounded_mod": -1,
			"absorb": "", "thresholds": [], "risk_partial": 0.5},
		"combat": {"turn_order": "party_first", "initiative_skill": "", "party_attack": "roll", "enemy_attack": "target_defends",
			"default_skill": "act", "defend_skill": "", "damage": "weapon", "critical_damage": "none", "on_partial_attack": {},
			"defend_partial_damage": 0.5},
		"trackers": {}, "tracker_flag_prefix": id + "_track_",
		"advancement": {"mode": "none", "level_cap": 1, "xp": [], "per_level": {}},
		"classes": [{"id": id + "_hero", "name": "Hero", "desc": "", "hp": 6, "skills": ["act"], "equipment": {}, "levels": {"1": {"abilities": []}}, "picks": []}],
		"backgrounds": [],
		"creator": {"mode": "array", "array": [10, 10, 10, 10, 10, 10], "tabs": ["Identity", "Picks", "Look"], "picks_title": "Picks", "note": ""},
		"text": {"bonus_word": "step", "keep_text": true}}


## New system `name` (slugged): blank, or a copy of the open one. Returns its id ("" if it exists).
func new_system(name: String, copy: bool) -> String:
	var id := AssetImporter.slug(name if name.strip_edges() != "" else "new_system")
	if FileAccess.file_exists(_path(id)):
		_status.text = "%s already exists." % id
		return ""
	var d: Dictionary = data.duplicate(true) if copy and not data.is_empty() else blank(id)
	if copy:
		d["meta"]["name"] = str(d["meta"].get("name", "")) + " (copy)"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR + id))
	write_json(_path(id), tidy(d))
	_new_name.text = ""
	sid = id
	_relist()
	open_system(id)
	return id


func delete_system(id: String) -> void:
	var dir := ProjectSettings.globalize_path(DIR + id)
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + f)
	DirAccess.remove_absolute(dir)
	_rs = RulesetCustom.new()
	sid = ""
	refresh_files()


func save() -> void:
	_save_timer.stop()
	if sid == "" or data.is_empty():
		return
	write_json(_path(sid), tidy(data))
	_status.text = "Saved." if problem_list.is_empty() else "Saved (with %d problem(s))." % problem_list.size()


## A copy with stable key order (TOP_ORDER, FIELD_ORDER, then A-Z).
static func tidy(v: Variant, top := true) -> Variant:
	if v is Dictionary:
		var order: Array = TOP_ORDER if top else FIELD_ORDER
		var keys: Array = v.keys()
		keys.sort_custom(func(a, b):
			var ia := order.find(str(a))
			var ib := order.find(str(b))
			if ia >= 0 and ib >= 0:
				return ia < ib
			if ia >= 0 or ib >= 0:
				return ia >= 0
			return str(a) < str(b))
		var out := {}
		for k in keys:
			out[k] = tidy(v[k], false)
		return out
	if v is Array:
		return v.map(func(x): return tidy(x, false))
	return v


func _changed(rebuild := false) -> void:
	_changed_soon()
	_refresh_problems()
	if _odds and is_instance_valid(_odds):
		_refresh_odds()
	if rebuild:
		_show.call_deferred()


## Set a field by path ("meta.name", "bands.0.label", "resolution.modifiers.trained"); "" or null erases.
func set_field(path: String, value: Variant, rebuild := false) -> void:
	var bits := path.split(".")
	var cur: Variant = data
	for i in bits.size() - 1:
		var b := bits[i]
		if cur is Array:
			cur = cur[int(b)]
		else:
			if not cur.has(b) or not (cur[b] is Dictionary or cur[b] is Array):
				cur[b] = {}
			cur = cur[b]
	var last := bits[bits.size() - 1]
	if cur is Array:
		cur[int(last)] = value
	elif value == null:
		cur.erase(last)
	else:
		cur[last] = value
	_changed(rebuild)


func get_field(path: String, dflt: Variant = null) -> Variant:
	var cur: Variant = data
	for b in path.split("."):
		if cur is Array and int(b) < cur.size():
			cur = cur[int(b)]
		elif cur is Dictionary and cur.has(b):
			cur = cur[b]
		else:
			return dflt
	return cur


func _arr(key: String) -> Array:
	var v = data.get(key, [])
	if not v is Array:
		v = []
		data[key] = v
	return v


func _sub(d: Dictionary, key: String) -> Dictionary:
	var v = d.get(key, {})
	if not v is Dictionary:
		v = {}
	d[key] = v
	return v


func add_record(key: String, rec: Dictionary) -> void:
	_arr(key).append(rec)
	_changed(true)


# --- Lookups -------------------------------------------------------------------------------------

func _ids(key: String) -> Array:
	return _arr(key).map(func(x): return str(x.get("id", "")) if x is Dictionary else "")


func check_ids() -> Array:
	return _ids("stats") + _ids("skills") + _ids("tags")


func _record(key: String, id: String) -> Dictionary:
	for x in _arr(key):
		if x is Dictionary and str(x.get("id", "")) == id:
			return x
	return {}


func _meters() -> Array:
	return _arr("resources").filter(func(r): return r is Dictionary and str(r.get("role", "meter")) != "hp").map(func(r): return str(r.get("id", "")))


func _content_ids(t: String, filt := Callable()) -> Array:
	var d: Dictionary = _content.get(t, {})
	var out: Array = d.keys().filter(func(k): return not str(k).begins_with("_") and (not filt.is_valid() or filt.call(d[k])))
	out.sort()
	return out


# --- Form ----------------------------------------------------------------------------------------

func _show() -> void:
	var keep := _scroll.scroll_vertical
	for c in _form.get_children():
		c.queue_free()
	_odds = null
	if sid == "" or data.is_empty():
		_hint(_form, "Pick a system on the left, or make one (New = blank template, Copy = duplicate the selected one).")
		return
	var top := HBoxContainer.new()
	_form.add_child(top)
	_heading(top, "System: %s" % sid)
	_test_row(top)
	_meta_section()
	_checks_section()
	_resolution_section()
	_bands_section()
	_tester_section()
	_difficulty_section()
	_resources_section()
	_harm_section()
	_combat_section()
	_statuses_section()
	_trackers_section()
	_advancement_section()
	_classes_section()
	_backgrounds_section()
	_misc_section()
	_heading(_form, "Delete")
	_btn(_form, "Delete this system", func():
		var d := ConfirmationDialog.new()
		d.dialog_text = "Delete data/systems/%s/ and every file in it?" % sid
		add_child(d)
		d.confirmed.connect(func(): delete_system(sid); d.queue_free())
		d.canceled.connect(d.queue_free)
		d.popup_centered())
	(func(): _scroll.scroll_vertical = keep).call_deferred()


func _row(parent: Control, text := "") -> HBoxContainer:
	var r := HBoxContainer.new()
	parent.add_child(r)
	if text != "":
		var l := _label(r, text)
		l.custom_minimum_size.x = 150
	return r


func _text(parent: Control, d: Dictionary, key: String, ph := "", required := false) -> LineEdit:
	var e := LineEdit.new()
	e.text = str(d.get(key, ""))
	e.placeholder_text = ph
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.custom_minimum_size.x = 70
	var flag := func():
		e.modulate = Color(1, 0.55, 0.55) if required and e.text.strip_edges() == "" else Color.WHITE
	flag.call()
	e.text_changed.connect(func(t): d[key] = t; flag.call(); _changed())
	parent.add_child(e)
	return e


func _int(parent: Control, d: Dictionary, key: String, dflt := 0, lo := -999, hi := 9999) -> SpinBox:
	return _spin(parent, int(d.get(key, dflt)), lo, hi, 1, func(v): d[key] = int(v); _changed())


func _float(parent: Control, d: Dictionary, key: String, dflt := 0.0) -> SpinBox:
	return _spin(parent, float(d.get(key, dflt)), 0, 10, 0.05, func(v): d[key] = snappedf(v, 0.01); _changed())


func _check(parent: Control, d: Dictionary, key: String, text: String, dflt := false) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.button_pressed = bool(d.get(key, dflt))
	c.toggled.connect(func(on): d[key] = on; _changed())
	parent.add_child(c)
	return c


## A closed enum (or a reference list) as a dropdown. rebuild = the form depends on it.
func _enum(parent: Control, d: Dictionary, key: String, options: Array, dflt := "", rebuild := false) -> OptionButton:
	var cur := str(d.get(key, dflt))
	var opts := options.duplicate()
	if not cur in opts:
		opts.append(cur)   # an unknown value stays visible (the Problems list flags it)
	var labels := opts.map(func(o): return "(none)" if str(o) == "" else str(o))
	return _option(parent, opts, cur, func(v): d[key] = str(v); _changed(rebuild), labels)


## An optional int: empty erases the key.
func _optint(parent: Control, d: Dictionary, key: String, ph := "") -> LineEdit:
	var e := LineEdit.new()
	e.text = str(int(d[key])) if d.has(key) else ""
	e.placeholder_text = ph
	e.custom_minimum_size.x = 50
	e.text_changed.connect(func(t):
		if t.strip_edges() == "" or not t.strip_edges().is_valid_int():
			d.erase(key)
		else:
			d[key] = int(t)
		_changed())
	parent.add_child(e)
	return e


## A list of numbers as "6, 4"; empty erases the key.
func _ints(parent: Control, d: Dictionary, key: String, ph := "") -> LineEdit:
	var e := LineEdit.new()
	e.text = ", ".join(d.get(key, []).map(func(x): return str(int(x)))) if d.get(key, []) is Array else ""
	e.placeholder_text = ph
	e.custom_minimum_size.x = 70
	e.text_changed.connect(func(t):
		var arr: Array = []
		for bit in t.split(",", false):
			if bit.strip_edges().is_valid_int():
				arr.append(int(bit.strip_edges()))
		if arr.is_empty():
			d.erase(key)
		else:
			d[key] = arr
		_changed())
	parent.add_child(e)
	return e


## A list of ids as "a, b" with a ▾ menu that adds from `options`.
func _id_list(parent: Control, d: Dictionary, key: String, options: Array) -> LineEdit:
	var e := LineEdit.new()
	e.text = ", ".join(d.get(key, []).map(func(x): return str(x)))
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.text_changed.connect(func(t):
		d[key] = Array(t.split(",", false)).map(func(x): return str(x).strip_edges()).filter(func(x): return x != "")
		_changed())
	parent.add_child(e)
	var m := MenuButton.new()
	m.text = "+▾"
	for o in options:
		m.get_popup().add_item(str(o))
	m.get_popup().index_pressed.connect(func(i):
		var o := m.get_popup().get_item_text(i)
		e.text = (e.text + ", " if e.text.strip_edges() != "" else "") + o
		e.text_changed.emit(e.text))
	parent.add_child(m)
	return e


## An editable table of records. cols: [{"k", "t": text|int|optint|float|bool|enum|ints|ids, "o": options, "h": header}]
func _records(parent: Control, arr: Array, cols: Array, template: Dictionary, rebuild_on := []) -> void:
	var g := GridContainer.new()
	g.columns = cols.size() + 1
	parent.add_child(g)
	for c in cols:
		_label(g, str(c.get("h", c["k"])))
	_label(g, "")
	for i in arr.size():
		if not arr[i] is Dictionary:
			continue
		var rec: Dictionary = arr[i]
		for c in cols:
			var k: String = c["k"]
			var cell := HBoxContainer.new()
			cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			g.add_child(cell)
			match str(c.get("t", "text")):
				"int":
					_int(cell, rec, k, int(c.get("d", 0)))
				"optint":
					_optint(cell, rec, k, "-")
				"float":
					_float(cell, rec, k)
				"bool":
					_check(cell, rec, k, "")
				"enum":
					_enum(cell, rec, k, c["o"], str(c.get("d", "")), k in rebuild_on)
				"ints":
					_ints(cell, rec, k, str(c.get("ph", "")))
				"ids":
					_id_list(cell, rec, k, c["o"])
				_:
					_text(cell, rec, k, str(c.get("ph", "")), k in ["id", "name"])
		var tools := HBoxContainer.new()
		g.add_child(tools)
		_btn(tools, "↑", func():
			if i > 0:
				arr.insert(i - 1, arr.pop_at(i))
				_changed(true))
		_btn(tools, "✕", func(): arr.remove_at(i); _changed(true))
	_btn(parent, "+ add", func(): arr.append(template.duplicate(true)); _changed(true))


func _meta_section() -> void:
	_heading(_form, "Meta (who made these rules; all required but desc)")
	var m := _sub(data, "meta")
	for k in ["name", "version", "author", "licence", "credit", "source_url"]:
		_text(_row(_form, k), m, k, {"licence": "e.g. CC BY 4.0", "credit": "the attribution line the licence asks for"}.get(k, ""), true)
	_text(_row(_form, "desc"), m, "desc")


func _checks_section() -> void:
	_heading(_form, "Stats")
	_hint(_form, "Numbers a character has (stored per unit in its rules state, not the engine's six scores). May be empty.")
	_records(_form, _arr("stats"), [{"k": "id"}, {"k": "name"}, {"k": "min", "t": "int"}, {"k": "max", "t": "int", "d": 10},
		{"k": "default", "t": "int"}, {"k": "desc"}], {"id": "", "name": "", "min": 0, "max": 10, "default": 0})
	_heading(_form, "Skills (the check ids dialogues name)")
	_records(_form, _arr("skills"), [{"k": "id"}, {"k": "name"}, {"k": "stat", "t": "enum", "o": [""] + _ids("stats")}, {"k": "text"}],
		{"id": "", "name": ""})
	_heading(_form, "Tags (free-text descriptors, FU style)")
	_records(_form, _arr("tags"), [{"k": "id"}, {"k": "name"}, {"k": "roll_mod", "t": "int"}, {"k": "auto", "t": "bool"}],
		{"id": "", "name": "", "roll_mod": 1})


func _resolution_section() -> void:
	_heading(_form, "Resolution (the dice)")
	var r := _sub(data, "resolution")
	var fam := str(r.get("family", "pool_keep"))
	var row := _row(_form, "family")
	_enum(row, r, "family", ["pool_keep", "sum", "count", "fate"], "pool_keep", true)
	_hint(row, {"pool_keep": "roll dice, keep the highest (or lowest with penalty steps)", "sum": "NdX + modifier",
		"count": "count dice at or above a number", "fate": "4dF + modifier"}.get(fam, ""))
	row = _row(_form, "dice")
	_int(row, r, "dice", 1, 0, 20)
	if fam != "fate":
		_label(row, "die faces")
		_int(row, r, "die", 6, 2, 100)
	if fam in ["sum", "fate"]:
		row = _row(_form, "direction")
		_enum(row, r, "direction", ["over", "under"], "over", true)
		if str(r.get("direction", "over")) == "under":
			_label(row, "base target")
			_enum(row, r, "base_target", ["none", "stat", "skill", "stat_plus_skill"], "none")
	if fam == "pool_keep":
		_int(_row(_form, "max_steps (+-)"), r, "max_steps", 2, 0, 10)
	if fam == "count":
		row = _row(_form, "success_on")
		_int(row, r, "success_on", 5, 1, 100)
		_label(row, "min dice")
		_int(row, r, "min_dice", 1, 0, 20)
	_enum(_row(_form, "advantage"), r, "advantage", ["modifier", "keep"] if fam == "sum" else ["modifier"], "modifier")
	_hint(_form, "Modifiers: where a roll's modifier comes from (steps for pool_keep, extra dice for count, a flat add otherwise).")
	var mc := _sub(r, "modifiers")
	row = _row(_form, "trained adds")
	_int(row, mc, "trained", 0, -10, 10)
	_label(row, "rank")
	_enum(row, mc, "rank", ["none", "add"], "none")
	_label(row, "stat")
	_enum(row, mc, "stat", ["none", "value", "mod"], "none")
	row = _row(_form, "gear field")
	_text(row, mc, "gear_field", "item field, e.g. steps")
	_check(row, mc, "statuses", "status mods.hit", true)
	_enum(_row(_form, "band on"), data, "band_on", ["value", "margin"], "value")


func _bands_section() -> void:
	_heading(_form, "Result bands (first match wins)")
	_hint(_form, "A band matches the band value when it is within min..max (either may be blank) or listed in values.")
	_records(_form, _arr("bands"), [{"k": "result", "t": "enum", "o": RESULTS, "d": "success"}, {"k": "label"},
		{"k": "min", "t": "optint"}, {"k": "max", "t": "optint"}, {"k": "values", "t": "ints", "ph": "e.g. 6, 4"}],
		{"result": "success", "label": "", "min": 1})
	_odds = VBoxContainer.new()
	_form.add_child(_odds)
	_refresh_odds()


func _sync() -> void:
	_rs.use_system(sid)
	_rs.set_system_data(sid, data)


## Exact distribution of the band value for pool_keep on values; else Monte Carlo through the ruleset.
func value_dist(mod: int, target := 0, keep_adv := 0, n := 3000) -> Dictionary:
	_sync()
	var out := {}
	if _rs.family() == "pool_keep" and str(data.get("band_on", "value")) == "value":
		var f := _rs._faces()
		var m := _rs._cap(mod)
		var k := maxi(int(get_field("resolution.dice", 1)), 1) + absi(m)
		for v in range(1, f + 1):
			if m >= 0:
				out[v] = pow(float(v) / f, k) - pow(float(v - 1) / f, k)
			else:
				out[v] = pow(float(f - v + 1) / f, k) - pow(float(f - v) / f, k)
		return out
	for i in n:
		var v := int(_rs.roll_model(mod, target, keep_adv)["value"])
		out[v] = float(out.get(v, 0.0)) + 1.0 / n
	return out


## Index of the first band that matches v (-1 = none: the ruleset counts it as a fail).
func band_index(v: int) -> int:
	var bands := _arr("bands")
	for i in bands.size():
		var b = bands[i]
		if not b is Dictionary:
			continue
		if b.has("values"):
			if b["values"] is Array and b["values"].any(func(x): return int(x) == v):
				return i
			continue
		if b.has("min") and v < int(b["min"]):
			continue
		if b.has("max") and v > int(b["max"]):
			continue
		return i
	return -1


func band_odds(mod: int, target := 0, keep_adv := 0) -> Array:
	var out: Array = []
	out.resize(_arr("bands").size() + 1)
	out.fill(0.0)
	var dist := value_dist(mod, target, keep_adv)
	for v in dist:
		var i := band_index(int(v))
		out[i if i >= 0 else out.size() - 1] += float(dist[v])
	return out


func _mods() -> Array:
	if str(get_field("resolution.family", "")) == "pool_keep":
		var m := mini(int(get_field("resolution.max_steps", 2)), 3)
		return range(-m, m + 1)
	return range(-2, 3)


func _uses_target() -> bool:
	return str(get_field("difficulty.mode", "")) == "target" or str(data.get("band_on", "value")) == "margin" \
		or str(get_field("resolution.direction", "over")) == "under"


func _refresh_odds() -> void:
	if _odds == null or not is_instance_valid(_odds):
		return
	for c in _odds.get_children():
		c.queue_free()
	_heading(_odds, "Odds per band, by roll modifier")
	if _uses_target():
		var r := _row(_odds, "target number")
		_spin(r, _odds_target, -50, 200, 1, func(v): _odds_target = int(v); _refresh_odds())
	var mods := _mods()
	var g := GridContainer.new()
	g.columns = mods.size() + 1
	_odds.add_child(g)
	_label(g, "band \\ mod")
	for m in mods:
		_label(g, "%+d" % m)
	var cols: Array = mods.map(func(m): return band_odds(m, _odds_target))
	var bands := _arr("bands")
	for i in bands.size() + 1:
		var nm := "(no band: fail)" if i == bands.size() else "%s %s" % [str(bands[i].get("result", "")), str(bands[i].get("label", ""))]
		if i == bands.size() and cols.all(func(c): return float(c[i]) == 0.0):
			continue
		_label(g, nm)
		for c in cols:
			_label(g, "%d%%" % roundi(float(c[i]) * 100))
	_label(g, "any success")
	for m in mods:
		_sync()
		_label(g, "%d%%" % roundi(_rs.p_result(m, ["critical", "success", "partial"], _odds_target) * 100))


# --- Dice tester -----------------------------------------------------------------------------------

func _tester_section() -> void:
	_heading(_form, "Dice tester")
	var t := _tester
	var r := _row(_form, "check")
	_enum(r, t, "check", [""] + check_ids())
	_check(r, t, "trained", "trained / has tag")
	_label(r, "rank")
	_int(r, t, "rank", 0, 0, 20)
	_label(r, "stat value")
	_int(r, t, "stat", 10, -20, 100)
	r = _row(_form, "difficulty")
	var lad: Array = get_field("difficulty.ladder", [])
	if str(get_field("difficulty.mode", "")) == "ladder" and lad is Array and not lad.is_empty():
		var idx: Array = range(lad.size())
		_option(r, idx, str(t["rung"]), func(v): t["rung"] = int(v), idx.map(func(i): return "%s (%+d)" % [lad[i].get("label", ""), int(lad[i].get("mod", 0))]))
	if _uses_target():
		_label(r, "target")
		_int(r, t, "target", 10, -50, 200)
	_label(r, "extra mod/steps")
	_int(r, t, "extra", 0, -10, 10)
	_option(r, [0, 1, -1], str(t["adv"]), func(v): t["adv"] = int(v), ["normal", "advantage", "disadvantage"])
	r = _row(_form, "")
	_btn(r, "Roll once", func(): roll_test(1))
	_label(r, "or")
	_int(r, t, "n", 1000, 10, 100000)
	_btn(r, "Roll N times", func(): roll_test(int(t["n"])))
	_tester_out = RichTextLabel.new()
	_tester_out.bbcode_enabled = true
	_tester_out.fit_content = true
	_form.add_child(_tester_out)


## The tester's roll modifier, target and keep-advantage, from its settings (same rules as unit_mod).
func tester_roll_args() -> Dictionary:
	var t := _tester
	var mc: Dictionary = get_field("resolution.modifiers", {})
	var what := str(t["check"])
	var mod := int(t["extra"])
	var tag := _record("tags", what)
	if not tag.is_empty():
		mod += int(tag.get("roll_mod", 0)) if bool(t["trained"]) else 0
	elif bool(t["trained"]) and not _record("skills", what).is_empty():
		mod += int(mc.get("trained", 0))
	if str(mc.get("rank", "none")) == "add":
		mod += int(t["rank"])
	var stat_id := what if not _record("stats", what).is_empty() else str(_record("skills", what).get("stat", ""))
	if stat_id != "":
		match str(mc.get("stat", "none")):
			"value": mod += int(t["stat"])
			"mod": mod += floori((int(t["stat"]) - 10) / 2.0)
	var lad: Array = get_field("difficulty.ladder", [])
	if str(get_field("difficulty.mode", "")) == "ladder" and lad is Array and int(t["rung"]) < lad.size():
		mod += int(lad[int(t["rung"])].get("mod", 0))
	var target := int(t["target"])
	if str(get_field("resolution.direction", "over")) == "under":
		match str(get_field("resolution.base_target", "none")):
			"stat": target = int(t["stat"])
			"skill": target = int(t["rank"])
			"stat_plus_skill": target = int(t["stat"]) + int(t["rank"])
	var keep := 0
	if str(get_field("resolution.advantage", "modifier")) == "keep" and str(get_field("resolution.family", "")) == "sum":
		keep = int(t["adv"])
	else:
		mod += int(t["adv"])
	return {"mod": mod, "target": target, "keep": keep}


## Rolls n times; returns {"counts": [per band + none], "expected": [...], "last": roll}. Also fills the tester's output.
func roll_test(n: int) -> Dictionary:
	_sync()
	var a := tester_roll_args()
	var bands := _arr("bands")
	var counts: Array = []
	counts.resize(bands.size() + 1)
	counts.fill(0)
	var last := {}
	for i in n:
		last = _rs.roll_model(int(a["mod"]), int(a["target"]), int(a["keep"]))
		var bi := band_index(int(last["value"]))
		counts[bi if bi >= 0 else bands.size()] += 1
	var expected := band_odds(int(a["mod"]), int(a["target"]), int(a["keep"]))
	var lines: Array = []
	if n == 1:
		var bi := band_index(int(last["value"]))
		var b: Dictionary = bands[bi] if bi >= 0 else {"result": "fail", "label": "(no band)"}
		lines.append("mod %+d  rolls %s  value %d  →  [b]%s[/b] (%s)" % [int(a["mod"]), str(last["rolls"]), int(last["value"]), b.get("label", ""), b.get("result", "")])
	else:
		lines.append("%d rolls at mod %+d%s:" % [n, int(a["mod"]), (" target %d" % int(a["target"])) if _uses_target() else ""])
		for i in bands.size() + 1:
			if i == bands.size() and counts[i] == 0 and float(expected[i]) == 0.0:
				continue
			var nm := "(no band)" if i == bands.size() else str(bands[i].get("label", bands[i].get("result", "")))
			var got: float = 100.0 * int(counts[i]) / n
			var off := absf(got - float(expected[i]) * 100.0) > 3.0 + 300.0 / sqrt(n)
			lines.append("%s%s: %.1f%%  (computed %.1f%%)%s" % ["[color=#ff7a7a]" if off else "", nm, got, float(expected[i]) * 100.0, "[/color]" if off else ""])
	if _tester_out and is_instance_valid(_tester_out):
		_tester_out.text = "\n".join(lines)
	return {"counts": counts, "expected": expected, "last": last}


# --- The other sections ------------------------------------------------------------------------------

func _difficulty_section() -> void:
	_heading(_form, "Difficulty (how a dialogue's dc number enters the roll)")
	var d := _sub(data, "difficulty")
	_enum(_row(_form, "mode"), d, "mode", ["ladder", "target"], "ladder", true)
	if str(d.get("mode", "ladder")) == "ladder":
		_hint(_form, "Rungs ascend: the first rung with dc <= max_dc adds its mod.")
		if not d.get("ladder", []) is Array:
			d["ladder"] = []
		_records(_form, d["ladder"], [{"k": "max_dc", "t": "int"}, {"k": "mod", "t": "int"}, {"k": "label"}], {"max_dc": 99, "mod": 0, "label": ""})
	else:
		_hint(_form, "The dc is the target number (use band on: margin).")
	_text(_row(_form, "editor hint"), d, "hint")
	_int(_row(_form, "opposed dc"), d, "opposed", 10)


func _resources_section() -> void:
	_heading(_form, "Resources (exactly one hp)")
	var res := _arr("resources")
	_records(_form, res, [{"k": "id"}, {"k": "name"}, {"k": "role", "t": "enum", "o": ["hp", "meter"], "d": "meter"},
		{"k": "min", "t": "int"}, {"k": "max", "t": "int"}, {"k": "start", "t": "int"},
		{"k": "refresh", "t": "enum", "o": ["long_rest", "never"], "d": "never"}, {"k": "who", "t": "enum", "o": ["party", "all"], "d": "party"},
		{"k": "hud", "t": "bool"}], {"id": "", "name": "", "role": "meter", "min": 0, "max": 3, "start": 1, "refresh": "long_rest", "who": "party", "hud": true}, ["role"])
	for r in res:
		if not r is Dictionary or str(r.get("role", "meter")) == "hp":
			continue
		_label(_form, "Automatic spends of %s" % r.get("id", "?"))
		if not r.get("spend", []) is Array:
			r["spend"] = []
		if not r.has("spend"):
			r["spend"] = []
		_records(_form, r["spend"], [{"k": "on", "t": "enum", "o": ["fail"], "d": "fail"}, {"k": "effect", "t": "enum", "o": ["reroll", "bump"], "d": "reroll"},
			{"k": "cost", "t": "int", "d": 1}, {"k": "amount", "t": "optint"}], {"on": "fail", "effect": "reroll", "cost": 1})


func _harm_section() -> void:
	_heading(_form, "Harm")
	var h := _sub(data, "harm")
	var r := _row(_form, "class hp field")
	_text(r, h, "hp_field", "hp")
	_label(r, "unit armor field")
	_text(r, h, "armor_field", "armor")
	r = _row(_form, "armor mode")
	_enum(r, h, "armor_mode", ["steps", "reduce", "target"], "steps", true)
	_label(r, "max")
	_int(r, h, "armor_max", 2, 0, 99)
	if str(h.get("armor_mode", "steps")) == "target":
		_label(r, "defense base")
		_int(r, h, "defense_base", 10)
	r = _row(_form, "wounded at (hp fraction)")
	_float(r, h, "wounded_at", 0.5)
	_label(r, "wounded mod")
	_int(r, h, "wounded_mod", -1, -10, 10)
	r = _row(_form, "absorb meter")
	_enum(r, h, "absorb", [""] + _meters(), "")
	_label(r, "risk on partial")
	_float(r, h, "risk_partial", 0.5)
	_label(_form, "Thresholds: when hp falls to `at` or below, add a status")
	if not h.get("thresholds", []) is Array or not h.has("thresholds"):
		h["thresholds"] = []
	_records(_form, h["thresholds"], [{"k": "at", "t": "int"}, {"k": "status", "t": "enum", "o": _content_ids("statuses")}, {"k": "rounds", "t": "int", "d": 1}],
		{"at": 0, "status": "", "rounds": 1})


func _combat_section() -> void:
	_heading(_form, "Combat")
	var c := _sub(data, "combat")
	var checks: Array = [""] + check_ids()
	var r := _row(_form, "turn order")
	_enum(r, c, "turn_order", ["party_first", "roll"], "party_first")
	_label(r, "initiative check")
	_enum(r, c, "initiative_skill", checks)
	r = _row(_form, "party attack")
	_enum(r, c, "party_attack", ["roll", "auto"], "roll")
	_label(r, "default skill")
	_enum(r, c, "default_skill", checks)
	r = _row(_form, "enemy attack")
	_enum(r, c, "enemy_attack", ["target_defends", "roll"], "target_defends")
	_label(r, "defend skill")
	_enum(r, c, "defend_skill", checks)
	r = _row(_form, "damage")
	_enum(r, c, "damage", ["weapon", "by_band"], "weapon", true)
	_label(r, "critical")
	_enum(r, c, "critical_damage", ["none", "double", "max"], "none")
	if str(c.get("damage", "weapon")) == "by_band":
		var bb := _sub(c, "damage_by_band")
		r = _row(_form, "damage by band")
		for k in ["partial", "success", "critical"]:
			_label(r, k)
			_int(r, bb, k, 1, 0, 99)
	var op := _sub(c, "on_partial_attack")
	r = _row(_form, "on partial attack")
	_enum(r, op, "status", [""] + _content_ids("statuses"))
	_label(r, "rounds")
	_int(r, op, "rounds", 1, 0, 99)
	_float(_row(_form, "defend partial harm x"), c, "defend_partial_damage", 0.5)


func _statuses_section() -> void:
	_heading(_form, "Statuses / conditions")
	var own: Array = _content_ids("statuses", func(_s): return true).filter(func(k): return str(k).begins_with(sid + "_"))
	var used: Array = []
	for th in get_field("harm.thresholds", []):
		used.append(str(th.get("status", "")))
	used.append(str(get_field("combat.on_partial_attack.status", "")))
	used = used.filter(func(x): return x != "")
	_hint(_form, "Statuses are content (data/systems/%s/statuses.json, ids starting %s_, shared status format). This system defines: %s. It uses: %s." %
		[sid, sid, ", ".join(own) if not own.is_empty() else "none", ", ".join(used) if not used.is_empty() else "none"])


func _trackers_section() -> void:
	_heading(_form, "Trackers (clocks)")
	var tr := _sub(data, "trackers")
	_text(_row(_form, "flag prefix"), data, "tracker_flag_prefix", sid + "_track_")
	for tid in tr.keys():
		var t: Dictionary = tr[tid]
		var r := _row(_form, "")
		var holder := [str(tid)]
		var e := LineEdit.new()
		e.text = str(tid)
		e.custom_minimum_size.x = 120
		e.text_changed.connect(func(nt):
			nt = AssetImporter.slug(nt)
			if nt == "" or tr.has(nt):
				return
			var copy := tr.duplicate()
			tr.clear()
			for k in copy:
				tr[nt if k == holder[0] else k] = copy[k]
			holder[0] = nt
			_changed())
		r.add_child(e)
		_text(r, t, "name", "name", true)
		_label(r, "max")
		_int(r, t, "max", 4, 1, 99)
		_label(r, "start")
		_int(r, t, "start", 0, 0, 99)
		_btn(r, "✕", func(): tr.erase(holder[0]); _changed(true))
	_btn(_form, "+ tracker", func():
		var n := 1
		while tr.has("clock_%d" % n):
			n += 1
		tr["clock_%d" % n] = {"name": "Clock", "max": 4, "start": 0}
		_changed(true))


func _advancement_section() -> void:
	_heading(_form, "Advancement")
	var a := _sub(data, "advancement")
	var r := _row(_form, "mode")
	_enum(r, a, "mode", ["none", "xp", "milestone"], "none", true)
	if str(a.get("mode", "none")) == "none":
		return
	_label(r, "level cap")
	_int(r, a, "level_cap", 1, 1, 99)
	if str(a.get("mode", "")) == "xp":
		_ints(_row(_form, "xp for level 2, 3, ..."), a, "xp", "e.g. 300, 900, 2700")
	var pl := _sub(a, "per_level")
	r = _row(_form, "per level")
	for k in ["stat_points", "skill_ranks", "picks"]:
		_label(r, k)
		_int(r, pl, k, 0, 0, 99)


func _classes_section() -> void:
	_heading(_form, "Classes")
	var hpf := str(get_field("harm.hp_field", "hp"))
	_hint(_form, "Each class needs a sample unit with the same id (units.json). Max hp is the class field '%s' (harm)." % hpf)
	var arr := _arr("classes")
	var skills: Array = check_ids()
	var abilities := _content_ids("abilities")
	for i in arr.size():
		if not arr[i] is Dictionary:
			continue
		var c: Dictionary = arr[i]
		var box := VBoxContainer.new()
		_form.add_child(box)
		var r := _row(box, "id")
		_text(r, c, "id", sid + "_", true)
		_label(r, "name")
		_text(r, c, "name", "", true)
		_label(r, hpf)
		_int(r, c, hpf, 6, 0, 999)
		_btn(r, "↑", func():
			if i > 0:
				arr.insert(i - 1, arr.pop_at(i))
				_changed(true))
		_btn(r, "Copy", func():
			var d: Dictionary = c.duplicate(true)
			d["id"] = str(c.get("id", "")) + "_copy"
			arr.insert(i + 1, d)
			_changed(true))
		_btn(r, "✕", func(): arr.remove_at(i); _changed(true))
		_text(_row(box, "desc"), c, "desc")
		_id_list(_row(box, "skills"), c, "skills", skills)
		var lv := _sub(_sub(c, "levels"), "1")
		_id_list(_row(box, "level 1 abilities"), lv, "abilities", abilities)
		var eq := _sub(c, "equipment")
		r = _row(box, "equipment")
		for slot in SLOTS:
			_label(r, slot)
			var items := _content_ids("items", func(it): return it is Dictionary and str(it.get("slot", "")) == slot)
			_option(r, [""] + items, str(eq.get(slot, "")), func(v):
				if str(v) == "":
					eq.erase(slot)
				else:
					eq[slot] = str(v)
				_changed(), ["(none)"] + items)
		_label(box, "picks (JSON, optional; step 3 adds a form):")
		var te := TextEdit.new()
		te.custom_minimum_size.y = 60
		te.text = JSON.stringify(c.get("picks", []))
		te.text_changed.connect(func():
			var v = JSON.parse_string(te.text)
			te.modulate = Color.WHITE if v is Array else Color(1, 0.55, 0.55)
			if v is Array:
				c["picks"] = v
				_changed())
		box.add_child(te)
		box.add_child(HSeparator.new())
	_btn(_form, "+ class", func():
		arr.append({"id": sid + "_class_%d" % (arr.size() + 1), "name": "", "desc": "", hpf: 6, "skills": [], "equipment": {},
			"levels": {"1": {"abilities": []}}, "picks": []})
		_changed(true))


func _backgrounds_section() -> void:
	_heading(_form, "Backgrounds (optional; each grants one skill)")
	_records(_form, _arr("backgrounds"), [{"k": "id"}, {"k": "name"}, {"k": "skill", "t": "enum", "o": check_ids()}, {"k": "desc"}],
		{"id": "", "name": "", "skill": "", "desc": ""})


func _misc_section() -> void:
	_heading(_form, "Creator and text (the full creator comes later)")
	var cr := _sub(data, "creator")
	var r := _row(_form, "picks tab title")
	_text(r, cr, "picks_title", "Picks")
	_label(r, "scores")
	_enum(r, cr, "mode", ["array", "point_buy"], "array")
	_text(_row(_form, "creator note"), cr, "note")
	var tx := _sub(data, "text")
	r = _row(_form, "bonus word")
	_text(r, tx, "bonus_word", "step")
	_check(r, tx, "keep_text", "show kept die", true)


# --- Test in game, problems ---------------------------------------------------------------------------

func adventures_for(id: String) -> Array:
	var advs := GameData.table("adventures")
	var mine: Array = []
	var other: Array = []
	for aid in advs:
		if advs[aid] is Dictionary and str(advs[aid].get("ruleset", "")) == "custom":
			(mine if str(advs[aid].get("system", "")) == id else other).append(str(aid))
	return mine + other


func _test_row(parent: Control) -> void:
	var advs := adventures_for(sid)
	if advs.is_empty():
		_hint(parent, "(no adventure uses the custom ruleset yet)")
		return
	var pick := [advs[0]]
	_option(parent, advs, advs[0], func(v): pick[0] = str(v))
	_btn(parent, "▶ Test in game", func(): test_in_game(str(pick[0])))


func test_in_game(aid: String) -> void:
	save()
	var key := "editor/run/main_run_args"
	var old := str(ProjectSettings.get_setting(key, ""))
	ProjectSettings.set_setting(key, "-- --adventure %s --system %s" % [aid, sid])
	EditorInterface.play_custom_scene("res://scenes/main.tscn")
	await get_tree().create_timer(3.0).timeout
	ProjectSettings.set_setting(key, old)


func _refresh_problems() -> void:
	problem_list = []
	if sid != "" and not data.is_empty():
		var p: Array = []
		_rs.validate_data(sid, data, p, _content.get("abilities", {}), _content.get("items", {}), _content.get("statuses", {}), _content.get("units", {}))
		var w := "data/systems/%s/system.json: " % sid
		problem_list = p.map(func(m): return str(m).trim_prefix(w))
	if _problems:
		_problems.text = "[color=#7adf7a]None.[/color]" if problem_list.is_empty() else \
			"\n".join(problem_list.map(func(m): return "[color=#ff7a7a]• %s[/color]" % m))


# --- Self-test: godot --headless --editor --path . -- --psx-system-selftest -----------------------------

func selftest() -> Array:
	var fails: Array = []
	var id := new_system("selftest_sys", false)
	if id == "":
		return ["could not create selftest_sys"]
	var expect := func(cond: bool, what: String):
		if not cond:
			fails.append(what)
	expect.call(problem_list.any(func(m): return m.contains("meta.author")), "blank: empty meta.author not flagged")
	for k in ["author", "licence", "credit", "source_url"]:
		set_field("meta." + k, "Selftest " + k)
	set_field("meta.desc", "made by the self-test")
	add_record("stats", {"id": "might", "name": "Might", "min": 1, "max": 6, "default": 2})
	set_field("skills.0.stat", "might")
	add_record("tags", {"id": "flaw", "name": "Flaw", "roll_mod": -1})
	set_field("resolution.family", "sum", true)
	set_field("resolution.die", 6)
	set_field("resolution.dice", 2)
	set_field("resolution.modifiers.stat", "value")
	set_field("bands", [{"result": "critical", "label": "Crit", "min": 12}, {"result": "success", "label": "Hit", "min": 10},
		{"result": "partial", "label": "Graze", "min": 7, "max": 9}, {"result": "fail", "label": "Miss", "max": 6}], true)
	set_field("difficulty.ladder.1.label", "Normal")
	add_record("resources", {"id": "luck", "name": "Luck", "role": "meter", "min": 0, "max": 3, "start": 1, "refresh": "long_rest",
		"who": "party", "hud": true, "spend": [{"on": "fail", "effect": "bump", "cost": 1, "amount": 1}]})
	set_field("harm.armor_mode", "reduce", true)
	set_field("harm.absorb", "luck")
	set_field("combat.damage", "by_band", true)
	set_field("combat.damage_by_band", {"partial": 1, "success": 2, "critical": 4})
	set_field("trackers.doom", {"name": "Doom", "max": 6, "start": 0})
	set_field("advancement.mode", "xp", true)
	set_field("advancement.xp", [10, 30])
	set_field("advancement.level_cap", 3)
	set_field("classes.0.desc", "A test hero.")
	add_record("backgrounds", {"id": "farmer", "name": "Farmer", "skill": "act", "desc": ""})
	set_field("creator.picks_title", "Choices")
	set_field("text.bonus_word", "bonus")
	# what should remain: only the sample unit the class lacks
	var left := problem_list.filter(func(m): return not m.contains("has no sample unit"))
	expect.call(left.is_empty(), "unexpected problems: %s" % " | ".join(left))
	# odds: 2d6 >= 10 at +0 is 6/36 + crit 1/36
	var odds := band_odds(0)
	expect.call(absf(float(odds[0]) + float(odds[1]) - 6.0 / 36.0) < 0.03, "2d6 odds off: %s" % str(odds))
	_tester["check"] = "act"
	var rt := roll_test(2000)
	expect.call(int(rt["counts"].reduce(func(a, b): return a + b, 0)) == 2000, "tester counts")
	# a bad value is caught with its field path
	set_field("bands.0.result", "great")
	expect.call(problem_list.any(func(m): return m.begins_with("bands[0].result")), "bad band result not flagged")
	set_field("bands.0.result", "critical")
	set_field("backgrounds.0.id", "")
	expect.call(problem_list.any(func(m): return m.contains("backgrounds[0].id")), "missing background id not flagged")
	set_field("backgrounds.0.id", "farmer")
	# round trip: save, read back, same data; the ruleset reads the list form
	save()
	var back := read_json(_path(id))
	expect.call(JSON.stringify(AssetImporter._intify(back)) == JSON.stringify(AssetImporter._intify(tidy(data))), "round trip changed the data")
	expect.call(str(back.keys()[0]) == "format", "key order not tidy: %s" % str(back.keys().slice(0, 3)))
	var rs2 := RulesetCustom.new()
	rs2.use_system(id)
	expect.call(rs2.backgrounds().has("farmer") and rs2.creator_classes().has(id + "_hero"), "ruleset did not read format 2 lists")
	expect.call(int(back.get("format", 0)) == 2, "format not 2")
	# format 1 still reads
	var f1 := RulesetCustom.normalized({"classes": {"a": {"name": "A"}}, "backgrounds": [{"id": "b", "skill": "x"}]})
	expect.call(f1["classes"].has("a") and f1["backgrounds"]["b"]["skill"] == "x", "normalized")
	delete_system(id)
	expect.call(not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(DIR + id)), "temp system not deleted")
	return fails
