@tool
@icon("res://addons/psx_room_tools/icon_unit.svg")
class_name CrowdSpawn
extends Node3D
## Ambient townsfolk (scenery, not units): `count` people with random looks from the appearance catalogue
## (data/appearance.json options and palettes, combined procedurally), standing or wandering within `radius`
## metres of this node on the navmesh. They don't fight, talk, block paths or save; they are rebuilt each time the
## room loads. `seed` keeps the same faces each visit. A room shows at most MAX_PER_ROOM of them in total.
## Idle people turn now and then; wanderers walk to a random reachable spot, wait, and go again.

const MAX_PER_ROOM := 40
const WALK_SPEED := 1.1   # m/s: strolling
const SLOTS := ["hair", "shirt", "legs", "feet"]

@export_range(0, 40) var count := 6
@export var radius := 4.0
## Fraction of them who wander (the rest stand and turn).
@export_range(0.0, 1.0) var wander := 0.5
@export var seed := 1
## Bark pool (data/barks.json "pools": a worksheet ID such as "SC-043", or a role such as "guard"); "" = silent.
@export var bark := ""
## Armour pieces allowed in the mix (guards in a queue); empty = plain clothes only.
@export var armor: PackedStringArray = []

var _people: Array = []   # [{node, anim, target, wait, path, wanders}]
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	if Engine.is_editor_hint():
		_editor_marker()
		return
	var main = get_tree().current_scene
	if main == null or not main.has_method("leader"):   # room builders and tools: no people
		return
	_rng.seed = seed
	call_deferred("_spawn")


func _editor_marker() -> void:
	var l := Label3D.new()
	l.text = "crowd x%d" % count
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.pixel_size = 0.01
	l.position.y = 1.0
	add_child(l)


## A random look built from the catalogue's options and palettes.
func random_look() -> Dictionary:
	var cat := Appearance.catalogue()
	var look := Appearance.default_look()
	var opts: Dictionary = cat.get("options", {})
	var pals: Dictionary = cat.get("palettes", {})
	look["body_type"] = ["a", "b"][_rng.randi() % 2]
	for s in SLOTS:
		var list: Array = opts.get(s, [])
		var ids: Array = list.map(func(o): return str(o.get("id", ""))).filter(func(i): return i != "")
		if s == "hair":
			ids = ids.filter(func(i): return i != "none")
		if not ids.is_empty():
			look[s] = ids[_rng.randi() % ids.size()]
	look["armor"] = armor[_rng.randi() % armor.size()] if not armor.is_empty() and _rng.randf() < 0.5 else "none"
	var cols: Dictionary = look.get("colors", {}).duplicate()
	for key in [["skin", "skin"], ["hair", "hair"], ["cloth1", "cloth"], ["cloth2", "cloth"], ["armor", "armor"]]:
		var pal: Array = pals.get(key[1], [])
		if not pal.is_empty():
			cols[key[0]] = pal[_rng.randi() % pal.size()]
	look["colors"] = cols
	return look


func _room_budget() -> int:
	var used := 0
	var room := _room()
	if room:
		for c in room.find_children("*", "CrowdSpawn", true, false):
			if c == self:
				break
			used += mini((c as CrowdSpawn).count, MAX_PER_ROOM)
	return maxi(0, MAX_PER_ROOM - used)


## The spawned people (Node3D roots), for barks.
func people() -> Array:
	return _people.map(func(p): return p["node"])


func _room() -> Node:
	var n: Node = get_parent()
	while n and not n is Room:
		n = n.get_parent()
	return n


func _spawn() -> void:
	var n := mini(count, _room_budget())
	for i in n:
		var root := Node3D.new()
		root.name = "_crowd%d" % i
		var anim := SpriteAnimator.new()
		anim.setup_layered(random_look())
		root.add_child(anim)
		root.add_child(Placeholder.blob_shadow(0.3))
		add_child(root)
		var a := _rng.randf() * TAU
		var r := sqrt(_rng.randf()) * radius
		root.global_position = _on_nav(global_position + Vector3(cos(a) * r, 0, sin(a) * r))
		anim.facing = Vector3(cos(a + PI), 0, sin(a + PI))
		_people.append({"node": root, "anim": anim, "path": PackedVector3Array(), "wait": _rng.randf_range(0.5, 4.0),
			"wanders": _rng.randf() < wander})


func _on_nav(p: Vector3) -> Vector3:
	var map := get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) == 0:
		return p
	return NavigationServer3D.map_get_closest_point(map, p)


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	for p in _people:
		var node: Node3D = p["node"]
		var anim: SpriteAnimator = p["anim"]
		var path: PackedVector3Array = p["path"]
		if path.is_empty():
			anim.moving = false
			p["wait"] = float(p["wait"]) - delta
			if float(p["wait"]) > 0.0:
				continue
			p["wait"] = _rng.randf_range(2.0, 7.0)
			if not bool(p["wanders"]):
				var a := _rng.randf() * TAU
				anim.facing = Vector3(cos(a), 0, sin(a))
				continue
			var a2 := _rng.randf() * TAU
			var to := global_position + Vector3(cos(a2), 0, sin(a2)) * sqrt(_rng.randf()) * radius
			p["path"] = NavigationServer3D.map_get_path(get_world_3d().navigation_map, node.global_position, to, true)
			continue
		var next := path[0]
		var step := Vector3(next.x - node.global_position.x, 0, next.z - node.global_position.z)
		if step.length() < 0.08:
			path.remove_at(0)
			p["path"] = path
			continue
		var mv := step.normalized() * minf(step.length(), WALK_SPEED * delta)
		node.global_position += mv
		node.global_position.y = next.y
		anim.facing = step.normalized()
		anim.moving = true
