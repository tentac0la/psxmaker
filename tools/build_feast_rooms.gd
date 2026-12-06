extends "res://tools/build_isle_rooms.gd"
## One-off: generates the Cairn "A Feast for Flies" rooms (rooms/ff_*.tscn) ONLY, then quits.
##     godot --headless --path . res://tools/build_feast_rooms.tscn          # all (overwrites them)
##     ... -- ff_crypt                                                      # just one
## Adventure: data/adventures.json "cairn_feast". Adventure by Fritz-Julius Grafe (CC BY-SA 4.0); layout is our own, not the published map.
## Art already in the repo: Kenney Nature / Mini Dungeon kits (CC0), LPC terrain and objects (CC-BY-SA / GPL).

const DUNGEON := "res://art/textures/lpc_terrain_dungeon/010.png"
const CEMENT := "res://art/textures/lpc_terrain_cement/010.png"
const DIRT := "res://art/textures/lpc_terrain_dirt/010.png"
const BRACKISH := "res://art/textures/lpc_terrain_brackish/010.png"
const FLOOR := "res://art/textures/lpc_castle_castlefloors/010.png"
const ROOMS := ["ff_village", "ff_barrow", "ff_nave", "ff_crypt", "ff_sepulcher"]
const NAMES := {"ff_village": "Tiefenwalde", "ff_barrow": "Barrow", "ff_nave": "Nave", "ff_crypt": "Crypt", "ff_sepulcher": "Sepulcher"}


func _ready() -> void:
	var only: Array = Array(OS.get_cmdline_user_args()).filter(func(a): return str(a).begins_with("ff_"))
	for id in ROOMS:
		if only.is_empty() or id in only:
			call("_" + id)
			await _save(id)
	get_tree().quit()


func _tex(n: String, path: String) -> void:
	(geo.get_node(n) as PSXBlock).texture = load(path) if ResourceLoader.exists(path) else null


func _texb(n: String, c: Vector3, s: Vector3, path: String) -> void:
	_block(n, c, s, "wall")
	_tex(n, path)


func _pexit(n: String, to_room: String, to_spawn: String, pos: Vector3) -> void:
	var ex := RoomExit.new()
	ex.to_room = to_room
	ex.to_spawn = to_spawn
	ex.label = str(NAMES.get(to_room, ""))
	ex.radius = 1.2
	_marker(n, ex, pos)


## Walls on four sides with a 3 m gap north and/or south.
func _box(w: float, d: float, north: bool, south: bool, tex: String) -> void:
	_texb("WallW", Vector3(-w / 2 - 0.2, 1.5, 0), Vector3(0.4, 3, d), tex)
	_texb("WallE", Vector3(w / 2 + 0.2, 1.5, 0), Vector3(0.4, 3, d), tex)
	for side in [["N", -d / 2 - 0.2, north], ["S", d / 2 + 0.2, south]]:
		if side[2]:
			_texb("Wall%s1" % side[0], Vector3(-w / 4 - 0.75, 1.5, side[1]), Vector3(w / 2 - 1.5, 3, 0.4), tex)
			_texb("Wall%s2" % side[0], Vector3(w / 4 + 0.75, 1.5, side[1]), Vector3(w / 2 - 1.5, 3, 0.4), tex)
		else:
			_texb("Wall%s" % side[0], Vector3(0, 1.5, side[1]), Vector3(w, 3, 0.4), tex)


func _foe(n: String, id: String, pos: Vector3, group: String, dialogue := "") -> void:
	var u := _unit(n, id, pos, "enemy", "aggressive")
	u.group = group
	u.dialogue = dialogue


## Tiefenwalde: the ealdorman and Antonia Markgraf; the barrow path north.
func _ff_village() -> void:
	_begin("ff_village")
	_mood("explore", Color("#8a8a70"), 0.45, 0.5, Color("#e0e0c0"), Color("#505848"))
	_ground("Green", Vector3(0, -0.25, 0), Vector3(18, 0.5, 16), GRASS)
	_edge("Tree", ["nature_tree_default_dark", "nature_tree_oak_dark"], Vector2(8.5, 7.5), 1.6, [{"side": "n", "from": -1.5, "to": 1.5}], 401)
	_prop("Barrel1", "lpc_objects_barrel_01", Vector3(-5, 0, 3))
	_prop("Barrel2", "lpc_objects_barrel_02", Vector3(-5.6, 0, 3.8))
	var d := _unit("Dorr", "cairn_ff_ealdorman", Vector3(-2.5, 0, 0), "neutral", "hold")
	d.dialogue = "ff_dorr"
	var a := _unit("Antonia", "cairn_ff_antonia", Vector3(4, 0, 2), "neutral", "hold")
	a.dialogue = "ff_antonia"
	_spawn("Start", "start", Vector3(0, 0, 4.5))
	_spawn("FromBarrow", "from_barrow", Vector3(0, 0, -4.8))
	_pexit("ToBarrow", "ff_barrow", "from_village", Vector3(0, 0, -7.4))


## Barrow mound: entrance and vestibule (flies, the spear trap, Robin's body).
func _ff_barrow() -> void:
	_begin("ff_barrow")
	_mood("dungeon", Color("#605848"), 0.35, 0.2, Color("#d0c0a0"), Color("#0c0a08"))
	_ground("Floor", Vector3(0, -0.25, 0), Vector3(8, 0.5, 16), DIRT)
	_box(8, 16, true, true, DUNGEON)
	_talk("Robin", "sign", "ff_vestibule", "dungeon_barrel", Vector3(2, 0, -1))
	_unit("Flies", "cairn_ff_flies", Vector3(-1.5, 0, -4), "enemy", "aggressive")
	_spawn("FromVillage", "from_village", Vector3(0, 0, 6.2))
	_spawn("Start", "start", Vector3(0, 0, 6.2))
	_spawn("FromNave", "from_nave", Vector3(0, 0, -6.2))
	_pexit("ToVillage", "ff_village", "from_barrow", Vector3(0, 0, 8.1))
	_pexit("ToNave", "ff_nave", "from_barrow", Vector3(0, 0, -8.1))


## Nave, sanctuary and spring: pool, centipedes, goblins, the statue, the crying wall, a brazier.
func _ff_nave() -> void:
	_begin("ff_nave")
	_mood("dungeon", Color("#585060"), 0.35, 0.2, Color("#c0b0d0"), Color("#08060a"))
	_ground("Floor", Vector3(0, -0.25, 0), Vector3(16, 0.5, 16), DUNGEON)
	_box(16, 16, true, true, CEMENT)
	_ground("Pool", Vector3(-4, -0.2, 2), Vector3(3, 0.5, 3), BRACKISH)
	_talk("Statue", "sign", "ff_statue", "nature_statue_block", Vector3(5, 0, -5))
	_talk("Wall", "sign", "ff_wall", "", Vector3(-7, 0, -5))
	_talk("Brazier1", "sign", "ff_brazier_1", "dungeon_column", Vector3(4, 0, 3))
	_unit("Centipede1", "cairn_ff_centipede", Vector3(-4, 0, -1), "enemy", "aggressive")
	_unit("Centipede2", "cairn_ff_centipede", Vector3(-2, 0, -3), "enemy", "aggressive")
	for p in [["Goblin1", Vector3(2, 0, -2)], ["Goblin2", Vector3(3.5, 0, -1)]]:
		_foe(p[0], "cairn_ff_goblin", p[1], "goblins")
	_spawn("FromBarrow", "from_barrow", Vector3(0, 0, 6.2))
	_spawn("Start", "start", Vector3(0, 0, 6.2))
	_spawn("FromCrypt", "from_crypt", Vector3(0, 0, -6.2))
	_pexit("ToBarrow", "ff_barrow", "from_nave", Vector3(0, 0, 8.1))
	_pexit("ToCrypt", "ff_crypt", "from_nave", Vector3(0, 0, -8.1))


## Crypt and inner sanctum: insectoid cultists, three braziers, the tome, the upside-down stairs.
func _ff_crypt() -> void:
	_begin("ff_crypt")
	_mood("dungeon", Color("#504840"), 0.3, 0.15, Color("#b0d0a0"), Color("#060804"))
	_ground("Floor", Vector3(0, -0.25, 0), Vector3(14, 0.5, 16), DUNGEON)
	_box(14, 16, false, true, CEMENT)
	for i in 3:
		_prop("Sarcophagus%d" % i, "graveyard_coffin", Vector3(-5, 0, -3 + i * 3))
	_talk("Brazier2", "sign", "ff_brazier_2", "dungeon_column", Vector3(5, 0, 4))
	_talk("Brazier3", "sign", "ff_brazier_3", "dungeon_column", Vector3(5, 0, -1))
	_talk("Brazier4", "sign", "ff_brazier_4", "dungeon_column", Vector3(-2, 0, -6))
	_talk("Tome", "sign", "ff_tome", "dungeon_table", Vector3(2, 0, -6))
	_talk("Stairs", "sign", "ff_stairs", "", Vector3(0, 0, -3.5))
	for p in [["Cultist1", Vector3(-2, 0, 0)], ["Cultist2", Vector3(2, 0, 0)], ["Cultist3", Vector3(0, 0, -2)]]:
		_unit(p[0], "cairn_ff_cultist", p[1], "enemy", "aggressive")
	_spawn("FromNave", "from_nave", Vector3(0, 0, 6.2))
	_spawn("Start", "start", Vector3(0, 0, 6.2))
	_pexit("ToNave", "ff_nave", "from_crypt", Vector3(0, 0, 8.1))


## Sepulcher (upside-down): H'thlux on his bone throne, the Shard of Orcus.
func _ff_sepulcher() -> void:
	_begin("ff_sepulcher")
	_mood("dungeon", Color("#405030"), 0.35, 0.15, Color("#c0e0a0"), Color("#040602"))
	_ground("Ceiling", Vector3(0, -0.25, 0), Vector3(12, 0.5, 12), DUNGEON)
	_box(12, 12, false, false, CEMENT)
	_talk("Shard", "sign", "ff_shard", "graveyard_altar_stone", Vector3(0, 0, -4.5))
	_foe("Hthlux", "cairn_ff_hthlux", Vector3(0, 0, -2.5), "hthlux", "ff_hthlux")
	_foe("Flies1", "cairn_ff_flies", Vector3(-2.5, 0, -2), "hthlux")
	_foe("Spider", "cairn_ff_spider", Vector3(2.5, 0, -2), "hthlux")
	_spawn("Start", "start", Vector3(0, 0, 4))
	var cut := CutsceneTrigger.new()
	cut.cutscene = "ff_hthlux_entry"
	cut.radius = 3.0
	_marker("EntryCutscene", cut, Vector3(0, 0, 4))
