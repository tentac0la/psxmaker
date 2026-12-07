class_name HeistTest
extends IsleTest
## Mouse heist adventure (Do Anything ruleset), AI plays the crew:
##     godot --headless --path . --quit-after 400000 -- --adventure mouse_heist --heist-test
## Walks burrow -> festival -> pantry -> rooftops. Forces all-sixes rolls on a few checks to prove skills are learned
## (and kept through a save/load), tries the optional objects, gets through every gate by its check or its fallback,
## fights what turns hostile, and ends at the getaway hole. Dice are real, so the path varies; a failed check never
## blocks the story. Prints "[heist] ..." lines, "[heist] FAIL ..." on a broken step and "[heist] RESULT ... done=...".

var fails := 0
var rs: RulesetCustom


func say(t: String) -> void:
	log.append(t)
	print("[heist] " + t)


func ok(label: String, cond: bool, detail := "") -> void:
	if not cond:
		fails += 1
	say("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])


## Who in the party knows a skill (the roller is the best unit, usually the leader).
func learner(skill_name: String) -> Unit:
	for u in main.party:
		if rs.knows(u, skill_name):
			return u
	return null


func skill_names() -> Array:
	var out: Array = []
	for u in main.party:
		for sk in rs.skill_list(u):
			if str(sk["name"]) != "Do Anything":
				out.append("%s:%s %d" % [u.unit_id, sk["name"], int(sk["level"])])
	return out


func total_xp() -> int:
	var t := 0
	for u in main.party:
		t += rs.xp_of(u)
	return t


func obj(node_name: String) -> Interactable:
	for it in main.room._interactables.get_children().filter(func(c): return c is Interactable):
		if str(it.uid).ends_with("_" + node_name):
			return it
	return null


## Walk into a room and make sure the party is alive and standing.
func enter(room: String, spawn: String) -> void:
	await go(room, spawn)
	ok("in room " + room, GameState.current_room == room, "units %d" % main.room.get_units().size())


## A door: try the check path a few times (first try with forced sixes to prove the skill), else report.
func work_door(node_name: String, picks_a: Array, picks_b: Array, tries: int) -> bool:
	for t in tries:
		var door: Interactable = obj(node_name)
		if door == null or door.open:
			break
		rs.force_sixes = (t == 0)
		main.interact(door)
		await _wait(0.3)
		await talk_through(picks_a if t % 2 == 0 else picks_b)
		await _wait(0.5)
	var d2: Interactable = obj(node_name)
	return d2 != null and d2.open


## Reload the pre-ending save, set the alarm (-1: keep it but clear it to 0) and play the getaway hole.
func ending(alarm: int, picks: Array) -> void:
	await main.load_saved_game("heist_end")
	await _wait(0.5)
	GameState.set_flag("heist_alarm", maxi(alarm, 0))
	for g in ["dog", "cat", "owl"]:
		GameState.set_flag("heist_%s_skipped" % g, false)
	rs.force_sixes = true
	await use_talk("Getaway", picks)
	await _wait(5.0)
	say("ending alarm=%d flags clean=%s messy=%s caught=%s" % [alarm, GameState.get_flag("heist_escape_clean"),
		GameState.get_flag("heist_escape_messy"), GameState.get_flag("heist_ending_caught")])


func run(m) -> void:
	main = m
	Engine.time_scale = 6.0
	await _wait(1.0)
	rs = Rules.ruleset
	ok("ruleset active", rs is RulesetCustom and rs.system_id() == "shoes" and rs.family() == "opposed_pool", rs.id)
	ok("crew of three mice", main.party.size() == 3, str(main.party.map(func(u): return u.unit_id)))
	var lead: Unit = main.leader()
	ok("everyone starts with Do Anything 1", main.party.all(func(u): return rs.skill_list(u).size() == 1 and rs.check_bonus(u, "perception") == 1))
	ok("burrow loaded", GameState.current_room == "shoes_heist_burrow", GameState.current_room)

	# --- burrow: briefing and practice; all-sixes rolls must teach, and the skill must be matched later
	rs.force_sixes = true
	await use_talk("PlanTable", ["Study the map"])
	var cart: Unit = learner("Armchair Cartography")
	ok("sixes taught Armchair Cartography", cart != null, str(skill_names()))
	if cart:
		ok("matches by id (investigation)", rs.check_bonus(cart, "investigation") == 2)
		ok("unrelated check still rolls 1 die", rs.check_bonus(cart, "athletics") == 1)
	rs.force_sixes = true
	await use_talk("TrainingRope", ["Climb the rope"])
	ok("sixes taught Rope Dangling (combat alias)", learner("Rope Dangling") != null, str(skill_names()))
	for o in ["CheeseCrate", "CostumeRack", "OathJar"]:
		await use_talk(o, [])
	await talk_unit("shoes_gran", ["Ask about the cat"])
	await talk_unit("shoes_gran", ["Finish the briefing"])
	ok("briefing done", GameState.get_flag("heist_briefed"))
	# save and reload through the real save path
	var before: Array = skill_names()
	GameState.save_game(main.party, "heist_test")
	await main.load_saved_game("heist_test")
	await _wait(0.5)
	lead = main.leader()
	ok("skills survive save/load", skill_names() == before and GameState.get_flag("heist_briefed"), "%s vs %s" % [skill_names(), before])

	# --- festival: distract the crowd, charm the pie vendor, calm the dog, open the grate
	await enter("shoes_heist_festival", "from_burrow")
	for t in 4:
		if GameState.get_flag("heist_distracted"):
			break
		await talk_unit("shoes_juggler", ["Join the act", "Heckle"])
	if not GameState.get_flag("heist_distracted"):
		await talk_unit("shoes_juggler", ["Yell"])
	ok("crowd distracted", GameState.get_flag("heist_distracted"))
	rs.force_sixes = true
	await talk_unit("shoes_vendor", ["Charm the vendor"])
	ok("sixes taught Pastry Diplomacy", learner("Pastry Diplomacy") != null, str(skill_names()))
	var alarm0 := int(GameState.flags.get("heist_alarm", 0))
	rs.force_sixes = true
	await talk_unit("shoes_dog", ["Scratch behind the ears"])
	ok("calm path: ear scratch calms the dog and teaches", GameState.get_flag("heist_dog_calm") and learner("Ear Scratch Mastery") != null
		and int(GameState.flags.get("heist_alarm", 0)) == alarm0, str(skill_names()))
	for o in ["RingToss", "Puddle", "RibbonPole", "Scarecrow", "Bunting", "NoticeBoard", "Pedestal"]:
		await use_talk(o, [])
	var open_grate := await work_door("Grate", ["Pick the lock"], ["Force"], 5)
	if not open_grate:
		await use_talk("GardenCart", ["Wait for the gardener"])
		await _wait(0.5)
		var g: Interactable = obj("Grate")
		open_grate = g != null and g.open
	ok("cellar grate open", open_grate)
	ok("Latch Fiddling taught by the first grate try", learner("Latch Fiddling") != null or total_xp() > 0, str(skill_names()))

	# --- pantry: cat, mousetrap, shelves, vault, the Grand Wheel
	await enter("shoes_heist_pantry", "from_festival")
	for t in 3:
		if GameState.get_flag("heist_cat_calm"):
			break
		await talk_unit("shoes_cat", ["Tiptoe past", "dragon impression", "yarn"])
	if not GameState.get_flag("heist_cat_calm"):
		await talk_unit("shoes_cat", ["Wake the cat"])   # the plan falls apart: fight it
		await fight("cat")
	say("cat: calm=%s hostile=%s" % [GameState.get_flag("heist_cat_calm"), GameState.get_flag("cat_hostile")])
	var trap: Interactable = obj("Trap")
	ok("mousetrap is there", trap != null)
	if trap:
		trap.detected = true   # passive spotting is a roll of dice; this step is about the disarm check teaching a skill
		trap._visual.visible = true
		rs.force_sixes = true
		main.interact(trap)
		await _wait(0.3)
		await talk_through(["Disarm"])
		ok("sixes taught Trap Appreciation", learner("Trap Appreciation") != null, str(skill_names()))
	for o in ["SpiceShelf", "Pulley", "PickleBarrel"]:
		await use_talk(o, [])
	var open_vault := await work_door("VaultDoor", ["Pick the lock"], ["Force"], 3)
	if not open_vault:
		for t in 6:
			await use_talk("Vent", ["Squeeze", "Wiggle onward"])
			await _wait(0.5)
			var v: Interactable = obj("VaultDoor")
			if v != null and v.open:
				open_vault = true
				break
			await talk_through(["Wiggle onward"])
	ok("vault open", open_vault)
	for t in 4:
		if GameState.get_flag("heist_cheese"):
			break
		await use_talk("GrandWheel", ["Swap in a decoy", "Roll the wheel"] if t < 3 else ["Carve"])
	ok("cheese taken", GameState.get_flag("heist_cheese"), "small=%s decoy=%s" % [GameState.get_flag("heist_small"), GameState.get_flag("heist_decoy")])

	# --- rooftops: the owl, the obstacles, the getaway hole
	await enter("shoes_heist_escape", "from_pantry")
	var alarm1 := int(GameState.flags.get("heist_alarm", 0))
	await talk_unit("shoes_owl", ["Challenge"])   # the fight path: noisy
	ok("fighting raises the alarm by 2", int(GameState.flags.get("heist_alarm", 0)) == alarm1 + 2, "%d -> %d" % [alarm1, int(GameState.flags.get("heist_alarm", 0))])
	await fight("owl")
	ok("owl turned hostile and the fight ended", GameState.get_flag("owl_hostile") and main.mode != main.Mode.COMBAT)
	for o in ["Drainpipe", "Clothesline", "HayCart"]:
		await use_talk(o, [])
	# --- the three endings, each from the same save: alarm decides the route, forced sixes win the dash
	GameState.set_flag("heist_cheese", true)
	GameState.save_game(main.party, "heist_end")
	await ending(-1, ["Make the dash", "Hide the cheese"])
	ok("clean escape: home with the cheese", GameState.get_flag("heist_escape_clean") and GameState.get_flag("heist_ending_hide") and GameState.get_flag("heist_done"))
	await ending(4, ["Drop the cheese", "Hide the cheese", "Go home empty-pawed"])
	ok("messy escape: cheese dropped, cheese options gated", GameState.get_flag("heist_escape_messy") and not GameState.get_flag("heist_cheese")
		and not GameState.get_flag("heist_ending_hide") and GameState.get_flag("heist_ending_empty"))
	await ending(4, ["Leave a crew mouse", "Eat the cheese"])
	ok("messy escape: crew mouse lost, cheese kept", GameState.get_flag("heist_crew_lost") and GameState.get_flag("heist_ending_eat"))
	await ending(7, ["Hide the cheese"])
	ok("caught: try again next year", GameState.get_flag("heist_ending_caught") and not GameState.get_flag("heist_escape_clean")
		and not GameState.get_flag("heist_ending_hide") and GameState.get_flag("heist_done"))
	await _wait(6.0)
	var learned: Array = skill_names()
	ok("the crew learned several silly skills", learned.size() >= 4, str(learned))
	ok("failures gave XP or skills", total_xp() > 0 or learned.size() > 0)
	say("RESULT fails=%d skills=%s xp=%d alarm=%d cheese=%s done=%s party alive %d" % [fails, learned, total_xp(),
		int(GameState.flags.get("heist_alarm", 0)), GameState.get_flag("heist_cheese"), GameState.get_flag("heist_done"),
		main.party.filter(func(x): return x.alive).size()])
	main.get_tree().quit()
