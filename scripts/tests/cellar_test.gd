class_name CellarTest
extends IsleTest
## The cellar one-shot ("The Cellar", docs/CELLAR.md), played by script:
##     godot --headless --path . --quit-after 90000 -- --adventure cellar --cellar-test
## The shipped rhyme is empty on purpose (the owner writes it), so this test injects its own neutral word list
## into the module in memory only (never into data/cellar_rhyme.json). d20s are forced where a branch must be
## taken, so the run is deterministic. Four runs, each from a fresh start of the adventure:
##   seal    loop 1: the easy and hard Intelligence checks, satiation of every word, binding Shemshime ("Sealed")
##   reset   loop 1: the tune spreads, the stone reacts, Martha succumbs, Shemshime manifests and wins; the Mentor resets
##   plan    loop 2: Plan 3 (clues for the lexicon, then a chosen reset) -> loop 3: Plan 1 fails -> Stress peaks, loop 4
##   doom    loop 4: Gloria's escape succeeds -> the Doomed Loop cutscene and its ending
## Prints "[cellar] PASS/FAIL ..." per check and "[cellar] RESULT fails=N".

const TEST_WORDS := ["testword", "otherword"]   # test-only words; the real ones belong to the owner
var fails := 0
var mod


func say(t: String) -> void:
	log.append(t)
	print("[cellar] " + t)


func ok(label: String, cond: bool, detail := "") -> void:
	if not cond:
		fails += 1
	say("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])


func f(n: String):
	return GameState.get_flag(n, 0)


func b(n: String) -> bool:
	return bool(GameState.get_flag(n, false))


func run(m) -> void:
	main = m
	Engine.time_scale = 6.0
	mod = Rules.modules.get("cellar")
	ok("module loaded", mod != null)
	if mod == null:
		say("RESULT fails=%d" % fails)
		return
	mod.rhyme["trigger_words"] = TEST_WORDS
	mod.rhyme["verses"]["verse_1"] = "a line with testword and otherword in it"
	await _wait(1.0)
	ok("Lu'un is the protagonist", GameState.player_def.get("name", "") == "Lu'un" and main.party.size() == 1, str(GameState.party_ids()))
	ok("Gail and Tomas are in the cellar", _here("cellar_gail") and _here("cellar_tomas") and _here("martha_scribe"))
	await seal_run()
	await restart()
	await reset_run()
	await plan_run()
	await doom_run()
	Dice.forced_d20 = 0
	say("RESULT fails=%d loop=%s Stress=%s mentor=%s ending=%s" % [fails, f("loop"), f("Stress"), f("mentor_infection"), main.last_card])
	main.get_tree().quit()


## -- --cellar-shots (needs a display): screenshots to user://cellar_<name>.png for a look, never into the repo.
func shot(name: String) -> void:
	if "--cellar-shots" in OS.get_cmdline_user_args():
		await _wait(0.6)
		main._screenshot("user://cellar_%s.png" % name)


func _here(uid: String) -> bool:
	return main.room.get_units().any(func(u): return u.alive and u.unit_id == uid)


## Fresh start of the adventure (as the title screen would).
func restart() -> void:
	GameState.reset("cellar")
	for u in main.party:
		if not u.alive:
			u.revive(1)
		u.heal(u.max_hp)
	await main.load_room("5e_cellar", "start")
	await _wait(0.5)
	await talk_through([])        # the loop 1 intro line
	await gloria(["thanks"])


func gloria(picks: Array) -> void:
	await _wait(0.5)
	await talk_through(picks)


## Press the button containing `sub` (waits for one, clicking [Continue] on the way); false if it never shows.
func press(sub: String, click := true) -> bool:
	for i in 80:
		await _wait(0.25)
		if not Dialogue.active:
			continue
		var buttons: Array = Dialogue._choices.get_children().filter(func(bt): return not bt.is_queued_for_deletion() and bt is Button)
		for bt in buttons:
			if sub.to_lower() in bt.text.to_lower():
				if click:
					bt.pressed.emit()
				return true
		if buttons.size() == 1 and "[Continue]" in buttons[0].text and sub != "Continue":
			buttons[0].pressed.emit()
	say("no button '%s' (have %s)" % [sub, Dialogue._choices.get_children().map(func(b): return b.text.left(30)) if Dialogue.active else "closed"])
	return false


func notebook() -> void:
	await use_talk_open("Notebook")


func use_talk_open(node_name: String) -> void:
	for it in main.room._interactables.get_children().filter(func(c): return c is Interactable):
		if str(it.uid).ends_with(node_name):
			main.interact(it)
			await _wait(0.3)
			return
	say("object %s: not here" % node_name)


func close() -> void:
	await talk_through(["Close", "Leave", "Never mind", "Back"])


func seal_run() -> void:
	say("--- seal (loop 1)")
	await talk_through([])            # intro line
	await gloria(["thanks"])
	await shot("room")
	main._talk(main.room.get_units().filter(func(u): return u.unit_id == "cellar_gail")[0])
	await shot("talk")
	await talk_through(["Leave"])
	Dice.forced_d20 = 20
	await notebook()
	await press("how the rhyme travels")
	await press("Close the notebook", false)   # back at the menu
	await _wait(0.5)
	ok("easy check: other languages are safe", b("languages_safe"))
	await press("what a word actually is")
	await press("Close the notebook", false)
	await _wait(0.5)
	ok("hard check: words open", b("cellar_words_open"))
	for w in TEST_WORDS.size():
		await press("Work on")
		for r in 3:
			await press("Say it again")
		await press("Let the meaning go")
		await press("Close the notebook", false)
		say("word %d: word=%s sat=%s imm1=%s imm2=%s lu=%s" % [w, f("cellar_word"), f("cellar_satiation"), f("immune_1"), f("immune_2"), f("lu_un_infection")])
	await _wait(0.5)
	ok("immune to every word", b("immune_all") and b("immune_1") and b("immune_2"), "lu_un %s" % f("lu_un_infection"))
	ok("satiation stayed under the edge", not b("cellar_over_edge"))
	await press("Look at Shemshime")
	await talk_through([])
	await _wait(2.0)
	ok("ending: Sealed", main.last_card == "Sealed" and b("adventure_complete_cellar"), main.last_card)
	ok("no Mentor infection on the seal path", int(f("mentor_infection")) == 0)


func reset_run() -> void:
	say("--- reset (loop 1)")
	Dice.forced_d20 = 0
	await talk_unit("martha_scribe", ["Introduce"])      # the owner's martha1a
	main.leader().global_position = Vector3(4.0, 0, -4.0)   # stand by Gail, next to the stone
	await talk_unit("cellar_gail", ["caught Martha's tune"])
	ok("the stone reacted (Mentor infected a little)", int(f("mentor_infection")) > 0, "mentor %s" % f("mentor_infection"))
	main.leader().global_position = Vector3(0, 0, -5.0)
	await talk_unit("martha_scribe", ["what she's humming"])   # cellar_martha (redirect), tune: words aloud again
	for i in 20:
		if main.mode == main.Mode.COMBAT:
			await shot("fight")
			break
		if Dialogue.active:   # Shemshime's line; its end starts the fight
			await press("Continue")
		await _wait(0.5)
	ok("Shemshime manifests and fights", main.mode == main.Mode.COMBAT and _here("shemshime"), "mode %s deaths %s units %s" % [main.mode, f("cellar_deaths"), main.room.get_units().map(func(u): return u.unit_id)])
	ok("infection spread", int(f("cellar_infection")) >= 4, "cellar %s" % f("cellar_infection"))
	ok("Martha succumbed first", b("cellar_lost_martha_scribe") and int(f("cellar_deaths")) == 1)
	for u in main.party:             # Lu'un falls
		u.take_damage(999)
	main.combat._check_end()
	for i in 40:
		await _wait(0.5)
		if Dialogue.active:
			break
	await talk_through([])           # the Mentor's reset lines
	await _wait(2.0)
	ok("reset: loop 2, Stress 1", int(f("loop")) == 2 and int(f("Stress")) == 1, "loop %s Stress %s" % [f("loop"), f("Stress")])
	ok("reset: per-loop flags cleared, notes kept", int(f("cellar_infection")) == 0 and b("note_spread") and int(f("mentor_infection")) > 0)
	ok("reset: Martha is back", _here("martha_scribe"))
	await gloria(["thanks"])


func plan_run() -> void:
	say("--- plan 3 (loop 2), plan 1 failure (loop 3)")
	await talk_unit("cellar_gail", ["word list", "Leave"])
	await talk_unit("cellar_tomas", ["music box", "Leave"])
	ok("lexicon notes gathered", int(f("lexicon_notes")) >= 2, str(f("lexicon_notes")))
	await notebook()
	await talk_through(["plans page", "Plan 3", "Ask the Mentor to reset"])
	await _wait(2.0)
	await talk_through([])           # reset lines
	await _wait(1.0)
	ok("plan 3 won: loop 3 without new Stress", int(f("loop")) == 3 and int(f("Stress")) == 1, "loop %s Stress %s" % [f("loop"), f("Stress")])
	await gloria(["thanks"])
	# loop 3: find the last verse in Martha's copybook, then try Plan 1 and fail
	await talk_unit("martha_scribe", ["Introduce"])
	Dice.forced_d20 = 20
	await talk_unit("martha_scribe", ["how the rhyme ends", "copybook", "Leave"])
	ok("final verse found", b("note_final_verse"))
	Dice.forced_d20 = 1
	await notebook()
	await press("plans page")
	await press("millstone ending")
	await press("Speak the millstone")
	Dice.forced_d20 = 20
	await press("Escape")   # through the failure, the Mentor's reset and into Gloria's loop 4 conversation
	ok("plan 1 failed in loop 3: Stress peaks, loop 4", int(f("loop")) == 4 and int(f("Stress")) >= 5 and b("plan_millstone_tried"),
		"loop %s Stress %s" % [f("loop"), f("Stress")])


func doom_run() -> void:
	say("--- escape (loop 4)")
	for i in 40:
		await _wait(0.5)
		if main.last_card != "" and main.last_card != "Sealed":
			break
		if Dialogue.active:
			await talk_through([])
	ok("ending: the Doomed Loop", main.last_card == "The Doomed Loop", main.last_card)
