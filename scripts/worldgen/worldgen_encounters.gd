class_name WorldgenEncounters
## Road encounter tables (data/worldgen/encounters.json) for generated campaigns.
## The settings at the top of the file are the owner's: "tiers" (CR band and group size per danger tier),
## "chance" and "peaceful" (per tier: chance of an encounter on a road leg, and the share of those that are
## travellers), "tier" (how a leg's tier comes from its region's danger and the party level), "travellers"
## (roles and weights), "rumour_chance". "tables" is generated from them by build(): per biome and tier, hostile
## groups of SRD monsters ({"unit", "count": dice}) tagged with that biome (WorldgenMonsters.biome_tags) whose CR
## fits the tier, plus one peaceful entry per traveller role. Regenerate after editing the settings or adding
## monsters:  godot --headless --path . -- --worldgen-encounters

const PATH := "res://data/worldgen/encounters.json"
const DICE := "^(\\d+|\\d*d\\d+([+-]\\d+)?)$"


static func data() -> Dictionary:
	return CampaignGen._read(PATH)


## Biomes encounters are built for: every data/biomes.json key.
static func biomes() -> Array:
	var out: Array = CampaignGen._read("res://data/biomes.json").keys().filter(func(k): return not str(k).begins_with("_"))
	out.sort()
	return out


## Fills "tables" from the settings and the SRD units; writes the file. Returns the number of hostile entries.
static func build() -> int:
	var d := data()
	var units := CampaignGen._read(WorldgenMonsters.UNITS)
	var tags := WorldgenMonsters.biome_tags()
	var tiers: Dictionary = d.get("tiers", {})
	var tables := {}
	var n := 0
	for b in biomes():
		tables[b] = {}
		for tk in tiers:
			var band: Array = tiers[tk].get("cr", [0, 1])
			var tagged: Array = []
			var fallback: Array = []
			for uid in units:
				var u = units[uid]
				if not u is Dictionary or str(u.get("srd", "")) == "" or u.has("generated") or (u.get("abilities", []) as Array).is_empty():
					continue
				var cr := WorldgenMonsters.cr_of(u)
				if cr < float(band[0]) or cr > float(band[1]):
					continue
				if tags.get(uid, {}).has(b):
					tagged.append(uid)
				elif not tags.has(uid) or tags[uid].is_empty():
					fallback.append(uid)
			tagged.sort()
			fallback.sort()
			var rows: Array = []
			for uid in tagged:
				rows.append({"weight": int(d.get("weights", {}).get("tagged", 3)), "hostile": [{"unit": uid, "count": str(tiers[tk].get("count", "1d2"))}]})
			if tagged.size() < int(d.get("min_tagged", 3)):   # too few for this biome: untagged monsters of the band
				for uid in fallback:
					rows.append({"weight": int(d.get("weights", {}).get("untagged", 1)), "hostile": [{"unit": uid, "count": str(tiers[tk].get("count", "1d2"))}]})
			n += rows.size()
			for role in d.get("travellers", {}):
				rows.append({"weight": int(d["travellers"][role]), "peaceful": str(role)})
			tables[b][tk] = rows
	d["tables"] = tables
	CampaignGen._write_json(PATH, d)
	return n


## The danger tier of a road leg: region danger + tier.danger_offset + (party level - 1) / tier.levels_per_tier.
static func tier_for(danger: int, party_level: int, d: Dictionary = {}) -> int:
	if d.is_empty():
		d = data()
	var tc: Dictionary = d.get("tier", {})
	var top: int = maxi(0, d.get("tiers", {}).size() - 1)
	return clampi(danger + int(tc.get("danger_offset", -1)) + (party_level - 1) / maxi(1, int(tc.get("levels_per_tier", 4))), 0, top)


## One roll for a road leg: {} (nothing happens), {"hostile": [{"unit", "count"}...]} or {"peaceful": role}.
## force: "hostile" / "peaceful" skips the chance and the split (tests).
static func roll(rng: RandomNumberGenerator, biome: String, tier: int, force := "") -> Dictionary:
	var d := data()
	var rows: Array = d.get("tables", {}).get(biome, d.get("tables", {}).get("plains", {})).get(str(tier), [])
	if rows.is_empty():
		return {}
	var chance: Array = d.get("chance", [0.3])
	var split: Array = d.get("peaceful", [0.5])
	if force == "" and rng.randf() >= float(chance[clampi(tier, 0, chance.size() - 1)]):
		return {}
	var peaceful := force == "peaceful" or (force == "" and rng.randf() < float(split[clampi(tier, 0, split.size() - 1)]))
	var pool: Array = rows.filter(func(r): return r.has("peaceful") == peaceful)
	if pool.is_empty():
		pool = rows
	var total := 0
	for r in pool:
		total += int(r.get("weight", 1))
	var at := rng.randi_range(1, maxi(1, total))
	for r in pool:
		at -= int(r.get("weight", 1))
		if at <= 0:
			return r.duplicate(true)
	return pool[0].duplicate(true)


## Problems in encounters.json: monster ids are units, biomes exist, dice parse, settings are numbers.
static func validate() -> Array:
	var p: Array = []
	var d := data()
	if d.is_empty():
		return ["worldgen/encounters.json: missing or not an object"]
	var units := CampaignGen._read(WorldgenMonsters.UNITS)
	var known := biomes()
	var dice := RegEx.create_from_string(DICE)
	for tk in d.get("tiers", {}):
		var t: Dictionary = d["tiers"][tk]
		if not t.get("cr", null) is Array or (t["cr"] as Array).size() != 2:
			p.append("worldgen/encounters.json tiers.%s: cr must be [min, max]" % tk)
		if dice.search(str(t.get("count", ""))) == null:
			p.append("worldgen/encounters.json tiers.%s: count '%s' is not dice (2, 1d4, 1d3+1)" % [tk, t.get("count", "")])
	for k in ["chance", "peaceful"]:
		if not d.get(k, []) is Array or (d.get(k, []) as Array).any(func(x): return not (x is float or x is int)):
			p.append("worldgen/encounters.json %s: must be a list of numbers (one per tier)" % k)
	for uid in d.get("biome_tags", {}):
		if not units.has(str(uid)):
			p.append("worldgen/encounters.json biome_tags: '%s' not in data/units.json" % uid)
		for b in d["biome_tags"][uid]:
			if not str(b) in known:
				p.append("worldgen/encounters.json biome_tags.%s: unknown biome '%s'" % [uid, b])
	for b in d.get("tables", {}):
		if not str(b) in known:
			p.append("worldgen/encounters.json tables: unknown biome '%s' (data/biomes.json)" % b)
		for tk in d["tables"][b]:
			for r in d["tables"][b][tk]:
				for g in r.get("hostile", []):
					if not units.has(str(g.get("unit", ""))):
						p.append("worldgen/encounters.json tables.%s.%s: unit '%s' not in data/units.json" % [b, tk, g.get("unit", "")])
					if dice.search(str(g.get("count", ""))) == null:
						p.append("worldgen/encounters.json tables.%s.%s: count '%s' is not dice" % [b, tk, g.get("count", "")])
				if r.has("peaceful") and not d.get("travellers", {}).has(str(r["peaceful"])):
					p.append("worldgen/encounters.json tables.%s.%s: traveller '%s' not in travellers" % [b, tk, r["peaceful"]])
	return p
