class_name IronswornTest
extends IsleTest
## Scripted playthrough of the Ironsworn adventure "The Iron Vow" (the AI fights for the party):
##     godot --headless --path . --quit-after 400000 -- --adventure ironsworn --ironsworn-test
## Swear the vow, journey, camp, the wolves (Face Danger or fight), the raiders (Compel or fight), fulfill the vow.
## Prints "[ironsworn] ..." and "[ironsworn] RESULT ...". Dice are real.


func say(t: String) -> void:
	log.append(t)
	print("[ironsworn] " + t)


func run(m) -> void:
	main = m
	Engine.time_scale = 6.0
	await _wait(1.0)
	await talk_through([])
	var rs: RulesetCustom = Rules.ruleset
	say("system: %s family %s" % [rs.system_id(), rs.family()])
	var cc := CustomCreator.new(rs)   # the creator: archetype, the 3/2/2/1/1 array, three assets
	cc.name = "Test"
	cc.set_class("ironsworn_wayfarer")
	cc.set_value("assets", ["wayfinder", "archer", "hawk"])
	var made := cc.build_def()
	say("creator: problems %s stats %s picks %s abilities %s" % [cc.problems(), made.get("stats", {}), made["rs"].get("picks", []), made["rs"].get("abilities", [])])
	say("start: ruleset %s room %s party %s hp %s" % [Rules.ruleset.id, GameState.current_room, GameState.party_ids(), main.party.map(func(u): return "%d/%d" % [u.hp, u.max_hp])])
	_rules_check(rs)
	for i in 4:
		if GameState.get_flag("vow_sworn"):
			break
		await talk_unit("ironsworn_elder", ["Swear"])
	await use_talk("OracleStone", ["Ask"])
	await use_talk("Cache", ["Resupply"])
	say("hollow: vow %s supply %s" % [GameState.get_flag("vow_sworn"), GameState.flags.get("ironsworn_supply")])
	await go("ironsworn_trail", "from_hollow")
	await use_talk("Waystone", ["Undertake"])
	await use_talk("Campfire", ["Make Camp"])
	await go("ironsworn_ford", "from_trail")
	# the river blocks: no navmesh path to the far bank, only the Crossing (Face Danger) takes you over
	var far := Vector3(0, 0, -4.0)
	var wade: PackedVector3Array = main.nav_path(main.leader().global_position, far)
	say("ford: wading blocked %s" % ("PASS" if wade.size() < 2 or MoveRules.flat_dist(wade[wade.size() - 1], far) > 2.0 else "FAIL"))
	for i in 6:
		if GameState.get_flag("ford_crossed"):
			break
		await use_talk("Crossing", ["Face Danger"])
		await _wait(1.0)
	await _wait(1.0)
	say("ford: crossed %s (leader z %.1f)" % [GameState.get_flag("ford_crossed"), main.leader().global_position.z])
	await talk_unit("ironsworn_wolf", ["Face Danger"])
	await fight("ford")
	await rest()
	await go("ironsworn_barrow", "from_ford")
	await talk_unit("ironsworn_raider_chief", ["Compel"])
	await _wait(3.0)
	if GameState.get_flag("raiders_left"):   # they said they'd go: they have to actually be gone
		var still: int = main.room.get_units().filter(func(u): return is_instance_valid(u) and not u.is_queued_for_deletion() and u.group_tag == "raiders").size()
		say("barrow: raiders gone %s (%d left)" % ["PASS" if still == 0 else "FAIL", still])
	await fight("barrow")
	await use_talk("Relic", ["Fulfill"])
	await _wait(1.0)
	say("RESULT vow=%s progress=%d/10 vow_result=%s wolves_passed=%s raiders_left=%s chief_killed=%s complete=%s momentum=%s party alive %d" % [
		GameState.get_flag("vow_sworn"), rs.track_ticks("vow_relic") / 4, GameState.flags.get("vow_relic_result", "-"),
		GameState.get_flag("wolves_passed"), GameState.get_flag("raiders_left"), GameState.flags.get("killed_ironsworn_raider_chief", 0),
		GameState.get_flag("adventure_complete_ironsworn"),
		rs.meter(main.party[0], "momentum"), main.party.filter(func(u): return u.alive).size()])
	main.get_tree().quit()


## The challenge family's rules without walking into a fight: tiers, momentum, odds, Strike / End the Fight / Clash.
func _rules_check(rs: RulesetCustom) -> void:
	var hero = main.party[0]
	var wolf := Unit.new()
	wolf.setup("ironsworn_wolf", GameState.units_db["ironsworn_wolf"])
	wolf.faction = "enemy"
	main.world.add_child(wolf)
	var tiers := {}
	var mom_ok := true
	for i in 60:
		var before: int = rs.meter(hero, "momentum")
		var r := rs.check(hero, "face_danger", 0)
		tiers[r["tier"]] = true
		if not r["burned"]:
			var want := before + (1 if r["tier"] == "success" else (-1 if r["tier"] == "fail" else 0))
			mom_ok = mom_ok and rs.meter(hero, "momentum") == clampi(want, -6, 10)
	say("rules: tiers %s %s, momentum %s" % [tiers.keys(), "PASS" if tiers.size() == 3 else "FAIL", "PASS" if mom_ok else "FAIL"])
	_effects_check(rs, hero)
	var p := rs.hit_chance(2, 0, false, false)
	say("rules: hit chance +2 = %.3f %s" % [p, "PASS" if absf(p - 4.01 / 6.0) < 0.001 else "FAIL"])
	var strike: Dictionary = hero.ability("ironsworn_strike")
	var hits := 0
	for i in 40:
		var ar := rs.attack_roll(hero, strike, wolf, false, false, rs.attack_bonus(hero, strike), rs.defense_against(hero, wolf))
		if ar["hit"]:
			hits += 1
			var ticks := rs.final_damage(hero, strike, wolf, 1, "", ar)
			if ticks != int(ar["harm"]) * 8:
				say("rules: strike ticks FAIL (%d)" % ticks)
	say("rules: strike hits %d/40 %s" % [hits, "PASS" if hits > 0 and hits < 40 else "FAIL"])
	var bite: Dictionary = wolf.ability(wolf.abilities[0])
	var dmgs := {}
	for i in 60:
		var tr := rs.attack_roll(wolf, bite, hero, false, false, 0, 0)
		dmgs[rs.final_damage(wolf, bite, hero, 0, "", tr)] = true
	say("rules: clash harm values %s %s" % [dmgs.keys(), "PASS" if dmgs.size() >= 2 else "FAIL"])
	wolf.hp = 0   # full progress: End the Fight hits unless both challenge dice are 10
	var eft := rs.attack_roll(hero, hero.ability("ironsworn_end_the_fight"), wolf, false, false, 0, 0)
	say("rules: end the fight on a full track %s %s" % [eft["tier"], "PASS" if eft.get("end_fight", false) else "FAIL"])
	wolf.queue_free()


## Effects language (scripts/rulesets/custom/effects.gd): Wayfinder's +1 momentum on an Undertake a Journey
## strong hit (on top of the family's +1), Hawk's +1 on the roll, has_pick_<id>.
func _effects_check(rs: RulesetCustom, hero) -> void:
	var ok := true
	var strong := 0
	for i in 60:
		var before: int = rs.meter(hero, "momentum")
		var r := rs.check(hero, "undertake_a_journey", 0)
		if r["burned"]:
			continue
		var want := before + (2 if r["tier"] == "success" else (-1 if r["tier"] == "fail" else 0))
		strong += int(r["tier"] == "success")
		ok = ok and rs.meter(hero, "momentum") == clampi(want, -6, 10)
		rs.set_meter(hero, "momentum", 2)
	var hawk := CustomEffects.bonus(rs, hero, "undertake_a_journey") == 1 and CustomEffects.bonus(rs, hero, "face_danger") == 0
	var has := Rules.eval("has_pick_wayfinder") and not Rules.eval("has_pick_sway")
	say("rules: effects wayfinder momentum %s (%d strong), hawk bonus %s, has_pick %s" % [
		"PASS" if ok and strong > 0 else "FAIL", strong, "PASS" if hawk else "FAIL", "PASS" if has else "FAIL"])
	# burn: Wayfinder takes +1 momentum after the reset (2 reset + 1 strong + 1 Wayfinder strong + 1 burn = 5)
	var burns := 0
	var burn_ok := true
	for i in 40:
		rs.set_meter(hero, "momentum", 10)
		var r := rs.check(hero, "undertake_a_journey", 0)
		if r["burned"] and r["tier"] == "success":
			burns += 1
			burn_ok = burn_ok and rs.meter(hero, "momentum") == 5
	rs.set_meter(hero, "momentum", 2)
	# taken + stat: Shadow-Kin lowers heart by 1 and raises shadow by 2 (max 4), once
	var keep: Dictionary = hero.rs.duplicate(true)
	var h0: int = rs.stat_value(hero, "heart")
	var s0: int = rs.stat_value(hero, "shadow")
	var picks: Array = hero.rs.get("picks", []).duplicate()
	picks.append("shadow_kin")
	hero.rs["picks"] = picks
	hero.recalc_stats()
	hero.recalc_stats()
	var st_ok: bool = rs.stat_value(hero, "heart") == maxi(h0 - 1, 0) and rs.stat_value(hero, "shadow") == mini(s0 + 2, 4)
	hero.rs = keep
	hero.recalc_stats()
	# advancement.purchase: 3 XP for a new asset, 2 XP for an upgrade; Wayfinder's 2nd ability adds +1 to Secure an Advantage
	var xp0: int = GameState.party_xp
	var keep2: Dictionary = hero.rs.duplicate(true)
	GameState.party_xp = int(hero.rs.get("xp_spent", 0)) + 5
	var buys: Array = rs.purchases(hero)
	var has_new := buys.any(func(b): return b[0] == "new")
	var b0 := CustomEffects.bonus(rs, hero, "secure_an_advantage")
	var bought := rs.buy(hero, "upgrade", "wayfinder", 0)
	var b1 := CustomEffects.bonus(rs, hero, "secure_an_advantage")
	var dlg = load("res://scripts/rulesets/custom/level_up_dialog.gd").new()
	main.add_child(dlg)
	dlg.open(hero)
	var ui_ok: bool = dlg._rows["buy"][0].visible == (rs.xp_available(hero) >= 2)
	dlg.queue_free()
	var buy_ok: bool = has_new and bought and b1 == b0 + 1 and rs.xp_available(hero) == 3 and hero.can_level_up()
	hero.rs = keep2
	GameState.party_xp = xp0
	hero.recalc_stats()
	say("rules: asset purchase %s, upgrade dialog %s" % ["PASS" if buy_ok else "FAIL", "PASS" if ui_ok else "FAIL"])
	say("rules: effects burn %s (%d burns), shadow-kin stat once %s" % ["PASS" if burn_ok and burns > 0 else "FAIL", burns, "PASS" if st_ok else "FAIL"])
