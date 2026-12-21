class_name Barks
extends Node
## Barks: a short floating line over a person or a crowd sprite when the party passes near (data/barks.json).
## Owned by CityLife (scripts/city/city_life.gd), which main adds once.
##
## Who barks: every unit whose unit id is in barks.json "speakers" (-> a worksheet ID such as "SC-005") or
## "roles" (-> a role pool such as "guard"), any neutral unit with a pool under its own unit id, and the people
## of every CrowdSpawn whose `bark` field names a pool. Cats (scripts/city/cats.gd) bark through say_over().
## Which line: the "situations" list, in order; the first situation whose condition holds (Rules.eval; the
## special conditions "cat_nearby" and "" = always) and whose pool has a line wins. A speaker's own pool is tried
## before its role pool, and crowd pools fall back to "fallback_pool". Lines that are "" are skipped.
## Cooldowns ("cooldown" per speaker, "room_cooldown" between any two barks), "range" (metres from the party
## leader), "seconds" on screen and "height" above the feet all come from barks.json.

const PATH := "res://data/barks.json"
const TICK := 0.4

var main
var data: Dictionary = {}
var _t := 0.0
var _room_cd := 0.0
var _cd: Dictionary = {}          # speaker key (instance id) -> seconds left
var last_line := ""               # tests: the last line shown
var last_key := ""                # tests: the pool it came from
var shown := 0                    # tests: barks shown this session
var cat_near := false             # set by CityLife each tick: a cat is within range of the speaker's room
var _labels: Array = []


func _ready() -> void:
	data = GameState.load_json(PATH)


func opt(key: String, d):
	return data.get(key, d)


## The pool key list for a unit: own worksheet ID / own unit id, then its role.
func unit_keys(u) -> Array:
	var keys: Array = []
	var sp: Dictionary = data.get("speakers", {})
	if sp.has(u.unit_id):
		keys.append(str(sp[u.unit_id]))
	keys.append(u.unit_id)
	var roles: Dictionary = data.get("roles", {})
	if roles.has(u.unit_id):
		keys.append(str(roles[u.unit_id]))
	return keys


## The line for these pool keys in the current situation ("" = nothing to say). `only` forces one situation.
func pick(keys: Array, only := "") -> String:
	var pools: Dictionary = data.get("pools", {})
	for s in data.get("situations", []):
		var sid := str(s.get("id", ""))
		if only != "" and sid != only:
			continue
		if only == "" and not _holds(str(s.get("if", ""))):
			continue
		for k in keys:
			var lines: Array = (pools.get(k, {}) as Dictionary).get(sid, []) if pools.get(k, {}) is Dictionary else []
			lines = lines.filter(func(l): return str(l).strip_edges() != "")
			if not lines.is_empty():
				last_key = "%s/%s" % [k, sid]
				return str(lines[randi() % lines.size()])
	return ""


func _holds(cond: String) -> bool:
	if cond == "":
		return true
	if cond == "cat_nearby":
		return cat_near
	return Rules.eval(cond)


## Shows `text` over a node for opt("seconds").
func say_over(node: Node3D, text: String) -> void:
	if text == "" or node == null or not is_instance_valid(node):
		return
	var l := Label3D.new()
	l.text = text
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.fixed_size = true
	l.pixel_size = 0.0022
	l.font_size = 22
	l.outline_size = 6
	l.modulate = Color(opt("color", "#fff4d8"))
	l.outline_modulate = Color(0, 0, 0, 0.9)
	l.width = 360.0
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.position.y = float(opt("height", 2.3))
	l.name = "_bark"
	for old in node.get_children():
		if old.name.begins_with("_bark"):
			old.queue_free()
	node.add_child(l)
	last_line = text
	shown += 1
	var tw := l.create_tween()
	tw.tween_interval(float(opt("seconds", 3.5)))
	tw.tween_property(l, "modulate:a", 0.0, 0.4)
	tw.tween_callback(l.queue_free)


## Every unit / crowd person who could bark right now: [{key, node, keys}].
func speakers() -> Array:
	var out: Array = []
	if main == null or main.room == null:
		return out
	var pools: Dictionary = data.get("pools", {})
	for u in main.room.get_units():
		if not u.alive or u.faction == "party":
			continue
		var keys := unit_keys(u)
		if keys.any(func(k): return pools.has(k)):
			out.append({"id": u.get_instance_id(), "node": u, "keys": keys})
	if main.city and main.city.cats:
		for c in main.city.cats.cats:
			if c["state"] != "hidden":
				out.append({"id": c["node"].get_instance_id(), "node": c["node"], "keys": [c["id"], "cat"]})
	for c in main.room.find_children("*", "CrowdSpawn", true, false):
		if str(c.bark) == "":
			continue
		var keys: Array = [str(c.bark), str(opt("fallback_pool", "townsfolk"))]
		for n in c.people():
			out.append({"id": n.get_instance_id(), "node": n, "keys": keys})
	return out


func tick(delta: float) -> void:
	_room_cd -= delta
	for k in _cd.keys():
		_cd[k] = float(_cd[k]) - delta
	_t -= delta
	if _t > 0.0 or main == null or main.room == null or not main.exploring():
		return
	_t = TICK
	if _room_cd > 0.0:
		return
	var lead = main.leader()
	if lead == null:
		return
	var rng: float = float(opt("range", 5.0))
	var best = null
	var best_d := INF
	for s in speakers():
		if float(_cd.get(s["id"], 0.0)) > 0.0:
			continue
		var d := Vector2(s["node"].global_position.x - lead.global_position.x, s["node"].global_position.z - lead.global_position.z).length()
		if d <= rng and d < best_d:
			best = s
			best_d = d
	if best == null:
		return
	var line := pick(best["keys"])
	_cd[best["id"]] = float(opt("cooldown", 14.0))
	if line == "":
		return
	_room_cd = float(opt("room_cooldown", 3.0))
	say_over(best["node"], line)


## A bark now from the nearest speaker with one of these keys, in one situation (arrest, escape...).
func bark_now(key: String, situation: String) -> bool:
	if main == null or main.room == null or main.leader() == null:
		return false
	var lead = main.leader()
	var cands := speakers().filter(func(s): return key in s["keys"])
	cands.sort_custom(func(a, b): return a["node"].global_position.distance_to(lead.global_position) < b["node"].global_position.distance_to(lead.global_position))
	for s in cands:
		var line := pick(s["keys"], situation)
		if line != "":
			say_over(s["node"], line)
			return true
	return false


func room_changed() -> void:
	_cd.clear()
	_room_cd = 1.0
