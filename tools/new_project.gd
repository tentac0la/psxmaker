extends "res://tools/room_builder_helpers.gd"
## "New blank project content": a minimal working setup with neutral placeholder content, then quits.
##     godot --headless --path . res://tools/new_project.tscn [-- <adventure id>]     (default id: starter)
## Story › Adventures › "New blank project content" runs the same thing. Makes, only where missing:
##   rooms/<id>_room.tscn        floor, walls, a start spawn, a Guard (talks) and two Bandits (group <id>_foes)
##   data/dialogue/<id>_guard.json  [PLACEHOLDER] lines; one choice starts the fight
##   data/adventures.json "<id>"  starts in that room (5e rules, the default ruleset)
## Units come from the 5e library (data/units.json "guard", "bandit"). Play it: -- --adventure <id>.

func _ready() -> void:
	var args := Array(OS.get_cmdline_user_args()).filter(func(a): return not str(a).begins_with("-"))
	var id: String = str(args[0]) if not args.is_empty() else "starter"
	var made := await make(id)
	print("[new-project] %s: %s" % [id, ", ".join(made) if not made.is_empty() else "everything already there"])
	get_tree().quit()


func make(id: String) -> Array:
	var made: Array = []
	var rid := id + "_room"
	var did := id + "_guard"
	var dpath := "res://data/dialogue/%s.json" % did
	if not FileAccess.file_exists(dpath):
		var dlg := {"start": "start", "nodes": {
			"start": {"speaker": "Guard", "portrait": "guard", "text": "[PLACEHOLDER] A greeting.",
				"choices": [{"text": "[PLACEHOLDER] Ask a question", "next": "answer"},
					{"text": "[PLACEHOLDER] Point at the bandits", "next": "fight"},
					{"text": "[Leave]", "next": ""}]},
			"answer": {"speaker": "Guard", "portrait": "guard", "text": "[PLACEHOLDER] An answer.", "next": "start"},
			"fight": {"speaker": "", "text": "[PLACEHOLDER] The bandits attack.",
				"event": {"type": "start_combat", "group": id + "_foes", "flag": id + "_fight_started"}}}}
		_write(dpath, dlg)
		made.append(dpath)
	if not FileAccess.file_exists("res://rooms/%s.tscn" % rid):
		_begin(rid)
		_mood("explore", Color("#8a8a80"), 0.5, 0.5, Color("#ffffff"), Color("#303030"))
		_ground("Floor", Vector3(0, -0.25, 0), Vector3(14, 0.5, 14), FLOOR)
		_box(14, 14, false, false, CEMENT)
		_spawn("Start", "start", Vector3(0, 0, 5))
		var g := _unit("Guard", "guard", Vector3(-2, 0, 1), "neutral", "hold")
		g.dialogue = did
		for i in 2:
			var b := _unit("Bandit%d" % (i + 1), "bandit", Vector3(2 + i * 1.5, 0, -4), "neutral", "aggressive")
			b.group = id + "_foes"
		await _save(rid)
		made.append("rooms/%s.tscn" % rid)
	var advs := _read("res://data/adventures.json")
	if not advs.has(id):
		advs[id] = {"name": "[PLACEHOLDER] " + id.capitalize(), "desc": "[PLACEHOLDER] A blank adventure made by New blank project content.",
			"room": rid, "spawn": "start", "rooms": [rid], "gold": 0, "inventory": {"healing_potion": 1}, "flags": {}}
		_write("res://data/adventures.json", advs)
		made.append("adventures.json " + id)
	return made


static func _read(path: String) -> Dictionary:
	var d = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {}
	return d if d is Dictionary else {}


static func _write(path: String, d: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(d, "\t", false) + "\n")
	f.close()
