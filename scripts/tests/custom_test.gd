class_name CustomTest
extends IsleTest
## The data-driven "custom" ruleset: direct checks of the system format (24XX as data, FU Classic dice),
## then the adventure "Dead Air" on 24xx_data (the AI fights for the party):
##     godot --headless --path . --quit-after 400000 -- --adventure 24xx_derelict_data --custom-test
## Prints "[custom] CHECK name PASS/FAIL" lines and "[custom] RESULT ... done=true|false". Dice are real.

var passed := 0
var failed := 0


func say(t: String) -> void:
	log.append(t)
	print("[custom] " + t)


func ok(name: String, cond: bool, detail := "") -> void:
	if cond:
		passed += 1
	else:
		failed += 1
	print("[custom] CHECK %s %s %s" % [name, "PASS" if cond else "FAIL", detail])


func _sample(main_node, cid: String) -> Unit:
	var u := Unit.new()
	u.setup(cid, GameState.units_db.get(cid, {}))
	u.faction = "party"
	main_node.world.add_child(u)
	return u


func _rate(rs: RulesetCustom, mod: int, res: String, n: int) -> float:
	var hits := 0
	for i in n:
		if rs.result_of(int(rs.roll_model(mod)["value"])) == res:
			hits += 1
	return float(hits) / n


func run(m) -> void:
	main = m
	Engine.time_scale = 6.0
	await _wait(1.0)
	await talk_through([])
	var rs: RulesetCustom = Rules.ruleset
	say("start: ruleset %s system %s room %s party %s hp %s" % [rs.id, rs.system_id(), GameState.current_room, GameState.party_ids(),
		main.party.map(func(u): return "%d/%d" % [u.hp, u.max_hp])])
	var probs: Array = []
	rs.validate(probs)
	ok("systems_validate", probs.is_empty(), str(probs))
	_core_checks(rs)
	_unit_checks(rs)
	_creator_checks(rs)
	_fu_checks(rs)
	rs.use_system("")
	await _adventure(rs)
	var done: bool = GameState.get_flag("adventure_complete_24xx_derelict_data")
	say("RESULT checks=%d/%d briefed=%s crate=%s drones=%s locker=%s crawlers=%s power_on=%s warden_calmed=%s warden_killed=%s alarm=%d done=%s party alive %d" % [
		passed, passed + failed, GameState.get_flag("briefed"), GameState.get_flag("crate_open"), GameState.get_flag("drones_passed"),
		GameState.get_flag("locker_open"), GameState.get_flag("crawlers_passed"), GameState.get_flag("power_on"),
		GameState.get_flag("warden_calmed"), GameState.flags.get("killed_24xx_derelict_warden", 0), rs.track_value("alarm"),
		str(done).to_lower(), main.party.filter(func(u): return u.alive).size()])
	main.get_tree().quit()


## The 24XX core as data: same bands, pools, ladder and odds as Ruleset24xx.
func _core_checks(rs: RulesetCustom) -> void:
	ok("system_selected", rs.system_id() == "24xx_data" and rs.family() == "pool_keep")
	ok("bands", rs.result_of(2) == "fail" and rs.result_of(3) == "partial" and rs.result_of(4) == "partial" and rs.result_of(5) == "success" and rs.result_of(6) == "success")
	ok("pool_sizes", rs.roll_model(0)["rolls"].size() == 1 and rs.roll_model(1)["rolls"].size() == 2 and rs.roll_model(-2)["rolls"].size() == 3
		and rs.roll_model(9)["rolls"].size() == 3)
	var keep_ok := true
	for i in 100:
		var up := rs.roll_model(2)
		var down := rs.roll_model(-2)
		keep_ok = keep_ok and int(up["value"]) == int(up["rolls"].max()) and int(down["value"]) == int(down["rolls"].min())
	ok("keep_best_or_worst", keep_ok)
	var lo := _rate(rs, -2, "success", 800)
	var mid := _rate(rs, 0, "success", 800)
	var hi := _rate(rs, 2, "success", 800)
	ok("steps_shift_odds", lo < mid and mid < hi, "full-success rate at -2/0/+2: %.2f %.2f %.2f" % [lo, mid, hi])
	var same := true
	for st in range(-2, 3):
		same = same and is_equal_approx(rs.p_result(st, ["success"]), Ruleset24xx.p_at_least(st, 5)) \
			and is_equal_approx(rs.p_result(st, ["partial", "success"]), Ruleset24xx.p_at_least(st, 3))
	ok("odds_match_24xx", same and is_equal_approx(rs.p_result(0, ["success"]), 2.0 / 6.0))
	ok("dc_ladder", rs.dc_mod(6) == 1 and rs.dc_mod(10) == 0 and rs.dc_mod(14) == -1 and rs.dc_mod(18) == -2 and rs.dc_text(14) == "Hard")
	ok("check_ids", rs.is_check_id("fix") and rs.is_check_id("sneak") and not rs.is_check_id("persuasion") and rs.has_partial_results())
	ok("skill_renamed", rs.check_label("fix") == "Jury-rig")


func _unit_checks(rs: RulesetCustom) -> void:
	var u := _sample(main, "24xx_derelict_tech")
	var base := rs.unit_mod(u, "__none__")
	ok("trained_step", rs.unit_mod(u, "know") > base and u.max_hp == 5, "know %d vs none %d, hp %d" % [rs.unit_mod(u, "know"), base, u.max_hp])
	ok("gear_step", rs.unit_mod(u, "fix") >= base + 2, "fix %d (skill + toolkit)" % rs.unit_mod(u, "fix"))
	u.add_status("24xx_helped", 2)
	ok("status_steps_up", rs.unit_mod(u, "__none__") == mini(base + 1, rs.max_steps()))
	u.statuses = []
	u.recalc_stats()
	u.hp = u.max_hp / 2
	ok("wounded_steps_down", rs.unit_mod(u, "__none__") == base - 1, "bloodied: %d" % rs.unit_mod(u, "__none__"))
	u.hp = u.max_hp
	var used := false
	for i in 200:
		u.rs["edge"] = 1
		var r := rs.roll_for(u, -2)
		if r["spent"] != "":
			used = int(u.rs["edge"]) == 0 and r["rolls"].size() == 6
			break
	ok("meter_rerolls", used)
	u.rs["edge"] = 0
	var none_spent := true
	for i in 100:
		none_spent = none_spent and rs.roll_for(u, -2)["spent"] == ""
	ok("empty_meter_no_reroll", none_spent)
	u.long_rest()
	ok("long_rest_refresh", rs.meter(u, "edge") == 1)
	u.rs["edge"] = 0
	var seen := {}
	var branch_ok := true
	for i in 300:
		var r := rs.check(u, "__none__", 10)
		seen[r["tier"]] = true
		branch_ok = branch_ok and (str(r["branch"]) == "partial") == (r["tier"] == "partial") and r["success"] == (r["tier"] != "fail")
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
	var r24 := Ruleset24xx.new()
	ok("hit_chance_matches_24xx", is_equal_approx(rs.hit_chance(1, rs.defense_against(u, crawler), false, false), r24.hit_chance(1, 21, false, false)))
	var zap: Dictionary = drone.ability("24xx_derelict_zap")
	var scales := {}
	var avoid_ok := true
	u.rs["edge"] = 0
	for i in 200:
		var tr := rs.attack_roll(drone, zap, u, false, false, 0, rs.defense_against(drone, u))
		scales[tr["damage_scale"]] = true
		avoid_ok = avoid_ok and (tr["hit"] == (tr["tier"] != "success"))
	ok("threat_attack_defended", scales.has(0.5) and scales.has(1.0) and avoid_ok, str(scales.keys()))
	ok("half_harm", rs.final_damage(drone, zap, u, 5, "", {"damage_scale": 0.5}) == 3 and rs.final_damage(drone, zap, u, 1, "", {"damage_scale": 0.5}) == 1
		and rs.final_damage(drone, zap, u, 4, "", {}) == 4)
	var vest := _sample(main, "24xx_derelict_hauler")
	ok("armor_helps_defense", vest.ac == 1 and rs.hit_chance(0, rs.defense_against(drone, vest), false, false) < rs.hit_chance(0, rs.defense_against(drone, u), false, false) + 0.0001)
	u.rs["edge"] = 0
	var u2 := _sample(main, "24xx_derelict_tech")
	u2.from_save(u.to_save())
	ok("meter_saved", rs.meter(u2, "edge") == 0 and rs.meter(_sample(main, "24xx_derelict_tech"), "edge") == 1)
	var before := rs.track_value("alarm")
	rs.dialogue_event({"type": "ruleset", "clock": "alarm", "add": 1}, main.party)
	ok("tracker", rs.track_value("alarm") == before + 1 and GameState.flags.has("x24_track_alarm"))
	var lead: Unit = main.party[0]
	var hp0 := lead.hp
	rs.dialogue_event({"type": "ruleset", "harm": 1, "who": "leader"}, main.party)
	ok("harm_event", lead.hp == hp0 - 1)
	lead.heal(1)
	var e0 := rs.meter(lead, "edge")
	rs.dialogue_event({"type": "ruleset", "edge": 1}, main.party)
	ok("meter_event", rs.meter(lead, "edge") == mini(e0 + 1, 3))
	lead.rs["edge"] = e0
	GameState.set_flag("x24_track_alarm", before)
	for x in [u, u2, drone, crawler, vest]:
		x.queue_free()


func _creator_checks(rs: RulesetCustom) -> void:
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
		var pass_: bool = picks.size() >= 2 and def["ruleset"] == "custom" and def["system"] == "24xx_data" and bg_skill in def["skills"] and def.has("start_items")
		var built := Unit.new()
		built.setup("built_" + cid, def)
		main.world.add_child(built)
		pass_ = pass_ and built.max_hp == int(rs.creator_classes()[cid]["base_hp"]) and rs.unit_mod(built, bg_skill) >= 1
		built.queue_free()
		good = good and pass_
		if not pass_:
			detail += " " + cid
	ok("creator_builds_characters", good, detail)
	ok("creator_scores", rs.creator_scores()["array"] == [10, 10, 10, 10, 10, 10] and rs.default_class() != "" and rs.creator_picks_title() == "Career")


## FU Classic, a system written only as data: even/odd six-band table, bonus/penalty dice cancel, descriptors.
func _fu_checks(rs: RulesetCustom) -> void:
	rs.use_system("fu_classic")
	ok("fu_selected", rs.system_id() == "fu_classic" and str(rs.sys()["meta"]["credit"]).contains("Nathan Russell"))
	var labels: Array = []
	for v in range(1, 7):
		labels.append(rs.band_for(v)["label"])
	ok("fu_six_bands", labels == ["No, and...", "Yes, but...", "No...", "Yes...", "No, but...", "Yes, and..."], str(labels))
	ok("fu_even_succeeds", rs.result_of(2) == "partial" and rs.result_of(4) == "success" and rs.result_of(6) == "critical"
		and rs.result_of(1) == "fumble" and rs.result_of(3) == "fail" and rs.result_of(5) == "fail")
	ok("fu_odds", is_equal_approx(rs.p_result(0, ["partial", "success", "critical"]), 0.5) and is_equal_approx(rs.p_result(0, ["critical"]), 1.0 / 6.0)
		and is_equal_approx(rs.p_result(1, ["critical"]), 11.0 / 36.0))
	var hero := _sample(main, "fu_classic_hero")
	ok("fu_descriptor_bonus_die", rs.unit_mod(hero, "body") == 1 and rs.unit_mod(hero, "mind") == 1 and hero.max_hp == 3)
	ok("fu_bonus_penalty_cancel", rs.unit_mod(hero, "body", ["flaw"]) == 0 and rs.roll_model(rs.unit_mod(hero, "body", ["flaw"]))["rolls"].size() == 1)
	var pen := rs.roll_model(-1)
	ok("fu_penalty_keeps_lowest", pen["rolls"].size() == 2 and int(pen["value"]) == int(pen["rolls"].min()))
	var spent := false
	for i in 200:
		hero.rs["fu"] = 1
		var r := rs.roll_for(hero, 0)
		if r["spent"] != "":
			spent = rs.meter(hero, "fu") == 0 and r["rolls"].size() == 2 and r["spent"] == "FU points"
			break
	ok("fu_point_reroll", spent)
	var crit := false
	for i in 300:
		var c := rs.check(hero, "mind", 10)
		if c["tier"] == "critical":
			crit = c["branch"] == "critical" and c["success"] and c["label"] == "Yes, and..."
			break
	ok("fu_critical_branch", crit)
	ok("fu_check_ids", rs.check_ids() == PackedStringArray(["body", "edge", "flaw", "mind"]) and rs.is_check_id("body"))
	hero.queue_free()


func _adventure(rs: RulesetCustom) -> void:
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


func rest_if_hurt() -> void:
	for u in main.party:
		if u.alive and u.hp * 2 < u.max_hp:
			u.heal(u.max_hp)
		elif not u.alive:
			u.revive(1)
