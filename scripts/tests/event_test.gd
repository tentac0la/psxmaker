extends RefCounted
## Events (scripts/event_runner.gd): runs an in-memory event with text, a choice, if/else, flags, items and gold,
## clicking through the dialogue box, then checks the results and "once".
##     godot --headless --path . --quit-after 20000 -- --event-test
## Prints "[event] CHECK name PASS/FAIL" lines and "[event] RESULT checks=n/m".

var main
var passed := 0
var total := 0


func ok(name: String, cond: bool) -> void:
	total += 1
	passed += 1 if cond else 0
	print("[event] CHECK %s %s" % [name, "PASS" if cond else "FAIL"])


func run(m) -> void:
	main = m
	var item: String = GameState.items_db.keys().filter(func(k): return not str(k).begins_with("_"))[0]
	var gold0: int = GameState.gold
	var have0: int = GameState.count(item)
	var ev := {"trigger": "interact", "once": true, "commands": [
		{"cmd": "text", "text": "[test]"},
		{"cmd": "set_flag", "flag": "evtest_a", "value": true},
		{"cmd": "add_flag", "flag": "evtest_n", "amount": 2},
		{"cmd": "choice", "text": "[test]", "options": [
			{"text": "one", "commands": [{"cmd": "set_flag", "flag": "evtest_one"}]},
			{"text": "two", "commands": [{"cmd": "set_flag", "flag": "evtest_two"}, {"cmd": "give_gold", "amount": 7}]}]},
		{"cmd": "if", "cond": "evtest_a and evtest_two", "then": [{"cmd": "give_item", "item": item, "count": 2}],
			"else": [{"cmd": "set_flag", "flag": "evtest_else"}]},
		{"cmd": "wait", "seconds": 0.1},
		{"cmd": "fade_out", "time": 0.05}, {"cmd": "fade_in", "time": 0.05},
	]}
	_clicker([0, 1])
	await main.events.run_data(ev, "evtest")
	ok("flags", GameState.get_flag("evtest_a") == true and int(GameState.get_flag("evtest_n", 0)) == 2)
	ok("choice branch", GameState.get_flag("evtest_two") == true and not GameState.get_flag("evtest_one"))
	ok("gold", GameState.gold == gold0 + 7)
	ok("if then", GameState.count(item) == have0 + 2 and not GameState.get_flag("evtest_else"))
	ok("once flag", GameState.get_flag("event_done_evtest") == true)
	ok("back to explore", main.mode == main.Mode.EXPLORE and main.events.running == "")
	# staged quests (data/quests/example_quest.json): start, objective ticks, next stage, rewards
	var g1: int = GameState.gold
	await main.events.run_data({"commands": [{"cmd": "quest_start", "quest": "example_quest"}]}, "evtest_q")
	ok("quest started", QuestBook.status(GameState, "example_quest") == 1)
	GameState.set_flag("example_talked_to_guard")
	ok("stage advanced by objective", QuestBook.status(GameState, "example_quest") == 2 and GameState.gold == g1 + 5)
	await main.events.run_data({"commands": [{"cmd": "quest_advance", "quest": "example_quest"}]}, "evtest_q2")
	ok("quest completed with rewards", QuestBook.status(GameState, "example_quest") == 99 and GameState.gold == g1 + 15)
	ok("journal lists it", QuestBook.journal(GameState)[1].size() >= 1)
	# factions (data/factions.json example_guild): default affinity, add, standing, prices
	ok("faction default", Rules.eval("faction_example_guild == 0") and Factions.standing("example_guild") == "neutral")
	await main.events.run_data({"commands": [{"cmd": "add_flag", "flag": "faction_example_guild", "amount": -11}]}, "evtest_f")
	ok("faction hostile", Factions.standing("example_guild") == "hostile" and Rules.eval("faction_example_guild < -10"))
	var q1 := Factions.price(100, null, "example_guild")
	ok("price hostile +25%", int(q1["price"]) == 125 and (q1["parts"] as Array).size() == 1)
	GameState.set_flag("faction_example_guild", 50)
	ok("price friendly -10%, sell +10%", int(Factions.price(100, null, "example_guild")["price"]) == 90 and int(Factions.price(50, null, "example_guild", true)["price"]) == 55)
	var lead = main.leader()
	var cm: int = Rules.ruleset.price_modifier(lead)
	ok("price CHA", int(Factions.price(100, lead, "")["price"]) == clampi(roundi(100 * (1.0 - 0.05 * cm)), 50, 200))
	# world map template (tools/build_world_map_template.gd): load it, follow a node to the other node's spawn
	await main.take_exit({"to_room": "world_map_template", "to_spawn": "start"})
	var nodes: Array = main.room.exits.filter(func(x): return x.get("map_node", false))
	ok("world map nodes", GameState.current_room == "world_map_template" and nodes.size() == 2)
	if nodes.size() > 0:
		await main.take_exit(nodes[0])
	ok("world map travel", GameState.current_room == "world_map_template" and main.leader().global_position.distance_to(main.room.spawns.get("at_b", Vector3.ZERO)) < 2.5)
	ok("@world_map fallback", main.resolve_room("@world_map") == str(GameState.adventure_data().get("world_map", GameState.current_room)))
	print("[event] RESULT checks=%d/%d" % [passed, total])
	main.get_tree().quit()


## Clicks dialogue button `picks[i]` each time the box opens.
func _clicker(picks: Array) -> void:
	for p in picks:
		while not Dialogue.active:
			await main.get_tree().process_frame
		await main.get_tree().create_timer(0.1).timeout
		Dialogue.debug_choose(int(p))
		await main.get_tree().create_timer(0.1).timeout
