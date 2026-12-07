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
const TOP_ORDER := ["_doc", "format", "meta", "stats", "skills", "tags", "resolution", "opposed", "learning", "challenge", "oracles", "percentile", "fate_core", "fitd", "lancer", "modules", "band_on", "bands", "difficulty",
	"resources", "harm", "combat", "gm_moves", "trackers", "tracker_flag_prefix", "advancement", "classes", "backgrounds", "lists", "creator", "text", "renames", "help"]
const FIELD_ORDER := ["_doc", "id", "name", "label", "result", "values", "min", "max", "max_dc", "mod", "default", "start",
	"role", "refresh", "who", "hud", "spend", "on", "effect", "cost", "amount", "stat", "roll_mod", "auto", "text", "desc",
	"version", "author", "licence", "credit", "source_url", "family", "die", "dice", "direction", "max_steps", "success_on",
	"min_dice", "advantage", "base_target", "modifiers", "trained", "rank", "gear_field", "statuses", "mode", "ladder",
	"hint", "opposed", "hp", "base_hp", "skill", "skills", "equipment", "preset", "levels", "abilities", "picks",
	"type", "title", "tab", "help", "required", "kind", "entries", "options", "items", "status"]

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
var _id_snap: Array = []   # [[kind, record Dictionary, id when opened/saved]]: renames are recorded on save
## Edits stay in memory until Save (writing res:// on every keystroke made Godot rescan the project and lag).
## A draft goes to user://system_drafts/<id>.json while idle, outside the project, so nothing is lost.
const DRAFT_DIR := "user://system_drafts/"
var dirty := false
var _idle: Timer
var _save_btn: Button


func _ready() -> void:
	split_offset = 240
	_idle = Timer.new()
	_idle.one_shot = true
	_idle.wait_time = 0.5
	_idle.timeout.connect(_on_idle)
	add_child(_idle)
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
	_save_btn = _btn(left, "Save (Ctrl+S)", save)
	_save_btn.tooltip_text = "Write data/systems/<id>/ to disk. Until then edits live here and in a draft."
	_btn(left, "Discard draft", discard_draft).tooltip_text = "Throw away unsaved edits and reload the saved file"
	var pr := HBoxContainer.new()
	left.add_child(pr)
	_btn(pr, "Export pack…", open_export).tooltip_text = "Write the selected system (and optionally its adventures) as a pack folder + .zip"
	_btn(pr, "Import pack…", open_import).tooltip_text = "Read a pack folder or .zip into this project"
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
	# no automatic pick: edits must go to a system you chose (the first in the list got edited by mistake once)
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
	if dirty and sid != "" and sid != id:
		_write_draft()   # switching away keeps the unsaved edits as a draft
	sid = id
	dirty = false
	data = read_json(_path(id)) if id != "" else {}
	var restored := false
	if id != "" and FileAccess.file_exists(_draft_path(id)):
		var dr := read_json(_draft_path(id))
		if dr.has("system") and dr["system"] is Dictionary:
			data = dr["system"]
			restored = true
	if not data.is_empty():
		_upgrade(data)
	load_content()
	if restored:
		var dr2 := read_json(_draft_path(id))
		for kind in CONTENT_KINDS:
			if dr2.get("content", {}).get(kind, null) is Array:
				pack_content[kind] = dr2["content"][kind]
		dirty = true
	snap_ids()
	_refresh_problems()
	_show()
	_mark()
	if restored and _status:
		_status.text = "Restored your unsaved draft. Save to keep it, or Discard draft."


## Remember each stat/resource record's id, so a later save can tell a rename from a delete + add.
func snap_ids() -> void:
	_id_snap = []
	for pair in [["stat", "stats"], ["resource", "resources"]]:
		for r in data.get(pair[1], []):
			if r is Dictionary:
				_id_snap.append([pair[0], r, str(r.get("id", ""))])


## A stat or resource whose id changed since it was opened (or last saved) gets a "renames" entry
## {kind, from, to} in system.json; loading a save applies them (RulesetCustom.apply_renames), so units keep
## their meter and stat values. Chains collapse (a->b then b->c records a->c and b->c).
func record_renames() -> Array:
	var made: Array = []
	var ren: Array = data.get("renames", [])
	for e in _id_snap:
		var rec: Dictionary = e[1]
		var from: String = e[2]
		var to := str(rec.get("id", ""))
		if from == "" or to == "" or from == to:
			continue
		var still := false   # the record's array must still hold it (a deleted record isn't a rename)
		for r in data.get("stats" if e[0] == "stat" else "resources", []):
			if is_same(r, rec):
				still = true
		if not still:
			continue
		for old in ren:
			if old is Dictionary and str(old.get("kind", "")) == e[0] and str(old.get("to", "")) == from:
				old["to"] = to
		ren = ren.filter(func(o): return not (o is Dictionary and str(o.get("from", "")) == str(o.get("to", ""))))
		var entry := {"kind": e[0], "from": from, "to": to}
		ren.append(entry)
		made.append(entry)
	if not ren.is_empty():
		data["renames"] = ren
	snap_ids()
	return made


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
	d["format"] = 3


static func blank(id: String) -> Dictionary:
	return {"format": 3,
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
		"creator": {"steps": [{"id": "identity", "type": "name_look", "title": "Identity", "help": "", "required": true},
			{"id": "class", "type": "class", "title": "Class", "help": "", "required": true}]},
		"text": {"bonus_word": "step", "keep_text": true}}


## New system `name` (slugged): blank, or a copy of the open one. Returns its id ("" if it exists).
func new_system(name: String, copy: bool) -> String:
	var id := AssetImporter.slug(name if name.strip_edges() != "" else "new_system")
	if FileAccess.file_exists(_path(id)):
		_status.text = "%s already exists." % id
		return ""
	if copy and sid != "" and not data.is_empty():
		# the whole folder (units, items... too), with every "<old>_" id prefix renamed to "<new>_"
		_flush()
		var err := SystemPack.copy_system(sid, id)
		if err != "":
			_status.text = err
			return ""
		var d2 := read_json(_path(id))
		d2["meta"]["name"] = str(d2.get("meta", {}).get("name", "")) + " (copy)"
		write_json(_path(id), tidy(d2))
		for t in ["abilities", "items", "statuses", "units"]:   # the copy's own content files are new: re-read them
			_content[t] = GameData.content(t)
	else:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR + id))
		write_json(_path(id), tidy(blank(id)))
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
	_idle.stop()
	if sid == "" or data.is_empty():
		return
	record_renames()
	write_json(_path(sid), tidy(data))
	save_content()
	dirty = false
	if FileAccess.file_exists(_draft_path(sid)):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_draft_path(sid)))
	_refresh_odds()
	if _save_btn:
		_save_btn.text = "Save (Ctrl+S)"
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
			if str(k).begins_with("on_") and v[k] is Dictionary and v[k].values().all(func(x): return x == "" or x == false):
				continue   # an unused skill outcome (Skill outcomes form)
			out[k] = tidy(v[k], false)
		return out
	if v is Array:
		return v.map(func(x): return tidy(x, false))
	return v


func _changed(rebuild := false) -> void:
	dirty = true
	_refresh_problems()
	_mark()
	_idle.start()   # odds and the draft wait until typing pauses
	if rebuild:
		_show.call_deferred()


func _on_idle() -> void:
	_refresh_odds()
	_write_draft()


static func _draft_path(id: String) -> String:
	return DRAFT_DIR + id + ".json"


func _write_draft() -> void:
	if sid == "" or data.is_empty() or not dirty:
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DRAFT_DIR))
	write_json(_draft_path(sid), {"system": data, "content": pack_content})


func discard_draft() -> void:
	if sid != "" and FileAccess.file_exists(_draft_path(sid)):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_draft_path(sid)))
	dirty = false
	open_system(sid)


func _mark() -> void:
	if _save_btn:
		_save_btn.text = "Save (Ctrl+S) *" if dirty else "Save (Ctrl+S)"
	if _status:
		_status.text = ("Unsaved changes (draft kept). " if dirty else "") + \
			("%d problem(s)." % problem_list.size() if not problem_list.is_empty() else "")


func _shortcut_input(e: InputEvent) -> void:
	if is_visible_in_tree() and e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_S and e.is_command_or_control_pressed():
		save()
		get_viewport().set_input_as_handled()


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
	data[key] = v   # also when missing: the caller may append to it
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
		_hint(_form, "Pick a system on the left, or make one: type a name under the list, then New (blank) or Copy (duplicate the selected one). Nothing is opened until you choose, so edits never land in the wrong system.")
		return
	var top := HBoxContainer.new()
	_form.add_child(top)
	_heading(top, "System: %s" % sid)
	_test_row(top)
	_meta_section()
	var engine_fam := str(data.get("resolution", {}).get("family", "")) in ["fitd", "lancer"]
	if engine_fam:   # whole-engine families: their own section holds the rules (no stats, bands, resources...)
		_resolution_section()
	else:
		_checks_section()
		_resolution_section()
		_bands_section()
		_tester_section()
		_difficulty_section()
		_resources_section()
		_harm_section()
		_combat_section()
		_statuses_section()
		_gm_moves_section()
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
	# the character creator's "?" panel: plain-language guide (core roll, what the stats mean, what to pick)
	var hr := _row(_form, "help text")
	var te := TextEdit.new()
	te.text = str(data.get("help", ""))
	te.custom_minimum_size = Vector2(360, 90)
	te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	te.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	te.text_changed.connect(func(): data["help"] = te.text; _changed())
	hr.add_child(te)


func _checks_section() -> void:
	_heading(_form, "Stats")
	_hint(_form, "Numbers a character has (stored per unit in its rules state, not the engine's six scores). May be empty.")
	_records(_form, _arr("stats"), [{"k": "id"}, {"k": "name"}, {"k": "min", "t": "int"}, {"k": "max", "t": "int", "d": 10},
		{"k": "default", "t": "int"}, {"k": "desc"}], {"id": "", "name": "", "min": 0, "max": 10, "default": 0})
	_heading(_form, "Skills (the check ids dialogues name)")
	_records(_form, _arr("skills"), [{"k": "id"}, {"k": "name"}, {"k": "stat", "t": "enum", "o": [""] + _ids("stats")}, {"k": "text"}]
		+ ([{"k": "stats", "t": "ids", "o": _ids("stats") + _ids("resources"), "h": "stats (best rolled)"}] if _family() == "challenge" else [])
		+ ([{"k": "base", "t": "int", "h": "base %"}, {"k": "base_stat", "t": "enum", "o": [""] + _ids("stats"), "h": "or stat"},
			{"k": "base_x", "t": "int", "d": 1, "h": "x"}, {"k": "group"}] if _family() == "percentile" else []),
		{"id": "", "name": ""})
	_heading(_form, "Tags (free-text descriptors, FU style)")
	_records(_form, _arr("tags"), [{"k": "id"}, {"k": "name"}, {"k": "roll_mod", "t": "int"}, {"k": "auto", "t": "bool"}],
		{"id": "", "name": "", "roll_mod": 1})


func _resolution_section() -> void:
	_heading(_form, "Resolution (the dice)")
	var r := _sub(data, "resolution")
	var fam := str(r.get("family", "pool_keep"))
	var row := _row(_form, "family")
	_enum(row, r, "family", ["pool_keep", "sum", "count", "fate", "opposed_pool", "challenge", "percentile", "fate_core", "fitd", "lancer"], "pool_keep", true)
	_hint(row, {"pool_keep": "roll dice, keep the highest (or lowest with penalty steps)", "sum": "NdX + modifier",
		"count": "count dice at or above a number", "fate": "4dF + modifier",
		"opposed_pool": "both sides roll d6 pools (skill level = dice), higher total wins; skills are learned in play",
		"challenge": "action die + stat against challenge dice (Ironsworn): beat all = strong hit, some = weak hit, none = miss",
		"percentile": "d100 roll-under skills (BRP): critical, special, success, failure, fumble; skills improve by use",
		"fate_core": "4dF + approach on the ladder (Fate Core): aspects and fate points, stunts, stress and consequences",
		"fitd": "d6 action pools keep the highest (Forged in the Dark): position/effect, stress/trauma, clocks, downtime",
		"lancer": "mechs (Lancer): d20 vs 10 / Evasion / E-Defense, accuracy and difficulty d6s, heat, structure and stress"}.get(fam, ""))
	if fam == "lancer":
		_lancer_section()
		return
	if fam == "fitd":
		_fitd_section()
		return
	if fam == "fate_core":
		_fate_core_section()
		return
	if fam == "percentile":
		_percentile_section()
		return
	if fam == "opposed_pool":
		_opposed_section(r)
		return
	if fam == "challenge":
		_challenge_section()
		return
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
	if fam == "sum":
		_label(_form, "Natural results: this raw roll (one die's face, or the dice total) gives this result whatever the modifiers (Cairn d20: 1 passes, 20 fails; 2d6: 2 fails, 12 succeeds)")
		if not r.get("natural", []) is Array or not r.has("natural"):
			r["natural"] = []
		_records(_form, r["natural"], [{"k": "face", "t": "int", "d": 1}, {"k": "result", "t": "enum", "o": ["critical", "success", "partial", "fail", "fumble"]}],
			{"face": 1, "result": "success"})
	_hint(_form, "Modifiers: where a roll's modifier comes from (steps for pool_keep, extra dice for count, a flat add otherwise).")
	var mc := _sub(r, "modifiers")
	row = _row(_form, "trained adds")
	_int(row, mc, "trained", 0, -10, 10)
	_label(row, "rank")
	_enum(row, mc, "rank", ["none", "add"], "none")
	_label(row, "stat")
	_enum(row, mc, "stat", ["none", "value", "mod", "table"], "none", true)
	if str(mc.get("stat", "none")) == "table":
		_stat_table(_row(_form, "stat table (score:mod)"), r)
	row = _row(_form, "gear field")
	_text(row, mc, "gear_field", "item field, e.g. steps")
	_check(row, mc, "statuses", "status mods.hit", true)
	_enum(_row(_form, "band on"), data, "band_on", ["value", "margin"], "value")


## family opposed_pool: the "opposed" numbers and the "learning" rules (docs/system_format.md).
func _opposed_section(r: Dictionary) -> void:
	_int(_row(_form, "die faces"), r, "die", 6, 2, 100)
	_heading(_form, "Opposed pools")
	var o := _sub(data, "opposed")
	var row := _row(_form, "DC per die")
	_int(row, o, "dc_per_die", 5, 1, 50)
	_label(row, "damage cap")
	_int(row, o, "damage_cap", 6, 1, 99)
	_label(row, "character HP")
	_int(row, o, "hp_character", 10, 1, 999)
	row = _row(_form, "max threat")
	_int(row, o, "max_threat", 6, 1, 20)
	_label(row, "HP per threat")
	_int(row, o, "hp_per_threat", 3, 1, 99)
	row = _row(_form, "5e blocks: threat per HP")
	_int(row, o, "threat_per_hp", 20, 1, 999)
	_label(row, "HP divisor")
	_int(row, o, "threat_hp_divisor", 10, 1, 999)
	_hint(_form, "A DC becomes round(DC / DC per die) opposing dice. Damage = the margin, 1..cap. Monsters roll their units.json \"threat\".")
	_heading(_form, "Learning (skills from play)")
	var l := _sub(data, "learning")
	row = _row(_form, "base skill")
	_text(row, l, "base_skill", "Do Anything", true)
	_label(row, "max level")
	_int(row, l, "max_level", 6, 1, 20)
	row = _row(_form, "XP per failed roll")
	_int(row, l, "xp_per_fail", 1, 0, 99)
	_check(row, l, "spend_xp", "spend XP to learn (1 per non-six die)", true)
	row = _row(_form, "combat tag")
	_text(row, l, "combat_tag", "combat")
	_label(row, "default check")
	_text(row, l, "default_check", "do_anything")
	_hint(_form, "Aliases: extra tags per check id, used to find a matching learned skill and to tag a new one (e.g. persuasion: social).")
	var al := _sub(l, "aliases")
	for sid in _ids("skills") + al.keys().filter(func(k): return not str(k) in _ids("skills")):
		_strs(_row(_form, str(sid)), al, str(sid), "tags, e.g. social, talk")


func _family() -> String:
	var r = data.get("resolution", {})
	return str(r.get("family", "pool_keep")) if r is Dictionary else "pool_keep"


## family lancer: the "lancer" section (docs/system_format.md, "Lancer"). The main numbers are a form; frames, NPC
## classes and the structure/stress tables are nested objects, listed here and edited in system.json.
func _lancer_section() -> void:
	_heading(_form, "Lancer (pilot classes come from the frames)")
	var c := _sub(data, "lancer")
	var row := _row(_form, "start LL")
	_int(row, c, "start_ll", 2, 0, 12)
	_label(row, "LL cap")
	_int(row, c, "ll_cap", 6, 1, 12)
	for k in ["frames", "npc_classes", "talents", "structure_effects", "stress_effects"]:
		row = _row(_form, k)
		_label(row, ", ".join(_sub(c, k).keys().filter(func(x): return not str(x).begins_with("_"))) + "  (edit in system.json)")


## family fitd: the "fitd" section (docs/system_format.md, "Forged in the Dark"). Its four tables are nested objects
## (rules numbers, playbooks with specials, crews, clocks); the form edits the main numbers and the clocks and shows
## the rest as JSON (edit those in system.json).
func _fitd_section() -> void:
	_heading(_form, "Forged in the Dark (playbooks are the classes)")
	var c := _sub(data, "fitd")
	var rl := _sub(c, "rules")
	var row := _row(_form, "stress max")
	_int(row, rl, "stress_max", 9, 1, 20)
	_label(row, "creation dots")
	_int(row, rl, "creation_dots", 7, 0, 20)
	_label(row, "max dots")
	_int(row, rl, "max_dots", 4, 1, 6)
	row = _row(_form, "push stress")
	_int(row, rl, "push_stress", 2, 0, 9)
	_label(row, "assist stress")
	_int(row, rl, "assist_stress", 1, 0, 9)
	var clocks := _sub(c, "clocks")
	for cid in clocks.keys():
		if str(cid).begins_with("_") or not clocks[cid] is Dictionary:
			continue
		row = _row(_form, "clock " + str(cid))
		_int(row, clocks[cid], "size", 4, 4, 12)
	for k in ["playbooks", "crews"]:
		row = _row(_form, k)
		_label(row, ", ".join(_sub(c, k).keys().filter(func(x): return not str(x).begins_with("_"))) + "  (edit in system.json)")


## family fate_core: the "fate_core" section (docs/system_format.md, "Fate Core"). The approaches are the stats.
func _fate_core_section() -> void:
	_heading(_form, "Fate Core (approaches are the stats above)")
	var c := _sub(data, "fate_core")
	var row := _row(_form, "approach array")
	_ints(row, c, "approach_array", "e.g. 3, 2, 2, 1, 1, 0")
	_label(row, "defend with")
	_id_list(row, c, "defend_with", _ids("stats"))
	row = _row(_form, "refresh")
	_int(row, c, "refresh", 3, 0, 20)
	_label(row, "threat default")
	_int(row, c, "default_refresh", 3, 0, 20)
	_label(row, "approach cap")
	_int(row, c, "approach_cap", 4, 0, 10)
	row = _row(_form, "invoke bonus")
	_int(row, c, "invoke_bonus", 2, 0, 10)
	_label(row, "style shifts")
	_int(row, c, "style_shifts", 3, 1, 10)
	_label(row, "XP per growth")
	_int(row, c, "growth_xp", 100, 1, 9999)
	for key in ["consequences", "ladder", "stunts", "archetypes", "stat_map"]:
		if not c.get(key, []) is Array or not c.has(key):
			c[key] = []
	_hint(_form, "Consequences: a slot absorbs this much harm when stress can't take a hit (threats list theirs in units.json fate.consequences).")
	_records(_form, c["consequences"], [{"k": "id"}, {"k": "absorb", "t": "int", "d": 2}], {"id": "", "absorb": 2})
	_hint(_form, "The ladder: a number's name.")
	_records(_form, c["ladder"], [{"k": "value", "t": "int"}, {"k": "label"}], {"value": 0, "label": ""})
	_hint(_form, "Stunts: +bonus to an ability naming the stunt, or (checks) to any roll of these approaches.")
	_records(_form, c["stunts"], [{"k": "id"}, {"k": "name"}, {"k": "approaches", "t": "ids", "o": _ids("stats")}, {"k": "bonus", "t": "int", "d": 2},
		{"k": "checks", "t": "bool"}, {"k": "desc"}], {"id": "", "name": "", "approaches": [], "bonus": 2, "checks": false})
	_hint(_form, "Archetypes (the creator): sample unit, stress, stunts, aspects, abilities, and the order the approach array fills.")
	var st_ids: Array = c["stunts"].map(func(x): return str(x.get("id", "")) if x is Dictionary else "")
	_records(_form, c["archetypes"], [{"k": "id"}, {"k": "name"}, {"k": "unit", "t": "enum", "o": [""] + _content_ids("units")},
		{"k": "stress", "t": "int", "d": 6}, {"k": "stunts", "t": "ids", "o": st_ids}, {"k": "aspects", "t": "ids", "o": []},
		{"k": "abilities", "t": "ids", "o": _content_ids("abilities")}, {"k": "approach_order", "t": "ids", "o": _ids("stats")}, {"k": "desc"}],
		{"id": "", "name": "", "unit": "", "stress": 6})
	_hint(_form, "5e stat ids (trap saves, effects) -> approach.")
	_records(_form, c["stat_map"], [{"k": "from"}, {"k": "to", "t": "enum", "o": _ids("stats")}], {"from": "", "to": ""})


## family percentile: the "percentile" section (docs/system_format.md, "Percentile skills").
func _percentile_section() -> void:
	_heading(_form, "Percentile skills (d100 roll-under)")
	var c := _sub(data, "percentile")
	var row := _row(_form, "critical: chance /")
	_int(row, c, "critical_div", 20, 1, 100)
	_label(row, "special: chance /")
	_int(row, c, "special_div", 5, 1, 100)
	_label(row, "fumble: top 1/")
	_int(row, c, "fumble_div", 20, 1, 100)
	row = _row(_form, "always succeeds <=")
	_int(row, c, "auto_success", 5, 0, 100)
	_label(row, "always fails >=")
	_int(row, c, "auto_fail", 96, 1, 101)
	_label(row, "skill max")
	_int(row, c, "skill_max", 100, 1, 999)
	row = _row(_form, "DC easy <=")
	_int(row, c, "easy_max", 9, 0, 99)
	_label(row, "difficult >=")
	_int(row, c, "difficult_min", 15, 0, 99)
	_label(row, "stat roll x")
	_int(row, c, "characteristic_roll_mult", 5, 1, 20)
	row = _row(_form, "resistance base")
	_int(row, c, "resistance_base", 50, 0, 100)
	_label(row, "per point")
	_int(row, c, "resistance_step", 5, 0, 50)
	_label(row, "extra defence -%")
	_int(row, c, "defense_penalty", 30, 0, 100)
	row = _row(_form, "improvement dice")
	_text(row, c, "improvement_dice", "1d6")
	_label(row, "5e trained +")
	_int(row, c, "trained_bonus", 25, 0, 100)
	_label(row, "SIZ default")
	_int(row, c, "siz_default", 12, 1, 30)
	row = _row(_form, "sanity meter")
	_enum(row, c, "sanity_resource", [""] + _ids("resources"), "")
	_label(row, "x POW")
	_int(row, c, "sanity_mult", 5, 1, 20)
	row = _row(_form, "5e attack base %")
	_int(row, c, "five_e_attack_base", 30, 0, 100)
	_label(row, "per +1")
	_int(row, c, "five_e_attack_step", 5, 0, 20)
	_label(row, "starting party")
	_id_list(row, c, "party", _content_ids("units"))
	for key in ["damage_bonus", "skill_map", "stat_map", "characteristic_from_5e", "creation_rolls"]:
		if not c.get(key, []) is Array or not c.has(key):
			c[key] = []
	_hint(_form, "Damage bonus: STR+SIZ up to max -> dice (\"\" none, \"-1d4\" a penalty); above the last row +1d6 per step.")
	_int(_row(_form, "step per +1d6"), c, "damage_bonus_step", 16, 1, 99)
	_records(_form, c["damage_bonus"], [{"k": "max", "t": "int"}, {"k": "dice"}], {"max": 0, "dice": ""})
	_hint(_form, "5e content: check ids -> skills, stat ids -> stats, and the 5e score each stat borrows for 5e stat blocks.")
	_records(_form, c["skill_map"], [{"k": "from"}, {"k": "to", "t": "enum", "o": _ids("skills")}], {"from": "", "to": ""})
	_records(_form, c["stat_map"], [{"k": "from"}, {"k": "to", "t": "enum", "o": _ids("stats")}], {"from": "", "to": ""})
	_records(_form, c["characteristic_from_5e"], [{"k": "stat", "t": "enum", "o": _ids("stats")}, {"k": "from"}], {"stat": "", "from": ""})
	_heading(_form, "Character creation (rolled stats, profession and personal skill points)")
	_records(_form, c["creation_rolls"], [{"k": "stat", "t": "enum", "o": _ids("stats")}, {"k": "dice"}], {"stat": "", "dice": "3d6"})
	row = _row(_form, "profession points")
	_int(row, c, "creation_profession_points", 250, 0, 999)
	_label(row, "personal = INT x")
	_int(row, c, "creation_personal_mult", 10, 0, 50)
	_label(row, "step")
	_int(row, c, "creation_step", 5, 1, 50)
	_label(row, "cap")
	_int(row, c, "creation_skill_cap", 75, 1, 100)


## family challenge: the "challenge" section and the oracles (docs/system_format.md, "Action and challenge dice").
func _challenge_section() -> void:
	_heading(_form, "Action and challenge dice")
	var c := _sub(data, "challenge")
	var row := _row(_form, "action die")
	_int(row, c, "action_die", 6, 2, 100)
	_label(row, "challenge die")
	_int(row, c, "challenge_die", 10, 2, 100)
	_label(row, "challenge dice")
	_int(row, c, "challenge_dice", 2, 1, 5)
	_label(row, "score cap")
	_int(row, c, "score_cap", 10, 1, 100)
	row = _row(_form, "momentum meter")
	_enum(row, c, "momentum", [""] + _ids("resources"), "")
	_label(row, "reset")
	_int(row, c, "momentum_reset", 2, -10, 20)
	_label(row, "strong hit")
	_int(row, c, "momentum_on_strong", 1, -5, 5)
	_label(row, "miss")
	_int(row, c, "momentum_on_miss", -1, -5, 5)
	row = _row(_form, "progress boxes")
	_int(row, c, "track_boxes", 10, 1, 40)
	_label(row, "ticks per box")
	_int(row, c, "ticks_per_box", 4, 1, 10)
	_label(row, "default rank")
	_text(row, c, "default_rank", "dangerous", true)
	row = _row(_form, "prepared status")
	_enum(row, c, "prepared_status", [""] + _content_ids("statuses"), "")
	_label(row, "asset list")
	_enum(row, c, "asset_list", [""] + _ids("lists"), "")
	row = _row(_form, "clash check")
	_text(row, c, "clash_check", "clash")
	_label(row, "stats")
	_id_list(row, c, "clash_stats", _ids("stats"))
	row = _row(_form, "initiative stat")
	_enum(row, c, "initiative_stat", [""] + _ids("stats"), "")
	_label(row, "+")
	_int(row, c, "initiative_add", 4, -10, 20)
	_label(row, "threats roll")
	_text(row, c, "threat_initiative", "1d10")
	row = _row(_form, "end-the-fight move")
	_text(row, c, "end_fight_move", "end_the_fight")
	_label(row, "momentum cost (weak/miss)")
	_int(row, c, "end_fight_cost", 2, 0, 10)
	_hint(_form, "Ranks: progress ticks a hit marks on a threat of this rank (its hp is the track) and the harm it deals. Units pick one with \"rank\".")
	if not c.get("ranks", []) is Array or not c.has("ranks"):
		c["ranks"] = []
	_records(_form, c["ranks"], [{"k": "id"}, {"k": "ticks", "t": "int", "d": 8}, {"k": "harm", "t": "int", "d": 2}], {"id": "", "ticks": 8, "harm": 2})
	_hint(_form, "Other moves (progress moves, names for labels): not rolled with a stat.")
	if not c.get("moves", []) is Array or not c.has("moves"):
		c["moves"] = []
	_records(_form, c["moves"], [{"k": "id"}, {"k": "name"}, {"k": "text"}], {"id": "", "name": ""})
	_heading(_form, "Oracles (dialogue event {\"do\": \"oracle\", \"tables\": [ids]})")
	var orc := _arr("oracles")
	for i in orc.size():
		if not orc[i] is Dictionary:
			continue
		var o: Dictionary = orc[i]
		row = _row(_form, "oracle id")
		_text(row, o, "id", "", true)
		_label(row, "name")
		_text(row, o, "name")
		_label(row, "dice")
		_text(row, o, "dice", "1d100")
		_btn(row, "✕", func(): orc.remove_at(i); _changed(true))
		var te := TextEdit.new()
		te.text = "\n".join(o.get("rows", []).map(func(x): return "%d-%d %s" % [int(x.get("min", 0)), int(x.get("max", 0)), str(x.get("text", ""))]))
		te.custom_minimum_size = Vector2(360, 80)
		te.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		te.tooltip_text = "One row per line: min-max text"
		te.text_changed.connect(func():
			var rows: Array = []
			for line in te.text.split("\n", false):
				var sp := line.strip_edges().split(" ", true, 1)
				var mm := sp[0].split("-")
				if mm.size() == 2 and mm[0].is_valid_int() and mm[1].is_valid_int():
					rows.append({"min": int(mm[0]), "max": int(mm[1]), "text": sp[1] if sp.size() > 1 else ""})
			o["rows"] = rows
			_changed())
		_form.add_child(te)
	_btn(_form, "+ oracle", func(): orc.append({"id": "oracle_%d" % (orc.size() + 1), "name": "", "dice": "1d100", "rows": []}); _changed(true))


## resolution.stat_table as "3:-3, 5:-2, 8:-1, ..." (ascending max score : modifier).
func _stat_table(parent: Control, r: Dictionary) -> void:
	var e := LineEdit.new()
	var rows = r.get("stat_table", [])
	e.text = ", ".join(rows.map(func(x): return "%d:%d" % [int(x[0]), int(x[1])])) if rows is Array else ""
	e.placeholder_text = "e.g. 3:-3, 5:-2, 8:-1, 12:0, 15:1, 17:2, 18:3"
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.text_changed.connect(func(t):
		var out: Array = []
		for part in t.split(",", false):
			var kv: PackedStringArray = str(part).strip_edges().split(":")
			if kv.size() == 2 and kv[0].strip_edges().is_valid_int() and kv[1].strip_edges().is_valid_int():
				out.append([int(kv[0]), int(kv[1])])
		r["stat_table"] = out
		_changed())
	parent.add_child(e)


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
	_text(_row(_form, "fixed check text"), d, "text", "e.g. 2d6: 10+ / 7-9 / 6- (bands fixed, dc unused)")
	_int(_row(_form, "opposed dc"), d, "opposed", 10)


func _resources_section() -> void:
	_heading(_form, "Resources (exactly one hp)")
	var res := _arr("resources")
	_records(_form, res, [{"k": "id"}, {"k": "name"}, {"k": "role", "t": "enum", "o": ["hp", "meter"], "d": "meter"},
		{"k": "min", "t": "int"}, {"k": "max", "t": "int"}, {"k": "start", "t": "int"},
		{"k": "refresh", "t": "enum", "o": ["long_rest", "never"], "d": "never"}, {"k": "who", "t": "enum", "o": ["party", "all"], "d": "party"},
		{"k": "hud", "t": "bool"}, {"k": "at_zero", "t": "enum", "o": ["", "down"], "h": "at 0"}, {"k": "flag", "ph": "flag, {unit}"}],
		{"id": "", "name": "", "role": "meter", "min": 0, "max": 3, "start": 1, "refresh": "long_rest", "who": "party", "hud": true, "at_zero": ""}, ["role"])
	_hint(_form, "at 0 \"down\": emptying this meter takes the unit out (Morale). Conditions can read the lead character's meters as meter_<id> and meter_<id>_pct (0 to 1).")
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
	_label(r, "+ stat score")
	_enum(r, h, "hp_stat", [""] + _ids("stats"), "")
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
	_label(_form, "At 0 hp")
	r = _row(_form, "a unit at 0 hp")
	_enum(r, h, "zero_hp", ["down", "stand"], "down")
	_hint(r, "down: it drops (5e, 24XX). stand: it keeps going; only overflow or a table row takes it out (Cairn).")
	_hint(_form, "Overflow: harm past 0 hp comes off this stat, then a save on it; failing (or the stat reaching 0) adds the status and, if ticked, takes the unit out (Cairn: STR, critical damage).")
	var ov := _sub(h, "overflow")
	r = _row(_form, "overflow stat")
	_enum(r, ov, "stat", [""] + _ids("stats"), "")
	_label(r, "fail status")
	_enum(r, ov, "fail_status", [""] + _content_ids("statuses"), "")
	_label(r, "save dc")
	_int(r, ov, "save_dc", 0, 0, 100)
	_check(r, ov, "fail_down", "fail takes it out", true)
	_hint(_form, "Zero-hp table: when a hit lands hp on exactly 0 (or any 0), the row matching the hp that hit took runs (Cairn scars). Each row can add a status, raise max hp or a stat by a roll (raise = keep the roll if higher, add, set), gate those on a save, and take the unit out.")
	var zt := _sub(h, "zero_table")
	r = _row(_form, "table runs when hp is")
	_enum(r, zt, "when", ["exact", "any"], "exact")
	if not zt.get("rows", []) is Array or not zt.has("rows"):
		zt["rows"] = []
	var chk: Array = [""] + check_ids()
	_records(_form, zt["rows"], [{"k": "min", "t": "int", "d": 1, "h": "hp lost from"}, {"k": "max", "t": "int", "d": 1, "h": "to"},
		{"k": "name"}, {"k": "text", "h": "what happens"},
		{"k": "status", "t": "enum", "o": [""] + _content_ids("statuses")}, {"k": "rounds", "t": "int", "d": 99},
		{"k": "save", "t": "enum", "o": chk, "h": "save first"},
		{"k": "max_hp_dice", "ph": "1d6", "h": "max hp roll"}, {"k": "max_hp_mode", "t": "enum", "o": ["raise", "add", "set"], "d": "raise", "h": "max hp"},
		{"k": "stat", "t": "enum", "o": [""] + _ids("stats")}, {"k": "stat_dice", "ph": "3d6", "h": "stat roll"},
		{"k": "stat_mode", "t": "enum", "o": ["raise", "add", "set"], "d": "raise", "h": "stat"},
		{"k": "down", "t": "bool", "h": "takes out"}],
		{"min": 1, "max": 1, "name": "", "text": "", "status": "", "rounds": 99, "save": "", "max_hp_dice": "", "max_hp_mode": "raise",
			"stat": "", "stat_dice": "", "stat_mode": "raise", "down": false})


func _combat_section() -> void:
	_heading(_form, "Combat")
	var c := _sub(data, "combat")
	var checks: Array = [""] + check_ids()
	var r := _row(_form, "turn order")
	_enum(r, c, "turn_order", ["party_first", "roll"], "party_first")
	_label(r, "CLASS damage = class field")
	_text(r, c, "class_damage_field", "e.g. damage")
	_label(r, "initiative check")
	_enum(r, c, "initiative_skill", checks)
	r = _row(_form, "party attack")
	_enum(r, c, "party_attack", ["roll", "auto"], "roll")
	_label(r, "default skill")
	_enum(r, c, "default_skill", checks)
	r = _row(_form, "enemy attack")
	_enum(r, c, "enemy_attack", ["target_defends", "roll", "auto"], "target_defends")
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
	r = _row(_form, "defend partial harm x")
	_float(r, c, "defend_partial_damage", 0.5)
	_label(r, "rounding")
	_enum(r, c, "partial_damage_rounding", ["up", "down"])
	_check(_row(_form, "help action"), c, "help_action", "an action in a fight gets a downed ally up (BG3 Help)", false)


# --- Content: the system's own abilities, items and statuses (data/systems/<sid>/<kind>.json) ----------
# Edited as flat records; nested JSON fields are flattened on load and rebuilt on save. Fields the form
# doesn't show are kept as they were.

const CONTENT_KINDS := ["abilities", "items", "statuses"]
const FLAT := {
	"items": {"weapon_damage": ["weapon", "damage"], "ranged": ["weapon", "ranged"], "weapon_range": ["weapon", "range"], "armor": ["mods", "ac"]},
	"statuses": {"hit": ["mods", "hit"], "ac": ["mods", "ac"]},
	"abilities": {},
}
var pack_content := {}   # kind -> Array of flat records ({"id", ...})
var _content_snap := {}   # kind -> JSON of the records as loaded/saved; save writes a kind only if it changed


func _content_path(kind: String) -> String:
	return DIR + sid + "/" + kind + ".json"


func load_content() -> void:
	pack_content = {}
	_content_snap = {}
	for kind in CONTENT_KINDS:
		var arr: Array = []
		var d := read_json(_content_path(kind)) if FileAccess.file_exists(_content_path(kind)) else {}
		for k in d:
			if str(k).begins_with("_") or not d[k] is Dictionary:
				continue
			var rec: Dictionary = (d[k] as Dictionary).duplicate(true)
			rec["id"] = str(k)
			for fk in FLAT[kind]:
				var p: Array = FLAT[kind][fk]
				var sub = rec.get(p[0], {})
				if sub is Dictionary and sub.has(p[1]):
					rec[fk] = sub[p[1]]
			arr.append(rec)
		pack_content[kind] = arr
		_content_snap[kind] = JSON.stringify(arr)


## Write each changed kind back as {id: record}; nested fields rebuilt, empty ones dropped.
func save_content() -> void:
	for kind in CONTENT_KINDS:
		if JSON.stringify(pack_content.get(kind, [])) == str(_content_snap.get(kind, "")):
			continue
		var out := {}
		var path := _content_path(kind)
		var old := read_json(path) if FileAccess.file_exists(path) else {}
		if old.has("_doc"):
			out["_doc"] = old["_doc"]
		for rec in pack_content.get(kind, []):
			var id := str(rec.get("id", "")).strip_edges()
			if id == "":
				continue
			var r: Dictionary = (rec as Dictionary).duplicate(true)
			r.erase("id")
			for fk in FLAT[kind]:
				var p: Array = FLAT[kind][fk]
				var v = r.get(fk, null)
				r.erase(fk)
				var sub: Dictionary = r.get(p[0], {}) if r.get(p[0], {}) is Dictionary else {}
				if v == null or (v is String and v == "") or (v is bool and not v) or ((v is int or v is float) and v == 0):
					sub.erase(p[1])
				else:
					sub[p[1]] = v
				if sub.is_empty():
					r.erase(p[0])
				else:
					r[p[0]] = sub
			for k in r.keys():
				if r[k] is String and r[k] == "" and k != "name":
					r.erase(k)
			out[id] = r
			_content[kind][id] = r
		if out.is_empty() and not FileAccess.file_exists(path):
			continue
		write_json(path, out)
		_content_snap[kind] = JSON.stringify(pack_content[kind])


func add_content(kind: String, rec: Dictionary) -> void:
	pack_content[kind].append(rec)
	_changed(true)


func _statuses_section() -> void:
	_heading(_form, "Abilities, items, statuses")
	_hint(_form, "This system's own content (data/systems/%s/). Ids must start with \"%s_\". Abilities appear on the hotbar when a class lists them; items in class equipment and creator gear; statuses in harm and combat." % [sid, sid])
	if pack_content.is_empty():
		load_content()
	var checks: Array = [""] + check_ids()
	var statuses: Array = [""] + _content_ids("statuses")
	_label(_form, "Abilities (type attack = a hotbar attack; weapon = uses the equipped weapon's damage)")
	_records(_form, pack_content["abilities"], [{"k": "id", "ph": sid + "_attack"}, {"k": "name"},
		{"k": "type", "t": "enum", "o": ["attack", "heal", "buff", "self"], "d": "attack"},
		{"k": "skill", "t": "enum", "o": checks, "h": "check"}, {"k": "weapon", "t": "bool", "h": "weapon dmg"},
		{"k": "damage", "ph": "1d6", "h": "damage/heal"}, {"k": "range", "t": "float", "h": "range m"},
		{"k": "anim", "t": "enum", "o": ["slash", "shoot", "cast"], "d": "slash"},
		{"k": "apply_status", "t": "enum", "o": statuses, "h": "status"}, {"k": "status_rounds", "t": "int", "h": "rounds"}],
		{"id": sid + "_", "name": "", "type": "attack", "anim": "slash", "range": 1.6, "weapon": true, "damage": ""})
	_label(_form, "Items (weapon damage and armor are what combat reads; armor is subtracted or used as steps per Harm)")
	_records(_form, pack_content["items"], [{"k": "id", "ph": sid + "_sword"}, {"k": "name"},
		{"k": "slot", "t": "enum", "o": ["weapon", "ranged", "armor", "shield", "accessory", "consumable"], "d": "weapon"},
		{"k": "weapon_damage", "ph": "1d8", "h": "weapon dmg"}, {"k": "ranged", "t": "bool"}, {"k": "weapon_range", "t": "float", "h": "range m"},
		{"k": "armor", "t": "int"}, {"k": "price", "t": "int"}, {"k": "desc", "h": "description"}],
		{"id": sid + "_", "name": "", "slot": "weapon", "price": 0, "desc": ""})
	_label(_form, "Statuses (hit = roll modifier or steps, ac = armor/defense; skip turn = taken out)")
	_records(_form, pack_content["statuses"], [{"k": "id", "ph": sid + "_deprived"}, {"k": "name"},
		{"k": "hit", "t": "int"}, {"k": "ac", "t": "int"}, {"k": "skip_turn", "t": "bool", "h": "skip turn"}, {"k": "desc", "h": "description"}],
		{"id": sid + "_", "name": "", "desc": ""})


## gm_moves: what a threat ability's "gm_move" means; a hit may move a tracker. Then per-skill outcomes (PbtA moves).
func _gm_moves_section() -> void:
	_heading(_form, "GM moves (threat abilities' gm_move)")
	_records(_form, _arr("gm_moves"), [{"k": "id"}, {"k": "name"}, {"k": "text"}, {"k": "track", "t": "enum", "o": [""] + _sub(data, "trackers").keys()},
		{"k": "add", "t": "int", "d": 1}], {"id": "", "name": ""})
	_heading(_form, "Skill outcomes in combat (PbtA moves)")
	_hint(_form, "When a party attack rolls this skill and gets the result: counter = the target hits back; minus = damage dice taken off; status = on the attacker.")
	for sk in _arr("skills"):
		if not sk is Dictionary or str(sk.get("id", "")) == "":
			continue
		for res in ["partial", "fail"]:
			var eff := _sub(sk, "on_" + res)
			var row := _row(_form, "%s %s" % [sk["id"], res])
			_check(row, eff, "counter", "counter")
			_label(row, "minus")
			_text(row, eff, "damage_minus", "e.g. 1d6")
			_label(row, "status")
			_text(row, eff, "status")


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
	_label(r, "party XP per failed roll")
	_int(r, a, "xp_on_fail", 0, 0, 99)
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
	r = _row(_form, "picks come from")
	_enum(r, a, "pick_list", [""] + _ids("lists"), "")
	_label(r, "max skill rank")
	_int(r, a, "max_rank", 99, 1, 99)
	_label(r, "skill cap")
	_enum(r, a, "rank_cap", ["fixed", "stat"], "fixed")
	_hint(_form, "Grants are spent on the level-up screen (party menu). A milestone dialogue event {\"type\": \"ruleset\", \"advance\": true} gives everyone a level.")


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
		_class_picks(box, c)
		box.add_child(HSeparator.new())
	_btn(_form, "+ class", func():
		arr.append({"id": sid + "_class_%d" % (arr.size() + 1), "name": "", "desc": "", hpf: 6, "skills": [], "equipment": {},
			"levels": {"1": {"abilities": []}}, "picks": []})
		_changed(true))


func _backgrounds_section() -> void:
	_heading(_form, "Backgrounds (optional; each grants one skill)")
	_records(_form, _arr("backgrounds"), [{"k": "id"}, {"k": "name"}, {"k": "skill", "t": "enum", "o": [""] + check_ids()},
		{"k": "items", "t": "ids", "o": _content_ids("items"), "h": "starting gear"}, {"k": "desc"}],
		{"id": "", "name": "", "skill": "", "items": [], "desc": ""})


func _misc_section() -> void:
	_lists_section()
	_steps_section()
	_heading(_form, "Text")
	var tx := _sub(data, "text")
	var r := _row(_form, "bonus word")
	_text(r, tx, "bonus_word", "step")
	_check(r, tx, "keep_text", "show kept die", true)


## A list of strings as "a, b".
func _strs(parent: Control, d: Dictionary, key: String, ph := "") -> LineEdit:
	var e := LineEdit.new()
	e.text = ", ".join(d.get(key, []).map(func(x): return str(x))) if d.get(key, []) is Array else ""
	e.placeholder_text = ph
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.text_changed.connect(func(t):
		var arr: Array = Array(t.split(",", false)).map(func(x): return str(x).strip_edges()).filter(func(x): return x != "")
		if arr.is_empty():
			d.erase(key)
		else:
			d[key] = arr
		_changed())
	parent.add_child(e)
	return e


## Items as "id x2, id": {id: n}.
func _items_field(parent: Control, d: Dictionary, key: String) -> LineEdit:
	var e := LineEdit.new()
	var cur: Dictionary = d.get(key, {}) if d.get(key, {}) is Dictionary else {}
	e.text = ", ".join(cur.keys().map(func(k): return str(k) + ("" if int(cur[k]) == 1 else " x%d" % int(cur[k]))))
	e.placeholder_text = "item_id x2, other_item"
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.text_changed.connect(func(t):
		var out := {}
		for bit in t.split(",", false):
			var parts: PackedStringArray = bit.strip_edges().split(" x")
			if parts[0].strip_edges() != "":
				out[parts[0].strip_edges()] = int(parts[1]) if parts.size() > 1 and parts[1].strip_edges().is_valid_int() else 1
		if out.is_empty():
			d.erase(key)
		else:
			d[key] = out
		_changed())
	parent.add_child(e)
	var m := MenuButton.new()
	m.text = "+▾"
	for o in _content_ids("items"):
		m.get_popup().add_item(str(o))
	m.get_popup().index_pressed.connect(func(i):
		e.text = (e.text + ", " if e.text.strip_edges() != "" else "") + m.get_popup().get_item_text(i)
		e.text_changed.emit(e.text))
	parent.add_child(m)
	return e


## A class's picks (chosen in the class step): [{id, label, options: [{id, name, desc, skill, abilities, items}]}].
func _class_picks(box: VBoxContainer, c: Dictionary) -> void:
	if not c.get("picks", []) is Array or not c.has("picks"):
		c["picks"] = []
	var picks: Array = c["picks"]
	_label(box, "Picks (one option of each is chosen in the creator's class step):")
	for i in picks.size():
		if not picks[i] is Dictionary:
			continue
		var pk: Dictionary = picks[i]
		var r := _row(box, "  pick id")
		_text(r, pk, "id", "gear", true)
		_label(r, "label")
		_text(r, pk, "label", "Gear")
		_btn(r, "✕ pick", func(): picks.remove_at(i); _changed(true))
		if not pk.get("options", []) is Array:
			pk["options"] = []
		var opts: Array = pk["options"]
		for j in opts.size():
			var o: Dictionary = opts[j]
			var orow := _row(box, "    option")
			_text(orow, o, "id", "id", true)
			_text(orow, o, "name", "name", true)
			_text(orow, o, "desc", "desc")
			_label(orow, "skill")
			_enum(orow, o, "skill", [""] + check_ids(), "")
			_btn(orow, "✕", func(): opts.remove_at(j); _changed(true))
			var orow2 := _row(box, "      grants")
			_label(orow2, "abilities")
			_id_list(orow2, o, "abilities", _content_ids("abilities"))
			_label(orow2, "items")
			_items_field(orow2, o, "items")
		_btn(box, "    + option", func(): opts.append({"id": "opt_%d" % (opts.size() + 1), "name": "", "desc": ""}); _changed(true))
	_btn(box, "+ pick", func(): picks.append({"id": "pick_%d" % (picks.size() + 1), "label": "", "options": []}); _changed(true))


func _lists_section() -> void:
	_heading(_form, "Lists (what picks/gear steps and level-up picks choose from)")
	_hint(_form, "Each entry may grant abilities, items, a skill or a status (a lasting passive). kind is a hint for the creator: text = plain words kept on the sheet.")
	var arr := _arr("lists")
	for i in arr.size():
		if not arr[i] is Dictionary:
			continue
		var l: Dictionary = arr[i]
		var r := _row(_form, "list id")
		_text(r, l, "id", "", true)
		_label(r, "name")
		_text(r, l, "name")
		_label(r, "kind")
		_enum(r, l, "kind", ["abilities", "items", "statuses", "text"], "abilities")
		_btn(r, "✕", func(): arr.remove_at(i); _changed(true))
		if not l.get("entries", []) is Array:
			l["entries"] = []
		var ents: Array = l["entries"]
		for j in ents.size():
			var e: Dictionary = ents[j]
			var er := _row(_form, "  entry")
			_text(er, e, "id", "id", true)
			_text(er, e, "name", "name", true)
			_text(er, e, "desc", "desc")
			_btn(er, "↑", func():
				if j > 0:
					ents.insert(j - 1, ents.pop_at(j))
					_changed(true))
			_btn(er, "✕", func(): ents.remove_at(j); _changed(true))
			var er2 := _row(_form, "    grants")
			_label(er2, "abilities")
			_id_list(er2, e, "abilities", _content_ids("abilities"))
			_label(er2, "items")
			_items_field(er2, e, "items")
			_label(er2, "skill")
			_enum(er2, e, "skill", [""] + check_ids(), "")
			_label(er2, "status")
			_enum(er2, e, "status", [""] + _content_ids("statuses"), "")
			if _family() == "challenge":
				_label(er2, "adds")
				_adds_field(er2, e)
		_btn(_form, "  + entry", func(): ents.append({"id": "entry_%d" % (ents.size() + 1), "name": ""}); _changed(true))
	_btn(_form, "+ list", func(): arr.append({"id": "list_%d" % (arr.size() + 1), "name": "", "kind": "abilities", "entries": []}); _changed(true))


## A list entry's "adds" {move or ability id: n} (challenge family) as "strike:1, clash:1".
func _adds_field(parent: Control, e: Dictionary) -> void:
	var le := LineEdit.new()
	var ad = e.get("adds", {})
	le.text = ", ".join(ad.keys().map(func(k): return "%s:%d" % [k, int(ad[k])])) if ad is Dictionary else ""
	le.placeholder_text = "move:+n, ..."
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	le.text_changed.connect(func(t):
		var out := {}
		for part in t.split(",", false):
			var kv: PackedStringArray = str(part).strip_edges().split(":")
			if kv.size() == 2 and kv[1].strip_edges().is_valid_int():
				out[kv[0].strip_edges()] = int(kv[1])
		if out.is_empty():
			e.erase("adds")
		else:
			e["adds"] = out
		_changed())
	parent.add_child(le)


## Fields each step type shows (besides id, type, title, tab, help, required).
const STEP_DEFAULTS := {
	"name_look": {}, "class": {}, "background": {},
	"stats": {"mode": "point_buy", "points": 10, "min": 1, "max": 5},
	"skills": {"mode": "pick", "count": 2},
	"tags": {"slots": [], "max_length": 24},
	"gear": {"mode": "text", "count": 2, "placeholder": "adjective + noun"},
	"picks": {"list": "", "count": 1},
	"resources": {"resources": []},
	"text": {"fields": [{"id": "notes", "label": "Notes"}]},
}


func _steps_section() -> void:
	_heading(_form, "Character creator (steps, in order)")
	var cr := _sub(data, "creator")
	if not cr.get("steps") is Array:
		cr["steps"] = _legacy_steps()
	var steps: Array = cr["steps"]
	var pr := HBoxContainer.new()
	_form.add_child(pr)
	_hint(pr, "One tab per step; steps with the same tab share it. Begin stays off until every required step is done.")
	_btn(pr, "▶ Preview creator", preview_creator)
	for i in steps.size():
		if not steps[i] is Dictionary:
			continue
		var st: Dictionary = steps[i]
		var box := VBoxContainer.new()
		_form.add_child(box)
		var r := _row(box, "%d." % (i + 1))
		_text(r, st, "id", "id", true)
		_option(r, RulesetCustom.STEP_TYPES, str(st.get("type", "")), func(v):
			var keep := {}
			for k in ["id", "title", "tab", "help", "required"]:
				if st.has(k):
					keep[k] = st[k]
			st.clear()
			st.merge(keep)
			st["type"] = str(v)
			st.merge(STEP_DEFAULTS.get(str(v), {}).duplicate(true))
			_changed(true))
		_text(r, st, "title", "title", true)
		_text(r, st, "tab", "tab (= title)")
		_check(r, st, "required", "required")
		_btn(r, "↑", func():
			if i > 0:
				steps.insert(i - 1, steps.pop_at(i))
				_changed(true))
		_btn(r, "↓", func():
			if i < steps.size() - 1:
				steps.insert(i + 1, steps.pop_at(i))
				_changed(true))
		_btn(r, "✕", func(): steps.remove_at(i); _changed(true))
		_text(_row(box, "help"), st, "help", "shown under the title")
		_step_fields(box, st)
		box.add_child(HSeparator.new())
	_btn(_form, "+ step", func():
		steps.append({"id": "step_%d" % (steps.size() + 1), "type": "text", "title": "Notes", "help": "", "required": false,
			"fields": [{"id": "notes", "label": "Notes"}]})
		_changed(true))


## What a file without steps gets (the ruleset's defaults), as a starting point to edit.
func _legacy_steps() -> Array:
	_rs.set_system_data(sid, data)
	_rs.use_system(sid)
	var out: Array = _rs.creator_steps().duplicate(true)
	_rs.use_system("")
	return out


## The fields of one step's type, and only those.
func _step_fields(box: VBoxContainer, st: Dictionary) -> void:
	match str(st.get("type", "")):
		"name_look":
			var r := _row(box, "name max length")
			_int(r, st, "max_length", 20, 1, 60)
		"stats":
			var r := _row(box, "mode")
			_enum(r, st, "mode", RulesetCustom.STAT_MODES, "fixed", true)
			match str(st.get("mode", "fixed")):
				"array":
					_label(r, "values (one per stat, in stat order)")
					_ints(r, st, "array", "e.g. 3, 2, 1")
				"point_buy":
					_label(r, "points")
					_int(r, st, "points", 10, 0, 999)
					_label(r, "min")
					_int(r, st, "min", 1, -99, 99)
					_label(r, "max")
					_int(r, st, "max", 5, -99, 99)
					_check(r, st, "spend_all", "must spend all")
					_hint(box, "Cost table (empty = 1 point per step above min):")
					if not st.get("cost", []) is Array:
						st["cost"] = []
					_records(box, st["cost"], [{"k": "value", "t": "int"}, {"k": "cost", "t": "int"}], {"value": 0, "cost": 0})
				"roll":
					_label(r, "dice per stat")
					_text(r, st, "dice", "3d6")
					_label(r, "rerolls")
					_int(r, st, "rerolls", 0, 0, 9)
				_:
					_label(r, "(each stat's default)")
		"skills":
			var r := _row(box, "mode")
			_enum(r, st, "mode", ["pick", "ranks"], "pick", true)
			if str(st.get("mode", "pick")) == "ranks":
				_label(r, "budget")
				_int(r, st, "budget", 4, 0, 99)
				_label(r, "max per skill")
				_int(r, st, "max_rank", 2, 1, 99)
			else:
				_label(r, "pick")
				_int(r, st, "count", 2, 0, 99)
			_id_list(_row(box, "from (empty = all)"), st, "from", _ids("skills"))
		"tags":
			var r := _row(box, "max length")
			_int(r, st, "max_length", 24, 0, 200)
			if not st.get("slots", []) is Array:
				st["slots"] = []
			var slots: Array = st["slots"]
			for j in slots.size():
				var sl: Dictionary = slots[j]
				var sr := _row(box, "  slot")
				_enum(sr, sl, "tag", _ids("tags"), "")
				_text(sr, sl, "placeholder", "placeholder")
				_strs(sr, sl, "suggestions", "suggestions, comma separated")
				_check(sr, sl, "optional", "optional")
				_btn(sr, "✕", func(): slots.remove_at(j); _changed(true))
			_btn(box, "  + slot", func(): slots.append({"tag": "", "suggestions": []}); _changed(true))
		"gear":
			var r := _row(box, "mode")
			_enum(r, st, "mode", ["list", "text"], "text", true)
			_label(r, "how many")
			_int(r, st, "count", 2, 1, 20)
			if str(st.get("mode", "text")) == "list":
				_label(r, "list")
				_enum(r, st, "list", _ids("lists"), "")
			else:
				_label(r, "max length")
				_int(r, st, "max_length", 24, 0, 200)
				var r2 := _row(box, "placeholder")
				_text(r2, st, "placeholder", "adjective + noun")
				_label(r2, "label")
				_text(r2, st, "label", "Item")
				_strs(_row(box, "suggestions"), st, "suggestions", "Rusty Sword, Lucky Coin")
		"picks":
			var r := _row(box, "list")
			_enum(r, st, "list", _ids("lists"), "")
			_label(r, "how many")
			_int(r, st, "count", 1, 1, 20)
		"resources":
			var r := _row(box, "meters (empty = all)")
			_id_list(r, st, "resources", _meters())
			_label(r, "total at most (0 = no limit)")
			_int(r, st, "budget", 0, 0, 99)
		"text":
			var r := _row(box, "max length")
			_int(r, st, "max_length", 0, 0, 500)
			if not st.get("fields", []) is Array:
				st["fields"] = []
			_records(box, st["fields"], [{"k": "id"}, {"k": "label"}, {"k": "placeholder"}, {"k": "multiline", "t": "bool"}, {"k": "optional", "t": "bool"}],
				{"id": "", "label": "", "placeholder": ""})


## Run the creator scene with this system (saved first).
func preview_creator() -> void:
	save()
	var key := "editor/run/main_run_args"
	var old := str(ProjectSettings.get_setting(key, ""))
	ProjectSettings.set_setting(key, "-- --creator-preview --system %s" % sid)
	EditorInterface.play_custom_scene("res://scenes/custom_creator.tscn")
	await get_tree().create_timer(3.0).timeout
	ProjectSettings.set_setting(key, old)


# --- Packs (docs/system_format.md "Packs"; scripts/system_pack.gd) ----------------------------------------

const PACK_OPTS := [["adventures", "Adventures that use this system"], ["rooms", "Their rooms"], ["dialogue", "Their dialogue"],
	["story", "Quests and cutscenes they reference"], ["assets", "Pack-specific assets the rooms load"]]


## Save only pending edits (a save rewrites the file in tidy key order).
func _flush() -> void:
	if dirty:
		save()


func open_export() -> void:
	if sid == "":
		_status.text = "Pick a system to export."
		return
	_flush()
	var dlg := ConfirmationDialog.new()
	dlg.title = "Export pack: " + sid
	dlg.ok_button_text = "Choose folder…"
	var box := VBoxContainer.new()
	dlg.add_child(box)
	var meta: Dictionary = data.get("meta", {})
	var fields := {}
	for k in ["version", "licence", "credit", "author", "source_url"]:
		var r := _row(box, k)
		var le := LineEdit.new()
		le.text = str(meta.get(k, ""))
		le.custom_minimum_size.x = 360
		r.add_child(le)
		fields[k] = le
	var opts := {}
	for o in PACK_OPTS:
		var cb := CheckBox.new()
		cb.text = o[1]
		cb.button_pressed = true
		box.add_child(cb)
		opts[o[0]] = cb
	var adv := adventures_for(sid).filter(func(a): return str(GameData.table("adventures")[a].get("system", "")) == sid)
	_hint(box, "Adventures: " + (", ".join(adv) if not adv.is_empty() else "(none use this system)"))
	add_child(dlg)
	dlg.confirmed.connect(func():
		var m := {}
		for k in fields:
			m[k] = (fields[k] as LineEdit).text.strip_edges()
		if m["licence"] == "" or m["credit"] == "":
			_status.text = "Export refused: licence and credit are required."
			dlg.queue_free()
			return
		var o2 := {}
		for k in opts:
			o2[k] = (opts[k] as CheckBox).button_pressed
		var fd := FileDialog.new()
		fd.access = FileDialog.ACCESS_FILESYSTEM
		fd.file_mode = FileDialog.FILE_MODE_OPEN_DIR
		fd.title = "Export %s to folder" % sid
		add_child(fd)
		fd.dir_selected.connect(func(dir): _do_export(dir, o2, m); fd.queue_free())
		fd.canceled.connect(fd.queue_free)
		fd.popup_centered_ratio(0.6)
		dlg.queue_free())
	dlg.canceled.connect(dlg.queue_free)
	dlg.popup_centered()


func _do_export(dir: String, opts: Dictionary, meta: Dictionary) -> void:
	var r := SystemPack.export_pack(sid, dir, opts, meta)
	var msg := ("Exported %d file(s):\n%s\n%s" % [r["manifest"]["files"].size(), r["folder"], r["zip"]]) if r["ok"] else "Export failed: " + str(r["error"])
	if r["ok"] and not r["warnings"].is_empty():
		msg += "\n\nWarnings:\n• " + "\n• ".join(r["warnings"])
	_status.text = "Exported." if r["ok"] else "Export failed."
	_info("Export pack", msg)


func open_import() -> void:
	var fd := FileDialog.new()
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.file_mode = FileDialog.FILE_MODE_OPEN_ANY
	fd.filters = PackedStringArray(["*.zip ; Pack zip", "pack.json ; Pack folder manifest"])
	fd.title = "Import pack (a .zip, a pack folder or its pack.json)"
	add_child(fd)
	fd.file_selected.connect(func(p): _review_import(p); fd.queue_free())
	fd.dir_selected.connect(func(p): _review_import(p); fd.queue_free())
	fd.canceled.connect(fd.queue_free)
	fd.popup_centered_ratio(0.6)


## The summary: manifest, every file that would be written, conflicts and the policy for them.
func _review_import(path: String, policy := "skip", new_id := "") -> void:
	var pack := SystemPack.read_pack(path)
	var errs: Array = pack["errors"] if not pack["ok"] else SystemPack.check_pack(pack)
	if not errs.is_empty():
		_info("Import rejected", "• " + "\n• ".join(errs))
		return
	var pl := SystemPack.plan(pack, policy, new_id)
	if not pl["ok"]:
		_info("Import rejected", "• " + "\n• ".join(pl["errors"]))
		return
	var m: Dictionary = pack["manifest"]
	var dlg := ConfirmationDialog.new()
	dlg.title = "Import pack: " + str(m["id"])
	dlg.ok_button_text = "Import"
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(640, 420)
	dlg.add_child(box)
	_label(box, "%s %s by %s\nLicence: %s\nCredit: %s\nNeeds: format %s, engine %s%s" % [m["name"], m["version"], m["author"], m["licence"],
		m["credit"], m["format_min"], m["engine_min"], (", " + ", ".join(m.get("depends", []).map(func(d): return str(d.get("id", d)) if d is Dictionary else str(d)))) if not m.get("depends", []).is_empty() else ""])
	var r := _row(box, "On conflict")
	var pick := [policy]
	var idle := LineEdit.new()
	idle.placeholder_text = "%s_2" % m["id"]
	idle.text = new_id
	_option(r, SystemPack.POLICIES, policy, func(v): pick[0] = str(v))
	r.add_child(idle)
	_btn(r, "Re-check", func(): dlg.queue_free(); _review_import(path, pick[0], idle.text.strip_edges()))
	_hint(box, "%d conflict(s). skip: keep yours; overwrite: take the pack's; rename: import the system as a new id (its \"<id>_\" prefixes and references are rewritten) and give clashing items that id as a prefix. Press Re-check after changing." % pl["conflicts"])
	var list := RichTextLabel.new()
	list.bbcode_enabled = true
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.text = "\n".join(Array(SystemPack.describe(pl)).map(func(l): return ("[color=#ff9a6a]%s[/color]" % l) if l.contains("(conflict)") else l))
	box.add_child(list)
	add_child(dlg)
	dlg.confirmed.connect(func():
		var applied := SystemPack.apply(pl)
		dlg.queue_free()
		var probs := run_validator()
		refresh_files()
		_info("Import pack", "%s: %d file(s) written.\n\nValidator: %s" % [pl["id"], applied["written"].size(),
			"0 problems." if probs.is_empty() else "%d problem(s):\n• %s" % [probs.size(), "\n• ".join(probs)]]))
	dlg.canceled.connect(dlg.queue_free)
	dlg.popup_centered()


## The game's DataValidator needs the autoloads, so run a headless boot and read its "[data]" lines.
static func run_validator() -> Array:
	var out: Array = []
	OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--quit-after", "300"], out, true)
	var probs: Array = []
	for line in "\n".join(out).split("\n"):
		var i := line.find("[data] ")
		if i >= 0 and not line.contains("problem(s)"):
			probs.append(line.substr(i + 7).strip_edges())
	return probs


func _info(title: String, text: String) -> void:
	var a := AcceptDialog.new()
	a.title = title
	a.dialog_text = text
	add_child(a)
	a.confirmed.connect(a.queue_free)
	a.popup_centered()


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
	# creator steps (format 3): a list, then one step of each kind that needs fields
	add_record("lists", {"id": "knacks", "name": "Knacks", "kind": "abilities", "entries": [{"id": "lucky", "name": "Lucky", "skill": "act"}, {"id": "brave", "name": "Brave"}]})
	set_field("advancement.per_level", {"stat_points": 1, "picks": 1})
	set_field("advancement.pick_list", "knacks")
	var steps: Array = get_field("creator.steps", [])
	expect.call(steps.size() == 2 and str(steps[0].get("type", "")) == "name_look", "blank system: default steps missing")
	add_record("tags", {"id": "trait", "name": "Trait", "roll_mod": 1})
	for st in [{"id": "buy", "type": "stats", "title": "Stats", "mode": "point_buy", "points": 3, "min": 1, "max": 3,
			"cost": [{"value": 1, "cost": 0}, {"value": 2, "cost": 1}, {"value": 3, "cost": 3}], "required": true},
			{"id": "traits", "type": "tags", "title": "Traits", "slots": [{"tag": "trait", "suggestions": ["Bold", "Quiet"]}], "max_length": 12, "required": true},
			{"id": "kit", "type": "gear", "title": "Kit", "mode": "text", "count": 1, "required": false},
			{"id": "knack", "type": "picks", "title": "Knack", "list": "knacks", "count": 1, "required": true},
			{"id": "luck", "type": "resources", "title": "Luck", "resources": ["luck"], "budget": 2},
			{"id": "why", "type": "text", "title": "Drive", "fields": [{"id": "drive", "label": "Drive"}], "required": true}]:
		get_field("creator.steps").append(st)
	_changed(true)
	var left2 := problem_list.filter(func(m): return not m.contains("has no sample unit"))
	expect.call(left2.is_empty(), "steps: unexpected problems: %s" % " | ".join(left2))
	set_field("creator.steps.2.type", "dance")
	expect.call(problem_list.any(func(m): return m.contains("creator.steps[2].type")), "bad step type not flagged")
	set_field("creator.steps.2.type", "stats")
	set_field("creator.steps.2.cost", [{"value": 1, "cost": 0}])
	expect.call(problem_list.any(func(m): return m.contains("no entry for value 2")), "cost table gap not flagged")
	set_field("creator.steps.2.cost", [{"value": 1, "cost": 0}, {"value": 2, "cost": 1}, {"value": 3, "cost": 3}])
	set_field("creator.steps.5.list", "nope")
	expect.call(problem_list.any(func(m): return m.contains("'nope' is not a list")), "unknown list not flagged")
	set_field("creator.steps.5.list", "knacks")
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
	expect.call(int(back.get("format", 0)) == 3, "format not 3")
	var cc := CustomCreator.new(rs2)
	expect.call(cc.steps().size() == 8 and not cc.can_begin(), "creator model did not read the steps")
	cc.name = "Tess"
	cc.values["traits"]["trait"] = "Bold"
	cc.values["knack"] = ["lucky"]
	cc.values["why"]["drive"] = "Home"
	expect.call(cc.buy("buy", "might", 1) and cc.buy("buy", "might", 1) and not cc.buy("buy", "might", 1), "point buy budget")
	expect.call(cc.can_begin(), "creator blocked: %s" % str(cc.problems()))
	var def := cc.build_def()
	expect.call(def["rs"]["stats"]["might"] == 3 and def["rs"]["tags"]["trait"] == "Bold" and "act" in def["rs"].get("skills", []), "built def: %s" % str(def.get("rs")))
	# a format 2 file still opens (its steps are made from the old stub)
	var f2 := {"format": 2, "classes": [{"id": "x", "name": "X"}], "backgrounds": [{"id": "b", "name": "B", "skill": "act"}], "creator": {"mode": "array"}}
	rs2.set_system_data("f2_sys", f2)
	rs2.use_system("f2_sys")
	expect.call(rs2.creator_steps().map(func(x): return str(x["type"])) == ["name_look", "class", "background"], "format 2 default steps")
	# format 1 still reads
	var f1 := RulesetCustom.normalized({"classes": {"a": {"name": "A"}}, "backgrounds": [{"id": "b", "skill": "x"}]})
	expect.call(f1["classes"].has("a") and f1["backgrounds"]["b"]["skill"] == "x", "normalized")
	# content tables: flat fields round-trip into nested JSON and back
	add_content("items", {"id": id + "_blade", "name": "Blade", "slot": "weapon", "weapon_damage": "1d8", "armor": 1, "price": 3, "desc": ""})
	add_content("statuses", {"id": id + "_dazed", "name": "Dazed", "hit": -1, "desc": "x"})
	add_content("abilities", {"id": id + "_hit", "name": "Hit", "type": "attack", "weapon": true, "range": 1.6, "anim": "slash", "damage": ""})
	save()
	var it := read_json(_content_path("items"))
	expect.call(str(it.get(id + "_blade", {}).get("weapon", {}).get("damage", "")) == "1d8" and int(it[id + "_blade"].get("mods", {}).get("ac", 0)) == 1,
		"content: item weapon damage/armor not nested on save")
	expect.call(int(read_json(_content_path("statuses")).get(id + "_dazed", {}).get("mods", {}).get("hit", 0)) == -1, "content: status mods.hit not saved")
	load_content()
	expect.call(pack_content["items"].size() == 1 and str(pack_content["items"][0].get("weapon_damage", "")) == "1d8", "content: item did not reload flat")
	delete_system(id)
	expect.call(not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(DIR + id)), "temp system not deleted")
	# Copy: the whole folder, with "<old>_" prefixes renamed
	open_system("fu_classic")
	var cid := new_system("selftest_copy", true)
	expect.call(cid == "selftest_copy", "copy not made")
	if cid != "":
		var cu := read_json(DIR + cid + "/units.json")
		var cs := read_json(_path(cid))
		expect.call(cu.has("selftest_copy_hero") and str(cu["selftest_copy_hero"].get("system", "")) == cid and str(cu["selftest_copy_hero"].get("class", "")) == "selftest_copy_hero", "copy: units.json ids not renamed: %s" % str(cu.keys()))
		expect.call(cs.get("classes", []).any(func(c): return str(c.get("id", "")) == "selftest_copy_hero"), "copy: class id not renamed")
		expect.call(str(cs.get("meta", {}).get("name", "")).ends_with("(copy)"), "copy: name")
		for f in DirAccess.get_files_at(ProjectSettings.globalize_path(DIR + cid)):
			expect.call(not FileAccess.get_file_as_string(DIR + cid + "/" + f).contains("fu_classic"), "copy: fu_classic left in " + f)
		var cp := problem_list.filter(func(m): return not m.contains("has no sample unit"))
		expect.call(cp.is_empty(), "copy: problems %s" % str(cp))
		delete_system(cid)
		expect.call(not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(DIR + cid)), "copy not deleted")
	open_system("msr")   # the fate_core family's form
	expect.call(_form != null and _form.get_child_count() > 0, "msr: form not built")
	expect.call(problem_list.is_empty(), "msr: problems %s" % str(problem_list))
	open_system("brp")   # the percentile family's form
	expect.call(_form != null and _form.get_child_count() > 0, "brp: form not built")
	expect.call(problem_list.is_empty(), "brp: problems %s" % str(problem_list))
	for fam_sys in ["fitd", "ln"]:   # the fitd and lancer families' forms
		open_system(fam_sys)
		expect.call(_form != null and _form.get_child_count() > 0, fam_sys + ": form not built")
		expect.call(problem_list.is_empty(), "%s: problems %s" % [fam_sys, str(problem_list)])
	open_system("ironsworn")   # the challenge family's form (ranks, oracles, adds) builds and validates clean
	expect.call(_form != null and _form.get_child_count() > 0, "ironsworn: form not built")
	expect.call(problem_list.is_empty(), "ironsworn: problems %s" % str(problem_list))
	open_system("")
	return fails
