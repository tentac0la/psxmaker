class_name CustomEffects
extends RefCounted
## The EFFECTS language (custom ruleset): structured effects on picks, run by one interpreter.
##
## A pick carries "effects": [{"when": trigger, "if"?: condition, "do": result, ...params}]. Picks are:
## list entries the unit took (Unit.rs["picks"], units.json "assets"/"picks"), FitD specials, Fate stunts,
## class features up to the unit's level, and (through system.json "pick_effects": {id: [effects]}) the
## statuses it has (Lancer talents, list "status" grants, item passives), its equipped items and its abilities
## (Lancer systems). Those records live outside system.json, and abilities already use "effects" for their
## own on-use dictionary.
##
## when (string or array of strings): see TRIGGERS. "skill"/"move" (string or array) narrows check,
##   strong_hit, weak_hit, miss and attack triggers to those check / move / ability ids.
## if: a Rules.eval condition (flags), e.g. "ironsworn_supply > 0".
## do: see RESULTS. Params: "n" (amount, default 1), "resource", "status", "rounds" (default 1),
##   "to" ("self" | "target"), "dice" (damage), "flag", "value".
## burn: the unit spent or reset a resource to change a roll (Ironsworn burning momentum, a meter's "spend");
##   "spent" (a resource id, optional) narrows it; "skill"/"move" narrow it to the check that was changed.
## taken: once, the first time the unit has the pick (recalc). Its results are recorded in Unit.rs["taken"]
##   ("<pick id>#<effect index>") so they are never applied again (after a load either).
## stat (result, on taken): a permanent +n/-n to a system stat ("stat"), kept within the stat's min/max.
## Every applied effect is posted to the log as "<pick name>: <what it did>".

const TRIGGERS := ["check", "strong_hit", "weak_hit", "miss", "attack", "hit", "kill", "take_harm", "rest",
	"turn_start", "combat_start", "always", "burn", "taken"]
const RESULTS := ["bonus", "extra_die", "reroll", "resource", "status", "damage", "advantage", "disadvantage", "set_flag", "stat"]
## Results applied before a roll (they change the roll itself) and the triggers they may sit on.
const PRE := ["bonus", "extra_die", "advantage", "disadvantage", "reroll"]
const PRE_TRIGGERS := ["check", "attack", "always", "miss"]
const POOL_FAMILIES := ["pool_keep", "opposed_pool", "fitd"]

static var _busy := false   # a reroll is running: don't reroll again
static var _any := {}       # system id -> does it define any effects? (cleared by RulesetCustom.set_system_data)


static func any(rs: RulesetCustom) -> bool:
	var sid := rs.system_id()
	if not _any.has(sid):
		_any[sid] = JSON.stringify(rs.sys()).contains("\"when\"")
	return bool(_any[sid])


# --- Sources ---------------------------------------------------------------------------------------

## Every pick the unit has, as [{"id", "name", "effects": Array}] (effects may be empty).
static func sources(rs: RulesetCustom, u) -> Array:
	var out: Array = []
	if u == null or not any(rs):
		return out
	var seen := {}
	var ids: Array = []
	for k in ["assets", "picks"]:
		var b = u.base.get(k, [])
		if b is Array:
			ids.append_array(b)
	var rp = u.rs.get("picks", [])
	if rp is Array:
		ids.append_array(rp)
	var want := {}
	for x in ids:
		want[str(x)] = true
	for l in rs._list("lists"):
		if not l is Dictionary:
			continue
		for e in l.get("entries", []):
			if e is Dictionary and want.has(str(e.get("id", ""))) and not seen.has(str(e["id"])):
				seen[str(e["id"])] = true
				out.append(_src(e))
				var ups = u.rs.get("upgrades", {}).get(str(e["id"]), []) if u.rs.get("upgrades", {}) is Dictionary else []
				var upl = e.get("upgrades", [])
				for ui in (ups if ups is Array and upl is Array else []):
					if int(ui) >= 0 and int(ui) < upl.size() and upl[int(ui)] is Dictionary:
						var us: Dictionary = upl[int(ui)]
						out.append({"id": "%s#up%d" % [e["id"], int(ui)], "name": str(e.get("name", e["id"])),
							"effects": us.get("effects", []) if us.get("effects", []) is Array else []})
	var f := rs.family()
	if f == "fitd" and rs._fd:
		var pb: Dictionary = rs._fd.playbook_of(u)
		for sid in rs._fd.specials_of(u):
			var sp: Dictionary = pb.get("specials", {}).get(str(sid), {})
			out.append(_src(sp, str(sid)))
	if f == "fate_core" and rs._fc:
		var tab: Dictionary = rs._fc.stunt_table()
		for sid in rs._fc.stunts_of(u):
			out.append(_src(tab.get(str(sid), {}), str(sid)))
	var cd: Dictionary = u.class_def() if u.has_method("class_def") else {}
	for l in range(1, int(u.level) + 1):
		var lv = cd.get("levels", {}).get(str(l), {})
		if lv is Dictionary:
			for ft in lv.get("features", []):
				if ft is Dictionary:
					out.append(_src(ft, str(ft.get("id", ft.get("name", "")))))
	var pe = rs.sys().get("pick_effects", {})
	if pe is Dictionary and not pe.is_empty():
		var outside: Array = u.all_status_ids() + u.abilities + u.equipment.values()
		for id in outside:
			var k := str(id)
			if k != "" and pe.get(k, null) is Array and not seen.has(k):
				seen[k] = true
				out.append({"id": k, "name": _name_of(rs, k), "effects": pe[k]})
	return out


static func _name_of(rs: RulesetCustom, id: String) -> String:
	var gs = rs._gs()
	if gs:
		for db in [gs.statuses_db, gs.abilities_db, gs.items_db]:
			if db.get(id, null) is Dictionary and db[id].has("name"):
				return str(db[id]["name"])
	var lt = rs.sys().get("lancer", {}).get("talents", {}) if rs.sys().get("lancer", {}) is Dictionary else {}
	if lt is Dictionary and lt.has(id):
		return str(lt[id])
	return id


static func _src(e: Dictionary, id := "") -> Dictionary:
	var fx = e.get("effects", [])
	var i := id if id != "" else str(e.get("id", ""))
	return {"id": i, "name": str(e.get("name", i)), "effects": fx if fx is Array else []}


## True if the unit has the pick (list entry, special, stunt, feature, talent/status, item, ability).
static func has_pick(rs: RulesetCustom, u, id: String) -> bool:
	_any[rs.system_id()] = true
	var picks := sources(rs, u)
	_any.erase(rs.system_id())
	for s in picks:
		if str(s["id"]) == id:
			return true
	return id in u.all_status_ids() or id in u.abilities


# --- Matching --------------------------------------------------------------------------------------

static func _whens(fx: Dictionary) -> Array:
	var w = fx.get("when", "")
	return w if w is Array else [w]


static func _matches(rs: RulesetCustom, fx: Dictionary, trigger: String, what: String) -> bool:
	if not trigger in _whens(fx):
		return false
	for key in ["skill", "move"]:
		if fx.has(key):
			var want = fx[key]
			var lst: Array = want if want is Array else [want]
			var sid := rs.system_id() + "_"
			var bare := what.trim_prefix(sid)
			var ok := false
			for x in lst:
				if str(x) == what or str(x) == bare or sid + str(x) == what or (("|" in what) and str(x) in what.split("|")):
					ok = true
			if not ok:
				return false
	var cond := str(fx.get("if", ""))
	if cond != "":
		var rules = Engine.get_main_loop().root.get_node_or_null("Rules") if Engine.get_main_loop() is SceneTree else null
		if rules == null or not rules.eval(cond):
			return false
	return true


## [[source, effect], ...] for this trigger and check/move id.
static func matching(rs: RulesetCustom, u, triggers: Array, what := "", results: Array = []) -> Array:
	var out: Array = []
	for s in sources(rs, u):
		for fx in s["effects"]:
			if not fx is Dictionary:
				continue
			if not results.is_empty() and not str(fx.get("do", "")) in results:
				continue
			for t in triggers:
				if _matches(rs, fx, t, what):
					out.append([s, fx])
					break
	return out


# --- Before a roll ---------------------------------------------------------------------------------

## +n to a check or attack in the family's own units (pool families: dice; percentile: %).
static func bonus(rs: RulesetCustom, u, what: String, trigger := "check") -> int:
	if u == null or what == "":
		return 0
	var n := 0
	for m in matching(rs, u, [trigger, "always"], what, ["bonus", "extra_die"]):
		n += int(m[1].get("n", 1))
	return n


## +1 advantage, -1 disadvantage, 0 neither (or both).
static func adv(rs: RulesetCustom, u, what: String, trigger := "check") -> int:
	if u == null:
		return 0
	var a := false
	var d := false
	for m in matching(rs, u, [trigger, "always"], what, ["advantage", "disadvantage"]):
		if str(m[1]["do"]) == "advantage":
			a = true
		else:
			d = true
	return int(a) - int(d)


static func _log_pre(rs: RulesetCustom, u, what: String, trigger := "check") -> void:
	for m in matching(rs, u, [trigger, "always"], what, ["bonus", "extra_die", "advantage", "disadvantage"]):
		var fx: Dictionary = m[1]
		var t := ""
		match str(fx["do"]):
			"bonus": t = "%+d" % int(fx.get("n", 1))
			"extra_die": t = "+%d %s" % [int(fx.get("n", 1)), "die" if int(fx.get("n", 1)) == 1 else "dice"]
			_: t = str(fx["do"])
		_post(rs, "%s: %s" % [m[0]["name"], t])


# --- Checks ----------------------------------------------------------------------------------------

static func outcome(res: Dictionary) -> String:
	var t := str(res.get("result", res.get("tier", "")))
	if t in ["critical", "success"]:
		return "strong_hit"
	if t == "partial":
		return "weak_hit"
	if t in ["fail", "fumble"]:
		return "miss"
	return "strong_hit" if bool(res.get("success", res.get("hit", false))) else "miss"


## Wraps one check: effect advantage/disadvantage, a once-only reroll on a miss, outcome triggers.
## `roll` is a Callable(adv: bool, dis: bool) -> Dictionary (the family's own check).
static func run_check(rs: RulesetCustom, u, what: String, advantage: bool, disadvantage: bool, roll: Callable) -> Dictionary:
	if u == null or _busy:
		return roll.call(advantage, disadvantage)
	var a := adv(rs, u, what)
	_log_pre(rs, u, what)
	var res: Dictionary = roll.call(advantage or a > 0, disadvantage or a < 0)
	if outcome(res) == "miss":
		var rr := matching(rs, u, ["check", "miss", "always"], what, ["reroll"])
		if not rr.is_empty():
			_post(rs, "%s: reroll" % rr[0][0]["name"])
			_busy = true
			res = roll.call(advantage or a > 0, disadvantage or a < 0)
			_busy = false
	after_roll(rs, u, what, res)
	return res


## Outcome triggers of a check (or an attack roll): check, strong_hit / weak_hit / miss.
static func after_roll(rs: RulesetCustom, u, what: String, res: Dictionary, target = null) -> void:
	if u == null:
		return
	for m in matching(rs, u, ["check", outcome(res)], what):
		if not str(m[1].get("do", "")) in PRE:
			apply(rs, m[0], m[1], u, target)
	var spent := str(res.get("spent_id", ""))
	if spent != "":
		burn(rs, u, spent, what, target)


## The unit spent/reset resource `rid` to change the roll of `what` (Ironsworn: burned momentum).
static func burn(rs: RulesetCustom, u, rid: String, what := "", target = null) -> void:
	for m in matching(rs, u, ["burn"], what):
		var fx: Dictionary = m[1]
		if str(fx.get("do", "")) in PRE or (fx.has("spent") and str(fx["spent"]) != rid):
			continue
		apply(rs, m[0], fx, u, target)


## "taken" effects not applied yet (stat changes and other one-time results); called from recalc.
static func apply_taken(rs: RulesetCustom, u) -> void:
	if u == null or not any(rs):
		return
	var done: Array = u.rs.get("taken", [])
	for s in sources(rs, u):
		var fxs: Array = s["effects"]
		for i in fxs.size():
			var fx = fxs[i]
			if not fx is Dictionary or not "taken" in _whens(fx):
				continue
			var key := "%s#%d" % [s["id"], i]
			if key in done:
				continue
			done.append(key)
			u.rs["taken"] = done
			if _matches(rs, fx, "taken", ""):
				apply(rs, s, fx, u)


# --- Other triggers --------------------------------------------------------------------------------

## Fires a non-check trigger (hit, kill, take_harm, rest, turn_start, combat_start, attack).
static func fire(rs: RulesetCustom, u, trigger: String, target = null, what := "", ctx: Dictionary = {}) -> void:
	if u == null:
		return
	for m in matching(rs, u, [trigger], what):
		if not str(m[1].get("do", "")) in PRE:
			apply(rs, m[0], m[1], u, target, ctx)


static func on_attack(rs: RulesetCustom, ctx: Dictionary) -> void:
	var user = ctx.get("user")
	var t = ctx.get("target")
	var ab: Dictionary = ctx.get("ability", {})
	var what := str(ab.get("move", ab.get("skill", ab.get("id", ""))))
	var roll = ctx.get("roll", {})
	if roll is Dictionary and (roll.has("tier") or roll.has("result")):
		after_roll(rs, user, what, roll, t)
	fire(rs, user, "attack", t, what, ctx)
	if bool(ctx.get("hit", false)):
		fire(rs, user, "hit", t, what, ctx)
		if t != null and not t.alive:
			fire(rs, user, "kill", t, what, ctx)


static func on_attack_mods(rs: RulesetCustom, ctx: Dictionary) -> void:
	var user = ctx.get("user")
	var ab: Dictionary = ctx.get("ability", {})
	var what := str(ab.get("move", ab.get("skill", ab.get("id", "attack"))))
	ctx["hit"] = int(ctx.get("hit", 0)) + bonus(rs, user, what, "attack")


static func on_attack_advantage(rs: RulesetCustom, ctx: Dictionary) -> void:
	var ab: Dictionary = ctx.get("ability", {})
	var a := adv(rs, ctx.get("user"), str(ab.get("move", ab.get("skill", ab.get("id", "attack")))), "attack")
	if a > 0:
		ctx["adv"] = true
	elif a < 0:
		ctx["dis"] = true


# --- Results ---------------------------------------------------------------------------------------

static func apply(rs: RulesetCustom, src: Dictionary, fx: Dictionary, u, target = null, _ctx: Dictionary = {}) -> void:
	var n := int(fx.get("n", 1))
	var who = target if str(fx.get("to", "self")) == "target" and target != null else u
	var name := str(src.get("name", src.get("id", "")))
	match str(fx.get("do", "")):
		"resource":
			var rid := str(fx.get("resource", ""))
			if add_resource(rs, who, rid, n):
				_post(rs, "%s: %+d %s" % [name, n, rid])
		"status":
			if who != null and who.alive:
				who.add_status(str(fx.get("status", "")), int(fx.get("rounds", 1)))
				_post(rs, "%s: %s %s" % [name, who.display_name, str(fx.get("status", ""))])
		"stat":
			var sid := str(fx.get("stat", ""))
			var st := rs._find("stats", sid)
			if who != null and not st.is_empty():
				var own: Dictionary = who.rs.get("stats", {})
				var v := clampi(rs.stat_value(who, sid) + n, int(st.get("min", -99)), int(st.get("max", 99)))
				own[sid] = v
				who.rs["stats"] = own
				_post(rs, "%s: %s %+d (now %d)" % [name, str(st.get("name", sid)), n, v])
		"damage":
			if target != null and target.alive:
				var d := Dice.roll(str(fx["dice"])) if fx.has("dice") else n
				if rs._ch and target.has_method("party_side") and not target.party_side():
					d *= int(rs._ch.rank_of(target).get("ticks", 1))   # challenge family: harm is ticks x rank
				var took: int = target.take_damage(d)
				_post(rs, "%s: +%d damage to %s" % [name, took, target.display_name])
		"set_flag":
			var gs = rs._gs()
			if gs:
				gs.set_flag(str(fx.get("flag", "")), fx.get("value", true))
				_post(rs, "%s: %s" % [name, str(fx.get("flag", ""))])


## +n (or -n) of a resource: a system meter (momentum, supply...), "hp", "xp" (party XP), or an int in
## Unit.rs (FitD stress, Fate fp). Returns false if nothing matched.
static func add_resource(rs: RulesetCustom, u, rid: String, n: int) -> bool:
	if u == null or rid == "":
		return false
	for m in rs.meters():
		if str(m.get("id", "")) == rid:
			if str(m.get("role", "")) == "hp":
				break
			rs.set_meter(u, rid, rs.meter(u, rid) + n)
			return true
	if rid == "hp" or rid == hp_id(rs):
		if n >= 0:
			u.heal(n)
		else:
			u.take_damage(-n)
		return true
	if rid == "xp":
		var gs = rs._gs()
		if gs:
			gs.party_xp += n
		return true
	if u.rs.get(rid, null) is int or u.rs.get(rid, null) is float:
		u.rs[rid] = int(u.rs[rid]) + n
		return true
	return false


static func hp_id(rs: RulesetCustom) -> String:
	for m in rs._list("resources"):
		if m is Dictionary and str(m.get("role", "")) == "hp":
			return str(m.get("id", ""))
	return "hp"


static func _post(rs: RulesetCustom, text: String) -> void:
	rs._post(text)


# --- Validation ------------------------------------------------------------------------------------

## Problems in one pick's effects. ids: {"resources": [], "statuses": [], "checks": []} (empty = unchecked).
static func validate(where: String, fxs, ids: Dictionary) -> Array:
	var p: Array = []
	if fxs == null:
		return p
	if not fxs is Array:
		return ["%s.effects must be an array" % where]
	for i in fxs.size():
		var fx = fxs[i]
		var w := "%s.effects[%d]" % [where, i]
		if not fx is Dictionary:
			p.append(w + " must be an object")
			continue
		for t in _whens(fx):
			if not str(t) in TRIGGERS:
				p.append("%s: unknown when '%s' (%s)" % [w, t, ", ".join(TRIGGERS)])
		var d := str(fx.get("do", ""))
		if not d in RESULTS:
			p.append("%s: unknown do '%s' (%s)" % [w, d, ", ".join(RESULTS)])
			continue
		if d in PRE and not _whens(fx).any(func(t): return str(t) in PRE_TRIGGERS):
			p.append("%s: '%s' changes a roll, so when must be check, attack, miss or always" % [w, d])
		if d == "resource":
			var rid := str(fx.get("resource", ""))
			var known: Array = ids.get("resources", [])
			if rid == "":
				p.append(w + ": resource needs \"resource\"")
			elif not known.is_empty() and not rid in known:
				p.append("%s: unknown resource '%s'" % [w, rid])
		if d == "status":
			var sid := str(fx.get("status", ""))
			var ks: Array = ids.get("statuses", [])
			if sid == "" or (not ks.is_empty() and not sid in ks):
				p.append("%s: unknown status '%s'" % [w, sid])
		if d == "stat":
			var ks2: Array = ids.get("stats", [])
			if str(fx.get("stat", "")) == "" or (not ks2.is_empty() and not str(fx["stat"]) in ks2):
				p.append("%s: unknown stat '%s'" % [w, fx.get("stat", "")])
			if _whens(fx) != ["taken"]:
				p.append(w + ": stat is a one-time change, so when must be taken")
		if fx.has("spent") and not "burn" in _whens(fx):
			p.append(w + ": spent only narrows the burn trigger")
		if d == "set_flag" and str(fx.get("flag", "")) == "":
			p.append(w + ": set_flag needs \"flag\"")
		if d == "damage" and fx.has("dice") and not str(fx["dice"]).replace(" ", "").is_valid_int() and \
				RegEx.create_from_string("^\\d*d\\d+([+-]\\d+)?$").search(str(fx["dice"]).replace(" ", "")) == null:
			p.append("%s: bad dice '%s'" % [w, fx["dice"]])
		var ck: Array = ids.get("checks", [])
		for key in ["skill", "move"]:
			if fx.has(key) and not ck.is_empty():
				for x in (fx[key] if fx[key] is Array else [fx[key]]):
					if not str(x) in ck:
						p.append("%s: unknown %s '%s'" % [w, key, x])
		if fx.has("to") and not str(fx["to"]) in ["self", "target"]:
			p.append(w + ": to must be self or target")
	return p
