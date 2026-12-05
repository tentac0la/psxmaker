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
	var rs: RulesetIronsworn = Rules.ruleset
	var made := {"class": "ironsworn_wayfarer", "stats": {"str": 2, "dex": 3, "con": 0, "int": 1, "wis": 1, "cha": 2}, "ac": 10}
	rs.creator_finish(made, {"asset1": "wayfinder", "asset2": "archer", "asset3": "hawk"})   # the creator hooks
	say("creator: stats %s assets %s abilities %s hp %s" % [made["stats"], made["assets"], made["abilities"], made["hp"]])
	say("start: ruleset %s room %s party %s hp %s" % [Rules.ruleset.id, GameState.current_room, GameState.party_ids(), main.party.map(func(u): return "%d/%d" % [u.hp, u.max_hp])])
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
