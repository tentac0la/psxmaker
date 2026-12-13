@tool
extends StoryBase
## Story > Adventures: edit data/adventures.json, the starting points shown on the title screen
## ("New: <name>") beside the main story (data/start.json). Each sets where you start, the party's
## level, who travels and who waits at camp, starting gold and items, starting flags, and a credit line.
## Rooms ticked as part of an adventure are played with its party when you press F6 on them.

const PATH := "res://data/adventures.json"

var data: Dictionary = {}
var sel := ""
var _list: ItemList
var _new_name: LineEdit
var _form: VBoxContainer
var _problems: RichTextLabel
var _room_filter := ""   # Its rooms: the filter typed (blank: the adventure's system prefix)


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
	_heading(left, "Adventures")
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(func(i): sel = _list.get_item_metadata(i); _room_filter = ""; _show())
	left.add_child(_list)
	var nr := HBoxContainer.new()
	left.add_child(nr)
	_new_name = LineEdit.new()
	_new_name.placeholder_text = "new_adventure"
	_new_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nr.add_child(_new_name)
	_btn(nr, "New", _new_adventure)
	_hint(left, "Each adventure gets a 'New: <name>' button on the title screen. The main story is data/start.json.")
	var up := _btn(left, "Upgrade data files", func():
		var msgs := DataFormats.upgrade_all()
		if plugin:
			EditorInterface.get_resource_filesystem().scan()
		refresh_files()
		_status.text = "Data formats: %d file(s) upgraded." % msgs.size() if not msgs.is_empty() else "Data formats: all current.")
	up.tooltip_text = "Saves every data file in the current data format (scripts/data_formats.gd). Older files\nalready load fine (they are upgraded in memory); this writes the upgrade. See CHANGELOG.md."
	var bp := _btn(left, "New blank project content", _new_blank_project)
	bp.tooltip_text = "Makes a minimal working adventure (one room, one NPC with dialogue, one fight) with placeholder\ncontent, named after the box above (default: starter). Runs tools/new_project.tscn. Existing files are kept."
	_heading(left, "Problems")
	_problems = RichTextLabel.new()
	_problems.bbcode_enabled = true
	_problems.fit_content = true
	_problems.custom_minimum_size.y = 80
	left.add_child(_problems)
	_status = _hint(left, "")
	refresh_files()


## Runs tools/new_project.tscn in a headless Godot (rooms need a scene tree), then reloads.
func _new_blank_project() -> void:
	if _save_timer and not _save_timer.is_stopped():
		save()
	var id := AssetImporter.slug(_new_name.text) if _new_name.text != "" else "starter"
	var out: Array = []
	OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "res://tools/new_project.tscn", "--", id], out, true)
	var line := "\n".join(out).split("\n")
	var msg := "New blank project content: done."
	for l in line:
		if "[new-project]" in l:
			msg = l
	if plugin:
		EditorInterface.get_resource_filesystem().scan()
	sel = id
	_new_name.text = ""
	refresh_files()
	_status.text = msg


func refresh_files() -> void:
	if _list == null:
		return
	data = read_json(PATH)
	_relist()
	_refresh_problems()
	_show()


func _relist() -> void:
	_list.clear()
	for aid in data:
		if str(aid).begins_with("_") or not data[aid] is Dictionary:
			continue
		var i := _list.add_item(str(data[aid].get("name", aid)))
		_list.set_item_metadata(i, aid)
		if aid == sel:
			_list.select(i)


func save() -> void:
	_save_timer.stop()
	write_json(PATH, data)
	_status.text = "Saved."


func _changed(relist := false) -> void:
	_changed_soon()
	_refresh_problems()
	if relist:
		_relist()


func _new_adventure() -> void:
	var id := AssetImporter.slug(_new_name.text if _new_name.text != "" else "new_adventure")
	if not data.has(id):
		var start: Dictionary = read_json("res://data/start.json")
		data[id] = {"name": id.replace("_", " ").capitalize(), "room": str(start.get("room", "room_a")), "spawn": "start",
			"level": 1, "companions": start.get("companions", []).duplicate(), "roster": [], "gold": 0,
			"inventory": {}, "flags": {}, "rooms": [], "credit": ""}
	sel = id
	_room_filter = ""
	_new_name.text = ""
	_changed(true)
	_show()


func _put(a: Dictionary, key: String, value) -> void:
	if (value is String and value == "") or (value is Array and value.is_empty()):
		a.erase(key)
	else:
		a[key] = value
	_changed(key == "name")


func _show() -> void:
	for c in _form.get_children():
		c.queue_free()
	if sel == "" or not data.has(sel):
		_hint(_form, "Pick an adventure on the left, or make one.")
		return
	var a: Dictionary = data[sel]
	var rooms: Array = Array(GameData.file_ids("res://rooms/", "tscn")).filter(func(r): return r != "camp" and not str(r).begins_with("selftest"))
	var units: Dictionary = GameData.content("units")
	var a_rs := str(a.get("ruleset", ""))
	var a_sys := str(a.get("system", "")) if a_rs == "custom" else ""
	var companions: Array = units.keys().filter(func(k): return units[k] is Dictionary and _fits(units[k], str(k), a_rs, a_sys) \
		and (units[k].has("class") or str(units[k].get("kind", "")) == "character"))

	var top := HBoxContainer.new()
	_form.add_child(top)
	_label(top, "Name on the title screen")
	var nm := LineEdit.new()
	nm.text = str(a.get("name", ""))
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nm.text_changed.connect(func(t): _put(a, "name", t))
	top.add_child(nm)
	_btn(top, "▶ Play it", _play)

	_heading(_form, "Where it starts")
	var r := HBoxContainer.new()
	_form.add_child(r)
	_label(r, "Room")
	_option(r, rooms, str(a.get("room", "")), func(v): _put(a, "room", v))
	_label(r, "at spawn")
	_suggest_field(r, str(a.get("spawn", "start")), ["start"], "start", func(t): _put(a, "spawn", t))
	var wmr := HBoxContainer.new()
	_form.add_child(wmr)
	_label(wmr, "World map")
	_option(wmr, [""] + rooms, str(a.get("world_map", "")), func(v): _put(a, "world_map", v), ["(none)"] + rooms)
	_hint(wmr, "a room built from tools/build_world_map_template; exits and events reach it with room @world_map")
	_label(r, "Party level")
	var rid := str(a.get("ruleset", ""))
	var lcap := Ruleset.create(GameData.table("rules"), rid).level_cap()   # BRP: 1 (no levels)
	_spin(r, mini(int(a.get("level", 1)), lcap), 1, maxi(lcap, 1), 1, func(v): _put(a, "level", int(v)))
	var rr := HBoxContainer.new()
	_form.add_child(rr)
	_label(rr, "Ruleset")
	var rids: Array = [""] + Array(Ruleset.ids())
	_option(rr, rids, rid, func(v): _set_ruleset(a, str(v)),
		["(rules.json)"] + Array(Ruleset.ids()).map(func(i): return Ruleset.name_for(i)))
	if rid == "custom":
		_label(rr, "System")
		var sids: Array = [""] + Array(RulesetCustom.system_ids())
		_option(rr, sids, str(a.get("system", "")), func(v): _set_system(a, str(v)), ["(pick one)"] + Array(RulesetCustom.system_ids()))

	_heading(_form, "The party")
	_hint(_form, "Travelling: up to 3 companions besides the player. At camp: recruited, waiting to be picked.")
	var grid := GridContainer.new()
	grid.columns = 4
	_form.add_child(grid)
	for c in companions:
		var cell := HBoxContainer.new()
		grid.add_child(cell)
		_label(cell, str(units[c].get("name", c)))
		var go := _option(cell, ["", "companions", "roster"], _where(a, c), func(v): _move(a, c, v), ["—", "travels", "at camp"])
		go.custom_minimum_size.x = 90

	_heading(_form, "Starting kit")
	var g := HBoxContainer.new()
	_form.add_child(g)
	_label(g, "Gold")
	_spin(g, int(a.get("gold", 0)), 0, 99999, 5, func(v): _put(a, "gold", int(v)))
	_label(g, "Items")
	var inv := LineEdit.new()
	inv.text = ", ".join(a.get("inventory", {}).keys().map(func(k): return "%s:%d" % [k, int(a["inventory"][k])]))
	inv.placeholder_text = "healing_potion:2, rope:1"
	inv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inv.text_changed.connect(func(t):
		var d := {}
		for part in t.split(",", false):
			var kv: PackedStringArray = part.strip_edges().split(":")
			if kv[0] != "":
				d[kv[0]] = int(kv[1]) if kv.size() > 1 and kv[1].is_valid_int() else 1
		_put(a, "inventory", d if not d.is_empty() else ""))
	g.add_child(inv)

	_heading(_form, "Starting flags")
	var fl := LineEdit.new()
	fl.text = ", ".join(a.get("flags", {}).keys().map(func(k):
		var v = a["flags"][k]
		return "%s=%s" % [k, str(int(v)) if (v is float and v == floorf(v)) else str(v).to_lower()]))
	fl.placeholder_text = "chapter=1, met_mayor=true"
	fl.text_changed.connect(func(t):
		var d := {}
		for part in t.split(",", false):
			var kv: PackedStringArray = part.strip_edges().split("=")
			if kv[0] == "":
				continue
			var v: String = kv[1].strip_edges() if kv.size() > 1 else "true"
			d[kv[0].strip_edges()] = true if v == "true" else (false if v == "false" else (int(v) if v.is_valid_int() else v))
		_put(a, "flags", d if not d.is_empty() else ""))
	_form.add_child(fl)

	_heading(_form, "Its rooms")
	_hint(_form, "Ticked rooms are played with this adventure's party and level when you press F6 on them.")
	var rf := HBoxContainer.new()
	_form.add_child(rf)
	_label(rf, "Show rooms matching")
	var rfe := LineEdit.new()
	rfe.text = _default_room_filter(a)
	rfe.placeholder_text = "blank = all rooms"
	rfe.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rfe.text_submitted.connect(func(t): _room_filter = t if t != "" else " "; _show())
	rf.add_child(rfe)
	var rq := rfe.text.strip_edges().to_lower()
	var rg := GridContainer.new()
	rg.columns = 4
	_form.add_child(rg)
	for room in rooms:
		if rq != "" and not rq in str(room).to_lower() and not room in a.get("rooms", []):
			continue
		var cb := CheckBox.new()
		cb.text = room
		cb.button_pressed = room in a.get("rooms", [])
		cb.toggled.connect(func(on):
			var lst: Array = a.get("rooms", []).duplicate()
			if on and room not in lst:
				lst.append(room)
			elif not on:
				lst.erase(room)
			_put(a, "rooms", lst))
		rg.add_child(cb)

	_music_section(a)
	_sound_section(a)
	_reveal_section(a)

	_heading(_form, "Description and credit")
	var ds := LineEdit.new()
	ds.text = str(a.get("desc", ""))
	ds.placeholder_text = "One line about it"
	ds.text_changed.connect(func(t): _put(a, "desc", t))
	_form.add_child(ds)
	var cr := TextEdit.new()
	cr.text = str(a.get("credit", ""))
	cr.placeholder_text = "Shown on the Credits screen: who wrote the original, its licence..."
	cr.custom_minimum_size.y = 60
	cr.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	cr.text_changed.connect(func(): _put(a, "credit", cr.text))
	_form.add_child(cr)

	_heading(_form, "")
	_btn(_form, "Delete this adventure", func():
		data.erase(sel)
		sel = ""
		_changed(true)
		_show())


## Music: explore / battle / credits tracks, per-room overrides, each with a preview button.
## Highlight: how usable things look while the reveal key is held (adventures.json "reveal").
func _reveal_section(a: Dictionary) -> void:
	_heading(_form, "Highlight (reveal key)")
	_hint(_form, "How usable things look while the player holds the reveal key (or the eye button). Unset = default.")
	var cur: Dictionary = RevealMarker.DEFAULTS.duplicate()
	if a.get("reveal", {}) is Dictionary:
		cur.merge(a.get("reveal", {}), true)
	var set_key := func(k: String, v):
		var r: Dictionary = a.get("reveal", {}).duplicate() if a.get("reveal", {}) is Dictionary else {}
		if v == RevealMarker.DEFAULTS[k]:
			r.erase(k)
		else:
			r[k] = v
		_put(a, "reveal", r if not r.is_empty() else "")
	var h := HBoxContainer.new()
	_form.add_child(h)
	_label(h, "Colour")
	var cp := ColorPickerButton.new()
	cp.color = Color.from_string(str(cur["color"]), Color.WHITE)
	cp.custom_minimum_size = Vector2(60, 24)
	cp.edit_alpha = false
	cp.color_changed.connect(func(c: Color): set_key.call("color", "#" + c.to_html(false)))
	h.add_child(cp)
	_label(h, "Opacity")
	_spin(h, float(cur["opacity"]), 0.05, 1.0, 0.05, func(v): set_key.call("opacity", snappedf(v, 0.01)))
	_label(h, "Size")
	_spin(h, float(cur["size"]), 0.2, 3.0, 0.1, func(v): set_key.call("size", snappedf(v, 0.01)))
	var h2 := HBoxContainer.new()
	_form.add_child(h2)
	for k in [["glow", "Glow under it"], ["labels", "Name above it"], ["pulse", "Pulse"]]:
		var cb := CheckBox.new()
		cb.text = k[1]
		cb.button_pressed = bool(cur[k[0]])
		var key: String = k[0]
		cb.toggled.connect(func(on): set_key.call(key, on))
		h2.add_child(cb)


func _music_section(a: Dictionary) -> void:
	_heading(_form, "Music")
	_hint(_form, "Tracks from data/audio.json \"music\". Blank = the game's default (explore / combat theme / title music).")
	var tracks: Array = GameData.table("audio").get("music", {}).keys()
	tracks.sort()
	var opts: Array = [""] + tracks
	var labels: Array = ["(default)"] + tracks
	for row in [["Explore", "music"], ["Battle", "combat_music"], ["Credits", "credits_music"]]:
		var h := HBoxContainer.new()
		_form.add_child(h)
		_label(h, row[0])
		var key: String = row[1]
		var ob := _option(h, opts, str(a.get(key, "")), func(v): _put(a, key, str(v)), labels)
		_btn(h, "▶", func(): _preview(str(ob.get_item_metadata(ob.selected))))
	var rooms: Array = a.get("rooms", [])
	if rooms.is_empty():
		return
	_hint(_form, "Per room (overrides Explore):")
	for room in rooms:
		var h := HBoxContainer.new()
		_form.add_child(h)
		_label(h, str(room))
		var rid := str(room)
		var per: Dictionary = a.get("room_music", {})
		var ob := _option(h, opts, str(per.get(rid, "")), func(v):
			var pm: Dictionary = a.get("room_music", {}).duplicate()
			if str(v) == "":
				pm.erase(rid)
			else:
				pm[rid] = str(v)
			_put(a, "room_music", pm if not pm.is_empty() else ""), labels)
		_btn(h, "▶", func(): _preview(str(ob.get_item_metadata(ob.selected))))
	_btn(_form, "■ Stop preview", func(): _preview(""))


## Sound slots: adventures.json "sfx" {slot: sfx id} re-scores named moments (GameState.SFX_SLOTS).
func _sound_section(a: Dictionary) -> void:
	_heading(_form, "Sounds")
	_hint(_form, "Effects from data/audio.json \"sfx\" for named moments. (default) = the game's sound shown in brackets.")
	var slots: Dictionary = preload("res://autoload/game_state.gd").SFX_SLOTS
	var ids: Array = GameData.table("audio").get("sfx", {}).keys()
	ids.sort()
	for slot in slots:
		var sl: String = slot
		var def: String = str(slots[sl]) if str(slots[sl]) != "" else "silent"
		var h := HBoxContainer.new()
		_form.add_child(h)
		_label(h, sl)
		var per: Dictionary = a.get("sfx", {})
		var ob := _option(h, [""] + ids, str(per.get(sl, "")), func(v):
			var pm: Dictionary = a.get("sfx", {}).duplicate()
			if str(v) == "":
				pm.erase(sl)
			else:
				pm[sl] = str(v)
			_put(a, "sfx", pm if not pm.is_empty() else ""), ["(default: %s)" % def] + ids)
		_btn(h, "▶", func():
			var v := str(ob.get_item_metadata(ob.selected))
			_preview_sfx(v if v != "" else str(slots[sl])))


func _preview_sfx(id: String) -> void:
	var path := str(GameData.table("audio").get("sfx", {}).get(id, {}).get("file", ""))
	if path == "" or not ResourceLoader.exists(path):
		return
	var p := AudioStreamPlayer.new()
	add_child(p)
	p.stream = load(path)
	p.finished.connect(p.queue_free)
	p.play()


var _player: AudioStreamPlayer


func _preview(track: String) -> void:
	if _player == null:
		_player = AudioStreamPlayer.new()
		add_child(_player)
	_player.stop()
	if track == "" :
		return
	var path := str(GameData.table("audio").get("music", {}).get(track, {}).get("file", ""))
	if path != "" and ResourceLoader.exists(path):
		_player.stream = load(path)
		_player.play()


func _where(a: Dictionary, c: String) -> String:
	if c in a.get("companions", []):
		return "companions"
	if c in a.get("roster", []):
		return "roster"
	return ""


func _move(a: Dictionary, c: String, to: String) -> void:
	for k in ["companions", "roster"]:
		var lst: Array = a.get(k, []).duplicate()
		lst.erase(c)
		if k == to:
			lst.append(c)
		a[k] = lst
	_changed()
	_refresh_problems()


## Does a unit belong with this adventure's rules? 5e (blank or dnd5e): units without a ruleset. A custom
## system: that system's units (their "system", or the id prefix the validator requires).
static func _fits(u: Dictionary, id: String, rs: String, sys: String) -> bool:
	var urs := str(u.get("ruleset", ""))
	if rs in ["", "dnd5e"]:
		return urs in ["", "dnd5e"]
	if rs == "custom":
		return sys != "" and (str(u.get("system", "")) == sys or id.begins_with(sys + "_"))
	return urs == rs


func _default_room_filter(a: Dictionary) -> String:
	if _room_filter != "":
		return _room_filter.strip_edges()
	var sys := str(a.get("system", ""))
	return sys + "_" if sys != "" else ""


## Changing the rules drops companions that don't fit them (a new adventure starts with start.json's 5e party).
func _set_ruleset(a: Dictionary, rid: String) -> void:
	a["ruleset"] = rid
	if rid != "custom":
		a.erase("system")
	_drop_unfit(a)
	_room_filter = ""
	_changed()
	_show()


func _set_system(a: Dictionary, sys: String) -> void:
	if sys == "":
		a.erase("system")
	else:
		a["system"] = sys
	_drop_unfit(a)
	_room_filter = ""
	_changed()
	_show()


func _drop_unfit(a: Dictionary) -> void:
	var units: Dictionary = GameData.content("units")
	var rs := str(a.get("ruleset", ""))
	var sys := str(a.get("system", ""))
	for k in ["companions", "roster"]:
		a[k] = Array(a.get(k, [])).filter(func(c): return units.has(c) and units[c] is Dictionary and _fits(units[c], str(c), rs, sys))


func _refresh_problems() -> void:
	if _problems == null:
		return
	var out: Array = []
	var rooms: Array = Array(GameData.file_ids("res://rooms/", "tscn"))
	for aid in data:
		if str(aid).begins_with("_") or not data[aid] is Dictionary:
			continue
		var a: Dictionary = data[aid]
		if str(a.get("room", "")) not in rooms:
			out.append("%s: start room '%s' doesn't exist" % [aid, a.get("room", "")])
		if str(a.get("ruleset", "")) == "custom" and str(a.get("system", "")) == "":
			out.append("%s: custom ruleset but no System picked" % aid)
		if a.get("companions", []).size() > 3:
			out.append("%s: %d companions travel; only 3 fit (the rest wait at camp)" % [aid, a["companions"].size()])
		for it in a.get("inventory", {}):
			if not GameData.content("items").has(it):
				out.append("%s: unknown item '%s'" % [aid, it])
	_problems.text = "None." if out.is_empty() else "• " + "\n• ".join(out)


func _play() -> void:
	if sel == "":
		return
	save()
	var key := "editor/run/main_run_args"
	var old := str(ProjectSettings.get_setting(key, ""))
	ProjectSettings.set_setting(key, "-- --adventure " + sel)
	EditorInterface.play_custom_scene("res://scenes/main.tscn")
	await get_tree().create_timer(3.0).timeout
	ProjectSettings.set_setting(key, old)
