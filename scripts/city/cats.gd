class_name CityCats
extends Node
## Friendly city cats (data/city_life.json "cats"; docs/SILK_CITY_SYSTEMS.md). Each cat lives in one room,
## wanders round its start point on the navmesh, and every so often walks to a CatHole (a gap in a wall or a cat
## door the room builder adds), vanishes, and comes out of another CatHole in the same room.
## The player clicks a cat to pet it: the leader walks up, the cat stops, its "pet" bark plays (data/barks.json
## pool = the cat's worksheet ID, situation "pet"; optional), and the flag "<flag>_petted" counts the pets.
## Lead hook: a cat whose "lead" {"if": condition, "to": [x, z], "flag": name} holds when petted walks to `to`,
## waiting for the leader to keep up; when the leader reaches the spot the flag is set (a sidequest can start
## or advance on it). Cats are scenery: they don't block, fight or save (only the flags do).

var main
var data: Dictionary = {}
var cats: Array = []        # [{id, def, node, anim, path, wait, state, hide_t, hole_t, lead}]
var pending = null          # the cat the leader is walking up to
var petted := 0             # tests
var led := 0                # tests: lead hooks finished
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	data = GameState.load_json("res://data/city_life.json")
	_rng.randomize()


func opt(key: String, d):
	return data.get("cat", {}).get(key, d)


func clear() -> void:
	for c in cats:
		if is_instance_valid(c["node"]):
			c["node"].queue_free()
	cats.clear()
	pending = null


func room_loaded(room_id: String) -> void:
	clear()
	var defs: Dictionary = data.get("cats", {})
	for id in defs:
		var d: Dictionary = defs[id]
		if str(d.get("room", "")) != room_id or (str(d.get("if", "")) != "" and not Rules.eval(str(d["if"]))):
			continue
		var root := Node3D.new()
		root.name = "_cat_" + str(id)
		var anim := SpriteAnimator.new()
		anim.setup(str(d.get("sprite", opt("sprite", "lpc_wolf"))))
		anim.modulate = Color(str(d.get("tint", "#ffffff")))
		root.add_child(anim)
		root.add_child(Placeholder.blob_shadow(0.18))
		root.scale = Vector3.ONE * float(d.get("scale", opt("scale", 0.42)))
		main.room.add_child(root)
		var st: Array = d.get("start", [0, 0])
		root.global_position = _on_nav(Vector3(float(st[0]), 0, float(st[1])))
		cats.append({"id": str(id), "def": d, "node": root, "anim": anim, "path": PackedVector3Array(), "wait": _rng.randf_range(0.5, 3.0),
			"state": "wander", "hide_t": 0.0, "hole_t": _rng.randf_range(float(opt("hole_min", 12.0)), float(opt("hole_max", 25.0))),
			"home": root.global_position, "lead": false})


func holes() -> Array:
	return main.room.find_children("*", "CatHole", true, false) if main and main.room else []


func nodes() -> Array:
	return cats.filter(func(c): return c["state"] != "hidden").map(func(c): return c["node"])


## A cat (Node3D) under the mouse, or null; main._pick_object asks.
func pick(cam: Camera3D, mp: Vector2, best_d: float):
	var best = null
	for c in cats:
		if c["state"] == "hidden":
			continue
		var d := cam.unproject_position(c["node"].global_position + Vector3(0, 0.3, 0)).distance_to(mp)
		if d < best_d:
			best_d = d
			best = c["node"]
	return best


func cat_of(node) -> Dictionary:
	for c in cats:
		if c["node"] == node:
			return c
	return {}


## The leader walks up to this cat and pets it on arrival.
func approach(node) -> void:
	var c := cat_of(node)
	if c.is_empty():
		return
	pending = c
	var lead = main.leader()
	if lead.global_position.distance_to(node.global_position) > float(opt("pet_range", 1.6)):
		lead.follow_path(main.nav_path(lead.global_position, node.global_position))


func pet(c: Dictionary) -> void:
	pending = null
	c["path"] = PackedVector3Array()
	c["wait"] = 2.5
	c["anim"].moving = false
	var lead = main.leader()
	lead.stop()
	c["anim"].facing = (lead.global_position - c["node"].global_position).normalized()
	petted += 1
	var flag := str(c["def"].get("flag", "cat_" + c["id"].to_lower().replace("-", "_")))
	GameState.add_flag(flag + "_petted", 1)
	var line: String = main.city.barks.pick([c["id"], "cat"], "pet")
	if line != "":
		main.city.barks.say_over(c["node"], line)
	var ld: Dictionary = c["def"].get("lead", {})
	if not ld.is_empty() and ld.has("to") and not GameState.get_flag(str(ld.get("flag", flag + "_led")), false) \
			and (str(ld.get("if", "")) == "" or Rules.eval(str(ld["if"]))):
		c["lead"] = true
		c["state"] = "lead"
		c["wait"] = 1.5


func tick(delta: float) -> void:
	if main == null or main.room == null:
		return
	var lead = main.leader()
	if lead != null and not is_instance_valid(lead):
		lead = null
	if pending != null and lead and main.exploring():
		if not is_instance_valid(pending["node"]) or pending["state"] == "hidden":
			pending = null
		elif lead.global_position.distance_to(pending["node"].global_position) <= float(opt("pet_range", 1.6)):
			pet(pending)
	cats = cats.filter(func(c): return is_instance_valid(c["node"]))   # the room was freed (loading another)
	for c in cats:
		_step(c, delta, lead)


func _step(c: Dictionary, delta: float, lead) -> void:
	var node: Node3D = c["node"]
	var anim: SpriteAnimator = c["anim"]
	match str(c["state"]):
		"hidden":
			c["hide_t"] = float(c["hide_t"]) - delta
			if float(c["hide_t"]) <= 0.0:
				var hs := holes()
				var from = c.get("hole")
				var others := hs.filter(func(h): return h != from)
				var out = (others if not others.is_empty() else hs)
				if out.is_empty():
					node.global_position = c["home"]
				else:
					var h: Node3D = out[_rng.randi() % out.size()]
					node.global_position = _on_nav(h.global_position)
					c["home"] = node.global_position
				node.visible = true
				c["state"] = "wander"
				c["hole_t"] = _rng.randf_range(float(opt("hole_min", 12.0)), float(opt("hole_max", 25.0)))
			return
		"lead":
			var ld: Dictionary = c["def"]["lead"]
			var to := Vector3(float(ld["to"][0]), 0, float(ld["to"][1]))
			if lead and lead.global_position.distance_to(to) <= float(opt("lead_arrive", 2.5)):
				GameState.set_flag(str(ld.get("flag", "cat_" + c["id"].to_lower().replace("-", "_") + "_led")), true)
				led += 1
				c["state"] = "wander"
				c["lead"] = false
				return
			if lead and lead.global_position.distance_to(node.global_position) > float(opt("lead_wait", 6.0)):
				anim.moving = false   # wait for the party to keep up
				return
			if (c["path"] as PackedVector3Array).is_empty():
				c["path"] = main.nav_path(node.global_position, to)
				if (c["path"] as PackedVector3Array).is_empty():
					c["state"] = "wander"
					return
	if pending == c:
		anim.moving = false
		return
	var path: PackedVector3Array = c["path"]
	if path.is_empty():
		anim.moving = false
		if str(c["state"]) == "hole":
			node.visible = false
			c["state"] = "hidden"
			c["hide_t"] = _rng.randf_range(float(opt("hide_min", 2.0)), float(opt("hide_max", 5.0)))
			return
		if str(c["state"]) == "lead":
			return
		c["wait"] = float(c["wait"]) - delta
		c["hole_t"] = float(c["hole_t"]) - delta
		if float(c["hole_t"]) <= 0.0 and not holes().is_empty():
			var hs := holes()
			hs.sort_custom(func(a, b): return a.global_position.distance_to(node.global_position) < b.global_position.distance_to(node.global_position))
			c["hole"] = hs[0]
			c["state"] = "hole"
			c["path"] = main.nav_path(node.global_position, hs[0].global_position)
			if (c["path"] as PackedVector3Array).is_empty():
				c["path"] = PackedVector3Array([hs[0].global_position])
			return
		if float(c["wait"]) > 0.0:
			return
		c["wait"] = _rng.randf_range(2.0, 6.0)
		var a := _rng.randf() * TAU
		var r := float(c["def"].get("wander", opt("wander", 6.0))) * sqrt(_rng.randf())
		c["path"] = main.nav_path(node.global_position, c["home"] + Vector3(cos(a) * r, 0, sin(a) * r))
		return
	var next := path[0]
	var step := Vector3(next.x - node.global_position.x, 0, next.z - node.global_position.z)
	if step.length() < 0.08:
		path.remove_at(0)
		c["path"] = path
		return
	var spd := float(opt("speed", 1.6)) * (0.8 if str(c["state"]) == "lead" else 1.0)
	node.global_position += step.normalized() * minf(step.length(), spd * delta)
	node.global_position.y = _ground_y(node.global_position)
	anim.facing = step.normalized()
	anim.moving = true


func _on_nav(p: Vector3) -> Vector3:
	var map: RID = main.room.get_world_3d().navigation_map
	var q := NavigationServer3D.map_get_closest_point(map, p) if NavigationServer3D.map_get_iteration_id(map) > 0 else p
	q.y = _ground_y(q)
	return q


## The floor under p (the navmesh floats a little above it).
func _ground_y(p: Vector3) -> float:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, 1.0, 0), p + Vector3(0, -6, 0))
	var hit: Dictionary = main.room.get_world_3d().direct_space_state.intersect_ray(q)
	return float(hit["position"].y) if not hit.is_empty() else p.y
