@tool
extends StoryBase
## Story > Events: RPG Maker-style events, data/events/<id>.json {"trigger", "if", "once", "commands"}.
## The format and every command are documented at the top of scripts/event_runner.gd. Saves as you edit.
## Hook one up: a unit's or object's "event" (Inspector), an EventTrigger marker, or the Room's "events" list.

const DIR := "res://data/events/"
const Runner := preload("res://scripts/event_runner.gd")
## Command -> [[field, kind, default]]. Kinds pick the widget (dialogue, item, room... are dropdowns).
const ARGS := {
	"dialogue": [["id", "dialogue", ""]],
	"text": [["speaker", "text", ""], ["text", "long", ""]],
	"choice": [["text", "text", "", "Prompt (optional)"]],
	"if": [["cond", "cond", ""]],
	"set_flag": [["flag", "flag", ""], ["value", "value", true]],
	"add_flag": [["flag", "flag", ""], ["amount", "int", 1]],
	"give_item": [["item", "item", ""], ["count", "int", 1]],
	"take_item": [["item", "item", ""], ["count", "int", 1]],
	"give_gold": [["amount", "int", 10]],
	"heal_party": [["amount", "text", "4d4+4"]],
	"combat": [["group", "group", ""]],
	"cutscene": [["id", "cutscene", ""]],
	"sfx": [["id", "sfx", ""]],
	"music": [["id", "music", ""]],
	"travel": [["room", "room", ""], ["spawn", "spawn", "start"], ["text", "text", ""]],
	"wait": [["seconds", "float", 1.0]],
	"fade_out": [["time", "float", 0.4]],
	"fade_in": [["time", "float", 0.4]],
	"end_adventure": [["title", "text", "The End"], ["text", "long", ""]],
	"quest_start": [["quest", "quest", ""]],
	"quest_advance": [["quest", "quest", ""], ["stage", "qstage", ""]],
	"quest_complete": [["quest", "quest", ""]],
	"quest_fail": [["quest", "quest", ""]],
}
const LABELS := {
	"dialogue": "Show dialogue", "text": "Show text", "choice": "Choice", "if": "If / else", "set_flag": "Set flag",
	"add_flag": "Add to flag", "give_item": "Give item", "take_item": "Take item", "give_gold": "Give gold",
	"heal_party": "Heal party", "combat": "Start combat", "cutscene": "Play cutscene", "sfx": "Play sound",
	"music": "Change music", "travel": "Travel", "wait": "Wait", "fade_out": "Fade out", "fade_in": "Fade in",
	"end_adventure": "End adventure", "quest_start": "Start quest", "quest_advance": "Advance quest stage",
	"quest_complete": "Complete quest", "quest_fail": "Fail quest",
}

var file_id := ""
var data: Dictionary = {}
var _list: ItemList
var _search: LineEdit
var _new_name: LineEdit
var _form: VBoxContainer
var _test_room := ""
var _test_spawn := "start"
var _opts_cache: Dictionary = {}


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
	_heading(left, "Events")
	_search = LineEdit.new()
	_search.placeholder_text = "Search..."
	_search.text_changed.connect(func(_t): _relist())
	left.add_child(_search)
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(func(i): _open(str(_list.get_item_metadata(i))))
	left.add_child(_list)
	var nr := HBoxContainer.new()
	left.add_child(nr)
	_new_name = LineEdit.new()
	_new_name.placeholder_text = "new_event"
	_new_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nr.add_child(_new_name)
	_btn(nr, "New", _new_event)
	_hint(left, "Use one: a unit's or object's \"event\" in the Inspector, an EventTrigger marker (walk into it), or the Room node's \"events\" list (on entering / when a condition holds).")
	_status = _hint(left, "")
	refresh_files()


func refresh_files() -> void:
	if _list == null:
		return
	_opts_cache.clear()
	_relist()
	if file_id != "" and FileAccess.file_exists(DIR + file_id + ".json"):
		data = read_json(DIR + file_id + ".json")
	_show()


func _relist() -> void:
	_list.clear()
	var q := _search.text.strip_edges().to_lower()
	var ids := Array(GameData.file_ids(DIR, "json"))
	ids.sort()
	for id in ids:
		if q != "" and not q in str(id).to_lower():
			continue
		var i := _list.add_item(str(id))
		_list.set_item_metadata(i, id)
		if id == file_id:
			_list.select(i)


func _open(id: String) -> void:
	if file_id != "" and _save_timer and not _save_timer.is_stopped():
		save()
	file_id = id
	data = read_json(DIR + id + ".json")
	_test_room = ""
	_show()


func save() -> void:
	_save_timer.stop()
	if file_id == "":
		return
	DirAccess.make_dir_recursive_absolute(DIR)
	write_json(DIR + file_id + ".json", data)
	if _status:
		_status.text = "Saved %s.json" % file_id


func _changed() -> void:
	_changed_soon()


func _new_event() -> void:
	var id := AssetImporter.slug(_new_name.text if _new_name.text != "" else "new_event")
	if not FileAccess.file_exists(DIR + id + ".json"):
		file_id = id
		data = {"trigger": "interact", "commands": []}
		save()
	_new_name.text = ""
	file_id = id
	data = read_json(DIR + id + ".json")
	_relist()
	_show()


# --- Form ------------------------------------------------------------------------------------

func _show() -> void:
	for c in _form.get_children():
		c.queue_free()
	if file_id == "":
		_empty_state(_form, "Pick an event on the left, or make one.")
		return
	_heading(_form, "Event: " + file_id)
	var r := HBoxContainer.new()
	_form.add_child(r)
	_label(r, "Runs")
	_option(r, ["interact", "enter", "condition"], str(data.get("trigger", "interact")), func(v):
		data["trigger"] = str(v)
		_changed(), ["when clicked (unit / object)", "on entering (room list / EventTrigger)", "when its condition holds (room list)"])
	var once := CheckBox.new()
	once.text = "Only once"
	once.button_pressed = bool(data.get("once", str(data.get("trigger", "")) == "condition"))
	once.toggled.connect(func(on): data["once"] = on; _changed())
	r.add_child(once)
	var r2 := HBoxContainer.new()
	_form.add_child(r2)
	_label(r2, "Only if")
	_suggest_field(r2, str(data.get("if", "")), _opts("flag"), "condition (blank = always)", func(t):
		if t == "":
			data.erase("if")
		else:
			data["if"] = t
		_changed(), true)
	_test_row()
	_heading(_form, "Commands")
	if not data.get("commands") is Array:
		data["commands"] = []
	_render_list(data["commands"], 0, -1)
	_heading(_form, "")
	_btn(_form, "Delete this event", func():
		DirAccess.remove_absolute(DIR + file_id + ".json")
		file_id = ""
		data = {}
		_relist()
		_show())


## Playtest settings: the room (and spawn) "▶ Run from here" starts in.
func _test_row() -> void:
	if _test_room == "":
		_test_room = _room_using(file_id)
	var h := HBoxContainer.new()
	_form.add_child(h)
	_label(h, "Test in room")
	var rooms := _opts("room")
	_option(h, [""] + rooms, _test_room, func(v):
		_test_room = str(v)
		_test_spawn = "start"
		_show(), ["(adventure start)"] + rooms)
	if _test_room != "":
		var sp := Array(GameData.room_spawns(_test_room))
		_option(h, sp, _test_spawn, func(v): _test_spawn = str(v))
	_btn(h, "▶ Run event", func(): playtest(0))


## The first room scene that mentions this event (Room events list, a marker or a unit), else "".
func _room_using(id: String) -> String:
	if id == "":
		return ""
	for rid in GameData.file_ids("res://rooms", "tscn"):
		if ('"%s"' % id) in FileAccess.get_file_as_string("res://rooms/%s.tscn" % rid):
			return str(rid)
	return ""


func _render_list(cmds: Array, depth: int, top: int) -> void:
	for i in cmds.size():
		if cmds[i] is Dictionary:
			_render_cmd(cmds, i, depth, top if top >= 0 else i)
	var add := MenuButton.new()
	add.text = "+ Add command ▾"
	add.flat = false
	for k in Runner.COMMANDS:
		add.get_popup().add_item(str(LABELS.get(k, k)))
		add.get_popup().set_item_metadata(add.get_popup().item_count - 1, k)
	add.get_popup().index_pressed.connect(func(idx):
		cmds.append(_new_cmd(str(add.get_popup().get_item_metadata(idx))))
		_changed()
		_show())
	_form.add_child(_indented(add, depth))


static func _new_cmd(kind: String) -> Dictionary:
	var c := {"cmd": kind}
	for a in ARGS.get(kind, []):
		c[a[0]] = a[2]
	if kind == "choice":
		c["options"] = [{"text": "Yes", "commands": []}, {"text": "No", "commands": []}]
	elif kind == "if":
		c["then"] = []
		c["else"] = []
	return c


func _indented(ctrl: Control, depth: int) -> HBoxContainer:
	var h := HBoxContainer.new()
	var pad := Control.new()
	pad.custom_minimum_size.x = 24 * depth
	h.add_child(pad)
	h.add_child(ctrl)
	return h


func _render_cmd(cmds: Array, i: int, depth: int, top: int) -> void:
	var c: Dictionary = cmds[i]
	var kind := str(c.get("cmd", ""))
	var row := HBoxContainer.new()
	var pad := Control.new()
	pad.custom_minimum_size.x = 24 * depth
	row.add_child(pad)
	_form.add_child(row)
	var name_l := _label(row, str(LABELS.get(kind, kind)))
	name_l.custom_minimum_size.x = 110
	name_l.add_theme_color_override("font_color", Color("#9ad0ff"))
	for a in ARGS.get(kind, []):
		_arg_widget(row, c, a)
	var up := _btn(row, "↑", func(): _move(cmds, i, -1))
	up.disabled = i == 0
	var dn := _btn(row, "↓", func(): _move(cmds, i, 1))
	dn.disabled = i == cmds.size() - 1
	_btn(row, "✕", func():
		cmds.remove_at(i)
		_changed()
		_show())
	var run := _btn(row, "▶", func(): playtest(top))
	run.tooltip_text = "Run from here: playtest from this command (its top-level step) in the test room"
	match kind:
		"choice":
			var opts: Array = c.get("options", [])
			for oi in opts.size():
				var o: Dictionary = opts[oi]
				var orow := HBoxContainer.new()
				var op := Control.new()
				op.custom_minimum_size.x = 24 * (depth + 1)
				orow.add_child(op)
				_form.add_child(orow)
				_label(orow, "Option")
				var te := LineEdit.new()
				te.text = str(o.get("text", ""))
				te.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				te.text_changed.connect(func(t): o["text"] = t; _changed())
				orow.add_child(te)
				_label(orow, "if")
				_suggest_field(orow, str(o.get("if", "")), _opts("flag"), "always", func(t):
					if t == "":
						o.erase("if")
					else:
						o["if"] = t
					_changed(), true)
				_btn(orow, "✕", func():
					opts.remove_at(oi)
					_changed()
					_show())
				if not o.get("commands") is Array:
					o["commands"] = []
				_render_list(o["commands"], depth + 2, top)
			var addo := Button.new()
			addo.text = "+ Option"
			addo.pressed.connect(func():
				opts.append({"text": "", "commands": []})
				c["options"] = opts
				_changed()
				_show())
			_form.add_child(_indented(addo, depth + 1))
		"if":
			for branch in ["then", "else"]:
				var l := Label.new()
				l.text = "Then:" if branch == "then" else "Else:"
				_form.add_child(_indented(l, depth + 1))
				if not c.get(branch) is Array:
					c[branch] = []
				_render_list(c[branch], depth + 2, top)


func _move(cmds: Array, i: int, d: int) -> void:
	var j := i + d
	if j < 0 or j >= cmds.size():
		return
	var t = cmds[i]
	cmds[i] = cmds[j]
	cmds[j] = t
	_changed()
	_show()


func _arg_widget(row: HBoxContainer, c: Dictionary, a: Array) -> void:
	var key: String = a[0]
	var kind: String = a[1]
	if a.size() > 3:  # optional visible label for fields whose key alone is unclear
		var lab := Label.new()
		lab.text = str(a[3])
		row.add_child(lab)
	match kind:
		"text", "long":
			var e := LineEdit.new()
			e.placeholder_text = key
			e.text = str(c.get(key, a[2]))
			e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			if kind == "text":
				e.custom_minimum_size.x = 90
			e.text_changed.connect(func(t): c[key] = t; _changed())
			row.add_child(e)
		"int", "float":
			var s := _spin(row, float(c.get(key, a[2])), -99999 if kind == "int" else 0.0, 99999, 1.0 if kind == "int" else 0.1, func(v):
				c[key] = int(v) if kind == "int" else v
				_changed())
			s.tooltip_text = key
		"value":
			var e := LineEdit.new()
			e.text = JSON.stringify(c.get(key, true))
			e.tooltip_text = "true, false, a number or \"text\""
			e.custom_minimum_size.x = 70
			e.text_changed.connect(func(t):
				var v = JSON.parse_string(t)
				c[key] = v if v != null else t
				_changed())
			row.add_child(e)
		"cond", "flag":
			_suggest_field(row, str(c.get(key, "")), _opts("flag"), key, func(t): c[key] = t; _changed(), kind == "cond")
		"qstage":
			var stg: Array = [""]
			for st in read_json("res://data/quests/%s.json" % str(c.get("quest", ""))).get("stages", []):
				stg.append(str(st.get("id", "")))
			var qb := _option(row, stg, str(c.get(key, "")), func(v): c[key] = str(v); _changed(), ["(next stage)"] + stg.slice(1))
			qb.tooltip_text = "Empty: finish the current stage (its on_complete runs). A stage id: jump there."
		"spawn":
			var sp := Array(GameData.room_spawns(str(c.get("room", ""))))
			_option(row, sp, str(c.get(key, "start")), func(v): c[key] = str(v); _changed())
		_:
			var ids := _opts(kind)
			var ob := _option(row, [""] + ids, str(c.get(key, "")), func(v):
				c[key] = str(v)
				_changed()
				if kind == "room":
					c["spawn"] = "start"
					_show()
				if kind == "quest" and c.has("stage"):
					c["stage"] = ""
					_show(), ["(pick %s)" % kind] + ids)
			ob.tooltip_text = key
			if kind == "sfx" or kind == "music":
				_btn(row, "▶", func(): _preview(kind, str(c.get(key, ""))))


## Choices for a picker kind (cached per refresh).
func _opts(kind: String) -> Array:
	if _opts_cache.has(kind):
		return _opts_cache[kind]
	var out: Array = []
	match kind:
		"dialogue":
			out = Array(GameData.file_ids("res://data/dialogue", "json"))
		"cutscene":
			out = Array(GameData.file_ids("res://data/cutscenes", "json"))
		"room":
			out = Array(GameData.file_ids("res://rooms", "tscn"))
			out.append("@world_map")
		"item":
			out = GameData.content("items").keys().filter(func(k): return not str(k).begins_with("_"))
			out.append("gold")
		"group":
			out = Array(GameData.room_groups())
		"sfx":
			out = GameData.table("audio").get("sfx", {}).keys()
		"music":
			out = GameData.table("audio").get("music", {}).keys()
		"flag":
			out = known_flags()
		"quest":
			out = Array(GameData.file_ids("res://data/quests", "json"))
	out.sort()
	_opts_cache[kind] = out
	return out


var _player: AudioStreamPlayer


func _preview(kind: String, id: String) -> void:
	if _player == null:
		_player = AudioStreamPlayer.new()
		add_child(_player)
	_player.stop()
	var path := str(GameData.table("audio").get(kind, {}).get(id, {}).get("file", ""))
	if path != "" and ResourceLoader.exists(path):
		_player.stream = load(path)
		_player.play()


## Runs the game straight into the test room (or the adventure start) and runs this event from top-level
## command `from`, in each adventure that lists the room (a picker when several; PlaytestLaunch).
func playtest(from: int) -> void:
	if file_id == "":
		return
	save()
	var action := "--event %s --event-from %d" % [file_id, from]
	if _test_room == "":   # no test room picked: where rooms / adventures reference the event
		PlaytestLaunch.launch(self, file_id, action)
		return
	var cs: Array = []
	for a in GameData.adventures_with_room(_test_room):
		cs.append({"adventure": a, "room": _test_room, "spawn": _test_spawn})
	if cs.is_empty():
		cs.append({"adventure": "", "room": _test_room, "spawn": _test_spawn})
	PlaytestLaunch.launch_candidates(self, cs, action)


## --psx-system-selftest: make an event with every command (branches nested), render it, save, read back,
## move and delete a command, then remove the file. Returns failure messages.
func selftest() -> Array:
	var fails: Array = []
	_new_name.text = "selftest_event"
	_new_event()
	for k in Runner.COMMANDS:
		data["commands"].append(_new_cmd(str(k)))
	data["commands"][2]["options"][0]["commands"].append(_new_cmd("give_gold"))
	data["commands"][3]["else"].append(_new_cmd("wait"))
	_show()
	await get_tree().process_frame
	if _form.get_child_count() < Runner.COMMANDS.size():
		fails.append("events: form has %d rows" % _form.get_child_count())
	_move(data["commands"], 0, 1)
	save()
	var back := read_json(DIR + "selftest_event.json")
	var cmds: Array = back.get("commands", [])
	if cmds.size() != Runner.COMMANDS.size() or str(cmds[0].get("cmd", "")) != "text" or str(cmds[2]["options"][0]["commands"][0].get("cmd", "")) != "give_gold":
		fails.append("events: round trip %s" % str(cmds.map(func(c): return c.get("cmd", ""))))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(DIR + "selftest_event.json"))
	file_id = ""
	_relist()
	return fails
