extends "res://tools/build_isle_rooms.gd"
## One-off: generates the Ironsworn rooms (rooms/ironsworn_*.tscn) ONLY, then quits.
##     godot --headless --path . res://tools/build_ironsworn_rooms.tscn            # all four (overwrites them)
##     ... -- ironsworn_ford                                                       # just one
## Reuses the island builder's helpers; never builds the demo, island, BRP or PbtA rooms.
## Art already in the repo: Kenney Nature kit (CC0), LPC terrain (CC-BY-SA / GPL).

const DIRT := "res://art/textures/lpc_terrain_dirt/010.png"
const ROOMS := ["ironsworn_hollow", "ironsworn_trail", "ironsworn_ford", "ironsworn_barrow"]
const SIGN_NAMES := {"ironsworn_hollow": "Hollow", "ironsworn_trail": "Trail", "ironsworn_ford": "Ford", "ironsworn_barrow": "Barrow"}
const TREES := ["nature_tree_default_dark", "nature_tree_oak_dark", "nature_tree_tall"]


func _ready() -> void:
	var only: Array = Array(OS.get_cmdline_user_args()).filter(func(a): return str(a).begins_with("ironsworn_"))
	for id in ROOMS:
		if only.is_empty() or id in only:
			call("_" + id)
			await _save(id)
	get_tree().quit()


func _tex(n: String, path: String) -> void:
	(geo.get_node(n) as PSXBlock).texture = load(path) if ResourceLoader.exists(path) else null


func _pexit(n: String, to_room: String, to_spawn: String, pos: Vector3) -> void:
	var ex := RoomExit.new()
	ex.to_room = to_room
	ex.to_spawn = to_spawn
	ex.label = str(SIGN_NAMES.get(to_room, ""))
	ex.radius = 1.2
	_marker(n, ex, pos)


## The hollow: the elder (swears the vow), the oracle stone, a supply cache.
func _ironsworn_hollow() -> void:
	_begin("ironsworn_hollow")
	_mood("explore", Color("#90a080"), 0.45, 0.5, Color("#f0e0c0"), Color("#202818"))
	_ground("Grass", Vector3(0, -0.25, 0), Vector3(16, 0.5, 14), GRASS)
	_edge("Tree", TREES, Vector2(7.5, 6.5), 1.6, [{"side": "n", "from": -1.5, "to": 1.5}], 111)
	_spawn("Start", "start", Vector3(0, 0, 4.5))
	_spawn("FromTrail", "from_trail", Vector3(0, 0, -4.5))
	_pexit("ToTrail", "ironsworn_trail", "from_hollow", Vector3(0, 0, -6.4))
	var el := _unit("Elder", "ironsworn_elder", Vector3(-2.5, 0, 0.5), "neutral", "cautious")
	el.dialogue = "ironsworn_elder"
	_talk("OracleStone", "sign", "ironsworn_oracle_stone", "nature_rock_tallA", Vector3(3, 0, -1))
	_talk("Cache", "sign", "ironsworn_cache", "nature_log_stack", Vector3(3.5, 0, 2.5))


## The trail: a waystone (Undertake a Journey) and a campfire (Make Camp).
func _ironsworn_trail() -> void:
	_begin("ironsworn_trail")
	_mood("explore", Color("#8090a0"), 0.4, 0.4, Color("#e0e0d0"), Color("#182028"))
	# grass either side of the path, not under it: overlapping floors 1 cm apart z-fought (flicker)
	_ground("GrassW", Vector3(-4.75, -0.25, 0), Vector3(6.5, 0.5, 18), GRASS)
	_ground("GrassE", Vector3(4.75, -0.25, 0), Vector3(6.5, 0.5, 18), GRASS)
	_ground("Path", Vector3(0, -0.25, 0), Vector3(3, 0.5, 18), DIRT)
	_edge("Tree", TREES, Vector2(7.5, 8.5), 1.6, [{"side": "n", "from": -1.5, "to": 1.5}, {"side": "s", "from": -1.5, "to": 1.5}], 112)
	_spawn("Start", "start", Vector3(0, 0, 6.5))
	_spawn("FromHollow", "from_hollow", Vector3(0, 0, 6.5))
	_spawn("FromFord", "from_ford", Vector3(0, 0, -6.5))
	_pexit("ToHollow", "ironsworn_hollow", "from_trail", Vector3(0, 0, 8.4))
	_pexit("ToFord", "ironsworn_ford", "from_trail", Vector3(0, 0, -8.4))
	_talk("Waystone", "sign", "ironsworn_waystone", "nature_rock_tallB", Vector3(-2.5, 0, 0))
	_prop("Fire", "nature_campfire_stones", Vector3(3, 0, 2), 0)
	_talk("Campfire", "sign", "ironsworn_campfire", "nature_log_stack", Vector3(4.2, 0, 2.6))


## The ford: wolves (Face Danger to slip past, or fight).
func _ironsworn_ford() -> void:
	_begin("ironsworn_ford")
	_mood("explore", Color("#7090a0"), 0.4, 0.4, Color("#d0e0f0"), Color("#102030"))
	# the river is a sunken channel (0.6 m down, past the navmesh's 0.25 m climb): no wading across,
	# only the Crossing (Face Danger) on either bank takes you over
	_ground("BankS", Vector3(0, -0.25, 4.75), Vector3(16, 0.5, 6.5), GRASS)
	_ground("BankN", Vector3(0, -0.25, -4.75), Vector3(16, 0.5, 6.5), GRASS)
	_ground("River", Vector3(0, -0.85, 0), Vector3(16, 0.5, 3), WATER)
	for i in 3:
		_prop("Stone%d" % i, "nature_rock_smallc", Vector3(-0.3 + i * 0.3, -0.6, -1.0 + i * 1.0), i * 40.0)
	_edge("Tree", TREES, Vector2(7.5, 7.5), 1.6, [{"side": "n", "from": -1.5, "to": 1.5}, {"side": "s", "from": -1.5, "to": 1.5}], 113)
	_spawn("Start", "start", Vector3(0, 0, 5.5))
	_spawn("FromTrail", "from_trail", Vector3(0, 0, 5.5))
	_spawn("FromBarrow", "from_barrow", Vector3(0, 0, -5.5))
	_pexit("ToTrail", "ironsworn_trail", "from_ford", Vector3(0, 0, 7.4))
	_pexit("ToBarrow", "ironsworn_barrow", "from_ford", Vector3(0, 0, -7.4))
	_spawn("NorthBank", "north_bank", Vector3(0, 0, -2.4))
	_spawn("SouthBank", "south_bank", Vector3(0, 0, 2.4))
	_talk("Crossing", "sign", "ironsworn_crossing", "nature_sign", Vector3(-1.6, 0, 2.2))
	_talk("CrossingBack", "sign", "ironsworn_crossing_back", "nature_sign", Vector3(1.6, 0, -2.2))
	for i in 2:
		var w := _unit("Wolf%d" % (i + 1), "ironsworn_wolf", Vector3(-2.5 + i * 5.0, 0, -3.5), "neutral", "aggressive")
		w.group = "wolves"
		w.dialogue = "ironsworn_wolves"
	var watch := CutsceneTrigger.new()   # coming up the north bank by the wolves rolls Face Danger without asking
	watch.cutscene = "ironsworn_wolves_watch"
	watch.radius = 2.2
	_marker("WolvesWatch", watch, Vector3(0, 0, -3.0))


## The barrow: a raider chief and two raiders (Compel or fight), and the relic on its altar.
func _ironsworn_barrow() -> void:
	_begin("ironsworn_barrow")
	_mood("explore", Color("#706070"), 0.35, 0.2, Color("#c0a0a0"), Color("#000000"))
	_ground("Mound", Vector3(0, -0.25, 0), Vector3(14, 0.5, 14), DIRT)
	_edge("Rock", ROCKS, Vector2(6.5, 6.5), 1.8, [{"side": "s", "from": -1.5, "to": 1.5}], 114)
	_spawn("Start", "start", Vector3(0, 0, 5))
	_spawn("FromFord", "from_ford", Vector3(0, 0, 5))
	_pexit("ToFord", "ironsworn_ford", "from_barrow", Vector3(0, 0, 6.9))
	_talk("Relic", "altar", "ironsworn_relic", "graveyard_altar_stone", Vector3(0, 0, -4.2))   # props.json ids are lower case
	var ids := ["ironsworn_raider_chief", "ironsworn_raider", "ironsworn_raider"]
	var spots := [Vector3(0, 0, -2.2), Vector3(-3, 0, -1.2), Vector3(3, 0, -1.2)]
	for i in 3:
		var u := _unit("Raider%d" % i, ids[i], spots[i], "neutral", "aggressive")
		u.group = "raiders"
		u.dialogue = "ironsworn_raiders"
