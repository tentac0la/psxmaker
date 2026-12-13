@tool
extends RefCounted
## Combat: initiative, attack rolls, defense, damage (RulesetCustom).
## Split out of scripts/rulesets/custom/ruleset.gd: static functions taking the RulesetCustom as `rs`;
## %s keeps a forward with the same signature for each.

static func _combat(rs: RulesetCustom) -> Dictionary:
	return rs._sec("combat")


static func initiative(rs: RulesetCustom, u) -> int:
	if rs._eng:
		return rs._eng.initiative(u)
	if rs._fc:
		return rs._fc.initiative(u)
	if rs._lp:
		return rs._lp.initiative(u)
	if rs._pc:
		return rs._pc.initiative(u)
	if rs._ch:
		return rs._ch.initiative(u)
	var sk := str(_combat(rs).get("initiative_skill", ""))
	if str(_combat(rs).get("turn_order", "party_first")) == "party_first":
		return (100 if u.party_side() else 0) + rs.unit_mod(u, sk) * 2 + randi() % 2
	return int(rs.roll_model(rs.unit_mod(u, sk))["value"]) * 10 + randi() % 10


static func attack_bonus(rs: RulesetCustom, user, ability: Dictionary) -> int:
	if rs._eng:
		return rs._eng.attack_bonus(user, ability)
	if rs._lp:
		return rs._lp.combat_dice(user)
	if rs._fc:
		return rs._fc.attack_bonus(user, ability)
	if rs._pc:
		return rs._pc.attack_bonus(user, ability)
	if rs._ch:
		return rs._ch.attack_bonus(user, ability)
	if user.party_side() or str(_combat(rs).get("enemy_attack", "target_defends")) == "roll":
		if not user.party_side():
			return int(user.base.get("attack", 0)) + int(user.hit_bonus) + rs.wound_mod(user)
		return rs.unit_mod(user, attack_skill(rs, ability))
	return 0


## The check an attack rolls: the ability's "skill", else its "move" (PbtA), else combat.default_skill.
static func attack_skill(rs: RulesetCustom, ability: Dictionary) -> String:
	return str(ability.get("skill", ability.get("move", _combat(rs).get("default_skill", ""))))


static func defense(rs: RulesetCustom, u) -> int:
	if rs._eng:
		return rs._eng.defense(u)
	if rs._lp:
		return rs._lp.combat_dice(u)
	if rs._fc:
		return rs._fc.defense(u)
	if rs._ch or rs._pc:
		return 0
	return int(u.ac)


static func armor_mode(rs: RulesetCustom) -> String:
	return str(rs._sec("harm").get("armor_mode", "steps"))


static func defend_mod(rs: RulesetCustom, u) -> int:
	return rs._cap(rs.unit_mod(u, str(_combat(rs).get("defend_skill", ""))) + (int(u.ac) if armor_mode(rs) == "steps" else 0))


## Encodes the situation for hit_chance/attack_roll (they get no units):
## >= 1500: the target rolls to defend with (value - 2000); 400..1499: the attacker rolls with (value - 500)
## armor against it; below 400: a target number to beat.
static func defense_against(rs: RulesetCustom, attacker, target) -> int:
	if rs._eng:
		return rs._eng.defense_against(attacker, target)
	if rs._lp:
		return rs._lp.combat_dice(target)
	if rs._fc:
		return rs._fc.defense(target)
	if rs._pc:
		return 0
	if rs._ch:
		return 0
	if str(_combat(rs).get("party_attack" if attacker.party_side() else "enemy_attack", "")) == "auto":
		return RulesetCustom.AUTO_HIT   # Cairn: attacks always hit; only damage is rolled
	if attacker.party_side() or str(_combat(rs).get("enemy_attack", "target_defends")) == "roll":
		match armor_mode(rs):
			"steps": return RulesetCustom.STEPS_BASE + int(target.ac)
			"target": return int(target.ac)
		return RulesetCustom.STEPS_BASE
	return RulesetCustom.DEFEND_BASE + defend_mod(rs, target)


static func attack_roll(rs: RulesetCustom, user, ability: Dictionary, target, adv: bool, dis: bool, bonus: int, target_defense: int) -> Dictionary:
	if rs._eng:
		return rs._eng.attack_roll(user, ability, target, adv, dis, bonus, target_defense)
	if rs._fc:
		return rs._fc.attack_roll(user, ability, target, adv, dis, bonus, target_defense)
	if rs._lp:
		return rs._lp.attack_roll(user, bonus, target_defense)
	if rs._pc:
		return rs._pc.attack_roll(user, ability, target, adv, dis, bonus, target_defense)
	if rs._ch:
		return rs._ch.attack_roll(user, ability, target)
	var a := (1 if adv else 0) - (1 if dis else 0)
	var km := rs._adv_mode() == "keep"
	if target_defense >= RulesetCustom.AUTO_HIT:
		return {"roll": 0, "total": 0, "hit": true, "crit": false, "tier": "success", "rolls": [], "note": "hits automatically"}
	if target_defense >= 1500:   # the target defends
		var dm := target_defense - RulesetCustom.DEFEND_BASE - (0 if km else a)
		var d := rs.roll_for(target, dm, 0, -a if km else 0)
		var t := rs.result_of(int(d["value"]))
		var avoided: bool = RulesetCustom.RANK.get(t, 1) >= 3
		var out := {"roll": int(d["value"]), "total": int(d["value"]), "hit": not avoided, "crit": false, "tier": t, "rolls": d["rolls"],
			"damage_scale": float(_combat(rs).get("defend_partial_damage", 0.5)) if t == "partial" else 1.0,
			"note": "%s defends: %s%s" % [target.display_name, rs.band_for(int(d["value"])).get("label", t), " (%s)" % d["spent"] if d["spent"] != "" else ""]}
		var gm := str(ability.get("gm_move", ""))
		if gm != "":   # gm_moves: the threat's move names what happens (and may move a tracker on a hit)
			out["gm_move"] = gm
			out["note"] = "GM move: %s; %s" % [str(rs._find("gm_moves", gm).get("name", ability.get("name", gm))), out["note"]]
		return out
	var mod := bonus + (0 if km else a)
	var tgt := 0
	if target_defense >= 400:
		mod -= target_defense - RulesetCustom.STEPS_BASE
	else:
		tgt = target_defense
	var r := rs.roll_for(user, mod, tgt, a if km else 0)
	var t2 := rs.result_of(int(r["value"]))
	var sk := attack_skill(rs, ability)
	var res := {"roll": int(r["value"]), "total": int(r["value"]), "hit": RulesetCustom.RANK.get(t2, 1) >= 2, "crit": t2 == "critical", "tier": t2, "rolls": r["rolls"], "spent_id": str(r.get("spent_id", "")),
		"note": "%s %s%s" % [rs.check_label(sk), rs.band_for(int(r["value"])).get("label", t2), " (%s)" % r["spent"] if r["spent"] != "" else ""]}
	# a skill's own outcome for this result (PbtA moves): skills[].on_partial / on_fail / ...
	var eff = rs._find("skills", sk).get("on_" + t2, {})
	if eff is Dictionary and user.party_side():
		if bool(eff.get("counter", false)):
			res["counter"] = true   # the target hits back (attack_resolved hook)
		if str(eff.get("damage_minus", "")) != "":
			res["damage_mod"] = -Dice.roll(str(eff["damage_minus"]))
		if str(eff.get("status", "")) != "":
			res["self_status"] = [str(eff["status"]), int(eff.get("rounds", 2))]
	rs._xp_on_fail(user, t2)
	return res


static func hit_chance(rs: RulesetCustom, bonus: int, target_defense: int, adv: bool, dis: bool) -> float:
	if rs._eng:
		return rs._eng.hit_chance(bonus, target_defense, adv, dis)
	if rs._fc:
		return rs._fc.hit_chance(bonus, target_defense, adv, dis)
	if rs._lp:
		return rs._lp.win_chance(bonus, target_defense)
	if rs._pc:
		return rs._pc.hit_chance(bonus, target_defense, adv, dis)
	if rs._ch:
		return rs._ch.hit_chance(bonus + (1 if adv else 0) - (1 if dis else 0))
	var a := (1 if adv else 0) - (1 if dis else 0)
	var km := rs._adv_mode() == "keep"
	if target_defense >= RulesetCustom.AUTO_HIT:
		return 1.0
	if target_defense >= 1500:
		return 1.0 - rs.p_result(target_defense - RulesetCustom.DEFEND_BASE - (0 if km else a), ["success", "critical"], 0, -a if km else 0)
	var mod := bonus + (0 if km else a)
	var tgt := 0
	if target_defense >= 400:
		mod -= target_defense - RulesetCustom.STEPS_BASE
	else:
		tgt = target_defense
	return rs.p_result(mod, ["partial", "success", "critical"], tgt, a if km else 0)


## combat.class_damage_field: "CLASS" in an ability's damage is that field of the user's class (PbtA: the playbook die).
static func damage_expr(rs: RulesetCustom, user, _ability: Dictionary, expr: String) -> String:
	if rs._eng:
		return rs._eng.damage_expr(user, _ability, expr)
	var f := str(_combat(rs).get("class_damage_field", ""))
	if f != "" and expr.contains("CLASS"):
		expr = expr.replace("CLASS", str(user.class_def().get(f, "1d6")))
	return expr


static func crit_extra(rs: RulesetCustom, _dmg_expr: String) -> int:
	if rs._eng:
		return rs._eng.crit_extra(_dmg_expr)
	return 0   # final_damage applies combat.critical_damage


static func damage_mod(rs: RulesetCustom, _u, _stat: String) -> int:
	if rs._eng:
		return rs._eng.damage_mod(_u, _stat)
	return 0


static func final_damage(rs: RulesetCustom, _user, _ability: Dictionary, target, dmg: int, dmg_expr: String, roll: Dictionary) -> int:
	if rs._eng:
		return rs._eng.final_damage(_user, _ability, target, dmg, dmg_expr, roll)
	if rs._lp:
		return rs._lp.final_damage(dmg, roll)
	if rs._pc:
		return rs._pc.final_damage(_user, _ability, target, dmg, dmg_expr, roll)
	if rs._fc:
		return rs._fc.final_damage(_user, _ability, target, dmg, dmg_expr, roll)
	if rs._ch:
		return rs._ch.final_damage(_user, target, dmg, roll)
	var c := _combat(rs)
	var t := str(roll.get("tier", ""))
	if str(c.get("damage", "weapon")) == "by_band" and t != "":
		dmg = int(c.get("damage_by_band", {}).get(t, dmg))
	elif t == "critical":
		match str(c.get("critical_damage", "none")):
			"double": dmg *= 2
			"max": dmg = maxi(dmg, RulesetCustom.dice_max(dmg_expr))
	var scale := float(roll.get("damage_scale", 1.0))
	if dmg > 0 and scale < 1.0:
		# combat.partial_damage_rounding: "up" (default; at least 1) or "down" (PbtA: half of 1 is 0)
		dmg = floori(dmg * scale) if str(c.get("partial_damage_rounding", "up")) == "down" else maxi(ceili(dmg * scale), 1)
	dmg += int(roll.get("damage_mod", 0))   # a skill's on_<result>.damage_minus
	if armor_mode(rs) == "reduce" and target:
		dmg -= rs.armor_after_piercing(target, _ability)
	dmg = maxi(dmg, 0)
	var ab := str(rs._sec("harm").get("absorb", ""))
	if ab != "" and target and rs._holds(target, rs._find("resources", ab)) and dmg > 0:
		var r := rs._find("resources", ab)
		var room := int(r.get("max", 0)) - rs.meter(target, ab)
		var soak := mini(room, dmg)
		rs.set_meter(target, ab, rs.meter(target, ab) + soak)
		dmg -= soak
	if target:
		target.rs["_last_hit"] = dmg   # the zero-hp table reads "hp lost by this hit"
	return dmg
