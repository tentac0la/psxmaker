extends "res://tools/build_demo_rooms.gd"
## One-off: generates the Island of Trials rooms (rooms/isle_*.tscn) as editable scenes, then quits.
##     godot --headless --path . res://tools/build_isle_rooms.tscn            # all six (overwrites them)
##     ... -- isle_camp                                                       # just one
## After the first run, edit the rooms in the editor (PSX Room dock) like any other; don't re-run
## this over rooms you've changed. Adventure: data/adventures.json "island" (title screen "New: Island of Trials").
## Adapted from "Island of Trials" by Kreig Durham (one-shot; see the credits). Art: Kenney Nature Kit (CC0).

const SAND := "res://art/textures/lpc_terrain_dirt2/010.png"
const GRASS := "res://art/textures/lpc_terrain_grass/010.png"
const STONE := "res://art/textures/lpc_terrain_mountains/010.png"
const WATER := "res://art/textures/lpc_terrain_water/010.png"


func _ready() -> void:
	var only: Array = Array(OS.get_cmdline_user_args()).filter(func(a): return str(a).begins_with("isle_"))
	print("[isle] building ", only)
	for id in ["isle_beach", "isle_jungle", "isle_camp", "isle_grove", "isle_mountain", "isle_summit"]:
		if only.is_empty() or id in only:
			print("[isle] ", id)
			call("_" + id)
			print("[isle] built ", id)
			await _save(id)
	get_tree().quit()


# --- helpers ---------------------------------------------------------------------------

func _ground(n: String, center: Vector3, size: Vector3, tex: String) -> void:
	_block(n, center, size, "floor")
	var t: Texture2D = load(tex) if ResourceLoader.exists(tex) else null
	if t:
		(geo.get_node(n) as PSXBlock).texture = t


const SIGNS := {"isle_beach": "Beach", "isle_jungle": "Jungle path", "isle_camp": "Lizardfolk camp",
	"isle_grove": "Overgrown grove", "isle_mountain": "Mountain path", "isle_summit": "Summit"}


func _exit(n: String, to_room: String, to_spawn: String, pos: Vector3) -> void:
	var ex := RoomExit.new()
	ex.to_room = to_room
	ex.to_spawn = to_spawn
	ex.label = str(SIGNS.get(to_room, ""))
	ex.radius = 1.2
	_marker(n, ex, pos)


func _spawn(n: String, spawn_name: String, pos: Vector3) -> void:
	var sp := SpawnPoint.new()
	sp.spawn_name = spawn_name
	_marker(n, sp, pos)


func _talk(n: String, kind: String, dialogue: String, prop: String, pos: Vector3) -> void:
	var it := InteractableSpawn.new()
	it.kind = kind
	it.dialogue = dialogue
	it.prop = prop
	_marker(n, it, pos)


## A ring of solid props around the room's edge (jungle walls, cliff edges), leaving `gaps` (x or z ranges).
func _edge(prefix: String, ids: Array, half: Vector2, step: float, gaps: Array, seed_n := 1) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_n
	var pts: Array = []
	var x := -half.x
	while x <= half.x:
		pts.append(Vector3(x, 0, -half.y))
		pts.append(Vector3(x, 0, half.y))
		x += step
	var z := -half.y + step
	while z < half.y:
		pts.append(Vector3(-half.x, 0, z))
		pts.append(Vector3(half.x, 0, z))
		z += step
	var i := 0
	for p in pts:
		var skip := false
		for g in gaps:   # {"side": "n"/"s"/"e"/"w", "from": a, "to": b}
			var on_side: bool = (g["side"] == "n" and p.z == -half.y) or (g["side"] == "s" and p.z == half.y) \
				or (g["side"] == "w" and p.x == -half.x) or (g["side"] == "e" and p.x == half.x)
			var along: float = p.x if g["side"] in ["n", "s"] else p.z
			if on_side and along >= float(g["from"]) and along <= float(g["to"]):
				skip = true
		if skip:
			continue
		i += 1
		_prop("%s%d" % [prefix, i], str(ids[rng.randi() % ids.size()]),
			p + Vector3(rng.randf_range(-0.4, 0.4), 0, rng.randf_range(-0.4, 0.4)), rng.randf_range(0, 360))


func _scatter(prefix: String, ids: Array, area: Rect2, count: int, keep_clear: Array, seed_n := 2) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_n
	var made := 0
	var tries := 0
	while made < count and tries < count * 20:
		tries += 1
		var p := Vector3(rng.randf_range(area.position.x, area.end.x), 0, rng.randf_range(area.position.y, area.end.y))
		if keep_clear.any(func(c): return Vector2(p.x, p.z).distance_to(Vector2(c.x, c.y)) < float(c.z)):
			continue
		made += 1
		_prop("%s%d" % [prefix, made], str(ids[rng.randi() % ids.size()]), p, rng.randf_range(0, 360))


func _mood(music: String, ambient: Color, energy: float, sun: float, sun_col: Color, bg: Color) -> void:
	room_root.music = music
	room_root.ambient_color = ambient
	room_root.ambient_energy = energy
	room_root.sun_energy = sun
	room_root.sun_color = sun_col
	room_root.background = bg


const PALMS := ["nature_tree_palm", "nature_tree_palmBend", "nature_tree_palmTall", "nature_tree_palmDetailedTall", "nature_tree_palmShort"]
const JUNGLE := ["nature_tree_default", "nature_tree_detailed", "nature_tree_fat", "nature_tree_oak", "nature_tree_tall",
	"nature_tree_default_dark", "nature_tree_oak_dark", "nature_tree_palmDetailedTall"]
const BRUSH := ["nature_plant_bush", "nature_plant_bushDetailed", "nature_plant_bushLarge", "nature_plant_flatTall", "nature_grass_large", "nature_grass_leafsLarge"]
const ROCKS := ["nature_rock_largeA", "nature_rock_largeB", "nature_rock_largeC", "nature_rock_tallA", "nature_rock_tallB", "nature_rock_tallC"]


# --- rooms -----------------------------------------------------------------------------

## Where the party wakes: sand, sea to the south, palms, the sign. Paths north into the jungle.
func _isle_beach() -> void:
	_begin("isle_beach")
	_mood("explore", Color("#c0d8e8"), 0.55, 0.9, Color("#fff0d0"), Color("#88b8e0"))
	_ground("Sand", Vector3(0, -0.25, 0), Vector3(18, 0.5, 14), SAND)
	_ground("Sea", Vector3(0, -0.45, 10.5), Vector3(26, 0.5, 7), WATER)
	_block("Surf", Vector3(0, 0.3, 7.2), Vector3(18, 0.6, 0.4), "wall")   # keeps people out of the sea
	_edge("Palm", PALMS + BRUSH, Vector2(9, 7), 1.6, [{"side": "n", "from": -2.5, "to": 2.5}, {"side": "s", "from": -10, "to": 10}], 11)
	_scatter("Rock", ["nature_rock_smallA", "nature_rock_smallC", "nature_stone_largeA", "nature_log"], Rect2(-8, -5, 16, 10), 6,
		[Vector3(0, 3, 3.0), Vector3(0, -6, 2.5), Vector3(-2, 1.5, 1.5)], 12)
	_prop("Canoe", "nature_canoe", Vector3(5.5, 0, 5.6), 70)
	_spawn("Start", "start", Vector3(0, 0, 3))
	_spawn("FromJungle", "from_jungle", Vector3(0, 0, -4.5))
	_exit("ToJungle", "isle_jungle", "from_beach", Vector3(0, 0, -6.8))
	_talk("Sign", "sign", "isle_sign", "nature_sign", Vector3(-2, 0, 1.5))
	var cut := CutsceneTrigger.new()
	cut.cutscene = "isle_wake"
	cut.radius = 3.0
	_marker("WakeCutscene", cut, Vector3(0, 0, 3))


## The jungle: a winding path between walls of trees; three awakened trees wait in the treeline.
func _isle_jungle() -> void:
	_begin("isle_jungle")
	_mood("explore", Color("#80a070"), 0.4, 0.55, Color("#e0f0c0"), Color("#203018"))
	_ground("Grass", Vector3(0, -0.25, 0), Vector3(20, 0.5, 20), GRASS)
	_edge("Tree", JUNGLE, Vector2(9.5, 9.5), 1.5, [{"side": "s", "from": -1.5, "to": 1.5}, {"side": "n", "from": -1.5, "to": 1.5},
		{"side": "e", "from": -1.5, "to": 1.5}], 21)
	# inner tree walls make an S-shaped path: south gap -> west -> north gap
	for i in 6:
		_prop("WallA%d" % i, JUNGLE[i % JUNGLE.size()], Vector3(-1.0 + i * 1.6, 0, 3.0), i * 40)
	for i in 6:
		_prop("WallB%d" % i, JUNGLE[(i + 3) % JUNGLE.size()], Vector3(1.0 - i * 1.6, 0, -3.0), i * 55)
	_scatter("Brush", BRUSH + ["nature_hanging_moss", "nature_mushroom_red", "nature_flower_redA"], Rect2(-8.5, -8.5, 17, 17), 26,
		[Vector3(0, 7, 2), Vector3(0, -7, 2), Vector3(7, 0, 2), Vector3(-5, 0, 2.2), Vector3(5, 5.5, 2), Vector3(-5, -5.5, 2)], 22)
	_spawn("Start", "start", Vector3(0, 0, 7.5))
	_spawn("FromBeach", "from_beach", Vector3(0, 0, 7.5))
	_spawn("FromCamp", "from_camp", Vector3(0, 0, -7.5))
	_spawn("FromGrove", "from_grove", Vector3(7.5, 0, 0))
	_exit("ToBeach", "isle_beach", "from_jungle", Vector3(0, 0, 9.3))
	_exit("ToCamp", "isle_camp", "from_jungle", Vector3(0, 0, -9.3))
	_exit("ToGrove", "isle_grove", "from_jungle", Vector3(9.3, 0, 0))
	_prop("SignGrove", "nature_sign", Vector3(8.0, 0, -1.4), -90)
	_prop("SignCamp", "nature_sign", Vector3(1.4, 0, -8.0), 0)
	for p in [Vector3(4.5, 0, 5.2), Vector3(-6.5, 0, 0.8), Vector3(-2.5, 0, -5.4)]:
		var t := _unit("AwakenedTree%d" % (int(p.x) + 10), "awakened_tree", p, "neutral", "aggressive")
		t.group = "jungle_trees"
		t.hostile_flag = "jungle_trees_hostile"   # wake on a failed check (isle_jungle_trees dialogue)
	for e in [["FromBeachScene", Vector3(0, 0, 6.2)], ["FromCampScene", Vector3(0, 0, -6.2)], ["FromGroveScene", Vector3(6.2, 0, 0)]]:
		var cut := CutsceneTrigger.new()
		cut.cutscene = "isle_jungle_trees"
		cut.radius = 2.0
		_marker(e[0], cut, e[1])


## The clearing: the lizardfolk clan's tents, the healing pool under the waterfall, the mountain path.
func _isle_camp() -> void:
	_begin("isle_camp")
	_mood("explore", Color("#a0b890"), 0.5, 0.75, Color("#fff0d0"), Color("#305028"))
	_ground("Clearing", Vector3(0, -0.25, 0), Vector3(20, 0.5, 18), GRASS)
	_ground("Dirt", Vector3(0, -0.24, 1), Vector3(9, 0.5, 7), SAND)
	_ground("Pool", Vector3(6.5, -0.2, -6.2), Vector3(4, 0.5, 2.6), WATER)
	_edge("Tree", JUNGLE, Vector2(10, 9), 1.6, [{"side": "s", "from": -1.5, "to": 1.5}, {"side": "w", "from": -1.5, "to": 1.5},
		{"side": "n", "from": 7.5, "to": 10}], 31)
	_block("Cliff", Vector3(-1, 1.5, -8.6), Vector3(17, 3.0, 1.0), "wall")
	(geo.get_node("Cliff") as PSXBlock).texture = load(STONE) if ResourceLoader.exists(STONE) else null
	_prop("Waterfall", "nature_cliff_waterfall_rock", Vector3(6.5, 0, -8.2), 0)
	for i in 6:
		var a := TAU * i / 6.0
		_prop("Tent%d" % i, "nature_tent_detailedOpen" if i % 2 == 0 else "nature_tent_smallOpen",
			Vector3(cos(a) * 4.2, 0, 1 + sin(a) * 3.2), rad_to_deg(-a) - 90)
	_prop("Fire", "nature_campfire_stones", Vector3(0, 0, 1), 0)
	_prop("Logs", "nature_log_stack", Vector3(-6.5, 0, 5.5), 20)
	_prop("Stumps", "nature_stump_round", Vector3(-7.5, 0, 3.5), 0)
	_prop("Stump2", "nature_stump_old", Vector3(-5.8, 0, 6.8), 0)
	_spawn("Start", "start", Vector3(0, 0, 7.5))
	_spawn("FromJungle", "from_jungle", Vector3(0, 0, 7.5))
	_spawn("FromGrove", "from_grove", Vector3(-8, 0, 0))
	_spawn("FromMountain", "from_mountain", Vector3(8.6, 0, -6.6))
	_exit("ToJungle", "isle_jungle", "from_camp", Vector3(0, 0, 9.2))
	_exit("ToGrove", "isle_grove", "from_camp", Vector3(-9.8, 0, 0))
	_prop("SignGrove", "nature_sign", Vector3(-8.6, 0, 1.4), 90)
	_prop("SignMountain", "nature_sign", Vector3(7.6, 0, -7.0), 0)
	_exit("ToMountain", "isle_mountain", "from_camp", Vector3(9.0, 0, -8.4))
	_talk("Pool", "pool", "isle_pool", "", Vector3(6.5, 0, -6.2))
	var chief := _unit("Chief", "lizardfolk_chief", Vector3(0.5, 0, -1.2), "neutral", "aggressive")
	chief.dialogue = "isle_chief"
	var hurt := _unit("Wounded", "lizardfolk_wounded", Vector3(-3.2, 0, 3.6), "neutral", "cautious")
	hurt.dialogue = "isle_wounded"
	var spots := [Vector3(2.5, 0, -0.5), Vector3(-2.0, 0, -0.8), Vector3(3.0, 0, 3.2), Vector3(-4.6, 0, 0.6)]   # + chief + wounded = 6
	for i in spots.size():
		var l := _unit("Lizardfolk%d" % (i + 1), "lizardfolk", spots[i], "neutral", "aggressive")
		l.dialogue = "isle_chief"   # anyone in the clan sends you to the chief
	for n in ["Chief", "Wounded"] + range(1, spots.size() + 1).map(func(k): return "Lizardfolk%d" % k):
		var u: UnitSpawn = room_root.get_node(str(n))
		u.group = "clan"
		u.hostile_flag = "clan_hostile"


## The dryad's grove: a ring of old trees, the stolen tools, the dryad herself.
func _isle_grove() -> void:
	_begin("isle_grove")
	_mood("explore", Color("#90c0a0"), 0.45, 0.5, Color("#d0ffd0"), Color("#183020"))
	_ground("Moss", Vector3(0, -0.25, 0), Vector3(14, 0.5, 14), GRASS)
	_edge("Tree", JUNGLE, Vector2(6.5, 6.5), 1.3, [{"side": "e", "from": -1.5, "to": 1.5}, {"side": "w", "from": -1.5, "to": 1.5}], 41)
	_scatter("Flower", ["nature_flower_purpleA", "nature_flower_yellowA", "nature_mushroom_tanGroup", "nature_plant_bushSmall"],
		Rect2(-5, -5, 10, 10), 14, [Vector3(0, 0, 2.0), Vector3(5, 0, 1.6), Vector3(-5, 0, 1.6)], 42)
	_prop("HeartTree", "nature_tree_fat", Vector3(0, 0, -3.5), 0)
	_spawn("Start", "start", Vector3(5.2, 0, 0))
	_spawn("FromCamp", "from_camp", Vector3(5.2, 0, 0))
	_spawn("FromJungle", "from_jungle", Vector3(-5.2, 0, 0))
	_exit("ToCamp", "isle_camp", "from_grove", Vector3(6.6, 0, 0))
	_exit("ToJungle", "isle_jungle", "from_grove", Vector3(-6.6, 0, 0))
	var dr := _unit("Dryad", "dryad", Vector3(0, 0, -1.8), "neutral", "cautious")
	dr.dialogue = "isle_dryad"
	dr.group = "dryad"
	dr.hostile_flag = "dryad_hostile"
	var cache := InteractableSpawn.new()
	cache.kind = "chest"
	cache.contents = "lizardfolk_tools:1"
	cache.prop = "nature_log_stack"
	_marker("StolenTools", cache, Vector3(-2.5, 0, -3.2))


## The mountain path: three terraces up the rock joined by ramps (a switchback); the stone giant
## keeps watch on the middle terrace. Terraces: base z 4..10 (0 m), T1 z -1..4 (1.5 m), T2 z -6..-1 (3 m), T3 z -11..-6 (4.5 m).
func _isle_mountain() -> void:
	_begin("isle_mountain")
	_mood("explore", Color("#b0b0c0"), 0.5, 0.85, Color("#fff8e8"), Color("#8098b8"))
	_ground("Base", Vector3(0, -0.25, 7), Vector3(16, 0.5, 6), STONE)
	_block("Terrace1", Vector3(0, 0.75, 1.5), Vector3(16, 1.5, 5), "platform")
	_block("Terrace2", Vector3(0, 1.5, -3.5), Vector3(16, 3.0, 5), "platform")
	_block("Terrace3", Vector3(0, 2.25, -8.5), Vector3(16, 4.5, 5), "platform")
	for n in ["Terrace1", "Terrace2", "Terrace3"]:
		(geo.get_node(n) as PSXBlock).texture = load(STONE) if ResourceLoader.exists(STONE) else null
	# ramps rise 1.5 m over ~4.3 m toward -z (rotation +19.5); each high end meets the next terrace's edge
	for r in [["Ramp1", Vector3(5.5, 0.72, 6.17)], ["Ramp2", Vector3(-5.5, 2.22, 1.17)], ["Ramp3", Vector3(5.5, 3.72, -3.83)]]:
		var rb := PSXBlock.make("ramp")
		rb.name = r[0]
		rb.position = r[1]
		rb.rotation_degrees = Vector3(19.5, 0, 0)
		(rb as PSXBlock).texture = load(STONE) if ResourceLoader.exists(STONE) else null
		_add(geo, rb)
	_scatter("Boulder", ["nature_rock_largeA", "nature_rock_largeB", "nature_rock_tallA"], Rect2(-7.5, 5, 15, 4.5), 4,
		[Vector3(0, 8.5, 1.8), Vector3(5.5, 7, 1.6)], 51)
	for i in 4:   # rocks along each terrace's back wall (on its top)
		_prop("CragA%d" % i, ROCKS[i % ROCKS.size()], Vector3(-6 + i * 3.6, 1.5, -0.7), i * 50)
		_prop("CragB%d" % i, ROCKS[(i + 2) % ROCKS.size()], Vector3(-6.5 + i * 3.2, 3.0, -5.6), i * 70)
	_spawn("Start", "start", Vector3(0, 0, 8.5))
	_spawn("FromCamp", "from_camp", Vector3(0, 0, 8.5))
	_spawn("FromSummit", "from_summit", Vector3(0, 4.5, -9))
	_exit("ToCamp", "isle_camp", "from_mountain", Vector3(0, 0, 9.8))
	_exit("ToSummit", "isle_summit", "from_mountain", Vector3(0, 4.5, -10.6))
	var g := _unit("StoneGiant", "stone_giant", Vector3(-1.5, 3.0, -3.8), "neutral", "aggressive")
	g.group = "giant"
	g.hostile_flag = "giant_hostile"   # hostile once the giant scene says so (or you come back after a fight)
	var cut := CutsceneTrigger.new()
	cut.cutscene = "isle_giant"
	cut.radius = 2.5
	_marker("GiantScene", cut, Vector3(0, 0, 6.5))


## The summit: a grove ringing the flat top, the altar on its dais, the treant among the trees.
func _isle_summit() -> void:
	_begin("isle_summit")
	_mood("explore", Color("#d0d0e8"), 0.6, 1.0, Color("#fff8f0"), Color("#a0b8e0"))
	_ground("Top", Vector3(0, -0.25, 0), Vector3(16, 0.5, 16), GRASS)
	_block("Dais", Vector3(0, 0.25, -3), Vector3(4, 0.5, 3), "platform")
	(geo.get_node("Dais") as PSXBlock).texture = load(STONE) if ResourceLoader.exists(STONE) else null
	_edge("Tree", JUNGLE + PALMS, Vector2(7.5, 7.5), 1.7, [{"side": "s", "from": -1.5, "to": 1.5}], 61)
	_prop("Column1", "nature_statue_column", Vector3(-2.6, 0, -4.2), 0)
	_prop("Column2", "nature_statue_columnDamaged", Vector3(2.6, 0, -4.2), 0)
	_spawn("Start", "start", Vector3(0, 0, 6))
	_spawn("FromMountain", "from_mountain", Vector3(0, 0, 6))
	_exit("ToMountain", "isle_mountain", "from_summit", Vector3(0, 0, 7.6))
	_talk("Altar", "altar", "isle_altar", "graveyard_altar_stone", Vector3(0, 0.5, -3.2))
	var tr := _unit("Treant", "treant", Vector3(-4.5, 0, -2.0), "neutral", "aggressive")
	tr.dialogue = "isle_treant"
	tr.group = "treant"
	tr.hostile_flag = "treant_hostile"
	# Animate Trees is the treant's own ability now (summons two awakened trees in the fight)
	var cut := CutsceneTrigger.new()
	cut.cutscene = "isle_treant_wakes"
	cut.radius = 2.5
	_marker("TreantWakes", cut, Vector3(0, 0, 0.5))
