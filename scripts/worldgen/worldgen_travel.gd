class_name WorldgenTravel
## Road encounters while travelling the world map of a generated campaign (data/worldgen/encounters.json).
## main.take_exit() asks maybe_encounter() before following a world-map node: one roll per road leg (from the
## settlement or site last visited to the node's destination). A hit loads the destination biome's road room
## (gen_<id>_road_<biome>, built by tools/build_campaign_rooms.gd) with either a hostile group (combat starts at
## once) or one traveller (a generated person of a culture along the road who only talks; maybe a rumour pointing
## at a sidequest). The road room's way out ("@road_dest") continues to where the party was going.

static var force := ""   # tests: "hostile" / "peaceful" makes the next leg's roll hit with that kind


## Campaign id of the current adventure ("" if it isn't generated).
static func campaign() -> String:
	return str(GameState.adventure_data().get("flags", {}).get("campaign_gen", ""))


## The world.json place (town or sidequest-site id) a generated room belongs to, else "".
static func place_of(cid: String, rid: String) -> String:
	var pre := "gen_%s_" % cid
	if not rid.begins_with(pre):
		return ""
	var rest := rid.trim_prefix(pre)
	return rest if rest.begins_with("t") or rest.begins_with("q") else ""


static func road_room(cid: String, biome: String) -> String:
	return "gen_%s_road_%s" % [cid, biome]


## Called on entering a room: remembers the generated place the party is at (flag wg_at).
static func note_room(rid: String) -> void:
	var cid := campaign()
	if cid == "":
		return
	var pl := place_of(cid, rid)
	if pl != "":
		GameState.set_flag("wg_at", pl)


## Rolls for the leg to world-map node `ex`. On a hit, loads the road room and returns true (take_exit stops).
static func maybe_encounter(main, ex: Dictionary) -> bool:
	var cid := campaign()
	if cid == "" or not ex.get("map_node", false):
		return false
	var from := str(GameState.get_flag("wg_at", ""))
	var dest_room := str(ex.get("to_room", ""))
	var to := place_of(cid, dest_room)
	if from == "" or to == "" or from == to:
		return false
	var w := WorldgenTalk.world(cid)
	var where := _place(w, to)
	var reg: Dictionary = w.get("regions", {}).get(str(where.get("region", "")), {})
	var biome := str(reg.get("biome", "plains"))
	if not ResourceLoader.exists("res://rooms/%s.tscn" % road_room(cid, biome)):
		return false
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var tier := WorldgenEncounters.tier_for(int(reg.get("danger", 1)), GameState.party_level())
	var hit := WorldgenEncounters.roll(rng, biome, tier, force)
	force = ""
	if hit.is_empty():
		return false
	GameState.set_flag("wg_road_room", dest_room)
	GameState.set_flag("wg_road_spawn", str(ex.get("to_spawn", "start")))
	var n := int(GameState.get_flag("wg_road_n", 0)) + 1
	GameState.set_flag("wg_road_n", n)
	var defs: Array = []
	if hit.has("hostile"):
		var k := 0
		for g in hit["hostile"]:
			for i in maxi(1, Dice.roll(str(g.get("count", "1")))):
				defs.append({"uid": "road%d_%d" % [n, k], "id": str(g["unit"]), "faction": "enemy", "role": str(GameState.units_db.get(str(g["unit"]), {}).get("role", "aggressive")),
					"group": "road", "spawn": "foe_%d" % (k + 1)})
				k += 1
		main.hud.post(WorldgenLines.pick("encounter_hostile", "*", "%s%d" % [cid, n], {"town": str(where.get("name", ""))}, "ambush on the road"))
	else:
		var p := traveller(rng, cid, w, from, to, str(hit["peaceful"]))
		GameState.set_flag("wg_traveller", p)
		GameState.units_db[traveller_unit(cid)] = WorldgenPeople.unit_def(cid, "traveller", p, GameState.units_db, "")
		defs.append({"uid": "road%d_traveller" % n, "id": traveller_unit(cid), "faction": "neutral", "role": "hold", "dialogue": "worldgen_npc", "spawn": "traveller"})
		main.hud.post(WorldgenLines.pick("encounter_peaceful", "*", "%s%d" % [cid, n], {"town": str(where.get("name", ""))}, "a traveller on the road"))
	main.pending_units = defs
	await main.load_room(road_room(cid, biome), "start")
	if hit.has("hostile") and main.room.get_units().any(func(u): return u.faction == "enemy" and u.alive):
		main.start_combat()
	return true


static func traveller_unit(cid: String) -> String:
	return "gen_%s_traveller" % cid


static func _place(w: Dictionary, pl: String) -> Dictionary:
	if w.get("towns", {}).has(pl):
		return w["towns"][pl]
	for q in w.get("sidequests", []):
		if str(q["id"]) == pl:
			return w.get("towns", {}).get(str(q["destination"]), {})
	return {}


## A traveller met on the road: a person of the culture of one end of the leg, rolled like townsfolk.
static func traveller(rng: RandomNumberGenerator, cid: String, w: Dictionary, from: String, to: String, role: String) -> Dictionary:
	var ends: Array = [_place(w, from), _place(w, to)]
	var at: Dictionary = ends[rng.randi_range(0, 1)]
	var reg: Dictionary = w.get("regions", {}).get(str(at.get("region", "")), {})
	var cul := str(reg.get("culture", ""))
	var pal: Dictionary = CampaignGen._read(CampaignGen.CULTURES).get("palettes", {}).get(str(w.get("cultures", {}).get(cul, {}).get("palette", "")), {})
	var t := CampaignGen._read(CampaignGen.TABLES)
	var p := {"name": CampaignGen._unique_name(rng, pal, {}, "person", CampaignGen._read(CampaignGen.NAMES)), "role": "traveller", "kind": role,
		"town": "", "nation": str(reg.get("nation", "")), "region": str(at.get("region", "")), "culture": cul, "faction": "", "unit": "commoner",
		"look": WorldgenPeople.roll_look(rng, "traveller", t, CampaignGen._read(WorldgenPeople.APPEARANCE)), "attitude": 0}
	# A rumour: a sidequest not yet taken, with who gives it and where.
	if rng.randf() < float(WorldgenEncounters.data().get("rumour_chance", 0.5)):
		var open: Array = w.get("sidequests", []).filter(func(q): return int(GameState.get_flag("quest_gen_%s_%s" % [cid, q["id"]], 0)) == 0)
		if not open.is_empty():
			p["rumour"] = str(open[rng.randi_range(0, open.size() - 1)]["id"])
	return p
