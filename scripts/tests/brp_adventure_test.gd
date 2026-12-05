class_name BrpAdventureTest
extends IsleTest
## End-to-end run of the BRP horror adventure (AI plays the party):
##     godot --headless --path . --quit-after 400000 -- --adventure brp_horror --brp-test
## Makes a character with the BRP creator, then churchyard -> crypt -> sanctum.
## Prints "[brp-adv] ..." lines and ends with "[brp-adv] RESULT ...". Dice are real, so outcomes vary.


func say(t: String) -> void:
	log.append(t)
	print("[brp-adv] " + t)


func run(m) -> void:
	main = m
	Engine.time_scale = 6.0
	await _wait(1.0)
	var rs := Rules.ruleset as RulesetBrp
	say("ruleset %s, adventure %s" % [Rules.ruleset.id, GameState.adventure])
	# character creation: roll, pick a profession, spend every point
	var cr = load("res://scripts/rulesets/brp/creator.gd").new()
	main.add_child(cr)
	cr.reroll()
	var def: Dictionary = cr.auto_build("hunter")
	var left: Dictionary = cr.pools()
	say("creator: %s stats %s, points left %s, skills %s" % [def.get("profession"), def.get("stats"), left, def.get("skills")])
	cr.queue_free()
	GameState.set_player(def)
	Portraits.clear_cache()
	say("player portrait: %s" % ("PASS" if Portraits.resolve("player")["texture"] != null and Portraits.resolve("player", "", true)["texture"] != null else "FAIL"))
	main._create_party()
	await main.load_room(GameState.current_room, GameState.start_spawn)
	await _wait(0.5)
	say("party %s, HP %s, SAN %s" % [GameState.party_ids(), main.party.map(func(u): return u.max_hp),
		main.party.map(func(u): return u.rs.get("san", 0))])
	await use_talk("Notice", [])
	await fight("wolves")
	await use_talk("Grave", ["Search"])
	say("grave: key=%s SAN %s" % [GameState.get_flag("found_key"), main.party.map(func(u): return u.rs.get("san", 0))])
	await go("brp_crypt", "from_churchyard")
	await use_talk("Bones", [])
	await fight("the dead")
	await use_talk("Supplies", [])
	var tonic := ItemRules.use_consumable("brp_tonic", main.party[0])
	say("supplies: holy water %d, tonic: %s" % [GameState.count("brp_holy_water"), tonic])
	await rest()
	await go("brp_sanctum", "from_crypt")
	await use_talk("Altar", ["Knowledge", "Hold firm"])
	await talk_through([])
	var gains: Array = main.party.map(func(u): return u.rs.get("gains", {}))
	say("RESULT cleansed=%s fled=%s done=%s party alive %d SAN %s skill gains %s" % [GameState.get_flag("chapel_cleansed"),
		GameState.get_flag("chapel_fled"), GameState.get_flag("brp_horror_done"), main.party.filter(func(u): return u.alive).size(),
		main.party.map(func(u): return u.rs.get("san", 0)), gains])
	main.get_tree().quit()
