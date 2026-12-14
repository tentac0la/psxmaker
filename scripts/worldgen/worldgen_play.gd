class_name WorldgenPlay
## The playable layer of a generated campaign, written by CampaignGen.write() as ordinary data
## (docs/WORLDGEN_GUIDE.md "Playing a generated world"):
##   start   the adventure begins at the roadside camp (rooms/camp.tscn) with the creator's character, no demo
##           party; adventures.json "start_event" (data/events/gen_<id>_start.json) gives the first hook (quest
##           gen_<id>_hook: reach the start settlement) and "extra_exits" adds a road from the camp to the map.
## Text comes from the line banks (WorldgenLines); generated files are named gen_<id>_* and replaced on regenerate.

const EVENTS := "res://data/events"
const UNITS := "res://data/units.json"
const SHOPS := "res://data/shops.json"
const DIALOGUE := "res://data/dialogue"
const CAMP_ROOM := "camp"
const TEMPLATES := ["clearing", "walled", "pass"]   # wild-place layouts tools/build_campaign_rooms.gd builds
const CAMP_SPAWN := "seat_1"
const CAMP_EXIT := [0.0, 5.4]   # where the road out of the camp is (the camp's fire is at the origin)


## Turns each generated sidequest into a playable one (world.json, at generation): a site by the destination
## (map position, room template), the monsters you fight there (CR-capped for the start level), the reward.
## Also the main storyline slot: placeholder beats for the owner (tables.json quest_play.main_story_beats).
static func plan_quests(rng: RandomNumberGenerator, s: Dictionary, t: Dictionary, camp: Dictionary) -> void:
	var qp: Dictionary = t.get("quest_play", {})
	var units := CampaignGen._read(UNITS)
	var tags := WorldgenMonsters.biome_tags()
	var lvl := int(s.get("start_level", 1))
	var cap := maxf(float(qp.get("cr_cap_min", 0.25)), lvl * float(qp.get("cr_cap_per_level", 0.5)))
	var templates: Array = qp.get("templates", ["clearing"])
	var budget := maxf(cap, lvl * float(qp.get("cr_budget_per_level", 0.75)))
	var rw: Dictionary = qp.get("reward", {})
	var towns: Dictionary = camp.get("towns", {})
	var grid := float(camp.get("grid", 4))
	for q in camp.get("sidequests", []):
		var dest: Dictionary = towns.get(str(q["destination"]), {})
		var biome := str(camp.get("regions", {}).get(str(dest.get("region", "")), {}).get("biome", "plains"))
		var ang := rng.randf_range(0.0, TAU)
		var dp := CampaignGen._tpos(dest)
		var pos := (dp + Vector2(cos(ang), sin(ang)) * 0.22).clamp(Vector2(0.08, 0.08), Vector2(grid - 0.08, grid - 0.08))
		var fight: Array = []
		var taken := {}
		var spent := 0.0
		for m in q.get("monsters", []):
			if fight.size() >= int(qp.get("max_monsters", 3)):
				break
			var uid := str(m.get("unit", ""))
			if not units.has(uid):
				continue
			if WorldgenMonsters.cr_of(units[uid]) > cap:
				uid = WorldgenMonsters.weaker(rng, uid, cap, biome, tags, taken)
			if uid != "" and not taken.has(uid):
				var cr := WorldgenMonsters.cr_of(units.get(uid, {}))
				if not fight.is_empty() and spent + cr > budget:
					continue
				spent += cr
				taken[uid] = true
				fight.append(uid)
		if fight.is_empty():
			for i in int(qp.get("fallback_monsters", 2)):
				var uid := WorldgenMonsters.weaker(rng, "", cap if fight.is_empty() else minf(cap, budget - spent), biome, tags, taken)
				if uid != "":
					spent += WorldgenMonsters.cr_of(units.get(uid, {}))
					taken[uid] = true
					fight.append(uid)
		var reward := {"xp": int(rw.get("xp_per_level", 100)) * lvl}
		if rng.randf() < float(rw.get("item_chance", 0.3)) and not rw.get("items", {}).is_empty():
			var it := {}
			for k in rw["items"]:
				it[k] = {"weight": int(rw["items"][k])}
			reward["item"] = CampaignGen._weighted(rng, it)
		else:
			var g: Array = rw.get("gold_per_level", [10, 30])
			reward["gold"] = rng.randi_range(int(g[0]), int(g[1])) * lvl
		q["site"] = {"pos": [snappedf(pos.x, 0.01), snappedf(pos.y, 0.01)], "biome": biome,
			"template": str(templates[rng.randi_range(0, templates.size() - 1)]), "fight": fight}
		q["reward"] = reward
	var beats: Array = []
	for b in qp.get("main_story_beats", []):
		beats.append({"beat": str(b), "text": CampaignGen.PH, "town": "", "draft": true})
	camp["main_story"] = {"_doc": "The main storyline: a data slot for the owner. Beats are placeholders (where = a town id); quest gen_<id>_main in data/quests.json has one stage per beat. Nothing starts it yet: wire it from a dialogue or event ({\"set\": {\"quest_gen_<id>_main\": 1}}).",
		"beats": beats, "draft": true}


## Removes this campaign's earlier generated events and dialogues.
static func clear_files(id: String) -> void:
	for dir in [EVENTS, DIALOGUE]:
		for f in DirAccess.get_files_at(dir):
			if f.begins_with("gen_%s_" % id) and f.ends_with(".json"):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(dir + "/" + f))


static func _town_name(camp: Dictionary, tid: String) -> String:
	return str(camp.get("towns", {}).get(tid, {}).get("name", tid))


## Fills the adventures.json entry: start at the camp, the creator's character only, the first hook.
static func adventure(camp: Dictionary, id: String, adv: Dictionary) -> void:
	var start_tid := str(camp.get("start", {}).get("town", ""))
	adv["room"] = CAMP_ROOM
	adv["spawn"] = CAMP_SPAWN
	# Never the demo party: the player's character plus the generated companions who start with them.
	var ppl: Dictionary = camp.get("people", {})
	var starters: Array = ppl.keys().filter(func(pid): return ppl[pid].get("starts_with_party", false)).map(func(pid): return WorldgenPeople.unit_id(id, pid))
	adv["companions"] = starters
	adv["roster"] = starters.duplicate()
	adv["inventory"] = {"healing_potion": 2}
	adv["rooms"] = [CAMP_ROOM] + adv.get("rooms", []) + camp.get("sidequests", []).map(func(q): return quest_room(id, str(q["id"]))) \
		+ road_biomes(camp).map(func(b): return WorldgenTravel.road_room(id, b))
	adv["start_event"] = "gen_%s_start" % id
	adv["extra_exits"] = {CAMP_ROOM: [{"pos": CAMP_EXIT, "radius": 1.2, "to_room": "@world_map", "to_spawn": "at_" + start_tid,
		"label": _town_name(camp, start_tid)}]}
	var slots := {"town": _town_name(camp, start_tid), "region": str(camp.get("regions", {}).get(str(camp.get("start", {}).get("region", "")), {}).get("name", ""))}
	CampaignGen._write_json("%s/gen_%s_start.json" % [EVENTS, id], {"trigger": "interact", "once": true, "generated": id,
		"_doc": "Generated (scripts/worldgen/worldgen_play.gd): the opening hook at the camp. Edit the line in data/worldgen/lines.json 'hook' or here.",
		"commands": [
			{"cmd": "text", "text": WorldgenLines.pick("hook", "*", id + "_hook", slots, "→ %s" % slots["town"])},
			{"cmd": "set_flag", "flag": "quest_gen_%s_hook" % id, "value": 1}]})


## Writes every generated person into data/units.json as gen_<id>_<person> (replacing this campaign's earlier ones).
static func units(camp: Dictionary, id: String) -> void:
	var uj := CampaignGen._read(UNITS)
	for k in uj.keys():
		if str(k).begins_with("gen_%s_" % id):
			uj.erase(k)
	var base := uj.duplicate()
	var ppl: Dictionary = camp.get("people", {})
	for pid in ppl:
		var fid := str(ppl[pid].get("faction", ""))
		uj[WorldgenPeople.unit_id(id, pid)] = WorldgenPeople.unit_def(id, pid, ppl[pid], base, CampaignGen.faction_id(id, fid) if fid != "" else "")
	CampaignGen._write_json(UNITS, uj)


## One shop per settlement in data/shops.json (gen_<id>_<town>), run by its shopkeeper: tables.json "shops".
## Sets the shopkeeper's "shop" in world.json people (written by CampaignGen.write afterwards).
static func shops(camp: Dictionary, id: String) -> void:
	var sh: Dictionary = CampaignGen._read(CampaignGen.TABLES).get("shops", {})
	var sj := CampaignGen._read(SHOPS)
	for k in sj.keys():
		if str(k).begins_with("gen_%s_" % id):
			sj.erase(k)
	var ppl: Dictionary = camp.get("people", {})
	for pid in ppl:
		var p: Dictionary = ppl[pid]
		if str(p.get("role", "")) != "shopkeeper" or str(p.get("town", "")) == "":
			continue
		var town: Dictionary = camp.get("towns", {}).get(str(p["town"]), {})
		var by: Dictionary = sh.get("by_role", {}).get(str(town.get("role", "")), sh.get("by_role", {}).get("waystation", {}))
		var stock: Dictionary = sh.get("always", {}).duplicate()
		stock.merge(by.get("stock", {}), true)
		var sid := shop_id(id, str(p["town"]))
		sj[sid] = {"name": "%s %s" % [town.get("name", ""), by.get("kind", "shop")], "sell_ratio": float(sh.get("sell_ratio", 0.5)), "stock": stock,
			"faction": CampaignGen.faction_id(id, str(p["faction"])) if str(p.get("faction", "")) != "" else "", "generated": id}
		p["shop"] = sid
	CampaignGen._write_json(SHOPS, sj)


static func shop_id(id: String, tid: String) -> String:
	return "gen_%s_%s" % [id, tid]


## Adds the generated quests: the hook (reach the start settlement).
static func quests(camp: Dictionary, id: String, qj: Dictionary) -> void:
	var start_tid := str(camp.get("start", {}).get("town", ""))
	var town := _town_name(camp, start_tid)
	var flag := "quest_gen_%s_hook" % id
	qj["gen_%s_hook" % id] = {"name": town, "flag": flag, "generated": id,
		"stages": {"1": WorldgenLines.pick("quest_stage_1", "*", id + "_hook1", {"town": town, "place": town}, "go to %s: the road from the camp" % town),
			"99": WorldgenLines.pick("quest_stage_99", "*", id + "_hook99", {"town": town, "place": town})},
		"auto": [{"when": "%s == 1 and visited_%s" % [flag, CampaignGen.town_room(id, start_tid)], "stage": 99}]}
	var ppl: Dictionary = camp.get("people", {})
	for q in camp.get("sidequests", []):
		var qid := "gen_%s_%s" % [id, q["id"]]
		var entry: Dictionary = qj.get(qid, {})
		var sl := quest_slots(camp, q)
		var qf := "quest_" + qid
		entry["name"] = sl["quest"]
		entry["flag"] = qf
		entry["stages"] = {"1": WorldgenLines.pick("quest_stage_1", "*", qid + "_1", sl, "go to %s by %s; defeat %s" % [sl["place"], sl["town_dest"], sl["foes"]]),
			"2": WorldgenLines.pick("quest_stage_2", "*", qid + "_2", sl, "return to %s in %s" % [sl["giver"], sl["town"]]),
			"99": WorldgenLines.pick("quest_stage_99", "*", qid + "_99", sl), "-1": CampaignGen.PH}
		entry["auto"] = [{"when": "%s == 1 and %s_cleared" % [qf, quest_room(id, str(q["id"]))], "stage": 2}]
		entry["giver"] = WorldgenPeople.unit_id(id, str(q.get("giver", ""))) if str(q.get("giver", "")) != "" else ""
		entry["reward"] = q.get("reward", {})
		entry["site_room"] = quest_room(id, str(q["id"]))
		qj[qid] = entry
	var main_stages := {}
	var ms: Array = camp.get("main_story", {}).get("beats", [])
	for i in ms.size():
		main_stages[str(i + 1)] = "%s (%s)" % [CampaignGen.PH, ms[i]["beat"]]
	main_stages["99"] = CampaignGen.PH
	qj["gen_%s_main" % id] = {"name": "%s main story" % CampaignGen.PH, "flag": "quest_gen_%s_main" % id, "stages": main_stages, "generated": id,
		"_doc": "The main storyline slot (world.json main_story). Nothing sets the flag yet: start it from a dialogue or event."}


## Biomes that get a road-encounter room: every region's biome.
static func road_biomes(camp: Dictionary) -> Array:
	var out: Array = []
	for rid in camp.get("regions", {}):
		var b := str(camp["regions"][rid].get("biome", "plains"))
		if not b in out:
			out.append(b)
	out.sort()
	return out


## Room id of a sidequest's site.
static func quest_room(id: String, qid: String) -> String:
	return "gen_%s_%s" % [id, qid]


## Slot values for a sidequest's lines: quest, giver, town (the giver's), place (the site), town_dest, foes, item.
static func quest_slots(camp: Dictionary, q: Dictionary) -> Dictionary:
	var towns: Dictionary = camp.get("towns", {})
	var units := CampaignGen._read(UNITS)
	var foes: Array = (q.get("site", {}).get("fight", []) as Array).map(func(u): return str(units.get(u, {}).get("name", u)))
	var rw: Dictionary = q.get("reward", {})
	return {"quest": str(q.get("source_title", q["id"])), "giver": str(camp.get("people", {}).get(str(q.get("giver", "")), {}).get("name", "")),
		"npc": str(camp.get("people", {}).get(str(q.get("giver", "")), {}).get("name", "")),
		"town": str(towns.get(str(q["town"]), {}).get("name", "")), "town_dest": str(towns.get(str(q["destination"]), {}).get("name", "")),
		"place": str(q.get("source_title", "")), "foes": ", ".join(foes) if not foes.is_empty() else "-",
		"faction": str(camp.get("factions", {}).get(str(q.get("giver_faction", "")), {}).get("name", "")),
		"item": str(CampaignGen._read("res://data/items.json").get(str(rw.get("item", "")), {}).get("name", ""))}


## Problems in tables.json "quest_play": reward items exist, templates are ones the builder knows.
static func validate_tables() -> Array:
	var p: Array = []
	var qp: Dictionary = CampaignGen._read(CampaignGen.TABLES).get("quest_play", {})
	var items := CampaignGen._read("res://data/items.json")
	for it in qp.get("reward", {}).get("items", {}):
		if not items.has(str(it)):
			p.append("worldgen/tables.json quest_play.reward.items: '%s' not in data/items.json" % it)
	var sh: Dictionary = CampaignGen._read(CampaignGen.TABLES).get("shops", {})
	for it in sh.get("always", {}):
		if not items.has(str(it)):
			p.append("worldgen/tables.json shops.always: '%s' not in data/items.json" % it)
	for role in sh.get("by_role", {}):
		for it in sh["by_role"][role].get("stock", {}):
			if not items.has(str(it)):
				p.append("worldgen/tables.json shops.by_role.%s: '%s' not in data/items.json" % [role, it])
	for tp in qp.get("templates", []):
		if not str(tp) in TEMPLATES:
			p.append("worldgen/tables.json quest_play.templates: '%s' is not one of %s" % [tp, TEMPLATES])
	return p
