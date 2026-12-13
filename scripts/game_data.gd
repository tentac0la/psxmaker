@tool
class_name GameData
## Reads data/*.json directly so it works in the editor too (autoloads don't run there).
## Used for inspector dropdowns and editor previews.


static func table(file: String) -> Dictionary:
	var path := "res://data/%s.json" % file
	if not FileAccess.file_exists(path):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	return DataFormats.migrate(DataFormats.kind_of(path), d) if d is Dictionary else {}


## Content-pack files for a table: data/rulesets/<id>/<file>.json, data/rulesets/<id>/packs/<pack>/<file>.json
## and data/systems/<system>/<file>.json (the custom ruleset).
## Ids inside must start with "<id>_" (the validator checks it).
static func pack_files(file: String) -> PackedStringArray:
	var out := PackedStringArray()
	var da := DirAccess.open("res://data/rulesets")
	if da == null:
		return out
	for rid in da.get_directories():
		var base := "res://data/rulesets/%s/" % rid
		if FileAccess.file_exists(base + file + ".json"):
			out.append(base + file + ".json")
		var pd := DirAccess.open(base + "packs")
		if pd:
			for pk in pd.get_directories():
				if FileAccess.file_exists("%spacks/%s/%s.json" % [base, pk, file]):
					out.append("%spacks/%s/%s.json" % [base, pk, file])
	var sd := DirAccess.open("res://data/systems")   # custom-ruleset systems (docs/system_format.md): ids "<system>_"
	if sd:
		for sid in sd.get_directories():
			if FileAccess.file_exists("res://data/systems/%s/%s.json" % [sid, file]):
				out.append("res://data/systems/%s/%s.json" % [sid, file])
	return out


## THE content loader: a shared table plus every ruleset content pack of it (pack_files). Shared ids win.
## GameState builds its tables with it; editors read it. Read-only: edit the files themselves.
static func content(file: String) -> Dictionary:
	var out := table(file)
	for path in pack_files(file):
		var d = JSON.parse_string(FileAccess.get_file_as_string(path))
		if d is Dictionary:
			for k in d:
				if not str(k).begins_with("_") and not out.has(k):
					out[k] = d[k]
	return out


static func keys(file: String, sub := "") -> PackedStringArray:
	var t := table(file)
	if sub != "":
		t = t.get(sub, {})
	return PackedStringArray(t.keys().filter(func(k): return not str(k).begins_with("_")))


## Files in a folder (without extension), e.g. dialogue ids or room ids.
static func file_ids(dir: String, ext: String) -> PackedStringArray:
	var out := PackedStringArray()
	var da := DirAccess.open(dir)
	if da == null:
		return out
	for f in da.get_files():
		if f.get_extension() == ext:
			out.append(f.get_basename())
	return out


## Make a String @export show as a dropdown.
static func enum_hint(property: Dictionary, options: PackedStringArray, allow_custom := false) -> void:
	property["hint"] = PROPERTY_HINT_ENUM_SUGGESTION if allow_custom else PROPERTY_HINT_ENUM
	property["hint_string"] = ",".join(options)


## Adventures (adventures.json ids) whose "rooms" list (or start "room") includes room `rid`; playtest buttons use it.
static func adventures_with_room(rid: String) -> PackedStringArray:
	var out := PackedStringArray()
	var advs := table("adventures")
	for a in advs:
		if advs[a] is Dictionary and not str(a).begins_with("_") and (rid in advs[a].get("rooms", []) or str(advs[a].get("room", "")) == rid):
			out.append(str(a))
	return out


## Spawn point names in a room scene (SpawnPoint "spawn_name"; "start" when the default is left unsaved).
static func room_spawns(rid: String) -> PackedStringArray:
	var out := PackedStringArray()
	var t := FileAccess.get_file_as_string("res://rooms/%s.tscn" % rid)
	for m in RegEx.create_from_string("spawn_name = \"([^\"]+)\"").search_all(t):
		if not m.get_string(1) in out:
			out.append(m.get_string(1))
	if not "start" in out:
		out.insert(0, "start")
	return out


## Unit groups placed in rooms (UnitSpawn "group").
static func room_groups() -> PackedStringArray:
	var seen := {}
	for rid in file_ids("res://rooms", "tscn"):
		for m in RegEx.create_from_string("(?m)^group = \"([^\"]+)\"").search_all(FileAccess.get_file_as_string("res://rooms/%s.tscn" % rid)):
			seen[m.get_string(1)] = true
	var out := PackedStringArray(seen.keys())
	out.sort()
	return out
