class_name BrpTest
extends RefCounted
## Basic Roleplaying smoke test (AI plays the party):
##     godot --headless --path . --quit-after 90000 -- --smoke --ruleset custom --system brp
## Rule checks ("[brp] <name>: PASS/FAIL ..."), then the test encounter from
## data/systems/brp/encounters.json, then "[brp] DONE".

var main
var fails := 0


func ok(name: String, good: bool, detail := "") -> void:
	if not good:
		fails += 1
	print("[brp] %s: %s %s" % [name, "PASS" if good else "FAIL", detail])


func _wait(sec: float) -> void:
	await main.get_tree().create_timer(sec, true, false, true).timeout


func run(m) -> void:
	main = m
	Engine.time_scale = 6.0
	await _wait(0.5)
	var cr := Rules.ruleset as RulesetCustom
	var rs: CustomPercentile = cr._pc if cr else null
	ok("ruleset", rs != null, Rules.ruleset.display_name())
	if rs == null:
		main.get_tree().quit()
		return
	var ids: Array = main.party.map(func(u): return u.unit_id)
	ok("party", ids == rs.start_party().slice(0, ids.size()) and ids.size() == 4, str(ids))
	var by := {}
	for u in main.party:
		by[u.unit_id] = u
	var sol: Unit = by["brp_soldier"]
	var thief: Unit = by["brp_thief"]
	var priest: Unit = by["brp_priest"]
	# characteristics -> HP, damage bonus, sanity
	ok("characteristics", sol.scores.size() >= 7 and int(sol.scores["siz"]) == 14 and int(sol.scores["app"]) == 10, str(sol.scores))
	ok("hit points", sol.max_hp == 14 and thief.max_hp == 11, "soldier %d (CON 14 + SIZ 14)/2, thief %d" % [sol.max_hp, thief.max_hp])
	ok("damage bonus", rs.damage_bonus(sol) == "1d4" and rs.damage_bonus(thief) == "", "soldier %s, thief '%s'" % [rs.damage_bonus(sol), rs.damage_bonus(thief)])
	ok("armour", sol.ac == 4 and Rules.ruleset.defense(sol) == 0, "soldier armour %d" % sol.ac)
	# success levels at 50%: crit <= 3, special <= 10, fumble 98+
	var lv := [rs.success_level(1, 50), rs.success_level(3, 50), rs.success_level(10, 50), rs.success_level(50, 50),
		rs.success_level(51, 50), rs.success_level(97, 50), rs.success_level(98, 50), rs.success_level(100, 50),
		rs.success_level(5, 0), rs.success_level(96, 120)]
	ok("success levels", lv == [4, 4, 3, 2, 1, 1, 0, 0, 2, 1], str(lv.map(func(x): return CustomPercentile.LEVEL_NAMES[x])))
	ok("difficulty", rs.apply_difficulty(40, 8) == 80 and rs.apply_difficulty(40, 12) == 40 and rs.apply_difficulty(40, 16) == 20,
		"easy/normal/difficult of 40%")
	# dialogue checks map onto skills
	var r: Dictionary = Rules.check(priest, "persuasion", 12)
	ok("dialogue skill map", int(r["bonus"]) == 60 and int(r["roll"]) >= 1 and int(r["roll"]) <= 100 and Rules.ruleset.is_check_id("insight") \
		and Rules.pretty("persuasion") == "Persuade", "persuasion -> Persuade %d%%, rolled %d %s" % [r["bonus"], r["roll"], r["result"]])
	ok("characteristic roll", Rules.ruleset.check_bonus(sol, "str") == 75 and Rules.ruleset.check_bonus(sol, "wis") == 50, "STR x5, wis -> POW x5")
	ok("resistance", rs.resistance_chance(10, 10) == 50 and rs.resistance_chance(14, 10) == 70 and rs.resistance_chance(1, 30) == 5, "50 + 5 x diff")
	# damage: armour subtracts, critical ignores it, special adds the dice again
	var wolf_like := {"name": "x", "damage": "1d8", "skill": "bite", "db": false, "range": 1.7}
	var d_ok := rs.final_damage(thief, wolf_like, sol, 6, "1d8", {"level": CustomPercentile.SUCCESS}) == 2
	var d_crit := rs.final_damage(thief, wolf_like, sol, 6, "1d8", {"level": CustomPercentile.CRITICAL})
	var d_spec := rs.final_damage(thief, wolf_like, sol, 6, "1d8", {"level": CustomPercentile.SPECIAL})
	ok("damage", d_ok and d_crit >= 9 and d_crit <= 16 and d_spec >= 3 and d_spec <= 10, "6 - 4 armour = 2, crit %d (8 + 1d8), special %d" % [d_crit, d_spec])
	# parry / dodge: an attack the defender always beats
	var miss_any := false
	for i in 40:
		sol.turn_flags = {}
		var ar: Dictionary = rs.attack_roll(thief, {"skill": "brawl", "range": 1.7}, sol, false, false, 25, 0)
		if str(ar["note"]).contains("parried") or str(ar["note"]).contains("dodged"):
			miss_any = true
			break
	ok("parry/dodge", miss_any, "soldier parries with Melee Weapon 60%")
	# experience: a ticked skill improves at a long rest (rolls above the skill)
	var before := rs.skill_pct(thief, "stealth")
	var tries := 0
	while rs.skill_pct(thief, "stealth") == before and tries < 40:
		tries += 1
		thief.rs["checks"] = {"stealth": true}
		thief.long_rest()
	ok("skill improvement", rs.skill_pct(thief, "stealth") > before and thief.rs.get("checks", {}).is_empty(),
		"stealth %d%% -> %d%% after %d rest(s)" % [before, rs.skill_pct(thief, "stealth"), tries])
	# sanity
	var san0 := int(priest.rs.get("san", 0))
	var sc: Dictionary = rs.sanity_check(priest, "1", "1d6")
	ok("sanity", san0 == 80 and int(priest.rs["san"]) < san0, "SAN %d -> %d (rolled %d, lost %d)" % [san0, priest.rs["san"], sc["roll"], sc["loss"]])
	# save state round trip
	var saved: Dictionary = thief.to_save()
	var copy := Unit.new()
	copy.setup("brp_thief", GameState.units_db["brp_thief"])
	copy.from_save(JSON.parse_string(JSON.stringify(saved)))
	copy.recalc_stats()
	ok("save state", rs.skill_pct(copy, "stealth") == rs.skill_pct(thief, "stealth"), "stealth %d%% after reload" % rs.skill_pct(copy, "stealth"))
	copy.free()
	ok("validator", DataValidator.validate().is_empty(), "")
	# the test encounter
	await encounter("brp_test")
	print("[brp] %d failure(s)" % fails)
	print("[brp] DONE")
	main.get_tree().quit()


func encounter(eid: String) -> void:
	var e: Dictionary = GameData.table("systems/brp/encounters").get(eid, {})
	await main.load_room(str(e.get("room", "room_a")), str(e.get("spawn", "start")))
	await _wait(0.3)
	for u in main.room._units.get_children():
		u.queue_free()   # the room's own (5e) cast leaves the stage
	await main.get_tree().process_frame
	var origin: Vector3 = main.room.spawns.get(str(e.get("spawn", "start")), Vector3.ZERO)
	var n := 0
	for en in e.get("enemies", []):
		var uid := str(en["unit"])
		var u := Unit.new()
		u.setup(uid, GameState.units_db[uid])
		u.uid = "%s_%s_%d" % [eid, uid, n]
		u.faction = "enemy"
		u.ai_role = str(GameState.units_db[uid].get("role", "aggressive"))
		main.room._units.add_child(u)
		var at: Array = en.get("at", [0, 0])
		u.global_position = main._snap_to_nav(origin + Vector3(float(at[0]), 0, float(at[1])))
		u.snap_to_ground()
		u.died.connect(main._on_unit_died)
		u.update_label()
		n += 1
	main.start_combat()
	var t := 0.0
	while main.combat.active and t < 900.0:
		await _wait(0.5)
		t += 0.5
	var foes: int = main.room.get_units().filter(func(u): return u.alive and u.faction == "enemy").size()
	var alive: int = main.party.filter(func(u): return u.alive).size()
	ok("encounter", not main.combat.active and (foes == 0 or alive == 0), "%s: %d creatures, enemies left %d, party alive %d, %s" % [eid, n, foes, alive,
		main.party.map(func(u): return "%s %d/%d" % [u.display_name, u.hp, u.max_hp])])
