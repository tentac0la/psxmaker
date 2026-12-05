extends "res://tools/build_isle_rooms.gd"
## One-off: generates the BRP horror adventure rooms (rooms/brp_*.tscn) ONLY, then quits.
##     godot --headless --path . res://tools/build_brp_rooms.tscn            # all three (overwrites them)
##     ... -- brp_crypt                                                      # just one
## Reuses the island builder's helpers but never builds the demo or island rooms.
## After the first run, edit the rooms in the editor (PSX Room dock); don't re-run over edited rooms.
## Adventure: data/adventures.json "brp_horror". Art: Kenney Graveyard Kit / Nature Kit (CC0), LPC terrain.

const DUNGEON := "res://art/textures/lpc_terrain_dungeon/010.png"
const CEMENT := "res://art/textures/lpc_terrain_cement/010.png"
const GRAVES := ["graveyard_crypt_small", "graveyard_coffin", "graveyard_bench"]


func _ready() -> void:
	var only: Array = Array(OS.get_cmdline_user_args()).filter(func(a): return str(a).begins_with("brp_"))
	for id in ["brp_churchyard", "brp_crypt", "brp_sanctum"]:
		if only.is_empty() or id in only:
			call("_" + id)
			await _save(id)
	get_tree().quit()


func _tex(n: String, path: String) -> void:
	(geo.get_node(n) as PSXBlock).texture = load(path) if ResourceLoader.exists(path) else null


## Churchyard: start, the notice, an open grave, wolves among the stones, the crypt door north.
func _brp_churchyard() -> void:
	_begin("brp_churchyard")
	_mood("explore", Color("#7080a0"), 0.35, 0.3, Color("#a0b0d0"), Color("#101020"))
	_ground("Grass", Vector3(0, -0.25, 0), Vector3(18, 0.5, 16), GRASS)
	_edge("Tree", ["nature_tree_default_dark", "nature_tree_oak_dark"], Vector2(8.5, 7.5), 1.6, [{"side": "n", "from": -1.5, "to": 1.5}], 71)
	for i in 6:
		_prop("Fence%d" % i, "graveyard_fence", Vector3(-6 + i * 2.4, 0, 2.0), 0)
	_scatter("Grave", GRAVES, Rect2(-7, -6, 14, 7), 8, [Vector3(0, -6, 2.0), Vector3(2, -2, 1.5)], 72)
	_spawn("Start", "start", Vector3(0, 0, 5.5))
	_spawn("FromCrypt", "from_crypt", Vector3(0, 0, -5.5))
	_exit("ToCrypt", "brp_crypt", "from_churchyard", Vector3(0, 0, -7.3))
	_talk("Notice", "sign", "brp_notice", "nature_sign", Vector3(-2, 0, 4.5))
	_talk("Grave", "sign", "brp_grave", "graveyard_coffin", Vector3(2, 0, -2))
	_unit("Wolf1", "brp_wolf", Vector3(-4, 0, -4), "enemy", "aggressive")
	_unit("Wolf2", "brp_wolf", Vector3(4, 0, -5), "enemy", "aggressive")


## Crypt: dungeon floor, bones, the dead that walk, a chest of supplies.
func _brp_crypt() -> void:
	_begin("brp_crypt")
	_mood("explore", Color("#605870"), 0.3, 0.1, Color("#806080"), Color("#000000"))
	_ground("Floor", Vector3(0, -0.25, 0), Vector3(12, 0.5, 14), DUNGEON)
	for w in [["WallW", Vector3(-6.2, 1.5, 0), Vector3(0.4, 3, 14)], ["WallE", Vector3(6.2, 1.5, 0), Vector3(0.4, 3, 14)],
			["WallN1", Vector3(-3.6, 1.5, -7.2), Vector3(5, 3, 0.4)], ["WallN2", Vector3(3.6, 1.5, -7.2), Vector3(5, 3, 0.4)]]:
		_block(w[0], w[1], w[2], "wall")
		_tex(w[0], CEMENT)
	for i in 4:
		_prop("Column%d" % i, "dungeon_column", Vector3(-3 if i % 2 == 0 else 3, 0, -3 + (i / 2) * 5), 0)
	_prop("Coffin1", "graveyard_coffin", Vector3(-4.5, 0, 1), 90)
	_prop("Coffin2", "graveyard_coffin", Vector3(4.5, 0, 1), 90)
	_spawn("Start", "start", Vector3(0, 0, 4.6))
	_spawn("FromChurchyard", "from_churchyard", Vector3(0, 0, 4.6))
	_spawn("FromSanctum", "from_sanctum", Vector3(0, 0, -4.6))
	_exit("ToChurchyard", "brp_churchyard", "from_crypt", Vector3(0, 0, 6.8))
	_exit("ToSanctum", "brp_sanctum", "from_crypt", Vector3(0, 0, -6.9))
	_talk("Bones", "sign", "brp_bones", "dungeon_rocks", Vector3(1.5, 0, 3.5))
	var chest := InteractableSpawn.new()
	chest.kind = "chest"
	chest.contents = "brp_holy_water:2, brp_first_aid_kit:1, brp_tonic:1"
	chest.prop = "dungeon_chest"
	_marker("Supplies", chest, Vector3(-4.5, 0, 4.5))
	_unit("Skeleton1", "brp_skeleton", Vector3(-2, 0, -3), "enemy", "aggressive")
	_unit("Skeleton2", "brp_skeleton", Vector3(2, 0, -3), "enemy", "aggressive")
	_unit("Zombie", "brp_zombie", Vector3(0, 0, -5), "enemy", "aggressive")


## Sanctum: the altar on its dais.
func _brp_sanctum() -> void:
	_begin("brp_sanctum")
	_mood("explore", Color("#806070"), 0.35, 0.15, Color("#c08080"), Color("#000000"))
	_ground("Floor", Vector3(0, -0.25, 0), Vector3(10, 0.5, 10), DUNGEON)
	_block("Dais", Vector3(0, 0.25, -2.5), Vector3(4, 0.5, 3), "platform")
	_tex("Dais", CEMENT)
	_block("DaisStep", Vector3(0, 0.125, -0.6), Vector3(2.4, 0.25, 0.8), "platform")   # one navmesh climb (0.25) per step
	_tex("DaisStep", CEMENT)
	_edge("Col", ["dungeon_column"], Vector2(4.5, 4.5), 2.2, [{"side": "s", "from": -1.5, "to": 1.5}], 81)
	_spawn("Start", "start", Vector3(0, 0, 2.0))
	_spawn("FromCrypt", "from_crypt", Vector3(0, 0, 2.0))
	_exit("ToCrypt", "brp_crypt", "from_sanctum", Vector3(0, 0, 4.7))
	_talk("Altar", "altar", "brp_altar", "graveyard_altar_stone", Vector3(0, 0.5, -2.2))
