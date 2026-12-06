class_name NoirCase
## The noir slice's generated world: residents of the apartment building, rolled from one seed.
## The seed lives in the flag "noir_seed" (saved with the game), so a save always regenerates the same people.
## Tables: data/noir/residents.json. A UnitSpawn whose unit has "generated": "noir_resident" is filled from
## the slot with its uid (residents.json "slots"); a vacant slot spawns nothing.

const TABLES := "res://data/noir/residents.json"

static var _cache_seed := -1
static var _cache: Array = []
static var _case_seed := -1
static var _case: Dictionary = {}


static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


## The case seed; made (and saved as a flag) the first time it's needed.
static func case_seed() -> int:
	if not GameState.flags.has("noir_seed"):
		GameState.set_flag("noir_seed", randi() % 1000000 + 1)
	return int(GameState.flags["noir_seed"])


## Everyone in the building, one record per slot: id, first, last, name, gender, job, motive, secret, flaw,
## home (room id), slot (uid), look, relations [{to, kind, text}].
static func residents() -> Array:
	var s := case_seed()
	if s == _cache_seed:
		return _cache
	_cache = generate(s)
	_cache_seed = s
	return _cache


static func generate(seed_n: int) -> Array:
	var t := _read(TABLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_n
	var firsts: Array = (t.get("first_names", []) as Array).duplicate()
	var lasts: Array = (t.get("surnames", []) as Array).duplicate()
	_shuffle(firsts, rng)
	_shuffle(lasts, rng)
	var jobs: Array = (t.get("jobs", []) as Array).filter(func(j): return not j.has("roles"))
	_shuffle(jobs, rng)
	var out: Array = []
	var i := 0
	for slot in t.get("slots", []):
		var f: Dictionary = firsts[i % firsts.size()]
		var r := {"id": "res%d" % i, "slot": str(slot["uid"]), "home": str(slot["room"]),
			"first": str(f["name"]), "gender": str(f.get("gender", "")), "last": str(lasts[i % lasts.size()])}
		if str(slot.get("role", "")) == "super":
			r["job"] = _by_id(t.get("jobs", []), "super")
		else:
			r["job"] = jobs[i % jobs.size()]
		r["motive"] = _pick(t.get("motives", []), rng)
		r["secret"] = _pick(t.get("secrets", []), rng)
		r["flaw"] = _pick(t.get("flaws", []), rng)
		r["look"] = random_look(t.get("look", {}), str(r["gender"]), rng)
		r["relations"] = []
		out.append(r)
		i += 1
	# people sharing an apartment share a surname half the time (a couple or siblings), else they're roommates
	var rels: Array = t.get("relations", [])
	for a in out.size():
		for b in range(a + 1, out.size()):
			if out[a]["home"] == out[b]["home"]:
				var kind := "roommates"
				if rng.randf() < 0.5:
					kind = "couple" if out[a]["gender"] != out[b]["gender"] else "siblings"
					out[b]["last"] = out[a]["last"]
				_relate(out[a], out[b], kind, rels)
	# and a few ties across the building
	var others: Array = rels.filter(func(x): return not x.get("same_home", false) and x["id"] != "roommates")
	for n in 3:
		var a2 := rng.randi_range(0, out.size() - 1)
		var b2 := rng.randi_range(0, out.size() - 1)
		if a2 != b2 and out[a2]["home"] != out[b2]["home"]:
			_relate(out[a2], out[b2], str(_pick(others, rng)["id"]), rels)
	for r2 in out:
		r2["name"] = "%s %s" % [r2["first"], r2["last"]]
	return out


static func _relate(a: Dictionary, b: Dictionary, kind: String, rels: Array) -> void:
	var text := str(_by_id(rels, kind).get("text", kind))
	a["relations"].append({"to": b["id"], "kind": kind, "text": text})
	if kind in ["roommates", "couple", "siblings", "feud", "old_friends"]:
		b["relations"].append({"to": a["id"], "kind": kind, "text": text})


static func by_id(rid: String) -> Dictionary:
	for r in residents():
		if r["id"] == rid:
			return r
	return {}


static func for_slot(uid: String) -> Dictionary:
	for r in residents():
		if r["slot"] == uid:
			return r
	return {}


## The unit def for a generated slot: the base unit with the resident's name and look. {} = slot is empty.
static func def_for_slot(uid: String, base: Dictionary) -> Dictionary:
	var r := for_slot(uid)
	if r.is_empty() or not is_home(r):
		return {}
	var d := base.duplicate(true)
	d["name"] = r["name"]
	d["appearance"] = r["look"]
	d["noir_resident"] = r["id"]
	return d


## A modern, human look from the creator's options (no armour, horns, tails or pointed ears).
static func random_look(lk: Dictionary, gender: String, rng: RandomNumberGenerator) -> Dictionary:
	var look := Appearance.default_look()
	look["body_type"] = "b" if gender == "f" else "a"
	look["species"] = "human"
	look["head"] = "human"
	for k in ["ears", "horns", "tail", "armor"]:
		look[k] = "none"
	look["hair"] = str(_pick(lk.get("hair_styles", ["plain"]), rng))
	look["shirt"] = str(_pick(lk.get("shirts", ["longsleeve"]), rng))
	look["legs"] = str(_pick(lk.get("legs", ["pants"]), rng))
	look["feet"] = str(_pick(lk.get("feet", ["shoes"]), rng))
	var col: Dictionary = look.get("colors", {}).duplicate()
	col["skin"] = str(_pick(lk.get("skin", ["#e8b48c"]), rng))
	col["hair"] = str(_pick(lk.get("hair", ["#2a1a10"]), rng))
	col["cloth1"] = str(_pick(lk.get("cloth", ["#4a4a55"]), rng))
	col["cloth2"] = str(_pick(lk.get("cloth", ["#2a2420"]), rng))
	look["colors"] = col
	look["scale"] = 1.0
	return look


static func _pick(arr: Array, rng: RandomNumberGenerator) -> Variant:
	return arr[rng.randi_range(0, arr.size() - 1)] if not arr.is_empty() else {}


static func _by_id(arr: Array, id: String) -> Dictionary:
	for x in arr:
		if x is Dictionary and str(x.get("id", "")) == id:
			return x
	return {}


static func _shuffle(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


# --- Time of day ----------------------------------------------------------------------------------------

static func time_slot() -> int:
	return int(GameState.flags.get("noir_time", 0))


static func time_name(t := -1) -> String:
	var names: Array = _read(TABLES).get("times", ["morning", "afternoon", "evening", "night"])
	return str(names[(time_slot() if t < 0 else t) % names.size()])


static func day() -> int:
	return int(GameState.flags.get("noir_day", 1))


## Home now: not the victim, and not out at work in this time slot (the job's "out" slots).
static func is_home(r: Dictionary) -> bool:
	if str(r.get("id", "")) == str(the_case().get("victim", "")):
		return false
	return not (time_slot() in r.get("job", {}).get("out", []))


# --- The case --------------------------------------------------------------------------------------------
## One template: a tenant is dead, it looked like an accident, it wasn't. Picked from the same seed:
## victim (a tenant), culprit (anyone else), witness (saw the culprit near the scene; must be someone else),
## red herring (had words with the victim; has an alibi), means, time, and the three clue facts.

static func the_case() -> Dictionary:
	var s := case_seed()
	if s == _case_seed:
		return _case
	_case_seed = s
	_case = make_case(residents(), s)
	return _case


static func make_case(people: Array, seed_n: int) -> Dictionary:
	var t := _read(TABLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_n * 31 + 7
	var tenants: Array = people.filter(func(r): return str(r["job"].get("id", "")) != "super")
	var victim: Dictionary = tenants[rng.randi_range(0, tenants.size() - 1)]
	var rest: Array = people.filter(func(r): return r["id"] != victim["id"])
	_shuffle(rest, rng)
	var culprit: Dictionary = rest[0]
	# the witness must be someone who is home some of the day, so they can be found
	var witness: Dictionary = rest[1]
	var herring: Dictionary = rest[2] if rest.size() > 2 else rest[1]
	var means: Dictionary = _pick(t.get("means", []), rng)
	var when := rng.randi_range(2, 3)   # evening or night
	var rec := str(t.get("motive_records", {}).get(str(culprit["motive"].get("id", "money")), "a letter"))
	rec = rec.replace("{culprit}", str(culprit["name"])).replace("{victim}", str(victim["name"]))
	return {"victim": victim["id"], "culprit": culprit["id"], "witness": witness["id"], "herring": herring["id"],
		"means": str(means.get("name", "something heavy")), "when": when, "scene": victim["home"],
		"trace": str(culprit["job"].get("trace", "something out of place")), "record": rec}


## The clue facts: id -> journal line. Learned when the flag noir_fact_<id> is set.
static func facts() -> Dictionary:
	var c := the_case()
	var v := by_id(str(c["victim"]))
	var cu := by_id(str(c["culprit"]))
	var w := by_id(str(c["witness"]))
	var h := by_id(str(c["herring"]))
	return {
		"scene": "In %s's apartment: %s, wiped but not well enough, and %s under the radiator." % [v["first"], c["means"], c["trace"]],
		"seen": "%s saw %s at %s's door the %s it happened." % [w["name"], cu["name"], v["first"], time_name(int(c["when"]))],
		"record": "In the mailboxes: %s." % c["record"],
		"herring": "%s had a shouting match with %s two days before." % [h["name"], v["name"]],
		"alibi": "%s was at work all that %s. The super checked the sign-in book." % [h["name"], time_name(int(c["when"]))],
	}


static func known(fact: String) -> bool:
	return GameState.get_flag("noir_fact_" + fact)


## How many of the three real clues (scene, seen, record) the detective holds.
static func clue_count() -> int:
	return ["scene", "seen", "record"].filter(func(f): return known(f)).size()
