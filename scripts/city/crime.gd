class_name CityCrime
extends Node
## Crime and jail (data/city_life.json "crime"; docs/SILK_CITY_SYSTEMS.md). Per city (keyed by adventure id):
##   rooms_prefix   rooms that belong to the city ("sc_")
##   outside        city rooms outside the walls (guards there don't hunt the party)
##   guard_units    unit ids that are guards (they arrest, and turn hostile on sight after an escape)
##   guards         how many guards converge on an incident; guard_unit: the unit they are
##   standing       {faction id: change} on an incident (city standing; reusable reputation hook)
##   jail_room, cell_spawn, yard_spawn   where surrender sends the party, and where an escape puts it
##   arrest_dialogue  surrender or resist (events "city_surrender" / "city_resist")
##   flags          {wanted, jailed, escaped}: condition flags mirrored from the saved state
## Flow: attacking a non-hostile person in a city room (main.explore_ability_on) starts an incident: standing
## drops, the "wanted" flag goes up (city quests with fail_if on it fail), guards appear round the party and the
## arrest dialogue plays. Surrender confiscates the bag and gold and sends the party to the jail cell; resist
## is a fight. The jail's routes out (lockpick, bribe, the cat gap: dialogue checks through the ruleset) fire
## "city_escape"; the evidence chest fires "city_recover". After an escape the guards attack on sight in the
## walled rooms. State lives in GameState.crime (saved; SAVE_VERSION 7).
## Hooks for other systems (worldgen reputation): incident(city, victims), is_wanted(city), standing(city),
## clear(city).

var main
var data: Dictionary = {}
var incidents := 0   # tests


func _ready() -> void:
	data = GameState.load_json("res://data/city_life.json").get("crime", {})


func city_for_room(room_id: String) -> String:
	for cid in data:
		if str(cid).begins_with("_"):
			continue
		var c: Dictionary = data[cid]
		if room_id.begins_with(str(c.get("rooms_prefix", "@none"))):
			return str(cid)
	return ""


func cfg(city: String) -> Dictionary:
	return data.get(city, {})


func state(city: String) -> Dictionary:
	if not GameState.crime.has(city):
		GameState.crime[city] = {"wanted": false, "jailed": false, "escaped": false, "confiscated": {"items": {}, "gold": 0}}
	return GameState.crime[city]


func is_wanted(city: String) -> bool:
	return bool(state(city).get("wanted", false))


## The city's standing (the first faction in its "standing" table).
func standing(city: String) -> int:
	var st: Dictionary = cfg(city).get("standing", {})
	return Factions.affinity(str(st.keys()[0])) if not st.is_empty() else 0


func _put(city: String, key: String, v: bool) -> void:
	state(city)[key] = v
	var f := str(cfg(city).get("flags", {}).get(key, ""))
	if f != "":
		GameState.set_flag(f, v)


## Called by main before provoked people turn on the party. Returns true when it became an incident (the
## arrest sequence handles the rest).
func on_provoked(victims: Array) -> bool:
	if main == null or main.room == null:
		return false
	var city := city_for_room(main.room.room_id)
	if city == "" or bool(state(city).get("jailed", false)):
		return false
	var innocent := victims.filter(func(u): return u is Unit and u.faction == "neutral")
	if innocent.is_empty():
		return false
	if bool(state(city).get("escaped", false)):
		return false   # already fugitives: an ordinary fight
	await incident(city, innocent)
	return true


## An incident: standing loss, wanted, guards converge, the arrest dialogue.
func incident(city: String, victims: Array) -> void:
	var c := cfg(city)
	incidents += 1
	for fid in c.get("standing", {}):
		Factions.add(str(fid), int(c["standing"][fid]))
	_put(city, "wanted", true)
	if main == null or main.room == null:
		return
	var lead = main.leader()
	var n := int(c.get("guards", 3))
	var have: Array = main.room.get_units().filter(func(u): return u.alive and u.unit_id in c.get("guard_units", []))
	for i in maxi(0, n - have.size()):
		var a := TAU * float(i) / float(maxi(1, n)) + 0.3
		var g := spawn_guard(city, lead.global_position + Vector3(cos(a), 0, sin(a)) * 4.5)
		if g:
			have.append(g)
	for g in have:
		if g.faction == "neutral":
			g.stop()
			g.follow_path(main.nav_path(g.global_position, lead.global_position + (g.global_position - lead.global_position).normalized() * 1.6))
	main.city.barks.bark_now("guard", "arrest")
	var dlg := str(c.get("arrest_dialogue", ""))
	if dlg != "":
		main.queue_dialogue(dlg)


## A guard unit placed in the current room (not saved: it belongs to this incident).
func spawn_guard(city: String, at: Vector3) -> Unit:
	var uid := str(cfg(city).get("guard_unit", ""))
	var udef: Dictionary = GameState.units_db.get(uid, {})
	if udef.is_empty():
		return null
	var u := Unit.new()
	u.setup(uid, udef)
	u.uid = "_incident_guard_%d" % randi()
	u.faction = "neutral"
	u.ai_role = str(udef.get("role", "aggressive"))
	u.allegiance = str(udef.get("allegiance", ""))
	u.group_tag = "city_watch"
	u.recalc_stats()
	u.hp = u.max_hp
	main.room._units.add_child(u)
	var map: RID = main.room.get_world_3d().navigation_map
	u.global_position = NavigationServer3D.map_get_closest_point(map, at)
	u.snap_to_ground(2.0)
	u.died.connect(main._on_unit_died)
	u.set_meta("wander", 0.0)
	u.set_meta("home", u.global_position)
	return u


## Dialogue events "city_surrender", "city_resist", "city_escape", "city_recover". True = handled.
func dialogue_event(ev: Dictionary) -> bool:
	var city := city_for_room(main.room.room_id) if main.room else ""
	if city == "":
		city = str(ev.get("city", ""))
	match str(ev.get("type", "")):
		"city_surrender":
			await surrender(city)
		"city_resist":
			resist(city)
		"city_escape":
			await escape(city)
		"city_recover":
			recover(city)
		_:
			return false
	return true


func surrender(city: String) -> void:
	var c := cfg(city)
	var conf: Dictionary = state(city)["confiscated"]
	for k in GameState.inventory.keys():
		conf["items"][k] = int(conf["items"].get(k, 0)) + int(GameState.inventory[k])
	GameState.inventory.clear()
	conf["gold"] = int(conf.get("gold", 0)) + GameState.gold
	GameState.gold = 0
	GameState.inventory_changed.emit()
	_put(city, "jailed", true)
	await main.load_room(str(c.get("jail_room", "")), str(c.get("cell_spawn", "cell")))


func resist(city: String) -> void:
	var c := cfg(city)
	for u in main.room.get_units():
		if u.alive and u.faction == "neutral" and (u.unit_id in c.get("guard_units", []) or u.group_tag == "city_watch"):
			main._turn_hostile(u)
	if main.room.get_units().any(func(e): return e.faction == "enemy" and e.alive):
		main.start_combat([])


func escape(city: String) -> void:
	_put(city, "jailed", false)
	_put(city, "escaped", true)
	main.city.barks.bark_now("guard", "escape")
	await main.load_room(str(cfg(city).get("jail_room", "")), str(cfg(city).get("yard_spawn", "yard")))


## The evidence chest: the confiscated bag and gold come back.
func recover(city: String) -> void:
	var conf: Dictionary = state(city)["confiscated"]
	for k in conf.get("items", {}):
		GameState.add_item(str(k), int(conf["items"][k]))
	GameState.gold += int(conf.get("gold", 0))
	state(city)["confiscated"] = {"items": {}, "gold": 0}
	GameState.inventory_changed.emit()


## Wipes a city's record (a pardon, or a new game hook).
func clear(city: String) -> void:
	for k in ["wanted", "jailed", "escaped"]:
		_put(city, k, false)


## After every room load: fugitives are attacked on sight by guards inside the walls.
func room_loaded(room_id: String) -> void:
	var city := city_for_room(room_id)
	if city == "":
		return
	var c := cfg(city)
	for k in ["wanted", "jailed", "escaped"]:   # keep the condition flags in step with the saved state
		var f := str(c.get("flags", {}).get(k, ""))
		if f != "" and bool(GameState.get_flag(f, false)) != bool(state(city).get(k, false)):
			GameState.set_flag(f, bool(state(city).get(k, false)))
	if not (is_wanted(city) and bool(state(city).get("escaped", false))) or room_id in c.get("outside", []) or room_id == str(c.get("jail_room", "")):
		return
	for u in main.room.get_units():
		if u.alive and u.faction == "neutral" and u.unit_id in c.get("guard_units", []):
			u.faction = "enemy"
			u.recalc_stats()
