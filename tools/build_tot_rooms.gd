extends "res://tools/build_isle_rooms.gd"
## One-off: generates the FU "Race to the Temple of Tot" rooms (rooms/fu_tot_*.tscn) ONLY, then quits.
##     godot --headless --path . res://tools/build_tot_rooms.tscn            # all (overwrites them)
##     ... -- fu_tot_gorge                                                  # just one
## Adventure: data/adventures.json "fu_tot". Scenario from FU by Nathan Russell (CC BY 4.0).
## Art already in the repo: Kenney Nature / Mini Dungeon kits (CC0), LPC terrain and objects (CC-BY-SA / GPL).

const DUNGEON := "res://art/textures/lpc_terrain_dungeon/010.png"
const CEMENT := "res://art/textures/lpc_terrain_cement/010.png"
const DIRT := "res://art/textures/lpc_terrain_dirt/010.png"
const FLOOR := "res://art/textures/lpc_castle_castlefloors/010.png"
const ROOMS := ["fu_tot_market", "fu_tot_cafe", "fu_tot_gorge", "fu_tot_temple", "fu_tot_idol"]
const NAMES := {"fu_tot_market": "Bulak market", "fu_tot_cafe": "Cafe", "fu_tot_gorge": "Gou Zou Gorge",
	"fu_tot_temple": "Temple passage", "fu_tot_idol": "Idol chamber"}


func _ready() -> void:
	var only: Array = Array(OS.get_cmdline_user_args()).filter(func(a): return str(a).begins_with("fu_tot_"))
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


## Bulak market, midday: goons with a photo of the map (escape or fight).
func _fu_tot_market() -> void:
	_begin("fu_tot_market")
	_mood("explore", Color("#d0b080"), 0.6, 0.9, Color("#fff0c8"), Color("#c8b090"))
	_ground("Street", Vector3(0, -0.25, 0), Vector3(16, 0.5, 14), DIRT)
	_box(16, 14, true, false, CEMENT)
	for i in 4:
		_prop("Stall%d" % i, "dungeon_table", Vector3(-6 + i * 4, 0, 2.5 if i % 2 == 0 else -1.5))
		_prop("Barrel%d" % i, "dungeon_barrel" if i % 2 == 0 else "survival_barrel", Vector3(-5 + i * 4, 0, 4.5))
	_spawn("Start", "start", Vector3(0, 0, 5))
	_pexit("ToCafe", "fu_tot_cafe", "from_market", Vector3(0, 0, -6.6))
	for p in [["Goon1", Vector3(-3, 0, -4)], ["Goon2", Vector3(3, 0, -4)], ["Goon3", Vector3(0, 0, -5)]]:
		_foe(p[0], "fu_classic_goon", p[1], "goons", "tot_goons")


## Quiet cafe: translate the map, or ask the old scholar.
func _fu_tot_cafe() -> void:
	_begin("fu_tot_cafe")
	_mood("explore", Color("#a08060"), 0.5, 0.4, Color("#ffe0b0"), Color("#302018"))
	_ground("Floor", Vector3(0, -0.25, 0), Vector3(12, 0.5, 12), FLOOR)
	_box(12, 12, true, true, CEMENT)
	_talk("Map", "sign", "tot_map", "dungeon_table", Vector3(-2, 0, 0))
	_prop("Chair1", "dungeon_chair", Vector3(-3.2, 0, 0))
	_prop("Table2", "dungeon_table", Vector3(3, 0, -2.5))
	_prop("Chair2", "dungeon_chair", Vector3(4.2, 0, -2.5))
	var sc := _unit("Scholar", "fu_classic_scholar", Vector3(3, 0, -1.3), "neutral", "hold")
	sc.dialogue = "tot_scholar"
	_spawn("FromMarket", "from_market", Vector3(0, 0, 3.8))
	_spawn("FromGorge", "from_gorge", Vector3(0, 0, -3.8))
	_pexit("ToMarket", "fu_tot_market", "start", Vector3(0, 0, 5.6))
	_pexit("ToGorge", "fu_tot_gorge", "from_cafe", Vector3(0, 0, -5.6))


## Gou Zou Gorge: a long iron bridge over the river; bird troopers from the dirigible.
func _fu_tot_gorge() -> void:
	_begin("fu_tot_gorge")
	_mood("explore", Color("#90a0b0"), 0.55, 0.8, Color("#ffffff"), Color("#a0c0e0"))
	_ground("NearCliff", Vector3(0, -0.25, 7), Vector3(14, 0.5, 4), STONE)
	_ground("FarCliff", Vector3(0, -0.25, -7), Vector3(14, 0.5, 4), STONE)
	_ground("Bridge", Vector3(0, -0.25, 0), Vector3(3, 0.5, 10), CEMENT)
	_ground("River", Vector3(0, -6, 0), Vector3(30, 0.5, 30), WATER)
	_block("RailW", Vector3(-1.7, 0.5, 0), Vector3(0.2, 1, 10), "wall")
	_block("RailE", Vector3(1.7, 0.5, 0), Vector3(0.2, 1, 10), "wall")
	_scatter("Rock", ROCKS, Rect2(-7, 5.5, 14, 3), 4, [Vector3(0, 7, 2.2)], 301)
	_scatter("RockF", ROCKS, Rect2(-7, -8.5, 14, 3), 4, [Vector3(0, -7, 2.2)], 302)
	_spawn("FromCafe", "from_cafe", Vector3(0, 0, 7))
	_spawn("FromTemple", "from_temple", Vector3(0, 0, -6.5))
	_pexit("ToCafe", "fu_tot_cafe", "from_gorge", Vector3(0, 0, 8.8))
	_pexit("ToTemple", "fu_tot_temple", "from_gorge", Vector3(0, 0, -8.8))
	_talk("Bridge", "sign", "tot_bridge", "", Vector3(0, 0, 5.2))
	for p in [["Bird1", Vector3(-3, 0, -7)], ["Bird2", Vector3(3, 0, -7)]]:
		_foe(p[0], "fu_classic_bird", p[1], "birds", "tot_birds")


## Temple passage: statues of sinister gods, traps, and the stone guardians.
func _fu_tot_temple() -> void:
	_begin("fu_tot_temple")
	_mood("dungeon", Color("#706050"), 0.35, 0.2, Color("#ffd8a0"), Color("#100c08"))
	_ground("Floor", Vector3(0, -0.25, 0), Vector3(8, 0.5, 18), DUNGEON)
	_box(8, 18, true, true, CEMENT)
	for i in 4:
		_prop("StatueW%d" % i, "nature_statue_column", Vector3(-3.2, 0, -6 + i * 4))
		_prop("StatueE%d" % i, "nature_statue_column", Vector3(3.2, 0, -6 + i * 4))
	_talk("Traps", "sign", "tot_traps", "", Vector3(0, 0, 5.5))
	for p in [["Guardian1", Vector3(-1.5, 0, -5)], ["Guardian2", Vector3(1.5, 0, -5)]]:
		_unit(p[0], "fu_classic_statue", p[1], "enemy", "aggressive")
	_spawn("FromGorge", "from_gorge", Vector3(0, 0, 7.2))
	_spawn("FromIdol", "from_idol", Vector3(0, 0, -7.2))
	_pexit("ToGorge", "fu_tot_gorge", "from_temple", Vector3(0, 0, 9.1))
	_pexit("ToIdol", "fu_tot_idol", "from_temple", Vector3(0, 0, -9.1))


## Idol chamber: mirrors light the golden idol; Giles Fishburne and his goons.
func _fu_tot_idol() -> void:
	_begin("fu_tot_idol")
	_mood("dungeon", Color("#a08040"), 0.45, 0.3, Color("#ffe090"), Color("#140c04"))
	_ground("Floor", Vector3(0, -0.25, 0), Vector3(14, 0.5, 14), DUNGEON)
	_box(14, 14, false, true, CEMENT)
	for i in 4:
		_prop("Mirror%d" % i, "nature_statue_obelisk", Vector3(-5 + i * 3.33, 0, -5.8))
	_talk("Idol", "sign", "tot_idol", "graveyard_altar_stone", Vector3(0, 0, -4))
	var g := _unit("Giles", "fu_classic_giles", Vector3(0, 0, -1.5), "enemy", "aggressive")
	g.group = "giles"
	g.dialogue = "tot_giles"
	for p in [["Goon1", Vector3(-3, 0, -2)], ["Goon2", Vector3(3, 0, -2)]]:
		_foe(p[0], "fu_classic_idol_goon", p[1], "giles")
	_spawn("FromTemple", "from_temple", Vector3(0, 0, 4.8))
	var cut := CutsceneTrigger.new()
	cut.cutscene = "tot_giles_entry"
	cut.radius = 3.0
	_marker("EntryCutscene", cut, Vector3(0, 0, 4.8))
	_pexit("ToTemple", "fu_tot_temple", "from_idol", Vector3(0, 0, 7.1))
