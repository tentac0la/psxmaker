class_name WorldgenMonsters
## SRD monsters for the generator: challenge rating (from a unit's "srd" note, "... CR 0.25") and biome tags.
## Biome tags are not authored: a monster is tagged with every biome of the sidequest-library entries
## (data/worldgen/sidequests/index.json, structured) that name it, plus data/worldgen/encounters.json
## "biome_tags" (owner additions, monster id -> [biome...]). Works in the editor (no autoloads).

const UNITS := "res://data/units.json"
const ENCOUNTERS := "res://data/worldgen/encounters.json"


static func _units() -> Dictionary:
	return CampaignGen._read(UNITS)


## Challenge rating of an SRD unit (-1 if it has none).
static func cr_of(unit: Dictionary) -> float:
	var srd := str(unit.get("srd", ""))
	var at := srd.find("CR ")
	if at < 0:
		return -1.0
	var num := srd.substr(at + 3).split(" ")[0].split(")")[0]
	if "/" in num:
		var p := num.split("/")
		return float(p[0]) / maxf(1.0, float(p[1]))
	return float(num)


## monster id -> {biome: true} from the library entries that use it, plus encounters.json "biome_tags".
static func biome_tags() -> Dictionary:
	var out := {}
	var lib: Dictionary = CampaignGen._read(CampaignGen.SQ_INDEX).get("entries", {})
	for eid in lib:
		if not lib[eid] is Dictionary:
			continue
		var st: Dictionary = lib[eid].get("structured", {})
		for m in st.get("monsters", []):
			var uid := str(m.get("srd_id", ""))
			if uid == "":
				continue
			if not out.has(uid):
				out[uid] = {}
			for b in st.get("biomes", []):
				out[uid][str(b)] = true
	var extra: Dictionary = CampaignGen._read(ENCOUNTERS).get("biome_tags", {})
	for uid in extra:
		if extra[uid] is Array:
			if not out.has(uid):
				out[uid] = {}
			for b in extra[uid]:
				out[uid][str(b)] = true
	return out


## Another SRD monster close in CR to `unit_id` (within a factor of two, nearest first), preferring ones tagged
## with `biome` and not in `taken`. Falls back to `unit_id` itself.
static func similar(rng: RandomNumberGenerator, unit_id: String, biome: String, tags: Dictionary, taken: Dictionary) -> String:
	var units := _units()
	var cr := cr_of(units.get(unit_id, {}))
	if cr < 0.0:
		return unit_id
	var best: Array = []
	var near: Array = []
	for uid in units:
		if uid == unit_id or taken.has(uid) or not units[uid] is Dictionary or str(units[uid].get("srd", "")) == "":
			continue
		var c := cr_of(units[uid])
		if c < 0.0 or c > maxf(cr * 2.0, cr + 0.25) or c < cr / 2.0 - 0.01:
			continue
		near.append(uid)
		if tags.get(uid, {}).has(biome):
			best.append(uid)
	best.sort()
	near.sort()
	if not best.is_empty():
		return best[rng.randi_range(0, best.size() - 1)]
	if not near.is_empty():
		return near[rng.randi_range(0, near.size() - 1)]
	return unit_id


## A random SRD monster with CR above 0 and at most `cap` (one with attacks), biome-tagged first,
## not in `taken`. "" if none.
static func weaker(rng: RandomNumberGenerator, unit_id: String, cap: float, biome: String, tags: Dictionary, taken: Dictionary) -> String:
	var units := _units()
	var best: Array = []
	var any: Array = []
	for uid in units:
		if taken.has(uid) or not units[uid] is Dictionary or str(units[uid].get("srd", "")) == "" or units[uid].has("generated"):
			continue
		var c := cr_of(units[uid])
		if c <= 0.0 or c > cap:
			continue
		if not (units[uid].get("abilities", []) as Array).is_empty():
			any.append(uid)
			if tags.get(uid, {}).has(biome):
				best.append(uid)
	best.sort()
	any.sort()
	var pool: Array = best if not best.is_empty() else any
	if pool.is_empty():
		return ""
	return pool[rng.randi_range(0, pool.size() - 1)]
