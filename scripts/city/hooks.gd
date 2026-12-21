class_name CityHooks
extends Node
## Main quest hook points (data/city_life.json "main_hooks"; docs/SILK_CITY_SYSTEMS.md, part 7). One per
## worksheet row with a "Main quest path". Each names a room, a condition (`if`, usually a quest stage) and a
## dialogue (data/dialogue/sc_hook_<NNN>.json, placeholder text that sets the quest's progress flags).
##   "unit": <unit id>  talking to that unit plays the hook instead of its own dialogue while `if` holds;
##   otherwise          the hook plays once per quest stage when the party is in the room (within 3 m of
##                      "at": [x, z] when given) while `if` holds.
## "Once per stage" = the flag sc_hook_<NNN>_seen holds the stage key it last played at.

var main
var hooks: Array = []
var played := 0   # tests
var _t := 0.0


func _ready() -> void:
	hooks = GameState.load_json("res://data/city_life.json").get("main_hooks", {}).get("hooks", [])


func _key() -> int:
	return int(GameState.get_flag("quest_sc_main_a", 0)) * 1000 + int(GameState.get_flag("quest_sc_main_b", 0))


func _seen_flag(h: Dictionary) -> String:
	return "sc_hook_%s_seen" % str(h["id"]).trim_prefix("SC-")


## main._talk asks first: true = the hook dialogue plays instead.
func talk(npc) -> bool:
	for h in hooks:
		if str(h.get("unit", "")) == npc.unit_id and Rules.eval(str(h["if"])):
			_play(h, {"unit": npc, "room": main.room.room_id})
			return true
	return false


func _play(h: Dictionary, ctx: Dictionary) -> void:
	played += 1
	GameState.set_flag(_seen_flag(h), _key())
	main.mode = main.Mode.DIALOGUE
	for u in main.party:
		u.stop()
	Dialogue.context = ctx
	Dialogue.start(str(h["dialogue"]))


func tick(delta: float) -> void:
	_t -= delta
	if _t > 0.0 or main == null or main.room == null or not main.exploring() or Dialogue.active:
		return
	_t = 0.5
	var lead = main.leader()
	for h in hooks:
		if str(h.get("unit", "")) != "" or str(h.get("room", "")) != main.room.room_id:
			continue
		if int(GameState.get_flag(_seen_flag(h), -1)) == _key() or not Rules.eval(str(h["if"])):
			continue
		if h.has("at") and lead and Vector2(lead.global_position.x - float(h["at"][0]), lead.global_position.z - float(h["at"][1])).length() > 3.0:
			continue
		_play(h, {"room": main.room.room_id, "object": "hook " + str(h["id"])})
		return
