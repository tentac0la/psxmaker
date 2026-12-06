extends "res://tools/build_isle_rooms.gd"
## One-off: generates the PbtA rooms (rooms/pbta_*.tscn) ONLY, then quits.
##     godot --headless --path . res://tools/build_pbta_rooms.tscn            # all (overwrites them)
##     ... -- pbta_hunt_crypt                                                 # just one
## Reuses the island builder's helpers; never builds the demo, island or BRP rooms.
## Adventures: data/adventures.json "pbta_hunters" (4 rooms) and one demo room per other pack.
## Art already in the repo: Kenney Graveyard / Nature / Mini Dungeon kits (CC0), LPC terrain (CC-BY-SA / GPL).

const DUNGEON := "res://art/textures/lpc_terrain_dungeon/010.png"
const CEMENT := "res://art/textures/lpc_terrain_cement/010.png"
const DIRT := "res://art/textures/lpc_terrain_dirt/010.png"
const GRAVES := ["graveyard_crypt_small", "graveyard_coffin", "graveyard_bench"]
const ROOMS := ["pbta_hunt_town", "pbta_hunt_graveyard", "pbta_hunt_chapel", "pbta_hunt_crypt",
	"pbta_capes_demo", "pbta_neon_demo", "pbta_ashlands_demo", "pbta_hearth_demo"]
const SIGN_NAMES := {"pbta_hunt_town": "Town", "pbta_hunt_graveyard": "Graveyard", "pbta_hunt_chapel": "Chapel", "pbta_hunt_crypt": "Crypt"}


func _ready() -> void:
	var only: Array = Array(OS.get_cmdline_user_args()).filter(func(a): return str(a).begins_with("pbta_"))
	for id in ROOMS:
		if only.is_empty() or id in only:
			if id.ends_with("_demo"):
				_demo(id)
			else:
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


func _walls(w: float, d: float) -> void:
	for x in [["WallW", Vector3(-w / 2 - 0.2, 1.5, 0), Vector3(0.4, 3, d)], ["WallE", Vector3(w / 2 + 0.2, 1.5, 0), Vector3(0.4, 3, d)],
			["WallN1", Vector3(-w / 4 - 0.75, 1.5, -d / 2 - 0.2), Vector3(w / 2 - 1.5, 3, 0.4)], ["WallN2", Vector3(w / 4 + 0.75, 1.5, -d / 2 - 0.2), Vector3(w / 2 - 1.5, 3, 0.4)]]:
		_block(x[0], x[1], x[2], "wall")
		_tex(x[0], CEMENT)


## Town square at night: the sheriff (the case, Parley) and the victim (Discern Realities).
func _pbta_hunt_town() -> void:
	_begin("pbta_hunt_town")
	_mood("explore", Color("#7080a0"), 0.4, 0.3, Color("#a0b0d0"), Color("#101020"))
	_ground("Square", Vector3(0, -0.25, 0), Vector3(16, 0.5, 14), DIRT)
	_edge("Tree", ["nature_tree_default_dark", "nature_tree_oak_dark"], Vector2(7.5, 6.5), 1.6, [{"side": "n", "from": -1.5, "to": 1.5}], 91)
	_spawn("Start", "start", Vector3(0, 0, 4.5))
	_spawn("FromGraveyard", "from_graveyard", Vector3(0, 0, -4.5))
	_pexit("ToGraveyard", "pbta_hunt_graveyard", "from_town", Vector3(0, 0, -6.4))
	var sh := _unit("Sheriff", "pbta_hunters_sheriff", Vector3(-2.5, 0, 1), "neutral", "cautious")
	sh.dialogue = "pbta_hunt_sheriff"
	_talk("Body", "sign", "pbta_hunt_body", "graveyard_coffin", Vector3(2.5, 0, 0))


## Graveyard: ghouls among the stones, the old tomb (Spout Lore).
func _pbta_hunt_graveyard() -> void:
	_begin("pbta_hunt_graveyard")
	_mood("explore", Color("#607090"), 0.35, 0.25, Color("#a0b0d0"), Color("#080810"))
	_ground("Grass", Vector3(0, -0.25, 0), Vector3(18, 0.5, 16), GRASS)
	_edge("Tree", ["nature_tree_default_dark", "nature_tree_oak_dark"], Vector2(8.5, 7.5), 1.6,
		[{"side": "n", "from": -1.5, "to": 1.5}, {"side": "s", "from": -1.5, "to": 1.5}], 92)
	_scatter("Grave", GRAVES, Rect2(-7, -6, 14, 9), 7, [Vector3(0, -6, 2.0), Vector3(0, 5.5, 2.0), Vector3(-3, -1, 1.5)], 93)
	_spawn("Start", "start", Vector3(0, 0, 5.5))
	_spawn("FromTown", "from_town", Vector3(0, 0, 5.5))
	_spawn("FromChapel", "from_chapel", Vector3(0, 0, -5.5))
	_pexit("ToTown", "pbta_hunt_town", "from_graveyard", Vector3(0, 0, 7.3))
	_pexit("ToChapel", "pbta_hunt_chapel", "from_graveyard", Vector3(0, 0, -7.3))
	_talk("Tomb", "sign", "pbta_hunt_tomb", "graveyard_crypt_small", Vector3(-3, 0, -1))
	_unit("Ghoul1", "pbta_hunters_ghoul", Vector3(3, 0, -3), "enemy", "aggressive")
	_unit("Ghoul2", "pbta_hunters_ghoul", Vector3(-4, 0, -4), "enemy", "aggressive")
	_unit("WightWolf", "pbta_hunters_wight_wolf", Vector3(5, 0, -5), "enemy", "aggressive")


## Chapel: the walking dead, the coffin to sanctify (needs two clues).
func _pbta_hunt_chapel() -> void:
	_begin("pbta_hunt_chapel")
	_mood("explore", Color("#706070"), 0.35, 0.15, Color("#c0a0a0"), Color("#000000"))
	_ground("Floor", Vector3(0, -0.25, 0), Vector3(12, 0.5, 14), DUNGEON)
	_walls(12, 14)
	_block("Dais", Vector3(-3.2, 0.25, -3.5), Vector3(3.6, 0.5, 2.5), "platform")   # off to the side: the aisle to the back exit stays clear
	_tex("Dais", CEMENT)
	_block("DaisStep", Vector3(-3.2, 0.125, -1.85), Vector3(2.4, 0.25, 0.8), "platform")   # one navmesh climb (0.25) per step
	_tex("DaisStep", CEMENT)
	_spawn("Start", "start", Vector3(0, 0, 5))
	_spawn("FromGraveyard", "from_graveyard", Vector3(0, 0, 5))
	_spawn("FromCrypt", "from_crypt", Vector3(0, 0, -5.8))
	_pexit("ToGraveyard", "pbta_hunt_graveyard", "from_chapel", Vector3(0, 0, 6.8))
	_pexit("ToCrypt", "pbta_hunt_crypt", "from_chapel", Vector3(0, 0, -6.9))
	_talk("Coffin", "sign", "pbta_hunt_coffin", "graveyard_coffin", Vector3(-3.2, 0.5, -3.5))
	_unit("Zombie1", "pbta_hunters_zombie", Vector3(-2.5, 0, -1), "enemy", "aggressive")
	_unit("Zombie2", "pbta_hunters_zombie", Vector3(2.5, 0, -1), "enemy", "aggressive")


## Crypt: the vampire (immune until its coffin is sanctified, then the exposed one), the end.
func _pbta_hunt_crypt() -> void:
	_begin("pbta_hunt_crypt")
	_mood("explore", Color("#605870"), 0.3, 0.1, Color("#806080"), Color("#000000"))
	_ground("Floor", Vector3(0, -0.25, 0), Vector3(10, 0.5, 10), DUNGEON)
	_walls(10, 10)
	_spawn("Start", "start", Vector3(0, 0, 3.5))
	_spawn("FromChapel", "from_chapel", Vector3(0, 0, 3.5))
	_pexit("ToChapel", "pbta_hunt_chapel", "from_crypt", Vector3(0, 0, 4.8))
	_talk("Ashes", "altar", "pbta_hunt_end", "graveyard_altar_stone", Vector3(0, 0, -3.8))
	var v := _unit("Vampire", "pbta_hunters_vampire", Vector3(0, 0, -2), "enemy", "aggressive")
	v.when = "!vampire_weakness"
	var ve := _unit("VampireExposed", "pbta_hunters_vampire_exposed", Vector3(0, 0, -2), "enemy", "aggressive")
	ve.when = "vampire_weakness"


const DEMO := {
	"pbta_capes_demo": ["pbta_capes_goon", "pbta_capes_rival", "m_spy", "#a0a0c0"],
	"pbta_neon_demo": ["pbta_neon_guard", "pbta_neon_drone", "m_spy", "#a070c0"],
	"pbta_ashlands_demo": ["pbta_ashlands_raider", "pbta_ashlands_hound", "m_scout", "#c0a070"],
	"pbta_hearth_demo": ["pbta_hearth_goose", "pbta_hearth_fox", "m_priest", "#c0d0a0"],
}


## One-room demo: a speaker sign (two checks and the ending) and two threats to fight.
func _demo(id: String) -> void:
	var d: Array = DEMO[id]
	_begin(id)
	_mood("explore", Color(str(d[3])), 0.5, 0.6, Color("#fff0d0"), Color("#202028"))
	_ground("Ground", Vector3(0, -0.25, 0), Vector3(14, 0.5, 12), DIRT if id != "pbta_hearth_demo" else GRASS)
	_edge("Edge", ["nature_tree_default", "nature_rock_largeA", "nature_plant_bushLarge"], Vector2(6.5, 5.5), 1.6, [], 94)
	_spawn("Start", "start", Vector3(0, 0, 3.8))
	_talk("Talk", "sign", id, "nature_sign", Vector3(-2.5, 0, 1.5))
	_unit("Threat1", str(d[0]), Vector3(3, 0, -3), "enemy", "aggressive")
	_unit("Threat2", str(d[1]), Vector3(-3, 0, -3.5), "enemy", "aggressive")
