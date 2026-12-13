@tool
class_name DataFormats
## Versioned data formats. Every top-level data file carries its format number:
##   id tables (adventures, units, items, abilities, statuses, shops, campaigns, quests, factions, classes,
##   animations, and a data system's / ruleset pack's units, items, abilities, statuses): "_format": N
##   one-object files (data/dialogue, data/events, data/cutscenes, data/quests/<id>): "format": N
##   data/systems/<id>/system.json keeps its own "format" (3), upgraded by scripts/rulesets/custom/validation.gd.
## No number = format 0. migrate() upgrades a file's data in memory on load (GameData.table, GameState.load_json);
## upgrade_file() writes the upgrade to disk (Story › Adventures › "Upgrade data files", or
##   godot --headless --path . -s tools/upgrade_data.gd [-- --check]).
## Changing a format: bump CURRENT[kind], add a step in _step() that turns N-1 into N, note it in CHANGELOG.md.

const CURRENT := {
	"adventures": 1, "units": 1, "items": 1, "abilities": 1, "statuses": 1, "shops": 1, "campaigns": 1,
	"quests": 1, "factions": 1, "classes": 1, "animations": 1,
	"dialogue": 1, "event": 1, "cutscene": 1, "quest": 1,
}
const PER_FILE := ["dialogue", "event", "cutscene", "quest"]


## Format kind of a res:// data path, or "" (not versioned here).
static func kind_of(path: String) -> String:
	var p := path.trim_prefix("res://")
	if p.begins_with("data/dialogue/"):
		return "dialogue"
	if p.begins_with("data/events/"):
		return "event"
	if p.begins_with("data/cutscenes/"):
		return "cutscene"
	if p.begins_with("data/quests/"):
		return "quest"
	var base := p.get_file().get_basename()
	if not p.ends_with(".json") or not CURRENT.has(base) or base in PER_FILE:
		return ""
	if p == "data/%s.json" % base:
		return base
	if (p.begins_with("data/systems/") or p.begins_with("data/rulesets/")) and base in ["units", "items", "abilities", "statuses"]:
		return base
	return ""


static func key_for(kind: String) -> String:
	return "format" if kind in PER_FILE else "_format"


static func version(kind: String, d: Dictionary) -> int:
	return int(d.get(key_for(kind), 0))


## Upgrades `d` (a parsed data file of `kind`) to the current format, in place. Returns it.
static func migrate(kind: String, d: Dictionary) -> Dictionary:
	if kind == "" or not CURRENT.has(kind):
		return d
	var v := version(kind, d)
	while v < int(CURRENT[kind]):
		v += 1
		_step(kind, v, d)
	if v > 0:
		d[key_for(kind)] = v
	return d


## One upgrade step: data of format `to - 1` becomes format `to`.
static func _step(_kind: String, to: int, _d: Dictionary) -> void:
	match to:
		1:
			pass   # format 1 = the first numbered format: unnumbered files need no change
		_:
			pass


## Writes the upgraded file. Stamp-only upgrades insert the number as the first key, so the rest of the
## file keeps its layout. Returns "" (already current), "upgraded", or an error.
static func upgrade_file(path: String) -> String:
	var kind := kind_of(path)
	if kind == "":
		return ""
	var text := FileAccess.get_file_as_string(path)
	var d = JSON.parse_string(text)
	if not d is Dictionary:
		return "not a JSON object"
	var v := version(kind, d)
	if v == int(CURRENT[kind]):
		return ""
	if v > int(CURRENT[kind]):
		return "format %d is newer than this toolkit (%d)" % [v, CURRENT[kind]]
	var before: Dictionary = d.duplicate(true)
	migrate(kind, d)
	before[key_for(kind)] = d[key_for(kind)]
	var out := ""
	var at := text.find("{")
	if JSON.stringify(before, "", true) == JSON.stringify(d, "", true) and at >= 0 and before.size() > 1 and not text.contains('"%s"' % key_for(kind)):
		var nl := "\n\t" if text.substr(at + 1, 1) == "\n" else ""
		out = text.substr(0, at + 1) + (nl if nl != "" else "") + '"%s": %d,' % [key_for(kind), d[key_for(kind)]] + text.substr(at + 1)
	else:
		out = JSON.stringify(d, "\t", false) + "\n"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(out)
	f.close()
	return "upgraded"


## Every versioned data file (res:// paths).
static func all_files() -> Array:
	var out: Array = []
	_walk("res://data", out)
	return out.filter(func(p): return kind_of(p) != "")


static func _walk(dir: String, out: Array) -> void:
	var da := DirAccess.open(dir)
	if da == null:
		return
	for f in da.get_files():
		out.append(dir + "/" + f)
	for sub in da.get_directories():
		_walk(dir + "/" + sub, out)


## Upgrades every file; returns ["path: result", ...] for the ones that changed or failed.
static func upgrade_all() -> Array:
	var msgs: Array = []
	for p in all_files():
		var r := upgrade_file(p)
		if r != "":
			msgs.append("%s: %s" % [p.trim_prefix("res://"), r])
	return msgs


## Files that are older or newer than this toolkit (validator).
static func stale() -> Array:
	var msgs: Array = []
	for p in all_files():
		var d = JSON.parse_string(FileAccess.get_file_as_string(p))
		if d is Dictionary:
			var kind := kind_of(p)
			var v := version(kind, d)
			if v != int(CURRENT[kind]):
				msgs.append([p.trim_prefix("res://"), v, int(CURRENT[kind])])
	return msgs
