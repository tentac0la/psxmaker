class_name LancerTest
extends IsleTest
## Lancer adventure "Relay Station" (the AI fights for the party), plus direct checks of the ruleset's rules:
##     godot --headless --path . --quit-after 400000 -- --adventure lancer --lancer-test
## Prints "[lancer] ..." lines, "[lancer] CHECK name PASS/FAIL", and "[lancer] RESULT ...". Dice are real.

var passed := 0
var failed := 0


func say(t: String) -> void:
	log.append(t)
	print("[lancer] " + t)


func ok(name: String, cond: bool, detail := "") -> void:
	if cond:
		passed += 1
	else:
		failed += 1
	print("[lancer] CHECK %s %s %s" % [name, "PASS" if cond else "FAIL", detail])


func run(m) -> void:
	main = m
	Engine.time_scale = 6.0
	await _wait(1.0)
	await talk_through([])
	var rs: RulesetLancer = Rules.ruleset
	say("start: ruleset %s room %s party %s" % [rs.id, GameState.current_room, GameState.party_ids()])
	_rules_checks(rs)
	await _level_check(rs)
	await talk_unit_obj("Briefing", ["Read the situation"])
	await use_talk("Crate", ["Take"])
	await go("ln_yard", "from_dock")
	await use_talk("Gate", ["Hack"])
	await fight("yard")
	_order_check(rs)
	await rest()
	await go("ln_relay", "from_yard")
	for i in 4:
		if GameState.get_flag("ln_relay_online"):
			break
		await use_talk("Terminal", ["Restore"])
	await fight("relay")
	await use_talk("Bay", ["full repair"])
	say("after repair: %s" % [main.party.map(func(u): return "%d/%d s%d" % [u.hp, u.max_hp, int(rs.st(u)["lost_structure"])])])
	await go("ln_core", "from_relay")
	await fight("core")
	await use_talk("Console", ["all-clear"])
	await _wait(1.0)
	say("RESULT checks=%d/%d relay_online=%s gate=%s demolisher_killed=%s complete=%s party alive %d structure_lost=%s" % [passed, passed + failed,
		GameState.get_flag("ln_relay_online"), GameState.get_flag("ln_yard_dark"), GameState.flags.get("killed_ln_demolisher", 0),
		GameState.get_flag("adventure_complete_lancer"), main.party.filter(func(u): return u.alive).size(),
		main.party.map(func(u): return int(rs.st(u)["lost_structure"]))])
	main.get_tree().quit()


func talk_unit_obj(node_name: String, picks: Array) -> void:
	await use_talk(node_name, picks)


func _rules_checks(rs: RulesetLancer) -> void:
	var p: Unit = main.party[0]
	var info := rs.li(p)
	ok("pilot derived", not info.is_empty() and p.max_hp >= 10 + 2 * int(info["hase"]["hull"]) and p.ac == 8 + int(info["hase"]["agility"]),
		"hp %d evasion %d hase %s grit %s" % [p.max_hp, p.ac, info["hase"], info["grit"]])
	ok("difficulty table", rs.difficulty_for(10) == 0 and rs.difficulty_for(13) == 1 and rs.difficulty_for(16) == 2 and rs.difficulty_for(19) == 3 and rs.difficulty_for(7) < 0)
	var hi := true
	var lo := true
	for i in 200:
		hi = hi and int(RulesetLancer.accuracy_roll(2)["acc"]) >= 1 and int(RulesetLancer.accuracy_roll(2)["acc"]) <= 6
		lo = lo and int(RulesetLancer.accuracy_roll(-1)["acc"]) <= -1 and int(RulesetLancer.accuracy_roll(-1)["acc"]) >= -6
	ok("accuracy and difficulty dice", hi and lo and int(RulesetLancer.accuracy_roll(0)["acc"]) == 0)
	var c := rs.check(p, "assault", 10)
	ok("check shape", c.has("total") and c.has("success") and int(c["total"]) == int(c["roll"]) + int(c["bonus"]) + int(c["acc"]))
	ok("trigger bonus", rs.check_bonus(p, "assault") + rs.check_bonus(p, "hold_your_ground") == 4 or rs.check_bonus(p, "assault") == 2, "assault %d" % rs.check_bonus(p, "assault"))
	# heat: overflow becomes stress and the excess carries over
	var t: Unit = main.party[1]
	var cap := int(rs.li(t)["heat_cap"])
	rs.add_heat(t, cap + 2)
	ok("overheat", int(rs.st(t)["lost_stress"]) == 1 and int(rs.st(t)["heat"]) == 2, "stress lost %s heat %s" % [rs.st(t)["lost_stress"], rs.st(t)["heat"]])
	# armor, Exposed, heat damage
	var npc_info := {}
	var fake := {"element": "kinetic", "weapon": true}
	var armored: Unit = main.party[2]
	armored.set_meta("ln", rs.li(armored).merged({"armor": 2}, true))
	ok("armor", rs.final_damage(p, fake, armored, 5, "1d6", {}) == 3)
	armored.add_status("ln_exposed", 2)
	armored.set_meta("ln", rs.li(armored).merged({"armor": 2}, true))   # add_status recalculated
	ok("exposed doubles before armor", rs.final_damage(p, fake, armored, 5, "1d6", {}) == 8)
	armored.remove_status("ln_exposed")
	var h0 := int(rs.st(armored)["heat"])
	ok("heat damage goes to the meter", rs.final_damage(p, {"element": "heat"}, armored, 2, "2", {}) == 0 and int(rs.st(armored)["heat"]) == h0 + 2)
	armored.recalc_stats()
	# structure
	var s: Unit = main.party[3]
	s.take_damage(s.max_hp)
	ok("structure damage", s.alive and int(rs.st(s)["lost_structure"]) == 1 and s.hp >= 1, "hp %d/%d lost %s" % [s.hp, s.max_hp, rs.st(s)["lost_structure"]])
	var sv := s.to_save()
	var s2 := Unit.new()
	s2.setup(s.unit_id, GameState.units_db[s.unit_id])
	s2.from_save(JSON.parse_string(JSON.stringify(sv)))
	ok("state saves", int(rs.st(s2)["lost_structure"]) == 1)
	s2.free()
	# a NPC is destroyed by its only structure
	var e := Unit.new()
	e.setup("ln_assault", GameState.units_db["ln_assault"])
	main.add_child(e)
	e.take_damage(e.max_hp + 1)
	ok("npc destroyed at 0", not e.alive, "hp %d/%d" % [e.hp, e.max_hp])
	e.queue_free()
	# creator hooks build a usable pilot
	var made := {"class": "ln_pilot_swallowtail", "stats": {"str": 0, "dex": 2, "con": 0, "int": 1, "wis": 1, "cha": 0}, "level": 1}
	rs.creator_finish(made, {"weapon1": "ln_w_marker_rifle", "system1": "ln_s_scrambler", "trigger1": "spot", "trigger2": "spot", "talent1": "ln_t_ace"})
	var cu := Unit.new()
	cu.setup("made", made)
	main.add_child(cu)
	ok("creator pilot", cu.level == 2 and rs.li(cu).get("pilot", false) and "ln_w_marker_rifle" in cu.abilities and rs.check_bonus(cu, "spot") == 4 and cu.max_hp > 0,
		"hp %d abilities %s" % [cu.max_hp, cu.abilities])
	cu.queue_free()
	# interlock: a hot mech will not fire a heat weapon
	var hot: Unit = main.party[1]
	rs.st(hot)["heat"] = cap
	ok("heat interlock", not rs.can_use_ability(hot, "ln_w_heavy_cannon", GameState.abilities_db["ln_w_heavy_cannon"]))
	rs.st(hot)["heat"] = 0


func _level_check(rs: RulesetLancer) -> void:
	var p: Unit = main.party[0]
	var before := int(rs.li(p)["hase"]["hull"])
	GameState.add_xp(100)
	ok("can level up", p.can_level_up(), "xp %d level %d" % [GameState.party_xp, p.level])
	p.level_up("", "str")
	ok("level up raises hull", p.level == 3 and int(rs.li(p)["hase"]["hull"]) == before + 1 and int(rs.li(p)["grit"]) == 2, "hull %s grit %s" % [rs.li(p)["hase"]["hull"], rs.li(p)["grit"]])


func _order_check(rs: RulesetLancer) -> void:
	var o: Array = main.combat.order
	var sides: Array = o.map(func(u): return u.party_side())
	var alt := true
	for i in range(1, 2 * mini(sides.count(true), sides.count(false))):
		if sides[i] == sides[i - 1]:
			alt = false
	ok("turn order alternates", alt, str(sides))
