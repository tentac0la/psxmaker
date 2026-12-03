@tool
class_name CutsceneEditorStatic
extends StoryBase
## Story > Cutscenes: build data/cutscenes/<id>.json as a list of steps (camera, walk, lines...).
## Same format as scripts/cutscene_player.gd plays. Saves as you edit.

const DIR := "res://data/cutscenes/"
const STEP_TYPES := [
	["line", "Line of dialogue"], ["say", "Play a conversation"], ["camera", "Camera"], ["move", "Walk"],
	["face", "Turn to face"], ["anim", "Animation"], ["wait", "Pause"], ["fade", "Fade"], ["cinematic", "Cinematic bars (hide HUD)"],
	["set", "Set flags"], ["sfx", "Sound"], ["music", "Music"]]
const ANIMS := ["idle", "walk", "slash", "spellcast", "shoot", "hurt"]

var file_id := ""
var data: Dictionary = {}
var sel := -1

var _files: ItemList
var _new_name: LineEdit
var _steps: ItemList
var _form: VBoxContainer
var _top: VBoxContainer


func _ready() -> void:
	split_offset = 210
	_make_saver(save)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 200
	add_child(left)
	var rest := HSplitContainer.new()
	rest.split_offset = 300
	add_child(rest)
	var mid := VBoxContainer.new()
	mid.custom_minimum_size.x = 280
	rest.add_child(mid)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rest.add_child(scroll)
	_form = VBoxContainer.new()
	_form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_form)

	_heading(left, "Cutscenes")
	_files = ItemList.new()
	_files.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_files.item_selected.connect(func(i): open_file(_files.get_item_metadata(i)))
	left.add_child(_files)
	var nr := HBoxContainer.new()
	left.add_child(nr)
	_new_name = LineEdit.new()
	_new_name.placeholder_text = "new_cutscene"
	_new_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nr.add_child(_new_name)
	_btn(nr, "New", _new_file)
	_hint(left, "Play it from a room (PSX Room > Cutscene marker: the party walks into it) or from a conversation (When it ends: Play a cutscene).")

	_heading(mid, "Steps (played top to bottom)")
	_top = VBoxContainer.new()
	mid.add_child(_top)
	_steps = ItemList.new()
	_steps.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_steps.item_selected.connect(func(i): sel = i; _show_step())
	mid.add_child(_steps)
	var add := HBoxContainer.new()
	mid.add_child(add)
	var types := STEP_TYPES.map(func(t): return t[0])
	var labels := STEP_TYPES.map(func(t): return "+ " + t[1])
	var adder := _option(add, ["+"] + types, "+", func(t):
		if t != "+":
			_add_step(t), ["+ Add a step..."] + labels)
	adder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row := HFlowContainer.new()
	mid.add_child(row)
	_btn(row, "↑", func(): _move(-1))
	_btn(row, "↓", func(): _move(1))
	_btn(row, "Copy", _copy_step)
	_btn(row, "Delete", _delete_step)
	_btn(row, "Test in game", _test)
	_status = _hint(mid, "")
	refresh_files()


func refresh_files() -> void:
	if _files == null:
		return
	_files.clear()
	var ids: Array = Array(GameData.file_ids(DIR, "json"))
	ids.sort()
	for id in ids:
		_files.set_item_metadata(_files.add_item(id), id)


func open_file(id: String) -> void:
	if _save_timer.time_left > 0.0:
		save()
	file_id = id
	data = read_json(DIR + id + ".json")
	if not data.has("steps"):
		data["steps"] = []
	sel = 0 if not data["steps"].is_empty() else -1
	_refresh()


func _new_file() -> void:
	var id := AssetImporter.slug(_new_name.text if _new_name.text != "" else "new_cutscene")
	if not FileAccess.file_exists(DIR + id + ".json"):
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
		write_json(DIR + id + ".json", {"once_flag": "seen_" + id, "steps": [{"cinematic": true},
			{"line": {"speaker": "", "text": "[PLACEHOLDER]"}}, {"cinematic": false}]})
	_new_name.text = ""
	refresh_files()
	open_file(id)


func save() -> void:
	_save_timer.stop()
	if file_id != "":
		write_json(DIR + file_id + ".json", data)
		_status.text = "Saved."


func _changed(relist := true) -> void:
	_changed_soon()
	if relist:
		_refresh_list()


func steps() -> Array:
	return data.get("steps", [])


static func type_of(s: Dictionary) -> String:
	return step_type(s)


static func step_type(s: Dictionary) -> String:
	for t in STEP_TYPES:
		if s.has(t[0]):
			return t[0]
	return "?"


static func describe(s: Dictionary) -> String:
	var t := step_type(s)
	match t:
		"line": return "Line: %s%s" % [(str(s["line"].get("speaker", "")) + ": ") if str(s["line"].get("speaker", "")) != "" else "", str(s["line"].get("text", "")).left(40)]
		"say": return "Conversation: %s" % s["say"]
		"camera": return "Camera -> %s%s" % [s["camera"], (" zoom %s" % s["zoom"]) if s.has("zoom") else ""]
		"move": return "%s walks to %s%s" % [s["move"], s.get("to", "?"), "" if s.get("wait", true) else " (don't wait)"]
		"face": return "%s faces %s" % [s["face"], s.get("to", "?")]
		"anim": return "%s plays %s" % [s["anim"], s.get("name", "?")]
		"wait": return "Pause %ss" % s["wait"]
		"fade": return "Fade %s" % s["fade"]
		"cinematic": return "Cinematic %s" % ("on (HUD hidden)" if s["cinematic"] else "off")
		"set": return "Set " + ", ".join(s["set"].keys())
		"sfx": return "Sound: %s" % s["sfx"]
		"music": return "Music: %s" % s["music"]
	return JSON.stringify(s)


func _refresh() -> void:
	for c in _top.get_children():
		c.queue_free()
	if file_id != "":
		var r := HBoxContainer.new()
		_top.add_child(r)
		_label(r, "Plays once (flag)")
		_suggest_field(r, str(data.get("once_flag", "")), known_flags(), "blank = every time", func(t): _top_put("once_flag", t))
		var r2 := HBoxContainer.new()
		_top.add_child(r2)
		_label(r2, "Only if")
		_suggest_field(r2, str(data.get("when", "")), known_flags(), "condition (optional)", func(t): _top_put("when", t), true)
	_refresh_list()
	_show_step()


func _top_put(key: String, v: String) -> void:
	if v == "":
		data.erase(key)
	else:
		data[key] = v
	_changed(false)


func _refresh_list() -> void:
	_steps.clear()
	for i in steps().size():
		_steps.add_item("%d. %s" % [i + 1, describe(steps()[i])])
	if sel >= 0 and sel < _steps.item_count:
		_steps.select(sel)


func _add_step(t: String) -> void:
	var s := {}
	match t:
		"line": s = {"line": {"speaker": "", "text": "[PLACEHOLDER]"}}
		"say": s = {"say": ""}
		"camera": s = {"camera": "leader", "time": 0.6}
		"move": s = {"move": "leader", "to": "leader", "wait": true}
		"face": s = {"face": "leader", "to": "leader"}
		"anim": s = {"anim": "leader", "name": "slash"}
		"wait": s = {"wait": 0.5}
		"fade": s = {"fade": "out", "time": 0.4}
		"cinematic": s = {"cinematic": true}
		"set": s = {"set": {"new_flag": true}}
		"sfx": s = {"sfx": "blip"}
		"music": s = {"music": "explore"}
	if s.is_empty():
		return
	sel = sel + 1 if sel >= 0 else steps().size()
	steps().insert(min(sel, steps().size()), s)
	_changed()
	_show_step()


func _move(d: int) -> void:
	if sel < 0 or sel + d < 0 or sel + d >= steps().size():
		return
	var s = steps().pop_at(sel)
	sel += d
	steps().insert(sel, s)
	_changed()


func _copy_step() -> void:
	if sel >= 0:
		steps().insert(sel + 1, steps()[sel].duplicate(true))
		sel += 1
		_changed()
		_show_step()


func _delete_step() -> void:
	if sel >= 0:
		steps().remove_at(sel)
		sel = min(sel, steps().size() - 1)
		_changed()
		_show_step()


func _show_step() -> void:
	for c in _form.get_children():
		c.queue_free()
	if sel < 0 or sel >= steps().size():
		_hint(_form, "Pick a cutscene, then a step, or add one." if file_id != "" else "Pick a cutscene on the left.")
		return
	var s: Dictionary = steps()[sel]
	var t := step_type(s)
	_heading(_form, describe(s).split(":")[0] if t != "line" else "Line of dialogue")
	var who_list := room_characters()
	match t:
		"line":
			var ln: Dictionary = s["line"]
			var r := HBoxContainer.new()
			_form.add_child(r)
			_label(r, "Speaker")
			_suggest_field(r, str(ln.get("speaker", "")), [], "blank = narration", func(v): _sub(ln, "speaker", v))
			_label(r, "Portrait")
			var specs: Array = []
			for id in Portraits.known_ids():
				specs.append(id)
				for e in Portraits.expressions(id):
					specs.append("%s:%s" % [id, e])
			_suggest_field(r, str(ln.get("portrait", "")), specs, "blank = by speaker", func(v): _sub(ln, "portrait", v))
			var tx := TextEdit.new()
			tx.text = str(ln.get("text", ""))
			tx.custom_minimum_size.y = 90
			tx.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
			tx.text_changed.connect(func(): _sub(ln, "text", tx.text))
			_form.add_child(tx)
		"say":
			_option(_form, [""] + Array(GameData.file_ids("res://data/dialogue/", "json")), str(s["say"]), func(v): s["say"] = v; _changed(),
				["(choose a conversation)"] + Array(GameData.file_ids("res://data/dialogue/", "json")))
			_hint(_form, "Plays the whole conversation (choices, checks, its end event) before the next step.")
		"camera":
			var r := HBoxContainer.new()
			_form.add_child(r)
			_label(r, "Look at")
			_suggest_field(r, str(s["camera"]) if not s["camera"] is Array else "", who_list, "a character, or x,y,z", func(v): s["camera"] = _who_or_point(v, 3); _changed())
			var r2 := HBoxContainer.new()
			_form.add_child(r2)
			_label(r2, "Zoom (blank = keep)")
			var z := _spin(r2, float(s.get("zoom", 0)), 0, 40, 0.5, func(v): _num(s, "zoom", v, 0.0))
			z.tooltip_text = "Smaller = closer. 8 is a close-up, 14 the normal view."
			_label(r2, "Turn")
			_option(r2, [0, 1, -1, 2], str(s.get("rotate", 0)), func(v): _num(s, "rotate", int(v), 0),
				["no turn", "90° right", "90° left", "180°"])
			_label(r2, "Seconds")
			_spin(r2, float(s.get("time", 0.6)), 0, 10, 0.1, func(v): s["time"] = v; _changed())
		"move", "face":
			var r := HBoxContainer.new()
			_form.add_child(r)
			_label(r, "Who")
			_suggest_field(r, str(s[t]), who_list, "leader", func(v): s[t] = v; _changed())
			_label(r, "towards" if t == "face" else "to")
			var to = s.get("to", "")
			_suggest_field(r, str(to) if not to is Array else "%s, %s" % [to[0], to[1]], who_list, "a character, or x,z", func(v): s["to"] = _who_or_point(v, 2); _changed())
			if t == "move":
				var cb := CheckBox.new()
				cb.text = "Wait until they arrive"
				cb.button_pressed = bool(s.get("wait", true))
				cb.toggled.connect(func(on): s["wait"] = on; _changed())
				_form.add_child(cb)
		"anim":
			var r := HBoxContainer.new()
			_form.add_child(r)
			_label(r, "Who")
			_suggest_field(r, str(s["anim"]), who_list, "leader", func(v): s["anim"] = v; _changed())
			_option(r, ANIMS, str(s.get("name", "slash")), func(v): s["name"] = v; _changed())
		"wait":
			_spin(_form, float(s["wait"]), 0, 30, 0.1, func(v): s["wait"] = v; _changed())
		"fade":
			var r := HBoxContainer.new()
			_form.add_child(r)
			_option(r, ["out", "in"], str(s["fade"]), func(v): s["fade"] = v; _changed(), ["to black", "back in"])
			_label(r, "Seconds")
			_spin(r, float(s.get("time", 0.4)), 0, 5, 0.1, func(v): s["time"] = v; _changed())
		"cinematic":
			var cb := CheckBox.new()
			cb.text = "On (hide the HUD); turn it off again at the end"
			cb.button_pressed = bool(s["cinematic"])
			cb.toggled.connect(func(on): s["cinematic"] = on; _changed())
			_form.add_child(cb)
		"set":
			var flags: Dictionary = s["set"]
			for f in flags.keys():
				var r := HBoxContainer.new()
				_form.add_child(r)
				var nf := _suggest_field(r, str(f), known_flags(), "flag", func(_v): pass)
				var val := LineEdit.new()
				val.text = JSON.stringify(flags[f])
				val.custom_minimum_size.x = 70
				r.add_child(val)
				var commit := func(_x = null):
					var parsed = JSON.parse_string(val.text)
					flags.erase(f)
					if nf.text.strip_edges() != "":
						flags[nf.text.strip_edges()] = parsed if parsed != null else val.text
					_changed()
				nf.focus_exited.connect(commit)
				nf.text_submitted.connect(commit)
				val.focus_exited.connect(commit)
				val.text_submitted.connect(commit)
				_btn(r, "✕", func(): flags.erase(f); _changed(); _show_step())
			_btn(_form, "+ flag", func(): flags["new_flag_%d" % flags.size()] = true; _changed(); _show_step())
			_hint(_form, "Quest stages are flags too: quest_toll = 2 moves The Toll Road to stage 2.")
		"sfx", "music":
			var table: Dictionary = GameData.table("audio").get(t, {})
			_option(_form, table.keys(), str(s[t]), func(v): s[t] = v; _changed())


## Store a number; the "empty" value removes the key.
func _num(d: Dictionary, key: String, v, empty) -> void:
	if v == empty:
		d.erase(key)
	else:
		d[key] = v
	_changed()


func _sub(d: Dictionary, key: String, v: String) -> void:
	if v == "":
		d.erase(key)
	else:
		d[key] = v
	_changed()


## "Guard" -> "Guard"; "3, 0, 4" -> [3, 0, 4] (n numbers).
static func _who_or_point(v: String, n: int):
	var parts := v.split(",")
	if parts.size() == n and Array(parts).all(func(p): return p.strip_edges().is_valid_float()):
		return Array(parts).map(func(p): return float(p))
	return v.strip_edges()


func _test() -> void:
	if file_id == "":
		return
	save()
	var key := "editor/run/main_run_args"
	var old := str(ProjectSettings.get_setting(key, ""))
	ProjectSettings.set_setting(key, "-- --cutscene " + file_id)
	EditorInterface.play_custom_scene("res://scenes/main.tscn")
	await get_tree().create_timer(3.0).timeout
	ProjectSettings.set_setting(key, old)
