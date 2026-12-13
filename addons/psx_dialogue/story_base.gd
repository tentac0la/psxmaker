@tool
class_name StoryBase
extends HSplitContainer
## Shared bits for the Story screen's Cutscenes and Quests editors: small widgets, the lists
## of things already in use (flags, room characters, sounds) for the ▾ menus, and JSON saving.
## Editor-only: reads data files directly (no game autoloads).

var plugin: EditorPlugin
var _save_timer: Timer
var _status: Label


func _make_saver(save_fn: Callable) -> void:
	_save_timer = Timer.new()
	_save_timer.one_shot = true
	_save_timer.wait_time = 0.6
	_save_timer.timeout.connect(save_fn)
	add_child(_save_timer)


func _changed_soon() -> void:
	if _status:
		_status.text = "Saving..."
	_save_timer.start()


static func write_json(path: String, data: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(AssetImporter._intify(data), "\t", false) + "\n")
	f.close()


static func read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


# --- Widgets -----------------------------------------------------------------------------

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


## The form pane before anything is picked: the prompt centred in the empty space, not tucked in a corner.
func _empty_state(parent: Control, text: String) -> Label:
	var l := _hint(parent, text)
	l.add_theme_font_size_override("font_size", 15)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.size_flags_vertical = Control.SIZE_EXPAND_FILL
	l.custom_minimum_size.y = 240
	return l


func _hint(parent: Control, text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", 12)
	l.modulate = Color(1, 1, 1, 0.82)   # readable grey on the editor's dark grey (was 11 px at 65 %)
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


## LineEdit + a ▾ menu of known values. insert=true appends with " and " (conditions).
func _suggest_field(parent: Control, text: String, options: Array, hint: String, on_change: Callable, insert := false) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.placeholder_text = hint
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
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


func _option(parent: Control, options: Array, current: String, on_pick: Callable, labels: Array = []) -> OptionButton:
	var ob := OptionButton.new()
	for i in options.size():
		ob.add_item(str(labels[i]) if i < labels.size() else str(options[i]))
		ob.set_item_metadata(i, options[i])
		if str(options[i]) == current:
			ob.select(i)
	ob.item_selected.connect(func(i): on_pick.call(ob.get_item_metadata(i)))
	parent.add_child(ob)
	return ob


func _spin(parent: Control, value: float, lo: float, hi: float, step: float, on_change: Callable) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.value_changed.connect(on_change)
	parent.add_child(s)
	return s


# --- What's already in use ----------------------------------------------------------------

func known_flags() -> Array:
	var seen := {}
	var word := RegEx.create_from_string("[A-Za-z_][A-Za-z0-9_]*")
	var skip := ["and", "or", "not", "true", "false"]
	for id in GameData.file_ids("res://data/dialogue/", "json"):
		var d := read_json("res://data/dialogue/%s.json" % id)
		for n in d.get("nodes", {}).values():
			for p in [n] + n.get("choices", []):
				for key in ["set", "add"]:
					for f in p.get(key, {}):
						seen[f] = true
				for m in word.search_all(str(p.get("if", ""))):
					if not m.get_string() in skip:
						seen[m.get_string()] = true
	for id in GameData.file_ids("res://data/cutscenes/", "json"):
		var c := read_json("res://data/cutscenes/%s.json" % id)
		if c.has("once_flag"):
			seen[str(c["once_flag"])] = true
		for s in c.get("steps", []):
			for f in s.get("set", {}):
				seen[f] = true
	var q := GameData.table("quests")
	for qid in q:
		if q[qid] is Dictionary and q[qid].has("flag"):
			seen[str(q[qid]["flag"])] = true
	for f in GameData.table("start").get("flags", {}):
		seen[f] = true
	for qid in GameData.file_ids("res://data/quests", "json"):   # staged quests: quest_<id> (stage number / 99 / -1)
		seen["quest_" + qid] = true
	for fid in GameData.table("factions"):   # faction affinity: faction_<id>
		if not str(fid).begins_with("_"):
			seen["faction_" + str(fid)] = true
	for rid in GameData.file_ids("res://rooms", "tscn"):
		seen[rid + "_cleared"] = true
	var out := seen.keys()
	out.sort()
	return out


## Characters placed in rooms (UnitSpawn node names) plus "leader" and the party ids.
func room_characters() -> Array:
	var seen := {"leader": true, "player": true}
	for u in GameData.table("start").get("companions", []):
		seen[u] = true
	var rx := RegEx.create_from_string("\\[node name=\"([^\"]+)\"[^\\]]*\\]\\s*\\n(?:[^\\[]*\\n)*?unit_id = ")
	for f in GameData.file_ids("res://rooms/", "tscn"):
		for m in rx.search_all(FileAccess.get_file_as_string("res://rooms/%s.tscn" % f)):
			seen[m.get_string(1)] = true
	var out := seen.keys()
	out.sort()
	return out
