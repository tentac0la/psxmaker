class_name Room
extends Node3D
## A level, built as a scene in the Godot editor (see the PSX Room dock).
##
## Expected layout:
##   Room (this script)
##     Geometry (NavigationRegion3D)   <- PSXBlock floors/walls/props go here; baked to navmesh
##     ...UnitSpawn / SurfaceSpawn / InteractableSpawn / SpawnPoint / RoomExit anywhere
##
## Room id = the scene's file name (rooms/room_b.tscn -> "room_b").
## Press F6 on an open room scene to play it directly.

const GEOMETRY := "Geometry"

## Mood per room (set on the room's root node in the Inspector). See the dev guide's lighting recipes.
@export var music := ""
@export var ambient_color := Color("#8088a0")
@export var ambient_energy := 0.6
@export var sun_energy := 0.9
@export var sun_color := Color.WHITE
@export var background := Color("#101018")
## data/events ids: "enter" events run on arrival, "condition" events when their "if" holds here.
@export var events: PackedStringArray = []
## Name shown on entering ("Entered <title>."); empty = the room id.
@export var title := ""
## Camera for overview rooms (world maps): ortho size that frames the room (0 = keep the player's zoom), and
## whether the camera stays on the room's centre instead of following the leader.
@export var camera_size := 0.0
@export var camera_fixed := false

var room_id := ""
var spawns: Dictionary = {}       # name -> Vector3
var exits: Array = []             # [{pos, radius, to_room, to_spawn}]
var unit_defs: Array = []
var surface_defs: Array = []
var interactable_defs: Array = []
var cutscene_triggers: Array = []  # [{pos, radius, cutscene}]
var event_triggers: Array = []     # [{pos, radius, event}] from EventTrigger markers

var nav_region: NavigationRegion3D
var _units: Node3D
var _surfaces: Node3D
var _interactables: Node3D


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	# Run directly with F6: hand over to the main scene, starting in this room.
	if get_parent() == get_tree().root:
		var rid := scene_file_path.get_file().get_basename()
		var advs: Dictionary = GameState.adventures()
		for a in advs:   # a room ticked in an adventure (Story > Adventures) plays with that adventure's party
			if advs[a] is Dictionary and rid in advs[a].get("rooms", []):
				GameState.reset(str(a))
				break
		GameState.current_room = rid
		get_tree().change_scene_to_file.call_deferred("res://scenes/main.tscn")


static func default_navmesh() -> NavigationMesh:
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS   # collision, not render meshes: fast runtime bakes
	nm.agent_radius = 0.5    # multiples of cell_size/cell_height (0.25) avoid bake warnings
	nm.agent_height = 1.5
	return nm


func build() -> void:
	room_id = scene_file_path.get_file().get_basename()
	nav_region = get_node_or_null(GEOMETRY) as NavigationRegion3D
	if nav_region == null:
		push_error("Room %s has no '%s' NavigationRegion3D" % [room_id, GEOMETRY])
		nav_region = NavigationRegion3D.new()
		add_child(nav_region)
	if nav_region.navigation_mesh == null:
		nav_region.navigation_mesh = default_navmesh()

	_units = _container("Units")
	_surfaces = _container("Surfaces")
	_interactables = _container("Interactables")

	for m in find_children("*", "Marker3D", true, false):   # script classes: filter with `is` below
		if m is UnitSpawn:
			unit_defs.append(m.to_def(room_id))
		elif m is SurfaceSpawn:
			surface_defs.append(m.to_def(room_id))
		elif m is InteractableSpawn:
			interactable_defs.append(m.to_def(room_id))
		elif m is SpawnPoint:
			spawns[m.spawn_name] = m.global_position
		elif m is RoomExit:
			var xd: Dictionary = m.to_def(room_id)
			if str(xd.get("unlock_if", "")) != "" and not Rules.eval(str(xd["unlock_if"])):
				continue   # a locked world map node: hidden until its condition holds
			exits.append(xd)
		elif m is CutsceneTrigger:
			cutscene_triggers.append(m.to_def(room_id))
		elif m is EventTrigger:
			event_triggers.append(m.to_def(room_id))
	# adventures.json "extra_exits": {room id: [{"pos": [x, z], "to_room", "to_spawn", "label", "radius"}]} add exits to
	# a shared room without editing it (a generated campaign leaves the camp by one).
	for xd in GameState.adventure_data().get("extra_exits", {}).get(room_id, []):
		var xp: Array = xd.get("pos", [0, 0])
		exits.append({"pos": Vector3(float(xp[0]), 0, float(xp[1])), "radius": float(xd.get("radius", 1.0)), "to_room": str(xd.get("to_room", "")),
			"to_spawn": str(xd.get("to_spawn", "start")), "label": str(xd.get("label", ""))})
	_build_exit_markers()

	# Rooms saved from the editor already carry a baked navmesh (the PSX Room plugin
	# bakes on save). Only bake here if it's missing, e.g. a hand-edited .tscn.
	if nav_region.navigation_mesh.get_polygon_count() == 0:
		push_warning("Room %s has no baked navmesh; baking at load. Save it in the editor to pre-bake." % room_id)
		await get_tree().process_frame   # CSG blocks build their meshes deferred
		nav_region.bake_navigation_mesh(false)


func _container(n: String) -> Node3D:
	var c := Node3D.new()
	c.name = n
	add_child(c)
	return c


func spawn_contents(main) -> void:
	for d in unit_defs:
		if GameState.is_dead(room_id, d["uid"]):
			continue
		if str(d.get("when", "")) != "" and not Rules.eval(str(d["when"])):
			continue
		var udef: Dictionary = GameState.units_db.get(d["id"], {})
		if str(udef.get("generated", "")) == "noir_resident":   # filled by the noir case generator, or left empty
			udef = NoirCase.def_for_slot(str(d["uid"]), udef)
			if udef.is_empty():
				continue
		var u := Unit.new()
		u.setup(d["id"], udef)
		u.uid = d["uid"]
		u.faction = d.get("faction", "enemy")
		u.ai_role = str(d.get("role", GameState.units_db.get(d["id"], {}).get("role", "aggressive")))
		u.group_tag = d.get("group", "")
		u.dialogue_id = d.get("dialogue", "")
		u.event_id = str(d.get("event", ""))
		if u.event_id != "" and u.dialogue_id == "":
			u.dialogue_id = "@event"   # talkable; main._talk runs the event
		if udef.has("noir_resident"):
			u.dialogue_id = "noir_resident"
		u.hostile_flag = d.get("hostile_flag", "")
		if u.hostile_flag != "" and GameState.get_flag(u.hostile_flag):
			u.faction = "enemy"
		u.allegiance = str(d.get("allegiance", "")) if str(d.get("allegiance", "")) != "" else str(udef.get("allegiance", ""))
		if u.faction == "neutral" and Factions.is_hostile(u.allegiance):   # its faction hates the party
			u.faction = "enemy"
		if GameState.get_flag("surrendered_" + u.uid):
			u.faction = "neutral"
			u.statuses.append({"id": "surrendered", "rounds": 999})
		u.recalc_stats()   # faction affects which abilities it gets
		u.hp = u.max_hp
		_units.add_child(u)
		u.global_position = d["pos"]
		u.snap_to_ground(2.0)
		u.act("", spawns.get("start", Vector3.ZERO))   # face the room's entrance
		u.died.connect(main._on_unit_died)
		var wr := float(d.get("wander", -1.0))
		u.set_meta("wander", wr if wr >= 0.0 else float(GameState.units_db.get(d["id"], {}).get("wander", 0.0)))
		u.set_meta("home", u.global_position)
	for d in surface_defs:
		add_surface(d["type"], d["pos"], d["radius"], d.get("rounds", -1))
	for d in interactable_defs:
		var it := Interactable.new()
		it.setup(d["uid"], d["kind"], str(d.get("prop", "")))
		it.set_meta("dialogue", str(d.get("dialogue", "")))
		if str(d.get("event", "")) != "":
			it.set_meta("event", str(d["event"]))
		_interactables.add_child(it)
		it.global_position = d["pos"]
		it.rotation.y = float(d.get("yaw", 0.0))
		it.contents = d.get("contents", {}).duplicate()
		if GameState.is_used(room_id, d["uid"]):
			it.apply_used_state()
	for rec in GameState.room(room_id)["drops"]:
		_spawn_bag(rec)


## Drops items on the floor as a lootable bag (saved with the room).
func add_drop(pos: Vector3, items: Dictionary) -> void:
	if items.is_empty():
		return
	var rec := {"uid": "drop_%d_%d" % [Time.get_ticks_msec(), randi() % 1000], "pos": [pos.x, pos.z], "contents": items.duplicate()}
	GameState.room(room_id)["drops"].append(rec)
	_spawn_bag(rec)


func _spawn_bag(rec: Dictionary) -> void:
	var it := Interactable.new()
	it.setup(rec["uid"], "loot_bag")
	it.contents = {}
	for k in rec["contents"]:
		it.contents[k] = int(rec["contents"][k])
	it.drop_record = rec
	_interactables.add_child(it)
	it.global_position = Vector3(float(rec["pos"][0]), 0, float(rec["pos"][1]))


func get_units() -> Array:
	return _units.get_children().filter(func(u): return u.alive)


func get_surfaces() -> Array:
	return _surfaces.get_children().filter(func(s): return not s.is_queued_for_deletion())


func get_doors() -> Array:
	return _interactables.get_children().filter(func(i): return i.is_door() and not i.is_queued_for_deletion())


func get_traps() -> Array:
	return _interactables.get_children().filter(func(i): return i.is_trap() and not i.used and not i.is_queued_for_deletion())


## Closed doors (and, if asked, spotted traps) block paths at this point.
func blocked_at(p: Vector3, avoid_known_traps := false) -> bool:
	for d in get_doors():
		if d.blocks(p):
			return true
	if avoid_known_traps:
		for t in get_traps():
			if t.detected and MoveRules.flat_dist(t.global_position, p) <= float(t.data.get("trigger_radius", 0.8)):
				return true
	return false


## Springs any armed trap under this unit.
func check_traps(u: Unit, main) -> void:
	for t in get_traps():
		if u.alive and MoveRules.flat_dist(t.global_position, u.global_position) <= float(t.data.get("trigger_radius", 0.8)) \
				and absf(t.global_position.y - u.global_position.y) < 1.0:
			t.spring(u, main)


## Party members near hidden traps get a passive Perception check.
func detect_traps(main) -> void:
	for t in get_traps():
		if t.detected:
			continue
		for p in main.party:
			if p.alive and MoveRules.flat_dist(t.global_position, p.global_position) <= 3.5 and t.try_detect(p):
				main.hud.post("%s spots a %s! (passive %s %d vs %d)" % [p.display_name, t.display_name(), Rules.pretty("perception"),
					10 + p.check_bonus("perception"), int(t.data.get("detect_dc", 10))])


func get_interactables() -> Array:
	return _interactables.get_children().filter(func(i): return not i.used and not i.is_queued_for_deletion())


func make_group_hostile(group: String) -> void:
	for u in get_units():
		if u.group_tag == group:
			u.faction = "enemy"
			if u.hostile_flag != "":
				GameState.set_flag(u.hostile_flag)


## Adds a surface and resolves reactions from surfaces.json, e.g. fire + oil -> fire (chains).
func add_surface(type: String, pos: Vector3, radius: float, rounds: int = -1) -> Surface:
	var s := Surface.new()
	_surfaces.add_child(s)
	s.global_position = pos
	s.setup(type, radius, rounds)
	if s.is_hazard():
		Audio.sfx("fire")
	_react(s)
	return s


func _react(src: Surface) -> void:
	var table: Dictionary = GameState.surfaces_db.get("reactions", {}).get(src.type, {})
	if table.is_empty():
		return
	for other in get_surfaces():
		if other == src or not other.overlaps(src):
			continue
		if table.has(other.type):
			other.set_type(table[other.type])
			_react(other)


func _build_exit_markers() -> void:
	for ex in exits:
		var mi := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = ex["radius"]
		cyl.bottom_radius = ex["radius"]
		cyl.height = 0.02
		cyl.radial_segments = 8
		mi.mesh = cyl
		mi.material_override = Placeholder.flat_material(Color("#3fd0ff"), 0.5)
		mi.position = ex["pos"] + Vector3(0, 0.03, 0)
		add_child(mi)
		# exit "label" text is drawn by the HUD (readable at screen resolution)
