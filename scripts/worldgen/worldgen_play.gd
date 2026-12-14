class_name WorldgenPlay
## The playable layer of a generated campaign, written by CampaignGen.write() as ordinary data
## (docs/WORLDGEN_GUIDE.md "Playing a generated world"):
##   start   the adventure begins at the roadside camp (rooms/camp.tscn) with the creator's character, no demo
##           party; adventures.json "start_event" (data/events/gen_<id>_start.json) gives the first hook (quest
##           gen_<id>_hook: reach the start settlement) and "extra_exits" adds a road from the camp to the map.
## Text comes from the line banks (WorldgenLines); generated files are named gen_<id>_* and replaced on regenerate.

const EVENTS := "res://data/events"
const UNITS := "res://data/units.json"
const DIALOGUE := "res://data/dialogue"
const CAMP_ROOM := "camp"
const CAMP_SPAWN := "seat_1"
const CAMP_EXIT := [0.0, 5.4]   # where the road out of the camp is (the camp's fire is at the origin)


## Removes this campaign's earlier generated events and dialogues.
static func clear_files(id: String) -> void:
	for dir in [EVENTS, DIALOGUE]:
		for f in DirAccess.get_files_at(dir):
			if f.begins_with("gen_%s_" % id) and f.ends_with(".json"):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(dir + "/" + f))


static func _town_name(camp: Dictionary, tid: String) -> String:
	return str(camp.get("towns", {}).get(tid, {}).get("name", tid))


## Fills the adventures.json entry: start at the camp, the creator's character only, the first hook.
static func adventure(camp: Dictionary, id: String, adv: Dictionary) -> void:
	var start_tid := str(camp.get("start", {}).get("town", ""))
	adv["room"] = CAMP_ROOM
	adv["spawn"] = CAMP_SPAWN
	# Never the demo party: the player's character plus the generated companions who start with them.
	var ppl: Dictionary = camp.get("people", {})
	var starters: Array = ppl.keys().filter(func(pid): return ppl[pid].get("starts_with_party", false)).map(func(pid): return WorldgenPeople.unit_id(id, pid))
	adv["companions"] = starters
	adv["roster"] = starters.duplicate()
	adv["inventory"] = {"healing_potion": 2}
	adv["rooms"] = [CAMP_ROOM] + adv.get("rooms", [])
	adv["start_event"] = "gen_%s_start" % id
	adv["extra_exits"] = {CAMP_ROOM: [{"pos": CAMP_EXIT, "radius": 1.2, "to_room": "@world_map", "to_spawn": "at_" + start_tid,
		"label": _town_name(camp, start_tid)}]}
	var slots := {"town": _town_name(camp, start_tid), "region": str(camp.get("regions", {}).get(str(camp.get("start", {}).get("region", "")), {}).get("name", ""))}
	CampaignGen._write_json("%s/gen_%s_start.json" % [EVENTS, id], {"trigger": "interact", "once": true, "generated": id,
		"_doc": "Generated (scripts/worldgen/worldgen_play.gd): the opening hook at the camp. Edit the line in data/worldgen/lines.json 'hook' or here.",
		"commands": [
			{"cmd": "text", "text": WorldgenLines.pick("hook", "*", id + "_hook", slots, "→ %s" % slots["town"])},
			{"cmd": "set_flag", "flag": "quest_gen_%s_hook" % id, "value": 1}]})


## Writes every generated person into data/units.json as gen_<id>_<person> (replacing this campaign's earlier ones).
static func units(camp: Dictionary, id: String) -> void:
	var uj := CampaignGen._read(UNITS)
	for k in uj.keys():
		if str(k).begins_with("gen_%s_" % id):
			uj.erase(k)
	var base := uj.duplicate()
	var ppl: Dictionary = camp.get("people", {})
	for pid in ppl:
		var fid := str(ppl[pid].get("faction", ""))
		uj[WorldgenPeople.unit_id(id, pid)] = WorldgenPeople.unit_def(id, pid, ppl[pid], base, CampaignGen.faction_id(id, fid) if fid != "" else "")
	CampaignGen._write_json(UNITS, uj)


## Adds the generated quests: the hook (reach the start settlement).
static func quests(camp: Dictionary, id: String, qj: Dictionary) -> void:
	var start_tid := str(camp.get("start", {}).get("town", ""))
	var town := _town_name(camp, start_tid)
	var flag := "quest_gen_%s_hook" % id
	qj["gen_%s_hook" % id] = {"name": town, "flag": flag, "generated": id,
		"stages": {"1": WorldgenLines.pick("quest_stage_1", "*", id + "_hook1", {"town": town, "place": town}, "go to %s: the road from the camp" % town),
			"99": WorldgenLines.pick("quest_stage_99", "*", id + "_hook99", {"town": town, "place": town})},
		"auto": [{"when": "%s == 1 and visited_%s" % [flag, CampaignGen.town_room(id, start_tid)], "stage": 99}]}
