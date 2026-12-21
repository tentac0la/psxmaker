extends RefCounted
## Silk city test (docs/SILK_CITY_LOOK.md, docs/SILK_CITY_SYSTEMS.md):
##     godot --headless --path . --quit-after 200000 -- --adventure silk_city --silk-test
## 1. Walk check: every rooms/sc_*.tscn from its "start" spawn reaches every exit and person; exit targets exist.
## 2. Barks, regional music, the guild board and new people, cats (holes, petting, lead hook).
## 3. Main quest Path A (arrive, hire, evidence, nest fight, caravan, sell, report) -> "[silk] RESULT path_a",
##    then Path B on a fresh slate (approach, house jobs, caravan, wield, Longhhope rises) -> "[silk] RESULT path_b".
## 4. Crime: incident, arrest, jail (confiscation, save/load), escape by a ruleset check, gear back, guards hostile
##    on sight, city quests failed.
## Prints "[silk] PASS|FAIL <what>" and finally "[silk] RESULT fails=N".

var main
var fails := 0


func ok(label: String, cond: bool, detail := "") -> void:
	if not cond:
		fails += 1
	print("[silk] %s %s %s" % ["PASS" if cond else "FAIL", label, detail])


func _reach(from: Vector3, to: Vector3, within: float) -> bool:
	var p: PackedVector3Array = main.nav_path(from, to)
	return p.size() > 0 and Vector2(p[p.size() - 1].x, p[p.size() - 1].z).distance_to(Vector2(to.x, to.z)) <= within


## Wall Shape (data: abilities sc_wall_shape -> status sc_war_form): the war form raises AC by the status mod.
func _bat_knight(u) -> void:
	ok("bat knight has Wall Shape", "sc_wall_shape" in u.abilities and int(u.uses.get("sc_wall_shape", 0)) == 2, str(u.uses))
	var before: int = u.ac
	u.add_status("sc_war_form", 600)
	ok("bat knight war form AC", u.ac == before + 4, "%d -> %d" % [before, u.ac])
	u.remove_status("sc_war_form")
	ok("bat knight back to wright form", u.ac == before)


func run(m) -> void:
	main = m
	await main.get_tree().create_timer(0.5).timeout
	for id in GameData.file_ids("res://rooms", "tscn"):
		if not str(id).begins_with("sc_"):
			continue
		await main.load_room(id, "start")
		for i in 3:
			await main.get_tree().physics_frame
		var room: Node = main.room
		var from: Vector3 = main.leader().global_position
		var kit := room.find_children("*", "PSXBuilding", true, false).size()
		var dress := room.find_children("*", "PSXDressing", true, false).size()
		var crowd := room.find_children("*", "CrowdSpawn", true, false).size()
		print("[silk] %s buildings=%d dressing=%d crowds=%d" % [id, kit, dress, crowd])
		for ex in room.find_children("*", "RoomExit", true, false):
			var to_room := str(ex.to_room)
			if to_room == id:
				continue   # stairs inside the room (crypt, cellar): reached through their partner exit
			var target_ok := to_room == "@world_map" or ResourceLoader.exists("res://rooms/%s.tscn" % to_room)
			if target_ok and to_room != "@world_map":
				var txt := FileAccess.get_file_as_string("res://rooms/%s.tscn" % to_room)
				target_ok = txt.contains('spawn_name = "%s"' % ex.to_spawn)
			ok("%s exit %s" % [id, ex.name], target_ok and _reach(from, ex.global_position, float(ex.radius) + 0.6), "-> %s/%s" % [to_room, ex.to_spawn])
		for u in room.get_units():
			if u.unit_id == "sc_bat_knight":
				_bat_knight(u)
			if u.faction == "player":
				continue
			ok("%s reach %s" % [id, u.name], _reach(from, u.global_position, 2.0))
	await _barks()
	await _music()
	await _guild()
	await _cats()
	await _path_a()
	await _path_b()
	await _crime()
	print("[silk] RESULT fails=%d" % fails)
	main.get_tree().quit()


## Barks (data/barks.json): a named person and a crowd sprite each bark when the leader walks up.
func _barks() -> void:
	var b: Barks = main.city.barks
	await main.load_room("sc_merchant_gate", "start")
	var guard = main.room.get_units().filter(func(u): return u.unit_id == "sc_gate_clerk").front()
	var before := b.shown
	await _stand_near(guard)
	await main.get_tree().create_timer(1.5).timeout
	ok("bark: gate clerk", b.shown > before and b.last_line.contains("SC-005"), b.last_line)
	await main.load_room("sc_market_square", "start")
	var crowd = main.room.find_child("MarketW", true, false)
	await main.get_tree().create_timer(1.0).timeout
	for u in main.room.get_units():
		u.global_position += Vector3(0, 0, 200)   # out of range: only the crowd may bark
	before = b.shown
	await _stand_near(crowd.people()[0])
	await main.get_tree().create_timer(1.5).timeout
	ok("bark: market crowd", b.shown > before and b.last_line.contains("SC-043"), b.last_line)


## The guild: the board lists the city sidequests; taking one starts it.
func _guild() -> void:
	await main.load_room("sc_guild", "start")
	ok("guild master present", main.room.get_units().any(func(u): return u.unit_id == "sc_guild_master"))
	var before := int(GameState.get_flag("quest_sc_q_debts", 0))
	main.mode = main.Mode.DIALOGUE
	Dialogue.start("sc_guild_board")
	await main.get_tree().process_frame
	Dialogue.debug_choose(0)
	await main.get_tree().process_frame
	Dialogue.debug_choose(1)
	await main.get_tree().create_timer(0.5).timeout
	ok("guild board starts a job", before == 0 and int(GameState.get_flag("quest_sc_q_debts", 0)) >= 1, str(GameState.get_flag("quest_sc_q_debts", 0)))
	for room in ["sc_tavern", "sc_consul_chambers", "sc_harbour_office"]:
		await main.load_room(room, "start")
		var ids: Array = main.room.get_units().map(func(u): return u.unit_id)
		ok("%s people" % room, ids.any(func(i): return i in ["sc_barkeep", "sc_consul_nordheim", "sc_harbour_master"]), str(ids))


## Cats: one per city room in data/city_life.json; it slips through a cat hole, can be petted and can lead.
func _cats() -> void:
	var cl: CityCats = main.city.cats
	await main.load_room("sc_market_square", "start")
	await _drain()
	ok("market cat", cl.cats.size() == 1 and cl.holes().size() >= 2, "cats=%d holes=%d" % [cl.cats.size(), cl.holes().size()])
	var c: Dictionary = cl.cats[0]
	c["hole_t"] = 0.0
	c["path"] = PackedVector3Array()
	c["wait"] = 0.0
	var hid := false
	for i in 2400:
		await main.get_tree().physics_frame
		if c["state"] == "hidden":
			hid = true
		if hid and c["state"] == "wander":
			break
	ok("cat slips through a hole and comes out", hid and c["state"] == "wander" and c["node"].visible, str(c["state"]))
	c["def"] = c["def"].duplicate(true)
	c["def"]["lead"] = {"to": [2, -6], "flag": "test_cat_led"}
	var pets := cl.petted
	main.city.click(c["node"])
	for p in main.party:
		p.stop()
		p.global_position = c["node"].global_position + Vector3(0.8, 0, 0)
	await main.get_tree().create_timer(0.3).timeout
	ok("pet the cat", cl.petted == pets + 1 and int(GameState.get_flag("sc_cat_market_petted", 0)) >= 1 and main.city.barks.last_line.contains("SC-081"), main.city.barks.last_line)
	ok("cat leads", c["state"] == "lead", str(c["state"]))
	for i in 2400:
		for p in main.party:
			p.global_position = c["node"].global_position + Vector3(0.6, 0, 0.6)
		await main.get_tree().physics_frame
		if GameState.get_flag("test_cat_led", false):
			break
	ok("cat lead hook sets its flag", GameState.get_flag("test_cat_led", false))
	for room in ["sc_waterfront", "sc_weavers_streets"]:
		await main.load_room(room, "start")
		ok("%s cat and holes" % room, cl.cats.size() == 1 and cl.holes().size() >= 2)


## Plays any hook dialogues that open by themselves in this room (room hooks fire on entry).
func _drain(seconds := 1.5) -> void:
	var quiet := 0.0
	while quiet < seconds:
		await main.get_tree().create_timer(0.25).timeout
		if Dialogue.active:
			quiet = 0.0
			await _drive("")
		else:
			quiet += 0.25


func _go(room: String, spawn := "start") -> void:
	if GameState.current_room != room:
		await main.load_room(room, spawn)
	await _drain()


func _talk_to(unit_id: String) -> void:
	var u = main.room.get_units().filter(func(x): return x.unit_id == unit_id).front()
	main._talk(u)
	await _drive("")
	await _drain(1.0)


func _stand_at(xz: Array) -> void:
	await _leader_at(Vector3(float(xz[0]), 0, float(xz[1])))
	await _drain(2.0)


func _leader_at(p: Vector3) -> void:
	for u in main.party:
		u.stop()
		u.global_position = p
	await main.get_tree().physics_frame


func _qa() -> int:
	return int(GameState.get_flag("quest_sc_main_a", 0))


func _qb() -> int:
	return int(GameState.get_flag("quest_sc_main_b", 0))


## Path A (worksheet beats A1-A7): arrive, LaGuerra hires, three pieces of evidence, the nest fight, the caravan
## (companion + item), sell the item, report.
func _path_a() -> void:
	var gold0 := GameState.gold
	var city0 := Factions.affinity("sc_city")
	var pir0 := Factions.affinity("sc_pirates")
	await _go("sc_merchant_gate")
	ok("A1 started", _qa() >= 1, str(_qa()))
	await _talk_to("sc_gate_clerk")
	await _go("sc_palace_hall")
	await _talk_to("sc_laguerra")
	ok("A2 hired (advance paid)", _qa() == 3 and GameState.get_flag("sc_vermin_active", false), str(_qa()))
	for room in ["sc_market_square", "sc_weavers_streets", "sc_mulberry_groves"]:
		await _go(room)
	ok("A3 evidence", _qa() == 4, str(_qa()))
	await _go("sc_reeling_house")
	var rats: Array = main.room.get_units().filter(func(u): return u.unit_id == "giant_rat")
	ok("A4 nest spawned", rats.size() == 4, str(rats.size()))
	await _leader_at(rats[0].global_position + Vector3(2, 0, 0))
	for i in 1200:
		await main.get_tree().create_timer(0.1).timeout
		if GameState.get_flag("sc_reeling_house_cleared", false) and not main.combat.active:
			break
	ok("A4 nest cleared in a fight", GameState.get_flag("sc_reeling_house_cleared", false) and _qa() == 5, str(_qa()))
	await _drain()
	await _go("sc_caravan_road")
	ok("A5 caravan: companion joins", "rogue" in GameState.roster and GameState.get_flag("sc_caravan_found", false))
	var box = main.room.get_interactables().filter(func(it): return it.is_container()).front()
	main.interact(box)
	ok("A5 caravan: the item", GameState.count("sc_caravan_relic") == 1 and _qa() == 6, str(_qa()))
	await _go("sc_market_square")
	var g1 := GameState.gold
	await _stand_at([28, -24])   # the consul chambers' door: sell
	ok("A6 sold", GameState.get_flag("sc_item_sold", false) and GameState.count("sc_caravan_relic") == 0 and GameState.gold >= g1 + 1000 and _qa() == 7)
	await _go("sc_palace_hall")
	await _talk_to("sc_laguerra")
	ok("A7 report: Path A done", _qa() == 99 and GameState.get_flag("sc_path_a_done", false))
	ok("A rewards: gold, city up, pirates down", GameState.gold > gold0 + 1000 and Factions.affinity("sc_city") > city0 and Factions.affinity("sc_pirates") < pir0,
		"gold %d->%d city %d->%d pirates %d->%d" % [gold0, GameState.gold, city0, Factions.affinity("sc_city"), pir0, Factions.affinity("sc_pirates")])
	print("[silk] RESULT path_a %s" % ("PASS" if _qa() == 99 else "FAIL"))


## Path B (beats B1-B4) on a fresh slate: Longhhope's approach, three house jobs, the caravan, wield, Longhhope rises.
func _path_b() -> void:
	for k in GameState.flags.keys():
		if str(k).begins_with("sc_") and not str(k).begins_with("sc_cat") or str(k).begins_with("quest_sc_main"):
			GameState.flags.erase(k)
	GameState.quest_log.erase("sc_main_a")
	GameState.quest_log.erase("sc_main_b")
	GameState.room_state.erase("sc_caravan_road")
	GameState.room_state.erase("sc_reeling_house")
	var guild0 := Factions.affinity("sc_guild")
	await _go("sc_silk_exchange")
	ok("B1 approach", GameState.get_flag("sc_patron_b", false) and _qb() >= 1, "a=%d b=%d" % [_qa(), _qb()])
	await _talk_to("sc_longhhope")
	ok("B1 hired", _qb() == 2, str(_qb()))
	await _go("sc_counting_house")
	await _talk_to("sc_karra")
	await _go("sc_waterfront")
	await _go("sc_palace")
	ok("B2 house jobs", _qb() == 3, str(_qb()))
	await _go("sc_caravan_road")
	var box = main.room.get_interactables().filter(func(it): return it.is_container()).front()
	main.interact(box)
	ok("B3 caravan and item", GameState.count("sc_caravan_relic") == 1 and _qb() == 4, str(_qb()))
	await _go("sc_market_square")
	await _stand_at([-28, -9])   # the guild's door: wield
	ok("B3 wield", GameState.get_flag("sc_item_wielded", false) and GameState.count("sc_caravan_relic") == 1 and Factions.affinity("sc_guild") > guild0 and _qb() == 5)
	await _go("sc_silk_exchange")
	await _talk_to("sc_longhhope")
	ok("B4 Longhhope rises (favour)", _qb() == 99 and GameState.get_flag("sc_favour_longhhope", false) and GameState.get_flag("sc_path_b_done", false))
	print("[silk] RESULT path_b %s" % ("PASS" if _qb() == 99 else "FAIL"))


## Plays a dialogue by picking the first choice until it ends.
func _drive(id: String) -> void:
	if id != "":
		main.mode = main.Mode.DIALOGUE
		Dialogue.start(id)
	for i in 12:
		await main.get_tree().create_timer(0.15).timeout
		if not Dialogue.active:
			break
		Dialogue.debug_choose(0)
	await main.get_tree().create_timer(0.3).timeout


## Crime: attack a townsperson -> incident (standing, wanted, guards, arrest) -> surrender -> jail with the gear
## confiscated -> escape through a ruleset check -> recover the gear -> guards hostile on sight, city quests failed.
func _crime() -> void:
	var cr: CityCrime = main.city.crime
	await main.load_room("sc_market_square", "start")
	await main.get_tree().create_timer(0.5).timeout
	GameState.add_item("healing_potion", 1)
	GameState.gold += 40
	var bag := GameState.inventory.duplicate()
	var gold := GameState.gold
	var standing := Factions.affinity("sc_city")
	var debts_before := int(GameState.get_flag("quest_sc_q_debts", 0))
	var victim = main.room.get_units().filter(func(u): return u.unit_id == "sc_rood").front()
	var lead = main.leader()
	for p in main.party:
		p.stop()
		p.global_position = victim.global_position + Vector3(1.2, 0, 0)
	var atk := ""
	for a in lead.abilities:
		var ad: Dictionary = GameState.abilities_db.get(a, {})
		if ad.has("damage") and float(ad.get("range", 1.5)) <= 2.0:
			atk = a
			break
	main.mode = main.Mode.EXPLORE
	await main.explore_ability_on(lead, atk, victim)
	ok("crime: incident", cr.incidents == 1 and GameState.get_flag("sc_wanted", false), "ability=%s" % atk)
	ok("crime: standing drops", Factions.affinity("sc_city") < standing, "%d -> %d" % [standing, Factions.affinity("sc_city")])
	var guards: Array = main.room.get_units().filter(func(u): return u.group_tag == "city_watch")
	ok("crime: guards converge", guards.size() >= int(cr.cfg("silk_city").get("guards", 3)), str(guards.size()))
	ok("crime: no fight yet", not main.combat.active)
	for i in 30:
		await main.get_tree().create_timer(0.1).timeout
		if Dialogue.active:
			break
	ok("crime: arrest dialogue", Dialogue.active)
	await _drive("")   # surrender
	for i in 40:
		await main.get_tree().create_timer(0.1).timeout
		if GameState.current_room == "sc_jail":
			break
	ok("crime: jailed", GameState.current_room == "sc_jail" and GameState.get_flag("sc_jailed", false))
	ok("crime: gear confiscated", GameState.inventory.is_empty() and GameState.gold == 0 and int(cr.state("silk_city")["confiscated"]["gold"]) == gold)
	ok("crime: city quest failed", debts_before >= 1 and int(GameState.get_flag("quest_sc_q_debts", 0)) == -1, str(GameState.get_flag("quest_sc_q_debts", 0)))
	# save / load keeps the record
	GameState.save_game(main.party, "silk_test")
	GameState.crime = {}
	GameState.load_game("silk_test")
	ok("crime: saved and loaded", bool(cr.state("silk_city").get("jailed", false)) and int(cr.state("silk_city")["confiscated"]["gold"]) == gold)
	var tries := 0
	for route in ["sc_jail_door", "sc_jail_gap", "sc_jail_door", "sc_jail_gap", "sc_jail_door", "sc_jail_gap", "sc_jail_door", "sc_jail_gap", "sc_jail_guard", "sc_jail_guard"]:
		if GameState.get_flag("sc_escaped", false):
			break
		tries += 1
		await _drive(route)
	for i in 30:
		await main.get_tree().create_timer(0.1).timeout
		if main.exploring():
			break
	ok("crime: escaped through a check", GameState.get_flag("sc_escaped", false) and not GameState.get_flag("sc_jailed", false), "tries=%d" % tries)
	await _drive("sc_jail_evidence")
	ok("crime: gear recovered", GameState.gold == gold and GameState.inventory.size() == bag.size())
	await main.load_room("sc_merchant_gate", "start")
	var g = main.room.get_units().filter(func(u): return u.unit_id == "sc_gate_guard").front()
	ok("crime: guards hostile on sight", g.faction == "enemy")
	await main.load_room("sc_outskirts_west", "start")
	ok("crime: outside the walls is safe", main.exploring())


## Regional music (adventures.json room_rings / ring_music): each room plays its ring's track.
func _music() -> void:
	var adv: Dictionary = GameState.adventure_data()
	for room in ["sc_market_square", "sc_waterfront", "sc_tavern", "sc_outskirts_east"]:
		await main.load_room(room, "start")
		var want := str(adv["ring_music"][adv["room_rings"][room]])
		ok("music %s" % room, Audio._music_id == want, "%s (want %s)" % [Audio._music_id, want])


func _stand_near(n: Node3D) -> void:
	for p in main.party:
		p.stop()
		p.global_position = n.global_position + Vector3(1.2, 0, 0)
	main.city.barks.room_changed()
	main.city.barks._room_cd = 0.0
	await main.get_tree().physics_frame
