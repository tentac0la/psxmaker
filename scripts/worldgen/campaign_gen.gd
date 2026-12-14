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
const FACTIONS := "res://data/factions.json"
const QUESTS := "res://data/quests.json"
const SQ_INDEX := "res://data/worldgen/sidequests/index.json"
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
			if arr.is_empty():
				var ng: Dictionary = _read(TABLES).get("name_generator", {})
				return markov_name(rng, _corpus(names, ng), ng) if kind in ng.get("kinds", []) else ""
			return str(_pick(rng, arr))


## Training words for the name generator: the names.json lists named in name_generator.corpus ("town" = all
## prefix+suffix pairs). Only CC-licensed names go in, so every generated name is derived from them.
static func _corpus(names: Dictionary, ng: Dictionary) -> Array:
	var out: Array = []
	for key in ng.get("corpus", ["person_given"]):
		if key == "town":
			for a in names.get("town_prefix", []):
				for b in names.get("town_suffix", []):
					out.append(str(a) + str(b))
		else:
			out.append_array(names.get(key, []))
	return out


## Seeded character-level Markov chain (order n) over `corpus`; returns a capitalised word of min_len..max_len
## letters that is not itself in the corpus, or "" if none is found in 30 tries.
static func markov_name(rng: RandomNumberGenerator, corpus: Array, ng: Dictionary) -> String:
	var n := int(ng.get("order", 2))
	var lo := int(ng.get("min_len", 4))
	var hi := int(ng.get("max_len", 10))
	var chain := {}
	var known := {}
	var letters := RegEx.create_from_string("[^a-z]")
	for w in corpus:
		var clean := letters.sub(str(w).to_lower(), "", true)
		if clean == "":
			continue
		var word := "^".repeat(n) + clean + "$"
		known[clean] = true
		for i in word.length() - n:
			var k := word.substr(i, n)
			if not chain.has(k):
				chain[k] = []
			chain[k].append(word[i + n])
	if chain.is_empty():
		return ""
	for attempt in 30:
		var out := ""
		var state := "^".repeat(n)
		while out.length() <= hi:
			var nxt: Array = chain.get(state, [])
			if nxt.is_empty():
				break
			var c: String = nxt[rng.randi_range(0, nxt.size() - 1)]
			if c == "$":
				break
			out += c
			state = (state + c).substr(1)
		if out.length() >= lo and out.length() <= hi and not known.has(out):
			return out.capitalize()
	return ""


static func _id(s: String) -> String:
	return s.to_lower().replace(" ", "_").replace("'", "")


## Everything the generator makes, in memory. Settings missing a key fall back to tables.json "defaults".
static func generate(settings: Dictionary) -> Dictionary:
	var t := _read(TABLES)
	var cpal: Dictionary = _read(CULTURES).get("palettes", {})
	var names := _read(NAMES)
	var s := default_settings()
	s.merge(migrate_settings(settings), true)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(s["seed"])
	var size: Dictionary = t.get("map_sizes", {}).get(str(s["map_size"]), {"regions": 6, "grid": 4})
	var grid: int = int(size.get("grid", 4))
	var n_regions: int = clampi(maxi(int(s["regions"]) if int(s["regions"]) > 0 else int(size.get("regions", 6)), int(s.get("nations", 1))), 1, grid * grid)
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
	# Nations: contiguous groups of regions, grown by a seeded multi-source flood fill.
	var n_nations: int = clampi(int(s.get("nations", 1)), 1, cells.size())
	var cell_nation := {}
	var frontier: Array = []
	var seeds: Array = cells.duplicate()
	for i in n_nations:
		# Spread capitals: each new seed is the cell farthest from the ones already chosen.
		var best: Vector2i = seeds[rng.randi_range(0, seeds.size() - 1)]
		if i > 0:
			var bd := -1
			for c in seeds:
				var md := 1 << 20
				for q in cell_nation:
					md = mini(md, absi(c.x - q.x) + absi(c.y - q.y))
				if md > bd:
					bd = md
					best = c
		seeds.erase(best)
		cell_nation[best] = "n%d" % (i + 1)
		frontier.append(best)
	while not frontier.is_empty():
		var f: Vector2i = frontier.pop_at(rng.randi_range(0, frontier.size() - 1))
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if (f + d) in cells and not cell_nation.has(f + d):
				cell_nation[f + d] = cell_nation[f]
				frontier.append(f + d)
	# Biomes: weighted pick among the allowed data/biomes.json keys; each maps to a terrain rule.
	var b2t: Dictionary = t.get("biome_terrain", {})
	var bw := {}
	var allowed: Dictionary = s.get("biomes", {})
	for bk in (allowed if not allowed.is_empty() else b2t):
		var wgt := int(allowed.get(bk, 1)) if not allowed.is_empty() else 1
		if wgt > 0 and t["terrains"].has(str(b2t.get(bk, bk))):
			bw[bk] = {"weight": wgt}
	if bw.is_empty():
		for tk in t["terrains"]:
			bw[tk] = {"weight": 1}
	var regions := {}
	var cell_region := {}
	for i in cells.size():
		var cul: String = cult_ids[i % cult_ids.size()] if i < cult_ids.size() else _pick(rng, cult_ids)
		var biome := _weighted(rng, bw)
		var tid: String = str(b2t.get(biome, biome))
		var tr: Dictionary = t["terrains"][tid]
		var rname := _unique_name(rng, cpal.get(cultures[cul]["palette"], {}), used, "region", names)
		var rid := "r%d" % (i + 1)
		cell_region[cells[i]] = rid
		regions[rid] = {"name": rname, "culture": cul, "nation": cell_nation[cells[i]], "biome": biome, "terrain": tid,
			"climate": _pick(rng, tr["climate"]), "resources": tr["resources"].duplicate(), "subsistence": _pick(rng, tr["subsistence"]),
			"cell": [cells[i].x, cells[i].y], "danger": int(s["danger"]) + rng.randi_range(0, 2),
			"desc": PH, "draft": true}
	var nations := {}
	var ncols: Array = t.get("nation_colors", ["#808080"])
	for i in n_nations:
		var nid := "n%d" % (i + 1)
		var nreg: Array = regions.keys().filter(func(r): return regions[r]["nation"] == nid)
		nations[nid] = {"name": _unique_name(rng, {}, used, "nation", names), "regions": nreg, "capital": "",
			"color": ncols[i % ncols.size()], "culture": regions[nreg[0]]["culture"], "government": PH, "desc": PH, "draft": true}
	assign_governments(rng, s, t, nations, cultures, cpal, used, names)
	# Routes between grid neighbours (region level, kept for older tools); travel cost from both terrains.
	var routes: Array = []
	for c in cells:
		for d in [Vector2i(1, 0), Vector2i(0, 1)]:
			if cell_region.has(c + d):
				var a: String = cell_region[c]
				var b: String = cell_region[c + d]
				var cost := int(t["terrains"][regions[a]["terrain"]]["travel"]) + int(t["terrains"][regions[b]["terrain"]]["travel"])
				routes.append({"from": a, "to": b, "cost": cost, "open": true})
	# Settlements: per nation, the nation_table row's towns and villages, each in one of the nation's regions.
	var table: Array = nation_table(s, nations)
	var kinds: Dictionary = t.get("settlement_kinds", {"town": ["town", "city"], "village": ["hamlet", "village"]})
	var towns := {}
	for i in n_nations:
		var nid := "n%d" % (i + 1)
		var row: Dictionary = table[i]
		for kind in ["town", "village"]:
			for k in int(row.get(kind + "s", 0)):
				var rid: String = _pick(rng, nations[nid]["regions"])
				var reg: Dictionary = regions[rid]
				var sz_table := {}
				for sz in kinds.get(kind, []):
					if t["town_sizes"].has(sz):
						sz_table[sz] = t["town_sizes"][sz]
				var sz := _weighted(rng, sz_table if not sz_table.is_empty() else t["town_sizes"])
				var role := "waystation"
				var roles: Array = t["town_roles"].keys()
				roles.sort()
				for r in roles:
					for res in t["town_roles"][r]:
						if res in reg["resources"] and rng.randf() < 0.5:
							role = r
				var tname := _unique_name(rng, cpal.get(cultures[reg["culture"]]["palette"], {}), used, "town", names)
				var pop: Array = t["town_sizes"][sz]["pop"]
				var ttid := "t%d" % (towns.size() + 1)
				towns[ttid] = {"name": tname, "region": rid, "nation": nid, "kind": kind, "size": sz, "role": role,
					"pos": [snappedf(reg["cell"][0] + rng.randf_range(0.15, 0.85), 0.01), snappedf(reg["cell"][1] + rng.randf_range(0.15, 0.85), 0.01)],
					"population": rng.randi_range(int(pop[0]), int(pop[1])), "desc": PH, "draft": true}
				if kind == "town" and nations[nid]["capital"] == "":
					nations[nid]["capital"] = ttid
	# Every region gets a place on the map: regions without a settlement get a "site" (a named spot with a small
	# biome room and no townsfolk), so every region can be travelled to and can hold quest destinations.
	var placed := {}
	for ttid in towns:
		placed[towns[ttid]["region"]] = true
	var rids: Array = regions.keys()
	rids.sort_custom(func(a, b): return int(a.substr(1)) < int(b.substr(1)))
	for rid in rids:
		if placed.has(rid):
			continue
		var reg: Dictionary = regions[rid]
		var ttid := "t%d" % (towns.size() + 1)
		towns[ttid] = {"name": _unique_name(rng, cpal.get(cultures[reg["culture"]]["palette"], {}), used, "town", names), "region": rid,
			"nation": reg["nation"], "kind": "site", "size": "site", "role": "site",
			"pos": [snappedf(reg["cell"][0] + rng.randf_range(0.25, 0.75), 0.01), snappedf(reg["cell"][1] + rng.randf_range(0.25, 0.75), 0.01)],
			"population": 0, "desc": PH, "draft": true}
	var roads := make_roads(rng, towns, regions, t, int(s.get("road_density", 1)))
	var fac := make_factions(rng, s, t, nations, regions, cell_region, towns, roads, used, names)
	var sq := make_sidequests(rng, s, t, towns, regions, roads, fac["factions"], fac["conflicts"])
	var start_region: String = cell_region[cells[0]]
	var start_town := ""
	var settle: Array = towns.keys().filter(func(x): return towns[x].get("kind", "") != "site")
	for tid in settle:
		if towns[tid]["region"] == start_region:
			start_town = tid
			break
	if start_town == "" and not settle.is_empty():
		start_town = settle[0]
		start_region = towns[start_town]["region"]
	var camp := {"_format": 2, "_doc": "Generated by scripts/worldgen/campaign_gen.gd. Ordinary data: edit freely. draft: true = not yet touched by the author.",
		"settings": s, "grid": grid, "cultures": cultures, "nations": nations, "regions": regions, "routes": routes, "towns": towns,
		"roads": roads, "factions": fac["factions"], "conflicts": fac["conflicts"], "sidequests": sq, "start": {"region": start_region, "town": start_town}}
	camp["people"] = WorldgenPeople.make(rng, s, t, camp, used, names)   # townsfolk + companions; sets sidequest "giver"
	WorldgenPlay.plan_quests(rng, s, t, camp)   # sites, fights, rewards; the main story slot
	return camp


## Factions and their esteem. One government per nation, then `factions` more spread over regions by kind weight.
## Esteem (symmetric, -100..100) comes only from tables.json "esteem" rules; goals and secrets come from the
## (owner-filled) faction_goals / faction_secrets tables, else [PLACEHOLDER].
static func make_factions(rng: RandomNumberGenerator, s: Dictionary, t: Dictionary, nations: Dictionary, regions: Dictionary,
		cell_region: Dictionary, towns: Dictionary, roads: Array, used: Dictionary, names: Dictionary) -> Dictionary:
	var kinds: Dictionary = t.get("faction_kinds", {})
	var er: Dictionary = t.get("esteem", {})
	var facs := {}
	var mk := func(kind: String, nid: String, rid: String) -> void:
		var fid := "f%d" % (facs.size() + 1)
		var fname := _unique_name(rng, {}, used, "faction", names)
		if not fname.begins_with("[PLACEHOLDER"):
			fname += " " + kind.capitalize()
		facs[fid] = {"name": fname, "kind": kind, "nation": nid, "region": rid,
			"goal": _pick_ph(rng, t.get("faction_goals", [])), "secret": _pick_ph(rng, t.get("faction_secrets", [])),
			"esteem": {}, "desc": PH, "draft": true}
	for nid in nations:
		if kinds.has("government"):
			mk.call("government", nid, str(nations[nid]["regions"][0]))
	var wk := {}
	for k in kinds:
		if kinds[k] is Dictionary and kinds[k].get("per", "") == "" and int(kinds[k].get("weight", 0)) > 0:
			wk[k] = kinds[k]
	if not wk.is_empty():
		var nids: Array = nations.keys()
		for i in int(s.get("factions", 0)):
			var rid: String = _pick(rng, nations[nids[i % nids.size()]]["regions"])   # spread over nations
			mk.call(_weighted(rng, wk), regions[rid]["nation"], rid)
	# Which nations touch, and how many roads join each pair of regions.
	var border := {}
	var rlink := {}
	for c in cell_region:
		for d in [Vector2i(1, 0), Vector2i(0, 1)]:
			if cell_region.has(c + d):
				var na: String = regions[cell_region[c]]["nation"]
				var nb: String = regions[cell_region[c + d]]["nation"]
				if na != nb:
					border[na + ">" + nb] = true
					border[nb + ">" + na] = true
	for rd in roads:
		var ra: String = towns[rd["from"]]["region"]
		var rb: String = towns[rd["to"]]["region"]
		rlink[ra + ">" + rb] = int(rlink.get(ra + ">" + rb, 0)) + 1
		if ra != rb:
			rlink[rb + ">" + ra] = int(rlink.get(rb + ">" + ra, 0)) + 1
	var noise_t: Array = er.get("intrigue_noise", [10])
	var noise: int = int(noise_t[clampi(int(s.get("intrigue", 1)), 0, noise_t.size() - 1)])
	var ids: Array = facs.keys()
	var conflicts: Array = []
	for i in ids.size():
		for j in range(i + 1, ids.size()):
			var a: Dictionary = facs[ids[i]]
			var b: Dictionary = facs[ids[j]]
			var e := int(er.get("base", 0))
			if a["nation"] == b["nation"]:
				e += int(er.get("same_nation", 0))
			elif border.has(a["nation"] + ">" + b["nation"]):
				e += int(er.get("bordering_nations", 0))
			e += government_distance(t, nations.get(a["nation"], {}), nations.get(b["nation"], {})) * int(er.get("government_step", 0))
			if b["kind"] in kinds.get(a["kind"], {}).get("rivals", []) or a["kind"] in kinds.get(b["kind"], {}).get("rivals", []):
				e += int(er.get("rival_kinds", 0))
			e += mini(int(er.get("shared_road_cap", 0)), int(rlink.get(a["region"] + ">" + b["region"], 0)) * int(er.get("shared_road", 0)))
			e = clampi(e + rng.randi_range(-noise, noise), -100, 100)
			a["esteem"][ids[j]] = e
			b["esteem"][ids[i]] = e
			if e <= int(er.get("hook_below", -40)):
				conflicts.append({"a": ids[i], "b": ids[j], "esteem": e, "region": a["region"] if rng.randf() < 0.5 else b["region"]})
	return {"factions": facs, "conflicts": conflicts}


## Sidequests from the CC BY-SA one-page adventure library (data/worldgen/sidequests/index.json), bound to a
## generated town, faction(s), quest shape and road destination. Only structure and references are generated;
## the source text stays in its file, and stage text is [PLACEHOLDER] for the author's adaptation.
static func make_sidequests(rng: RandomNumberGenerator, s: Dictionary, t: Dictionary, towns: Dictionary, regions: Dictionary, roads: Array,
		facs: Dictionary, conflicts: Array) -> Array:
	var cfg: Dictionary = t.get("sidequests", {})
	var shapes := {}
	for k in t.get("quest_shapes", {}):
		if t["quest_shapes"][k] is Dictionary:
			shapes[k] = t["quest_shapes"][k]
	var lib: Dictionary = _read(SQ_INDEX).get("entries", {})
	# Structured entries (status "structured": shape, biomes, level, monsters... already extracted verbatim) come
	# first; other usable entries (use_status) are the fallback, bound to a weighted quest shape.
	var structured: Array = []
	var pool: Array = []
	for eid in lib:
		if not lib[eid] is Dictionary:
			continue
		var st: Dictionary = lib[eid].get("structured", {})
		if lib[eid].get("status", "") == "structured" and not st.get("shape", []).is_empty() and not st.get("biomes", []).is_empty():
			structured.append(eid)
		elif str(lib[eid].get("status", "")) in cfg.get("use_status", ["raw"]) and lib[eid].get("status", "") != "structured":
			pool.append(eid)
	structured.sort()
	pool.sort()
	var out: Array = []
	if (pool.is_empty() and structured.is_empty()) or shapes.is_empty():
		return out
	var uses := {}   # entry id -> [quest index...] made from it
	var all_c: Array = structured + pool
	var lvl := int(s.get("start_level", 1))
	var dens := int(s.get("sidequest_density", 1))
	var mon_tags := WorldgenMonsters.biome_tags()
	for tid in towns:
		var town: Dictionary = towns[tid]
		var biome: String = str(regions.get(town["region"], {}).get("biome", ""))
		var n := roundi(dens * float(cfg.get("per_size", {}).get(town["size"], 0)))
		var near: Array = []
		for rd in roads:
			if rd["from"] == tid:
				near.append(rd["to"])
			elif rd["to"] == tid:
				near.append(rd["from"])
		var local_conf: Array = conflicts.filter(func(c): return c["region"] == town["region"])
		var nat_facs: Array = facs.keys().filter(func(f): return facs[f]["nation"] == town["nation"])
		for k in n:
			# Every library source is used once before any is used twice: draw among the least-used entries,
			# weighted by fit (structured, biome, level band; tables.json sidequests.fit).
			var least := 1 << 30
			for e in all_c:
				least = mini(least, (uses.get(e, []) as Array).size())
			var cands := {}
			for e in all_c:
				if (uses.get(e, []) as Array).size() == least:
					cands[e] = {"weight": sidequest_fit(lib[e], biome, lvl, cfg)}
			if cands.is_empty():
				continue
			var eid := _weighted(rng, cands)
			var prev: Array = uses.get(eid, [])
			var st: Dictionary = lib[eid].get("structured", {})
			var shp: Array = st.get("shape", []).filter(func(x): return shapes.has(x))
			var mons: Array = []
			var taken := {}
			for m in st.get("monsters", []):
				if str(m.get("srd_id", "")) != "":
					# unit = SRD stat block (a stand-in when "standin"); ability / item = flavour added to that unit
					var unit := str(m["srd_id"])
					if not prev.is_empty():   # a repeat: a different SRD monster of similar CR from this biome
						unit = WorldgenMonsters.similar(rng, unit, biome, mon_tags, taken)
					taken[unit] = true
					mons.append({"unit": unit, "name": str(m.get("name_in_text", "")) if prev.is_empty() else "", "standin": bool(m.get("standin", false)),
						"ability": str(m.get("ability", "")) if prev.is_empty() else "", "item": str(m.get("item", "")) if prev.is_empty() else ""})
			# A repeat goes somewhere else: a destination none of the earlier quests from this source used.
			var dests: Array = near.duplicate() if not near.is_empty() else [tid]
			var fresh_d: Array = dests.filter(func(d): return not prev.any(func(i): return out[i]["destination"] == d or out[i]["town"] == d))
			var dest: String = _pick(rng, fresh_d if not fresh_d.is_empty() else dests)
			var q := {"id": "q%d" % (out.size() + 1), "town": tid, "shape": _pick(rng, shp) if not shp.is_empty() else _weighted(rng, shapes),
				"source": eid, "structured": not st.is_empty(), "source_title": str(lib[eid].get("title", "")),
				"license": str(lib[eid].get("license", "")), "authors": lib[eid].get("authors", []), "monsters": mons,
				"giver_faction": "", "target_faction": "",
				"destination": dest, "repeat": prev.size(), "text": PH, "draft": true}
			if not local_conf.is_empty() and rng.randf() < float(cfg.get("conflict_chance", 0.5)):
				var c: Dictionary = _pick(rng, local_conf)
				var flip := rng.randf() < 0.5
				q["giver_faction"] = c["b"] if flip else c["a"]
				q["target_faction"] = c["a"] if flip else c["b"]
			elif not nat_facs.is_empty():
				q["giver_faction"] = _pick(rng, nat_facs)
			out.append(q)
			uses[eid] = prev + [out.size() - 1]
	return out


## How well a library entry fits a town (the weight it is drawn with): tables.json sidequests "fit" gives the
## points for being structured, matching the region's biome and reaching the party's level band; raw entries
## get "raw". Never 0, so every entry is drawn before any repeats.
static func sidequest_fit(e: Dictionary, biome: String, lvl: int, cfg: Dictionary) -> int:
	var f: Dictionary = cfg.get("fit", {})
	var st: Dictionary = e.get("structured", {})
	if st.is_empty():
		return maxi(1, int(f.get("raw", 1)))
	var w := int(f.get("structured", 2))
	if biome in st.get("biomes", []):
		w += int(f.get("biome", 6))
	var lv: Array = st.get("level", [1, 20])
	if int(lv[0]) <= lvl + int(cfg.get("level_slack", 4)) and int(lv[1]) >= lvl:
		w += int(f.get("level", 3))
	return maxi(1, w)


## Generated faction id in data/factions.json.
static func faction_id(cid: String, fid: String) -> String:
	return "gen_%s_%s" % [_id(cid), fid]


## Culture alignment: each nation takes a cell of tables.json governments (order x power axis) and gets a leader
## whose ability scores (from the ruleset's npc_scores) lean on that cell's strengths and away from its weaknesses.
static func assign_governments(rng: RandomNumberGenerator, s: Dictionary, t: Dictionary, nations: Dictionary,
		cultures: Dictionary, cpal: Dictionary, used: Dictionary, names: Dictionary) -> void:
	var g: Dictionary = t.get("governments", {})
	var cells: Array = []
	for o in g.get("order", []):
		for pw in g.get("power", []):
			cells.append([o, pw])
	if cells.is_empty():
		return
	for i in range(cells.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = cells[i]
		cells[i] = cells[j]
		cells[j] = tmp
	var rs := Ruleset.active()
	var all_stats: Array = Array(rs.stats())
	var nids: Array = nations.keys()
	for i in nids.size():
		var nat: Dictionary = nations[nids[i]]
		var cell: Array = cells[i % cells.size()]
		var o: String = cell[0]
		var pw: String = cell[1]
		nat["alignment"] = {"order": o, "power": pw}
		nat["government"] = str(g.get("grid", {}).get(o + "_" + pw, PH))
		var prio: Array = []
		for st in g.get("stat_priority", {}).get(o, []) + g.get("stat_priority", {}).get(pw, []):
			if not st in prio and st in all_stats:
				prio.append(st)
		var weak: Array = []
		for st in g.get("weak_stats", {}).get(o, []) + g.get("weak_stats", {}).get(pw, []):
			if not st in prio and not st in weak and st in all_stats:
				weak.append(st)
		var mid: Array = all_stats.filter(func(x): return not x in prio and not x in weak)
		for k in range(mid.size() - 1, 0, -1):
			var j := rng.randi_range(0, k)
			var tmp = mid[k]
			mid[k] = mid[j]
			mid[j] = tmp
		var order: Array = prio + mid + weak
		var cls_pool: Array = g.get("leader_classes", {}).get(pw, [])
		nat["leader"] = {"name": _unique_name(rng, cpal.get(cultures.get(nat["culture"], {}).get("palette", ""), {}), used, "person", names),
			"class": _pick_ph(rng, cls_pool), "level": int(s.get("start_level", 1)) + int(g.get("leader_level_bonus", 0)),
			"stats": rs.npc_scores(rng, order), "strengths": order.slice(0, 2), "weaknesses": order.slice(order.size() - 1),
			"desc": PH, "draft": true}


## Grid distance between two nations' government cells (0 if either has none).
static func government_distance(t: Dictionary, a: Dictionary, b: Dictionary) -> int:
	var g: Dictionary = t.get("governments", {})
	if not a.has("alignment") or not b.has("alignment"):
		return 0
	return absi(g.get("order", []).find(a["alignment"]["order"]) - g.get("order", []).find(b["alignment"]["order"])) \
		+ absi(g.get("power", []).find(a["alignment"]["power"]) - g.get("power", []).find(b["alignment"]["power"]))


## Older settings (before nations): town_density -> one town and town_density villages per nation; fills missing
## rows with 1 town + 2 villages. Always returns exactly one row per nation.
static func migrate_settings(s: Dictionary) -> Dictionary:
	var out := s.duplicate(true)
	if not out.has("nations") and out.has("town_density"):   # saved before nations existed
		out["nations"] = 1
	if not out.has("nation_table") or not out["nation_table"] is Array:
		out["nation_table"] = []
	return out


static func nation_table(s: Dictionary, nations: Dictionary = {}) -> Array:
	var n: int = maxi(1, nations.size() if not nations.is_empty() else int(s.get("nations", 1)))
	var rows: Array = (s.get("nation_table", []) as Array).duplicate(true)
	var dens := int(s.get("town_density", 2))
	while rows.size() < n:
		rows.append({"towns": 1, "villages": maxi(1, dens)})
	rows.resize(n)
	return rows


## A seeded random nation table (the form's "Randomise" button): 1-3 towns, 1-4 villages each.
static func random_nation_table(seed_v: int, n: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var rows: Array = []
	for i in n:
		rows.append({"towns": rng.randi_range(1, 3), "villages": rng.randi_range(1, 4)})
	return rows


## Road graph between settlements: a minimum spanning tree (Prim, by distance) so every settlement is reachable,
## plus extra edges to each settlement's nearest neighbours with chance road.extra_edge_chance[density].
## cost = distance * cost_per_cell * mean terrain travel of the two ends (+ border_cost if it crosses nations).
static func make_roads(rng: RandomNumberGenerator, towns: Dictionary, regions: Dictionary, t: Dictionary, density: int) -> Array:
	var rd: Dictionary = t.get("road", {})
	var ids: Array = towns.keys()
	var roads: Array = []
	if ids.size() < 2:
		return roads
	var have := {}
	var add := func(a: String, b: String) -> void:
		var key := a + ">" + b if a < b else b + ">" + a
		if have.has(key):
			return
		have[key] = true
		var dist := _tpos(towns[a]).distance_to(_tpos(towns[b]))
		var ta: Dictionary = t["terrains"].get(regions[towns[a]["region"]]["terrain"], {})
		var tb: Dictionary = t["terrains"].get(regions[towns[b]["region"]]["terrain"], {})
		var cross: bool = towns[a]["nation"] != towns[b]["nation"]
		var cost := maxi(1, roundi(dist * float(rd.get("cost_per_cell", 1.0)) * (float(ta.get("travel", 1)) + float(tb.get("travel", 1))) / 2.0)
			+ (int(rd.get("border_cost", 0)) if cross else 0))
		roads.append({"from": a, "to": b, "dist": snappedf(dist, 0.01), "cost": cost, "border": cross, "open": true})
	var inside := {ids[0]: true}
	while inside.size() < ids.size():
		var best := [INF, "", ""]
		for a in inside:
			for b in ids:
				if not inside.has(b):
					var d := _tpos(towns[a]).distance_to(_tpos(towns[b]))
					if d < best[0]:
						best = [d, a, b]
		add.call(best[1], best[2])
		inside[best[2]] = true
	var chances: Array = rd.get("extra_edge_chance", [0.0, 0.2, 0.4, 0.7])
	var chance: float = float(chances[clampi(density, 0, chances.size() - 1)])
	for a in ids:
		var near: Array = ids.filter(func(b): return b != a)
		near.sort_custom(func(x, y): return _tpos(towns[a]).distance_to(_tpos(towns[x])) < _tpos(towns[a]).distance_to(_tpos(towns[y])))
		for b in near.slice(0, int(rd.get("neighbours", 3))):
			if rng.randf() < chance:
				add.call(a, b)
	return roads


static func _tpos(town: Dictionary) -> Vector2:
	var p: Array = town.get("pos", [0.5, 0.5])
	return Vector2(float(p[0]), float(p[1]))


static func summary(camp: Dictionary) -> String:
	var sizes := {}
	for tid in camp.get("towns", {}):
		var sz: String = camp["towns"][tid]["size"]
		sizes[sz] = int(sizes.get(sz, 0)) + 1
	var kinds := {}
	for tid in camp.get("towns", {}):
		var kd: String = str(camp["towns"][tid].get("kind", "town"))
		kinds[kd] = int(kinds.get(kd, 0)) + 1
	return "Seed %s: %d nation(s), %d culture(s), %d region(s), %d road(s), %d town(s) + %d village(s) + %d site(s) %s. Start: %s.\nFactions: %d, conflicts (sidequest hooks): %d, sidequests: %d, people: %d." % [
		str(camp.get("settings", {}).get("seed", "?")), camp.get("nations", {}).size(), camp.get("cultures", {}).size(), camp.get("regions", {}).size(),
		camp.get("roads", []).size(), int(kinds.get("town", 0)), int(kinds.get("village", 0)), int(kinds.get("site", 0)), str(sizes),
		str(camp.get("towns", {}).get(camp.get("start", {}).get("town", ""), {}).get("name", "?")),
		camp.get("factions", {}).size(), camp.get("conflicts", []).size(), camp.get("sidequests", []).size(), camp.get("people", {}).size()]


## A small picture for the preview: regions in their terrain colour, nation borders in the nation colour,
## roads as grey lines (red if they cross a border), towns as large dots and villages as small ones.
static func preview_image(camp: Dictionary, px := 48) -> Image:
	var t := _read(TABLES)
	var g: int = int(camp.get("grid", 4))
	var img := Image.create(g * px, g * px, false, Image.FORMAT_RGB8)
	img.fill(Color("#1c1c22"))
	var regs: Dictionary = camp.get("regions", {})
	var by_cell := {}
	for rid in regs:
		by_cell[Vector2i(int(regs[rid]["cell"][0]), int(regs[rid]["cell"][1]))] = rid
	for rid in regs:
		var r: Dictionary = regs[rid]
		var c := Vector2i(int(r["cell"][0]), int(r["cell"][1]))
		var col := Color(str(t["terrains"].get(r["terrain"], {}).get("color", "#888888")))
		var ncol := Color(str(camp.get("nations", {}).get(str(r.get("nation", "")), {}).get("color", "#000000")))
		img.fill_rect(Rect2i(c.x * px, c.y * px, px, px), col.lerp(ncol, 0.15))
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var other: String = by_cell.get(c + d, "")
			if other == "" or regs[other].get("nation", "") != r.get("nation", ""):
				var rect := Rect2i(c.x * px + (px - 3 if d.x > 0 else 0), c.y * px + (px - 3 if d.y > 0 else 0),
					3 if d.x != 0 else px, 3 if d.y != 0 else px)
				img.fill_rect(rect, ncol)
	var towns: Dictionary = camp.get("towns", {})
	for rd in camp.get("roads", []):
		var a := _tpos(towns.get(rd["from"], {})) * px
		var b := _tpos(towns.get(rd["to"], {})) * px
		var steps := maxi(1, int(a.distance_to(b)))
		for k in steps + 1:
			var q := a.lerp(b, float(k) / steps)
			img.set_pixelv(Vector2i(clampi(int(q.x), 0, g * px - 1), clampi(int(q.y), 0, g * px - 1)), Color("#d06060") if rd.get("border", false) else Color("#c8c8c8"))
	for tid in towns:
		var q := _tpos(towns[tid]) * px
		var sz := 5 if towns[tid].get("kind", "town") == "town" else 3
		img.fill_rect(Rect2i(int(q.x) - sz / 2, int(q.y) - sz / 2, sz, sz), Color.WHITE)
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
	WorldgenPlay.shops(camp, id)   # data/shops.json; sets the shopkeepers' "shop" before world.json is written
	_write_json(world_path, camp)
	var advs := _read(ADVENTURES)
	var s: Dictionary = camp.get("settings", {})
	var start_town: String = camp.get("towns", {}).get(camp.get("start", {}).get("town", ""), {}).get("name", "")
	advs["gen_" + id] = {"name": "[PLACEHOLDER] Generated campaign %s" % id,
		"desc": "[PLACEHOLDER] (seed %s, start town %s)" % [str(s.get("seed", "")), start_town],
		"room": map_room(id), "spawn": "start", "level": int(s.get("start_level", 1)), "world_map": map_room(id),
		"rooms": [map_room(id)] + camp.get("towns", {}).keys().map(func(t): return town_room(id, t)),
		"flags": {"chapter": 1, "campaign_gen": id}, "generated": "res://data/campaigns/%s/world.json" % id}
	WorldgenPlay.clear_files(id)
	WorldgenPlay.units(camp, id)
	WorldgenPlay.adventure(camp, id, advs["gen_" + id])   # the playable layer: start at camp, townsfolk, quests...
	_write_json(ADVENTURES, advs)
	# Generated factions join data/factions.json (replacing this campaign's earlier ones) so prices, dialogue
	# conditions ("faction_gen_<id>_f1 >= 10") and combat hostility use them; "esteem" drives Factions.add ripples.
	var fj := _read(FACTIONS)
	for k in fj.keys():
		if str(k).begins_with("gen_%s_" % id):
			fj.erase(k)
	var er: Dictionary = _read(TABLES).get("esteem", {})
	var gf: Dictionary = camp.get("factions", {})
	for fid in gf:
		var est := {}
		for o in gf[fid].get("esteem", {}):
			est[faction_id(id, o)] = int(gf[fid]["esteem"][o])
		fj[faction_id(id, fid)] = {"name": gf[fid]["name"], "default_affinity": 0, "hostile_below": int(er.get("hostile_below", -10)),
			"friendly_above": int(er.get("friendly_above", 10)), "price_mod": er.get("price_mod", {"hostile": 0.25, "neutral": 0.0, "friendly": -0.1}).duplicate(),
			"esteem": est, "generated": id}
	_write_json(FACTIONS, fj)
	# Sidequests join data/quests.json as gen_<id>_qN (flag quest_gen_<id>_qN); the name is the source entry's
	# title (CC BY-SA, credited via "source"/"authors"); stage text stays [PLACEHOLDER].
	var qj := _read(QUESTS)
	for k in qj.keys():
		if str(k).begins_with("gen_%s_" % id):
			qj.erase(k)
	var shapes: Dictionary = _read(TABLES).get("quest_shapes", {})
	for q in camp.get("sidequests", []):
		var qid := "gen_%s_%s" % [id, q["id"]]
		var stages := {}
		for st in shapes.get(q["shape"], {}).get("stages", ["1", "99", "-1"]):
			stages[str(st)] = PH
		qj[qid] = {"name": "%s [adapt: %s]" % [PH, q["source_title"]], "flag": "quest_" + qid, "stages": stages,
			"source": q["source"], "license": q["license"], "authors": q["authors"], "shape": q["shape"], "monsters": q.get("monsters", []),
			"credit": "Adapted from \"%s\" by %s (%s), data/worldgen/sidequests/index.json %s" % [q["source_title"], ", ".join(q["authors"]), q["license"], q["source"]],
			"giver_faction": faction_id(id, q["giver_faction"]) if q["giver_faction"] != "" else "",
			"target_faction": faction_id(id, q["target_faction"]) if q["target_faction"] != "" else "", "generated": id}
	WorldgenPlay.quests(camp, id, qj)
	_write_json(QUESTS, qj)
	_remove_stale_rooms(id, advs["gen_" + id]["rooms"])
	return [world_path, ADVENTURES, FACTIONS, QUESTS, WorldgenPlay.UNITS, WorldgenPlay.SHOPS]


## Deletes this campaign's generated rooms that the new world no longer has (fewer settlements after a
## regenerate). Only names the builder makes: gen_<id>_map / _t<N> / _q<N> / _road_<biome>.
static func _remove_stale_rooms(id: String, keep: Array) -> void:
	var re := RegEx.create_from_string("^gen_%s_(map|t\\d+|q\\d+|road_[a-z_]+)\\.tscn$" % id)
	for f in DirAccess.get_files_at("res://rooms"):
		if re.search(f) and not f.get_basename() in keep:
			DirAccess.remove_absolute(ProjectSettings.globalize_path("res://rooms/" + f))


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
	var nations: Dictionary = w.get("nations", {})
	if not nations.is_empty():
		for rid in regions:
			if not nations.has(str(regions[rid].get("nation", ""))):
				p.append("%s: region %s has unknown nation '%s'" % [path, rid, regions[rid].get("nation", "")])
		for nid in nations:
			var cap := str(nations[nid].get("capital", ""))
			if cap != "" and not w.get("towns", {}).has(cap):
				p.append("%s: nation %s has unknown capital '%s'" % [path, nid, cap])
			var lc := str(nations[nid].get("leader", {}).get("class", ""))
			if lc != "" and lc != PH and not GameData.table("classes").has(lc):
				p.append("%s: nation %s leader has unknown class '%s'" % [path, nid, lc])
	for r in w.get("roads", []):
		if not w.get("towns", {}).has(str(r.get("from", ""))) or not w.get("towns", {}).has(str(r.get("to", ""))):
			p.append("%s: road %s -> %s names an unknown settlement" % [path, r.get("from", ""), r.get("to", "")])
	var gf: Dictionary = w.get("factions", {})
	for fid in gf:
		if not nations.is_empty() and not nations.has(str(gf[fid].get("nation", ""))):
			p.append("%s: faction %s has unknown nation '%s'" % [path, fid, gf[fid].get("nation", "")])
		if not regions.has(str(gf[fid].get("region", ""))):
			p.append("%s: faction %s has unknown region '%s'" % [path, fid, gf[fid].get("region", "")])
	for c in w.get("conflicts", []):
		if not gf.has(str(c.get("a", ""))) or not gf.has(str(c.get("b", ""))):
			p.append("%s: conflict %s / %s names an unknown faction" % [path, c.get("a", ""), c.get("b", "")])
	var lib: Dictionary = _read(SQ_INDEX).get("entries", {})
	for q in w.get("sidequests", []):
		if not w.get("towns", {}).has(str(q.get("town", ""))) or not w.get("towns", {}).has(str(q.get("destination", ""))):
			p.append("%s: sidequest %s names an unknown town" % [path, q.get("id", "")])
		if not lib.has(str(q.get("source", ""))):
			p.append("%s: sidequest %s has unknown source '%s'" % [path, q.get("id", ""), q.get("source", "")])
		for fk in ["giver_faction", "target_faction"]:
			if str(q.get(fk, "")) != "" and not gf.has(str(q[fk])):
				p.append("%s: sidequest %s has unknown %s '%s'" % [path, q.get("id", ""), fk, q[fk]])
	var cid := path.get_base_dir().get_file()
	var units := GameData.table("units")
	var ppl: Dictionary = w.get("people", {})
	for pid in ppl:
		var pp: Dictionary = ppl[pid]
		if str(pp.get("town", "")) != "" and not w.get("towns", {}).has(str(pp["town"])):
			p.append("%s: person %s has unknown town '%s'" % [path, pid, pp["town"]])
		if str(pp.get("faction", "")) != "" and not gf.has(str(pp["faction"])):
			p.append("%s: person %s has unknown faction '%s'" % [path, pid, pp["faction"]])
		if pp.has("class") and not GameData.table("classes").has(str(pp["class"])):
			p.append("%s: person %s has unknown class '%s'" % [path, pid, pp["class"]])
		elif not pp.has("class") and not units.has(str(pp.get("unit", ""))):
			p.append("%s: person %s has unknown stat block '%s'" % [path, pid, pp.get("unit", "")])
		if str(pp.get("shop", "")) != "" and not GameData.table("shops").has(str(pp["shop"])):
			p.append("%s: person %s runs unknown shop '%s' (regenerate)" % [path, pid, pp["shop"]])
		if not units.has(WorldgenPeople.unit_id(cid, pid)):
			p.append("%s: person %s has no unit %s in data/units.json (regenerate)" % [path, pid, WorldgenPeople.unit_id(cid, pid)])
	for q in w.get("sidequests", []):
		if q.has("site"):
			for fu in q["site"].get("fight", []):
				if not units.has(str(fu)):
					p.append("%s: sidequest %s site foe '%s' not in data/units.json" % [path, q.get("id", ""), fu])
			if not FileAccess.file_exists("res://rooms/%s.tscn" % WorldgenPlay.quest_room(cid, str(q.get("id", "")))):
				p.append("%s: sidequest %s has no site room (run tools/build_campaign_rooms.tscn -- %s)" % [path, q.get("id", ""), cid])
			var ri: String = str(q.get("reward", {}).get("item", ""))
			if ri != "" and not GameData.table("items").has(ri):
				p.append("%s: sidequest %s reward item '%s' not in data/items.json" % [path, q.get("id", ""), ri])
		if str(q.get("giver", "")) != "" and not ppl.has(str(q["giver"])):
			p.append("%s: sidequest %s has unknown giver '%s'" % [path, q.get("id", ""), q["giver"]])
	for uid in units:
		var npc = units[uid].get("npc", {}) if units[uid] is Dictionary else {}
		if npc is Dictionary and str(npc.get("campaign", "")) == cid and not ppl.has(str(npc.get("id", ""))):
			p.append("data/units.json %s: npc %s isn't a person in %s" % [uid, npc.get("id", ""), path])
	for b in WorldgenPlay.road_biomes(w):
		if not FileAccess.file_exists("res://rooms/%s.tscn" % WorldgenTravel.road_room(cid, b)):
			p.append("%s: no road room rooms/%s.tscn (run tools/build_campaign_rooms.tscn -- %s)" % [path, WorldgenTravel.road_room(cid, b), cid])
	for tid in w.get("towns", {}):
		if not FileAccess.file_exists("res://rooms/%s.tscn" % town_room(cid, tid)):
			p.append("%s: town %s has no room rooms/%s.tscn (run tools/build_campaign_rooms.tscn -- %s)" % [path, tid, town_room(cid, tid), cid])
	if not w.get("towns", {}).has(str(w.get("start", {}).get("town", ""))):
		p.append("%s: start town '%s' doesn't exist" % [path, w.get("start", {}).get("town", "")])
	return p
