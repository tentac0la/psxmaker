@tool
class_name CampaignGen
## Procedural campaign generator (docs/WORLDGEN_GUIDE.md). Runs once: settings + seed -> ordinary data.
## Not AI-driven: every value is picked from data/worldgen/*.json tables with a seeded RNG, so the same
## settings and seed always give the same campaign. Text it cannot fill from a table is "[PLACEHOLDER]".
## Editor-safe (no autoloads). Entry points:
##   generate(settings) -> Dictionary   the whole campaign in memory (dry run / preview)
##   summary(camp) -> String            counts for the preview
##   write(camp, id) -> Array           writes data/campaigns/<id>/world.json and an adventures.json entry
##                                      "gen_<id>"; returns the paths written.

const TABLES := "res://data/worldgen/tables.json"
const CULTURES := "res://data/worldgen/cultures.json"
const NAMES := "res://data/worldgen/names.json"
const OUT_DIR := "res://data/campaigns"
const ADVENTURES := "res://data/adventures.json"
const PH := "[PLACEHOLDER]"


static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


static func default_settings() -> Dictionary:
	return _read(TABLES).get("defaults", {}).duplicate(true)


static func _pick_ph(rng: RandomNumberGenerator, arr: Array) -> String:
	return PH if arr.is_empty() else str(_pick(rng, arr))


static func _pick(rng: RandomNumberGenerator, arr: Array):
	return arr[rng.randi_range(0, arr.size() - 1)] if not arr.is_empty() else null


static func _weighted(rng: RandomNumberGenerator, table: Dictionary) -> String:
	var total := 0
	for k in table:
		total += int(table[k].get("weight", 1))
	var r := rng.randi_range(1, maxi(total, 1))
	for k in table:
		r -= int(table[k].get("weight", 1))
		if r <= 0:
			return k
	return table.keys()[0]


## One name from a culture's sound palette: pattern letters O/V/C become onset/vowel/coda picks.
static func make_name(rng: RandomNumberGenerator, pal: Dictionary) -> String:
	var pat: String = _pick(rng, pal.get("patterns", ["OVC"]))
	var out := ""
	for ch in pat:
		match ch:
			"O": out += str(_pick(rng, pal.get("onsets", ["n"])))
			"V": out += str(_pick(rng, pal.get("vowels", ["a"])))
			"C": out += str(_pick(rng, pal.get("codas", [""])))
			_: out += ch
	var words := PackedStringArray()
	for w in out.split(" ", false):
		words.append(w.capitalize().replace(" ", ""))
	return " ".join(words)


## A unique name of `kind` ("culture", "region", "town", "person"). Uses the culture's owner-made sound palette
## if it has one, else the CC-sourced tables in names.json; with no table it returns "[PLACEHOLDER <kind> N]".
static func _unique_name(rng: RandomNumberGenerator, pal: Dictionary, used: Dictionary, kind: String, names: Dictionary) -> String:
	for i in 20:
		var n := _table_name(rng, pal, kind, names)
		if n == "":
			break
		if not used.has(n):
			used[n] = true
			return n
	var k := int(used.get("#" + kind, 0)) + 1
	used["#" + kind] = k
	return "[PLACEHOLDER %s %d]" % [kind, k]


static func _table_name(rng: RandomNumberGenerator, pal: Dictionary, kind: String, names: Dictionary) -> String:
	if not pal.is_empty() and not pal.get("onsets", []).is_empty():
		return make_name(rng, pal)
	match kind:
		"town":
			var pre: Array = names.get("town_prefix", [])
			var suf: Array = names.get("town_suffix", [])
			return "" if pre.is_empty() or suf.is_empty() else str(_pick(rng, pre)) + str(_pick(rng, suf))
		"person":
			return str(_pick(rng, names.get("person_given", [])) if not names.get("person_given", []).is_empty() else "")
		_:
			var arr: Array = names.get(kind, [])
			return "" if arr.is_empty() else str(_pick(rng, arr))


static func _id(s: String) -> String:
	return s.to_lower().replace(" ", "_").replace("'", "")


## Everything the generator makes, in memory. Settings missing a key fall back to tables.json "defaults".
static func generate(settings: Dictionary) -> Dictionary:
	var t := _read(TABLES)
	var cpal: Dictionary = _read(CULTURES).get("palettes", {})
	var names := _read(NAMES)
	var s := default_settings()
	s.merge(settings, true)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(s["seed"])
	var size: Dictionary = t.get("map_sizes", {}).get(str(s["map_size"]), {"regions": 6, "grid": 4})
	var grid: int = int(size.get("grid", 4))
	var n_regions: int = clampi(int(s["regions"]) if int(s["regions"]) > 0 else int(size.get("regions", 6)), 1, grid * grid)
	var used := {}
	# Cultures: one sound palette + social structure each (built from tables, never from real peoples).
	var cultures := {}
	var pal_ids: Array = cpal.keys()
	pal_ids.sort()
	for i in clampi(int(s["cultures"]), 1, maxi(n_regions, 1)):
		var pid: String = pal_ids[i % pal_ids.size()] if not pal_ids.is_empty() else ""
		var cname := _unique_name(rng, cpal.get(pid, {}), used, "culture", names)
		cultures["c%d" % (i + 1)] = {"name": cname, "palette": pid, "kinship": _pick_ph(rng, t.get("kinship", [])),
			"authority": _pick_ph(rng, t.get("authority", [])), "outsiders": _pick_ph(rng, t.get("outsiders", [])),
			"values": PH, "taboos": PH, "hospitality": PH, "draft": true}
	var cult_ids: Array = cultures.keys()
	# Regions: grow a connected blob of grid cells from the centre.
	var cells: Array = [Vector2i(grid / 2, grid / 2)]
	while cells.size() < n_regions:
		var base: Vector2i = _pick(rng, cells)
		var nb: Vector2i = base + _pick(rng, [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)])
		if nb.x >= 0 and nb.y >= 0 and nb.x < grid and nb.y < grid and not nb in cells:
			cells.append(nb)
	var terr_ids: Array = t["terrains"].keys()
	var regions := {}
	var cell_region := {}
	for i in cells.size():
		var cul: String = cult_ids[i % cult_ids.size()] if i < cult_ids.size() else _pick(rng, cult_ids)
		var tid: String = _pick(rng, terr_ids)
		var tr: Dictionary = t["terrains"][tid]
		var rname := _unique_name(rng, cpal.get(cultures[cul]["palette"], {}), used, "region", names)
		var rid := "r%d" % (i + 1)
		cell_region[cells[i]] = rid
		regions[rid] = {"name": rname, "culture": cul, "terrain": tid, "climate": _pick(rng, tr["climate"]),
			"resources": tr["resources"].duplicate(), "subsistence": _pick(rng, tr["subsistence"]),
			"cell": [cells[i].x, cells[i].y], "danger": int(s["danger"]) + rng.randi_range(0, 2),
			"desc": PH, "draft": true}
	# Routes between grid neighbours; travel cost from both terrains.
	var routes: Array = []
	for c in cells:
		for d in [Vector2i(1, 0), Vector2i(0, 1)]:
			if cell_region.has(c + d):
				var a: String = cell_region[c]
				var b: String = cell_region[c + d]
				var cost := int(t["terrains"][regions[a]["terrain"]]["travel"]) + int(t["terrains"][regions[b]["terrain"]]["travel"])
				routes.append({"from": a, "to": b, "cost": cost, "open": true})
	# Towns: town_density per region (+-1), size by weight, role from the region's resources.
	var towns := {}
	for rid in regions:
		var reg: Dictionary = regions[rid]
		var pal: Dictionary = cpal.get(cultures[reg["culture"]]["palette"], {})
		var count := maxi(1, int(s["town_density"]) + rng.randi_range(-1, 1))
		for k in count:
			var sz := _weighted(rng, t["town_sizes"])
			var role := "waystation"
			var roles: Array = t["town_roles"].keys()
			roles.sort()
			for r in roles:
				for res in t["town_roles"][r]:
					if res in reg["resources"] and rng.randf() < 0.5:
						role = r
			var tname := _unique_name(rng, pal, used, "town", names)
			var pop: Array = t["town_sizes"][sz]["pop"]
			towns["t%d" % (towns.size() + 1)] = {"name": tname, "region": rid, "size": sz, "role": role,
				"population": rng.randi_range(int(pop[0]), int(pop[1])), "desc": PH, "draft": true}
	var start_region: String = cell_region[cells[0]]
	var start_town := ""
	for tid in towns:
		if towns[tid]["region"] == start_region:
			start_town = tid
			break
	return {"_format": 1, "_doc": "Generated by scripts/worldgen/campaign_gen.gd. Ordinary data: edit freely. draft: true = not yet touched by the author.",
		"settings": s, "grid": grid, "cultures": cultures, "regions": regions, "routes": routes, "towns": towns,
		"start": {"region": start_region, "town": start_town}}


static func summary(camp: Dictionary) -> String:
	var sizes := {}
	for tid in camp.get("towns", {}):
		var sz: String = camp["towns"][tid]["size"]
		sizes[sz] = int(sizes.get(sz, 0)) + 1
	return "Seed %s: %d culture(s), %d region(s), %d route(s), %d town(s) %s. Start: %s.\nNot generated yet (later phases): shops, economy, factions, plots, quests." % [
		str(camp.get("settings", {}).get("seed", "?")), camp.get("cultures", {}).size(), camp.get("regions", {}).size(),
		camp.get("routes", []).size(), camp.get("towns", {}).size(), str(sizes),
		str(camp.get("towns", {}).get(camp.get("start", {}).get("town", ""), {}).get("name", "?"))]


## A small picture of the region grid for the preview (one colour per terrain, lines for routes).
static func preview_image(camp: Dictionary, px := 48) -> Image:
	var t := _read(TABLES)
	var g: int = int(camp.get("grid", 4))
	var img := Image.create(g * px, g * px, false, Image.FORMAT_RGB8)
	img.fill(Color("#1c1c22"))
	for rid in camp.get("regions", {}):
		var r: Dictionary = camp["regions"][rid]
		var col := Color(str(t["terrains"].get(r["terrain"], {}).get("color", "#888888")))
		img.fill_rect(Rect2i(int(r["cell"][0]) * px + 2, int(r["cell"][1]) * px + 2, px - 4, px - 4), col)
	for tid in camp.get("towns", {}):
		var r2: Dictionary = camp["regions"][camp["towns"][tid]["region"]]
		var h := hash(tid)
		img.fill_rect(Rect2i(int(r2["cell"][0]) * px + 6 + absi(h) % (px - 14), int(r2["cell"][1]) * px + 6 + absi(h / 97) % (px - 14), 3, 3), Color.WHITE)
	return img


## Generated room ids (tools/build_campaign_rooms.gd builds them; run_room_builder() launches it).
static func map_room(cid: String) -> String:
	return "gen_%s_map" % cid


static func town_room(cid: String, town_id: String) -> String:
	return "gen_%s_%s" % [cid, town_id.trim_prefix("t_")]


## Runs the room builder in a separate headless Godot (it needs its own SceneTree). Returns the exit code.
static func run_room_builder(cid: String) -> int:
	var out: Array = []
	return OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"res://tools/build_campaign_rooms.tscn", "--", _id(cid)], out, true)


## Writes the campaign as normal data. Returns the files written.
static func write(camp: Dictionary, id: String) -> Array:
	id = _id(id)
	var dir := "%s/%s" % [OUT_DIR, id]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var world_path := dir + "/world.json"
	_write_json(world_path, camp)
	var advs := _read(ADVENTURES)
	var s: Dictionary = camp.get("settings", {})
	var start_town: String = camp.get("towns", {}).get(camp.get("start", {}).get("town", ""), {}).get("name", "")
	advs["gen_" + id] = {"name": "[PLACEHOLDER] Generated campaign %s" % id,
		"desc": "[PLACEHOLDER] (seed %s, start town %s)" % [str(s.get("seed", "")), start_town],
		"room": map_room(id), "spawn": "start", "level": int(s.get("start_level", 1)), "world_map": map_room(id),
		"rooms": [map_room(id)] + camp.get("towns", {}).keys().map(func(t): return town_room(id, t)),
		"flags": {"chapter": 1, "campaign_gen": id}, "generated": "res://data/campaigns/%s/world.json" % id}
	_write_json(ADVENTURES, advs)
	return [world_path, ADVENTURES]


static func _write_json(path: String, data: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(AssetImporter._intify(data), "\t", false) + "\n")
	f.close()


## Problems in a generated world.json (data_validator.gd): towns name real regions, routes join real regions,
## regions name real cultures, the start town exists.
static func validate(path: String, where: String) -> Array:
	var p: Array = []
	if not FileAccess.file_exists(path):
		return ["%s: generated world '%s' doesn't exist" % [where, path]]
	var w := _read(path)
	var regions: Dictionary = w.get("regions", {})
	for rid in regions:
		if not w.get("cultures", {}).has(str(regions[rid].get("culture", ""))):
			p.append("%s: region %s has unknown culture '%s'" % [path, rid, regions[rid].get("culture", "")])
	for tid in w.get("towns", {}):
		if not regions.has(str(w["towns"][tid].get("region", ""))):
			p.append("%s: town %s has unknown region '%s'" % [path, tid, w["towns"][tid].get("region", "")])
	for r in w.get("routes", []):
		if not regions.has(str(r.get("from", ""))) or not regions.has(str(r.get("to", ""))):
			p.append("%s: route %s -> %s names an unknown region" % [path, r.get("from", ""), r.get("to", "")])
	var cid := path.get_base_dir().get_file()
	for tid in w.get("towns", {}):
		if not FileAccess.file_exists("res://rooms/%s.tscn" % town_room(cid, tid)):
			p.append("%s: town %s has no room rooms/%s.tscn (run tools/build_campaign_rooms.tscn -- %s)" % [path, tid, town_room(cid, tid), cid])
	if not w.get("towns", {}).has(str(w.get("start", {}).get("town", ""))):
		p.append("%s: start town '%s' doesn't exist" % [path, w.get("start", {}).get("town", "")])
	return p
