class_name MajesticTest
extends IsleTest
## Scripted playthrough of the Majestic Fate system (data/systems/msr, custom ruleset family fate_core) "Night Shift" (the AI fights for the party):
##     godot --headless --path . --quit-after 400000 -- --adventure majestic --majestic-test
## Makes a hero in the Majestic creator, then street -> warehouse -> lab -> rooftop, with the Fate roll picker
## invoking aspects only when it matters (FateRollPicker.auto). Finally spends growth on a relationship.
## Prints "[majestic] ..." lines and "[majestic] RESULT ... done=true". Dice are real, so outcomes vary.


func say(t: String) -> void:
	log.append(t)
	print("[majestic] " + t)


func run(m) -> void:
	main = m
	Engine.time_scale = 6.0
	FateRollPicker.auto = true
	await _wait(1.0)
	var rs := CustomFateCore.find()
	say("ruleset %s, adventure %s" % [Rules.ruleset.id, GameState.adventure])
	# character creation: the creator scene's logic, driven directly
	var cr: FateCreator = load("res://scenes/fate_creator.tscn").instantiate()
	main.add_child(cr)
	await _wait(0.2)
	cr.set_archetype("speedster" if rs.pack().get("archetypes", {}).has("speedster") else str(rs.pack()["archetypes"].keys()[0]))
	cr._name.text = "Tester"
	var def: Dictionary = cr.make_def()
	cr.queue_free()
	say("creator: %s the %s, stress %s, approaches %s, stunts %s, aspects %s" % [def["name"], def["fate"]["archetype"], def["hp"],
		def["fate"]["approaches"], def["fate"]["stunts"], def["fate"]["aspects"]])
	GameState.set_player(def)
	main._create_party()
	await main.load_room(GameState.current_room, GameState.start_spawn)
	await _wait(0.5)
	var hero: Unit = main.party[0]
	say("party %s, stress %s, fate points %d, defense %+d" % [GameState.party_ids(), main.party.map(func(u): return "%d/%d" % [u.hp, u.max_hp]),
		rs.fate_points(hero), rs.defense(hero)])
	var ok_check := hero.check_bonus("quick") > 0
	var r1: Dictionary = rs.check(hero, "quick", 2)
	say("check(quick, Fair): %s success=%s" % [r1.get("detail", ""), r1["success"]])
	# street: briefing, then the thugs
	await talk_unit("msr_contact", ["Clever", "Leave"])
	say("briefing: intel=%s fate points %d" % [GameState.get_flag("msr_intel"), rs.fate_points(hero)])
	await fight("street thugs")
	await rest()
	# warehouse: the crates, then gunners and a drone
	await go("msr_warehouse", "from_street")
	await use_talk("Crates", ["Sneaky", "Flashy", "Leave"])
	say("crates: found=%s" % GameState.get_flag("msr_crates_found"))
	await fight("warehouse")
	await rest()
	# lab: the console, then the lieutenant
	await go("msr_lab", "from_warehouse")
	await use_talk("Console", ["Clever", "Leave"])
	await fight("lab")
	await rest()
	# rooftop: the overlord, then the beacon
	await go("msr_rooftop", "from_lab")
	await fight("rooftop")
	await use_talk("Beacon", ["Shut down"])
	await _wait(1.0)
	# harm: a consequence absorbs a heavy hit, rest recovers it and banks growth
	var victim: Unit = main.party[0]
	victim.revive(victim.max_hp) if not victim.alive else victim.heal(victim.max_hp)
	var hit_for := rs.final_damage(null, {}, victim, victim.max_hp + 3, "", {})   # as combat does: consequences absorb first
	var taken := victim.take_damage(hit_for)
	say("harm: took %d, consequences %s, alive %s, stress %d/%d" % [taken, victim.rs.get("cons", []), victim.alive, victim.hp, victim.max_hp])
	var had_cons: bool = not victim.rs.get("cons", []).is_empty()
	if not victim.alive:
		victim.revive(1)
	victim.long_rest()
	var growth_after := rs.growth(victim)
	# advancement: spend growth on an approach, if any is banked
	var stepped := false
	var before_rating := rs.rating(victim, "quick")
	if growth_after > 0:
		stepped = rs.advance(victim, "approach", "quick")
	say("advance: growth %d -> %d, raise quick ok=%s, quick %+d -> %+d, level %d, fate points %d" % [growth_after, rs.growth(victim), stepped,
		before_rating, rs.rating(victim, "quick"), victim.level, rs.fate_points(victim)])
	var overlord_down: bool = int(GameState.flags.get("killed_msr_overlord", 0)) > 0
	say("RESULT quest=%s overlord_down=%s adventure_done=%s intel=%s consequence=%s growth=%d stepped=%s ok_check=%s party alive %d done=true" % [
		GameState.flags.get("quest_msr"), overlord_down, GameState.get_flag("msr_done"), GameState.get_flag("msr_intel"), had_cons,
		growth_after, stepped, ok_check, main.party.filter(func(u): return u.alive).size()])
	main.get_tree().quit()
