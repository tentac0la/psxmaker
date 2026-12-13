@tool
extends RefCounted
## Reaching 0 hp: harm tables, thresholds, counter-blows (RulesetCustom).
## Split out of scripts/rulesets/custom/ruleset.gd: static functions taking the RulesetCustom as `rs`;
## %s keeps a forward with the same signature for each.

static func on_zero_hp(rs: RulesetCustom, u, overflow: int) -> bool:
	if rs._eng:
		return rs._eng.on_zero_hp(u, overflow)
	var h := rs._sec("harm")
	var stand := str(h.get("zero_hp", "down")) == "stand"
	var ov = h.get("overflow", {})
	if overflow > 0 and ov is Dictionary and str(ov.get("stat", "")) != "":
		var sid := str(ov["stat"])
		var own: Dictionary = u.rs.get("stats", {})
		own[sid] = maxi(rs.stat_value(u, sid) - overflow, 0)
		u.rs["stats"] = own
		_post(rs, "%s loses %d %s (now %d)." % [u.display_name, overflow, rs.check_label(sid), int(own[sid])])
		var failed := int(own[sid]) <= 0 or not bool(rs.check(u, sid, int(ov.get("save_dc", 0)))["success"])
		if failed:
			var st := str(ov.get("fail_status", ""))
			if st != "":
				u.add_status(st, int(ov.get("rounds", 99)))
			_post(rs, "%s fails the %s save%s" % [u.display_name, rs.check_label(sid), " and is taken out!" if bool(ov.get("fail_down", true)) else "."])
			if bool(ov.get("fail_down", true)):
				u.hp = 0
				return false
		u.hp = 0
		return stand
	var zt = h.get("zero_table", {})
	if zt is Dictionary and not zt.get("rows", []).is_empty() and (overflow == 0 or str(zt.get("when", "exact")) == "any"):
		if not apply_zero_row(rs, u, int(u.rs.get("_last_hit", 0))):
			u.hp = 0
			return false
	u.hp = 0
	return stand


## Run the zero-hp table row for a hit that took `lost` hp. Returns false if the row puts the unit down.
static func apply_zero_row(rs: RulesetCustom, u, lost: int) -> bool:
	var row := zero_row(rs, lost)
	if row.is_empty():
		return true
	var ok := true
	var save := str(row.get("save", ""))
	if save != "":
		ok = bool(rs.check(u, save, int(row.get("save_dc", 0)))["success"])
	_post(rs, "%s: %s%s" % [u.display_name, str(row.get("name", "Scar")), (" (%s save %s)" % [rs.check_label(save), "passed" if ok else "failed"]) if save != "" else ""])
	if str(row.get("text", "")) != "":
		_post(rs, "  " + str(row["text"]))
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
		_post(rs, "  max %s: %d" % [rs.health_label(), u.max_hp])
	var st_id := str(row.get("stat", ""))
	if ok and st_id != "" and str(row.get("stat_dice", "")) != "":
		var r2 := Dice.roll(str(row["stat_dice"]))
		var own: Dictionary = u.rs.get("stats", {})
		var cur := rs.stat_value(u, st_id)
		match str(row.get("stat_mode", "raise")):
			"add": cur += r2
			"set": cur = r2
			_: cur = maxi(cur, r2)
		own[st_id] = cur
		u.rs["stats"] = own
		_post(rs, "  %s: %d" % [rs.check_label(st_id), cur])
	return not bool(row.get("down", false))


static func zero_row(rs: RulesetCustom, lost: int) -> Dictionary:
	for row in rs._sec("harm").get("zero_table", {}).get("rows", []):
		if row is Dictionary and lost >= int(row.get("min", 0)) and lost <= int(row.get("max", 999)):
			return row
	return {}


static func _post(rs: RulesetCustom, text: String) -> void:
	print("[custom] ", text)
	var ml = Engine.get_main_loop()
	if ml is SceneTree and ml.current_scene != null and "hud" in ml.current_scene and ml.current_scene.hud != null:
		ml.current_scene.hud.post(text)


static func effect_dc(rs: RulesetCustom, _u) -> int:
	if rs._eng:
		return rs._eng.effect_dc(_u)
	if rs._fc:
		return rs._fc.effect_dc(_u)
	if rs._pc:
		return rs._pc.effect_dc(_u)
	return 10


static func attach(rs: RulesetCustom, rules_node: Node) -> void:
	rules_node.hook("attack_resolved", func(ctx): CustomEffects.on_attack(rs, ctx))
	rules_node.hook("attack_mods", func(ctx): CustomEffects.on_attack_mods(rs, ctx))
	rules_node.hook("attack_advantage", func(ctx): CustomEffects.on_attack_advantage(rs, ctx))
	rules_node.hook("turn_start", func(ctx): CustomEffects.fire(rs, ctx.get("unit"), "turn_start"))
	rules_node.hook("combat_start", func(ctx):
		for u in ctx.get("units", []):
			CustomEffects.fire(rs, u, "combat_start"))
	if rs._eng:
		rs._eng.attach(rules_node)
		return
	rules_node.hook("attack_resolved", rs._on_attack)
	rules_node.hook("unit_abilities", rs._on_unit_abilities)


## Abilities a creator pick or a level-up pick gave (Unit.rs["abilities"]).
static func _on_unit_abilities(rs: RulesetCustom, ctx: Dictionary) -> void:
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


static func _on_attack(rs: RulesetCustom, ctx: Dictionary) -> void:
	if rs._pc or rs._fc:
		return
	if rs._ch:
		rs._ch.on_attack(ctx)
		return
	var roll: Dictionary = ctx.get("roll", {})
	var user = ctx["user"]
	var op = rs._combat().get("on_partial_attack", {})
	if op is Dictionary and str(op.get("status", "")) != "" and user.party_side() and str(roll.get("tier", "")) == "partial" and user.alive \
			and not roll.has("damage_scale"):
		user.add_status(str(op["status"]), int(op.get("rounds", 2)))
	if roll.has("self_status") and user.alive:
		user.add_status(str(roll["self_status"][0]), int(roll["self_status"][1]))
	var gm := rs._find("gm_moves", str(roll.get("gm_move", "")))
	if str(gm.get("track", "")) != "" and ctx.get("hit", false):
		for line in rs.track(str(gm["track"]), int(gm.get("add", 1))):
			_post(rs, "  " + str(line))
	var target = ctx.get("target")
	if roll.get("counter", false) and target and is_instance_valid(target) and target.alive and user.alive and ctx.has("combat"):
		_counter(rs, target, user, ctx["combat"])
	if target and target.alive:
		for th in rs._sec("harm").get("thresholds", []):
			if int(target.hp) <= int(th.get("at", 0)) and str(th.get("status", "")) != "":
				target.add_status(str(th["status"]), int(th.get("rounds", 99)))


## Armor that soaks this ability's damage (armor_mode "reduce"): the target's armor less the ability's "piercing".
static func armor_after_piercing(rs: RulesetCustom, target, ability: Dictionary) -> int:
	return maxi(int(target.ac) - int(ability.get("piercing", 0)), 0)


## A counter-blow: the target's first plain attack in reach hits back, armor soaking it (skills[].on_<result>.counter).
static func _counter(rs: RulesetCustom, t, u, combat) -> void:
	for aid in t.abilities:
		var a: Dictionary = t.ability(aid)
		if str(a.get("type", "attack")) != "attack" or a.has("save"):
			continue
		if MoveRules.flat_dist(t.global_position, u.global_position) > float(a.get("range", 1.6)) + 0.4:
			return
		var dmg := Dice.roll(combat.damage_expr(t, a))
		if rs.armor_mode() == "reduce":
			dmg -= armor_after_piercing(rs, u, a)
		dmg = maxi(dmg, 0)
		var taken: int = u.take_damage(dmg, str(a.get("element", ""))) if dmg > 0 else 0
		_post(rs, "  %s hits back (%s): %d" % [t.display_name, a.get("name", aid), taken])
		return
