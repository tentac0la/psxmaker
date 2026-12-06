class_name NoirStory
## The noir slice's talk and routine, built from NoirCase at runtime.
## Dialogue files with "generated": "<kind>" are stubs; Dialogue.start hands them to build() along with
## Dialogue.context ({"unit": the NPC talked to, "room": room id, "object": interactable name}).
## Events {"type": "noir", ...} from those dialogues come back through on_event().

const TIME_LINES := {
	0: "Grey light through the blinds. Morning.",
	1: "The afternoon drags.",
	2: "Evening. Radios through the walls.",
	3: "Night. The building creaks and settles.",
}


static func build(kind: String, stub: Dictionary, ctx: Dictionary) -> Dictionary:
	match kind:
		"noir_resident":
			var u = ctx.get("unit")
			return resident_talk(str(u.base.get("noir_resident", "")) if u else "")
		"noir_scene":
			return scene(str(ctx.get("room", "")))
		"noir_mailboxes":
			return mailboxes()
		"noir_note":
			return note()
		"noir_brood":
			return brood()
	return stub


static func _node(text: String, extra := {}) -> Dictionary:
	var n := {"speaker": "", "portrait": "#222222", "text": text}
	n.merge(extra, true)
	return n


static func _say(r: Dictionary, text: String, extra := {}) -> Dictionary:
	var n := {"speaker": str(r.get("name", "")), "portrait": "#5a5048", "text": text}
	n.merge(extra, true)
	return n


static func _leave() -> Dictionary:
	return {"text": "Leave.", "next": ""}


# --- People ------------------------------------------------------------------------------------------

static func resident_talk(rid: String) -> Dictionary:
	var r := NoirCase.by_id(rid)
	if r.is_empty():
		return {"start": "a", "nodes": {"a": _node("Nobody answers.")}}
	var c := NoirCase.the_case()
	var v := NoirCase.by_id(str(c["victim"]))
	var cu := NoirCase.by_id(str(c["culprit"]))
	var job := str(r["job"].get("name", "tenant"))
	var nodes := {}
	var choices: Array = []
	var met := "noir_met_" + rid
	nodes["start"] = _say(r, "%s. %s" % [r["name"], _greeting(r)], {"set": {met: true}, "choices": choices})
	# about themselves
	nodes["self"] = _say(r, "I'm a %s. Been in %s a while." % [job, _apt(str(r["home"]))], {"next": "self_read"})
	# passive checks: a skill speaks up on its own, no roll (skill + 6 against the difficulty)
	var tell := _flaw_tell(r)
	nodes["self_read"] = {"text": "", "check": {"skill": "read", "dc": 10, "passive": 6}, "success": "tell", "failure": "start"}
	nodes["tell"] = {"speaker": "READ PEOPLE", "portrait": "#6a4a8a", "text": tell if tell != "" else "Nothing there. Either they're straight, or they're good.", "next": "start"}
	choices.append({"text": "What do you do?", "next": "self"})
	# about the victim: relationship first
	var rel := ""
	for x in r.get("relations", []):
		if x["to"] == v["id"]:
			rel = "%s %s." % [r["first"], x["text"] + " " + v["first"]]
	nodes["victim"] = _say(r, (rel + " " if rel != "" else "") + _about_victim(r, v), {"next": "start"})
	choices.append({"text": "About %s..." % v["first"], "next": "victim"})
	# the witness: they saw something, but have to be talked into saying it
	if rid == str(c["witness"]):
		choices.append({"text": "You saw something that %s, didn't you?" % NoirCase.time_name(int(c["when"])),
			"if": "!noir_fact_seen and !noir_clammed_%s_%d" % [rid, NoirCase.time_slot()],
			"check": {"skill": "talk", "dc": 10}, "success": "saw", "partial": "saw", "failure": "clam"})
		nodes["saw"] = _say(r, "...All right. I saw %s at %s's door that %s. Didn't think anything of it then." %
			[cu["name"], v["first"], NoirCase.time_name(int(c["when"]))], {"set": {"noir_fact_seen": true}, "next": "start"})
		nodes["clam"] = _say(r, "I don't know anything. Come back some other time.",
			{"set": {"noir_clammed_%s_%d" % [rid, NoirCase.time_slot()]: true}, "next": "start"})
	# the super: gossip (the red herring), the sign-in book (its alibi), and where you call it in
	if str(r["job"].get("id", "")) == "super":
		var h := NoirCase.by_id(str(c["herring"]))
		choices.append({"text": "Anyone have trouble with %s?" % v["first"], "if": "!noir_fact_herring", "next": "gossip"})
		nodes["gossip"] = _say(r, "%s and %s had a real shouting match on the stairs, two days before. Whole floor heard it." %
			[h["name"], v["first"]], {"set": {"noir_fact_herring": true}, "next": "start"})
		choices.append({"text": "Can I see the sign-in book?", "if": "noir_fact_herring and !noir_fact_alibi", "next": "book"})
		nodes["book"] = _say(r, "Here. %s signed out for work that %s and didn't come back till morning." %
			[h["first"], NoirCase.time_name(int(c["when"]))], {"set": {"noir_fact_alibi": true}, "next": "start"})
		choices.append({"text": "I know who did it.", "if": _enough(), "next": "accuse"})
		nodes["accuse"] = _say(r, "Then say it. I'll call the precinct.", {"choices": _accuse_choices(rid)})
		_accuse_nodes(nodes)
	choices.append(_leave())
	return {"start": "start", "nodes": nodes}


static func _enough() -> String:
	return "(noir_fact_scene and noir_fact_seen) or (noir_fact_scene and noir_fact_record) or (noir_fact_seen and noir_fact_record)"


static func _accuse_choices(super_id: String) -> Array:
	var out: Array = []
	for p in NoirCase.residents():
		if p["id"] == str(NoirCase.the_case()["victim"]):
			continue
		out.append({"text": "It was %s." % p["name"], "next": "acc_" + str(p["id"])})
	out.append({"text": "Not yet.", "next": "start"})
	return out


static func _accuse_nodes(nodes: Dictionary) -> void:
	var c := NoirCase.the_case()
	var v := NoirCase.by_id(str(c["victim"]))
	for p in NoirCase.residents():
		var right: bool = str(p["id"]) == str(c["culprit"])
		var text := ("The precinct sends two detectives. %s doesn't last an hour in the interview room. It's done." % p["name"]) if right \
			else ("They haul %s in. Two days later they let them go, and the real killer of %s is still in the building." % [p["name"], v["name"]])
		nodes["acc_" + str(p["id"])] = _node(text, {"set": {"noir_solved": right, "noir_done": true},
			"event": {"type": "end_adventure", "title": "The Building", "text": text}})


static func _greeting(r: Dictionary) -> String:
	match str(r["flaw"].get("id", "")):
		"temper": return "What do you want?"
		"nosy": return "Oh, it's you. Come to ask about the business upstairs?"
		"drinker": return "Come in, come in. Don't mind the glasses."
		"coward": return "Is everything all right? I heard about... you know."
		"proud": return "I don't have long."
	return "Detective."


static func _flaw_tell(r: Dictionary) -> String:
	match str(r["flaw"].get("id", "")):
		"liar": return "They hold your eye a beat too long."
		"greedy": return "They glance at your wallet when you take out your notebook."
		"drinker": return "Their breath says rye."
		"temper": return "Their jaw is tight the whole time."
	return ""


static func _about_victim(r: Dictionary, v: Dictionary) -> String:
	if str(r["flaw"].get("id", "")) == "nosy":
		return "%s kept odd hours. People in and out." % v["first"]
	if str(r["motive"].get("id", "")) == "fear":
		return "I didn't know %s. Really." % v["first"]
	return "Terrible thing. %s kept to themselves, mostly." % v["first"]


static func _apt(room: String) -> String:
	return {"noir_apt_1a": "1A", "noir_apt_1b": "1B", "noir_apt_2a": "2A", "noir_apt_2b": "2B", "noir_lobby": "the basement flat"}.get(room, "the building")


# --- Places ------------------------------------------------------------------------------------------

static func scene(room: String) -> Dictionary:
	var c := NoirCase.the_case()
	if room != str(c["scene"]):
		return {"start": "a", "nodes": {"a": _node("Nothing out of place. Nothing you'd swear to.")}}
	var v := NoirCase.by_id(str(c["victim"]))
	return {"start": "a", "nodes": {
		"a": _node("%s's place. The police were here a day and called it an accident. The rug's been moved." % v["name"],
			{"next": "gut"}),
		"gut": {"text": "", "check": {"skill": "gut", "dc": 9, "passive": 6}, "success": "hunch", "failure": "look"},
		"hunch": {"speaker": "GUT", "portrait": "#8a6a2a", "text": "Nobody trips over a rug and lands like that.", "next": "look"},
		"look": _node("Where do you start?",
			{"choices": [{"text": "Go over the room properly.", "if": "!noir_fact_scene", "check": {"skill": "search", "dc": 6},
				"success": "found", "partial": "found", "failure": "missed"}, _leave()]}),
		"found": _node(NoirCase.facts()["scene"], {"set": {"noir_fact_scene": true}}),
		"missed": _node("You turn the place over and come up with dust. Maybe with fresh eyes."),
	}}


static func mailboxes() -> Dictionary:
	var c := NoirCase.the_case()
	var v := NoirCase.by_id(str(c["victim"]))
	return {"start": "a", "nodes": {
		"a": _node("Brass mailboxes, names on strips of tape. %s's box is stuffed; nobody's emptied it." % v["first"],
			{"choices": [{"text": "Go through %s's mail." % v["first"], "if": "!noir_fact_record", "check": {"skill": "search", "dc": 10},
				"success": "found", "partial": "found", "failure": "missed"}, _leave()]}),
		"found": _node(NoirCase.facts()["record"], {"set": {"noir_fact_record": true}}),
		"missed": _node("Bills and circulars. Someone could come down the stairs any second. Try again later.",
			{"set": {"noir_mail_tried": true}}),
	}}


static func note() -> Dictionary:
	var c := NoirCase.the_case()
	var v := NoirCase.by_id(str(c["victim"]))
	var sup: Dictionary = NoirCase.residents().filter(func(r): return str(r["job"].get("id", "")) == "super")[0]
	return {"start": "a", "nodes": {"a": _node(
		"A note pushed under your door, in the super's square hand: \"%s in %s was found dead yesterday. Police say accident. I don't buy it. Come see me in the lobby. %s\"" %
		[v["name"], _apt(str(c["scene"])), sup["first"]], {"set": {"noir_case_open": true}})}}


static func brood() -> Dictionary:
	var lines := ["The rain doesn't care who's guilty.", "Every window across the street is somebody's alibi.",
		"Somewhere below, a radio plays to an empty room.", "The city keeps its secrets the way you keep your bottle: close, and badly."]
	var line: String = lines[(NoirCase.day() * 4 + NoirCase.time_slot()) % lines.size()]
	return {"start": "a", "nodes": {"a": _node(line, {"event": {"type": "noir", "brood": true}})}}


# --- Events: time, needs, brooding -------------------------------------------------------------------

const NEEDS := {"noir_hunger": 1, "noir_caffeine": -1, "noir_nicotine": -1, "noir_fatigue": 1}   # drift per time slot


static func on_event(ev: Dictionary, main) -> void:
	var lead = main.leader()
	if ev.has("advance"):
		advance(main, int(ev["advance"]))
	if ev.has("need"):
		_need(main, lead, str(ev["need"]))
	if ev.get("sleep", false):
		var t := NoirCase.time_slot()
		GameState.set_flag("noir_day", NoirCase.day() + 1)
		GameState.set_flag("noir_time", 0)
		_drift(main, lead, 1 if t < 3 else 1)
		_put(lead, "noir_fatigue", 0)
		main.hud.post("You sleep. Day %d. %s" % [NoirCase.day(), TIME_LINES[0]])
		refresh_needs(lead)
	if ev.get("brood", false):
		main.cutscenes.play("noir_brood")
		lead.add_status("noir_sharp", 20)
		main.hud.post("Sharp: one step up for a while.")
		var hint := _hint()
		if hint != "":
			main.hud.post(hint)
		advance(main, 1)


static func advance(main, n: int) -> void:
	var lead = main.leader()
	for i in n:
		var t := NoirCase.time_slot() + 1
		if t > 3:
			t = 0
			GameState.set_flag("noir_day", NoirCase.day() + 1)
		GameState.set_flag("noir_time", t)
		_drift(main, lead, 1)
	main.hud.post(str(TIME_LINES[NoirCase.time_slot()]))
	refresh_needs(lead)


static func _drift(main, lead, steps: int) -> void:
	if lead == null or Rules.ruleset == null or not Rules.ruleset.has_method("set_meter"):
		return
	for id in NEEDS:
		_put(lead, id, _meter(lead, id) + int(NEEDS[id]) * steps)


static func _meter(u, id: String) -> int:
	return int(Rules.ruleset.meter(u, id))


static func _put(u, id: String, v: int) -> void:
	Rules.ruleset.set_meter(u, id, clampi(v, 0, 4))


## Needs -> statuses: hungry at 3+, jittery with no coffee or no smokes, worn out at fatigue 3+.
static func refresh_needs(u) -> void:
	if u == null or not Rules.ruleset.has_method("meter"):
		return
	var want := {"noir_hungry": _meter(u, "noir_hunger") >= 3, "noir_jittery": _meter(u, "noir_caffeine") <= 0 or _meter(u, "noir_nicotine") <= 0,
		"noir_worn": _meter(u, "noir_fatigue") >= 3}
	for st in want:
		var has: bool = u.statuses.any(func(s): return s["id"] == st)
		if want[st] and not has:
			u.add_status(st, 999)
		elif not want[st] and has:
			u.remove_status(st)


static func _need(main, lead, what: String) -> void:
	match what:
		"coffee":
			_put(lead, "noir_caffeine", 4)
			main.hud.post("Coffee: back to full.")
		"food":
			_put(lead, "noir_hunger", 0)
			main.hud.post("You eat standing at the counter.")
		"smoke":
			if GameState.inventory.get("noir_cigarettes", 0) > 0:
				_put(lead, "noir_nicotine", 4)
				main.hud.post("You light up.")
			else:
				main.hud.post("The pack's empty.")
	refresh_needs(lead)


## A nudge toward a clue not found yet (brooding's payoff).
static func _hint() -> String:
	var c := NoirCase.the_case()
	if not NoirCase.known("scene"):
		return "You think about %s's apartment. The police never look under things." % NoirCase.by_id(str(c["victim"]))["first"]
	if not NoirCase.known("record"):
		return "You think about the mailboxes downstairs. Nobody's touched the dead one's mail."
	if not NoirCase.known("seen"):
		var w := NoirCase.by_id(str(c["witness"]))
		return "You think about %s. They looked away too fast when you passed on the stairs." % w["name"]
	return ""


# --- Journal -----------------------------------------------------------------------------------------

static func journal() -> String:
	if not GameState.get_flag("noir_case_open"):
		return ""
	var c := NoirCase.the_case()
	var v := NoirCase.by_id(str(c["victim"]))
	var t := "[color=#e8d27a]The case[/color]  (day %d, %s)\n" % [NoirCase.day(), NoirCase.time_name()]
	t += "  %s, %s in %s, found dead. Police called it an accident.\n" % [v["name"], v["job"].get("name", ""), _apt(str(c["scene"]))]
	var f := NoirCase.facts()
	var any := false
	for id in ["scene", "seen", "record", "herring", "alibi"]:
		if NoirCase.known(id):
			t += "  - %s\n" % f[id]
			any = true
	if not any:
		t += "  - Nothing solid yet.\n"
	t += "\n[color=#e8d27a]People[/color]\n"
	for r in NoirCase.residents():
		if r["id"] == v["id"] or not GameState.get_flag("noir_met_" + str(r["id"])):
			continue
		t += "  %s, %s, %s.\n" % [r["name"], r["job"].get("name", ""), _apt(str(r["home"]))]
	if NoirCase.clue_count() >= 2:
		t += "\n  You have enough to make a call. The super has a phone.\n"
	return t + "\n"
