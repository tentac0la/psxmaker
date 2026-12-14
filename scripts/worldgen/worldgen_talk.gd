class_name WorldgenTalk
## Conversations with generated people, built when you talk (data/dialogue/worldgen_npc.json is the stub,
## "generated": "worldgen_npc"; autoload/dialogue_manager.gd calls build()). The person is found through the
## unit's units.json "npc": {"campaign", "id"} -> data/campaigns/<campaign>/world.json "people".
## Lines come from data/worldgen/lines.json (empty = [PLACEHOLDER beat/role] with a pointer). Choice labels are
## bracketed UI labels: [Trade], [Ask to join], [Leave].

static var _cache := {}   # campaign id -> world.json (read once per run)


static func world(cid: String) -> Dictionary:
	if not _cache.has(cid):
		_cache[cid] = GameState.load_json("res://data/campaigns/%s/world.json" % cid)
	return _cache[cid]


static func clear_cache() -> void:
	_cache.clear()


## The world.json person behind a unit id ({} if it isn't a generated person).
static func person_of(unit_id: String) -> Dictionary:
	var npc: Dictionary = GameState.units_db.get(unit_id, {}).get("npc", {})
	if npc.is_empty():
		return {}
	var p: Dictionary = world(str(npc.get("campaign", ""))).get("people", {}).get(str(npc.get("id", "")), {}).duplicate()
	if str(npc.get("id", "")) == "traveller":   # the traveller met on the road (scripts/worldgen/worldgen_travel.gd)
		var tv = GameState.get_flag("wg_traveller", {})
		p = tv.duplicate() if tv is Dictionary else {}
	if not p.is_empty():
		p["_cid"] = str(npc["campaign"])
		p["_pid"] = str(npc["id"])
	return p


## Slot values for a person's lines.
static func slots(p: Dictionary) -> Dictionary:
	var w := world(str(p.get("_cid", "")))
	var fac := str(w.get("factions", {}).get(str(p.get("faction", "")), {}).get("name", ""))
	return {"npc": str(p.get("name", "")), "town": str(w.get("towns", {}).get(str(p.get("town", "")), {}).get("name", "")),
		"region": str(w.get("regions", {}).get(str(p.get("region", "")), {}).get("name", "")),
		"nation": str(w.get("nations", {}).get(str(p.get("nation", "")), {}).get("name", "")),
		"faction": fac, "player": str(GameState.player_def.get("name", ""))}


static func build(kind: String, stub: Dictionary, context: Dictionary) -> Dictionary:
	var u = context.get("unit")
	var uid: String = str(u.unit_id) if u != null else ""
	var p := person_of(uid)
	if p.is_empty():
		return stub
	var role := str(p.get("role", "commoner"))
	var key: String = p["_cid"] + p["_pid"]
	var sl := slots(p)
	var who := {"speaker": str(p["name"]), "portrait": uid}
	if str(p.get("kind", "")) != "":   # a traveller: "Name (pilgrim)"
		who["speaker"] = "%s (%s)" % [p["name"], p["kind"]]
	var nodes := {}
	var choices: Array = []
	# Offers by role and by what this person holds (shops: step 4, quests: step 3, companions: here).
	for extra in offers(p, uid, sl, who, nodes):
		choices.append(extra)
	choices.append({"text": "[Leave]", "next": "bye"})
	nodes["start"] = who.merged({"text": WorldgenLines.pick("greeting", role, key, sl), "choices": choices})
	nodes["bye"] = who.merged({"text": WorldgenLines.pick("farewell", role, key, sl)})
	return {"start": "start", "nodes": nodes}


## Choices this person offers, adding the nodes they lead to.
static func offers(p: Dictionary, uid: String, sl: Dictionary, who: Dictionary, nodes: Dictionary) -> Array:
	var out: Array = []
	var key: String = p["_cid"] + p["_pid"]
	var cid: String = p["_cid"]
	var w := world(cid)
	var role := str(p.get("role", ""))
	if str(p.get("rumour", "")) != "":   # a traveller's rumour: points at a sidequest not yet taken
		for q in w.get("sidequests", []):
			if str(q["id"]) == str(p["rumour"]):
				var rs := WorldgenPlay.quest_slots(w, q)
				rs.merge(sl)
				out.append({"text": "[Rumour]", "next": "rumour"})
				nodes["rumour"] = who.merged({"text": WorldgenLines.pick("rumour", "traveller", key, rs, "%s: ask %s in %s" % [rs["quest"], rs["giver"], rs["town"]])})
	if str(p.get("shop", "")) != "" and GameState.shops_db.has(str(p["shop"])):
		out.append({"text": "[Trade]", "next": "trade"})
		nodes["trade"] = who.merged({"text": WorldgenLines.pick("shop_open", role, key, sl), "event": {"type": "open_shop", "shop": str(p["shop"])}})
	# Sidequests this person gives: offer, reminder, report back (reward).
	for q in w.get("sidequests", []):
		if str(q.get("giver", "")) != str(p["_pid"]):
			continue
		var qid := "gen_%s_%s" % [cid, q["id"]]
		var qf := "quest_" + qid
		var st := int(GameState.get_flag(qf, 0))
		var qs := WorldgenPlay.quest_slots(w, q)
		qs.merge(sl)
		var n: String = "q_" + str(q["id"])
		if st == 0:
			var credit := "(Adapted from \"%s\" by %s, %s.)" % [q.get("source_title", ""), ", ".join(q.get("authors", [])), q.get("license", "")]
			out.append({"text": "[Work] %s" % qs["quest"], "next": n})
			nodes[n] = who.merged({"text": WorldgenLines.pick("quest_offer", role, qid, qs, "%s: %s by %s; %s" % [q.get("shape", ""), qs["place"], qs["town_dest"], qs["foes"]]) + "\n" + credit,
				"choices": [{"text": "[Accept]", "next": n + "_yes", "set": {qf: 1}}, {"text": "[Not now]", "next": "bye"}]})
			nodes[n + "_yes"] = who.merged({"text": WorldgenLines.pick("quest_accept", role, qid, qs, "the site is marked on the world map")})
		elif st == 1:
			out.append({"text": "[About] %s" % qs["quest"], "next": n})
			nodes[n] = who.merged({"text": WorldgenLines.pick("quest_reminder", role, qid, qs, "%s by %s; %s" % [qs["place"], qs["town_dest"], qs["foes"]])})
		elif st == 2:
			var rw: Dictionary = q.get("reward", {})
			var give := {}
			if rw.has("gold"):
				give["gold"] = int(rw["gold"])
			if str(rw.get("item", "")) != "":
				give[str(rw["item"])] = 1
			out.append({"text": "[Report] %s" % qs["quest"], "next": n})
			nodes[n] = who.merged({"text": WorldgenLines.pick("quest_done", role, qid, qs, "%d XP, %s" % [int(rw.get("xp", 0)), ("%d gold" % int(rw["gold"])) if rw.has("gold") else qs["item"]]),
				"set": {qf: 99}, "xp": int(rw.get("xp", 0)), "give": give})
	if str(p.get("role", "")) == "companion" and not uid in GameState.roster:
		out.append({"text": "[Ask to join]", "next": "recruit"})
		nodes["recruit"] = who.merged({"text": WorldgenLines.pick("recruit_offer", "companion", key, sl, "%s, %s" % [str(p.get("class", "")).capitalize(), "level %d" % int(p.get("level", 1))]),
			"choices": [{"text": "[Recruit]", "next": "joined"}, {"text": "[Not now]", "next": "bye"}]})
		nodes["joined"] = who.merged({"text": WorldgenLines.pick("recruit_join", "companion", key, sl), "event": {"type": "recruit", "unit": uid}})
	return out
