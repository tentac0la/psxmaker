@tool
class_name GameData
## Reads data/*.json directly so it works in the editor too (autoloads don't run there).
## Used for inspector dropdowns and editor previews.


## Shared content tables a ruleset may add to from its own folder (data/rulesets/<id>/<table>.json).
## Their ids must not clash with the shared ones (the validator checks); prefix them with the ruleset id.
const RULESET_TABLES := ["units", "abilities", "items", "statuses"]


static func table(file: String) -> Dictionary:
	var d := raw_table(file)
	if file in RULESET_TABLES:
		for rid in ruleset_dirs():
			d.merge(raw_table("rulesets/%s/%s" % [rid, file]), false)
	return d


## One data file as it is on disk (no ruleset tables merged in). Use this before writing a table back.
static func raw_table(file: String) -> Dictionary:
	var path := "res://data/%s.json" % file
	if not FileAccess.file_exists(path):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


## Ruleset content folders under data/rulesets/ (one per ruleset that has its own data).
static func ruleset_dirs() -> PackedStringArray:
	var out := PackedStringArray()
	var da := DirAccess.open("res://data/rulesets")
	if da == null:
		return out
	for d in da.get_directories():
		out.append(d)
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
