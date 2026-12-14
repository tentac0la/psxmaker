extends RefCounted
## A generated world, played: generates the example campaign with a fixed seed (the --worldgen path), validates
## the data, then plays camp -> first settlement -> talk -> recruit ... and prints "[worldgen] RESULT ...".
##     godot --headless --path . --quit-after 90000 -- --worldgen-test
## With a display, `-- --worldgen-test --wg-shots <dir>` also saves a screenshot at each stop.
## Prints "[worldgen] CHECK name PASS/FAIL" lines.

const ID := "example"
const SETTINGS := {"seed": 42, "nations": 3, "map_size": "small"}

var main
var passed := 0
var total := 0
var shots := ""


func ok(name: String, cond: bool) -> void:
	total += 1
	passed += 1 if cond else 0
	print("[worldgen] CHECK %s %s" % [name, "PASS" if cond else "FAIL"])


func run(m) -> void:
	main = m
	Engine.time_scale = 4.0
	var args := OS.get_cmdline_user_args()
	var sa := args.find("--wg-shots")
	shots = args[sa + 1] if sa >= 0 and sa + 1 < args.size() else ""
	# 1. Generate (same path as `-- --worldgen example --seed 42 --nations 3 --map small`), reload, validate.
	var s := CampaignGen.default_settings()
	s.merge(SETTINGS, true)
	var r := WorldgenCli.generate(ID, s)
	print("[worldgen] " + CampaignGen.summary(r["camp"]).replace("\n", " "))
	ok("generated + rooms built", r["rooms_code"] == 0 and r["problems"].is_empty())
	GameState.load_content()
	WorldgenTalk.clear_cache()
	var problems: Array = DataValidator.validate()
	for pr in problems:
		print("[worldgen] problem: " + str(pr))
	print("[data] %d problem(s)" % problems.size())
	ok("data valid", problems.is_empty())
	var w: Dictionary = r["camp"]
	var adv := "gen_" + ID
	# 2. New game: the player's character (here the test default) at the camp, no demo party.
	GameState.reset(adv)
	main._create_party()
	await main.load_room(str(GameState.adventure_data().get("room", "")), GameState.start_spawn)
	ok("starts at camp", GameState.current_room == "camp")
	ok("no demo party", not GameState.party_ids().any(func(i): return i in ["fighter", "ranger", "wizard", "cleric"]))
	ok("starting companions", GameState.party_ids().size() == 1 + int(w["settings"].get("start_companions", 2)))
	_clicker([0])
	await main.run_start_event()
	ok("hook quest", int(GameState.get_flag("quest_gen_%s_hook" % ID, 0)) == 1)
	await _shot("camp_start")
	# 3. Out of the camp to the map, on to the first settlement.
	var road: Array = main.room.exits.filter(func(x): return str(x.get("to_room", "")) == "@world_map")
	ok("road out of camp", road.size() == 1)
	if road.is_empty():
		return _finish()
	await main.take_exit(road[0])
	ok("world map", GameState.current_room == CampaignGen.map_room(ID))
	await _shot("world_map")
	var start_t := str(w["start"]["town"])
	var node: Array = main.room.exits.filter(func(x): return str(x.get("to_room", "")) == CampaignGen.town_room(ID, start_t))
	if node.is_empty():
		ok("town node", false)
		return _finish()
	await main.take_exit(node[0])
	ok("first settlement", GameState.current_room == CampaignGen.town_room(ID, start_t))
	ok("hook done", int(GameState.get_flag("quest_gen_%s_hook" % ID, 0)) == 99)
	await _shot("town")
	# 4. Talk to someone.
	var folk: Array = main.room.get_units().filter(func(u): return u.dialogue_id == "worldgen_npc" and u.faction == "neutral")
	ok("townsfolk placed", folk.size() >= 3)
	if folk.is_empty():
		return _finish()
	var who: Unit = folk[0]
	main._talk(who)
	await main.get_tree().process_frame
	ok("talk", Dialogue.active and Dialogue._speaker.text == str(GameState.units_db[who.unit_id]["name"]))
	await _shot("dialogue")
	await _choose("[Leave]")
	await _close()
	# 5. Recruit a companion waiting in a settlement.
	var comp: Array = main.room.get_units().filter(func(u): return WorldgenTalk.person_of(u.unit_id).get("role", "") == "companion")
	if not comp.is_empty():
		var cid: String = comp[0].unit_id
		main._talk(comp[0])
		await _choose("[Ask to join]")
		await _choose("[Recruit]")
		await _close()
		ok("recruit", cid in GameState.roster)
	_finish()


func _finish() -> void:
	print("[worldgen] RESULT checks=%d/%d" % [passed, total])
	main.get_tree().quit()


## Presses the dialogue choice whose label starts with `label` (waits for the box).
func _choose(label: String) -> void:
	for i in 200:
		if Dialogue.active:
			break
		await main.get_tree().process_frame
	await main.get_tree().create_timer(0.15).timeout
	var buttons: Array = Dialogue._choices.get_children().filter(func(b): return not b.is_queued_for_deletion())
	for i in buttons.size():
		if str(buttons[i].text).begins_with(label):
			Dialogue.debug_choose(i)
			await main.get_tree().create_timer(0.15).timeout
			return
	print("[worldgen] no choice '%s' in %s" % [label, buttons.map(func(b): return b.text)])


## Clicks through until the box closes.
func _close() -> void:
	for i in 40:
		if not Dialogue.active:
			break
		Dialogue.debug_choose(0)
		await main.get_tree().create_timer(0.15).timeout
	for i in 10:
		await main.get_tree().process_frame


## Clicks dialogue button `picks[i]` each time the box opens (event text).
func _clicker(picks: Array) -> void:
	for p in picks:
		while not Dialogue.active:
			await main.get_tree().process_frame
		await main.get_tree().create_timer(0.1).timeout
		Dialogue.debug_choose(int(p))
		await main.get_tree().create_timer(0.1).timeout


func _shot(name: String) -> void:
	if shots == "" or DisplayServer.get_name() == "headless":
		return
	for i in 30:
		await main.get_tree().process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(shots)
	main._screenshot("%s/%s.png" % [shots, name])
