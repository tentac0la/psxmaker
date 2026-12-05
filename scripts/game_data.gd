@tool
class_name GameData
## Reads data/*.json directly so it works in the editor too (autoloads don't run there).
## Used for inspector dropdowns and editor previews.


static func table(file: String) -> Dictionary:
	var path := "res://data/%s.json" % file
	if not FileAccess.file_exists(path):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


## A content table plus every ruleset's pack of it (data/rulesets/<id>/<file>.json, e.g. PbtA monsters
## in data/rulesets/pbta/units.json). Read-only: edit the files themselves; ids must not clash.
static func content(file: String) -> Dictionary:
	var out := table(file)
	var da := DirAccess.open("res://data/rulesets")
	if da:
		for sub in da.get_directories():
			var path := "res://data/rulesets/%s/%s.json" % [sub, file]
			if FileAccess.file_exists(path):
				var d = JSON.parse_string(FileAccess.get_file_as_string(path))
				if d is Dictionary:
					for k in d:
						if not str(k).begins_with("_"):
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
