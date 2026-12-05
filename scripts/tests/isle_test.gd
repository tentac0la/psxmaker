class_name IsleTest
extends RefCounted
## Scripted playthrough of the Island of Trials adventure (AI plays the party):
##     godot --headless --path . --quit-after 400000 -- --adventure island --isle-test clan|dryad|peace
## Prints "[isle] ..." lines and "[isle] RESULT ..." at the end. Dice are real, so outcomes vary.

var main
var log: Array = []


func say(t: String) -> void:
	log.append(t)
	main.hud.post("[isle] " + t)


func run(m) -> void:
	main = m
	print("[isle] run")
	Engine.time_scale = 6.0
	var args: Array = Array(OS.get_cmdline_user_args())
	var branch := "clan" if "clan" in args else ("dryad" if "dryad" in args else "peace")
	await _wait(1.0)
	print("[isle] waited, dialogue active=", Dialogue.active, " mode=", main.mode)
	await talk_through([])   # the wake-up cutscene
	say("start: room %s, party %s, levels %s, quest %s" % [GameState.current_room, GameState.party_ids(),
		main.party.map(func(u): return u.level), GameState.flags.get("quest_isle")])
	await use_talk("Sign", [])
	await go("isle_jungle", "from_beach")
	await talk_through(["Pick a way"] if branch == "peace" else ["Attack the waking trees"])
	await fight("jungle trees")
	say("jungle: calm=%s hostile=%s" % [GameState.get_flag("jungle_trees_calm"), GameState.get_flag("jungle_trees_hostile")])
	await go("isle_camp", "from_jungle")
	for i in 6:
		if GameState.get_flag("clan_trusts"):
			break
		await talk_unit("lizardfolk_chief", ["gestures"])
	await talk_unit("lizardfolk_chief", ["mountain", "Leave"])
	await talk_unit("lizardfolk_wounded", ["Study"])
	await use_talk("Pool", ["Study", "Bathe"])
	say("camp: trusts=%s know_thief=%s pool=%s hp %s" % [GameState.get_flag("clan_trusts"), GameState.get_flag("know_thief"),
		GameState.get_flag("isle_pool_" + main.party[0].unit_id), main.party.map(func(u): return "%d/%d" % [u.hp, u.max_hp])])
	await go("isle_grove", "from_camp")
	match branch:
		"clan":
			await talk_unit("dryad", ["Resist", "Attack her"])
			await fight("dryad")
			await use_talk("StolenTools", [])
			await go("isle_camp", "from_grove")
			await talk_unit("lizardfolk_chief", ["Return", "thief is dead"])
			say("clan: allies %s" % [GameState.allies.map(func(a): return a["id"])])
		"dryad", "peace":
			var want := "Agree" if branch == "dryad" else "Ask her to stop"
			for i in 8:
				if GameState.get_flag("dryad_ally") or GameState.get_flag("dryad_truce"):
					break
				await talk_unit("dryad", ["Resist", "Promise", "Accuse", want])
			say("dryad: ally=%s truce=%s" % [GameState.get_flag("dryad_ally"), GameState.get_flag("dryad_truce")])
			if branch == "dryad":
				await go("isle_camp", "from_grove")
				await fight("clan")
	await rest()
	await go("isle_mountain", "from_camp")
	await walk_to(Vector3(0, 0, 6.5))   # the giant scene
	await talk_through(["Call out"] if branch == "peace" else ["Sneak past"])
	await fight("stone giant")
	if GameState.current_room == "isle_mountain":
		await go("isle_summit", "from_mountain")
	await walk_to(Vector3(0, 0, 0.5))   # the treant wakes
	await talk_through(["Go to the altar"])
	await fight("treant")
	await use_talk("Altar", ["Place your hands"])
	await talk_through([])
	say("levels: xp %d, can level up %s" % [GameState.party_xp, main.party.map(func(u): return u.can_level_up())])
	say("RESULT branch=%s quest=%s boon=%s bane=%s killed: trees=%s dryad=%s treant=%s clan=%s giant=%s party alive %s" % [branch,
		GameState.flags.get("quest_isle"), GameState.get_flag("island_boon"), GameState.get_flag("island_bane"),
		GameState.flags.get("killed_awakened_tree", 0), GameState.flags.get("killed_dryad", 0), GameState.flags.get("killed_treant", 0),
		int(GameState.flags.get("killed_lizardfolk", 0)) + int(GameState.flags.get("killed_lizardfolk_chief", 0)),
		GameState.flags.get("killed_stone_giant", 0), main.party.filter(func(u): return u.alive).size()])
	main.get_tree().quit()


## A long rest at camp (the Long rest from the menu), skipping the talk.
func rest() -> void:
	for u in main.party:
		if not u.alive:
			u.revive(1)
		u.long_rest()
		u.heal(u.max_hp)
	say("rested: %s" % [main.party.map(func(u): return "%d/%d" % [u.hp, u.max_hp])])


func walk_to(p: Vector3) -> void:
	var lead: Unit = main.leader()
	lead.follow_path(main.nav_path(lead.global_position, p))
	var t := 0.0
	while lead.is_moving() and t < 20.0:
		await _wait(0.25)
		t += 0.25
	await _wait(0.6)


func _wait(sec: float) -> void:
	await main.get_tree().create_timer(sec, true, false, true).timeout


func go(room: String, spawn: String) -> void:
	for u in main.party:   # walking between areas: the downed get back up on 1 HP (short rest stand-in)
		if not u.alive:
			u.revive(1)
	await main.load_room(room, spawn)
	await _wait(0.5)
	say("entered %s (allies %d)" % [room, main.room.get_units().filter(func(u): return u.faction == "ally").size()])


## Fight whatever is hostile here, if anything; waits for the end.
func fight(what: String) -> void:
	await _wait(0.5)
	if main.mode != main.Mode.COMBAT:
		var foes: Array = main.room.get_units().filter(func(u): return u.alive and u.faction == "enemy")
		if foes.is_empty():
			say("%s: nobody hostile" % what)
			return
		main.start_combat()
	var t := 0.0
	while main.combat.active and t < 600.0:
		await _wait(0.5)
		t += 0.5
	say("%s: over, party %s, enemies left %d" % [what, main.party.map(func(u): return "%s %d/%d" % [u.unit_id, u.hp, u.max_hp]),
		main.room.get_units().filter(func(u): return u.alive and u.faction == "enemy").size()])
	await _wait(0.5)


## Click through the current conversation: buttons whose text contains a pick (in order of the list), else the first.
func talk_through(picks: Array) -> void:
	var n := 0
	while (Dialogue.active or main.mode == main.Mode.BUSY) and n < 80:
		n += 1
		await _wait(0.35)
		if not Dialogue.active:
			continue
		var buttons: Array = Dialogue._choices.get_children().filter(func(b): return not b.is_queued_for_deletion() and b is Button)
		if buttons.is_empty():
			continue
		var chosen: Button = buttons[0]
		var found := false
		for p in picks:
			for b in buttons:
				if not found and str(p).to_lower() in b.text.to_lower():
					chosen = b
					found = true
		chosen.pressed.emit()
	await _wait(0.4)


func talk_unit(unit_id: String, picks: Array) -> void:
	var us: Array = main.room.get_units().filter(func(u): return u.alive and u.unit_id == unit_id)
	if us.is_empty():
		say("talk %s: not here" % unit_id)
		return
	var u: Unit = us[0]
	main._talk(u)
	await _wait(0.3)
	await talk_through(picks)


func use_talk(node_name: String, picks: Array) -> void:
	for it in main.room._interactables.get_children().filter(func(c): return c is Interactable):
		if str(it.uid).ends_with(node_name):
			main.interact(it)
			await _wait(0.3)
			await talk_through(picks)
			return
	say("object %s: not here" % node_name)
