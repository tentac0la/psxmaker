@tool
class_name RulesetCustom
extends Ruleset
## The data-driven ruleset: every rule comes from a SYSTEM FILE, data/systems/<system>/system.json
## (format: docs/system_format.md). An adventure picks it with "ruleset": "custom", "system": "<id>".
## No genre and no system lives here; this file only interprets the format:
##  - resolution families pool_keep (24XX/FU steps), sum (NdX + mod, over/under), count (successes), fate (4dF),
##    opposed_pool (both sides roll d6 pools; skills learned in play: learned_pool.gd, which takes over every rule);
##  - ordered result bands (critical/success/partial/fail/fumble) -> dialogue branches and combat hit/graze/miss;
##  - difficulty ladder or target; resources (hp + meters with automatic spends); harm; combat styles; trackers.

const SYS_DIR := "res://data/systems/"
const RESULTS := ["critical", "success", "partial", "fail", "fumble"]
const AUTO_HIT := 3000   # defense_against: the attack hits without a roll
const RANK := {"fumble": 0, "fail": 1, "partial": 2, "success": 3, "critical": 4}
const DEFEND_BASE := 2000   # defense_against encoding: the target rolls to defend with (value - 2000) modifier
const STEPS_BASE := 500     # the attacker rolls with (value - 500) armor against it; below 400 = a target number

var _cache: Dictionary = {}   # system id -> system.json
var _mc: Dictionary = {}      # Monte Carlo odds cache
var system_override := ""     # tests: force a system
var force_sixes := false      # tests (family opposed_pool): the next learnable check rolls all sixes
var _lp_obj: CustomLearnedPool
## The opposed_pool rules (scripts/rulesets/custom/learned_pool.gd) while the active system uses that family, else null.
var _lp: CustomLearnedPool:
	get:
		if family() != "opposed_pool":
			return null
		if _lp_obj == null:
			_lp_obj = CustomLearnedPool.new(self)
		return _lp_obj
var _fc_obj: CustomFateCore
## The Fate Core rules (scripts/rulesets/custom/fate_core.gd) while the system uses that family, else null.
var _fc: CustomFateCore:
	get:
		if family() != "fate_core":
			return null
		if _fc_obj == null:
			_fc_obj = CustomFateCore.new(self)
		return _fc_obj
var _pc_obj: CustomPercentile
## The percentile rules (scripts/rulesets/custom/percentile.gd, BRP) while the system uses that family, else null.
var _pc: CustomPercentile:
	get:
		if family() != "percentile":
			return null
		if _pc_obj == null:
			_pc_obj = CustomPercentile.new(self)
		return _pc_obj
var _fd_obj: CustomFitdCore
## The Forged in the Dark rules (scripts/rulesets/custom/fitd_core.gd) while the system uses that family, else null.
var _fd: CustomFitdCore:
	get:
		if family() != "fitd":
			return null
		if _fd_obj == null or _fd_obj.id != system_id():
			_fd_obj = CustomFitdCore.new(self, system_id())
		return _fd_obj
var _ln_obj: CustomLancer
## The Lancer rules (scripts/rulesets/custom/lancer.gd) while the system uses that family, else null.
var _ln: CustomLancer:
	get:
		if family() != "lancer":
			return null
		if _ln_obj == null or _ln_obj.id != system_id():
			_ln_obj = CustomLancer.new(self, system_id())
		return _ln_obj
## The whole-engine delegate (fitd or lancer family) that takes over every Ruleset method, else null.
var _eng: Ruleset:
	get:
		var f := family()
		return _fd if f == "fitd" else (_ln if f == "lancer" else null)
var _ch_obj: CustomChallengeDice
## The challenge rules (scripts/rulesets/custom/challenge_dice.gd, Ironsworn) while the system uses that family, else null.
var _ch: CustomChallengeDice:
	get:
		if family() != "challenge":
			return null
		if _ch_obj == null:
			_ch_obj = CustomChallengeDice.new(self)
		return _ch_obj


func display_name() -> String:
	if _eng:
		return _eng.display_name()
	return "Custom: " + str(sys().get("meta", {}).get("name", system_id()))


func _gs():
	var ml = Engine.get_main_loop()
	return ml.root.get_node_or_null("GameState") if ml is SceneTree else null


## system.json "modules": optional rule modules this system allows (BRP: ["terrain"]); the 5e ones assume d20 math.
func supports_module(module_id: String) -> bool:
	if _eng:
		return _eng.supports_module(module_id)
	var m = sys().get("modules", [])
	return m is Array and module_id in m


## system.json "help" (Systems form: Meta > Help text), else the custom ruleset's own manifest text.
func help_text() -> String:
	if _eng:
		return _eng.help_text()
	var h = sys().get("help", "")
	if h is Array:
		h = "\n\n".join(PackedStringArray(h))
	return str(h) if str(h) != "" else super.help_text()


## system.json combat.help_action (Systems form: Combat > "Help action").
func help_action() -> bool:
	if _eng:
		return _eng.help_action()
	return bool(sys().get("combat", {}).get("help_action", false))


# --- Systems ----------------------------------------------------------------------------

static func system_ids() -> PackedStringArray:
	var out := PackedStringArray()
	var da := DirAccess.open(SYS_DIR)
	if da:
		for d in da.get_directories():
			if FileAccess.file_exists(SYS_DIR + d + "/system.json"):
				out.append(d)
	out.sort()
	return out


func load_system(sid: String) -> Dictionary:
	if not _cache.has(sid):
		_cache[sid] = normalized(GameData.table("systems/%s/system" % sid))
		_mc.clear()
	return _cache[sid]


## Format 2 lists classes and backgrounds as records with an "id"; format 1 keyed them by id. Everything
## here reads the keyed form, so a loaded file is turned into it (a copy: the raw dict is left alone).
const KEYED_LISTS := ["classes", "backgrounds"]

static func normalized(raw: Dictionary) -> Dictionary:
	var s := raw.duplicate(true)
	for key in KEYED_LISTS:
		var v = s.get(key, {})
		if v is Array:
			var d := {}
			for rec in v:
				if rec is Dictionary and str(rec.get("id", "")) != "":
					var r: Dictionary = rec.duplicate(true)
					r.erase("id")
					d[str(rec["id"])] = r
			s[key] = d
	return s


## Editor (Story > Systems): use an unsaved system dict (raw, format 1 or 2) as system `sid`.
func set_system_data(sid: String, raw: Dictionary) -> void:
	_cache[sid] = normalized(raw)
	_mc.clear()


## Tests' system_override, --system <id>, the adventure's "system", else the first system.
func system_id() -> String:
	if system_override != "":
		return system_override
	var args := OS.get_cmdline_user_args()
	var at := args.find("--system")
	if at >= 0 and at + 1 < args.size():
		return args[at + 1]
	var gs = _gs()
	if gs:
		var adv := str(gs.adventure) if str(gs.adventure) != "" else str(gs.next_adventure)
		if adv != "":
			# GameState's cached copy: this runs many times a frame (HUD, labels), and parsing
			# adventures.json each time made frames take 50+ ms.
			var advs: Dictionary = gs.adventures() if gs.has_method("adventures") else GameData.table("adventures")
			var a = advs.get(adv, {})
			if a is Dictionary and a.has("system"):
				return str(a["system"])
	var ids := system_ids()
	return ids[0] if not ids.is_empty() else ""


func sys() -> Dictionary:
	return load_system(system_id())


func use_system(sid: String) -> void:
	system_override = sid
	_mc.clear()


func _sec(key: String) -> Dictionary:
	var v = sys().get(key, {})
	return v if v is Dictionary else {}


func _res() -> Dictionary:
	return _sec("resolution")


func _mods_cfg() -> Dictionary:
	var v = _res().get("modifiers", {})
	return v if v is Dictionary else {}


func family() -> String:
	return str(_res().get("family", "pool_keep"))


# --- Classes, backgrounds, checks ----------------------------------------------------------

## Points one level-up ability-score pick adds (Unit.level_up; lancer: one HASE point).
func asi_amount() -> int:
	if _eng and _eng.has_method("asi_amount"):
		return _eng.asi_amount()
	return 1


func order_turns(order: Array, rolls: Dictionary) -> Array:
	if _eng:
		return _eng.order_turns(order, rolls)
	return super(order, rolls)


func can_use_ability(u, ability_id: String, ab: Dictionary) -> bool:
	if _eng:
		return _eng.can_use_ability(u, ability_id, ab)
	return super(u, ability_id, ab)


func unit_label(u) -> String:
	if _eng:
		return _eng.unit_label(u)
	return super(u)


func tables() -> PackedStringArray:
	if _eng:
		return _eng.tables()
	return super()


## fitd: a group action succeeds on the best roll; after a check, a desperate roll marks XP and costs stress.
func group_success(results: Array) -> bool:
	if _eng:
		return _eng.group_success(results)
	return super(results)


func after_check(u, what: String, res: Dictionary) -> void:
	if _eng:
		_eng.after_check(u, what, res)
		return
	super(u, what, res)


func class_table() -> Dictionary:
	if _eng:
		return _eng.class_table()
	if _fc:
		return _fc.class_table()
	if _lp:
		return _lp.class_table()
	var out := {}
	for sid in system_ids():
		out.merge(load_system(sid).get("classes", {}))
		if str(load_system(sid).get("resolution", {}).get("family", "")) == "fitd":   # playbooks are its classes
			out.merge(CustomFitdCore.new(null, sid).class_table())
		if str(load_system(sid).get("resolution", {}).get("family", "")) == "lancer":   # pilot classes (one per frame)
			out.merge(CustomLancer.new(null, sid).class_table())
	return out


func creator_classes() -> Dictionary:
	if _eng:
		return _eng.creator_classes()
	if _fc:
		return _fc.class_table()
	if _lp:
		return _lp.creator_classes()
	return sys().get("classes", {})


func default_class() -> String:
	if _eng:
		return _eng.default_class()
	if _fc:
		return _fc.default_class()
	if _lp:
		return _lp.default_class()
	var ids: Array = creator_classes().keys()
	return str(ids[0]) if not ids.is_empty() else ""


func backgrounds() -> Dictionary:
	return sys().get("backgrounds", {})


func _list(key: String, sid := "") -> Array:
	var s := load_system(sid) if sid != "" else sys()
	var v = s.get(key, [])
	return v if v is Array else []


static func _list_of(s: Dictionary, key: String) -> Array:
	var v = s.get(key, [])
	return (v as Array).filter(func(e): return e is Dictionary) if v is Array else []


func _find(key: String, id: String, sid := "") -> Dictionary:
	for e in _list(key, sid):
		if e is Dictionary and str(e.get("id", "")) == id:
			return e
	return {}


func stats() -> PackedStringArray:
	if _eng:
		return _eng.stats()
	var out := PackedStringArray()
	for s in _list("stats"):
		out.append(str(s.get("id", "")))
	return out


func skills() -> Dictionary:
	if _eng:
		return _eng.skills()
	var out := {}
	for s in _list("skills"):
		out[str(s.get("id", ""))] = str(s.get("stat", ""))
	for t in _list("tags"):
		out[str(t.get("id", ""))] = ""
	return out


func check_ids_for(sid: String) -> PackedStringArray:
	var out := PackedStringArray()
	for key in ["skills", "tags", "stats"]:
		for e in _list(key, sid):
			out.append(str(e.get("id", "")))
	out.sort()
	return out


func check_ids() -> PackedStringArray:
	if _eng:
		return _eng.check_ids()
	return check_ids_for(system_id())


## Any system's check id (dialogues are validated against every system).
func is_check_id(what: String) -> bool:
	for sid in system_ids():
		if what in check_ids_for(sid):
			return true
		if str(load_system(sid).get("resolution", {}).get("family", "")) == "opposed_pool" and CustomLearnedPool.new(self).is_check_id(sid, what):
			return true
		if str(load_system(sid).get("resolution", {}).get("family", "")) == "percentile" and CustomPercentile.new(self).is_check_id(sid, what):
			return true
		if str(load_system(sid).get("resolution", {}).get("family", "")) == "fitd" and CustomFitdCore.new(null, sid).is_check_id(what):
			return true
		if str(load_system(sid).get("resolution", {}).get("family", "")) == "lancer" and CustomLancer.new(null, sid).is_check_id(what):
			return true
	return false


## opposed_pool helpers the tests and sheets use (scripts/rulesets/custom/learned_pool.gd).
func skill_list(u) -> Array:
	return _lp.skill_list(u) if _lp else []


func knows(u, skill_name: String) -> bool:
	return _lp.knows(u, skill_name) if _lp else false


func xp_of(u) -> int:
	return _lp.xp_of(u) if _lp else 0


func keys_for(what: String, learn := "") -> Array:
	return _lp.keys_for(what, learn) if _lp else [what]


func match_skill(u, keys: Array) -> Dictionary:
	return _lp.match_skill(u, keys) if _lp else {}


func combat_dice(u) -> int:
	return _lp.combat_dice(u) if _lp else 0


func check_label(what: String) -> String:
	if _eng:
		return _eng.check_label(what)
	if _lp:
		return _lp.check_label(what)
	if _pc:
		return _pc.check_label(what)
	for key in ["skills", "tags", "stats"]:
		var e := _find(key, what)
		if not e.is_empty():
			return str(e.get("name", what))
	if _ch:
		return _ch.check_label_any(what)
	return what.replace("_", " ").capitalize()


# --- Dice ---------------------------------------------------------------------------------------

func max_steps() -> int:
	return int(_res().get("max_steps", 2))


func _cap(mod: int) -> int:
	return clampi(mod, -max_steps(), max_steps()) if family() == "pool_keep" else mod


func _faces() -> int:
	return maxi(int(_res().get("die", 6)), 2)


func _d(faces: int) -> int:
	return randi_range(1, faces)


## One roll of the model. mod = the summed modifier (steps / extra dice / flat add); keep_adv = +1/-1 for
## "advantage": "keep" (sum); target = the number to beat (over) or the base to roll under (under).
## Returns value (band value per band_on), rolls, total, margin, mod.
func roll_model(mod: int, target := 0, keep_adv := 0) -> Dictionary:
	var f := _faces()
	var n := int(_res().get("dice", 1))
	var rolls: Array = []
	var total := 0
	var raw := 0
	match family():
		"pool_keep":
			mod = _cap(mod)
			for i in maxi(n, 1) + absi(mod):
				rolls.append(_d(f))
			raw = int(rolls.max()) if mod >= 0 else int(rolls.min())
			total = raw
		"count":
			var thr := int(_res().get("success_on", f))
			for i in maxi(n + mod, int(_res().get("min_dice", 1))):
				rolls.append(_d(f))
			raw = rolls.filter(func(x): return int(x) >= thr).size()
			total = raw
		"fate":
			for i in maxi(n, 1):
				rolls.append(randi_range(-1, 1))
			for x in rolls:
				raw += int(x)
			total = raw + mod
		_:   # sum
			for i in maxi(n, 1) + absi(keep_adv):
				rolls.append(_d(f))
			var kept: Array = rolls.duplicate()
			kept.sort()
			if keep_adv > 0:
				kept = kept.slice(absi(keep_adv))
			elif keep_adv < 0:
				kept = kept.slice(0, kept.size() - absi(keep_adv))
			for x in kept:
				raw += int(x)
			total = raw + mod
	var under := str(_res().get("direction", "over")) == "under"
	var margin := (target + mod - raw) if under else (total - target)
	var value := margin if str(sys().get("band_on", "value")) == "margin" else (raw if under else total)
	var out := {"value": value, "rolls": rolls, "total": total, "raw": raw, "margin": margin, "mod": mod, "target": target}
	# Natural results: a raw roll (die face, or dice total) that forces a result whatever the modifiers.
	if family() == "sum" and keep_adv == 0:   # one die: its face; several dice: their total (2d6: 2 fails, 12 succeeds)
		for nat in _res().get("natural", []):
			if nat is Dictionary and int(nat.get("face", -1)) == raw:
				out["forced"] = str(nat.get("result", ""))
	return out


## The result of a roll, honouring a natural-die override.
func result_of_roll(r: Dictionary) -> String:
	var f := str(r.get("forced", ""))
	return f if f != "" else result_of(int(r["value"]))


func band_for(v: int) -> Dictionary:
	for b in _list("bands"):
		if not b is Dictionary:
			continue
		if b.has("values"):
			if b["values"].any(func(x): return int(x) == v):
				return b
			continue
		if b.has("min") and v < int(b["min"]):
			continue
		if b.has("max") and v > int(b["max"]):
			continue
		return b
	return {"result": "fail", "label": "FAILURE"}


func result_of(v: int) -> String:
	return str(band_for(v).get("result", "fail"))


## Odds (0..1) that a roll at `mod` lands in a band whose result is in `results`.
func p_result(mod: int, results: Array, target := 0, keep_adv := 0) -> float:
	if family() == "pool_keep" and str(sys().get("band_on", "value")) == "value":
		var f := _faces()
		var m := _cap(mod)
		var k := maxi(int(_res().get("dice", 1)), 1) + absi(m)
		var p := 0.0
		for v in range(1, f + 1):
			var pv: float
			if m >= 0:
				pv = pow(float(v) / f, k) - pow(float(v - 1) / f, k)
			else:
				pv = pow(float(f - v + 1) / f, k) - pow(float(f - v) / f, k)
			if result_of(v) in results:
				p += pv
		return p
	var key := "%s|%d|%d|%d|%s" % [system_id(), mod, target, keep_adv, ",".join(results)]
	if not _mc.has(key):
		var hits := 0
		for i in 600:
			if result_of_roll(roll_model(mod, target, keep_adv)) in results:
				hits += 1
		_mc[key] = hits / 600.0
	return float(_mc[key])


func roll_die(advantage := false, disadvantage := false) -> Dictionary:
	if _eng:
		return _eng.roll_die(advantage, disadvantage)
	if _lp:
		return _lp.roll_die()
	if _pc:
		return _pc.roll_die()
	var a := (1 if advantage else 0) - (1 if disadvantage else 0)
	var r := roll_model(a if _adv_mode() == "modifier" else 0, 0, a if _adv_mode() == "keep" else 0)
	return {"roll": int(r["value"]), "rolls": r["rolls"]}


func _adv_mode() -> String:
	var m := str(_res().get("advantage", "modifier"))
	return "keep" if m == "keep" and family() == "sum" else "modifier"


# --- Difficulty -----------------------------------------------------------------------------------

func _rung(dc: int) -> Dictionary:
	var lad: Array = _sec("difficulty").get("ladder", [])
	for r in lad:
		if dc <= int(r.get("max_dc", 0)):
			return r
	return lad[lad.size() - 1] if not lad.is_empty() else {}


func dc_mod(dc: int) -> int:
	if str(_sec("difficulty").get("mode", "ladder")) != "ladder":
		return 0
	return int(_rung(dc).get("mod", 0))


func dc_target(dc: int) -> int:
	return dc if str(_sec("difficulty").get("mode", "ladder")) == "target" else 0


# --- A unit's modifier -----------------------------------------------------------------------------

func stat_value(u, sid: String) -> int:
	var st := _find("stats", sid)
	var dflt := int(st.get("default", 0))
	if u == null:
		return dflt
	var own: Dictionary = u.rs.get("stats", {})
	if own.has(sid):
		return int(own[sid])
	var bs = u.base.get("stats", {})
	return int(bs.get(sid, dflt)) if bs is Dictionary else dflt


func has_tag(u, tid: String) -> bool:
	if u == null:
		return false
	var own: Dictionary = u.rs.get("tags", {})
	if str(own.get(tid, "")) != "":
		return true
	var t = u.base.get("tags", {})
	return t is Dictionary and str(t.get(tid, "")) != ""


func wounded(u) -> bool:
	var at := float(_sec("harm").get("wounded_at", 0.0))
	return u != null and u.alive and int(u.max_hp) > 0 and at > 0.0 and float(u.hp) <= float(u.max_hp) * at


func wound_mod(u) -> int:
	return int(_sec("harm").get("wounded_mod", 0)) if wounded(u) else 0


## The modifier a unit has on check `what` (capped at +-max_steps for pools): trained, ranks, keyed stat,
## gear, statuses, tags, wounds. invoke = extra tag ids named by the check.
func unit_mod(u, what: String, invoke: Array = []) -> int:
	if u == null:
		return 0
	var mc := _mods_cfg()
	var m := 0
	if what != "" and what in u.proficient_skills:
		m += int(mc.get("trained", 0))
	if str(mc.get("rank", "none")) == "add":
		var br = u.base.get("skill_ranks", {})
		m += int(u.rs.get("skill_ranks", {}).get(what, br.get(what, 0) if br is Dictionary else 0))
	var sk := _find("skills", what)
	var stat_id := str(sk.get("stat", "")) if not sk.is_empty() else (what if not _find("stats", what).is_empty() else "")
	if stat_id != "":
		match str(mc.get("stat", "none")):
			"value": m += stat_value(u, stat_id)
			"mod": m += floori((stat_value(u, stat_id) - 10) / 2.0)
			"table": m += stat_table_mod(stat_value(u, stat_id))
	var gf := str(mc.get("gear_field", ""))
	var gs = _gs()
	if gf != "" and gs:
		for slot in u.equipment:
			var iid := str(u.equipment[slot])
			if iid == "":
				continue
			var st = gs.item(iid).get(gf, {})
			if st is Dictionary:
				m += int(st.get(what, 0)) + int(st.get("*", 0))
	if bool(mc.get("statuses", true)):
		m += int(u.hit_bonus)
	for t in _list("tags"):
		var tid := str(t.get("id", ""))
		if (tid == what or tid in invoke or bool(t.get("auto", false))) and has_tag(u, tid):
			m += int(t.get("roll_mod", 0))
	m += wound_mod(u)
	return _cap(m)


## resolution.stat_table [[max score, modifier], ...] ascending (Dungeon World: 3 -> -3 ... 18 -> +3);
## above the last row: the last row's modifier.
func stat_table_mod(v: int) -> int:
	var rows = _res().get("stat_table", [])
	if not rows is Array or rows.is_empty():
		return 0
	for row in rows:
		if row is Array and row.size() >= 2 and v <= int(row[0]):
			return int(row[1])
	return int(rows[rows.size() - 1][1]) if rows[rows.size() - 1] is Array else 0


func check_bonus(u, what: String) -> int:
	if _eng:
		return _eng.check_bonus(u, what)
	if _fc:
		return _fc.check_bonus(u, what)
	if _lp:
		return _lp.check_bonus(u, what)
	if _pc:
		return _pc.check_bonus(u, what)
	if _ch:
		return _ch.check_bonus(u, what)
	return unit_mod(u, what)


func _base_target(u, what: String) -> int:
	var bt := str(_res().get("base_target", "none"))
	var sk := _find("skills", what)
	var stat_id := str(sk.get("stat", "")) if not sk.is_empty() else what
	var rank := 0
	if u:
		var br = u.base.get("skill_ranks", {})
		rank = int(u.rs.get("skill_ranks", {}).get(what, br.get(what, 0) if br is Dictionary else 0))
	match bt:
		"stat": return stat_value(u, stat_id)
		"skill": return rank
		"stat_plus_skill": return stat_value(u, stat_id) + rank
	return 0


# --- Resources --------------------------------------------------------------------------------------

func meters() -> Array:
	return _list("resources").filter(func(r): return r is Dictionary and str(r.get("role", "meter")) == "meter")


func _holds(u, r: Dictionary) -> bool:
	return u != null and (str(r.get("who", "party")) == "all" or u.party_side())


func meter(u, rid: String) -> int:
	var r := _find("resources", rid)
	if u == null or r.is_empty():
		return 0
	if str(r.get("flag", "")) != "":
		var gs = _gs()
		return int(gs.flags.get(_meter_flag(u, r), int(r.get("start", 0)))) if gs else int(r.get("start", 0))
	return int(u.rs.get(rid, int(r.get("start", 0))))


## resources[].flag: the meter lives in this GameState flag ("{unit}" = the unit's id; without it the party shares one).
func _meter_flag(u, r: Dictionary) -> String:
	return str(r.get("flag", "")).replace("{unit}", str(u.unit_id) if u else "none")


func meter_shared(rid: String) -> bool:
	var f := str(_find("resources", rid).get("flag", ""))
	return f != "" and not "{unit}" in f


## Progress-track ticks (challenge family) or a tracker's value.
func track_ticks(tid: String) -> int:
	return _ch.track_ticks(tid) if _ch else track_value(tid)


func set_meter(u, rid: String, v: int) -> void:
	var r := _find("resources", rid)
	if str(r.get("flag", "")) != "":
		var g0 = _gs()
		if g0:
			g0.set_flag(_meter_flag(u, r), clampi(v, int(r.get("min", 0)), int(r.get("max", 99))))
		return
	var before := int(u.rs.get(rid, int(r.get("start", 0))))
	u.rs[rid] = clampi(v, int(r.get("min", 0)), int(r.get("max", 99)))
	# the party leader's meters can be read by conditions: meter_<id> (value) and meter_<id>_pct (0..1 of max)
	var gs = Engine.get_main_loop().root.get_node_or_null("GameState") if Engine.get_main_loop() is SceneTree else null
	if gs and u.faction == "party" and gs.party_ref.size() > 0 and gs.party_ref[0] == u:
		gs.set_flag("meter_" + rid, int(u.rs[rid]))
		gs.set_flag("meter_%s_pct" % rid, float(u.rs[rid]) / maxf(float(r.get("max", 1)), 1.0))
	# at_zero "down": emptying this meter takes the unit out (Disco Elysium's Morale)
	if str(r.get("at_zero", "")) == "down" and int(u.rs[rid]) <= int(r.get("min", 0)) and before > int(r.get("min", 0)) and u.alive:
		u.hp = 0
		u.take_damage(1, "")


func on_long_rest(u) -> void:
	if _eng:
		_eng.on_long_rest(u)
		return
	if _fc:
		_fc.on_long_rest(u)
		return
	if _pc:
		_pc.on_long_rest(u)
	for r in meters():
		if str(r.get("refresh", "never")) == "long_rest":
			set_meter(u, str(r["id"]), int(r.get("start", 0)))


func _better(a: Dictionary, b: Dictionary) -> Dictionary:
	var ra: int = RANK.get(result_of(int(a["value"])), 1)
	var rb: int = RANK.get(result_of(int(b["value"])), 1)
	if rb > ra or (rb == ra and int(b["value"]) > int(a["value"])):
		return b
	return a


## One roll for u; on a fail/fumble a holder of a meter with a "fail" spend pays it automatically.
func roll_for(u, mod: int, target := 0, keep_adv := 0) -> Dictionary:
	var r := roll_model(mod, target, keep_adv)
	r["spent"] = ""
	if RANK.get(result_of_roll(r), 1) > 1:
		return r
	for res in meters():
		if not _holds(u, res):
			continue
		for sp in res.get("spend", []):
			var cost := int(sp.get("cost", 1))
			if str(sp.get("on", "")) != "fail" or meter(u, str(res["id"])) < cost:
				continue
			set_meter(u, str(res["id"]), meter(u, str(res["id"])) - cost)
			var all_rolls: Array = r["rolls"]
			if str(sp.get("effect", "")) == "bump":
				r["value"] = int(r["value"]) + int(sp.get("amount", 1))
			else:
				var r2 := roll_model(mod, target, keep_adv)
				all_rolls = all_rolls + r2["rolls"]
				r = _better(r, r2)
			r["rolls"] = all_rolls
			r["spent"] = str(res.get("name", res["id"]))
			return r
	return r


# --- Checks ------------------------------------------------------------------------------------------

func _result_dict(r: Dictionary, dc: int) -> Dictionary:
	var b := band_for(int(r["value"]))
	var res := str(b.get("result", "fail"))
	var forced := str(r.get("forced", ""))
	if forced != "":
		res = forced
		for b2 in _list("bands"):
			if b2 is Dictionary and str(b2.get("result", "")) == forced:
				b = b2
				break
	var branch := ""
	if res == "partial" or res == "critical":
		branch = res
	return {"total": int(r["value"]), "roll": int(r["value"]), "rolls": r["rolls"], "bonus": int(r["mod"]), "dc": dc,
		"success": RANK.get(res, 1) >= 2, "tier": res, "result": res, "label": str(b.get("label", res.to_upper())),
		"branch": branch, "edge": str(r.get("spent", "")) != "", "spent": str(r.get("spent", ""))}


func check(u, what: String, dc: int, advantage := false, disadvantage := false) -> Dictionary:
	if _eng:
		return _eng.check(u, what, dc, advantage, disadvantage)
	if _fc:
		return _fc.check(u, what, dc, advantage, disadvantage)
	if _lp:
		return _lp.check(u, what, dc, advantage, disadvantage)
	if _pc:
		return _pc.check(u, what, dc, advantage, disadvantage)
	if _ch:
		return _ch.check(u, what, dc, advantage, disadvantage)
	return _check(u, what, dc, advantage, disadvantage, [])


func _check(u, what: String, dc: int, advantage: bool, disadvantage: bool, invoke: Array) -> Dictionary:
	var a := (1 if advantage else 0) - (1 if disadvantage else 0)
	var mod := unit_mod(u, what, invoke) + dc_mod(dc) + (a if _adv_mode() == "modifier" else 0)
	var target := dc_target(dc) + _base_target(u, what)
	var r := _result_dict(roll_for(u, mod, target, a if _adv_mode() == "keep" else 0), dc)
	_xp_on_fail(u, str(r["result"]))
	return r


## advancement.xp_on_fail: a party member's failed roll (check or attack) adds this to the party XP (PbtA: mark XP on a miss).
func _xp_on_fail(u, result: String) -> void:
	var n := int(_sec("advancement").get("xp_on_fail", 0))
	var gs = _gs()
	if n > 0 and gs and u and u.party_side() and RANK.get(result, 1) < 2:
		gs.party_xp += n


## Dialogue/interactable check: "invoke": [tag ids]; "risk": n harm on a fail (risk_partial of it on a partial).
## A coroutine (the fate_core family opens its roll screen): the dialogue box awaits it. Callers that can't
## await (tests) use check_def_sync, which every other family runs.
func check_def(u, c: Dictionary, dc: int, advantage := false) -> Dictionary:
	if _eng:
		return await _eng.check_def(u, c, dc, advantage)
	if _fc:
		return await _fc.check_def(u, c, dc, advantage)
	return check_def_sync(u, c, dc, advantage)


func check_def_sync(u, c: Dictionary, dc: int, advantage := false) -> Dictionary:
	if _fc:
		return _fc.check(u, str(c.get("skill", "")), dc, advantage)
	if _lp:
		return _lp.check_def(u, c, dc, advantage)
	if _pc:
		return _pc.check(u, str(c.get("skill", "")), dc, advantage)
	if _ch:
		return _ch.check(u, str(c.get("skill", "")), dc, advantage)
	var inv = c.get("invoke", [])
	var r := _check(u, str(c.get("skill", "")), dc, advantage, false, inv if inv is Array else [])
	var notes: Array = []
	if r["edge"]:
		notes.append("%s spent: rolled again." % r["spent"])
	var risk := int(c.get("risk", 0))
	if risk > 0 and u and RANK.get(str(r["result"]), 1) < 3:
		var harm := risk if RANK.get(str(r["result"]), 1) < 2 else int(risk * float(_sec("harm").get("risk_partial", 0.5)))
		if harm > 0:
			notes.append("%s takes %d harm." % [u.display_name, u.take_damage(harm)])
	if not notes.is_empty():
		r["note"] = " ".join(notes)
	return r


func stat_save(u, stat: String, dc: int) -> bool:
	if _eng:
		return _eng.stat_save(u, stat, dc)
	if _fc:
		return _fc.stat_save(u, stat, dc)
	if _lp:
		return _lp.stat_save(u, stat, dc)
	if _pc:
		return bool(_pc.saving_throw(u, stat, dc)["success"])
	return bool(check(u, stat, dc)["success"])


func saving_throw(u, stat: String, dc: int, advantage := false) -> Dictionary:
	if _eng:
		return _eng.saving_throw(u, stat, dc, advantage)
	if _fc:
		return _fc.saving_throw(u, stat, dc, advantage)
	if _lp:
		return _lp.check(u, "save_" + stat, dc, advantage)
	if _pc:
		return _pc.saving_throw(u, stat, dc, advantage)
	if _ch:
		return _ch.check(u, _ch.save_stat(stat), dc, advantage)
	return check(u, stat, dc, advantage)


func opposed_roll(_stat_block: Dictionary, _stat: String) -> int:
	if _eng:
		return _eng.opposed_roll(_stat_block, _stat)
	if _fc:
		return _fc.opposed_roll(_stat_block, _stat)
	if _lp:
		return _lp.opposed_roll(_stat_block, _stat)
	if _pc:
		return _pc.opposed_roll(_stat_block, _stat)
	if _ch:   # the other side is one challenge die
		return Dice.roll("1d%d" % _ch.challenge_die())
	return int(_sec("difficulty").get("opposed", 10))


func save_fail_chance(u, stat: String, dc: int) -> float:
	if _eng:
		return _eng.save_fail_chance(u, stat, dc)
	if _fc:
		return _fc.save_fail_chance(u, stat, dc)
	if _lp:
		return _lp.save_fail_chance(u, stat, dc)
	if _pc:
		return _pc.save_fail_chance(u, stat, dc)
	if _ch:
		return _ch.save_fail_chance(u, stat)
	return 1.0 - p_result(unit_mod(u, stat) + dc_mod(dc), ["partial", "success", "critical"], dc_target(dc) + _base_target(u, stat))


func has_partial_results() -> bool:
	if _eng:
		return _eng.has_partial_results()
	if _fc:
		return true
	if _lp or _pc:
		return false
	return _list("bands").any(func(b): return b is Dictionary and str(b.get("result", "")) == "partial")


# --- Presentation of checks ---------------------------------------------------------------------------

func die_faces() -> int:
	if _eng:
		return _eng.die_faces()
	if _fc:
		return 3
	if _lp:
		return _lp.faces()
	if _pc:
		return 100
	if _ch:
		return _ch.action_die()
	return 3 if family() == "fate" else _faces()


func dc_text(dc: int) -> String:
	if _eng:
		return _eng.dc_text(dc)
	if _fc:
		return _fc.dc_text(dc)
	if _lp:
		return _lp.dc_text(dc)
	if _pc:
		return _pc.dc_text(dc)
	if str(_sec("difficulty").get("text", "")) != "":
		return str(_sec("difficulty")["text"])   # fixed bands, dc unused (PbtA: "2d6: 10+ / 7-9 / 6-")
	if str(_sec("difficulty").get("mode", "ladder")) == "target":
		return "Target %d" % dc
	return str(_rung(dc).get("label", "DC %d" % dc))


func dc_hint() -> String:
	if _eng:
		return _eng.dc_hint()
	if _fc:
		return _fc.dc_hint()
	if _lp:
		return _lp.dc_hint()
	if _pc:
		return _pc.dc_hint()
	return str(_sec("difficulty").get("hint", "Difficulty number."))


func bonus_text(bonus: int) -> String:
	if _eng:
		return _eng.bonus_text(bonus)
	if _fc:
		return _fc.bonus_text(bonus)
	if _lp:
		return _lp.bonus_text(bonus)
	if _pc:
		return "%d%%" % bonus
	var w := str(_sec("text").get("bonus_word", ""))
	if w == "":
		return "%+d" % bonus
	return "even" if bonus == 0 else "%+d %s" % [bonus, w]


func roll_text(r: Dictionary) -> String:
	if _eng:
		return _eng.roll_text(r)
	if _fc:
		return _fc.roll_text(r)
	if _lp:
		return _lp.roll_text(r)
	if _pc:
		return _pc.roll_text(r)
	if _ch and r.has("challenge"):
		return _ch.roll_text(r)
	var rolls: Array = r.get("rolls", [r["roll"]])
	var s := "[ %s ]" % " ".join(rolls.map(func(x): return str(x)))
	if family() == "pool_keep" and rolls.size() > 1 and bool(_sec("text").get("keep_text", true)):
		s += " keep %s: %d" % ["best" if int(r.get("bonus", 0)) >= 0 else "worst", int(r["roll"])]
	elif family() != "pool_keep":
		s += " = %d" % int(r["roll"])
	return s


func roll_text_short(r: Dictionary) -> String:
	if _eng:
		return _eng.roll_text_short(r)
	if _fc:
		return _fc.roll_text_short(r)
	if _lp:
		return _lp.roll_text_short(r)
	if _pc:
		return _pc.roll_text_short(r)
	if _ch and r.has("challenge"):
		return _ch.roll_text_short(r)
	return "[%d]" % int(r["roll"])


func result_text(r: Dictionary) -> String:
	if _eng:
		return _eng.result_text(r)
	if _fc:
		return _fc.result_text(r)
	if _lp or _pc:
		return super.result_text(r)
	return str(r.get("label", band_for(int(r.get("roll", 0))).get("label", "")))


# --- Combat -------------------------------------------------------------------------------------------

func _combat() -> Dictionary:
	return _sec("combat")


func initiative(u) -> int:
	if _eng:
		return _eng.initiative(u)
	if _fc:
		return _fc.initiative(u)
	if _lp:
		return _lp.initiative(u)
	if _pc:
		return _pc.initiative(u)
	if _ch:
		return _ch.initiative(u)
	var sk := str(_combat().get("initiative_skill", ""))
	if str(_combat().get("turn_order", "party_first")) == "party_first":
		return (100 if u.party_side() else 0) + unit_mod(u, sk) * 2 + randi() % 2
	return int(roll_model(unit_mod(u, sk))["value"]) * 10 + randi() % 10


func attack_bonus(user, ability: Dictionary) -> int:
	if _eng:
		return _eng.attack_bonus(user, ability)
	if _lp:
		return _lp.combat_dice(user)
	if _fc:
		return _fc.attack_bonus(user, ability)
	if _pc:
		return _pc.attack_bonus(user, ability)
	if _ch:
		return _ch.attack_bonus(user, ability)
	if user.party_side() or str(_combat().get("enemy_attack", "target_defends")) == "roll":
		if not user.party_side():
			return int(user.base.get("attack", 0)) + int(user.hit_bonus) + wound_mod(user)
		return unit_mod(user, attack_skill(ability))
	return 0


## The check an attack rolls: the ability's "skill", else its "move" (PbtA), else combat.default_skill.
func attack_skill(ability: Dictionary) -> String:
	return str(ability.get("skill", ability.get("move", _combat().get("default_skill", ""))))


func defense(u) -> int:
	if _eng:
		return _eng.defense(u)
	if _lp:
		return _lp.combat_dice(u)
	if _fc:
		return _fc.defense(u)
	if _ch or _pc:
		return 0
	return int(u.ac)


func armor_mode() -> String:
	return str(_sec("harm").get("armor_mode", "steps"))


func defend_mod(u) -> int:
	return _cap(unit_mod(u, str(_combat().get("defend_skill", ""))) + (int(u.ac) if armor_mode() == "steps" else 0))


## Encodes the situation for hit_chance/attack_roll (they get no units):
## >= 1500: the target rolls to defend with (value - 2000); 400..1499: the attacker rolls with (value - 500)
## armor against it; below 400: a target number to beat.
func defense_against(attacker, target) -> int:
	if _eng:
		return _eng.defense_against(attacker, target)
	if _lp:
		return _lp.combat_dice(target)
	if _fc:
		return _fc.defense(target)
	if _pc:
		return 0
	if _ch:
		return 0
	if str(_combat().get("party_attack" if attacker.party_side() else "enemy_attack", "")) == "auto":
		return AUTO_HIT   # Cairn: attacks always hit; only damage is rolled
	if attacker.party_side() or str(_combat().get("enemy_attack", "target_defends")) == "roll":
		match armor_mode():
			"steps": return STEPS_BASE + int(target.ac)
			"target": return int(target.ac)
		return STEPS_BASE
	return DEFEND_BASE + defend_mod(target)


func attack_roll(user, ability: Dictionary, target, adv: bool, dis: bool, bonus: int, target_defense: int) -> Dictionary:
	if _eng:
		return _eng.attack_roll(user, ability, target, adv, dis, bonus, target_defense)
	if _fc:
		return _fc.attack_roll(user, ability, target, adv, dis, bonus, target_defense)
	if _lp:
		return _lp.attack_roll(user, bonus, target_defense)
	if _pc:
		return _pc.attack_roll(user, ability, target, adv, dis, bonus, target_defense)
	if _ch:
		return _ch.attack_roll(user, ability, target)
	var a := (1 if adv else 0) - (1 if dis else 0)
	var km := _adv_mode() == "keep"
	if target_defense >= AUTO_HIT:
		return {"roll": 0, "total": 0, "hit": true, "crit": false, "tier": "success", "rolls": [], "note": "hits automatically"}
	if target_defense >= 1500:   # the target defends
		var dm := target_defense - DEFEND_BASE - (0 if km else a)
		var d := roll_for(target, dm, 0, -a if km else 0)
		var t := result_of(int(d["value"]))
		var avoided: bool = RANK.get(t, 1) >= 3
		var out := {"roll": int(d["value"]), "total": int(d["value"]), "hit": not avoided, "crit": false, "tier": t, "rolls": d["rolls"],
			"damage_scale": float(_combat().get("defend_partial_damage", 0.5)) if t == "partial" else 1.0,
			"note": "%s defends: %s%s" % [target.display_name, band_for(int(d["value"])).get("label", t), " (%s)" % d["spent"] if d["spent"] != "" else ""]}
		var gm := str(ability.get("gm_move", ""))
		if gm != "":   # gm_moves: the threat's move names what happens (and may move a tracker on a hit)
			out["gm_move"] = gm
			out["note"] = "GM move: %s; %s" % [str(_find("gm_moves", gm).get("name", ability.get("name", gm))), out["note"]]
		return out
	var mod := bonus + (0 if km else a)
	var tgt := 0
	if target_defense >= 400:
		mod -= target_defense - STEPS_BASE
	else:
		tgt = target_defense
	var r := roll_for(user, mod, tgt, a if km else 0)
	var t2 := result_of(int(r["value"]))
	var sk := attack_skill(ability)
	var res := {"roll": int(r["value"]), "total": int(r["value"]), "hit": RANK.get(t2, 1) >= 2, "crit": t2 == "critical", "tier": t2, "rolls": r["rolls"],
		"note": "%s %s%s" % [check_label(sk), band_for(int(r["value"])).get("label", t2), " (%s)" % r["spent"] if r["spent"] != "" else ""]}
	# a skill's own outcome for this result (PbtA moves): skills[].on_partial / on_fail / ...
	var eff = _find("skills", sk).get("on_" + t2, {})
	if eff is Dictionary and user.party_side():
		if bool(eff.get("counter", false)):
			res["counter"] = true   # the target hits back (attack_resolved hook)
		if str(eff.get("damage_minus", "")) != "":
			res["damage_mod"] = -Dice.roll(str(eff["damage_minus"]))
		if str(eff.get("status", "")) != "":
			res["self_status"] = [str(eff["status"]), int(eff.get("rounds", 2))]
	_xp_on_fail(user, t2)
	return res


func hit_chance(bonus: int, target_defense: int, adv: bool, dis: bool) -> float:
	if _eng:
		return _eng.hit_chance(bonus, target_defense, adv, dis)
	if _fc:
		return _fc.hit_chance(bonus, target_defense, adv, dis)
	if _lp:
		return _lp.win_chance(bonus, target_defense)
	if _pc:
		return _pc.hit_chance(bonus, target_defense, adv, dis)
	if _ch:
		return _ch.hit_chance(bonus + (1 if adv else 0) - (1 if dis else 0))
	var a := (1 if adv else 0) - (1 if dis else 0)
	var km := _adv_mode() == "keep"
	if target_defense >= AUTO_HIT:
		return 1.0
	if target_defense >= 1500:
		return 1.0 - p_result(target_defense - DEFEND_BASE - (0 if km else a), ["success", "critical"], 0, -a if km else 0)
	var mod := bonus + (0 if km else a)
	var tgt := 0
	if target_defense >= 400:
		mod -= target_defense - STEPS_BASE
	else:
		tgt = target_defense
	return p_result(mod, ["partial", "success", "critical"], tgt, a if km else 0)


## combat.class_damage_field: "CLASS" in an ability's damage is that field of the user's class (PbtA: the playbook die).
func damage_expr(user, _ability: Dictionary, expr: String) -> String:
	if _eng:
		return _eng.damage_expr(user, _ability, expr)
	var f := str(_combat().get("class_damage_field", ""))
	if f != "" and expr.contains("CLASS"):
		expr = expr.replace("CLASS", str(user.class_def().get(f, "1d6")))
	return expr


func crit_extra(_dmg_expr: String) -> int:
	if _eng:
		return _eng.crit_extra(_dmg_expr)
	return 0   # final_damage applies combat.critical_damage


func damage_mod(_u, _stat: String) -> int:
	if _eng:
		return _eng.damage_mod(_u, _stat)
	return 0


static func dice_max(expr: String) -> int:
	var rx := RegEx.create_from_string("^(\\d*)d(\\d+)([+-]\\d+)?$")
	var m := rx.search(expr.replace(" ", ""))
	if m == null:
		return int(expr) if expr.is_valid_int() else 0
	var n := int(m.get_string(1)) if m.get_string(1) != "" else 1
	return n * int(m.get_string(2)) + (int(m.get_string(3)) if m.get_string(3) != "" else 0)


func final_damage(_user, _ability: Dictionary, target, dmg: int, dmg_expr: String, roll: Dictionary) -> int:
	if _eng:
		return _eng.final_damage(_user, _ability, target, dmg, dmg_expr, roll)
	if _lp:
		return _lp.final_damage(dmg, roll)
	if _pc:
		return _pc.final_damage(_user, _ability, target, dmg, dmg_expr, roll)
	if _fc:
		return _fc.final_damage(_user, _ability, target, dmg, dmg_expr, roll)
	if _ch:
		return _ch.final_damage(_user, target, dmg, roll)
	var c := _combat()
	var t := str(roll.get("tier", ""))
	if str(c.get("damage", "weapon")) == "by_band" and t != "":
		dmg = int(c.get("damage_by_band", {}).get(t, dmg))
	elif t == "critical":
		match str(c.get("critical_damage", "none")):
			"double": dmg *= 2
			"max": dmg = maxi(dmg, dice_max(dmg_expr))
	var scale := float(roll.get("damage_scale", 1.0))
	if dmg > 0 and scale < 1.0:
		# combat.partial_damage_rounding: "up" (default; at least 1) or "down" (PbtA: half of 1 is 0)
		dmg = floori(dmg * scale) if str(c.get("partial_damage_rounding", "up")) == "down" else maxi(ceili(dmg * scale), 1)
	dmg += int(roll.get("damage_mod", 0))   # a skill's on_<result>.damage_minus
	if armor_mode() == "reduce" and target:
		dmg -= armor_after_piercing(target, _ability)
	dmg = maxi(dmg, 0)
	var ab := str(_sec("harm").get("absorb", ""))
	if ab != "" and target and _holds(target, _find("resources", ab)) and dmg > 0:
		var r := _find("resources", ab)
		var room := int(r.get("max", 0)) - meter(target, ab)
		var soak := mini(room, dmg)
		set_meter(target, ab, meter(target, ab) + soak)
		dmg -= soak
	if target:
		target.rs["_last_hit"] = dmg   # the zero-hp table reads "hp lost by this hit"
	return dmg


# --- Reaching 0 hp ----------------------------------------------------------------------------------
# harm.zero_hp: "down" (default: the unit drops) | "stand" (it keeps going at 0 hp; only overflow or a
# table row puts it down). harm.overflow: harm past 0 comes off a stat, then a save on it. harm.zero_table:
# rows keyed on the hp the hit took, run when hp lands on exactly 0 ("exact") or at any 0 ("any").

func on_zero_hp(u, overflow: int) -> bool:
	if _eng:
		return _eng.on_zero_hp(u, overflow)
	var h := _sec("harm")
	var stand := str(h.get("zero_hp", "down")) == "stand"
	var ov = h.get("overflow", {})
	if overflow > 0 and ov is Dictionary and str(ov.get("stat", "")) != "":
		var sid := str(ov["stat"])
		var own: Dictionary = u.rs.get("stats", {})
		own[sid] = maxi(stat_value(u, sid) - overflow, 0)
		u.rs["stats"] = own
		_post("%s loses %d %s (now %d)." % [u.display_name, overflow, check_label(sid), int(own[sid])])
		var failed := int(own[sid]) <= 0 or not bool(check(u, sid, int(ov.get("save_dc", 0)))["success"])
		if failed:
			var st := str(ov.get("fail_status", ""))
			if st != "":
				u.add_status(st, int(ov.get("rounds", 99)))
			_post("%s fails the %s save%s" % [u.display_name, check_label(sid), " and is taken out!" if bool(ov.get("fail_down", true)) else "."])
			if bool(ov.get("fail_down", true)):
				u.hp = 0
				return false
		u.hp = 0
		return stand
	var zt = h.get("zero_table", {})
	if zt is Dictionary and not zt.get("rows", []).is_empty() and (overflow == 0 or str(zt.get("when", "exact")) == "any"):
		if not apply_zero_row(u, int(u.rs.get("_last_hit", 0))):
			u.hp = 0
			return false
	u.hp = 0
	return stand


## Run the zero-hp table row for a hit that took `lost` hp. Returns false if the row puts the unit down.
func apply_zero_row(u, lost: int) -> bool:
	var row := zero_row(lost)
	if row.is_empty():
		return true
	var ok := true
	var save := str(row.get("save", ""))
	if save != "":
		ok = bool(check(u, save, int(row.get("save_dc", 0)))["success"])
	_post("%s: %s%s" % [u.display_name, str(row.get("name", "Scar")), (" (%s save %s)" % [check_label(save), "passed" if ok else "failed"]) if save != "" else ""])
	if str(row.get("text", "")) != "":
		_post("  " + str(row["text"]))
	if str(row.get("status", "")) != "":
		u.add_status(str(row["status"]), int(row.get("rounds", 99)))
	if ok and str(row.get("max_hp_dice", "")) != "":
		var r := Dice.roll(str(row["max_hp_dice"]))
		var bonus := int(u.rs.get("max_hp_bonus", 0))
		var base_max := int(u.max_hp) - bonus
		match str(row.get("max_hp_mode", "raise")):
			"add": bonus += r
			"set": bonus = r - base_max
			_: bonus = maxi(bonus, r - base_max)   # raise: take the roll if it beats max hp
		u.rs["max_hp_bonus"] = bonus
		u.max_hp = base_max + bonus
		_post("  max %s: %d" % [health_label(), u.max_hp])
	var st_id := str(row.get("stat", ""))
	if ok and st_id != "" and str(row.get("stat_dice", "")) != "":
		var r2 := Dice.roll(str(row["stat_dice"]))
		var own: Dictionary = u.rs.get("stats", {})
		var cur := stat_value(u, st_id)
		match str(row.get("stat_mode", "raise")):
			"add": cur += r2
			"set": cur = r2
			_: cur = maxi(cur, r2)
		own[st_id] = cur
		u.rs["stats"] = own
		_post("  %s: %d" % [check_label(st_id), cur])
	return not bool(row.get("down", false))


func zero_row(lost: int) -> Dictionary:
	for row in _sec("harm").get("zero_table", {}).get("rows", []):
		if row is Dictionary and lost >= int(row.get("min", 0)) and lost <= int(row.get("max", 999)):
			return row
	return {}


func _post(text: String) -> void:
	print("[custom] ", text)
	var ml = Engine.get_main_loop()
	if ml is SceneTree and ml.current_scene != null and "hud" in ml.current_scene and ml.current_scene.hud != null:
		ml.current_scene.hud.post(text)


func effect_dc(_u) -> int:
	if _eng:
		return _eng.effect_dc(_u)
	if _fc:
		return _fc.effect_dc(_u)
	if _pc:
		return _pc.effect_dc(_u)
	return 10


func attach(rules_node: Node) -> void:
	if _eng:
		_eng.attach(rules_node)
		return
	rules_node.hook("attack_resolved", _on_attack)
	rules_node.hook("unit_abilities", _on_unit_abilities)


## Abilities a creator pick or a level-up pick gave (Unit.rs["abilities"]).
func _on_unit_abilities(ctx: Dictionary) -> void:
	var u = ctx.get("unit")
	if u == null:
		return
	var abil: Array = ctx["abilities"]
	var own = u.rs.get("abilities", [])
	if not own is Array:
		own = u.base.get("rs", {}).get("abilities", []) if u.base.get("rs", {}) is Dictionary else []
	for a in own:
		if not str(a) in abil:
			abil.append(str(a))


func _on_attack(ctx: Dictionary) -> void:
	if _pc or _fc:
		return
	if _ch:
		_ch.on_attack(ctx)
		return
	var roll: Dictionary = ctx.get("roll", {})
	var user = ctx["user"]
	var op = _combat().get("on_partial_attack", {})
	if op is Dictionary and str(op.get("status", "")) != "" and user.party_side() and str(roll.get("tier", "")) == "partial" and user.alive \
			and not roll.has("damage_scale"):
		user.add_status(str(op["status"]), int(op.get("rounds", 2)))
	if roll.has("self_status") and user.alive:
		user.add_status(str(roll["self_status"][0]), int(roll["self_status"][1]))
	var gm := _find("gm_moves", str(roll.get("gm_move", "")))
	if str(gm.get("track", "")) != "" and ctx.get("hit", false):
		for line in track(str(gm["track"]), int(gm.get("add", 1))):
			_post("  " + str(line))
	var target = ctx.get("target")
	if roll.get("counter", false) and target and is_instance_valid(target) and target.alive and user.alive and ctx.has("combat"):
		_counter(target, user, ctx["combat"])
	if target and target.alive:
		for th in _sec("harm").get("thresholds", []):
			if int(target.hp) <= int(th.get("at", 0)) and str(th.get("status", "")) != "":
				target.add_status(str(th["status"]), int(th.get("rounds", 99)))


## Armor that soaks this ability's damage (armor_mode "reduce"): the target's armor less the ability's "piercing".
func armor_after_piercing(target, ability: Dictionary) -> int:
	return maxi(int(target.ac) - int(ability.get("piercing", 0)), 0)


## A counter-blow: the target's first plain attack in reach hits back, armor soaking it (skills[].on_<result>.counter).
func _counter(t, u, combat) -> void:
	for aid in t.abilities:
		var a: Dictionary = t.ability(aid)
		if str(a.get("type", "attack")) != "attack" or a.has("save"):
			continue
		if MoveRules.flat_dist(t.global_position, u.global_position) > float(a.get("range", 1.6)) + 0.4:
			return
		var dmg := Dice.roll(combat.damage_expr(t, a))
		if armor_mode() == "reduce":
			dmg -= armor_after_piercing(u, a)
		dmg = maxi(dmg, 0)
		var taken: int = u.take_damage(dmg, str(a.get("element", ""))) if dmg > 0 else 0
		_post("  %s hits back (%s): %d" % [t.display_name, a.get("name", aid), taken])
		return


# --- Units ----------------------------------------------------------------------------------------------

func recalc(u, m: Dictionary) -> void:
	if _eng:
		_eng.recalc(u, m)
		return
	if _lp:
		_lp.recalc(u, m)
		return
	if _pc:
		_pc.recalc(u, m)
		return
	if _fc:
		_fc.recalc(u, m)
		return
	var seed = u.base.get("rs", {})   # creator-made characters: their starting rules state (stats, tags, text...)
	if seed is Dictionary:
		for k in seed:
			if not u.rs.has(k):
				u.rs[k] = seed[k].duplicate(true) if (seed[k] is Dictionary or seed[k] is Array) else seed[k]
	for sk in u.rs.get("skills", []):
		if not sk in u.proficient_skills:
			u.proficient_skills.append(sk)
	var h := _sec("harm")
	var cd: Dictionary = u.class_def()
	if not cd.is_empty():
		u.max_hp = int(cd.get(str(h.get("hp_field", "hp")), 6)) + int(m.get("hp", 0))
		if str(h.get("hp_stat", "")) != "":   # PbtA: base HP + the CON score
			u.max_hp += stat_value(u, str(h["hp_stat"]))
	else:
		u.max_hp = int(u.base.get("hp", 4)) + int(m.get("hp", 0))
	u.max_hp += int(u.rs.get("max_hp_bonus", 0))   # zero-hp table rows (Cairn scars)
	var armor := clampi(int(u.base.get(str(h.get("armor_field", "armor")), 0)) + int(m.get("ac", 0)), 0, int(h.get("armor_max", 99)))
	u.ac = armor + (int(h.get("defense_base", 0)) if armor_mode() == "target" else 0)
	if _ch:
		_ch.recalc(u, m)


# --- Trackers and dialogue events ---------------------------------------------------------------------

func _flag_prefix() -> String:
	return str(sys().get("tracker_flag_prefix", "track_"))


func track_value(tid: String) -> int:
	var gs = _gs()
	var def: Dictionary = _sec("trackers").get(tid, {})
	return int(gs.flags.get(_flag_prefix() + tid, int(def.get("start", 0)))) if gs else 0


func track(tid: String, add: int) -> Array:
	var gs = _gs()
	var def: Dictionary = _sec("trackers").get(tid, {})
	if gs == null or def.is_empty():
		return []
	var mx := int(def.get("max", 4))
	var v := clampi(track_value(tid) + add, 0, mx)
	gs.set_flag(_flag_prefix() + tid, v)
	if v >= mx:
		gs.set_flag("%s%s_full" % [_flag_prefix(), tid], true)
	return ["%s: %d / %d%s" % [def.get("name", tid), v, mx, " (full!)" if v >= mx else ""]]


## {"clock": id, "add": n} | {"harm": n, "who": "leader"|"all"} | {"resource": id, "add": n} | {<meter id>: n}
func dialogue_event(ev: Dictionary, party: Array) -> Array:
	if _eng:
		return _eng.dialogue_event(ev, party)
	var out: Array = []
	if _fc and ev.has("do"):   # compel / fate points
		return _fc.dialogue_event(ev, party)
	if _pc and ev.has("sanity"):
		out.append_array(_pc.dialogue_event(ev, party))
	if _ch and ev.has("do"):   # progress tracks, oracles, meters (challenge family)
		return _ch.dialogue_event(ev, party)
	if ev.has("clock") or ev.has("track"):   # "track" = the coded PbtA spelling
		out.append_array(track(str(ev.get("clock", ev.get("track", ""))), int(ev.get("add", 1))))
	if ev.has("harm"):
		var who: Array = party.filter(func(u): return u.alive)
		if str(ev.get("who", "leader")) != "all" and not who.is_empty():
			who = [who[0]]
		for u in who:
			out.append("%s takes %d harm." % [u.display_name, u.take_damage(int(ev["harm"]))])
	if bool(ev.get("advance", false)):   # a milestone: every party member gains a level
		for u in party:
			if advance(u):
				out.append("%s reaches level %d." % [u.display_name, u.level])
	for r in meters():
		var rid := str(r["id"])
		var amount := 0
		if str(ev.get("resource", "")) == rid:
			amount = int(ev.get("add", 1))
		elif ev.has(rid):
			amount = int(ev[rid])
		else:
			continue
		for u in party:
			if _holds(u, r):
				set_meter(u, rid, meter(u, rid) + amount)
		out.append("%s %+d for the party." % [r.get("name", rid), amount])
	return out


# --- Advancement -----------------------------------------------------------------------------------------

func level_cap() -> int:
	if _eng:
		return _eng.level_cap()
	if _fc:
		return 30
	var a := _sec("advancement")
	return 1 if str(a.get("mode", "none")) == "none" else int(a.get("level_cap", 1))


func xp_for_level(level: int) -> int:
	if _eng:
		return _eng.xp_for_level(level)
	if _fc:
		return maxi(0, level - 1) * _fc.growth_xp()
	var xp: Array = _sec("advancement").get("xp", [])
	if level <= 1 or xp.is_empty():
		return 0
	return int(xp[mini(level - 2, xp.size() - 1)])


func can_level_up(u) -> bool:
	if _eng:
		return _eng.can_level_up(u)
	if _fc:
		return _fc.can_level_up(u)
	if has_unspent(u):
		return true   # grants left to spend (the level-up dialog)
	if str(_sec("advancement").get("mode", "none")) != "xp":
		return false
	return xp_reached(u)


## The shared party XP reached the next level (and the cap allows it).
func xp_reached(u) -> bool:
	var gs = _gs()
	return str(_sec("advancement").get("mode", "none")) == "xp" and gs != null and u.level < level_cap() \
		and int(gs.party_xp) >= xp_for_level(u.level + 1)


func proficiency(_level: int) -> int:
	if _eng:
		return _eng.proficiency(_level)
	return 0


# --- Presentation -------------------------------------------------------------------------------------------

func health_label() -> String:
	if _eng:
		return _eng.health_label()
	if _fc:
		return "Stress"
	if _lp or _pc:
		return "HP"
	var hp := _list("resources").filter(func(r): return r is Dictionary and str(r.get("role", "")) == "hp")
	return str(hp[0].get("name", "HP")) if not hp.is_empty() else "HP"


func defense_label() -> String:
	if _eng:
		return _eng.defense_label()
	if _fc:
		return "Def"
	if _pc:
		return "Armour"
	if _lp:
		return "Dice"
	if _ch:
		return "Rank"
	return "Armor" if armor_mode() != "target" else "Defense"


func hud_line(u) -> String:
	if _eng:
		return _eng.hud_line(u)
	var parts: Array = []
	for r in meters():
		if bool(r.get("hud", false)) and _holds(u, r):
			parts.append("%s %d" % [r.get("name", r["id"]), meter(u, str(r["id"]))])
	return "   ".join(parts)


func sheet_lines(u) -> Array:
	if _eng:
		return _eng.sheet_lines(u)
	if _fc:
		return _fc.sheet_lines(u)
	if _lp:
		return _lp.sheet_lines(u)
	if _pc:
		return _pc.sheet_lines(u)
	if _ch:
		return _ch.sheet_lines(u)
	var sk: Array = u.proficient_skills.map(func(k): return check_label(str(k)))
	var lines := ["%s %d / %d   %s %d   Move %.0f m" % [health_label(), u.hp, u.max_hp, defense_label(), u.ac, u.speed]]
	var ml := hud_line(u)
	if ml != "":
		lines.append(ml)
	if not stats().is_empty():
		lines.append("   ".join(Array(stats()).map(func(s): return "%s %d" % [check_label(s), stat_value(u, s)])))
	lines.append("Skills: %s" % (", ".join(sk) if not sk.is_empty() else "none"))
	for t in _list("tags"):
		if has_tag(u, str(t["id"])):
			var own: Dictionary = u.rs.get("tags", {})
			lines.append("%s: %s" % [t.get("name", t["id"]), own.get(t["id"], u.base.get("tags", {}).get(t["id"], ""))])
	var gear: Array = u.rs.get("gear", [])
	if not gear.is_empty():
		lines.append("Gear: " + ", ".join(gear))
	var txt: Dictionary = u.rs.get("text", {})
	for k in txt:
		if str(txt[k]) != "":
			lines.append("%s: %s" % [str(k).capitalize(), txt[k]])
	if has_unspent(u):
		lines.append("To spend: " + ", ".join(unspent(u).keys().filter(func(k): return int(unspent(u)[k]) > 0).map(func(k): return "%d %s" % [int(unspent(u)[k]), str(k).replace("_", " ")])))
	for tid in _sec("trackers"):
		lines.append("%s %d / %d" % [_sec("trackers")[tid].get("name", tid), track_value(tid), int(_sec("trackers")[tid].get("max", 4))])
	return lines


func ui_path(kind: String) -> String:
	if _eng:
		return _eng.ui_path(kind)
	if _fc:
		return {"creator": "res://scenes/fate_creator.tscn", "level_up": "res://scripts/rulesets/custom/fate_advance_dialog.gd"}.get(kind, "")
	if _pc:
		return "res://scenes/brp_creator.tscn" if kind == "creator" else ""
	if _lp:
		return "res://scenes/character_creator.tscn" if kind == "creator" else ""
	match kind:
		"creator": return "res://scenes/custom_creator.tscn"
		"level_up": return "res://scripts/rulesets/custom/level_up_dialog.gd"
	return ""


# --- Creator steps (format 3: creator.steps; docs/system_format.md) ------------------------------------------

const STEP_TYPES := ["name_look", "class", "background", "stats", "skills", "tags", "gear", "picks", "resources", "text"]
const STAT_MODES := ["array", "point_buy", "fixed", "roll"]


## The creator's ordered steps. Files without creator.steps (format 1/2) get the steps the old stub meant:
## name and look, class (with its picks), background if any, stats if any.
func creator_steps() -> Array:
	var cr := _creator()
	var st = cr.get("steps", null)
	if st is Array:
		return st.filter(func(x): return x is Dictionary)
	var out: Array = [{"id": "identity", "type": "name_look", "title": "Identity", "required": true}]
	out.append({"id": "class", "type": "class", "title": str(cr.get("picks_title", "Class")), "required": true})
	if not backgrounds().is_empty():
		out.append({"id": "background", "type": "background", "title": "Background", "required": true})
	if not _list("stats").is_empty():
		var arr: Array = cr.get("array", [])
		out.append({"id": "stats", "type": "stats", "title": "Stats", "mode": "array" if arr.size() == _list("stats").size() else "fixed",
			"array": arr, "required": true})
	return out


## A named list (top-level "lists") of things picks/gear steps and advancement picks choose from.
func pick_list(lid: String) -> Dictionary:
	return _find("lists", lid)


func list_entry(lid: String, eid: String) -> Dictionary:
	for e in pick_list(lid).get("entries", []):
		if e is Dictionary and str(e.get("id", "")) == eid:
			return e
	return {}


## Point-buy cost of one value: the cost table's entry (records {"value", "cost"}), else 1 per point above min.
static func point_cost(step: Dictionary, v: int) -> int:
	for c in step.get("cost", []):
		if c is Dictionary and int(c.get("value", -999)) == v:
			return int(c.get("cost", 0))
	return v - int(step.get("min", 0))


## "NdX", "NdX+M", "NdX-M" -> [n, x, m]; [] if not dice.
static func parse_dice(expr: String) -> Array:
	var re := RegEx.create_from_string("^\\s*(\\d*)d(\\d+)\\s*([+-]\\s*\\d+)?\\s*$")
	var m := re.search(expr)
	if m == null:
		return []
	var n := int(m.get_string(1)) if m.get_string(1) != "" else 1
	return [n, int(m.get_string(2)), int(m.get_string(3).replace(" ", "")) if m.get_string(3) != "" else 0]


# --- Level up: spend the grants advancement.per_level counts --------------------------------------------------

func _adv() -> Dictionary:
	return _sec("advancement")


func unspent(u) -> Dictionary:
	var g = u.rs.get("unspent", {})
	return g if g is Dictionary else {}


func has_unspent(u) -> bool:
	for k in unspent(u):
		if int(unspent(u)[k]) > 0:
			return true
	return false


## Gain a level (xp reached, or a milestone event): add per_level's grants to rs.unspent.
func advance(u) -> bool:
	if u.level >= level_cap():
		return false
	u.level += 1
	var g := unspent(u).duplicate()
	var pl = _adv().get("per_level", {})
	if pl is Dictionary:
		for k in ["stat_points", "skill_ranks", "picks"]:
			if int(pl.get(k, 0)) > 0:
				g[k] = int(g.get(k, 0)) + int(pl[k])
	u.rs["unspent"] = g
	var old_max: int = u.max_hp
	u.recalc_stats()
	u.heal(u.max_hp - old_max)
	return true


## The most ranks a skill may have: advancement.max_rank, or (rank_cap "stat") the value of the skill's stat
## (Disco Elysium: a skill's learning cap is its attribute).
func rank_cap(u, skill_id: String) -> int:
	var cap := int(_adv().get("max_rank", 99))
	if str(_adv().get("rank_cap", "fixed")) == "stat":
		var st := str(_find("skills", skill_id).get("stat", ""))
		if st != "":
			cap = mini(cap, stat_value(u, st))
	return cap


## Spend one grant: kind stat_points (what = stat id), skill_ranks (skill id), picks (entry id of advancement.pick_list).
func spend_grant(u, kind: String, what: String) -> bool:
	var g := unspent(u)
	if int(g.get(kind, 0)) <= 0 or what == "":
		return false
	match kind:
		"stat_points":
			var st := _find("stats", what)
			if st.is_empty() or stat_value(u, what) >= int(st.get("max", 99)):
				return false
			var own: Dictionary = u.rs.get("stats", {})
			own[what] = stat_value(u, what) + 1
			u.rs["stats"] = own
		"skill_ranks":
			if _find("skills", what).is_empty():
				return false
			var ranks: Dictionary = u.rs.get("skill_ranks", {})
			var br = u.base.get("skill_ranks", {})
			var cur := int(ranks.get(what, br.get(what, 0) if br is Dictionary else 0))
			if cur >= rank_cap(u, what):
				return false
			ranks[what] = cur + 1
			u.rs["skill_ranks"] = ranks
		"picks":
			var lid := str(_adv().get("pick_list", ""))
			var e := list_entry(lid, what)
			var taken: Array = u.rs.get("picks", [])
			if e.is_empty() or what in taken:
				return false
			taken.append(what)
			u.rs["picks"] = taken
			grant_entry(u.rs, e)
			var gs = _gs()
			if gs:
				for iid in e.get("items", {}):
					gs.add_item(str(iid), int(e["items"][iid]))
		_:
			return false
	g[kind] = int(g[kind]) - 1
	u.rs["unspent"] = g
	u.recalc_stats()
	return true


## A list entry's abilities and skill go into a unit's rules state (items are added by the caller).
static func grant_entry(rsd: Dictionary, e: Dictionary) -> void:
	var ab: Array = rsd.get("abilities", [])
	for a in e.get("abilities", []):
		if not str(a) in ab:
			ab.append(str(a))
	if not ab.is_empty():
		rsd["abilities"] = ab
	if str(e.get("skill", "")) != "":
		var sk: Array = rsd.get("skills", [])
		if not str(e["skill"]) in sk:
			sk.append(str(e["skill"]))
		rsd["skills"] = sk


# --- Creator (format 1/2 stub, still used to finish a character) --------------------------------------------

func _creator() -> Dictionary:
	return _sec("creator")


func creator_scores() -> Dictionary:
	if _eng:
		return _eng.creator_scores()
	if _lp:
		return _lp.creator_scores()
	var c := _creator()
	if str(c.get("mode", "array")) == "point_buy":
		return {"mode": "point_buy", "note": str(c.get("note", ""))}
	var arr: Array = []
	for x in c.get("array", [10, 10, 10, 10, 10, 10]):
		arr.append(int(x))   # JSON numbers are floats
	return {"mode": "array", "array": arr, "note": str(c.get("note", ""))}


func creator_tabs() -> PackedStringArray:
	if _eng:
		return _eng.creator_tabs()
	if _lp:
		return _lp.creator_tabs()
	return PackedStringArray(_creator().get("tabs", ["Identity", "Picks", "Look"]))


func creator_picks_title() -> String:
	if _eng:
		return _eng.creator_picks_title()
	for st in creator_steps():
		if str(st.get("type", "")) == "class":
			return str(st.get("title", "Picks"))
	return str(_creator().get("picks_title", "Picks"))


func creator_picks(cls: String) -> Array:
	if _eng:
		return _eng.creator_picks(cls)
	var out: Array = []
	var bg := backgrounds()
	if not bg.is_empty():
		var opts: Array = []
		for bid in bg:
			var gear: Array = bg[bid].get("items", []).map(func(i): return str(GameData.content("items").get(str(i), {}).get("name", i)))
			var bits: Array = []
			if str(bg[bid].get("skill", "")) != "":
				bits.append("skill: " + check_label(str(bg[bid]["skill"])))
			if not gear.is_empty():
				bits.append("gear: " + ", ".join(gear))
			opts.append({"id": bid, "name": bg[bid].get("name", bid), "skill": bg[bid].get("skill", ""),
				"desc": "%s%s" % [bg[bid].get("desc", ""), (" (%s)" % "; ".join(bits)) if not bits.is_empty() else ""]})
		out.append({"id": "background", "label": "Background", "options": opts})
	out.append_array(class_table().get(cls, {}).get("picks", []))
	return out


func creator_finish(def: Dictionary, picks: Dictionary) -> void:
	if _eng:
		_eng.creator_finish(def, picks)
		return
	if _lp:
		_lp.creator_finish(def, picks)
		return
	def["ruleset"] = "custom"
	def["system"] = system_id()
	def["kind"] = "character"
	def["picks"] = picks.duplicate()
	def.erase("ac")
	var skills_now: Array = def.get("skills", []).duplicate()
	for pk in creator_picks(str(def.get("class", ""))):
		for o in pk.get("options", []):
			if str(o.get("id", "")) != str(picks.get(pk.get("id", ""), "")):
				continue
			if str(o.get("skill", "")) != "" and not str(o["skill"]) in skills_now:
				skills_now.append(str(o["skill"]))
			for slot in o.get("equipment", {}):
				if not def.has("equipment"):
					def["equipment"] = {}
				def["equipment"][slot] = o["equipment"][slot]
			if o.has("abilities"):
				def["abilities"] = def.get("abilities", []) + o["abilities"]
			if o.has("items"):
				def["start_items"] = o["items"].duplicate()
	def["skills"] = skills_now
	if not def.has("stats") and not _list("stats").is_empty():
		var st := {}
		for s in _list("stats"):
			st[str(s["id"])] = int(s.get("default", 0))
		def["stats"] = st


func starting_hp(c: Dictionary, _scores: Dictionary) -> int:
	if _eng:
		return _eng.starting_hp(c, _scores)
	if _lp:
		return _lp.starting_hp()
	return int(c.get(str(_sec("harm").get("hp_field", "hp")), 6))


func class_summary(c: Dictionary) -> String:
	if _eng:
		return _eng.class_summary(c)
	if _lp:
		return _lp.class_summary(c)
	var ab: Array = c.get("levels", {}).get("1", {}).get("abilities", [])
	return "%s   %s %d\nSkills: %s   Actions: %s\n%s" % [sys().get("meta", {}).get("name", ""), health_label(), starting_hp(c, {}),
		", ".join(c.get("skills", []).map(func(k): return check_label(str(k)))),
		", ".join(ab.map(func(a): return str(GameData.content("abilities").get(a, {}).get("name", a)))), c.get("desc", "")]


# --- Validation (every data/systems/*/system.json) -------------------------------------------------------------

static func _enum(p: Array, w: String, field: String, v, allowed: Array) -> void:
	if not str(v) in allowed:
		p.append("%s: %s '%s' must be one of %s" % [w, field, v, ", ".join(allowed)])


func validate(p: Array) -> void:
	var ab := GameData.content("abilities")
	var it := GameData.content("items")
	var st := GameData.content("statuses")
	var un := GameData.content("units")
	for sid in system_ids():
		validate_system(sid, p, ab, it, st, un)
	for t in ["units", "abilities", "items", "statuses"]:
		for path in GameData.pack_files(t):
			if not path.begins_with(SYS_DIR):
				continue
			var sid := path.trim_prefix(SYS_DIR).get_slice("/", 0)
			var d := GameData.table(path.trim_prefix("res://data/").trim_suffix(".json"))
			for k in d:
				if not str(k).begins_with("_") and not str(k).begins_with(sid + "_"):
					p.append("%s: id '%s' must start with %s_" % [path, k, sid])
	var advs := GameData.table("adventures")
	for aid in advs:
		if advs[aid] is Dictionary and str(advs[aid].get("ruleset", "")) == "custom" and not str(advs[aid].get("system", "")) in system_ids():
			p.append("adventures.json %s: system '%s' isn't a folder in data/systems/ with a system.json" % [aid, advs[aid].get("system", "")])
	# shared content of a retired coded ruleset (data/rulesets/<id>/ with no ruleset.json, e.g. pbta): ids "<id>_"
	for t in ["units", "abilities", "items", "statuses"]:
		for path in GameData.pack_files(t):
			if not path.begins_with("res://data/rulesets/"):
				continue
			var rid := path.trim_prefix("res://data/rulesets/").get_slice("/", 0)
			if FileAccess.file_exists("res://data/rulesets/%s/ruleset.json" % rid):
				continue
			var d2 := GameData.table(path.trim_prefix("res://data/").trim_suffix(".json"))
			for k in d2:
				if not str(k).begins_with("_") and not str(k).begins_with(rid + "_"):
					p.append("%s: id '%s' must start with %s_" % [path, k, rid])
	# dialogue tracker events ({"type": "ruleset", "track"|"clock": id}) name a tracker of some system
	var all_tracks := {}
	for sid in system_ids():
		var raw = JSON.parse_string(FileAccess.get_file_as_string(SYS_DIR + sid + "/system.json"))
		if raw is Dictionary and raw.get("trackers", {}) is Dictionary:
			all_tracks.merge(raw.get("trackers", {}))
	for f in GameData.file_ids("res://data/dialogue", "json"):
		var dd := GameData.table("dialogue/" + f)
		for n in dd.get("nodes", {}):
			var ev = dd["nodes"][n].get("event", {}) if dd["nodes"][n] is Dictionary else {}
			if ev is Dictionary and str(ev.get("type", "")) == "ruleset" and ev.has("track") and not all_tracks.has(str(ev["track"])):
				p.append("dialogue %s/%s: tracker '%s' isn't in any system's trackers" % [f, n, ev["track"]])


func validate_system(sid: String, p: Array, ab: Dictionary, it: Dictionary, st: Dictionary, un: Dictionary) -> void:
	validate_data(sid, GameData.table("systems/%s/system" % sid), p, ab, it, st, un)


## Checks one system dict (as written in the file). The editor calls it on unsaved data; messages are
## "data/systems/<sid>/system.json: <field path> ...".
func validate_data(sid: String, raw: Dictionary, p: Array, ab: Dictionary, it: Dictionary, st: Dictionary, un: Dictionary) -> void:
	var w := "data/systems/%s/system.json" % sid
	if raw.is_empty():
		p.append("%s: empty or not valid JSON" % w)
		return
	var fmt := int(raw.get("format", 0))
	if not fmt in [1, 2, 3]:
		p.append("%s: format must be 1, 2 or 3" % w)
	for key in KEYED_LISTS:
		var v = raw.get(key, [] if fmt >= 2 else {})
		if fmt >= 2 and not v is Array:
			p.append("%s: %s must be a list of records with an id (format 2)" % [w, key])
		elif fmt == 1 and not v is Dictionary:
			p.append("%s: %s must be an object keyed by id (format 1)" % [w, key])
		if v is Array:
			var seen_ids := {}
			for i in v.size():
				var rid := str(v[i].get("id", "")) if v[i] is Dictionary else ""
				if rid == "":
					p.append("%s: %s[%d].id is required" % [w, key, i])
				elif seen_ids.has(rid):
					p.append("%s: %s[%d].id '%s' is used twice" % [w, key, i, rid])
				seen_ids[rid] = true
	set_system_data(sid, raw)
	var s := load_system(sid)
	var meta = s.get("meta", {})
	for k in ["name", "version", "author", "licence", "credit", "source_url"]:
		if not meta is Dictionary or str(meta.get(k, "")) == "":
			p.append("%s: meta.%s is required" % [w, k])
	var stat_ids := {}
	for key in ["stats", "skills", "tags", "resources", "bands"]:
		if s.has(key) and not s[key] is Array:
			p.append("%s: %s must be a list" % [w, key])
	for x in _list("stats", sid):
		stat_ids[str(x.get("id", ""))] = true
		if str(x.get("id", "")) == "" or str(x.get("name", "")) == "":
			p.append("%s: stats entry needs id and name" % w)
		elif int(x.get("min", 0)) > int(x.get("max", 99)) or int(x.get("default", x.get("min", 0))) < int(x.get("min", 0)):
			p.append("%s: stats.%s: min <= default <= max" % [w, x["id"]])
	var ids := check_ids_for(sid)
	var seen := {}
	for key in ["stats", "skills", "tags"]:
		for x in _list(key, sid):
			var i := str(x.get("id", ""))
			if seen.has(i):
				p.append("%s: check id '%s' defined twice (stats, skills and tags share one namespace)" % [w, i])
			seen[i] = true
	for x in _list("skills", sid):
		if str(x.get("id", "")) == "" or str(x.get("name", "")) == "":
			p.append("%s: skills entry needs id and name" % w)
		if str(x.get("stat", "")) != "" and not stat_ids.has(str(x["stat"])):
			p.append("%s: skills.%s.stat '%s' is not a stat" % [w, x.get("id", ""), x["stat"]])
	var res = s.get("resolution", {})
	if not res is Dictionary or res.is_empty():
		p.append("%s: resolution is required" % w)
		res = {}
	var fam := str(res.get("family", ""))
	_enum(p, w, "resolution.family", fam, ["pool_keep", "sum", "count", "fate", "opposed_pool", "challenge", "percentile", "fate_core", "fitd", "lancer"])
	if fam == "lancer":   # the lancer section; checked by CustomLancer.validate
		CustomLancer.new(null, sid).validate(p)
		return
	if fam == "fitd":   # the hack is the fitd section; checked by CustomFitdCore.validate (no generic resolution)
		CustomFitdCore.new(null, sid).validate(p)
		return
	if fam == "percentile":
		CustomPercentile.new(self).validate(sid, s, p, ab, un)
	if fam == "fate_core":
		CustomFateCore.new(self).validate(sid, s, p, ab, un)
	if fam == "opposed_pool":
		CustomLearnedPool.new(self).validate(sid, s, p, ab, un)
	if fam == "challenge":
		CustomChallengeDice.new(self).validate(sid, s, p, ab, st, un)
	if fam != "fate" and int(res.get("die", 0)) < 2:
		p.append("%s: resolution.die must be >= 2" % w)
	_enum(p, w, "resolution.direction", res.get("direction", "over"), ["over", "under"])
	_enum(p, w, "resolution.advantage", res.get("advantage", "modifier"), ["modifier", "keep"])
	_enum(p, w, "resolution.base_target", res.get("base_target", "none"), ["none", "stat", "skill", "stat_plus_skill"])
	if fam == "count" and int(res.get("success_on", 0)) < 1:
		p.append("%s: resolution.success_on is required for family count" % w)
	var mc = res.get("modifiers", {})
	if mc is Dictionary:
		_enum(p, w, "resolution.modifiers.rank", mc.get("rank", "none"), ["none", "add"])
		_enum(p, w, "resolution.modifiers.stat", mc.get("stat", "none"), ["none", "value", "mod", "table"])
		if str(mc.get("stat", "")) == "table" and (not res.get("stat_table", []) is Array or res.get("stat_table", []).is_empty()):
			p.append("%s: resolution.stat_table must list [max score, modifier] rows for modifiers.stat table" % w)
	for gmv in _list("gm_moves", sid):
		if not gmv is Dictionary or str(gmv.get("id", "")) == "":
			p.append("%s: gm_moves entries need an id" % w)
		elif str(gmv.get("track", "")) != "" and not s.get("trackers", {}).has(str(gmv["track"])):
			p.append("%s: gm_moves.%s.track '%s' is not a tracker" % [w, gmv["id"], gmv["track"]])
	for x in _list("skills", sid):
		for res_k in RESULTS:
			var eff = x.get("on_" + res_k, {}) if x is Dictionary else {}
			if eff is Dictionary and str(eff.get("status", "")) != "" and not st.has(str(eff["status"])):
				p.append("%s: skills.%s.on_%s.status '%s' is not a status" % [w, x.get("id", ""), res_k, eff["status"]])
	_enum(p, w, "band_on", s.get("band_on", "value"), ["value", "margin"])
	var bands := _list("bands", sid)
	if bands.is_empty():
		p.append("%s: bands must list at least one band" % w)
	for i in bands.size():
		var b = bands[i]
		if not b is Dictionary:
			p.append("%s: bands[%d] must be an object" % [w, i])
			continue
		_enum(p, w, "bands[%d].result" % i, b.get("result", ""), RESULTS)
		if not (b.has("min") or b.has("max") or b.has("values")):
			p.append("%s: bands[%d] needs min, max or values" % [w, i])
		if b.has("values") and not b["values"] is Array:
			p.append("%s: bands[%d].values must be a list of numbers" % [w, i])
	if fam == "pool_keep" and str(s.get("band_on", "value")) == "value":
		var old := system_override
		system_override = sid
		for v in range(1, maxi(int(res.get("die", 6)), 2) + 1):
			var hit := false
			for b in bands:
				if b is Dictionary and band_for(v) == b:
					hit = true
			if not hit:
				p.append("%s: die face %d matches no band" % [w, v])
		system_override = old
	var dif = s.get("difficulty", {})
	if not dif is Dictionary:
		dif = {}
	_enum(p, w, "difficulty.mode", dif.get("mode", ""), ["ladder", "target"])
	if str(dif.get("mode", "")) == "ladder":
		var lad = dif.get("ladder", [])
		if not lad is Array or lad.is_empty():
			p.append("%s: difficulty.ladder must list rungs for mode ladder" % w)
		else:
			var last := -999999
			for r in lad:
				if int(r.get("max_dc", 0)) <= last:
					p.append("%s: difficulty.ladder max_dc must ascend" % w)
				last = int(r.get("max_dc", 0))
	var hp_count := 0
	for r in _list("resources", sid):
		var rid := str(r.get("id", ""))
		_enum(p, w, "resources.%s.role" % rid, r.get("role", "meter"), ["hp", "meter"])
		if str(r.get("role", "meter")) == "hp":
			hp_count += 1
			continue
		_enum(p, w, "resources.%s.refresh" % rid, r.get("refresh", "never"), ["long_rest", "never"])
		_enum(p, w, "resources.%s.who" % rid, r.get("who", "party"), ["party", "all"])
		_enum(p, w, "resources.%s.at_zero" % rid, r.get("at_zero", ""), ["", "down"])
		if not (int(r.get("min", 0)) <= int(r.get("start", 0)) and int(r.get("start", 0)) <= int(r.get("max", 0))):
			p.append("%s: resources.%s: min <= start <= max" % [w, rid])
		for sp in r.get("spend", []):
			_enum(p, w, "resources.%s.spend.on" % rid, sp.get("on", ""), ["fail"])
			_enum(p, w, "resources.%s.spend.effect" % rid, sp.get("effect", ""), ["reroll", "bump"])
	if hp_count != 1:
		p.append("%s: resources must have exactly one entry with role hp (has %d)" % [w, hp_count])
	var h = s.get("harm", {})
	if not h is Dictionary:
		h = {}
	_enum(p, w, "harm.armor_mode", h.get("armor_mode", "steps"), ["steps", "reduce", "target"])
	if str(h.get("absorb", "")) != "" and _find("resources", str(h["absorb"]), sid).is_empty():
		p.append("%s: harm.absorb '%s' is not a resource" % [w, h["absorb"]])
	for th in h.get("thresholds", []):
		if not st.has(str(th.get("status", ""))):
			p.append("%s: harm.thresholds status '%s' is not a status" % [w, th.get("status", "")])
	_enum(p, w, "harm.zero_hp", h.get("zero_hp", "down"), ["down", "stand"])
	var zt = h.get("zero_table", {})
	if zt is Dictionary:
		_enum(p, w, "harm.zero_table.when", zt.get("when", "exact"), ["exact", "any"])
		var zi := 0
		for row in zt.get("rows", []):
			var zw := "harm.zero_table.rows[%d]" % zi
			zi += 1
			if not row is Dictionary:
				p.append("%s: %s must be a record" % [w, zw])
				continue
			if str(row.get("status", "")) != "" and not st.has(str(row["status"])):
				p.append("%s: %s.status '%s' is not a status" % [w, zw, row["status"]])
			for k in ["stat", "save"]:
				if str(row.get(k, "")) != "" and not str(row[k]) in ids:
					p.append("%s: %s.%s '%s' is not a stat or skill" % [w, zw, k, row[k]])
			_enum(p, w, zw + ".max_hp_mode", row.get("max_hp_mode", "raise"), ["raise", "add", "set"])
			_enum(p, w, zw + ".stat_mode", row.get("stat_mode", "raise"), ["raise", "add", "set"])
			for k in ["max_hp_dice", "stat_dice"]:
				if str(row.get(k, "")) != "" and parse_dice(str(row[k])).is_empty():
					p.append("%s: %s.%s '%s' is not a dice expression" % [w, zw, k, row[k]])
	var ov = h.get("overflow", {})
	if ov is Dictionary and str(ov.get("stat", "")) != "":
		if _find("stats", str(ov["stat"]), sid).is_empty():
			p.append("%s: harm.overflow.stat '%s' is not a stat" % [w, ov["stat"]])
		if str(ov.get("fail_status", "")) != "" and not st.has(str(ov["fail_status"])):
			p.append("%s: harm.overflow.fail_status '%s' is not a status" % [w, ov["fail_status"]])
	var rz = s.get("resolution", {})
	if rz is Dictionary:
		for nat in rz.get("natural", []):
			if not nat is Dictionary:
				p.append("%s: resolution.natural entries must be {face, result}" % w)
				continue
			_enum(p, w, "resolution.natural.result", nat.get("result", ""), ["critical", "success", "partial", "fail", "fumble"])
	var c = s.get("combat", {})
	if not c is Dictionary:
		c = {}
	_enum(p, w, "combat.partial_damage_rounding", c.get("partial_damage_rounding", "up"), ["up", "down"])
	_enum(p, w, "combat.turn_order", c.get("turn_order", "party_first"), ["party_first", "roll"])
	_enum(p, w, "combat.party_attack", c.get("party_attack", "roll"), ["roll", "auto"])
	_enum(p, w, "combat.enemy_attack", c.get("enemy_attack", "target_defends"), ["target_defends", "roll", "auto"])
	_enum(p, w, "combat.damage", c.get("damage", "weapon"), ["weapon", "by_band"])
	_enum(p, w, "combat.critical_damage", c.get("critical_damage", "none"), ["none", "double", "max"])
	for k in ["default_skill", "defend_skill", "initiative_skill"]:
		if str(c.get(k, "")) != "" and not str(c[k]) in ids:
			p.append("%s: combat.%s '%s' is not a skill, tag or stat" % [w, k, c[k]])
	var op = c.get("on_partial_attack", {})
	if op is Dictionary and str(op.get("status", "")) != "" and not st.has(str(op["status"])):
		p.append("%s: combat.on_partial_attack.status '%s' is not a status" % [w, op["status"]])
	var adv = s.get("advancement", {})
	if adv is Dictionary:
		_enum(p, w, "advancement.mode", adv.get("mode", "none"), ["none", "xp", "milestone"])
	for tid in s.get("trackers", {}):
		if int(s["trackers"][tid].get("max", 0)) <= 0:
			p.append("%s: trackers.%s.max must be > 0" % [w, tid])
	var cr = s.get("creator", {})
	if cr is Dictionary and not cr.has("steps"):
		_enum(p, w, "creator.mode", cr.get("mode", "array"), ["array", "point_buy"])
	_validate_lists(w, s, p, ab, it, st, ids)
	_validate_steps(w, s, p, ids)
	if adv is Dictionary and str(adv.get("pick_list", "")) != "" and _find_in(s, "lists", str(adv["pick_list"])).is_empty():
		p.append("%s: advancement.pick_list '%s' is not a list" % [w, adv["pick_list"]])
	if adv is Dictionary:
		_enum(p, w, "advancement.rank_cap", adv.get("rank_cap", "fixed"), ["fixed", "stat"])
	if adv is Dictionary and adv.get("per_level", {}) is Dictionary and int(adv.get("per_level", {}).get("picks", 0)) > 0 \
			and str(adv.get("pick_list", "")) == "":
		p.append("%s: advancement.per_level.picks needs advancement.pick_list" % w)
	var hpf := str(h.get("hp_field", "hp"))
	for bid in s.get("backgrounds", {}):
		var bsk := str(s["backgrounds"][bid].get("skill", ""))
		if bsk != "" and not bsk in ids:
			p.append("%s: backgrounds.%s.skill '%s' unknown" % [w, bid, bsk])
		var bit = s["backgrounds"][bid].get("items", [])
		if not bit is Array:
			p.append("%s: backgrounds.%s.items must be a list of item ids" % [w, bid])
		else:
			for iid in bit:
				if not it.has(str(iid)):
					p.append("%s: backgrounds.%s.items: '%s' is not an item" % [w, bid, iid])
	var classes = s.get("classes", {})
	if not classes is Dictionary or classes.is_empty():
		p.append("%s: classes must define at least one class" % w)
		classes = {}
	for cid in classes:
		var cd: Dictionary = classes[cid]
		if int(cd.get(hpf, 0)) <= 0:
			p.append("%s: classes.%s.%s (harm.hp_field) must be > 0" % [w, cid, hpf])
		for sk in cd.get("skills", []):
			if not str(sk) in ids:
				p.append("%s: classes.%s skill '%s' unknown" % [w, cid, sk])
		for a in cd.get("levels", {}).get("1", {}).get("abilities", []):
			if not ab.has(str(a)):
				p.append("%s: classes.%s: unknown ability '%s'" % [w, cid, a])
		for slot in cd.get("equipment", {}):
			var iid := str(cd["equipment"][slot])
			if not it.has(iid) or str(it[iid].get("slot", "")) != str(slot):
				p.append("%s: classes.%s: '%s' is not a %s item" % [w, cid, iid, slot])
		for pick in cd.get("picks", []):
			for o in pick.get("options", []):
				for iid in o.get("items", {}):
					if not it.has(str(iid)):
						p.append("%s: classes.%s pick: unknown item '%s'" % [w, cid, iid])
				for a in o.get("abilities", []):
					if not ab.has(str(a)):
						p.append("%s: classes.%s pick: unknown ability '%s'" % [w, cid, a])
		if not un.has(cid):
			p.append("%s: class %s has no sample unit with the same id" % [w, cid])


static func _find_in(s: Dictionary, key: String, id: String) -> Dictionary:
	var v = s.get(key, [])
	if v is Array:
		for e in v:
			if e is Dictionary and str(e.get("id", "")) == id:
				return e
	return {}


func _validate_lists(w: String, s: Dictionary, p: Array, ab: Dictionary, it: Dictionary, st: Dictionary, ids: PackedStringArray) -> void:
	var v = s.get("lists", [])
	if not v is Array:
		p.append("%s: lists must be a list" % w)
		return
	var seen := {}
	for i in v.size():
		var l = v[i]
		var where := "lists[%d]" % i
		if not l is Dictionary or str(l.get("id", "")) == "":
			p.append("%s: %s.id is required" % [w, where])
			continue
		if seen.has(str(l["id"])):
			p.append("%s: %s.id '%s' is used twice" % [w, where, l["id"]])
		seen[str(l["id"])] = true
		var eseen := {}
		var entries = l.get("entries", [])
		if not entries is Array or entries.is_empty():
			p.append("%s: %s.entries must be a non-empty list" % [w, where])
			continue
		for j in entries.size():
			var e = entries[j]
			var ew := "%s.entries[%d]" % [where, j]
			if not e is Dictionary or str(e.get("id", "")) == "":
				p.append("%s: %s.id is required" % [w, ew])
				continue
			if eseen.has(str(e["id"])):
				p.append("%s: %s.id '%s' is used twice" % [w, ew, e["id"]])
			eseen[str(e["id"])] = true
			for a in e.get("abilities", []):
				if not ab.has(str(a)):
					p.append("%s: %s: unknown ability '%s'" % [w, ew, a])
			for iid in e.get("items", {}):
				if not it.has(str(iid)):
					p.append("%s: %s: unknown item '%s'" % [w, ew, iid])
			if str(e.get("status", "")) != "" and not st.has(str(e["status"])):
				p.append("%s: %s: unknown status '%s'" % [w, ew, e["status"]])
			if str(e.get("skill", "")) != "" and not str(e["skill"]) in ids:
				p.append("%s: %s: unknown skill '%s'" % [w, ew, e["skill"]])


## creator.steps (format 3): types, the fields each type needs, references to stats/skills/tags/lists/resources.
func _validate_steps(w: String, s: Dictionary, p: Array, ids: PackedStringArray) -> void:
	var cr = s.get("creator", {})
	if not cr is Dictionary or not cr.has("steps"):
		return
	if not cr["steps"] is Array:
		p.append("%s: creator.steps must be a list" % w)
		return
	var stat_ids: Array = s.get("stats", []).map(func(x): return str(x.get("id", "")) if x is Dictionary else "")
	var skill_ids: Array = s.get("skills", []).map(func(x): return str(x.get("id", "")) if x is Dictionary else "")
	var tag_ids: Array = s.get("tags", []).map(func(x): return str(x.get("id", "")) if x is Dictionary else "")
	var meter_ids: Array = s.get("resources", []).filter(func(x): return x is Dictionary and str(x.get("role", "meter")) == "meter").map(func(x): return str(x.get("id", "")))
	var seen := {}
	for i in cr["steps"].size():
		var stp = cr["steps"][i]
		var sw := "%s: creator.steps[%d]" % [w, i]
		if not stp is Dictionary:
			p.append("%s must be a record" % sw)
			continue
		var sid := str(stp.get("id", ""))
		if sid == "":
			p.append("%s.id is required" % sw)
		elif seen.has(sid):
			p.append("%s.id '%s' is used twice" % [sw, sid])
		seen[sid] = true
		var t := str(stp.get("type", ""))
		if not t in STEP_TYPES:
			p.append("%s.type '%s' must be one of %s" % [sw, t, ", ".join(STEP_TYPES)])
			continue
		match t:
			"class":
				if s.get("classes", {}).is_empty():
					p.append("%s: a class step needs classes" % sw)
			"background":
				if s.get("backgrounds", {}).is_empty():
					p.append("%s: a background step needs backgrounds" % sw)
			"stats":
				if stat_ids.is_empty():
					p.append("%s: a stats step needs stats" % sw)
				var mode := str(stp.get("mode", "fixed"))
				if not mode in STAT_MODES:
					p.append("%s.mode '%s' must be one of %s" % [sw, mode, ", ".join(STAT_MODES)])
				match mode:
					"array":
						if stp.get("array", []).size() != stat_ids.size():
							p.append("%s.array must have one value per stat (%d)" % [sw, stat_ids.size()])
					"point_buy":
						if int(stp.get("points", 0)) <= 0:
							p.append("%s.points must be > 0" % sw)
						if int(stp.get("min", 0)) > int(stp.get("max", 0)):
							p.append("%s: min must be <= max" % sw)
						var cost = stp.get("cost", [])
						if cost is Array and not cost.is_empty():
							for v in range(int(stp.get("min", 0)), int(stp.get("max", 0)) + 1):
								if not cost.any(func(c): return c is Dictionary and int(c.get("value", -999)) == v):
									p.append("%s.cost has no entry for value %d" % [sw, v])
					"roll":
						if parse_dice(str(stp.get("dice", ""))).is_empty():
							p.append("%s.dice '%s' is not dice (NdX or NdX+M)" % [sw, stp.get("dice", "")])
			"skills":
				_enum(p, w, "creator.steps[%d].mode" % i, stp.get("mode", "pick"), ["pick", "ranks"])
				for k in stp.get("from", []):
					if not str(k) in skill_ids:
						p.append("%s.from: unknown skill '%s'" % [sw, k])
				if str(stp.get("mode", "pick")) == "pick" and int(stp.get("count", 0)) <= 0:
					p.append("%s.count must be > 0" % sw)
				if str(stp.get("mode", "pick")) == "ranks" and int(stp.get("budget", 0)) <= 0:
					p.append("%s.budget must be > 0" % sw)
			"tags":
				var slots = stp.get("slots", [])
				if not slots is Array or slots.is_empty():
					p.append("%s.slots must list at least one tag slot" % sw)
				else:
					for sl in slots:
						if not sl is Dictionary or not str(sl.get("tag", "")) in tag_ids:
							p.append("%s.slots: '%s' is not a tag" % [sw, sl.get("tag", "") if sl is Dictionary else sl])
			"gear", "picks":
				var mode := str(stp.get("mode", "list")) if t == "gear" else "list"
				if t == "gear":
					_enum(p, w, "creator.steps[%d].mode" % i, mode, ["list", "text"])
				if mode == "list" and _find_in(s, "lists", str(stp.get("list", ""))).is_empty():
					p.append("%s.list '%s' is not a list" % [sw, stp.get("list", "")])
				if int(stp.get("count", 0)) <= 0:
					p.append("%s.count must be > 0" % sw)
			"resources":
				for r in stp.get("resources", []):
					if not str(r) in meter_ids:
						p.append("%s.resources: '%s' is not a meter" % [sw, r])
			"text":
				var fields = stp.get("fields", [])
				if not fields is Array or fields.is_empty():
					p.append("%s.fields must list at least one field" % sw)
				else:
					for f in fields:
						if not f is Dictionary or str(f.get("id", "")) == "":
							p.append("%s.fields: each field needs an id" % sw)


## Story > Systems records id renames in system.json "renames": [{"kind": "resource"|"stat", "from", "to"}].
## Rewrites a unit's rules state (Unit.rs) so old saves keep their values: meters live at rs[id], stats at
## rs.stats[id]. A value already under the new id wins. Returns true if anything changed.
static func apply_renames(rs: Dictionary, renames: Array) -> bool:
	var changed := false
	for r in renames:
		if not r is Dictionary:
			continue
		var from := str(r.get("from", ""))
		var to := str(r.get("to", ""))
		if from == "" or to == "" or from == to:
			continue
		var into: Dictionary = rs
		if str(r.get("kind", "resource")) == "stat":
			if not rs.get("stats", null) is Dictionary:
				continue
			into = rs["stats"]
		if into.has(from):
			if not into.has(to):
				into[to] = into[from]
			into.erase(from)
			changed = true
	return changed


# --- Family hooks the shared code calls (percentile: BRP) ------------------------------------------------

func start_party() -> Array:
	if _eng:
		return _eng.start_party()
	return _pc.start_party() if _pc else []


func item_use(spec: Dictionary, target) -> Array:
	if _eng:
		return _eng.item_use(spec, target)
	return _pc.item_use(spec, target) if _pc else []
