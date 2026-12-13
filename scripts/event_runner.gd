class_name EventRunner
extends Node
## RPG Maker-style events: data/events/<id>.json
##   {"trigger": "interact" | "enter" | "condition", "if": "<condition>", "once": false, "commands": [...]}
## interact  - on an interactable (InteractableSpawn "event") or a unit (UnitSpawn "event"): runs when clicked
## enter     - listed in a room's "events" (Room inspector) or on an EventTrigger marker: runs on arrival / walking in
## condition - listed in a room's "events": runs once its "if" holds while you're in that room (checked on
##             every flag change), and only once ("once" defaults to true for these)
## "once": true sets flag "event_done_<id>" and never runs again.
##
## Commands (each a Dictionary with "cmd"); they reuse the dialogue box, dialogue events and cutscene player:
##   {"cmd": "dialogue", "id": "<dialogue id>"}            {"cmd": "text", "text": "...", "speaker": "..."}
##   {"cmd": "choice", "text": "...", "options": [{"text": "...", "if": "<cond>", "commands": [...]}]}
##   {"cmd": "if", "cond": "<cond>", "then": [...], "else": [...]}
##   {"cmd": "set_flag", "flag": "f", "value": true}       {"cmd": "add_flag", "flag": "f", "amount": 1}
##   {"cmd": "give_item", "item": "id", "count": 1}       {"cmd": "take_item", "item": "id", "count": 1}
##   {"cmd": "give_gold", "amount": 10}                    {"cmd": "heal_party", "amount": "4d4+4"}
##   {"cmd": "combat", "group": "g", "surprise": false}    {"cmd": "cutscene", "id": "<cutscene id>"}
##   {"cmd": "sfx", "id": "<sfx id>"}                      {"cmd": "music", "id": "<music id>"}
##   {"cmd": "travel", "room": "r", "spawn": "s", "text": ""}
##   {"cmd": "wait", "seconds": 1.0}                       {"cmd": "fade_out", "time": 0.4} / {"cmd": "fade_in"}
##   {"cmd": "end_adventure", "title": "...", "text": "..."}
##   {"cmd": "quest_start", "quest": "<id>"}                {"cmd": "quest_advance", "quest": "<id>", "stage": ""}
##   {"cmd": "quest_complete", "quest": "<id>"}             {"cmd": "quest_fail", "quest": "<id>"}
##     (staged quests, data/quests/<id>.json; quest_advance with no stage finishes the current one)

const DIR := "res://data/events"
const COMMANDS := ["dialogue", "text", "choice", "if", "set_flag", "add_flag", "give_item", "take_item",
	"give_gold", "heal_party", "combat", "cutscene", "sfx", "music", "travel", "wait", "fade_out", "fade_in",
	"end_adventure", "quest_start", "quest_advance", "quest_complete", "quest_fail"]

signal event_finished(id: String)

var main
var running := ""
var _stop := false   # set by travel / combat / end_adventure: the rest of the list doesn't run


static func load_event(id: String) -> Dictionary:
	var path := "%s/%s.json" % [DIR, id]
	if id == "" or not FileAccess.file_exists(path):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


static func exists(id: String) -> bool:
	return id != "" and FileAccess.file_exists("%s/%s.json" % [DIR, id])


## Whether event `id` would run now (exists, not done if "once", its "if" holds).
func can_run(id: String) -> bool:
	var ev := load_event(id)
	if ev.is_empty() or running != "":
		return false
	if _once(id, ev) and GameState.get_flag("event_done_" + id):
		return false
	return str(ev.get("if", "")) == "" or Rules.eval(str(ev["if"]))


func _once(_id: String, ev: Dictionary) -> bool:
	return bool(ev.get("once", str(ev.get("trigger", "")) == "condition"))


## Runs event `id` from command index `from` (the editor's "Run from here"). Await it.
func run(id: String, from := 0) -> void:
	await run_data(load_event(id), id, from)


## Runs an event given as data (tests; `id` names it for "once" and event_finished).
func run_data(ev: Dictionary, id: String, from := 0) -> void:
	if ev.is_empty() or running != "":
		return
	running = id
	_stop = false
	if _once(id, ev):
		GameState.set_flag("event_done_" + id)
	main.mode = main.Mode.BUSY
	for u in main.party:
		u.stop()
	var cmds: Array = ev.get("commands", [])
	await run_list(cmds.slice(from))
	running = ""
	if main.mode == main.Mode.BUSY and not main.in_combat():
		main.mode = main.Mode.EXPLORE
	event_finished.emit(id)


func run_list(cmds: Array) -> void:
	for c in cmds:
		if _stop or not is_instance_valid(main):
			return
		if c is Dictionary:
			await _do(c)


func _do(c: Dictionary) -> void:
	match str(c.get("cmd", "")):
		"dialogue":
			main.mode = main.Mode.DIALOGUE
			Dialogue.start(str(c.get("id", "")))
			if Dialogue.active:
				await Dialogue.finished
			main.mode = main.Mode.BUSY
		"text":
			main.mode = main.Mode.DIALOGUE
			Dialogue.start_data({"start": "t", "nodes": {"t": {"speaker": str(c.get("speaker", "")), "text": str(c.get("text", ""))}}})
			await Dialogue.finished
			main.mode = main.Mode.BUSY
		"choice":
			var opts: Array = c.get("options", [])
			var choices: Array = []
			for i in opts.size():
				var o: Dictionary = opts[i]
				var ch := {"text": str(o.get("text", "")), "next": "", "_option": i}
				if str(o.get("if", "")) != "":
					ch["if"] = str(o["if"])
				choices.append(ch)
			main.mode = main.Mode.DIALOGUE
			Dialogue.last_choice = {}
			Dialogue.start_data({"start": "c", "nodes": {"c": {"speaker": str(c.get("speaker", "")), "text": str(c.get("text", "")), "choices": choices}}})
			await Dialogue.finished
			main.mode = main.Mode.BUSY
			var picked := int(Dialogue.last_choice.get("_option", -1))
			if picked >= 0 and picked < opts.size():
				await run_list(opts[picked].get("commands", []))
		"if":
			var ok := Rules.eval(str(c.get("cond", "")))
			await run_list(c.get("then", []) if ok else c.get("else", []))
		"set_flag":
			GameState.set_flag(str(c.get("flag", "")), c.get("value", true))
		"add_flag":
			GameState.add_flag(str(c.get("flag", "")), int(c.get("amount", 1)))
		"give_item":
			GameState.add_item(str(c.get("item", "")), int(c.get("count", 1)))
			main.hud.post("Got %s x%d." % [GameState.item_name(str(c.get("item", ""))), int(c.get("count", 1))])
		"take_item":
			GameState.remove_item(str(c.get("item", "")), int(c.get("count", 1)))
		"give_gold":
			GameState.add_item("gold", int(c.get("amount", 0)))
		"heal_party":
			await main._on_dialogue_event({"type": "heal_party", "amount": str(c.get("amount", "4d4+4"))})
		"combat":
			_stop = true
			main.mode = main.Mode.EXPLORE
			await main._on_dialogue_event({"type": "start_combat", "group": str(c.get("group", "")), "surprise": bool(c.get("surprise", false))})
		"cutscene":
			main.mode = main.Mode.EXPLORE
			await main.cutscenes.play(str(c.get("id", "")))
			main.mode = main.Mode.BUSY
		"sfx":
			Audio.sfx(str(c.get("id", "")))
		"music":
			Audio.music(str(c.get("id", "")))
		"travel":
			_stop = true
			var t := {"type": "travel", "room": str(c.get("room", GameState.current_room)), "spawn": str(c.get("spawn", "start"))}
			if str(c.get("text", "")) != "":
				t["text"] = str(c["text"])
			await main._on_dialogue_event(t)
		"wait":
			await main.get_tree().create_timer(float(c.get("seconds", 1.0))).timeout
		"fade_out":
			await main.hud.fade(true, float(c.get("time", 0.4)))
		"fade_in":
			await main.hud.fade(false, float(c.get("time", 0.4)))
		"end_adventure":
			_stop = true
			await main._on_dialogue_event({"type": "end_adventure", "title": str(c.get("title", "The End")), "text": str(c.get("text", ""))})
		"quest_start":
			QuestBook.start(GameState, str(c.get("quest", "")))
		"quest_advance":
			QuestBook.advance(GameState, str(c.get("quest", "")), str(c.get("stage", "")))
		"quest_complete":
			QuestBook.complete(GameState, str(c.get("quest", "")))
		"quest_fail":
			QuestBook.fail(GameState, str(c.get("quest", "")))
		var other:
			push_warning("Unknown event command '%s'" % other)
