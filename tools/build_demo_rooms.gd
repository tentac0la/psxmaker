extends Node
## One-off: generates rooms/room_a/b/c.tscn (the demo rooms), and rooms/camp.tscn if it doesn't exist yet, as
## editable scenes. Add "-- camp" to rebuild only the camp (overwriting it). Run: godot --headless --path . res://tools/build_demo_rooms.tscn
## You don't need this for new rooms; use the PSX Room dock in the editor.

var room_root: Room
var geo: NavigationRegion3D


func _ready() -> void:
	if "camp" in OS.get_cmdline_user_args():   # -- camp: only (re)build rooms/camp.tscn
		_camp()
		await _save("camp")
		get_tree().quit()
		return
	_room_a()
	await _save("room_a")
	_room_b()
	await _save("room_b")
	_room_c()
	await _save("room_c")
	if not FileAccess.file_exists("res://rooms/camp.tscn"):   # never overwrites your edited camp
		_camp()
		await _save("camp")
	get_tree().quit()


func _begin(id: String) -> void:
	room_root = Room.new()
	room_root.name = id
	geo = NavigationRegion3D.new()
	geo.name = Room.GEOMETRY
	geo.navigation_mesh = Room.default_navmesh()
	_add(room_root, geo)


func _save(id: String) -> void:
	add_child(room_root)                 # CSG needs to be in the tree to build its mesh
	await get_tree().process_frame
	await get_tree().process_frame
	geo.bake_navigation_mesh(false)
	remove_child(room_root)
	var ps := PackedScene.new()
	ps.pack(room_root)
	var err := ResourceSaver.save(ps, "res://rooms/%s.tscn" % id)
	print("saved ", id, " err=", err)
	room_root.free()


func _add(parent: Node, n: Node) -> Node:
	parent.add_child(n)
	n.owner = room_root
	return n


func _block(n: String, center: Vector3, size: Vector3, kind := "wall") -> void:
	var b := PSXBlock.make(kind)
	b.name = n
	b.size = size
	b.position = center
	_add(geo, b)


func _marker(n: String, m: RoomMarker, pos: Vector3) -> RoomMarker:
	m.name = n
	m.position = pos
	_add(room_root, m)
	return m


func _unit(n: String, id: String, pos: Vector3, faction := "enemy", role := "aggressive") -> UnitSpawn:
	var u := UnitSpawn.new()
	u.unit_id = id
	u.faction = faction
	u.role = role
	return _marker(n, u, pos)


func _room_a() -> void:
	_begin("room_a")
	var h := 1.2
	_block("Floor", Vector3(0, -0.25, 0), Vector3(12, 0.5, 12), "floor")
	_block("CorridorFloor", Vector3(7, -0.25, -4), Vector3(2, 0.5, 2), "floor")
	_block("WallN", Vector3(0, h / 2, -6.25), Vector3(13, h, 0.5))
	_block("WallS", Vector3(0, h / 2, 6.25), Vector3(13, h, 0.5))
	_block("WallW", Vector3(-6.25, h / 2, 0), Vector3(0.5, h, 13))
	_block("WallE1", Vector3(6.25, h / 2, -5.75), Vector3(0.5, h, 1.5))
	_block("WallE2", Vector3(6.25, h / 2, 1.75), Vector3(0.5, h, 9.5))
	_block("CorridorN", Vector3(7, h / 2, -5.25), Vector3(2, h, 0.5))
	_block("CorridorS", Vector3(7, h / 2, -2.75), Vector3(2, h, 0.5))
	_block("CorridorEnd", Vector3(8.25, h / 2, -4), Vector3(0.5, h, 3))
	_block("Pillar", Vector3(0, 0.75, -2), Vector3(1, 1.5, 1), "pillar")
	_block("Crate", Vector3(-2, 0.5, 2), Vector3(1, 1, 1), "crate")

	_marker("Start", SpawnPoint.new(), Vector3(-4, 0, 4))
	var from_b := SpawnPoint.new()
	from_b.spawn_name = "from_b"
	_marker("FromB", from_b, Vector3(5, 0, -4))
	var ex := RoomExit.new()
	ex.to_room = "room_b"
	ex.to_spawn = "from_a"
	_marker("ExitToB", ex, Vector3(7.4, 0, -4))

	_unit("Bandit1", "bandit", Vector3(3, 0, -1))
	_unit("Bandit2", "bandit", Vector3(4, 0, 1.5))
	var mud := SurfaceSpawn.new()
	mud.surface_type = "mud"
	mud.radius = 1.6
	_marker("Mud", mud, Vector3(0.5, 0, 1.5))
	var merchant := _unit("Merchant", "merchant", Vector3(-4.5, 0, -4.5), "neutral", "hold")
	merchant.dialogue = "merchant"
	var chest_a := InteractableSpawn.new()
	chest_a.kind = "chest"
	chest_a.contents = "healing_potion:1, gold:25"
	_marker("Chest", chest_a, Vector3(-5.2, 0, 5.2))


func _room_b() -> void:
	_begin("room_b")
	var h := 1.2
	_block("Floor", Vector3(0, -0.25, 0), Vector3(16, 0.5, 12), "floor")
	_block("CorridorFloor", Vector3(-9, -0.25, 0), Vector3(2, 0.5, 2), "floor")
	_block("WallN", Vector3(0, h / 2, -6.25), Vector3(17, h, 0.5))
	_block("WallS1", Vector3(-3.25, h / 2, 6.25), Vector3(10.5, h, 0.5))   # south, gap x 2..4 to the watchpost
	_block("WallS2", Vector3(6.25, h / 2, 6.25), Vector3(4.5, h, 0.5))
	_block("SouthCorridorFloor", Vector3(3, -0.25, 7.5), Vector3(2, 0.5, 2.5), "floor")
	_block("SouthCorridorW", Vector3(1.75, h / 2, 7.5), Vector3(0.5, h, 2.5))
	_block("SouthCorridorE", Vector3(4.25, h / 2, 7.5), Vector3(0.5, h, 2.5))
	_block("SouthCorridorEnd", Vector3(3, h / 2, 8.95), Vector3(3, h, 0.5))
	_block("WallE", Vector3(8.25, h / 2, 0), Vector3(0.5, h, 13))
	_block("WallW1", Vector3(-8.25, h / 2, -3.75), Vector3(0.5, h, 5.5))
	_block("WallW2", Vector3(-8.25, h / 2, 3.75), Vector3(0.5, h, 5.5))
	_block("CorridorN", Vector3(-9, h / 2, -1.25), Vector3(2, h, 0.5))
	_block("CorridorS", Vector3(-9, h / 2, 1.25), Vector3(2, h, 0.5))
	_block("CorridorEnd", Vector3(-10.25, h / 2, 0), Vector3(0.5, h, 3))
	_block("Crate1", Vector3(6, 0.5, -1.5), Vector3(1, 1, 1), "crate")
	_block("Crate2", Vector3(6, 0.5, 1.5), Vector3(1, 1, 1), "crate")

	_marker("Start", SpawnPoint.new(), Vector3(-6.5, 0, 0))
	var from_a := SpawnPoint.new()
	from_a.spawn_name = "from_a"
	_marker("FromA", from_a, Vector3(-6.5, 0, 0.5))
	var ex := RoomExit.new()
	ex.to_room = "room_a"
	ex.to_spawn = "from_b"
	_marker("ExitToA", ex, Vector3(-9.4, 0, 0))
	var from_c := SpawnPoint.new()
	from_c.spawn_name = "from_c"
	_marker("FromC", from_c, Vector3(3, 0, 4.8))
	var exc := RoomExit.new()
	exc.to_room = "room_c"
	exc.to_spawn = "from_b"
	_marker("ExitToC", exc, Vector3(3, 0, 8.0))

	var wl := _unit("Warlock", "warlock", Vector3(0.5, 0, 4.2), "neutral", "ranged")   # recruitable after the watchpost
	wl.dialogue = "warlock"
	wl.group = "warlock"
	wl.hostile_flag = "warlock_hostile"
	wl.when = "quest_watch == 99"
	var lt := _unit("Lieutenant", "bandit_lieutenant", Vector3(4.5, 0, 0), "neutral", "trickster")
	lt.dialogue = "lieutenant"
	var a1 := _unit("Archer1", "bandit_archer", Vector3(6.8, 0, -3), "neutral", "ranged")
	var a2 := _unit("Archer2", "bandit_archer", Vector3(6.8, 0, 3), "neutral", "ranged")
	for u in [lt, a1, a2]:
		u.group = "bandits"
		u.hostile_flag = "bandits_hostile"

	var oil := SurfaceSpawn.new()
	oil.surface_type = "oil"
	oil.radius = 1.5
	_marker("Oil", oil, Vector3(-2, 0, 3))
	var ch := InteractableSpawn.new()
	ch.kind = "chandelier"
	_marker("Chandelier", ch, Vector3(1.5, 0, 0))
	var br := InteractableSpawn.new()
	br.kind = "oil_barrel"
	_marker("Barrel", br, Vector3(-2.5, 0, -3))
	var chest_b := InteractableSpawn.new()
	chest_b.kind = "chest"
	chest_b.contents = "elixir_of_haste:1, gold:60, watch_key:1"
	_marker("Chest", chest_b, Vector3(7.2, 0, -5.2))


## The Watchpost: Phase 1 showcase (locked door, trap, high ground, cover, stealth, cutscene, quest).
func _room_c() -> void:
	_begin("room_c")
	room_root.music = "explore"
	room_root.ambient_color = Color("#a07060")
	room_root.ambient_energy = 0.45
	room_root.sun_energy = 0.55
	room_root.sun_color = Color("#ffb080")
	room_root.background = Color("#1a1018")
	var h := 1.2
	_block("Floor", Vector3(0, -0.25, -1), Vector3(14, 0.5, 14), "floor")
	_block("CorridorFloor", Vector3(3, -0.25, -9.25), Vector3(2, 0.5, 2.5), "floor")
	_block("WallN1", Vector3(-2.625, h / 2, -8.25), Vector3(9.25, h, 0.5))   # north, gap x 2..4
	_block("WallN2", Vector3(5.625, h / 2, -8.25), Vector3(3.25, h, 0.5))
	_block("CorridorW", Vector3(1.75, h / 2, -9.25), Vector3(0.5, h, 2.5))
	_block("CorridorE", Vector3(4.25, h / 2, -9.25), Vector3(0.5, h, 2.5))
	_block("CorridorEnd", Vector3(3, h / 2, -10.7), Vector3(3, h, 0.5))
	_block("WallS", Vector3(0, h / 2, 6.25), Vector3(14.5, h, 0.5))
	_block("WallW", Vector3(-7.25, h / 2, -1), Vector3(0.5, h, 15))
	_block("WallE", Vector3(7.25, h / 2, -1), Vector3(0.5, h, 15))
	# inner wall with the locked door's gap at x 2..4 (2.2 m tall so the door frame reads)
	_block("InnerW", Vector3(-2.5, 1.1, -3), Vector3(9, 2.2, 0.5))
	_block("InnerE", Vector3(5.5, 1.1, -3), Vector3(3, 2.2, 0.5))
	# watchtower + ramp (high ground)
	_block("Tower", Vector3(-4, 0.75, 4), Vector3(4, 1.5, 4), "platform")
	var ramp := PSXBlock.make("ramp")
	ramp.name = "TowerRamp"
	ramp.position = Vector3(-4, 0.72, -0.17)
	ramp.rotation_degrees = Vector3(-19.5, 0, 0)
	_add(geo, ramp)
	# cover
	_block("Crate1", Vector3(1, 0.5, 0), Vector3(1, 1, 1), "crate")
	_block("Crate2", Vector3(4.5, 0.5, 1.5), Vector3(1, 1, 1), "crate")

	_marker("Start", SpawnPoint.new(), Vector3(3, 0, -7))
	var from_b := SpawnPoint.new()
	from_b.spawn_name = "from_b"
	_marker("FromB", from_b, Vector3(3, 0, -7))
	var ex := RoomExit.new()
	ex.to_room = "room_b"
	ex.to_spawn = "from_c"
	_marker("ExitToB", ex, Vector3(3, 0, -9.6))
	var cut := CutsceneTrigger.new()
	cut.cutscene = "watchpost_intro"
	cut.radius = 1.5
	_marker("IntroCutscene", cut, Vector3(3, 0, -6.5))

	var door := InteractableSpawn.new()
	door.kind = "door_locked"
	_marker("WatchDoor", door, Vector3(3, 0, -3))
	var trap := InteractableSpawn.new()
	trap.kind = "spike_trap"
	_marker("DoorTrap", trap, Vector3(3, 0, -4.6))
	var rune := InteractableSpawn.new()
	rune.kind = "fire_rune"
	_marker("FireRune", rune, Vector3(-1.5, 0, 2.5))
	var chest := InteractableSpawn.new()
	chest.kind = "chest"
	chest.contents = "gold:80, healing_potion:2"
	_marker("Chest", chest, Vector3(6.2, 0, 5.2))

	var s1 := _unit("Sentry1", "bandit_archer", Vector3(-4, 1.5, 4.2), "enemy", "ranged")
	var s2 := _unit("Sentry2", "bandit", Vector3(3.5, 0, 2.5), "enemy", "aggressive")
	for u in [s1, s2]:
		u.group = "watch"



## The long-rest set (scripts/camp_scene.gd). The fire sits at the origin; seat_1..seat_6
## spawn points are where the party sits; lights named Fire* flicker.
func _camp() -> void:
	_begin("camp")
	room_root.music = "camp"
	room_root.ambient_color = Color("#404a70")
	room_root.ambient_energy = 0.15
	room_root.sun_energy = 0.05
	room_root.background = Color("#05050a")
	_block("Ground", Vector3(0, -0.25, 0), Vector3(14, 0.5, 14), "floor")
	var grass: Texture2D = load("res://art/textures/lpc_terrain_grass/010.png")
	if grass:
		(geo.get_node("Ground") as PSXBlock).texture = grass
	_prop("Campfire", "survival_campfire_pit", Vector3.ZERO)
	_prop("Tent", "survival_tent_canvas", Vector3(-3.8, 0, -2.6), 30)
	_prop("Tent2", "survival_tent", Vector3(3.6, 0, -3.2), -25)
	for i in 4:
		var a := TAU * i / 4.0 + 0.4 + PI / 4.0
		_prop("Bedroll%d" % (i + 1), "survival_bedroll", Vector3(cos(a), 0, sin(a)) * 3.2, rad_to_deg(-a) + 90)
	_prop("Log", "survival_tree_log", Vector3(cos(2.0), 0, sin(2.0)) * 3.8, 25)
	_prop("Wood", "survival_resource_wood", Vector3(cos(0.4), 0, sin(0.4)) * 3.6)
	_prop("Barrel", "survival_barrel", Vector3(-2.2, 0, 2.6))
	_prop("Box", "survival_box", Vector3(-1.7, 0, -1.9), 20)
	for i in 7:
		var a := TAU * i / 7.0 + 0.2
		_prop("Tree%d" % (i + 1), "survival_tree", Vector3(cos(a), 0, sin(a)) * 6.0, i * 47)
	_prop("Rock", "survival_rock_a", Vector3(4.5, 0, 2.5))
	var light := OmniLight3D.new()
	light.name = "FireLight"
	light.light_color = Color("#ff9a4a")
	light.omni_range = 7.0
	light.light_energy = 2.2
	light.position = Vector3(0, 0.8, 0)
	_add(room_root, light)
	for i in 6:
		var a := TAU * i / 6.0 + 0.4
		var sp := SpawnPoint.new()
		sp.spawn_name = "seat_%d" % (i + 1)
		_marker("Seat%d" % (i + 1), sp, Vector3(cos(a), 0, sin(a)) * 1.7)
	var st := SpawnPoint.new()
	st.spawn_name = "start"
	_marker("Start", st, Vector3(0, 0, 4))


func _prop(n: String, id: String, pos: Vector3, yaw := 0.0) -> void:
	var p := PSXProp.new()
	p.name = n
	p.prop = id
	p.position = pos
	p.rotation_degrees.y = yaw
	_add(geo, p)
