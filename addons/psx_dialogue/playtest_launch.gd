@tool
class_name PlaytestLaunch
extends RefCounted
## Shared "Test in game" launcher for the Story editors (Cutscenes, Dialogue, Events). Works out which
## adventure owns the thing being tested, and in which room, so the run uses that adventure's ruleset,
## system and party, then plays the thing there:
##   - rooms/*.tscn that name the id (a CutsceneTrigger's cutscene, a talk prop or unit's dialogue, an
##     event reference), plus rooms that place a unit whose units.json entry (5e or a system's) has
##     "dialogue": id;
##   - each such room -> adventures.json entries listing it ("rooms" or start "room"); a room no adventure
##     lists belongs to the default 5e slice (no --adventure);
##   - adventures.json entries that name the id themselves (intro cutscene...), run from their start room;
##   - last resort: an adventure whose id prefixes the file id (24xx_derelict_beacon -> 24xx_derelict).
## Several matches -> a small picker. Commands are listed in docs/COOKBOOK.md ("Test in game").


## Every place this id can be tested: [{"adventure": "", "room": "", "spawn": ""}, ...] (room "" = the
## adventure's start). Empty = nothing references it: run in the default game.
static func candidates(id: String) -> Array:
	var out: Array = []
	var seen := {}
	var rooms: Array = rooms_naming(id)
	for uid in units_with_dialogue(id):
		for r in rooms_naming(uid):
			if r not in rooms:
				rooms.append(r)
	for r in rooms:
		var advs := GameData.adventures_with_room(r)
		var spawn := _spawn_near(r, id)
		if advs.is_empty():
			_add(out, seen, "", r, spawn)
		for a in advs:
			_add(out, seen, a, r, spawn)
	var advs_db := GameData.table("adventures")
	for a in advs_db:
		if str(a).begins_with("_") or not advs_db[a] is Dictionary:
			continue
		if ("\"%s\"" % id) in JSON.stringify(advs_db[a]) and not out.any(func(c): return c["adventure"] == a):
			_add(out, seen, str(a), "", "")
	if out.is_empty():
		for a in advs_db:
			if not str(a).begins_with("_") and advs_db[a] is Dictionary and id.begins_with(str(a) + "_"):
				_add(out, seen, str(a), "", "")
	return out


static func _add(out: Array, seen: Dictionary, adv: String, room: String, spawn: String) -> void:
	var k := adv + "|" + room
	if seen.has(k):
		return
	seen[k] = true
	out.append({"adventure": adv, "room": room, "spawn": spawn})


## Room ids whose scene file contains "id" as a quoted string.
static func rooms_naming(id: String) -> Array:
	var out: Array = []
	if id == "":
		return out
	var q := "\"%s\"" % id
	for rid in GameData.file_ids("res://rooms", "tscn"):
		if q in FileAccess.get_file_as_string("res://rooms/%s.tscn" % rid):
			out.append(str(rid))
	return out


## Unit ids (5e data/units.json and every data/systems/<sid>/units.json) whose "dialogue" is id.
static func units_with_dialogue(id: String) -> Array:
	var out: Array = []
	var files: Array = ["res://data/units.json"]
	for sid in DirAccess.get_directories_at("res://data/systems"):
		files.append("res://data/systems/%s/units.json" % sid)
	for f in files:
		if not FileAccess.file_exists(f):
			continue
		var d = JSON.parse_string(FileAccess.get_file_as_string(f))
		if not d is Dictionary:
			continue
		for uid in d:
			if d[uid] is Dictionary and str(d[uid].get("dialogue", "")) == id:
				out.append(str(uid))
	return out


## A spawn point to start at: "start" (rooms always have one); the room's own first spawn otherwise.
static func _spawn_near(rid: String, _id: String) -> String:
	var sp := GameData.room_spawns(rid)
	return "start" if "start" in sp else (sp[0] if sp.size() > 0 else "start")


## User args for one candidate plus the action ("--cutscene x", "--talk x", "--event x --event-from n").
static func args_for(c: Dictionary, action: String) -> String:
	var a := "--"
	if str(c.get("adventure", "")) != "":
		a += " --adventure " + str(c["adventure"])
	if str(c.get("room", "")) != "":
		a += " --room %s --spawn %s" % [c["room"], str(c.get("spawn", "start"))]
	return a + " " + action


static func label(c: Dictionary) -> String:
	var adv := str(c.get("adventure", ""))
	var room := str(c.get("room", ""))
	return "%s  ·  %s" % [adv if adv != "" else "5e demo", room if room != "" else "(adventure start)"]


## Launch: one candidate (or none) runs at once; several open a picker under `host`.
static func launch(host: Control, id: String, action: String) -> void:
	launch_candidates(host, candidates(id), action)


## Same, for a list the caller built (Events: its chosen test room in each adventure that lists it).
static func launch_candidates(host: Control, cs: Array, action: String) -> void:
	if cs.size() <= 1:
		run(args_for(cs[0] if cs.size() == 1 else {}, action))
		return
	var dlg := ConfirmationDialog.new()
	dlg.title = "Test in which adventure?"
	dlg.ok_button_text = "▶ Play"
	var pick := OptionButton.new()
	for c in cs:
		pick.add_item(label(c))
	dlg.add_child(pick)
	dlg.confirmed.connect(func(): run(args_for(cs[pick.selected], action)); dlg.queue_free())
	dlg.canceled.connect(func(): dlg.queue_free())
	host.add_child(dlg)
	dlg.popup_centered(Vector2i(360, 0))


## Runs scenes/main.tscn with these user args for one launch, then restores the project's run args.
static func run(args: String) -> void:
	print("[playtest] ", args)
	await play_with_args("res://scenes/main.tscn", args)


## Plays `scene` with `args` as editor/run/main_run_args for one launch, then restores the setting and
## project.godot's original text (setting and restoring the key reorders [gui] and leaves a stray diff, I7).
static func play_with_args(scene: String, args: String) -> void:
	var key := "editor/run/main_run_args"
	var text := FileAccess.get_file_as_string("res://project.godot")
	var old := str(ProjectSettings.get_setting(key, ""))
	ProjectSettings.set_setting(key, args)
	EditorInterface.play_custom_scene(scene)
	await Engine.get_main_loop().create_timer(3.0).timeout
	ProjectSettings.set_setting(key, old)
	ProjectSettings.save()
	if text != "" and FileAccess.get_file_as_string("res://project.godot") != text:
		var f := FileAccess.open("res://project.godot", FileAccess.WRITE)
		if f:
			f.store_string(text)
			f.close()
