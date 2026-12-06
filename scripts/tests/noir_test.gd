class_name NoirTest
extends IsleTest
## The noir slice, played headless:
##     godot --headless --path . --quit-after 400000 -- --adventure noir_case --noir-test
## First checks the generator over 40 seeds (distinct roles, a findable witness, names in the clues), then plays
## this game's case: the note, the super (gossip + sign-in book), the scene, the mailboxes, the witness (coming
## back at another time of day if they clam up), needs and brooding, and the accusation. Dice are real; checks are
## retried as the game allows. Prints "[noir] ..." and "[noir] RESULT fails=N solved=..."

var fails := 0


func say(t: String) -> void:
	log.append(t)
	print("[noir] " + t)


func ok(label: String, cond: bool, detail := "") -> void:
	if not cond:
		fails += 1
	say("%s %s %s" % ["PASS" if cond else "FAIL", label, detail])


func resident_unit(rid: String) -> Unit:
	for u in main.room.get_units():
		if u.alive and str(u.base.get("noir_resident", "")) == rid:
			return u
	return null


func talk_res(rid: String, picks: Array) -> bool:
	var u := resident_unit(rid)
	if u == null:
		return false
	main._talk(u)
	await _wait(0.3)
	await talk_through(picks + ["Leave"])
	return true


func run(m) -> void:
	main = m
	Engine.time_scale = 6.0
	await _wait(1.0)
	# --- the generator over many seeds
	var bad := 0
	for sd in range(1, 41):
		var ppl := NoirCase.generate(sd)
		var c := NoirCase.make_case(ppl, sd)
		var ids := [c["victim"], c["culprit"], c["witness"]]
		var w: Dictionary = ppl.filter(func(r): return r["id"] == c["witness"])[0]
		var v: Dictionary = ppl.filter(func(r): return r["id"] == c["victim"])[0]
		if ids.size() != 3 or c["victim"] == c["culprit"] or c["witness"] in [c["victim"], c["culprit"]] \
				or w["job"].get("out", []).size() >= 4 or str(v["job"].get("id", "")) == "super" or not str(c["record"]).contains(" ") \
				or ppl.map(func(r): return r["name"]).filter(func(n): return n.contains("{")).size() > 0:
			bad += 1
	ok("40 seeds make sound cases", bad == 0, "bad=%d" % bad)
	# --- checks on a line, no choice: passive (no roll) both ways, and a rolled one that always branches
	Dialogue.start_data({"start": "g", "nodes": {"g": {"text": "", "check": {"skill": "notice", "dc": 0, "passive": 6}, "success": "y", "failure": "n"},
		"y": {"text": "y", "set": {"t_pass": true}}, "n": {"text": "n", "set": {"t_fail": true}}}})
	await talk_through([])
	Dialogue.start_data({"start": "g", "nodes": {"g": {"text": "", "check": {"skill": "notice", "dc": 99, "passive": 6}, "success": "y", "next": "n"},
		"y": {"text": "y", "set": {"t_pass2": true}}, "n": {"text": "n", "set": {"t_fail2": true}}}})
	await talk_through([])
	ok("passive line checks", GameState.get_flag("t_pass") and GameState.get_flag("t_fail2") and not GameState.get_flag("t_pass2"))
	Dialogue.start_data({"start": "g", "nodes": {"g": {"text": "You notice...", "check": {"skill": "notice", "dc": 10}, "success": "y", "failure": "n"},
		"y": {"text": "y", "set": {"t_roll": true}}, "n": {"text": "n", "set": {"t_roll": true}}}})
	await talk_through([])
	ok("a rolled line check branches", GameState.get_flag("t_roll"))
	ok("noir rules active", Rules.ruleset.has_method("set_meter") and str(Rules.ruleset.system_id()) == "noir", str(Rules.ruleset.system_id()))
	var c := NoirCase.the_case()
	var cu := NoirCase.by_id(str(c["culprit"]))
	say("case: victim %s, culprit %s, witness %s, herring %s, scene %s" % [NoirCase.by_id(str(c["victim"]))["name"], cu["name"],
		NoirCase.by_id(str(c["witness"]))["name"], NoirCase.by_id(str(c["herring"]))["name"], c["scene"]])
	# --- your apartment: the note opens the case; needs
	await use_talk("Note", [])
	ok("the note opens the case", GameState.get_flag("noir_case_open"))
	ok("journal shows the case", NoirStory.journal().contains("found dead"))
	var lead: Unit = main.leader()
	var rs = Rules.ruleset
	ok("skill = attribute + trained", rs.unit_mod(lead, "search") == rs.stat_value(lead, "head") + (1 if "search" in lead.proficient_skills else 0),
		"%d vs head %d" % [rs.unit_mod(lead, "search"), rs.stat_value(lead, "head")])
	var nat_ok := true
	for i in 300:
		var r: Dictionary = rs.roll_model(-20, 10)
		if int(r["raw"]) == 12 and rs.result_of_roll(r) != "success":
			nat_ok = false
	var r2: Dictionary = rs.roll_model(40, 10)
	ok("2d6: 12 always succeeds, 2 always fails", nat_ok and (int(r2["raw"]) != 2 or rs.result_of_roll(r2) == "fail"))
	rs.set_meter(lead, "noir_morale", 1)
	ok("morale readable by conditions", Rules.eval("meter_noir_morale_pct < 0.5"), str(GameState.flags.get("meter_noir_morale_pct")))
	rs.set_meter(lead, "noir_morale", 4)
	ok("skill cap is the attribute", rs.rank_cap(lead, "talk") == rs.stat_value(lead, "heart"))
	NoirStory.advance(main, 3)
	ok("time moved to night", NoirCase.time_slot() == 3, NoirCase.time_name())
	ok("coffee ran low", Rules.ruleset.meter(lead, "noir_caffeine") <= 0, str(Rules.ruleset.meter(lead, "noir_caffeine")))
	ok("jittery without coffee", lead.statuses.any(func(s): return s["id"] == "noir_jittery"))
	await use_talk("CoffeePot", ["Pour"])
	await use_talk("Ashtray", ["Light"])
	ok("coffee and a smoke fix it", not lead.statuses.any(func(s): return s["id"] == "noir_jittery"), str(lead.statuses))
	await use_talk("BedRest", ["Sleep"])
	ok("sleep: morning of day 2", NoirCase.time_slot() == 0 and NoirCase.day() == 2, "%d/%d" % [NoirCase.day(), NoirCase.time_slot()])
	await use_talk("Window", [])
	await _wait(4.0)
	ok("brooding: Sharp and time passes", lead.statuses.any(func(s): return s["id"] == "noir_sharp") and NoirCase.time_slot() == 1)
	# --- the lobby: the super
	await go("noir_lobby", "start")
	var sup: Dictionary = NoirCase.residents().filter(func(r): return str(r["job"].get("id", "")) == "super")[0]
	await talk_res(str(sup["id"]), ["Anyone have trouble"])
	await talk_res(str(sup["id"]), ["sign-in book"])
	ok("gossip and alibi", NoirCase.known("herring") and NoirCase.known("alibi"))
	for i in 8:
		if NoirCase.known("record"):
			break
		await use_talk("Mailboxes", ["Go through"])
	ok("the record clue", NoirCase.known("record"))
	# --- the scene
	await go(str(c["scene"]), "from_hall")
	for i in 8:
		if NoirCase.known("scene"):
			break
		await use_talk("Search", ["Go over"])
	ok("the scene clue", NoirCase.known("scene"))
	# --- the witness: find them at home, ask; come back another time if they clam up
	var w := NoirCase.by_id(str(c["witness"]))
	for i in 12:
		if NoirCase.known("seen"):
			break
		await go(str(w["home"]), "from_hall" if str(w["home"]) != "noir_lobby" else "start")
		if not await talk_res(str(w["id"]), ["You saw something"]):
			say("witness out (%s)" % NoirCase.time_name())
		if not NoirCase.known("seen"):
			NoirStory.advance(main, 1)
	ok("the witness talks", NoirCase.known("seen"))
	ok("journal lists the facts and people", NoirStory.journal().contains(str(w["last"])) and NoirStory.journal().contains("make a call"))
	# --- the accusation
	while not NoirCase.is_home(sup):
		NoirStory.advance(main, 1)
	await go("noir_lobby", "start")
	await talk_res(str(sup["id"]), ["I know who did it", "It was %s" % cu["name"]])
	await _wait(3.0)
	ok("accusing the culprit solves it", GameState.get_flag("noir_solved") and GameState.get_flag("noir_done"))
	say("RESULT fails=%d solved=%s day=%d" % [fails, GameState.get_flag("noir_solved"), NoirCase.day()])
	main.get_tree().quit()
