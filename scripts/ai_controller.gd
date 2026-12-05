class_name AIController
extends RefCounted
## Three layers:
##   1. Strategy  - unit.ai_role sets intent and weights (set per encounter in room defs)
##   2. Utility   - sample reachable positions, score every ability/target/trick from each
##   3. Fallback  - if nothing scores > 0: advance and attack anything, else hold
##
## Roles:
##   aggressive  - default; maximize expected damage, likes kills
##   ranged      - keeps distance, penalized for ending next to enemies
##   trickster   - big bonus for environmental tricks hitting 2+ enemies
##   cautious    - flees when under 25% HP
##   hold        - stays near its spawn position

const RINGS := [0.0, 1.5, 3.0, 4.5, 6.0, 7.5, 9.0]
const DIRECTIONS := 8
const TRICK_COOLDOWN_ROUNDS := 2
const HAZARD_PENALTY := 4.0


func take_turn(unit: Unit, combat: Combat) -> void:
	var tree := combat.get_tree()
	await tree.create_timer(0.3).timeout
	if not combat.active or not unit.alive:
		return
	var role := unit.ai_role

	# 1. Strategy-level overrides
	if role == "cautious" and unit.hp <= unit.max_hp * 0.25:
		await _flee(unit, combat)
		return

	# 2. Opening moves the data marks with "ai": "opener" (Rage, Wild Shape, Innate Sorcery...)
	await _openers(unit, combat)
	if not combat.active or not unit.alive:
		return
	await Rules.emit("ai_turn", {"unit": unit, "combat": combat})   # ruleset upkeep (Lancer: vent heat)
	if not combat.active or not unit.alive:
		return

	# 2b. Summons ("type": "summon", e.g. Animate Trees): call them up first, while the fight is young.
	for ab_id in unit.abilities:
		var sab: Dictionary = unit.ability(ab_id)
		if sab.get("type") == "summon" and unit.can_use(ab_id) and combat.round_num <= 2:
			await combat.perform_ability(unit, ab_id, unit)
			if is_instance_valid(unit):
				await bonus_action(unit, combat)
			return

	# 3. Utility scoring
	var best := _best_plan(unit, combat, role)

	# Items: drink a healing consumable when badly hurt and it beats attacking.
	var potion := _best_heal_item(unit)
	if potion != "" and unit.hp <= unit.max_hp * 0.4:
		var heal_score := Dice.average(str(GameState.item(potion)["use"]["heal"])) * 0.9 + (3.0 if unit.hp <= unit.max_hp * 0.25 else 0.0)
		if best.is_empty() or heal_score > float(best["score"]):
			combat.main.hud.post(ItemRules.use_consumable(potion, unit, unit))
			unit.has_action = false
			if role != "hold" and not best.is_empty():   # still allowed to move
				await combat.execute_move(unit, best["plan"])
			return

	# 3. Fallback chain
	if best.is_empty() or float(best["score"]) <= 0.0:
		await _fallback(unit, combat)
	else:
		await _execute(unit, combat, best)
	if is_instance_valid(unit):
		await bonus_action(unit, combat)


func _best_plan(unit: Unit, combat: Combat, role: String) -> Dictionary:
	var foes := combat.opponents_of(unit)
	var best := {}
	var best_score := -INF
	for c in _sample_positions(unit, combat, foes):
		var pos: Vector3 = c["pos"]
		var pos_score := _position_score(unit, combat, c, role, foes)
		for ab_id in unit.abilities:
			var ab: Dictionary = unit.ability(ab_id)
			if str(ab.get("cost", "action")) not in ["action", "full"] or not unit.can_use(ab_id):   # "full" = both quick actions
				continue
			if ab.get("type") == "special":
				for t in foes:
					var ctx := {"unit": unit, "ability_id": ab_id, "ability": ab, "target": t, "from": pos, "score": -INF, "combat": combat}
					Rules.emit_sync("ai_special", ctx)
					if float(ctx["score"]) + pos_score > best_score:
						best_score = float(ctx["score"]) + pos_score
						best = {"score": best_score, "plan": c["plan"], "ability": ab_id, "target": t}
				continue
			if ab.get("type") != "attack":
				continue
			for t in foes:
				if not combat.in_range_and_los(pos, ab, combat.aim(t)):
					continue
				var s := _attack_score(unit, combat, ab, t, role, pos) + pos_score
				if s > best_score:
					best_score = s
					best = {"score": s, "plan": c["plan"], "ability": ab_id, "target": t}
			if combat.trick_cooldown > 0:
				continue
			for it in combat.main.room.get_interactables():
				var adv: Dictionary = it.advertise()
				if adv.is_empty() or not combat.in_range_and_los(pos, ab, it.target_point()):
					continue
				var s := _trick_score(unit, combat, adv, role, pos) + pos_score
				if s > best_score:
					best_score = s
					best = {"score": s, "plan": c["plan"], "ability": ab_id, "target": it, "trick": true}
	return best


func _best_heal_item(unit: Unit) -> String:
	var best := ""
	var best_avg := 0.0
	for id in unit.carried():
		var use: Dictionary = GameState.item(id).get("use", {})
		if use.has("heal") and Dice.average(str(use["heal"])) > best_avg:
			best_avg = Dice.average(str(use["heal"]))
			best = id
	return best


func _sample_positions(unit: Unit, combat: Combat, foes: Array) -> Array:
	var out: Array = []
	var seen := {}
	var origin := unit.global_position
	var targets: Array = []
	for r in RINGS:
		if r > unit.movement_left:
			break
		var n := 1 if r == 0.0 else DIRECTIONS
		for i in n:
			var ang := TAU * i / n
			targets.append(origin + Vector3(cos(ang), 0, sin(ang)) * r)
	for f in foes:   # spots next to each foe, for melee
		targets.append(f.global_position + (origin - f.global_position).normalized() * 1.0)
	for t in targets:
		var plan: Dictionary = {"points": PackedVector3Array([origin]), "cost": 0.0, "hazards": []}
		if MoveRules.flat_dist(t, origin) > 0.25:
			plan = combat.plan_move(unit, t)
		var pts: PackedVector3Array = plan["points"]
		if pts.is_empty():
			continue
		var end := pts[pts.size() - 1]
		var key := Vector2i(roundi(end.x * 2), roundi(end.z * 2))
		if seen.has(key):
			continue
		seen[key] = true
		out.append({"pos": end, "plan": plan})
	return out


func _position_score(unit: Unit, combat: Combat, c: Dictionary, role: String, foes: Array) -> float:
	var pos: Vector3 = c["pos"]
	var s := -0.05 * float(c["plan"]["cost"])                    # mild preference to not wander
	s -= float(combat.plan_info(unit, c["plan"])["penalty"])      # opportunity attacks etc.
	s -= HAZARD_PENALTY * c["plan"]["hazards"].size()
	for surf in combat.main.room.get_surfaces():                  # don't end turn standing in fire
		if surf.is_hazard() and surf.contains(pos):
			s -= HAZARD_PENALTY
	var nearest := INF
	for f in foes:
		nearest = min(nearest, MoveRules.flat_dist(pos, f.global_position))
	var hook := {"unit": unit, "pos": pos, "foes": foes, "score": 0.0, "combat": combat}
	Rules.emit_sync("ai_position", hook)
	s += float(hook["score"])
	match role:
		"ranged":
			s += 1.5 if nearest > 3.0 else -2.0
		"hold":
			s -= 0.5 * MoveRules.flat_dist(pos, unit.global_position)
	return s


func _attack_score(unit: Unit, combat: Combat, ab: Dictionary, t: Unit, role: String, from := Vector3.INF) -> float:
	if ab.has("aoe_radius"):
		var total := 0.0
		for v in combat.aoe_targets(unit, ab, t.global_position):
			var one := _single_score(unit, combat, ab, v, from)
			total += one if v.party_side() != unit.party_side() else -1.5 * one
		total -= 1.0 if int(ab.get("uses", 0)) > 0 or int(ab.get("slot", 0)) > 0 else 0.0
		return total
	var s := _single_score(unit, combat, ab, t, from)
	if role == "ranged" and float(ab.get("range", 1.5)) > 3.0:
		s += 1.0
	if ab.has("surface"):   # splash: don't set allies on fire, do like catching extra foes
		var r := float(ab.get("surface_radius", 1.0))
		for a in combat.allies_of(unit):
			if a != unit and MoveRules.flat_dist(a.global_position, t.global_position) <= r:
				s -= 4.0
		for f in combat.opponents_of(unit):
			if f != t and MoveRules.flat_dist(f.global_position, t.global_position) <= r:
				s += 1.5
	if ab.has("consumes"):
		s -= 1.0   # slight preference to save consumables for when they matter
	if int(ab.get("uses", 0)) > 0 or int(ab.get("slot", 0)) > 0:
		s -= 0.75 * max(1, int(ab.get("slot", 1)))  # and limited-use abilities / higher slots
	return s


func _single_score(unit: Unit, combat: Combat, ab: Dictionary, t: Unit, from := Vector3.INF) -> float:
	var avg := combat.avg_damage(unit, ab)
	if ab.has("swings"):
		avg *= int(ab["swings"])
		for lv in ab.get("swings_scale", {}):
			if unit.level >= int(lv):
				avg = combat.avg_damage(unit, ab) * max(int(ab["swings"]), int(ab["swings_scale"][lv]))
	elif ab.get("weapon", false):
		avg *= unit.attacks
	if str(ab.get("element", "")) in t.resists:
		avg /= 2.0
	var p := combat.hit_chance(unit, ab, t, from)
	if ab.has("save"):
		var st := str(ab["save"].get("stat", "dex"))
		var fail: float = Rules.ruleset.save_fail_chance(t, st, unit.spell_dc())
		p = fail + ((1.0 - fail) * 0.5 if ab["save"].get("half", true) else 0.0)
	var s := p * avg
	if avg >= t.hp:
		s += 4.0 * p                 # likely kill
	if ab.has("apply_status"):
		s += 2.0 * p
	s += 1.0 - float(t.hp) / t.max_hp   # focus wounded targets
	return s


## Self buffs worth using before acting, when a foe is within reach soon (ability "ai": "opener").
## "opener_melee": only when a foe is already in melee reach (Reckless Attack).
func _openers(unit: Unit, combat: Combat) -> void:
	var foes := combat.opponents_of(unit)
	if foes.is_empty():
		return
	var nearest := INF
	for f in foes:
		nearest = min(nearest, MoveRules.flat_dist(unit.global_position, f.global_position))
	for ab_id in unit.abilities:
		var ab: Dictionary = unit.ability(ab_id)
		var hint := str(ab.get("ai", ""))
		if not hint.begins_with("opener") or not unit.can_use(ab_id):
			continue
		var st := str(ab.get("effects", {}).get("status", ""))
		if st != "" and unit.all_status_ids().has(st):
			continue   # already up
		if hint == "opener_melee" and nearest > 1.8:
			continue
		if hint == "opener" and nearest > unit.speed + 12.0:
			continue
		if str(ab.get("cost", "action")) in ["action", "full"]:
			continue   # openers spend bonus or free actions, never the turn's action
		await combat.perform_ability(unit, ab_id, unit)
		if not combat.active or not unit.alive:
			return


## After the main action: use a bonus action if something worthwhile is available.
func bonus_action(unit: Unit, combat: Combat) -> void:
	if not is_instance_valid(unit) or not combat.active or not unit.alive or not unit.has_bonus:
		return
	var best_s := 1.0
	var best := {}
	for ab_id in unit.abilities:
		var ab: Dictionary = unit.ability(ab_id)
		if str(ab.get("cost", "action")) != "bonus" or not unit.can_use(ab_id):
			continue
		if ab.get("type") == "self":
			var e: Dictionary = ab.get("effects", {})
			if e.has("heal") and unit.hp <= unit.max_hp * 0.5:
				var sc := 3.0
				if sc > best_s:
					best_s = sc
					best = {"ability": ab_id, "target": unit}
			continue
		if ab.get("type") in ["heal", "buff"]:   # Healing Word, Lay on Hands, Bardic Inspiration on allies
			for a in combat.allies_of(unit):
				if not a.alive or not combat.in_range_and_los(unit.global_position, ab, combat.aim(a)):
					continue
				var sc2 := -INF
				if ab.get("type") == "heal" and a.hp <= a.max_hp * 0.5:
					sc2 = 3.0 + (1.0 - float(a.hp) / a.max_hp) * 4.0
				elif ab.get("type") == "buff" and a != unit and not a.all_status_ids().has(str(ab.get("effects", {}).get("status", ""))):
					sc2 = 1.5
				if sc2 > best_s:
					best_s = sc2
					best = {"ability": ab_id, "target": a}
			continue
		for t in combat.opponents_of(unit):
			var sc := -INF
			if str(ab.get("ai", "")) == "mark":   # Hex, Hunter's Mark: worth it on an unmarked foe in range
				if combat.in_range_and_los(unit.global_position, ab, combat.aim(t)) and not t.all_status_ids().has(str(ab.get("apply_status", ""))):
					sc = 2.0 + (1.0 - float(t.hp) / t.max_hp)
				if sc > best_s:
					best_s = sc
					best = {"ability": ab_id, "target": t}
				continue
			if ab.get("type") == "special":
				var ctx := {"unit": unit, "ability_id": ab_id, "ability": ab, "target": t, "from": unit.global_position, "score": -INF, "combat": combat}
				Rules.emit_sync("ai_special", ctx)
				sc = float(ctx["score"])
			elif ab.get("type") == "attack" and combat.in_range_and_los(unit.global_position, ab, combat.aim(t)):
				sc = _attack_score(unit, combat, ab, t, unit.ai_role)
			if sc > best_s:
				best_s = sc
				best = {"ability": ab_id, "target": t}
	if not best.is_empty():
		await combat.perform_ability(unit, best["ability"], best["target"])


func _trick_score(unit: Unit, combat: Combat, adv: Dictionary, role: String, from_pos: Vector3) -> float:
	var center: Vector3 = adv["center"]
	var r: float = adv["radius"]
	var dmg: float = adv["avg_damage"]
	var foes_hit := 0
	var allies_hit := 0
	for f in combat.opponents_of(unit):
		if MoveRules.flat_dist(f.global_position, center) <= r:
			foes_hit += 1
	for a in combat.allies_of(unit):
		if MoveRules.flat_dist(a.global_position, center) <= r:
			allies_hit += 1
	if MoveRules.flat_dist(from_pos, center) <= r:
		allies_hit += 1   # would hit itself from that spot
	if foes_hit == 0:
		return -INF
	var s := foes_hit * dmg * 0.6 - allies_hit * dmg * 1.5
	if role == "trickster" and foes_hit >= 2:
		s += 6.0
	return s


func _execute(unit: Unit, combat: Combat, best: Dictionary) -> void:
	await combat.execute_move(unit, best["plan"])
	if not combat.active or not unit.alive:
		return
	var target = best["target"]
	var ab: Dictionary = unit.ability(best["ability"])
	if target is Unit and not target.alive:
		return
	if target is Interactable and target.used:
		return
	if not combat.in_range_and_los(unit.global_position, ab, combat.aim(target)):
		return
	if best.get("trick", false):
		combat.trick_cooldown = TRICK_COOLDOWN_ROUNDS
	await combat.perform_ability(unit, best["ability"], target)


func _fallback(unit: Unit, combat: Combat) -> void:
	var foes := combat.opponents_of(unit)
	if foes.is_empty():
		return
	# Fallback 1: advance toward the nearest foe, then attack anything reachable.
	foes.sort_custom(func(a, b): return MoveRules.flat_dist(a.global_position, unit.global_position) < MoveRules.flat_dist(b.global_position, unit.global_position))
	await combat.execute_move(unit, combat.plan_move(unit, foes[0].global_position))
	if not combat.active or not unit.alive:
		return
	for ab_id in unit.abilities:
		var ab: Dictionary = unit.ability(ab_id)
		if ab.get("type") != "attack" or not unit.can_use(ab_id) or str(ab.get("cost", "action")) != "action":
			continue
		for f in foes:
			if f.alive and combat.in_range_and_los(unit.global_position, ab, combat.aim(f)):
				await combat.perform_ability(unit, ab_id, f)
				return
	# Fallback 2: nothing possible -> hold.
	combat.main.hud.post("%s holds position" % unit.display_name)


func _flee(unit: Unit, combat: Combat) -> void:
	var foes := combat.opponents_of(unit)
	var best: Dictionary = {}
	var best_d := -INF
	for c in _sample_positions(unit, combat, []):
		var d := INF
		for f in foes:
			d = min(d, MoveRules.flat_dist(c["pos"], f.global_position))
		if d > best_d:
			best_d = d
			best = c
	combat.main.hud.post("%s tries to flee!" % unit.display_name)
	if not best.is_empty():
		await combat.execute_move(unit, best["plan"])
