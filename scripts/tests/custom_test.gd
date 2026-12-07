class_name CustomTest
extends IsleTest
## The data-driven "custom" ruleset: direct checks of the system format (24XX as data, FU Classic dice),
## then the adventure "Dead Air" on 24xx (the AI fights for the party):
##     godot --headless --path . --quit-after 400000 -- --adventure 24xx_derelict --custom-test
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
	_steps_checks(rs)
	rs.use_system("")
	await _adventure(rs)
	var done: bool = GameState.get_flag("adventure_complete_24xx_derelict")
	say("RESULT checks=%d/%d briefed=%s crate=%s drones=%s locker=%s crawlers=%s power_on=%s warden_calmed=%s warden_killed=%s alarm=%d done=%s party alive %d" % [
		passed, passed + failed, GameState.get_flag("briefed"), GameState.get_flag("crate_open"), GameState.get_flag("drones_passed"),
		GameState.get_flag("locker_open"), GameState.get_flag("crawlers_passed"), GameState.get_flag("power_on"),
		GameState.get_flag("warden_calmed"), GameState.flags.get("killed_24xx_derelict_warden", 0), rs.track_value("alarm"),
		str(done).to_lower(), main.party.filter(func(u): return u.alive).size()])
	main.get_tree().quit()


## 24XX's pool: the best (or worst) of 1 + |steps| d6 reaching t (the published odds).
static func _p_at_least(steps: int, t: int) -> float:
	var n := 1 + absi(steps)
	if steps >= 0:
		return 1.0 - pow(float(t - 1) / 6.0, n)
	return pow(float(7 - t) / 6.0, n)


## The 24XX core as data: same bands, pools, ladder and odds as the published 24XX rules.
func _core_checks(rs: RulesetCustom) -> void:
	ok("system_selected", rs.system_id() == "24xx" and rs.family() == "pool_keep")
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
		same = same and is_equal_approx(rs.p_result(st, ["success"]), _p_at_least(st, 5)) \
			and is_equal_approx(rs.p_result(st, ["partial", "success"]), _p_at_least(st, 3))
	ok("odds_match_24xx", same and is_equal_approx(rs.p_result(0, ["success"]), 2.0 / 6.0))
	ok("dc_ladder", rs.dc_mod(6) == 1 and rs.dc_mod(10) == 0 and rs.dc_mod(14) == -1 and rs.dc_mod(18) == -2 and rs.dc_text(14) == "Hard")
	ok("check_ids", rs.is_check_id("fix") and rs.is_check_id("sneak") and not rs.is_check_id("no_such_check") and rs.has_partial_results())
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
		var r := rs.check_def_sync(u, {"skill": "__none__", "risk": 2}, 10)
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
	ok("hit_chance_matches_24xx", is_equal_approx(rs.hit_chance(1, rs.defense_against(u, crawler), false, false),
		_p_at_least(clampi(1 - int(crawler.ac), -2, 2), 3)))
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
		var pass_: bool = picks.size() >= 2 and def["ruleset"] == "custom" and def["system"] == "24xx" and bg_skill in def["skills"] and def.has("start_items")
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
	# the same characters through the format-3 steps (identity, career, background)
	var cc := CustomCreator.new(rs)
	ok("steps_24xx_required_name", not cc.can_begin() and cc.problems().any(func(m): return str(m).contains("name")), str(cc.problems()))
	cc.name = "Vex"
	var steps_ok := true
	for cid in rs.creator_classes():
		cc.set_class(cid)
		for bid in rs.backgrounds():
			cc.background = bid
			var def := cc.build_def()
			var bsk := str(rs.backgrounds()[bid]["skill"])
			steps_ok = steps_ok and cc.can_begin() and def["class"] == cid and bsk in def["skills"] and def.has("start_items") \
				and def["system"] == "24xx" and def["background"] == bid
	ok("steps_24xx_build", steps_ok)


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


## Format-3 creator steps driven headlessly: FU Classic's form, then a made-up system with every stats mode,
## skill ranks, picks, resources and a level-up grant spend.
func _steps_checks(rs: RulesetCustom) -> void:
	rs.use_system("fu_classic")
	var cc := CustomCreator.new(rs)
	var types: Array = cc.steps().map(func(s): return str(s["type"]))
	ok("fu_steps", types == ["name_look", "text", "class", "tags", "gear", "text", "resources"], str(types))
	ok("fu_required_blocks", not cc.can_begin() and cc.problems().size() >= 4, str(cc.problems()))
	cc.name = "Moss"
	cc.values["concept"]["concept"] = "Hedge witch"
	for t in ["body", "mind", "edge", "flaw"]:
		cc.values["descriptors"][t] = {"body": "Wiry", "mind": "Herb-wise", "edge": "Cat familiar", "flaw": "Superstitious"}[t]
	cc.values["gear"] = ["Gnarled Staff", "Pungent Satchel"]
	ok("fu_drive_required", not cc.can_begin() and cc.problems().size() == 1 and str(cc.problems()[0]).contains("Drive"), str(cc.problems()))
	cc.values["drive"] = {"drive": "Lift the curse", "relationship": "Owes the miller"}
	cc.values["descriptors"]["flaw"] = "x".repeat(30)
	ok("fu_max_length", not cc.can_begin())
	cc.values["descriptors"]["flaw"] = "Superstitious"
	cc.values["fu_points"]["fu"] = 2
	ok("fu_resource_budget", not cc.can_begin())
	cc.values["fu_points"]["fu"] = 1
	ok("fu_can_begin", cc.can_begin(), str(cc.problems()))
	var def := cc.build_def()
	var hero := Unit.new()
	hero.setup("fu_built", def)
	hero.faction = "party"
	main.world.add_child(hero)
	ok("fu_def", def["rs"]["tags"]["mind"] == "Herb-wise" and def["rs"]["gear"] == ["Gnarled Staff", "Pungent Satchel"]
		and def["rs"]["text"]["drive"] == "Lift the curse" and def["class"] == "fu_classic_hero")
	ok("fu_unit_rs", rs.has_tag(hero, "flaw") and str(hero.rs["tags"]["flaw"]) == "Superstitious" and rs.meter(hero, "fu") == 1
		and rs.unit_mod(hero, "body") == 1)
	var back := Unit.new()
	back.setup("fu_built", def)
	back.from_save(JSON.parse_string(JSON.stringify(hero.to_save())))
	ok("fu_save_round_trip", str(back.rs["tags"]["body"]) == "Wiry" and str(back.rs["text"]["concept"]) == "Hedge witch"
		and back.rs["gear"].size() == 2)
	var reload := CustomCreator.new(rs)
	reload.load_def(JSON.parse_string(JSON.stringify(def)))
	ok("fu_load_def", reload.name == "Moss" and reload.values["gear"] == ["Gnarled Staff", "Pungent Satchel"] and reload.can_begin())
	# the creator scene builds from the steps (no clicks)
	var prev: Ruleset = Rules.ruleset
	Rules.ruleset = rs
	var scene: Control = load("res://scenes/custom_creator.tscn").instantiate()
	main.add_child(scene)
	ok("fu_creator_scene", scene.get("model") != null and scene._step_boxes.size() == 7 and scene._begin.disabled)
	scene.queue_free()
	Rules.ruleset = prev
	hero.queue_free()
	back.free()
	_made_up_checks(rs)


func _made_up_checks(rs: RulesetCustom) -> void:
	var sysd := {"format": 3, "meta": {"name": "T", "version": "1", "author": "a", "licence": "l", "credit": "c", "source_url": "u"},
		"stats": [{"id": "might", "name": "Might", "min": 1, "max": 18, "default": 3}, {"id": "wits", "name": "Wits", "min": 1, "max": 18, "default": 3}],
		"skills": [{"id": "climb", "name": "Climb", "stat": "might"}, {"id": "lore", "name": "Lore", "stat": "wits"}, {"id": "talk", "name": "Talk"}],
		"resolution": {"family": "sum", "die": 6, "dice": 2, "modifiers": {"rank": "add", "stat": "none"}},
		"bands": [{"result": "success", "label": "Yes", "min": 7}, {"result": "fail", "label": "No", "max": 6}],
		"difficulty": {"mode": "target"}, "harm": {"hp_field": "hp"},
		"resources": [{"id": "hp", "role": "hp"}, {"id": "luck", "name": "Luck", "role": "meter", "min": 0, "max": 5, "start": 2}],
		"advancement": {"mode": "xp", "level_cap": 3, "xp": [10, 20], "per_level": {"stat_points": 1, "skill_ranks": 1, "picks": 1}, "pick_list": "tricks"},
		"lists": [{"id": "tricks", "name": "Tricks", "entries": [{"id": "dodge", "name": "Dodge", "skill": "talk"}, {"id": "kit", "name": "Kit", "items": {"healing_potion": 1}}]}],
		"classes": [{"id": "t_hero", "name": "Hero", "hp": 6}],
		"creator": {"steps": [
			{"id": "pb", "type": "stats", "title": "Buy", "mode": "point_buy", "points": 4, "min": 1, "max": 4,
				"cost": [{"value": 1, "cost": 0}, {"value": 2, "cost": 1}, {"value": 3, "cost": 2}, {"value": 4, "cost": 4}], "required": true},
			{"id": "sk", "type": "skills", "title": "Skills", "mode": "ranks", "budget": 2, "max_rank": 1, "required": true},
			{"id": "tr", "type": "picks", "title": "Tricks", "list": "tricks", "count": 1, "required": true},
			{"id": "lk", "type": "resources", "title": "Luck", "resources": ["luck"]}]}}
	var probs: Array = []
	rs.validate_data("t_sys", sysd, probs, GameState.abilities_db, GameState.items_db, GameState.statuses_db, {"t_hero": {}})
	ok("steps_validate_clean", probs.is_empty(), str(probs))
	rs.use_system("t_sys")
	var cc := CustomCreator.new(rs)
	ok("pb_start", cc.values["pb"] == {"might": 1, "wits": 1} and not cc.can_begin())
	ok("pb_buy", cc.buy("pb", "might", 1) and cc.buy("pb", "might", 1) and cc.buy("pb", "wits", 1) and cc.points_spent(cc.step("pb"), cc.values["pb"]) == 3)
	ok("pb_budget_enforced", not cc.buy("pb", "might", 1) and cc.values["pb"]["might"] == 3)
	cc.values["pb"] = {"might": 4, "wits": 4}
	ok("pb_over_budget_flagged", cc.problems().any(func(m): return str(m).contains("over budget")))
	cc.values["pb"] = {"might": 3, "wits": 2}
	cc.values["sk"] = {"climb": 2}
	ok("ranks_max_flagged", cc.problems().any(func(m): return str(m).contains("at most 1")))
	cc.values["sk"] = {"climb": 1, "lore": 1}
	cc.values["tr"] = ["dodge"]
	ok("made_up_can_begin", cc.can_begin(), str(cc.problems()))
	var def := cc.build_def()
	ok("made_up_def", def["rs"]["stats"] == {"might": 3, "wits": 2} and def["rs"]["skill_ranks"] == {"climb": 1, "lore": 1}
		and "talk" in def["rs"]["skills"] and int(def["rs"]["luck"]) == 2, str(def["rs"]))
	# roll mode: same seed, same stats; rerolls run out
	var rsys: Dictionary = sysd.duplicate(true)
	rsys["creator"]["steps"][0] = {"id": "pb", "type": "stats", "title": "Roll", "mode": "roll", "dice": "3d6", "rerolls": 1, "required": true}
	rs.set_system_data("t_sys", rsys)
	var r1 := CustomCreator.new(rs)
	var r2 := CustomCreator.new(rs)
	ok("roll_needs_rolling", r1.problems().any(func(m): return str(m).contains("roll")))
	r1.roll("pb", 1234)
	r2.roll("pb", 1234)
	var v1: Dictionary = r1.values["pb"]
	ok("roll_deterministic", v1 == r2.values["pb"] and int(v1["might"]) >= 3 and int(v1["might"]) <= 18, str(v1))
	ok("roll_reroll_limit", r1.roll("pb", 99) and not r1.roll("pb", 98))
	# array mode keeps a permutation
	rsys["creator"]["steps"][0] = {"id": "pb", "type": "stats", "title": "Array", "mode": "array", "array": [4, 2], "required": true}
	rs.set_system_data("t_sys", rsys)
	var ar := CustomCreator.new(rs)
	ar.cycle_array("pb", "wits", 1)
	ok("array_swap", ar.values["pb"] == {"might": 2, "wits": 4} and ar.can_begin() == false)
	# a unit made from the def: stats/ranks/skills from Unit.rs, then a level up and grant spends
	rs.set_system_data("t_sys", sysd)
	var u := Unit.new()
	u.setup("t_hero", def)
	u.faction = "party"
	main.world.add_child(u)
	ok("unit_stats_from_rs", rs.stat_value(u, "might") == 3 and "talk" in u.proficient_skills and rs.unit_mod(u, "climb") == 1)
	ok("no_level_yet", not rs.can_level_up(u))
	var xp0: int = GameState.party_xp
	GameState.party_xp = 10
	ok("can_level", rs.can_level_up(u) and rs.advance(u) and u.level == 2 and rs.unspent(u) == {"stat_points": 1, "skill_ranks": 1, "picks": 1})
	ok("spend_stat", rs.spend_grant(u, "stat_points", "wits") and rs.stat_value(u, "wits") == 3 and not rs.spend_grant(u, "stat_points", "wits"))
	ok("spend_rank", rs.spend_grant(u, "skill_ranks", "talk") and rs.unit_mod(u, "talk") == 1)
	var pots := int(GameState.inventory.get("healing_potion", 0))
	ok("spend_pick", not rs.spend_grant(u, "picks", "dodge") and rs.spend_grant(u, "picks", "kit") and int(GameState.inventory.get("healing_potion", 0)) == pots + 1)
	ok("grants_spent", not rs.has_unspent(u) and not rs.can_level_up(u))
	GameState.party_xp = xp0
	var u2 := Unit.new()
	u2.setup("t_hero", def)
	u2.from_save(JSON.parse_string(JSON.stringify(u.to_save())))
	ok("level_up_saved", rs.stat_value(u2, "wits") == 3 and "kit" in u2.rs["picks"])
	u.queue_free()
	u2.free()
	rs.use_system("")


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
