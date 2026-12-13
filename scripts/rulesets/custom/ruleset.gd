@tool
class_name RulesetCustom
extends Ruleset
const _Validation := preload("res://scripts/rulesets/custom/validation.gd")
const _Combat := preload("res://scripts/rulesets/custom/combat_rules.gd")
const _Harm := preload("res://scripts/rulesets/custom/harm.gd")
const _Resolution := preload("res://scripts/rulesets/custom/resolution.gd")
const _Advancement := preload("res://scripts/rulesets/custom/advancement.gd")
const _Events := preload("res://scripts/rulesets/custom/dialogue_events.gd")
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

static var _ids_cache := PackedStringArray()


static func system_ids() -> PackedStringArray:
	if not _ids_cache.is_empty() and not Engine.is_editor_hint():   # the editor can add systems; the game can't
		return _ids_cache
	var out := PackedStringArray()
	var da := DirAccess.open(SYS_DIR)
	if da:
		for d in da.get_directories():
			if FileAccess.file_exists(SYS_DIR + d + "/system.json"):
				out.append(d)
	out.sort()
	_ids_cache = out
	return out


func load_system(sid: String) -> Dictionary:
	if not _cache.has(sid):
		_cache[sid] = normalized(GameData.table("systems/%s/system" % sid))
		_mc.clear()
		_ct_cache.clear()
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
	CustomEffects._any.clear()
	_cache[sid] = normalized(raw)
	_mc.clear()
	_ct_cache.clear()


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


var _ct_cache := {}   # system id -> class_table(): it merges every system's classes (and builds FitD/Lancer
                     # helpers), and Unit.class_def() calls it on every check, so AI turns crawled without it


func class_table() -> Dictionary:
	var sid := system_id()
	if not _ct_cache.has(sid):
		_ct_cache[sid] = _class_table_uncached()
	return _ct_cache[sid]


func _class_table_uncached() -> Dictionary:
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
	return _Resolution.max_steps(self)


func _cap(mod: int) -> int:
	return _Resolution._cap(self, mod)


func _faces() -> int:
	return _Resolution._faces(self)


func _d(faces: int) -> int:
	return _Resolution._d(self, faces)


## One roll of the model. mod = the summed modifier (steps / extra dice / flat add); keep_adv = +1/-1 for
## "advantage": "keep" (sum); target = the number to beat (over) or the base to roll under (under).
## Returns value (band value per band_on), rolls, total, margin, mod.
func roll_model(mod: int, target := 0, keep_adv := 0) -> Dictionary:
	return _Resolution.roll_model(self, mod, target, keep_adv)


## The result of a roll, honouring a natural-die override.
func result_of_roll(r: Dictionary) -> String:
	return _Resolution.result_of_roll(self, r)


func band_for(v: int) -> Dictionary:
	return _Resolution.band_for(self, v)


func result_of(v: int) -> String:
	return _Resolution.result_of(self, v)


## Odds (0..1) that a roll at `mod` lands in a band whose result is in `results`.
func p_result(mod: int, results: Array, target := 0, keep_adv := 0) -> float:
	return _Resolution.p_result(self, mod, results, target, keep_adv)


func roll_die(advantage := false, disadvantage := false) -> Dictionary:
	return _Resolution.roll_die(self, advantage, disadvantage)


func _adv_mode() -> String:
	return _Resolution._adv_mode(self)


# --- Difficulty -----------------------------------------------------------------------------------

func _rung(dc: int) -> Dictionary:
	return _Resolution._rung(self, dc)


func dc_mod(dc: int) -> int:
	return _Resolution.dc_mod(self, dc)


func dc_target(dc: int) -> int:
	return _Resolution.dc_target(self, dc)


# --- A unit's modifier -----------------------------------------------------------------------------

func stat_value(u, sid: String) -> int:
	return _Resolution.stat_value(self, u, sid)


## Shop prices: system.json "prices": {"stat": "<stat id>"} (the stat's value is the modifier); none = 0.
func price_modifier(u) -> int:
	var st := str(sys().get("prices", {}).get("stat", ""))
	return stat_value(u, st) if st != "" and u != null else 0


func has_tag(u, tid: String) -> bool:
	return _Resolution.has_tag(self, u, tid)


func wounded(u) -> bool:
	return _Resolution.wounded(self, u)


func wound_mod(u) -> int:
	return _Resolution.wound_mod(self, u)


## The modifier a unit has on check `what` (capped at +-max_steps for pools): trained, ranks, keyed stat,
## gear, statuses, tags, wounds. invoke = extra tag ids named by the check.
func unit_mod(u, what: String, invoke: Array = []) -> int:
	return _Resolution.unit_mod(self, u, what, invoke)


## resolution.stat_table [[max score, modifier], ...] ascending (Dungeon World: 3 -> -3 ... 18 -> +3);
## above the last row: the last row's modifier.
func stat_table_mod(v: int) -> int:
	return _Resolution.stat_table_mod(self, v)


func check_bonus(u, what: String) -> int:
	return _Resolution.check_bonus(self, u, what)


func _base_target(u, what: String) -> int:
	return _Resolution._base_target(self, u, what)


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
	CustomEffects.fire(self, u, "rest")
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
			r["spent_id"] = str(res["id"])
			return r
	return r


# --- Checks ------------------------------------------------------------------------------------------

func _result_dict(r: Dictionary, dc: int) -> Dictionary:
	return _Resolution._result_dict(self, r, dc)


func check(u, what: String, dc: int, advantage := false, disadvantage := false) -> Dictionary:
	return CustomEffects.run_check(self, u, what, advantage, disadvantage,
		func(a: bool, d: bool) -> Dictionary: return _Resolution.check(self, u, what, dc, a, d))


func _check(u, what: String, dc: int, advantage: bool, disadvantage: bool, invoke: Array) -> Dictionary:
	return _Resolution._check(self, u, what, dc, advantage, disadvantage, invoke)


## advancement.xp_on_fail: a party member's failed roll (check or attack) adds this to the party XP (PbtA: mark XP on a miss).
func _xp_on_fail(u, result: String) -> void:
	_Resolution._xp_on_fail(self, u, result)


## Dialogue/interactable check: "invoke": [tag ids]; "risk": n harm on a fail (risk_partial of it on a partial).
## A coroutine (the fate_core family opens its roll screen): the dialogue box awaits it. Callers that can't
## await (tests) use check_def_sync, which every other family runs.
func check_def(u, c: Dictionary, dc: int, advantage := false) -> Dictionary:
	var what := str(c.get("skill", ""))
	var r: Dictionary = await _Resolution.check_def(self, u, c, dc, advantage or CustomEffects.adv(self, u, what) > 0)
	CustomEffects.after_roll(self, u, what, r)
	return r


func check_def_sync(u, c: Dictionary, dc: int, advantage := false) -> Dictionary:
	var what := str(c.get("skill", ""))
	var r := _Resolution.check_def_sync(self, u, c, dc, advantage or CustomEffects.adv(self, u, what) > 0)
	CustomEffects.after_roll(self, u, what, r)
	return r


## Effects language (scripts/rulesets/custom/effects.gd): does the unit have this pick?
func has_pick(u, id: String) -> bool:
	return u != null and CustomEffects.has_pick(self, u, id)


func on_harm_taken(u, amount: int) -> void:
	if amount > 0:
		CustomEffects.fire(self, u, "take_harm")


func stat_save(u, stat: String, dc: int) -> bool:
	return _Resolution.stat_save(self, u, stat, dc)


func saving_throw(u, stat: String, dc: int, advantage := false) -> Dictionary:
	return _Resolution.saving_throw(self, u, stat, dc, advantage)


func opposed_roll(_stat_block: Dictionary, _stat: String) -> int:
	return _Resolution.opposed_roll(self, _stat_block, _stat)


func save_fail_chance(u, stat: String, dc: int) -> float:
	return _Resolution.save_fail_chance(self, u, stat, dc)


func has_partial_results() -> bool:
	return _Resolution.has_partial_results(self)


# --- Presentation of checks ---------------------------------------------------------------------------

func die_faces() -> int:
	return _Resolution.die_faces(self)


func dc_text(dc: int) -> String:
	return _Resolution.dc_text(self, dc)


func dc_hint() -> String:
	return _Resolution.dc_hint(self)


func bonus_text(bonus: int) -> String:
	return _Resolution.bonus_text(self, bonus)


func roll_text(r: Dictionary) -> String:
	return _Resolution.roll_text(self, r)


func roll_text_short(r: Dictionary) -> String:
	return _Resolution.roll_text_short(self, r)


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
	return _Combat._combat(self)


func initiative(u) -> int:
	return _Combat.initiative(self, u)


func attack_bonus(user, ability: Dictionary) -> int:
	return _Combat.attack_bonus(self, user, ability)


## The check an attack rolls: the ability's "skill", else its "move" (PbtA), else combat.default_skill.
func attack_skill(ability: Dictionary) -> String:
	return _Combat.attack_skill(self, ability)


func defense(u) -> int:
	return _Combat.defense(self, u)


func armor_mode() -> String:
	return _Combat.armor_mode(self)


func defend_mod(u) -> int:
	return _Combat.defend_mod(self, u)


## Encodes the situation for hit_chance/attack_roll (they get no units):
## >= 1500: the target rolls to defend with (value - 2000); 400..1499: the attacker rolls with (value - 500)
## armor against it; below 400: a target number to beat.
func defense_against(attacker, target) -> int:
	return _Combat.defense_against(self, attacker, target)


func attack_roll(user, ability: Dictionary, target, adv: bool, dis: bool, bonus: int, target_defense: int) -> Dictionary:
	return _Combat.attack_roll(self, user, ability, target, adv, dis, bonus, target_defense)


func hit_chance(bonus: int, target_defense: int, adv: bool, dis: bool) -> float:
	return _Combat.hit_chance(self, bonus, target_defense, adv, dis)


## combat.class_damage_field: "CLASS" in an ability's damage is that field of the user's class (PbtA: the playbook die).
func damage_expr(user, _ability: Dictionary, expr: String) -> String:
	return _Combat.damage_expr(self, user, _ability, expr)


func crit_extra(_dmg_expr: String) -> int:
	return _Combat.crit_extra(self, _dmg_expr)


func damage_mod(_u, _stat: String) -> int:
	return _Combat.damage_mod(self, _u, _stat)


static func dice_max(expr: String) -> int:
	var rx := RegEx.create_from_string("^(\\d*)d(\\d+)([+-]\\d+)?$")
	var m := rx.search(expr.replace(" ", ""))
	if m == null:
		return int(expr) if expr.is_valid_int() else 0
	var n := int(m.get_string(1)) if m.get_string(1) != "" else 1
	return n * int(m.get_string(2)) + (int(m.get_string(3)) if m.get_string(3) != "" else 0)


func final_damage(_user, _ability: Dictionary, target, dmg: int, dmg_expr: String, roll: Dictionary) -> int:
	return _Combat.final_damage(self, _user, _ability, target, dmg, dmg_expr, roll)


# --- Reaching 0 hp ----------------------------------------------------------------------------------
# harm.zero_hp: "down" (default: the unit drops) | "stand" (it keeps going at 0 hp; only overflow or a
# table row puts it down). harm.overflow: harm past 0 comes off a stat, then a save on it. harm.zero_table:
# rows keyed on the hp the hit took, run when hp lands on exactly 0 ("exact") or at any 0 ("any").

func on_zero_hp(u, overflow: int) -> bool:
	return _Harm.on_zero_hp(self, u, overflow)


## Run the zero-hp table row for a hit that took `lost` hp. Returns false if the row puts the unit down.
func apply_zero_row(u, lost: int) -> bool:
	return _Harm.apply_zero_row(self, u, lost)


func zero_row(lost: int) -> Dictionary:
	return _Harm.zero_row(self, lost)


func _post(text: String) -> void:
	_Harm._post(self, text)


func effect_dc(_u) -> int:
	return _Harm.effect_dc(self, _u)


func attach(rules_node: Node) -> void:
	_Harm.attach(self, rules_node)


## Abilities a creator pick or a level-up pick gave (Unit.rs["abilities"]).
func _on_unit_abilities(ctx: Dictionary) -> void:
	_Harm._on_unit_abilities(self, ctx)


func _on_attack(ctx: Dictionary) -> void:
	_Harm._on_attack(self, ctx)


## Armor that soaks this ability's damage (armor_mode "reduce"): the target's armor less the ability's "piercing".
func armor_after_piercing(target, ability: Dictionary) -> int:
	return _Harm.armor_after_piercing(self, target, ability)


## A counter-blow: the target's first plain attack in reach hits back, armor soaking it (skills[].on_<result>.counter).
func _counter(t, u, combat) -> void:
	_Harm._counter(self, t, u, combat)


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
	CustomEffects.apply_taken(self, u)


# --- Trackers and dialogue events ---------------------------------------------------------------------

func _flag_prefix() -> String:
	return _Events._flag_prefix(self)


func track_value(tid: String) -> int:
	return _Events.track_value(self, tid)


func track(tid: String, add: int) -> Array:
	return _Events.track(self, tid, add)


## {"clock": id, "add": n} | {"harm": n, "who": "leader"|"all"} | {"resource": id, "add": n} | {<meter id>: n}
func dialogue_event(ev: Dictionary, party: Array) -> Array:
	return _Events.dialogue_event(self, ev, party)


# --- Advancement -----------------------------------------------------------------------------------------

func level_cap() -> int:
	return _Advancement.level_cap(self)


func xp_for_level(level: int) -> int:
	return _Advancement.xp_for_level(self, level)


func can_level_up(u) -> bool:
	return _Advancement.can_level_up(self, u)


## The shared party XP reached the next level (and the cap allows it).
func xp_reached(u) -> bool:
	return _Advancement.xp_reached(self, u)


func proficiency(_level: int) -> int:
	return _Advancement.proficiency(self, _level)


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


func ability_menu() -> String:
	var ui = sys().get("ui", {})
	return str(ui.get("ability_menu", "radial")) if ui is Dictionary else "radial"   # "wheel" = the old small wheel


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
	return _Advancement.creator_steps(self)


## A named list (top-level "lists") of things picks/gear steps and advancement picks choose from.
func pick_list(lid: String) -> Dictionary:
	return _Advancement.pick_list(self, lid)


func list_entry(lid: String, eid: String) -> Dictionary:
	return _Advancement.list_entry(self, lid, eid)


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
	return _Advancement._adv(self)


func unspent(u) -> Dictionary:
	return _Advancement.unspent(self, u)


func has_unspent(u) -> bool:
	return _Advancement.has_unspent(self, u)


## Gain a level (xp reached, or a milestone event): add per_level's grants to rs.unspent.
func advance(u) -> bool:
	return _Advancement.advance(self, u)


## The most ranks a skill may have: advancement.max_rank, or (rank_cap "stat") the value of the skill's stat
## (Disco Elysium: a skill's learning cap is its attribute).
func rank_cap(u, skill_id: String) -> int:
	return _Advancement.rank_cap(self, u, skill_id)


## Spend one grant: kind stat_points (what = stat id), skill_ranks (skill id), picks (entry id of advancement.pick_list).
func purchases(u) -> Array:
	return _Advancement.purchases(self, u)


func buy(u, kind: String, eid: String, idx := -1) -> bool:
	return _Advancement.buy(self, u, kind, eid, idx)


func xp_available(u) -> int:
	return _Advancement.xp_available(self, u)


func spend_grant(u, kind: String, what: String) -> bool:
	return _Advancement.spend_grant(self, u, kind, what)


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
	return _Advancement._creator(self)


func creator_scores() -> Dictionary:
	return _Advancement.creator_scores(self)


func creator_tabs() -> PackedStringArray:
	return _Advancement.creator_tabs(self)


func creator_picks_title() -> String:
	return _Advancement.creator_picks_title(self)


func creator_picks(cls: String) -> Array:
	return _Advancement.creator_picks(self, cls)


func creator_finish(def: Dictionary, picks: Dictionary) -> void:
	_Advancement.creator_finish(self, def, picks)


func starting_hp(c: Dictionary, _scores: Dictionary) -> int:
	return _Advancement.starting_hp(self, c, _scores)


func class_summary(c: Dictionary) -> String:
	return _Advancement.class_summary(self, c)


# --- Validation (every data/systems/*/system.json) -------------------------------------------------------------

static func _enum(p: Array, w: String, field: String, v, allowed: Array) -> void:
	if not str(v) in allowed:
		p.append("%s: %s '%s' must be one of %s" % [w, field, v, ", ".join(allowed)])


func validate(p: Array) -> void:
	_Validation.validate(self, p)


func validate_system(sid: String, p: Array, ab: Dictionary, it: Dictionary, st: Dictionary, un: Dictionary) -> void:
	_Validation.validate_system(self, sid, p, ab, it, st, un)


## Checks one system dict (as written in the file). The editor calls it on unsaved data; messages are
## "data/systems/<sid>/system.json: <field path> ...".
func validate_data(sid: String, raw: Dictionary, p: Array, ab: Dictionary, it: Dictionary, st: Dictionary, un: Dictionary) -> void:
	_Validation.validate_data(self, sid, raw, p, ab, it, st, un)


static func _find_in(s: Dictionary, key: String, id: String) -> Dictionary:
	var v = s.get(key, [])
	if v is Array:
		for e in v:
			if e is Dictionary and str(e.get("id", "")) == id:
				return e
	return {}


func _validate_lists(w: String, s: Dictionary, p: Array, ab: Dictionary, it: Dictionary, st: Dictionary, ids: PackedStringArray) -> void:
	_Validation._validate_lists(self, w, s, p, ab, it, st, ids)


## creator.steps (format 3): types, the fields each type needs, references to stats/skills/tags/lists/resources.
func _validate_steps(w: String, s: Dictionary, p: Array, ids: PackedStringArray) -> void:
	_Validation._validate_steps(self, w, s, p, ids)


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
