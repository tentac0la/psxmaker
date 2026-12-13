extends IsleTest
## Scripted playthrough of the occult-noir boilerplate (docs/FORMS_E2E_REPORT.md), built with the editor forms:
##     godot --headless --path . --quit-after 200000 -- --adventure occ_noir --player-class noir_occultist --occ-test bargain|fight
## (--player-class noir_occultist so the Detective companion joins; the fight is meant for two.)
## Prints "[occ] ..." lines and "[occ] RESULT ..." at the end. Dice are real (the Occult check may need retries).


func say(t: String) -> void:
	log.append(t)
	print("[occ] " + t)


func run(m) -> void:
	main = m
	Engine.time_scale = 6.0
	var branch := "fight" if "fight" in OS.get_cmdline_user_args() else "bargain"
	await _wait(1.0)
	await talk_through([])   # the entry speech (occ_intro cutscene marker on the start spawn)
	say("start: room %s, party %s, intro seen %s" % [GameState.current_room, GameState.party_ids(), GameState.get_flag("seen_occ_intro")])
	await talk_unit("noir_client", [])
	say("hired: quest_occ_case=%s" % GameState.get_flag("quest_occ_case"))
	await go("noir_occ_street", "from_office")
	for i in 8:
		if GameState.get_flag("occ_tip"):
			break
		await talk_unit("noir_informant", ["Occult"])
	await talk_unit("noir_cop", [])
	say("street: tip=%s quest_occ_case=%s" % [GameState.get_flag("occ_tip"), GameState.get_flag("quest_occ_case")])
	await go("noir_occ_den", "from_street")
	await talk_unit("noir_demon", ["bargain"] if branch == "bargain" else ["Refuse"])
	if branch == "fight":
		await fight("den")
	say("den: bargained=%s cleared=%s court=%s quest=%s" % [GameState.get_flag("occ_bargained"), GameState.get_flag("noir_occ_den_cleared"),
		GameState.get_flag("faction_hidden_court"), GameState.get_flag("quest_occ_case")])
	await use_talk("Object1", [])
	await _wait(2.0)
	say("RESULT %s: locket=%s quest_occ_case=%s ended=%s" % [branch, GameState.inventory.get("noir_cursed_locket", 0),
		GameState.get_flag("quest_occ_case"), GameState.get_flag("adventure_complete_occ_noir")])
	main.get_tree().quit()
