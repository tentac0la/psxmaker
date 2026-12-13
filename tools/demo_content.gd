extends SceneTree
## Lists or removes the bundled demo content named in toolkit_manifest.json.
##     godot --headless --path . -s tools/demo_content.gd                  # list what would go
##     godot --headless --path . -s tools/demo_content.gd -- --apply       # remove it
## Removes: demo rooms (demo_rooms + the rooms of demo_adventures), the dialogue, cutscenes and events only
## they use, their adventures.json / campaigns.json entries, object kinds (interactables.json) that open a removed dialogue, and data/quests.json flag quests whose rules
## read the removed rooms. Keeps anything still referenced by kept rooms or by any other data file, all code,
## the library (5e tables, data systems, art, audio) and the examples. If start.json's room goes, it points
## at the first kept adventure's room (run "New blank project content" first to have one).
## Afterwards run the game once: "[data] 0 problem(s)". Commit first: this deletes files.

const MANIFEST := "res://toolkit_manifest.json"


func _init() -> void:
	var apply := "--apply" in OS.get_cmdline_user_args()
	var plan := compute()
	for k in ["rooms", "dialogue", "cutscenes", "events"]:
		print("[demo] %s (%d): %s" % [k, plan[k].size(), ", ".join(plan[k])])
	print("[demo] adventures: %s" % ", ".join(plan["adventures"]))
	print("[demo] campaigns: %s" % ", ".join(plan["campaigns"]))
	if apply:
		remove(plan)
		print("[demo] removed. Run the game once and check \"[data] 0 problem(s)\".")
	else:
		print("[demo] dry run; add -- --apply to remove")
	quit()


static func _json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


static func _ids(dir: String, ext: String) -> Array:
	var out: Array = []
	var da := DirAccess.open(dir)
	if da:
		for f in da.get_files():
			if f.get_extension() == ext:
				out.append(f.get_basename())
	return out


static func _refs_in_text(t: String, into: Dictionary) -> void:
	for key in ["dialogue", "event", "cutscene"]:
		for m in RegEx.create_from_string("\\b%s = \"([^\"]+)\"" % key).search_all(t):
			into[m.get_string(1)] = true
	for m in RegEx.create_from_string("\\bkind = \"([^\"]+)\"").search_all(t):   # object kind -> its dialogue
		var kd = _json("res://data/interactables.json").get(m.get_string(1), {})
		if kd is Dictionary and str(kd.get("dialogue", "")) != "":
			into[str(kd["dialogue"])] = true
	for m in RegEx.create_from_string("\"(?:dialogue|say|id|cutscene|event|events)\":\\s*\"([A-Za-z0-9_]+)\"").search_all(t):
		into[m.get_string(1)] = true
	for m in RegEx.create_from_string("events = PackedStringArray\\(([^)]*)\\)").search_all(t):
		for q in RegEx.create_from_string("\"([^\"]+)\"").search_all(m.get_string(1)):
			into[q.get_string(1)] = true


## {rooms, dialogue, cutscenes, events, adventures, campaigns}: what --apply removes.
static func compute() -> Dictionary:
	var man := _json(MANIFEST)
	var advs := _json("res://data/adventures.json")
	var demo_advs: Array = (man.get("demo_adventures", []) as Array).filter(func(a): return advs.has(a))
	var demo_rooms := {}
	for r in man.get("demo_rooms", []):
		demo_rooms[r] = true
	for a in demo_advs:
		for r in advs[a].get("rooms", []):
			demo_rooms[r] = true
		demo_rooms[str(advs[a].get("room", ""))] = true
	for a in advs:   # rooms a kept adventure uses stay
		if not str(a).begins_with("_") and not a in demo_advs and advs[a] is Dictionary:
			for r in advs[a].get("rooms", []) + [advs[a].get("room", ""), advs[a].get("world_map", "")]:
				demo_rooms.erase(r)
	var all_rooms := _ids("res://rooms", "tscn")
	var rooms: Array = all_rooms.filter(func(r): return demo_rooms.has(r) and r != "camp")
	# what the demo rooms and demo adventures reach (dialogue -> cutscenes -> dialogue ...)
	var reach := {}
	for r in rooms:
		_refs_in_text(FileAccess.get_file_as_string("res://rooms/%s.tscn" % r), reach)
	for a in demo_advs:
		_refs_in_text(JSON.stringify(advs[a]), reach)
	var dlg := _ids("res://data/dialogue", "json")
	var cut := _ids("res://data/cutscenes", "json")
	var evs := _ids("res://data/events", "json")
	for _pass in 6:
		for id in reach.keys():
			for pair in [["dialogue", dlg], ["cutscenes", cut], ["events", evs]]:
				if id in pair[1]:
					_refs_in_text(FileAccess.get_file_as_string("res://data/%s/%s.json" % [pair[0], id]), reach)
	# what kept content reaches
	var keep := {}
	for r in all_rooms:
		if not r in rooms:
			_refs_in_text(FileAccess.get_file_as_string("res://rooms/%s.tscn" % r), keep)
	for f in DirAccess.get_files_at("res://data"):
		if f.get_extension() == "json" and not f in ["adventures.json", "campaigns.json", "interactables.json"]:
			_refs_in_text(FileAccess.get_file_as_string("res://data/" + f), keep)
	for a in advs:
		if not a in demo_advs and not str(a).begins_with("_"):
			_refs_in_text(JSON.stringify(advs[a]), keep)
	for id in man.get("examples", []):
		var p := str(id).get_file().get_basename()
		keep[p] = true
		_refs_in_text(FileAccess.get_file_as_string("res://" + str(id).split(" ")[0]), keep)
	for _pass in 6:
		for id in keep.keys():
			for pair in [["dialogue", dlg], ["cutscenes", cut], ["events", evs]]:
				if id in pair[1]:
					_refs_in_text(FileAccess.get_file_as_string("res://data/%s/%s.json" % [pair[0], id]), keep)
	var pick := func(ids: Array) -> Array: return ids.filter(func(i): return reach.has(i) and not keep.has(i))
	var camps := _json("res://data/campaigns.json")
	var demo_camps: Array = (man.get("demo_campaigns", []) as Array).filter(func(c): return camps.has(c))
	for c in camps:   # any campaign with a demo chapter goes too
		if not str(c).begins_with("_") and camps[c] is Dictionary and not c in demo_camps:
			if (camps[c].get("chapters", []) as Array).any(func(ch): return str(ch.get("adventure", "")) in demo_advs):
				demo_camps.append(c)
	return {"rooms": rooms, "dialogue": pick.call(dlg), "cutscenes": pick.call(cut), "events": pick.call(evs),
		"adventures": demo_advs, "campaigns": demo_camps}


static func _write(path: String, d: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(d, "\t", false) + "\n")
	f.close()


static func remove(plan: Dictionary) -> void:
	for r in plan["rooms"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path("res://rooms/%s.tscn" % r))
	for k in ["dialogue", "cutscenes", "events"]:
		for id in plan[k]:
			DirAccess.remove_absolute(ProjectSettings.globalize_path("res://data/%s/%s.json" % [k, id]))
	var advs := _json("res://data/adventures.json")
	for a in plan["adventures"]:
		advs.erase(a)
	_write("res://data/adventures.json", advs)
	var camps := _json("res://data/campaigns.json")
	for c in plan["campaigns"]:
		camps.erase(c)
	_write("res://data/campaigns.json", camps)
	var inter := _json("res://data/interactables.json")   # object kinds that open a removed dialogue
	for k in inter.keys():
		if inter[k] is Dictionary and str(inter[k].get("dialogue", "")) in plan["dialogue"]:
			inter.erase(k)
	_write("res://data/interactables.json", inter)
	var quests := _json("res://data/quests.json")   # flag quests whose rules read a removed room
	for q in quests.keys():
		if str(q).begins_with("_"):
			continue
		var t := JSON.stringify(quests[q])
		if (plan["rooms"] as Array).any(func(r): return (str(r) + "_cleared") in t):
			quests.erase(q)
	_write("res://data/quests.json", quests)
	var start := _json("res://data/start.json")
	if str(start.get("room", "")) in plan["rooms"]:
		for a in advs:
			if not str(a).begins_with("_") and advs[a] is Dictionary:
				start["room"] = str(advs[a].get("room", ""))
				start["spawn"] = str(advs[a].get("spawn", "start"))
				break
		_write("res://data/start.json", start)
