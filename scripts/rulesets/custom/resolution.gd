@tool
extends RefCounted
## Resolution: dice, bands, difficulty, unit modifiers, checks and their presentation (RulesetCustom).
## Split out of scripts/rulesets/custom/ruleset.gd: static functions taking the RulesetCustom as `rs`;
## %s keeps a forward with the same signature for each.

static func max_steps(rs: RulesetCustom) -> int:
	return int(rs._res().get("max_steps", 2))


static func _cap(rs: RulesetCustom, mod: int) -> int:
	return clampi(mod, -max_steps(rs), max_steps(rs)) if rs.family() == "pool_keep" else mod


static func _faces(rs: RulesetCustom) -> int:
	return maxi(int(rs._res().get("die", 6)), 2)


static func _d(rs: RulesetCustom, faces: int) -> int:
	return randi_range(1, faces)


## One roll of the model. mod = the summed modifier (steps / extra dice / flat add); keep_adv = +1/-1 for
## "advantage": "keep" (sum); target = the number to beat (over) or the base to roll under (under).
## Returns value (band value per band_on), rolls, total, margin, mod.
static func roll_model(rs: RulesetCustom, mod: int, target := 0, keep_adv := 0) -> Dictionary:
	var f := _faces(rs)
	var n := int(rs._res().get("dice", 1))
	var rolls: Array = []
	var total := 0
	var raw := 0
	match rs.family():
		"pool_keep":
			mod = _cap(rs, mod)
			for i in maxi(n, 1) + absi(mod):
				rolls.append(_d(rs, f))
			raw = int(rolls.max()) if mod >= 0 else int(rolls.min())
			total = raw
		"count":
			var thr := int(rs._res().get("success_on", f))
			for i in maxi(n + mod, int(rs._res().get("min_dice", 1))):
				rolls.append(_d(rs, f))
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
				rolls.append(_d(rs, f))
			var kept: Array = rolls.duplicate()
			kept.sort()
			if keep_adv > 0:
				kept = kept.slice(absi(keep_adv))
			elif keep_adv < 0:
				kept = kept.slice(0, kept.size() - absi(keep_adv))
			for x in kept:
				raw += int(x)
			total = raw + mod
	var under := str(rs._res().get("direction", "over")) == "under"
	var margin := (target + mod - raw) if under else (total - target)
	var value := margin if str(rs.sys().get("band_on", "value")) == "margin" else (raw if under else total)
	var out := {"value": value, "rolls": rolls, "total": total, "raw": raw, "margin": margin, "mod": mod, "target": target}
	# Natural results: a raw roll (die face, or dice total) that forces a result whatever the modifiers.
	if rs.family() == "sum" and keep_adv == 0:   # one die: its face; several dice: their total (2d6: 2 fails, 12 succeeds)
		for nat in rs._res().get("natural", []):
			if nat is Dictionary and int(nat.get("face", -1)) == raw:
				out["forced"] = str(nat.get("result", ""))
	return out


## The result of a roll, honouring a natural-die override.
static func result_of_roll(rs: RulesetCustom, r: Dictionary) -> String:
	var f := str(r.get("forced", ""))
	return f if f != "" else result_of(rs, int(r["value"]))


static func band_for(rs: RulesetCustom, v: int) -> Dictionary:
	for b in rs._list("bands"):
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


static func result_of(rs: RulesetCustom, v: int) -> String:
	return str(band_for(rs, v).get("result", "fail"))


## Odds (0..1) that a roll at `mod` lands in a band whose result is in `results`.
static func p_result(rs: RulesetCustom, mod: int, results: Array, target := 0, keep_adv := 0) -> float:
	if rs.family() == "pool_keep" and str(rs.sys().get("band_on", "value")) == "value":
		var f := _faces(rs)
		var m := _cap(rs, mod)
		var k := maxi(int(rs._res().get("dice", 1)), 1) + absi(m)
		var p := 0.0
		for v in range(1, f + 1):
			var pv: float
			if m >= 0:
				pv = pow(float(v) / f, k) - pow(float(v - 1) / f, k)
			else:
				pv = pow(float(f - v + 1) / f, k) - pow(float(f - v) / f, k)
			if result_of(rs, v) in results:
				p += pv
		return p
	var key := "%s|%d|%d|%d|%s" % [rs.system_id(), mod, target, keep_adv, ",".join(results)]
	if not rs._mc.has(key):
		var hits := 0
		for i in 600:
			if result_of_roll(rs, roll_model(rs, mod, target, keep_adv)) in results:
				hits += 1
		rs._mc[key] = hits / 600.0
	return float(rs._mc[key])


static func roll_die(rs: RulesetCustom, advantage := false, disadvantage := false) -> Dictionary:
	if rs._eng:
		return rs._eng.roll_die(advantage, disadvantage)
	if rs._lp:
		return rs._lp.roll_die()
	if rs._pc:
		return rs._pc.roll_die()
	var a := (1 if advantage else 0) - (1 if disadvantage else 0)
	var r := roll_model(rs, a if _adv_mode(rs) == "modifier" else 0, 0, a if _adv_mode(rs) == "keep" else 0)
	return {"roll": int(r["value"]), "rolls": r["rolls"]}


static func _adv_mode(rs: RulesetCustom) -> String:
	var m := str(rs._res().get("advantage", "modifier"))
	return "keep" if m == "keep" and rs.family() == "sum" else "modifier"


static func _rung(rs: RulesetCustom, dc: int) -> Dictionary:
	var lad: Array = rs._sec("difficulty").get("ladder", [])
	for r in lad:
		if dc <= int(r.get("max_dc", 0)):
			return r
	return lad[lad.size() - 1] if not lad.is_empty() else {}


static func dc_mod(rs: RulesetCustom, dc: int) -> int:
	if str(rs._sec("difficulty").get("mode", "ladder")) != "ladder":
		return 0
	return int(_rung(rs, dc).get("mod", 0))


static func dc_target(rs: RulesetCustom, dc: int) -> int:
	return dc if str(rs._sec("difficulty").get("mode", "ladder")) == "target" else 0


static func stat_value(rs: RulesetCustom, u, sid: String) -> int:
	var st := rs._find("stats", sid)
	var dflt := int(st.get("default", 0))
	if u == null:
		return dflt
	var own: Dictionary = u.rs.get("stats", {})
	if own.has(sid):
		return int(own[sid])
	var bs = u.base.get("stats", {})
	return int(bs.get(sid, dflt)) if bs is Dictionary else dflt


static func has_tag(rs: RulesetCustom, u, tid: String) -> bool:
	if u == null:
		return false
	var own: Dictionary = u.rs.get("tags", {})
	if str(own.get(tid, "")) != "":
		return true
	var t = u.base.get("tags", {})
	return t is Dictionary and str(t.get(tid, "")) != ""


static func wounded(rs: RulesetCustom, u) -> bool:
	var at := float(rs._sec("harm").get("wounded_at", 0.0))
	return u != null and u.alive and int(u.max_hp) > 0 and at > 0.0 and float(u.hp) <= float(u.max_hp) * at


static func wound_mod(rs: RulesetCustom, u) -> int:
	return int(rs._sec("harm").get("wounded_mod", 0)) if wounded(rs, u) else 0


## The modifier a unit has on check `what` (capped at +-max_steps for pools): trained, ranks, keyed stat,
## gear, statuses, tags, wounds. invoke = extra tag ids named by the check.
static func unit_mod(rs: RulesetCustom, u, what: String, invoke: Array = []) -> int:
	if u == null:
		return 0
	var mc := rs._mods_cfg()
	var m := 0
	if what != "" and what in u.proficient_skills:
		m += int(mc.get("trained", 0))
	if str(mc.get("rank", "none")) == "add":
		var br = u.base.get("skill_ranks", {})
		m += int(u.rs.get("skill_ranks", {}).get(what, br.get(what, 0) if br is Dictionary else 0))
	var sk := rs._find("skills", what)
	var stat_id := str(sk.get("stat", "")) if not sk.is_empty() else (what if not rs._find("stats", what).is_empty() else "")
	if stat_id != "":
		match str(mc.get("stat", "none")):
			"value": m += stat_value(rs, u, stat_id)
			"mod": m += floori((stat_value(rs, u, stat_id) - 10) / 2.0)
			"table": m += stat_table_mod(rs, stat_value(rs, u, stat_id))
	var gf := str(mc.get("gear_field", ""))
	var gs = rs._gs()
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
	for t in rs._list("tags"):
		var tid := str(t.get("id", ""))
		if (tid == what or tid in invoke or bool(t.get("auto", false))) and has_tag(rs, u, tid):
			m += int(t.get("roll_mod", 0))
	m += wound_mod(rs, u)
	m += CustomEffects.bonus(rs, u, what)
	return _cap(rs, m)


## resolution.stat_table [[max score, modifier], ...] ascending (Dungeon World: 3 -> -3 ... 18 -> +3);
## above the last row: the last row's modifier.
static func stat_table_mod(rs: RulesetCustom, v: int) -> int:
	var rows = rs._res().get("stat_table", [])
	if not rows is Array or rows.is_empty():
		return 0
	for row in rows:
		if row is Array and row.size() >= 2 and v <= int(row[0]):
			return int(row[1])
	return int(rows[rows.size() - 1][1]) if rows[rows.size() - 1] is Array else 0


static func check_bonus(rs: RulesetCustom, u, what: String) -> int:
	if rs._eng:
		return rs._eng.check_bonus(u, what)
	if rs._fc:
		return rs._fc.check_bonus(u, what)
	if rs._lp:
		return rs._lp.check_bonus(u, what)
	if rs._pc:
		return rs._pc.check_bonus(u, what)
	if rs._ch:
		return rs._ch.check_bonus(u, what)
	return unit_mod(rs, u, what)


static func _base_target(rs: RulesetCustom, u, what: String) -> int:
	var bt := str(rs._res().get("base_target", "none"))
	var sk := rs._find("skills", what)
	var stat_id := str(sk.get("stat", "")) if not sk.is_empty() else what
	var rank := 0
	if u:
		var br = u.base.get("skill_ranks", {})
		rank = int(u.rs.get("skill_ranks", {}).get(what, br.get(what, 0) if br is Dictionary else 0))
	match bt:
		"stat": return stat_value(rs, u, stat_id)
		"skill": return rank
		"stat_plus_skill": return stat_value(rs, u, stat_id) + rank
	return 0


static func _result_dict(rs: RulesetCustom, r: Dictionary, dc: int) -> Dictionary:
	var b := band_for(rs, int(r["value"]))
	var res := str(b.get("result", "fail"))
	var forced := str(r.get("forced", ""))
	if forced != "":
		res = forced
		for b2 in rs._list("bands"):
			if b2 is Dictionary and str(b2.get("result", "")) == forced:
				b = b2
				break
	var branch := ""
	if res == "partial" or res == "critical":
		branch = res
	return {"total": int(r["value"]), "roll": int(r["value"]), "rolls": r["rolls"], "bonus": int(r["mod"]), "dc": dc,
		"success": RulesetCustom.RANK.get(res, 1) >= 2, "tier": res, "result": res, "label": str(b.get("label", res.to_upper())),
		"branch": branch, "edge": str(r.get("spent", "")) != "", "spent": str(r.get("spent", "")), "spent_id": str(r.get("spent_id", ""))}


static func check(rs: RulesetCustom, u, what: String, dc: int, advantage := false, disadvantage := false) -> Dictionary:
	if rs._eng:
		return rs._eng.check(u, what, dc, advantage, disadvantage)
	if rs._fc:
		return rs._fc.check(u, what, dc, advantage, disadvantage)
	if rs._lp:
		return rs._lp.check(u, what, dc, advantage, disadvantage)
	if rs._pc:
		return rs._pc.check(u, what, dc, advantage, disadvantage)
	if rs._ch:
		return rs._ch.check(u, what, dc, advantage, disadvantage)
	return _check(rs, u, what, dc, advantage, disadvantage, [])


static func _check(rs: RulesetCustom, u, what: String, dc: int, advantage: bool, disadvantage: bool, invoke: Array) -> Dictionary:
	var a := (1 if advantage else 0) - (1 if disadvantage else 0)
	var mod := unit_mod(rs, u, what, invoke) + dc_mod(rs, dc) + (a if _adv_mode(rs) == "modifier" else 0)
	var target := dc_target(rs, dc) + _base_target(rs, u, what)
	var r := _result_dict(rs, rs.roll_for(u, mod, target, a if _adv_mode(rs) == "keep" else 0), dc)
	_xp_on_fail(rs, u, str(r["result"]))
	return r


## advancement.xp_on_fail: a party member's failed roll (check or attack) adds this to the party XP (PbtA: mark XP on a miss).
static func _xp_on_fail(rs: RulesetCustom, u, result: String) -> void:
	var n := int(rs._sec("advancement").get("xp_on_fail", 0))
	var gs = rs._gs()
	if n > 0 and gs and u and u.party_side() and RulesetCustom.RANK.get(result, 1) < 2:
		gs.party_xp += n


## Dialogue/interactable check: "invoke": [tag ids]; "risk": n harm on a fail (risk_partial of it on a partial).
## A coroutine (the fate_core family opens its roll screen): the dialogue box awaits it. Callers that can't
## await (tests) use check_def_sync, which every other family runs.
static func check_def(rs: RulesetCustom, u, c: Dictionary, dc: int, advantage := false) -> Dictionary:
	if rs._eng:
		return await rs._eng.check_def(u, c, dc, advantage)
	if rs._fc:
		return await rs._fc.check_def(u, c, dc, advantage)
	return check_def_sync(rs, u, c, dc, advantage)


static func check_def_sync(rs: RulesetCustom, u, c: Dictionary, dc: int, advantage := false) -> Dictionary:
	if rs._fc:
		return rs._fc.check(u, str(c.get("skill", "")), dc, advantage)
	if rs._lp:
		return rs._lp.check_def(u, c, dc, advantage)
	if rs._pc:
		return rs._pc.check(u, str(c.get("skill", "")), dc, advantage)
	if rs._ch:
		return rs._ch.check(u, str(c.get("skill", "")), dc, advantage)
	var inv = c.get("invoke", [])
	var r := _check(rs, u, str(c.get("skill", "")), dc, advantage, false, inv if inv is Array else [])
	var notes: Array = []
	if r["edge"]:
		notes.append("%s spent: rolled again." % r["spent"])
	var risk := int(c.get("risk", 0))
	if risk > 0 and u and RulesetCustom.RANK.get(str(r["result"]), 1) < 3:
		var harm := risk if RulesetCustom.RANK.get(str(r["result"]), 1) < 2 else int(risk * float(rs._sec("harm").get("risk_partial", 0.5)))
		if harm > 0:
			notes.append("%s takes %d harm." % [u.display_name, u.take_damage(harm)])
	if not notes.is_empty():
		r["note"] = " ".join(notes)
	return r


static func stat_save(rs: RulesetCustom, u, stat: String, dc: int) -> bool:
	if rs._eng:
		return rs._eng.stat_save(u, stat, dc)
	if rs._fc:
		return rs._fc.stat_save(u, stat, dc)
	if rs._lp:
		return rs._lp.stat_save(u, stat, dc)
	if rs._pc:
		return bool(rs._pc.saving_throw(u, stat, dc)["success"])
	return bool(check(rs, u, stat, dc)["success"])


static func saving_throw(rs: RulesetCustom, u, stat: String, dc: int, advantage := false) -> Dictionary:
	if rs._eng:
		return rs._eng.saving_throw(u, stat, dc, advantage)
	if rs._fc:
		return rs._fc.saving_throw(u, stat, dc, advantage)
	if rs._lp:
		return rs._lp.check(u, "save_" + stat, dc, advantage)
	if rs._pc:
		return rs._pc.saving_throw(u, stat, dc, advantage)
	if rs._ch:
		return rs._ch.check(u, rs._ch.save_stat(stat), dc, advantage)
	return check(rs, u, stat, dc, advantage)


static func opposed_roll(rs: RulesetCustom, _stat_block: Dictionary, _stat: String) -> int:
	if rs._eng:
		return rs._eng.opposed_roll(_stat_block, _stat)
	if rs._fc:
		return rs._fc.opposed_roll(_stat_block, _stat)
	if rs._lp:
		return rs._lp.opposed_roll(_stat_block, _stat)
	if rs._pc:
		return rs._pc.opposed_roll(_stat_block, _stat)
	if rs._ch:   # the other side is one challenge die
		return Dice.roll("1d%d" % rs._ch.challenge_die())
	return int(rs._sec("difficulty").get("opposed", 10))


static func save_fail_chance(rs: RulesetCustom, u, stat: String, dc: int) -> float:
	if rs._eng:
		return rs._eng.save_fail_chance(u, stat, dc)
	if rs._fc:
		return rs._fc.save_fail_chance(u, stat, dc)
	if rs._lp:
		return rs._lp.save_fail_chance(u, stat, dc)
	if rs._pc:
		return rs._pc.save_fail_chance(u, stat, dc)
	if rs._ch:
		return rs._ch.save_fail_chance(u, stat)
	return 1.0 - p_result(rs, unit_mod(rs, u, stat) + dc_mod(rs, dc), ["partial", "success", "critical"], dc_target(rs, dc) + _base_target(rs, u, stat))


static func has_partial_results(rs: RulesetCustom) -> bool:
	if rs._eng:
		return rs._eng.has_partial_results()
	if rs._fc:
		return true
	if rs._lp or rs._pc:
		return false
	return rs._list("bands").any(func(b): return b is Dictionary and str(b.get("result", "")) == "partial")


static func die_faces(rs: RulesetCustom) -> int:
	if rs._eng:
		return rs._eng.die_faces()
	if rs._fc:
		return 3
	if rs._lp:
		return rs._lp.faces()
	if rs._pc:
		return 100
	if rs._ch:
		return rs._ch.action_die()
	return 3 if rs.family() == "fate" else _faces(rs)


static func dc_text(rs: RulesetCustom, dc: int) -> String:
	if rs._eng:
		return rs._eng.dc_text(dc)
	if rs._fc:
		return rs._fc.dc_text(dc)
	if rs._lp:
		return rs._lp.dc_text(dc)
	if rs._pc:
		return rs._pc.dc_text(dc)
	if str(rs._sec("difficulty").get("text", "")) != "":
		return str(rs._sec("difficulty")["text"])   # fixed bands, dc unused (PbtA: "2d6: 10+ / 7-9 / 6-")
	if str(rs._sec("difficulty").get("mode", "ladder")) == "target":
		return "Target %d" % dc
	return str(_rung(rs, dc).get("label", "DC %d" % dc))


static func dc_hint(rs: RulesetCustom) -> String:
	if rs._eng:
		return rs._eng.dc_hint()
	if rs._fc:
		return rs._fc.dc_hint()
	if rs._lp:
		return rs._lp.dc_hint()
	if rs._pc:
		return rs._pc.dc_hint()
	return str(rs._sec("difficulty").get("hint", "Difficulty number."))


static func bonus_text(rs: RulesetCustom, bonus: int) -> String:
	if rs._eng:
		return rs._eng.bonus_text(bonus)
	if rs._fc:
		return rs._fc.bonus_text(bonus)
	if rs._lp:
		return rs._lp.bonus_text(bonus)
	if rs._pc:
		return "%d%%" % bonus
	var w := str(rs._sec("text").get("bonus_word", ""))
	if w == "":
		return "%+d" % bonus
	return "even" if bonus == 0 else "%+d %s" % [bonus, w]


static func roll_text(rs: RulesetCustom, r: Dictionary) -> String:
	if rs._eng:
		return rs._eng.roll_text(r)
	if rs._fc:
		return rs._fc.roll_text(r)
	if rs._lp:
		return rs._lp.roll_text(r)
	if rs._pc:
		return rs._pc.roll_text(r)
	if rs._ch and r.has("challenge"):
		return rs._ch.roll_text(r)
	var rolls: Array = r.get("rolls", [r["roll"]])
	var s := "[ %s ]" % " ".join(rolls.map(func(x): return str(x)))
	if rs.family() == "pool_keep" and rolls.size() > 1 and bool(rs._sec("text").get("keep_text", true)):
		s += " keep %s: %d" % ["best" if int(r.get("bonus", 0)) >= 0 else "worst", int(r["roll"])]
	elif rs.family() != "pool_keep":
		s += " = %d" % int(r["roll"])
	return s


static func roll_text_short(rs: RulesetCustom, r: Dictionary) -> String:
	if rs._eng:
		return rs._eng.roll_text_short(r)
	if rs._fc:
		return rs._fc.roll_text_short(r)
	if rs._lp:
		return rs._lp.roll_text_short(r)
	if rs._pc:
		return rs._pc.roll_text_short(r)
	if rs._ch and r.has("challenge"):
		return rs._ch.roll_text_short(r)
	return "[%d]" % int(r["roll"])
