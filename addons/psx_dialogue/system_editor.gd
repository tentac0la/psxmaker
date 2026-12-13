@tool
class_name PsxSystemEditor
extends StoryBase
const _Meta := preload("res://addons/psx_dialogue/system_sections/meta.gd")
const _Resolution := preload("res://addons/psx_dialogue/system_sections/resolution.gd")
const _Tester := preload("res://addons/psx_dialogue/system_sections/tester.gd")
const _Harm := preload("res://addons/psx_dialogue/system_sections/harm.gd")
const _Combat := preload("res://addons/psx_dialogue/system_sections/combat.gd")
const _Content := preload("res://addons/psx_dialogue/system_sections/content.gd")
const _Classes := preload("res://addons/psx_dialogue/system_sections/classes.gd")
const _Creator := preload("res://addons/psx_dialogue/system_sections/creator.gd")
const _Packs := preload("res://addons/psx_dialogue/system_sections/packs.gd")
## Story > Systems: edit a data-driven rule system, data/systems/<id>/system.json (docs/system_format.md,
## played by the `custom` ruleset). One form per section of the format, a table of result bands with
## live odds, a dice tester, and the same Problems the game's validator reports.
## Editor-only: reads files with GameData (no autoloads); the ruleset object is a private RulesetCustom.

const DIR := "res://data/systems/"
const RESULTS := ["critical", "success", "partial", "fail", "fumble"]
const SLOTS := ["weapon", "ranged", "shield", "armor", "accessory"]
## Saved key order: the top level, then any record's known fields in this order, then the rest A-Z.
const TOP_ORDER := ["_doc", "format", "meta", "stats", "skills", "tags", "resolution", "opposed", "learning", "challenge", "oracles", "percentile", "fate_core", "fitd", "lancer", "modules", "band_on", "bands", "difficulty",
	"resources", "harm", "combat", "gm_moves", "trackers", "tracker_flag_prefix", "advancement", "classes", "backgrounds", "lists", "pick_effects", "creator", "text", "ui", "renames", "help"]
const FIELD_ORDER := ["_doc", "id", "name", "label", "result", "values", "min", "max", "max_dc", "mod", "default", "start",
	"role", "refresh", "who", "hud", "spend", "on", "effect", "cost", "amount", "stat", "roll_mod", "auto", "text", "desc",
	"version", "author", "licence", "credit", "source_url", "family", "die", "dice", "direction", "max_steps", "success_on",
	"min_dice", "advantage", "base_target", "modifiers", "trained", "rank", "gear_field", "statuses", "mode", "ladder",
	"hint", "opposed", "hp", "base_hp", "skill", "skills", "equipment", "preset", "levels", "abilities", "picks",
	"type", "title", "tab", "help", "required", "kind", "entries", "options", "items", "status", "when", "spent", "if", "do", "n", "resource", "rounds", "to", "flag", "value", "effects", "upgrades", "purchase", "new", "upgrade"]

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


## Ids of one content kind for dropdowns: this system's (including rows added but not saved yet) and the shared
## 5e ones, never another system's ("<other>_..." ids). This system's come first.
func _content_ids(t: String, filt := Callable()) -> Array:
	var d: Dictionary = (_content.get(t, {}) as Dictionary).duplicate()
	for rec in pack_content.get(t, []):
		if rec is Dictionary and str(rec.get("id", "")).strip_edges() != "":
			d[str(rec["id"])] = rec
	var others: Array = Array(RulesetCustom.system_ids()).filter(func(x): return x != sid).map(func(x): return str(x) + "_")
	var own: Array = []
	var shared: Array = []
	for k in d.keys():
		var ks := str(k)
		if ks.begins_with("_") or (filt.is_valid() and not filt.call(d[k])):
			continue
		if sid != "" and ks.begins_with(sid + "_"):
			own.append(ks)
		elif not others.any(func(pre): return ks.begins_with(pre)):
			shared.append(ks)
	own.sort()
	shared.sort()
	return own + shared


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
					var le := _text(cell, rec, k, str(c.get("ph", "")), k in ["id", "name"])
					if k == "id":   # a new id shows up in this form's dropdowns once typed
						le.text_submitted.connect(func(_t): _changed(true))
						le.focus_exited.connect(func(): _changed(true))
		var tools := HBoxContainer.new()
		g.add_child(tools)
		_btn(tools, "↑", func():
			if i > 0:
				arr.insert(i - 1, arr.pop_at(i))
				_changed(true))
		_btn(tools, "✕", func(): arr.remove_at(i); _changed(true))
	_btn(parent, "+ add", func(): arr.append(template.duplicate(true)); _changed(true))


func _meta_section() -> void:
	_Meta._meta_section(self)


func _checks_section() -> void:
	_Meta._checks_section(self)


func _resolution_section() -> void:
	_Resolution._resolution_section(self)


## family opposed_pool: the "opposed" numbers and the "learning" rules (docs/system_format.md).
func _opposed_section(r: Dictionary) -> void:
	_Resolution._opposed_section(self, r)


func _family() -> String:
	var r = data.get("resolution", {})
	return str(r.get("family", "pool_keep")) if r is Dictionary else "pool_keep"


## family lancer: the "lancer" section (docs/system_format.md, "Lancer"). The main numbers are a form; frames, NPC
## classes and the structure/stress tables are nested objects, listed here and edited in system.json.
func _lancer_section() -> void:
	_Resolution._lancer_section(self)


## family fitd: the "fitd" section (docs/system_format.md, "Forged in the Dark"). Its four tables are nested objects
## (rules numbers, playbooks with specials, crews, clocks); the form edits the main numbers and the clocks and shows
## the rest as JSON (edit those in system.json).
func _fitd_section() -> void:
	_Resolution._fitd_section(self)


## family fate_core: the "fate_core" section (docs/system_format.md, "Fate Core"). The approaches are the stats.
func _fate_core_section() -> void:
	_Resolution._fate_core_section(self)


## family percentile: the "percentile" section (docs/system_format.md, "Percentile skills").
func _percentile_section() -> void:
	_Resolution._percentile_section(self)


## family challenge: the "challenge" section and the oracles (docs/system_format.md, "Action and challenge dice").
func _challenge_section() -> void:
	_Resolution._challenge_section(self)


## resolution.stat_table as "3:-3, 5:-2, 8:-1, ..." (ascending max score : modifier).
func _stat_table(parent: Control, r: Dictionary) -> void:
	_Resolution._stat_table(self, parent, r)


func _bands_section() -> void:
	_Resolution._bands_section(self)


func _sync() -> void:
	_rs.use_system(sid)
	_rs.set_system_data(sid, data)


## Exact distribution of the band value for pool_keep on values; else Monte Carlo through the ruleset.
func value_dist(mod: int, target := 0, keep_adv := 0, n := 3000) -> Dictionary:
	return _Resolution.value_dist(self, mod, target, keep_adv, n)


## Index of the first band that matches v (-1 = none: the ruleset counts it as a fail).
func band_index(v: int) -> int:
	return _Resolution.band_index(self, v)


func band_odds(mod: int, target := 0, keep_adv := 0) -> Array:
	return _Resolution.band_odds(self, mod, target, keep_adv)


func _mods() -> Array:
	return _Resolution._mods(self)


func _uses_target() -> bool:
	return _Resolution._uses_target(self)


func _refresh_odds() -> void:
	_Resolution._refresh_odds(self)


# --- Dice tester -----------------------------------------------------------------------------------

func _tester_section() -> void:
	_Tester._tester_section(self)


## The tester's roll modifier, target and keep-advantage, from its settings (same rules as unit_mod).
func tester_roll_args() -> Dictionary:
	return _Tester.tester_roll_args(self)


## Rolls n times; returns {"counts": [per band + none], "expected": [...], "last": roll}. Also fills the tester's output.
func roll_test(n: int) -> Dictionary:
	return _Tester.roll_test(self, n)


# --- The other sections ------------------------------------------------------------------------------

func _difficulty_section() -> void:
	_Harm._difficulty_section(self)


func _resources_section() -> void:
	_Harm._resources_section(self)


func _harm_section() -> void:
	_Harm._harm_section(self)


func _combat_section() -> void:
	_Combat._combat_section(self)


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
	return _Content._content_path(self, kind)


func load_content() -> void:
	_Content.load_content(self)


## Write each changed kind back as {id: record}; nested fields rebuilt, empty ones dropped.
func save_content() -> void:
	_Content.save_content(self)


func add_content(kind: String, rec: Dictionary) -> void:
	_Content.add_content(self, kind, rec)


func _statuses_section() -> void:
	_Content._statuses_section(self)


func ability_saved_outside(system_id: String, id: String, rec: Dictionary) -> void:
	_Content.ability_saved_outside(self, system_id, id, rec)


## gm_moves: what a threat ability's "gm_move" means; a hit may move a tracker. Then per-skill outcomes (PbtA moves).
func _gm_moves_section() -> void:
	_Content._gm_moves_section(self)


func _trackers_section() -> void:
	_Content._trackers_section(self)


func _advancement_section() -> void:
	_Classes._advancement_section(self)


func _classes_section() -> void:
	_Classes._classes_section(self)


func _backgrounds_section() -> void:
	_Classes._backgrounds_section(self)


func _misc_section() -> void:
	_Meta._misc_section(self)


## A list of strings as "a, b".
func _strs(parent: Control, d: Dictionary, key: String, ph := "") -> LineEdit:
	return _Classes._strs(self, parent, d, key, ph)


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
	_Classes._class_picks(self, box, c)


func _lists_section() -> void:
	_Classes._lists_section(self)


## A list entry's "adds" {move or ability id: n} (challenge family) as "strike:1, clash:1".
func _adds_field(parent: Control, e: Dictionary) -> void:
	_Classes._adds_field(self, parent, e)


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
	_Creator._steps_section(self)


## What a file without steps gets (the ruleset's defaults), as a starting point to edit.
func _legacy_steps() -> Array:
	return _Creator._legacy_steps(self)


## The fields of one step's type, and only those.
func _step_fields(box: VBoxContainer, st: Dictionary) -> void:
	_Creator._step_fields(self, box, st)


## Run the creator scene with this system (saved first).
func preview_creator() -> void:
	await _Creator.preview_creator(self)


# --- Packs (docs/system_format.md "Packs"; scripts/system_pack.gd) ----------------------------------------

const PACK_OPTS := [["adventures", "Adventures that use this system"], ["rooms", "Their rooms"], ["dialogue", "Their dialogue"],
	["story", "Quests and cutscenes they reference"], ["assets", "Pack-specific assets the rooms load"]]


## Save only pending edits (a save rewrites the file in tidy key order).
func _flush() -> void:
	_Packs._flush(self)


func open_export() -> void:
	_Packs.open_export(self)


func _do_export(dir: String, opts: Dictionary, meta: Dictionary) -> void:
	_Packs._do_export(self, dir, opts, meta)


func open_import() -> void:
	_Packs.open_import(self)


## The summary: manifest, every file that would be written, conflicts and the policy for them.
func _review_import(path: String, policy := "skip", new_id := "") -> void:
	_Packs._review_import(self, path, policy, new_id)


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
	_Packs._info(self, title, text)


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
	set_field("classes.0.levels.2", {"features": [{"id": "grit", "name": "Grit", "desc": "test", "skill": "act",
		"effects": [{"when": "check", "skill": "act", "do": "bonus", "n": 1}]}]}, true)
	expect.call(not problem_list.any(func(m): return m.contains("grit")), "class feature effects flagged")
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
