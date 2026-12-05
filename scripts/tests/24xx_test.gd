class_name Test24xx
extends IsleTest
## 24XX ruleset: direct checks of the core rules, then the adventure "Dead Air" (the AI fights for the party):
##     godot --headless --path . --quit-after 400000 -- --adventure 24xx_derelict --24xx-test
## Prints "[24xx] ..." lines, "[24xx] CHECK name PASS/FAIL", and "[24xx] RESULT ... done=true|false". Dice are real.

var passed := 0
var failed := 0


func say(t: String) -> void:
	log.append(t)
	print("[24xx] " + t)


func ok(name: String, cond: bool, detail := "") -> void:
	if cond:
		passed += 1
	else:
		failed += 1
	print("[24xx] CHECK %s %s %s" % [name, "PASS" if cond else "FAIL", detail])


func _sample(main_node, cid: String) -> Unit:
	var u := Unit.new()
	u.setup(cid, GameState.units_db.get(cid, {}))
	u.faction = "party"
	main_node.world.add_child(u)
	return u


func _full_rate(rs: Ruleset24xx, steps: int, n: int) -> float:
	var hits := 0
	for i in n:
		if rs.tier(int(rs.roll_pool(steps)["roll"])) == "full":
			hits += 1
	return float(hits) / n


func run(m) -> void:
	main = m
	Engine.time_scale = 6.0
	await _wait(1.0)
	await talk_through([])
	var rs: Ruleset24xx = Rules.ruleset
	say("start: ruleset %s pack %s room %s party %s hp %s" % [rs.id, rs.pack_id(), GameState.current_room, GameState.party_ids(),
		main.party.map(func(u): return "%d/%d" % [u.hp, u.max_hp])])
	_core_checks(rs)
	_unit_checks(rs)
	_creator_checks(rs)
	await _adventure(rs)
	var done: bool = GameState.get_flag("adventure_complete_24xx_derelict")
	say("RESULT checks=%d/%d briefed=%s crate=%s drones=%s locker=%s crawlers=%s power_on=%s warden_calmed=%s warden_killed=%s alarm=%d done=%s party alive %d" % [
		passed, passed + failed, GameState.get_flag("briefed"), GameState.get_flag("crate_open"), GameState.get_flag("drones_passed"),
		GameState.get_flag("locker_open"), GameState.get_flag("crawlers_passed"), GameState.get_flag("power_on"),
		GameState.get_flag("warden_calmed"), GameState.flags.get("killed_24xx_derelict_warden", 0), rs.track_value("alarm"),
		str(done).to_lower(), main.party.filter(func(u): return u.alive).size()])
	main.get_tree().quit()


func _core_checks(rs: Ruleset24xx) -> void:
	ok("no_bg3_help_action", not rs.help_action() and Ruleset.create({}, "dnd5e").help_action())
	ok("bands", rs.tier(2) == "fail" and rs.tier(3) == "mixed" and rs.tier(4) == "mixed" and rs.tier(5) == "full" and rs.tier(6) == "full")
	ok("pool_sizes", rs.roll_pool(0)["rolls"].size() == 1 and rs.roll_pool(1)["rolls"].size() == 2 and rs.roll_pool(-2)["rolls"].size() == 3
		and rs.roll_pool(9)["rolls"].size() == 3)
	var keep_ok := true
	for i in 100:
		var up := rs.roll_pool(2)
		var down := rs.roll_pool(-2)
		keep_ok = keep_ok and int(up["roll"]) == int(up["rolls"].max()) and int(down["roll"]) == int(down["rolls"].min())
	ok("keep_best_or_worst", keep_ok)
	var lo := _full_rate(rs, -2, 800)
	var mid := _full_rate(rs, 0, 800)
	var hi := _full_rate(rs, 2, 800)
	ok("steps_shift_odds", lo < mid and mid < hi, "full-success rate at -2/0/+2: %.2f %.2f %.2f" % [lo, mid, hi])
	ok("p_at_least", is_equal_approx(Ruleset24xx.p_at_least(0, 5), 2.0 / 6.0) and Ruleset24xx.p_at_least(2, 5) > 0.69 and Ruleset24xx.p_at_least(-2, 5) < 0.04)
	ok("dc_words", rs.dc_step(6) == 1 and rs.dc_step(10) == 0 and rs.dc_step(14) == -1 and rs.dc_step(18) == -2)
	ok("check_ids", rs.is_check_id("fix") and rs.is_check_id("sneak") and not rs.is_check_id("persuasion") and rs.has_partial_results())
	ok("pack_skill_renamed", rs.check_label("fix") == "Jury-rig")


func _unit_checks(rs: Ruleset24xx) -> void:
	var u := _sample(main, "24xx_derelict_tech")
	var base := rs.steps_for(u, "__none__")
	ok("career_skill_step", rs.steps_for(u, "know") > base and u.max_hp == 5, "know %d vs none %d, hp %d" % [rs.steps_for(u, "know"), base, u.max_hp])
	ok("gear_step", rs.steps_for(u, "fix") >= base + 2, "fix %d (skill + toolkit)" % rs.steps_for(u, "fix"))
	u.add_status("24xx_helped", 2)
	ok("help_steps_up", rs.steps_for(u, "__none__") == mini(base + 1, rs.max_steps()))
	u.statuses = []
	u.recalc_stats()
	u.hp = u.max_hp / 2
	ok("injury_steps_down", rs.steps_for(u, "__none__") == base - 1, "bloodied: %d" % rs.steps_for(u, "__none__"))
	u.hp = u.max_hp
	# edge: a failed roll is rerolled once, then it is gone; a long rest refills it
	u.rs["edge"] = 1
	var used := false
	for i in 200:
		u.rs["edge"] = 1
		var r := rs.roll_for(u, -2)
		if r["edge"]:
			used = int(u.rs["edge"]) == 0 and r["rolls"].size() == 6
			break
	ok("edge_rerolls", used)
	u.rs["edge"] = 0
	var none_spent := true
	for i in 100:
		none_spent = none_spent and not rs.roll_for(u, -2)["edge"]
	ok("no_edge_no_reroll", none_spent)
	u.long_rest()
	ok("long_rest_edge", rs.edge_of(u) == 1)
	# partial branch and risk
	u.rs["edge"] = 0
	var seen := {}
	var branch_ok := true
	for i in 300:
		var r := rs.check(u, "__none__", 10)
		seen[r["tier"]] = true
		branch_ok = branch_ok and (str(r["branch"]) == "partial") == (r["tier"] == "mixed") and r["success"] == (r["tier"] != "fail")
	ok("partial_branch", seen.size() == 3 and branch_ok, str(seen.keys()))
	var hurt := false
	for i in 300:
		u.hp = u.max_hp
		u.rs["edge"] = 0
		var r := rs.check_def(u, {"skill": "__none__", "risk": 2}, 10)
		if r["tier"] == "fail":
			hurt = u.hp == u.max_hp - 2 and r.has("note")
			break
	ok("risk_harm_on_failure", hurt)
	u.hp = u.max_hp
	# combat math
	var drone := Unit.new()
	drone.setup("24xx_derelict_drone", GameState.units_db["24xx_derelict_drone"])
	drone.faction = "enemy"
	main.world.add_child(drone)
	var crawler := Unit.new()
	crawler.setup("24xx_derelict_crawler", GameState.units_db["24xx_derelict_crawler"])
	crawler.faction = "enemy"
	main.world.add_child(crawler)
	var shoot: Dictionary = u.ability("24xx_shoot")
	var ar := rs.attack_roll(u, shoot, drone, false, false, rs.attack_bonus(u, shoot), rs.defense_against(u, drone))
	ok("party_attack_tiers", ar.has("tier") and ar.has("note") and ar["hit"] == (ar["tier"] != "fail"))
	ok("armor_makes_party_harder", rs.hit_chance(1, rs.defense_against(u, drone), false, false) > rs.hit_chance(1, rs.defense_against(u, crawler), false, false))
	var zap: Dictionary = drone.ability("24xx_derelict_zap")
	var scales := {}
	var avoid_ok := true
	u.rs["edge"] = 0
	for i in 200:
		var tr := rs.attack_roll(drone, zap, u, false, false, 0, rs.defense_against(drone, u))
		scales[tr["damage_scale"]] = true
		avoid_ok = avoid_ok and (tr["hit"] == (tr["tier"] != "full"))
	ok("threat_attack_defended", scales.has(0.5) and scales.has(1.0) and avoid_ok, str(scales.keys()))
	ok("half_harm", rs.final_damage(drone, zap, u, 5, "", {"damage_scale": 0.5}) == 3 and rs.final_damage(drone, zap, u, 1, "", {"damage_scale": 0.5}) == 1
		and rs.final_damage(drone, zap, u, 4, "", {}) == 4)
	var vest := _sample(main, "24xx_derelict_hauler")
	ok("armor_helps_defense", vest.ac == 1 and rs.hit_chance(0, rs.defense_against(drone, vest), false, false) < rs.hit_chance(0, rs.defense_against(drone, u), false, false) + 0.0001,
		"%.2f vs %.2f" % [rs.hit_chance(0, rs.defense_against(drone, vest), false, false), rs.hit_chance(0, rs.defense_against(drone, u), false, false)])
	# saved state
	u.rs["edge"] = 0
	var u2 := _sample(main, "24xx_derelict_tech")
	u2.from_save(u.to_save())
	ok("edge_saved", rs.edge_of(u2) == 0 and rs.edge_of(_sample(main, "24xx_derelict_tech")) == 1)
	# trackers and events
	var before := rs.track_value("alarm")
	rs.dialogue_event({"type": "ruleset", "clock": "alarm", "add": 1}, main.party)
	ok("tracker", rs.track_value("alarm") == before + 1)
	var lead: Unit = main.party[0]
	var hp0 := lead.hp
	rs.dialogue_event({"type": "ruleset", "harm": 1, "who": "leader"}, main.party)
	ok("harm_event", lead.hp == hp0 - 1)
	lead.heal(1)
	GameState.set_flag("x24_track_alarm", before)
	for x in [u, u2, drone, crawler, vest]:
		x.queue_free()


func _creator_checks(rs: Ruleset24xx) -> void:
	var good := true
	var detail := ""
	for cid in rs.creator_classes():
		var picks := rs.creator_picks(cid)
		var chosen := {}
		for pk in picks:
			chosen[pk["id"]] = pk["options"][pk["options"].size() - 1]["id"]
		var def := {"class": cid, "skills": [], "equipment": rs.creator_classes()[cid].get("equipment", {}).duplicate()}
		rs.creator_finish(def, chosen)
		var bg_skill := str(rs.backgrounds()[chosen["background"]]["skill"])
		var pass_: bool = picks.size() >= 2 and def["ruleset"] == "24xx" and def["pack"] == "derelict" and bg_skill in def["skills"] and def.has("start_items") and not def.has("ac")
		good = good and pass_
		if not pass_:
			detail += " " + cid
	ok("creator_hooks", good, detail)
	var pre_ok := true
	for cid in rs.creator_classes():
		for st in Unit.STATS:
			pre_ok = pre_ok and int(rs.creator_classes()[cid]["preset"][st]) == 10
	ok("creator_array_matches", pre_ok and rs.creator_scores()["array"] == [10, 10, 10, 10, 10, 10] and rs.default_class() != "")


func _adventure(rs: Ruleset24xx) -> void:
	for i in 5:
		if GameState.get_flag("briefed"):
			break
		await use_talk("Briefing", ["Read"])
	for i in 5:
		if GameState.get_flag("crate_open"):
			break
		await use_talk("Crate", ["Pry"])
		await rest_if_hurt()
	say("dock: briefed %s crate %s alarm %d" % [GameState.get_flag("briefed"), GameState.get_flag("crate_open"), rs.track_value("alarm")])
	await go("24xx_derelict_hold", "from_dock")
	# the drones are threats, not bystanders: walking up to them makes them confront the crew
	var lead: Unit = main.leader()
	lead.follow_path(main.nav_path(lead.global_position, Vector3(0, 0, -1.0)))
	for i in 40:
		await _wait(0.25)
		if Dialogue.active:
			break
	ok("drones_confront_on_sight", Dialogue.active)
	if Dialogue.active:
		await talk_through(["Attack"])
	else:
		await talk_unit("24xx_derelict_drone", ["Attack"])
	await fight("hold")
	for i in 5:
		if GameState.get_flag("locker_open"):
			break
		await use_talk("Locker", ["Jury"])
		await rest_if_hurt()
	say("hold: drones passed %s locker %s alarm %d" % [GameState.get_flag("drones_passed"), GameState.get_flag("locker_open"), rs.track_value("alarm")])
	await go("24xx_derelict_engine", "from_hold")
	await talk_unit("24xx_derelict_crawler", ["Attack"])
	await fight("engine")
	await rest()
	for i in 6:
		if GameState.get_flag("power_on"):
			break
		await use_talk("Generator", ["Restart"])
		await rest_if_hurt()
	say("engine: crawlers passed %s power %s alarm %d" % [GameState.get_flag("crawlers_passed"), GameState.get_flag("power_on"), rs.track_value("alarm")])
	await go("24xx_derelict_bridge", "from_engine")
	await talk_unit("24xx_derelict_warden", ["Talk"])
	await fight("bridge")
	await use_talk("Console", ["Send"])
	await _wait(1.0)


## A bad roll can leave the leader low (risk harm): stand-in for a short rest between attempts.
func rest_if_hurt() -> void:
	for u in main.party:
		if u.alive and u.hp * 2 < u.max_hp:
			u.heal(u.max_hp)
		elif not u.alive:
			u.revive(1)
