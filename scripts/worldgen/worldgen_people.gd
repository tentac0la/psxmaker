class_name WorldgenPeople
## Townsfolk and companions of a generated campaign (world.json "people"; tables.json "townsfolk").
## Each person: a persistent id (p1, p2...), a name from the culture's tables (CC BY name tables + the Markov
## generator), a role (shopkeeper, innkeeper, guard, quest_giver, commoner, companion), a faction, a stat block
## (an SRD unit, or for companions an existing class companion), a look rolled from the role's preset outfits
## with seeded colours and hair, and "attitude" (-100..100, 0 = neutral; for a later first-impressions system).
## Works in the editor (no autoloads).

const APPEARANCE := "res://data/appearance.json"
const UNITS := "res://data/units.json"


## The class companions generated recruits copy (units.json entries with a class, not the player).
static func class_templates(units: Dictionary) -> Array:
	var out: Array = []
	for uid in units:
		var u = units[uid]
		if u is Dictionary and u.has("class") and str(u.get("class", "")) == str(uid) and not u.has("srd") and not u.has("generated"):
			out.append(str(uid))
	out.sort()
	return out


## A look: one of the role's preset outfits (tables.json townsfolk.outfits) with seeded skin, hair and colours.
static func roll_look(rng: RandomNumberGenerator, role: String, t: Dictionary, cat: Dictionary) -> Dictionary:
	var look: Dictionary = cat.get("default", {}).duplicate(true)
	var outfits: Dictionary = t.get("townsfolk", {}).get("outfits", {})
	var presets: Array = outfits.get(role, outfits.get("commoner", []))
	var pre: Dictionary = presets[rng.randi_range(0, presets.size() - 1)] if not presets.is_empty() else {}
	for slot in ["shirt", "armor", "legs", "feet"]:
		if pre.get(slot, []) is Array and not (pre.get(slot, []) as Array).is_empty():
			look[slot] = str(CampaignGen._pick(rng, pre[slot]))
	var pal: Dictionary = cat.get("palettes", {})
	var hairs: Array = (cat.get("options", {}).get("hair", []) as Array).map(func(h): return str(h.get("id", "")) if h is Dictionary else str(h))
	hairs = hairs.filter(func(h): return h != "" and not h in pre.get("no_hair", []))
	look["body_type"] = str(CampaignGen._pick(rng, (cat.get("body_types", {"a": {}}) as Dictionary).keys()))
	look["hair"] = str(CampaignGen._pick(rng, hairs)) if not hairs.is_empty() else "plain"
	var col: Dictionary = look.get("colors", {}).duplicate()
	col["skin"] = str(CampaignGen._pick(rng, (pal.get("skin", ["#f6d6bd"]) as Array).slice(1, 7)))   # the human tones
	col["hair"] = str(CampaignGen._pick(rng, pal.get("hair", ["#5a3420"])))
	for k in ["cloth1", "cloth2", "armor"]:
		var opts: Array = pre.get(k + "_color" if k == "armor" else k, pal.get("cloth" if k != "armor" else "armor", []))
		if not opts.is_empty():
			col[k] = str(CampaignGen._pick(rng, opts))
	look["colors"] = col
	look["species"] = "human"
	return look


## Everyone in the world: per settlement (not sites) its tables.json townsfolk.per_size roles, a quest giver per
## sidequest (up to quest_givers_max, quests shared round-robin), then settings.recruitables companions per
## nation spread over its settlements; settings.start_companions of the start nation's travel with the player.
## Sets each sidequest's "giver" (a person id).
static func make(rng: RandomNumberGenerator, s: Dictionary, t: Dictionary, camp: Dictionary, used: Dictionary, names: Dictionary) -> Dictionary:
	var tf: Dictionary = t.get("townsfolk", {})
	var cat := CampaignGen._read(APPEARANCE)
	var units := CampaignGen._read(UNITS)
	var cpal: Dictionary = CampaignGen._read(CampaignGen.CULTURES).get("palettes", {})
	var towns: Dictionary = camp.get("towns", {})
	var people := {}
	var facs: Dictionary = camp.get("factions", {})
	var mk := func(role: String, tid: String, nid: String, rid: String) -> String:
		var pid := "p%d" % (people.size() + 1)
		var cul: String = str(camp["regions"].get(rid, {}).get("culture", ""))
		var rd: Dictionary = tf.get("roles", {}).get(role, {})
		var unit := ""
		if role != "companion":
			var ut := {}
			for k in rd.get("unit", {"commoner": 1}):
				if units.has(k):
					ut[k] = {"weight": int(rd["unit"][k])}
			unit = CampaignGen._weighted(rng, ut) if not ut.is_empty() else "commoner"
		# Faction: the first kind in the role's list that this nation has (else its government).
		var fid := ""
		for kind in rd.get("faction", ["government"]):
			var cands: Array = facs.keys().filter(func(f): return facs[f]["nation"] == nid and facs[f]["kind"] == kind)
			cands.sort()
			if not cands.is_empty():
				fid = str(CampaignGen._pick(rng, cands))
				break
		people[pid] = {"name": CampaignGen._unique_name(rng, cpal.get(camp["cultures"].get(cul, {}).get("palette", ""), {}), used, "person", names),
			"role": role, "town": tid, "nation": nid, "region": rid, "culture": cul, "faction": fid, "unit": unit,
			"look": roll_look(rng, role, t, cat), "wander": float(rd.get("wander", 0.0)), "attitude": 0, "draft": true}
		return pid
	var tids: Array = towns.keys()
	tids.sort_custom(func(a, b): return int(a.substr(1)) < int(b.substr(1)))
	var scale := float(s.get("characters_per_town", 4)) / 4.0
	for tid in tids:
		var town: Dictionary = towns[tid]
		if str(town.get("kind", "")) == "site":
			continue
		var roles: Dictionary = tf.get("per_size", {}).get(str(town["size"]), {})
		for role in ["shopkeeper", "innkeeper", "guard", "commoner"]:
			var n := int(roles.get(role, 0))
			if role == "commoner":
				n = roundi(n * scale)
			for i in n:
				mk.call(role, tid, town["nation"], town["region"])
		var qs: Array = camp.get("sidequests", []).filter(func(q): return q["town"] == tid)
		var givers: Array = []
		for i in mini(qs.size(), int(tf.get("quest_givers_max", 3))):
			givers.append(mk.call("quest_giver", tid, town["nation"], town["region"]))
		for i in qs.size():
			qs[i]["giver"] = givers[i % givers.size()]
			if str(qs[i].get("giver_faction", "")) != "":
				people[qs[i]["giver"]]["faction"] = qs[i]["giver_faction"]
	# Companions: existing classes at the start level, spread over each nation's settlements.
	var classes := class_templates(units)
	var start_nation := str(towns.get(str(camp.get("start", {}).get("town", "")), {}).get("nation", ""))
	var n_start := int(s.get("start_companions", tf.get("start_companions", 2)))
	var nids: Array = camp.get("nations", {}).keys()
	nids.sort()
	for nid in nids:
		var homes: Array = tids.filter(func(x): return towns[x]["nation"] == nid and str(towns[x].get("kind", "")) != "site")
		var n := int(s.get("recruitables", 3)) + (n_start if nid == start_nation else 0)
		for i in n:
			if homes.is_empty() or classes.is_empty():
				break
			var tid: String = homes[i % homes.size()]
			var pid: String = mk.call("companion", tid, nid, towns[tid]["region"])
			people[pid]["class"] = str(CampaignGen._pick(rng, classes))
			people[pid]["level"] = int(s.get("start_level", 1))
			if nid == start_nation and i < n_start:
				people[pid]["town"] = ""   # travels with the player from the camp
				people[pid]["starts_with_party"] = true
	return people


## units.json id of a person.
static func unit_id(cid: String, pid: String) -> String:
	return "gen_%s_%s" % [cid, pid]


## The units.json entry for a person: the SRD stat block (or class companion) with the person's name and look.
static func unit_def(cid: String, pid: String, p: Dictionary, units: Dictionary, fac_id: String) -> Dictionary:
	var base: Dictionary = units.get(str(p.get("class", p.get("unit", "commoner"))), units.get("commoner", {})).duplicate(true)
	base.erase("sprite")
	base.erase("srd_note")
	base["name"] = str(p["name"])
	base["appearance"] = p["look"].duplicate(true)
	base["species"] = "human"
	base["npc"] = {"campaign": cid, "id": pid}
	base["generated"] = cid
	if p.has("class"):
		base["level"] = int(p.get("level", 1))
	else:
		base["stat_block"] = str(p.get("unit", ""))   # the SRD unit it copies
		base.erase("srd")
	if float(p.get("wander", 0.0)) > 0.0:
		base["wander"] = float(p["wander"])
	if fac_id != "":
		base["allegiance"] = fac_id
	return base


## Problems in tables.json "townsfolk": stat blocks are units, outfit pieces are data/appearance.json options.
static func validate_tables() -> Array:
	var p: Array = []
	var tf: Dictionary = CampaignGen._read(CampaignGen.TABLES).get("townsfolk", {})
	var units := CampaignGen._read(UNITS)
	var opts: Dictionary = CampaignGen._read(APPEARANCE).get("options", {})
	for role in tf.get("roles", {}):
		for uid in tf["roles"][role].get("unit", {}):
			if not units.has(str(uid)):
				p.append("worldgen/tables.json townsfolk.roles.%s: unit '%s' not in data/units.json" % [role, uid])
	for role in tf.get("outfits", {}):
		for pre in tf["outfits"][role]:
			for slot in ["shirt", "armor", "legs", "feet"]:
				var ids: Array = (opts.get(slot, []) as Array).map(func(o): return str(o.get("id", "")) if o is Dictionary else str(o))
				for v in pre.get(slot, []):
					if not str(v) in ids:
						p.append("worldgen/tables.json townsfolk.outfits.%s: %s '%s' not in data/appearance.json" % [role, slot, v])
			for k in ["cloth1", "cloth2", "armor_color"]:
				for c in pre.get(k, []):
					if not Color.html_is_valid(str(c)):
						p.append("worldgen/tables.json townsfolk.outfits.%s: %s '%s' is not a colour" % [role, k, c])
	return p
