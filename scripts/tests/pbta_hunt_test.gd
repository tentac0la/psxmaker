class_name PbtaHuntTest
extends IsleTest
## Scripted playthrough of the PbtA hunters adventure (the AI fights for the party):
##     godot --headless --path . --quit-after 400000 -- --adventure pbta_hunters --hunt-test
## Clues (Parley, Discern Realities, Spout Lore; misses retry), the coffin, the crypt fight, the end.
## Prints "[hunt] ..." and "[hunt] RESULT ...". Dice are real.


func say(t: String) -> void:
	log.append(t)
	print("[hunt] " + t)


func run(m) -> void:
	main = m
	Engine.time_scale = 6.0
	await _wait(1.0)
	await talk_through([])
	say("start: ruleset %s system %s room %s party %s hp %s" % [Rules.ruleset.id, Rules.ruleset.system_id(), GameState.current_room,
		GameState.party_ids(), main.party.map(func(u): return "%d/%d" % [u.hp, u.max_hp])])
	for i in 5:
		if GameState.get_flag("clue_sheriff"):
			break
		await talk_unit("pbta_hunters_sheriff", ["Press"])
	for i in 5:
		if GameState.get_flag("clue_body"):
			break
		await use_talk("Body", ["Study"])
	say("town: clues %s" % GameState.flags.get("clues", 0))
	await go("pbta_hunt_graveyard", "from_town")
	await fight("graveyard")
	for i in 5:
		if GameState.get_flag("clue_tomb"):
			break
		await use_talk("Tomb", ["Study"])
	say("graveyard: clues %s xp %d" % [GameState.flags.get("clues", 0), GameState.party_xp])
	await go("pbta_hunt_chapel", "from_graveyard")
	await fight("chapel")
	await use_talk("Coffin", ["Sanctify"])
	say("chapel: weakness %s" % GameState.get_flag("vampire_weakness"))
	await rest()
	await go("pbta_hunt_crypt", "from_chapel")
	await fight("crypt")
	await use_talk("Ashes", ["over"])
	await _wait(1.0)
	say("RESULT clues=%s weakness=%s vampire_killed=%s done=%s complete=%s xp=%d party alive %d" % [GameState.flags.get("clues", 0),
		GameState.get_flag("vampire_weakness"), GameState.flags.get("killed_pbta_hunters_vampire_exposed", 0),
		GameState.get_flag("hunt_done"), GameState.get_flag("adventure_complete_pbta_hunters"), GameState.party_xp,
		main.party.filter(func(u): return u.alive).size()])
	main.get_tree().quit()
