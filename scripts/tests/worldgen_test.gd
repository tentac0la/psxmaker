extends RefCounted
## A generated world, played: generates the example campaign with a fixed seed (the --worldgen path), validates
## the data, then plays camp -> first settlement -> talk -> recruit ... and prints "[worldgen] RESULT ...".
##     godot --headless --path . --quit-after 90000 -- --worldgen-test [--wg-id <id> --wg-seed N --wg-nations N --wg-map medium]
## With a display, `-- --worldgen-test --wg-shots <dir>` also saves a screenshot at each stop.
## Prints "[worldgen] CHECK name PASS/FAIL" lines; checks marked "(dice)" depend on fights the AI-run party can lose.

const SETTINGS := {"seed": 42, "nations": 3, "map_size": "small"}

var ID := "example"   # -- --wg-id <id> --wg-seed N --wg-nations N --wg-map small|medium|large: try another world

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
	for kv in [["--wg-id", ""], ["--wg-seed", "seed"], ["--wg-nations", "nations"], ["--wg-map", "map_size"]]:
		var at := args.find(kv[0])
		if at >= 0 and at + 1 < args.size():
			if kv[1] == "":
				ID = args[at + 1]
			else:
				s[kv[1]] = int(args[at + 1]) if args[at + 1].is_valid_int() else args[at + 1]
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
	for i in 3:   # let the navigation map sync before asking it for paths
		await main.get_tree().physics_frame
	var lead_pos: Vector3 = main.leader().global_position
	var reach := true
	for x in main.room.exits:
		var p: PackedVector3Array = main.nav_path(lead_pos, x["pos"])
		var end_d := MoveRules.flat_dist(p[p.size() - 1], x["pos"]) if p.size() > 0 else -1.0
		print("[worldgen] exit %s: path %d pts, ends %.2f m away (radius %.2f)" % [x["to_room"], p.size(), end_d, float(x["radius"])])
		reach = reach and p.size() > 0 and end_d <= float(x["radius"])
	ok("town exit reachable on foot", reach)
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
	# 4b. Buy from the shop (its shopkeeper's [Trade]).
	var keeper: Array = main.room.get_units().filter(func(u): return WorldgenTalk.person_of(u.unit_id).get("role", "") == "shopkeeper")
	ok("shopkeeper placed", not keeper.is_empty())
	if not keeper.is_empty():
		main._talk(keeper[0])
		await _choose("[Trade]")
		await _close()
		for i in 60:
			if main.shop_menu.visible:
				break
			await main.get_tree().process_frame
		ok("shop opens", main.shop_menu.visible and main.shop_menu.shop_id == WorldgenPlay.shop_id(ID, start_t))
		await _shot("shop")
		var g0: int = GameState.gold
		var p0: int = GameState.count("healing_potion")
		var res: String = main.shop_menu.buy("healing_potion")
		ok("buy", res == "" and GameState.count("healing_potion") == p0 + 1 and GameState.gold < g0)
		main.shop_menu.close()
		for i in 10:
			await main.get_tree().process_frame
		# 5. Recruit a companion waiting in a settlement.
	var comp: Array = main.room.get_units().filter(func(u): return WorldgenTalk.person_of(u.unit_id).get("role", "") == "companion")
	if not comp.is_empty():
		var cid: String = comp[0].unit_id
		main._talk(comp[0])
		await _choose("[Ask to join]")
		await _choose("[Recruit]")
		await _close()
		ok("recruit", cid in GameState.roster)
	# 6. Take a sidequest from a giver here, clear its site, report back.
	var town_room := GameState.current_room
	var q: Dictionary = {}
	for sq in w.get("sidequests", []):
		if str(sq["town"]) == start_t:
			q = sq
			break
	ok("a sidequest here", not q.is_empty())
	if q.is_empty():
		return _finish()
	var qflag := "quest_gen_%s_%s" % [ID, q["id"]]
	var giver := _unit_of(WorldgenPeople.unit_id(ID, str(q["giver"])))
	ok("quest giver placed", giver != null)
	if giver == null:
		return _finish()
	main._talk(giver)
	await _choose("[Work]")
	await _choose("[Accept]")
	await _close()
	ok("quest taken", int(GameState.get_flag(qflag, 0)) == 1)
	# 7. The road there: a forced hostile encounter (one roll per leg), then on to the site.
	WorldgenTravel.force = "hostile"
	await _travel_to(WorldgenPlay.quest_room(ID, str(q["id"])))
	ok("hostile road encounter", GameState.current_room.begins_with("gen_%s_road_" % ID)
		and main.room.get_units().any(func(u): return u.faction == "enemy" and u.alive))
	await _shot("road_fight")
	await _fight()
	ok("road fight won (dice)", not main.room.get_units().any(func(u): return u.faction == "enemy" and u.alive))
	await _continue()
	ok("site reached", GameState.current_room == WorldgenPlay.quest_room(ID, str(q["id"])))
	await _shot("quest_site")
	await _fight()
	ok("site cleared -> stage 2 (dice)", int(GameState.get_flag(qflag, 0)) == 2)
	# 8. The road back: a forced peaceful meeting (a traveller who only talks), then on to the town.
	WorldgenTravel.force = "peaceful"
	await _travel_to(town_room)
	var tv: Array = main.room.get_units().filter(func(u): return u.unit_id == WorldgenTravel.traveller_unit(ID))
	ok("peaceful road encounter", GameState.current_room.begins_with("gen_%s_road_" % ID) and tv.size() == 1
		and not main.room.get_units().any(func(u): return u.faction == "enemy" and u.alive))
	if not tv.is_empty():
		main._talk(tv[0])
		await main.get_tree().process_frame
		ok("traveller talks", Dialogue.active and str(Dialogue._speaker.text).begins_with(str(GameState.get_flag("wg_traveller", {}).get("name", "?"))))
		await _shot("peaceful_meeting")
		await _choose("[Leave]")
		await _close()
	await _continue()
	ok("back in town", GameState.current_room == town_room)
	var xp0: int = GameState.party_xp
	var gold0: int = GameState.gold
	giver = _unit_of(WorldgenPeople.unit_id(ID, str(q["giver"])))
	if giver:
		main._talk(giver)
		await _choose("[Report]")
		await _close()
	ok("quest done + reward (dice)", int(GameState.get_flag(qflag, 0)) == 99 and GameState.party_xp > xp0
		and (GameState.gold > gold0 or str(q["reward"].get("item", "")) != ""))
	_finish()


func _unit_of(uid: String) -> Unit:
	for u in main.room.get_units():
		if u.unit_id == uid and u.alive:
			return u
	return null


## Via the world map: the exit to the map, then the map node (or exit) leading to `rid`.
func _travel_to(rid: String) -> void:
	if GameState.current_room != CampaignGen.map_room(ID):
		var out: Array = main.room.exits.filter(func(x): return str(x.get("to_room", "")) == "@world_map")
		if not out.is_empty():
			await main.take_exit(out[0])
	var node: Array = main.room.exits.filter(func(x): return str(x.get("to_room", "")) == rid)
	if not node.is_empty():
		await main.take_exit(node[0])


## Takes a road room's way on ("@road_dest").
func _continue() -> void:
	var on: Array = main.room.exits.filter(func(x): return str(x.get("to_room", "")) == "@road_dest")
	if not on.is_empty():
		await main.take_exit(on[0])


## Starts the fight in this room and waits for it to end (the AI plays the party in tests).
func _fight() -> void:
	for u in main.party:   # start each fight fresh (a lost fight earlier would leave them down)
		if not u.alive:
			u.revive(1)
		u.heal(999)
	if not main.combat.active:
		main.start_combat()
	for i in 20000:
		if not main.combat.active:
			break
		await main.get_tree().process_frame
	for i in 20:
		await main.get_tree().process_frame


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
