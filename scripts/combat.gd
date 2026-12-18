class_name Combat
extends Node
## Turn-based combat: initiative, turns, movement budget, abilities, surfaces, end conditions.
## Shared by player input (main.gd) and the AI (ai_controller.gd); both call
## plan_move / execute_move / perform_ability so they follow identical rules.

const EYE := 1.3        # line of sight runs from eye height: 1 m crates are cover, not walls
const CHEST := 1.0

var main
var active := false
var order: Array = []
var turn_index := -1
var current: Unit
var round_num := 1
var trick_cooldown := 0   # rounds before any AI may use another environmental trick
var ai := AIController.new()
var surprised: Array = []   # lose their first turn


func start(participants: Array, surprised_units: Array = []) -> void:
	surprised = surprised_units.duplicate()
	active = true
	round_num = 1
	trick_cooldown = 0
	var rolls := {}
	order = participants.filter(func(u): return u.alive)
	for u in order:
		u.has_reaction = true
		rolls[u] = Rules.ruleset.initiative(u)
	order = Rules.ruleset.order_turns(order, rolls)   # 5e: highest roll first; Lancer alternates sides
	Audio.music(GameState.combat_music())
	Audio.slot("combat_start")
	main.hud.post("-- Combat! Initiative: " + ", ".join(order.map(func(u): return "%s %d" % [u.display_name, rolls[u]])))
	turn_index = -1
	Rules.emit_sync("combat_start", {"units": order.duplicate(), "combat": self})
	_next_turn()


## New units appear around `user` on its side and act right after it this round (Animate Trees).
## Room spawn markers aren't needed; they're gone when the room reloads.
func _summon(user: Unit, s: Dictionary) -> void:
	var uid := str(s.get("unit", ""))
	if not GameState.units_db.has(uid):
		return
	var n := int(s.get("count", 1))
	var r := float(s.get("radius", 2.5))
	for i in n:
		var u := Unit.new()
		u.setup(uid, GameState.units_db[uid])
		u.uid = "summon_%s_%d_%d" % [uid, round_num, i]
		u.faction = user.faction
		u.group_tag = user.group_tag
		u.ai_role = "aggressive"
		main.room._units.add_child(u)
		var a := TAU * i / n + randf() * 0.6
		u.global_position = user.global_position + Vector3(cos(a), 0, sin(a)) * r
		u.snap_to_ground()
		u.has_reaction = true
		u.died.connect(main._on_unit_died)
		u.update_label()
		order.insert(turn_index + 1 + i, u)
	main.hud.post("%s calls up %s x%d!" % [user.display_name, str(GameState.units_db[uid].get("name", uid)), n])


func abort() -> void:
	active = false
	order.clear()
	current = null


func end_turn() -> void:
	if not active:
		return
	if current:
		current.set_highlight("")
	_next_turn()


func _next_turn() -> void:
	if _check_end():
		return
	turn_index += 1
	if turn_index >= order.size():
		turn_index = 0
		round_num += 1
		_round_tick()
		await Rules.emit("round_start", {"combat": self})
		if not active:
			return
	current = order[turn_index]
	if not current.alive or current.faction not in ["party", "ally", "enemy"]:   # dead or surrendered
		_next_turn()
		return
	if current in surprised:
		surprised.erase(current)
		main.hud.post("%s is surprised and loses the turn." % current.display_name)
		_next_turn()
		return
	current.movement_left = current.speed
	current.has_action = true
	current.has_bonus = true
	current.has_reaction = true
	current.turn_flags = {}
	var skip = current.status_value("skip_turn")
	var stand = current.status_value("stand_cost")
	for line in current.tick_statuses():
		main.hud.post(line)
	if stand != null and current.statuses.any(func(st): return st["id"] == "prone"):
		current.remove_status("prone")
		current.movement_left = current.speed * (1.0 - float(stand))
		main.hud.post("  %s gets up." % current.display_name)
	if skip and current.alive:
		main.hud.post("%s can't act." % current.display_name)
		_next_turn()
		return
	_apply_surface_damage(current, _surfaces_at(current.global_position))
	if not current.alive:
		if not _check_end():
			_next_turn()
		return
	Rules.emit_sync("turn_start", {"unit": current, "combat": self})
	main.on_turn_started(current)
	if is_ai_controlled(current):
		await ai.take_turn(current, self)
		if active and current and not main.busy:
			end_turn()


func is_ai_controlled(u: Unit) -> bool:
	return u.faction != "party" or main.smoke_test


## Only units still fighting (party / enemy) count: surrendered units turn neutral.
func opponents_of(u: Unit) -> Array:
	return order.filter(func(o): return o.alive and o.faction in ["party", "ally", "enemy"] and o.party_side() != u.party_side())


func allies_of(u: Unit) -> Array:
	return order.filter(func(o): return o.alive and o.faction in ["party", "ally", "enemy"] and o.party_side() == u.party_side())


func _round_tick() -> void:
	trick_cooldown = max(trick_cooldown - 1, 0)
	for s in main.room.get_surfaces():
		s.tick_round()


func _check_end() -> bool:
	if not active:
		return true
	var party_alive := order.any(func(u): return u.alive and u.faction == "party")
	var enemies_alive := order.any(func(u): return u.alive and u.faction == "enemy")
	if party_alive and enemies_alive:
		return false
	active = false
	if current:
		current.set_highlight("")
	current = null
	var end_ctx := Rules.emit_sync("combat_end", {"combat": self, "party_alive": party_alive, "defeat_handled": false})
	main.on_combat_ended(party_alive, bool(end_ctx.get("defeat_handled", false)))
	return true


# --- Movement ------------------------------------------------------------------

func plan_move(u: Unit, dest: Vector3) -> Dictionary:
	var raw: PackedVector3Array = main.nav_path(u.global_position, dest)
	var occupied := func(p: Vector3) -> bool:
		for o in order:
			if o != u and o.alive and MoveRules.flat_dist(o.global_position, p) < MoveRules.UNIT_RADIUS:
				return true
		return false
	return MoveRules.analyze(raw, u.movement_left, main.room.get_surfaces(), occupied)


func execute_move(u: Unit, plan: Dictionary) -> void:
	var pts: PackedVector3Array = plan["points"]
	if pts.size() < 2:
		return
	u.movement_left = max(u.movement_left - float(plan["cost"]), 0.0)
	var pre: Dictionary = await Rules.emit("before_move", {"unit": u, "plan": plan, "combat": self, "cancel": false})
	if pre["cancel"] or not active:
		return
	await u.move_along(pts)
	_apply_surface_damage(u, plan["hazards"])
	main.room.check_traps(u, main)
	if active:
		await Rules.emit("after_move", {"unit": u, "combat": self})


## Warnings and an expected-damage penalty for a planned move (from modules, e.g. reactions).
func plan_info(u: Unit, plan: Dictionary) -> Dictionary:
	return Rules.emit_sync("plan_info", {"unit": u, "plan": plan, "combat": self, "warnings": [], "penalty": 0.0})


func _surfaces_at(p: Vector3) -> Array:
	return main.room.get_surfaces().filter(func(s): return s.is_hazard() and s.contains(p))


func _apply_surface_damage(u: Unit, hazards: Array) -> void:
	for s in hazards:
		if not is_instance_valid(s) or not u.alive:
			continue
		var dmg := Dice.roll(s.hazard_damage())
		var taken := u.take_damage(dmg, s.hazard_element())
		main.hud.post("  %s burns in %s for %d" % [u.display_name, s.type, taken])


# --- Abilities -----------------------------------------------------------------

func target_position(target) -> Vector3:
	if target is Unit:
		return target.global_position
	if target is Interactable:
		return target.target_point()
	return target


## Where attacks aim: a unit's chest, an object's target point, a little above a ground point.
func aim(target) -> Vector3:
	if target is Unit:
		return target.global_position + Vector3(0, CHEST, 0)
	if target is Interactable:
		return target.target_point()
	return target + Vector3(0, 0.3, 0)


## from = the viewer's FEET (eye height is added); to = an aim point (see aim()).
func has_los(from: Vector3, to: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(from + Vector3(0, EYE, 0), to)
	return main.world.get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## from = attacker's feet; target_aim = aim(target).
func in_range_and_los(from: Vector3, ability: Dictionary, target_aim: Vector3) -> bool:
	if MoveRules.flat_dist(from, target_aim) > float(ability.get("range", 1.5)):
		return false
	return has_los(from, target_aim)


## Situational modifiers from modules (high ground, cover...): {"hit": int, "ac": int, "notes": []}.
func attack_mods(user: Unit, ability: Dictionary, target: Unit, from := Vector3.INF) -> Dictionary:
	var ctx := {"user": user, "ability": ability, "target": target, "combat": self,
		"from": user.global_position if from == Vector3.INF else from, "hit": 0, "ac": 0, "notes": []}
	Rules.emit_sync("attack_mods", ctx)
	return ctx


## Advantage / disadvantage for an attack, from conditions on both sides.
func attack_advantage(user: Unit, ability: Dictionary, target: Unit) -> Dictionary:
	var adv := false
	var dis := false
	var src: Dictionary = Rules.ruleset.attack_advantage_sources(user, ability, target, main.all_units())
	var why: Array = []   # ruleset reasons, shown in the hit preview and the attack log
	if not src["adv"].is_empty():
		adv = true
		why.append_array(src["adv"].map(func(r): return "adv: " + str(r)))
	if not src["dis"].is_empty():
		dis = true
		why.append_array(src["dis"].map(func(r): return "dis: " + str(r)))
	var melee := float(ability.get("range", 1.5)) <= 2.0
	var aa = target.status_value("attackers_advantage")
	if aa == "all" or (aa == "melee" and melee):
		adv = true
	var sa = user.status_value("self_advantage")   # Reckless Attack (melee), Innate Sorcery (spell)
	if sa == "all" or (sa == "melee" and melee and ability.get("weapon", false)) or (sa == "spell" and str(ability.get("stat", "")) == "spell"):
		adv = true
	if target.status_value("attackers_disadvantage") == "all":   # Dodge, Patient Defense
		dis = true
	if user.status_value("pack_tactics") and main.all_units().any(func(o): return o != user and o.alive \
			and o.faction == user.faction and MoveRules.flat_dist(o.global_position, target.global_position) <= 1.6):
		adv = true   # Pack Tactics: an ally next to the target
	if not melee and target.status_value("ranged_attackers_disadvantage"):
		dis = true
	if user.status_value("attack_disadvantage"):
		dis = true
	var ctx := Rules.emit_sync("attack_advantage", {"user": user, "ability": ability, "target": target, "adv": adv, "dis": dis})
	return {"adv": ctx["adv"], "dis": ctx["dis"], "why": why}


func hit_chance(user: Unit, ability: Dictionary, target: Unit, from := Vector3.INF) -> float:
	if ability.get("auto_hit", false) or ability.has("save"):
		return 1.0
	var m := attack_mods(user, ability, target, from)
	var a := attack_advantage(user, ability, target)
	return Rules.ruleset.hit_chance(attack_bonus(user, ability) + int(m["hit"]), Rules.ruleset.defense_against(user, target) + int(m["ac"]), a["adv"], a["dis"])


func attack_bonus(user: Unit, ability: Dictionary) -> int:
	return Rules.ruleset.attack_bonus(user, ability)


## Damage expression for this user: level scaling + MOD substitution.
func damage_expr(user: Unit, ability: Dictionary, key := "damage") -> String:
	var expr := str(ability.get(key, "0"))
	var best := 0
	for lvl in ability.get("scale", {}):
		if user.level >= int(lvl) and int(lvl) > best:
			best = int(lvl)
			expr = str(ability["scale"][lvl])
	expr = expr.replace("MOD", str(Rules.ruleset.damage_mod(user, str(ability.get("stat", "str")))))
	expr = expr.replace("LEVEL", str(user.level))
	return Rules.ruleset.damage_expr(user, ability, expr)


func avg_damage(user: Unit, ability: Dictionary) -> float:
	var d := Dice.average(damage_expr(user, ability))
	if ability.has("extra_damage"):
		d += Dice.average(str(ability["extra_damage"]))
	if ability.get("weapon", false):
		d += user.dmg_bonus
	elif ability.has("stat") and str(ability["stat"]) == "spell":
		d += user.spell_dmg_bonus
	return d


## Units an area ability would hit around a point.
func aoe_targets(user: Unit, ability: Dictionary, center: Vector3) -> Array:
	var r := float(ability.get("aoe_radius", 0.0))
	var ff: bool = ability.get("friendly_fire", true)
	var out: Array = []
	for u in main.all_units():
		if not u.alive or MoveRules.flat_dist(u.global_position, center) > r:
			continue
		if not ff and (u == user or u.party_side() == user.party_side()) and ability.get("type") != "heal":
			continue
		if user.status_value("sculpt_spells") and u != user and u.party_side() == user.party_side() \
				and ability.get("type") != "heal" and str(ability.get("stat", "")) == "spell":
			continue   # Evoker: spells spare allies
		if ability.get("type") == "heal" and u.party_side() != user.party_side():
			continue
		out.append(u)
	return out


## target: Unit, Interactable, or Vector3 (ground). Caller validates range first.
func perform_ability(user: Unit, ability_id: String, target) -> void:
	var ab: Dictionary = user.ability(ability_id)   # weapon attacks use the equipped weapon
	var ab_name := str(ab.get("name", ability_id))
	if active and not user.can_use(ability_id):
		main.hud.post("%s can't use %s now." % [user.display_name, ab_name])
		return
	if not active and user.use_block_reason(ability_id, false) != "":   # exploring: slots and per-rest uses still apply
		main.hud.post("%s can't use %s: %s." % [user.display_name, ab_name, user.use_block_reason(ability_id, false)])
		return
	if active:
		user.spend(ability_id)
	else:
		user.spend(ability_id)   # still uses up per-rest charges outside combat
		user.has_action = true
	if ab.has("consumes"):
		user.consume(str(ab["consumes"]))
	Rules.emit_sync("ability_used", {"user": user, "ability_id": ability_id, "ability": ab, "target": target, "combat": self})
	var tpos := user.global_position if (ab.get("aoe_center", "") == "self" or float(ab.get("range", 1)) == 0.0) else target_position(target)
	user.act(str(ab.get("anim", "slash")), tpos if tpos != user.global_position else user.global_position + user.facing, str(ab.get("sfx", "")))
	await get_tree().create_timer(0.3, false).timeout   # let the wind-up play before the hit
	if ab.has("projectile") and tpos != user.global_position and is_instance_valid(user):
		await AbilityFx.fly(main.world, ab, user.global_position, tpos, GameState.sprites_db)   # lands, then the hit resolves
	if not is_instance_valid(user) or (typeof(target) == TYPE_OBJECT and not is_instance_valid(target)):
		return   # room changed mid-swing (load, retreat)

	match str(ab.get("type", "attack")):
		"special":
			var ctx := {"user": user, "ability_id": ability_id, "ability": ab, "target": target, "combat": self, "handled": false}
			await Rules.emit("perform_special", ctx)
			if not ctx["handled"]:
				push_warning("No module handled special ability " + ability_id)
		"summon":   # {"type": "summon", "summon": {"unit": "awakened_tree", "count": 2, "radius": 3}}
			_summon(user, ab.get("summon", {}))
		"self":
			_apply_effects(user, user, ab)
		"buff":
			var who: Unit = target if target is Unit else user
			_apply_effects(user, who, ab)
		"heal":
			var targets: Array = aoe_targets(user, ab, tpos) if ab.has("aoe_radius") else ([target] if target is Unit else [])
			for t in targets:
				var amt := Dice.roll(damage_expr(user, ab, "amount")) + user.heal_bonus
				if ab.has("hit_sfx"):
					Audio.sfx(str(ab["hit_sfx"]))
				if t.alive:
					t.heal(amt)
				else:
					t.revive(amt)
				main.hud.post("%s heals %s for %d" % [user.display_name, t.display_name, amt])
		_:
			if target is Interactable and not ab.has("aoe_radius"):
				var trig := "fire" if ab.get("element", "") == "fire" else "attack"
				if target.accepts(trig):
					main.hud.post("%s uses %s on the %s" % [user.display_name, ab_name, target.display_name()])
					await target.trigger(main)
			elif ab.has("aoe_radius"):
				var hits := aoe_targets(user, ab, tpos)
				main.hud.post("%s casts %s (%d caught)" % [user.display_name, ab_name, hits.size()])
				if target is Interactable and target.accepts("fire" if ab.get("element", "") == "fire" else "attack"):
					await target.trigger(main)
				for t in hits:
					_resolve_hit(user, ab, ab_name, t)
			elif target is Unit:
				var swings: int = user.attacks if ab.get("weapon", false) else 1
				if ab.has("swings"):   # Flurry of Blows (2), Eldritch Blast beams (swings_scale)
					swings = int(ab["swings"])
				for lv in ab.get("swings_scale", {}):
					if user.level >= int(lv):
						swings = max(swings, int(ab["swings_scale"][lv]))
				for i in swings:
					if not target.alive:
						break
					_resolve_hit(user, ab, ab_name, target)
			else:
				main.hud.post("%s casts %s at the ground" % [user.display_name, ab_name])

	if ab.has("surface"):
		main.room.add_surface(str(ab["surface"]), tpos, float(ab.get("surface_radius", 1.0)), int(ab.get("surface_rounds", -1)))

	await get_tree().create_timer(0.35, false).timeout
	_check_end()


## One attack roll (or saving throw) against one unit, with damage and on-hit status.
func _resolve_hit(user: Unit, ab: Dictionary, ab_name: String, target: Unit) -> void:
	Factions.on_attack(user, target)
	var element := str(ab.get("element", ""))
	var dmg_expr := damage_expr(user, ab)
	var hit := false
	var crit := false
	var half := false
	var text := ""
	var roll_info: Dictionary = {}
	if ab.has("save"):
		var st := str(ab["save"].get("stat", "dex"))
		var dc := int(ab["dc"]) if ab.has("dc") else user.spell_dc()   # monsters: the stat block's DC
		var r := Rules.ruleset.saving_throw(target, st, dc, st in str(target.status_value("save_advantage")))
		hit = not r["success"]
		half = r["success"] and ab["save"].get("half", true)
		if st == "dex" and target.status_value("evasion") and ab["save"].get("half", true):
			hit = false
			half = not r["success"]   # Evasion: success = nothing, failure = half
		text = "%s save %d vs DC %d: %s" % [st.to_upper(), r["total"], dc, "saved" if r["success"] else "failed"]
	elif ab.get("auto_hit", false):
		hit = true
		text = "auto"
	else:
		var a := attack_advantage(user, ab, target)
		var m := attack_mods(user, ab, target)
		var r := Rules.ruleset.attack_roll(user, ab, target, a["adv"], a["dis"],
				attack_bonus(user, ab) + int(m["hit"]), Rules.ruleset.defense_against(user, target) + int(m["ac"]))
		roll_info = r
		var roll := int(r["roll"])
		var total := int(r["total"])
		crit = bool(r["crit"])
		hit = bool(r["hit"])
		var tag := " (adv)" if a["adv"] and not a["dis"] else (" (dis)" if a["dis"] and not a["adv"] else "")
		if not m["notes"].is_empty() or not a["why"].is_empty():
			tag += " [" + ", ".join(m["notes"] + a["why"]) + "]"
		text = "%d (%s)%s" % [total, "nat %d" % roll if crit else str(roll), tag]
		if r.has("note"):   # ruleset detail (BRP: success level, parry/dodge)
			text += " " + str(r["note"])
	if not hit and not half:
		Audio.sfx("miss")
		main.hud.post("%s %s -> %s: %s MISS" % [user.display_name, ab_name, target.display_name, text])
		Rules.emit_sync("attack_resolved", {"user": user, "ability": ab, "target": target, "hit": false, "crit": false, "damage": 0, "combat": self, "roll": roll_info})
		return
	Audio.sfx("crit" if crit else str(ab.get("hit_sfx", "hit")))
	if str(ab.get("animation", "")) != "":   # data/animations.json (scripts/battle_anim.gd)
		BattleAnim.play(main, str(ab["animation"]), target.global_position)
	var dmg := Dice.roll(dmg_expr)
	if ab.get("weapon", false) and user.status_value("savage_attacker") and not user.turn_flags.has("savage"):
		user.turn_flags["savage"] = true
		dmg = max(dmg, Dice.roll(dmg_expr))   # Savage Attacker: roll twice, keep the better
	if crit:
		dmg += Rules.ruleset.crit_extra(dmg_expr)   # 5e: crits double the dice, not the modifier
	var riders: Array = []
	if ab.has("extra_damage"):   # Divine Smite and friends
		riders.append(str(ab["extra_damage"]))
	if ab.get("weapon", false) and not ab.has("save"):
		var sneak = user.status_value("sneak_attack")
		if sneak != null and not user.turn_flags.has("sneak"):
			var a2 := attack_advantage(user, ab, target)
			var flanked: bool = main.all_units().any(func(o): return o != user and o.alive and o.faction == user.faction \
				and MoveRules.flat_dist(o.global_position, target.global_position) <= 1.6)
			if (a2["adv"] and not a2["dis"]) or flanked:
				user.turn_flags["sneak"] = true
				riders.append(_scaled(user, sneak))
				text += " +sneak"
		var fz = user.status_value("conditional_rider")   # Berserker Frenzy: {"needs": ["raging", "reckless"], "dice": "2d6"}
		if fz is Dictionary and not user.turn_flags.has("frenzy") and fz.get("needs", []).all(func(s): return user.all_status_ids().has(s)):
			user.turn_flags["frenzy"] = true
			riders.append(str(fz.get("dice", "1d6")))
		var cs = user.status_value("bonus_vs_wounded")   # Hunter: Colossus Slayer
		if cs != null and target.hp < target.max_hp and not user.turn_flags.has("colossus"):
			user.turn_flags["colossus"] = true
			riders.append(str(cs))
	for r_expr in riders:
		dmg += Dice.roll(r_expr) + (Dice.roll(r_expr) if crit else 0)
	if ab.get("weapon", false):
		dmg += user.dmg_bonus
	elif str(ab.get("stat", "")) == "spell":
		dmg += user.spell_dmg_bonus
	var extra = target.status_value("extra_damage_taken")
	if extra != null and dmg > 0:
		dmg += Dice.roll(str(extra))
	dmg = Rules.ruleset.final_damage(user, ab, target, dmg, dmg_expr, roll_info)   # BRP: damage bonus, armour
	if half:
		dmg = dmg / 2
	var taken := 0
	if dmg > 0:
		taken = target.take_damage(max(dmg, 1), element)
	main.hud.post("%s %s -> %s: %s %s %d%s%s" % [user.display_name, ab_name, target.display_name, text,
		"HALF" if half else "HIT", taken, " CRIT" if crit else "", " (resisted)" if taken < dmg else ""])
	if not target.alive and taken > 0:
		var dob = user.status_value("on_kill_temp_hp")   # Fiend: Dark One's Blessing
		if dob != null:
			user.temp_hp = max(user.temp_hp, user.mod(str(dob)) + user.level)
			main.hud.post("  %s gains %d temporary HP" % [user.display_name, user.temp_hp])
	if not ab.has("save"):
		Rules.emit_sync("attack_resolved", {"user": user, "ability": ab, "target": target, "hit": true, "crit": crit, "damage": taken, "combat": self, "roll": roll_info})
	if ab.has("apply_status") and target.alive and not half:
		var resisted := false
		if ab.has("status_save"):   # Stunning Strike, Open Hand: the target gets a save
			resisted = Rules.ruleset.saving_throw(target, str(ab["status_save"]), int(ab["dc"]) if ab.has("dc") else user.spell_dc())["success"]
		if resisted:
			main.hud.post("  %s resists" % target.display_name)
		else:
			target.add_status(str(ab["apply_status"]), int(ab.get("status_rounds", 2)))
			main.hud.post("  %s is %s" % [target.display_name, GameState.statuses_db.get(ab["apply_status"], {}).get("name", "")])


## "3d6" or a level table {"1": "1d6", "3": "2d6"} (Sneak Attack).
func _scaled(user: Unit, spec) -> String:
	if spec is Dictionary:
		var best := 0
		var out := ""
		for k in spec:
			if user.level >= int(k) and int(k) >= best:
				best = int(k)
				out = str(spec[k])
		return out
	return str(spec)


func _apply_effects(user: Unit, who: Unit, ab: Dictionary) -> void:
	var e: Dictionary = ab.get("effects", {})
	var ab_name := str(ab.get("name", ""))
	if e.has("heal"):
		var amt := Dice.roll(damage_expr(user, {"damage": e["heal"], "stat": ab.get("stat", "con")}))
		who.heal(amt)
		main.hud.post("%s: %s heals %d" % [user.display_name, ab_name, amt])
	if e.has("temp_hp"):
		var t := Dice.roll(damage_expr(user, {"damage": e["temp_hp"], "stat": ab.get("stat", "con")}))
		who.temp_hp = max(who.temp_hp, t)
		main.hud.post("%s: %s, %d temporary HP" % [user.display_name, ab_name, t])
	if e.get("restore_action", false):
		who.has_action = true
		main.hud.post("%s: %s! Another action." % [user.display_name, ab_name])
	if e.has("status"):
		who.add_status(str(e["status"]), int(e.get("rounds", 3)))
		main.hud.post("%s: %s on %s" % [user.display_name, ab_name, who.display_name])
