class_name ShoesTest
extends IsleTest
## Do Anything ruleset:  godot --headless --path . --quit-after 400000 -- --adventure shoes_demo --shoes-test
## Forces an all-sixes roll on a check with "learn", checks the skill is learned, saved, reloaded and matched
## on later checks (5e ids map by alias), then plays the demo (dialogue, the stuck door, the threat, the end).
## Prints "[shoes] ..." lines, "[shoes] FAIL ..." on a broken step and "[shoes] RESULT ...".

var fails := 0


func say(t: String) -> void:
	log.append(t)
	print("[shoes] " + t)


func ok(label: String, cond: bool, detail := "") -> void:
	if not cond:
		fails += 1
	say("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])


func run(m) -> void:
	main = m
	Engine.time_scale = 6.0
	await _wait(1.0)
	var rs: RulesetCustom = Rules.ruleset
	ok("ruleset active", rs is RulesetCustom and rs.system_id() == "shoes" and rs.family() == "opposed_pool", rs.id)
	var u: Unit = main.leader()
	ok("starts with Do Anything 1", rs.skill_list(u).size() == 1 and rs.check_bonus(u, "persuasion") == 1, str(u.rs))
	rs.force_sixes = true
	var r: Dictionary = rs.check_def_sync(u, {"skill": "persuasion", "dc": 10, "learn": "Silver Tongue"}, 10)
	ok("all sixes learns", str(r.get("learned", "")) == "Silver Tongue" and rs.check_bonus(u, "persuasion") == 2, str(r.get("note", "")))
	ok("success unaffected by learning", r["success"] == (r["total"] > r["opp_total"]))
	# save and reload through the real save path
	GameState.save_game(main.party, "shoes_test")
	u.rs = {}
	await main.load_saved_game("shoes_test")
	u = main.leader()
	ok("saved and reloaded", rs.knows(u, "Silver Tongue") and rs.check_bonus(u, "persuasion") == 2, str(u.rs.get("skills")))
	var d := u.to_save()
	var u2 := Unit.new()
	u2.from_save(d)
	ok("Unit.to_save round trip", rs.knows(u2, "Silver Tongue"))
	u2.free()
	ok("matches by check id", rs.check_bonus(u, "persuasion") == 2)
	ok("matches by alias (deception -> social)", rs.check_bonus(u, "deception") == 2)
	ok("unrelated check falls back", rs.check_bonus(u, "stealth") == 1)
	var keys: Array = rs.keys_for("shoes_x", "Silver Tongue")
	ok("matches by learn name", rs.match_skill(u, keys)["name"] == "Silver Tongue")
	# XP: failures give XP, XP is spent on a skill automatically, never on success
	u.rs["xp"] = 5
	var spent := false
	for i in 40:
		var r2: Dictionary = rs.check_def_sync(u, {"skill": "deception", "dc": 25, "learn": "Haggling"}, 25)
		if r2.has("learned"):
			spent = true
			ok("XP spend learns, success unchanged", r2["total"] <= r2["opp_total"] or r2["success"], str(r2["note"]))
			break
	ok("a skill was earned by sixes or XP", spent or rs.knows(u, "Haggling"))
	ok("no learning in plain checks", not rs.check(u, "athletics", 0).has("learned"))
	var creator: Node = load("res://scenes/character_creator.tscn").instantiate()
	main.add_child(creator)
	await _wait(0.2)
	var def: Dictionary = creator.build_def()
	ok("creator: name, look, shoes class", str(def.get("ruleset")) == "custom" and def.has("appearance") and str(def["class"]) == "shoes_hero")
	creator.queue_free()
	say("party after creator: %d (%s)" % [GameState.party_ref.size(), main.party.size()])
	# the demo itself
	rs.force_sixes = true   # an athletics check that teaches Brawling (combat alias) so the party can win
	say("brawling: %s" % rs.check_def_sync(u, {"skill": "athletics", "dc": 5, "learn": "Brawling"}, 5).get("note", ""))
	ok("combat skill used in combat", rs.combat_dice(u) == 2, "combat dice %d" % rs.combat_dice(u))
	await talk_through([])
	for t in 3:
		await use_talk("Talk", [])
	say("dialogue: skills %s xp %d" % [rs.skill_list(u).map(func(s): return "%s %d" % [s["name"], s["level"]]), rs.xp_of(u)])
	ok("the brute doesn't start a fight", main.mode != main.Mode.COMBAT)
	await talk_unit("shoes_brute", ["Pick a fight"])
	await fight("brute")
	for t in 8:
		var door: Interactable = null
		for it in main.room._interactables.get_children().filter(func(c): return c is Interactable):
			if str(it.uid).ends_with("StuckDoor"):
				door = it
		if door == null or door.open or GameState.get_flag("shoes_door_open"):
			break
		force_next(rs, t == 0)
		main.interact(door)
		await _wait(0.3)
		await talk_through(["Pick the lock", "Force"])
		await _wait(0.5)
	ok("door pick taught Lockwork", rs.knows(u, "Lockwork"))
	await use_talk("Ending", [])
	await _wait(1.0)
	say("RESULT fails=%d skills=%s xp=%d done=%s party alive %d" % [fails,
		rs.skill_list(u).map(func(s): return "%s %d" % [s["name"], s["level"]]), rs.xp_of(u),
		GameState.get_flag("shoes_demo_done"), main.party.filter(func(x): return x.alive).size()])
	main.get_tree().quit()


func force_next(rs: RulesetCustom, yes: bool) -> void:
	rs.force_sixes = yes   # the first door attempt teaches Lockwork
