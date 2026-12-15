extends "res://tools/room_builder_helpers.gd"
## One-off: generates the silk city sample rooms (rooms/sc_*.tscn) ONLY, then quits.
##     godot --headless --path . res://tools/build_silk_city_rooms.tscn            # all (overwrites them)
##     ... -- sc_market_square                                                    # just one
## Adventure: data/adventures.json "silk_city" (from drafts/silk_city, tagged CLAUDE-DRAFT). Layout follows the
## "Round coastal city plan" whiteboard at roughly real scale (1 unit = 1 m). People stand where
## drafts/silk_city/README.md says; each talks through the dialogue with its own unit id.

const PAVING := "res://art/textures/acg_paving/000.png"
const COBBLE := "res://art/textures/acg_cobble/000.png"
const BRICKS := "res://art/textures/acg_bricks/000.png"
const GRAVEL := "res://art/textures/acg_gravel/000.png"
const ROCK := "res://art/textures/acg_rock/000.png"
const ROOMS := ["sc_merchant_gate", "sc_market_square", "sc_silk_exchange", "sc_outskirts_east", "sc_outskirts_west", "sc_palace"]
const NAMES := {"sc_merchant_gate": "Merchant gate", "sc_market_square": "Market square", "sc_silk_exchange": "Silk Exchange",
	"sc_outskirts_east": "East outskirts", "sc_outskirts_west": "West outskirts", "sc_palace": "Palace"}


func _ready() -> void:
	var only: Array = Array(OS.get_cmdline_user_args()).filter(func(a): return str(a).begins_with("sc_"))
	for id in ROOMS:
		if only.is_empty() or id in only:
			call("_" + id)
			room_root.title = str(NAMES[id])
			await _save(id)
	get_tree().quit()


func _names() -> Dictionary:
	return NAMES


## A person from drafts/silk_city: neutral, holds position, talks through the dialogue named like the unit.
func _person(n: String, id: String, pos: Vector3) -> void:
	var u := _unit(n, id, pos, "neutral", "hold")
	u.dialogue = id


## A solid building: a textured block standing on the ground (h metres tall).
func _bldg(n: String, x0: float, z0: float, x1: float, z1: float, h: float, tex: String) -> void:
	_texb(n, Vector3((x0 + x1) / 2.0, h / 2.0, (z0 + z1) / 2.0), Vector3(absf(x1 - x0), h, absf(z1 - z0)), tex)


## Four walls round a rectangle with one gap (side n/s/e/w, centred on `at`, `gap` wide).
func _walls(prefix: String, x0: float, z0: float, x1: float, z1: float, h: float, tex: String, side: String, at: float, gap: float) -> void:
	var t := 0.6
	for s in ["n", "s", "w", "e"]:
		var horiz: bool = s in ["n", "s"]
		var fixed: float = (z0 if s == "n" else z1) if horiz else (x0 if s == "w" else x1)
		var a: float = x0 if horiz else z0
		var b: float = x1 if horiz else z1
		var parts: Array = [[a, b]] if s != side else [[a, at - gap / 2.0], [at + gap / 2.0, b]]
		var i := 0
		for p in parts:
			if float(p[1]) - float(p[0]) < 0.1:
				continue
			var p0: float = p[0]
			var p1: float = p[1]
			var c := (p0 + p1) / 2.0
			var center := Vector3(c, h / 2.0, fixed) if horiz else Vector3(fixed, h / 2.0, c)
			var size := Vector3(p1 - p0, h, t) if horiz else Vector3(t, h, p1 - p0)
			_texb("%s_%s%d" % [prefix, s, i], center, size, tex)
			i += 1


## Merchant gate: foot lane and wagon lane outside, gate towers and detection posts, staging yard, search compound.
func _sc_merchant_gate() -> void:
	_begin("sc_merchant_gate")
	_mood("explore", Color("#a0988a"), 0.6, 0.8, Color("#fff0d0"), Color("#4a5868"))
	_ground("Ground", Vector3(0, -0.25, 0), Vector3(80, 0.5, 52), GRAVEL)
	_ground("Road", Vector3(-31, -0.24, 0), Vector3(18, 0.5, 8), COBBLE)
	_bldg("WallN", -23, -26, -21, -6, 7, BRICKS)
	_bldg("WallS", -23, 6, -21, 26, 7, BRICKS)
	_bldg("TowerN", -25, -9, -19, -3.5, 10, BRICKS)
	_bldg("TowerS", -25, 3.5, -19, 9, 10, BRICKS)
	_bldg("ArchPostN", -18, -3.6, -17.4, -3, 3, ROCK)
	_bldg("ArchPostS", -18, 3, -17.4, 3.6, 3, ROCK)
	_bldg("IntakeOffice", -18, -10, -11, -4.5, 5, BRICKS)
	_bldg("Scales", -8, -1, -5, 2, 0.6, ROCK)
	_walls("Search", -17, -25, 13, -12, 4, BRICKS, "s", -3, 4)
	_bldg("SeizureLockup", 5, -24, 12, -19, 4, ROCK)
	for i in 4:
		_prop("Wagon%d" % i, "town_cart", Vector3(-38 + i * 4.5, 0, 2.2), 90)
	for i in 4:
		_prop("YardCart%d" % i, "town_cart_high", Vector3(-6 + i * 6, 0, 18), 0)
	_person("GateClerk", "sc_gate_clerk", Vector3(-16, 0, -1.5))
	_person("GateGuardN", "sc_gate_guard", Vector3(-17, 0, -6))
	_person("GateGuardS", "sc_gate_guard", Vector3(-17, 0, 6))
	_spawn("Start", "start", Vector3(-35, 0, -2))
	_spawn("FromMarket", "from_market", Vector3(35, 0, 0))
	_spawn("FromWest", "from_west", Vector3(-34, 0, 21))
	_pexit("ToMarket", "sc_market_square", "from_gate", Vector3(39.4, 0, 0))
	_pexit("ToWest", "sc_outskirts_west", "from_gate", Vector3(-38, 0, 25.4))


## Market square: Silk Exchange (NW), town hall and courthouse (NE), Light cathedral (S), shop-houses W and E.
func _sc_market_square() -> void:
	_begin("sc_market_square")
	_mood("explore", Color("#b0a890"), 0.65, 0.85, Color("#fff4d8"), Color("#506070"))
	_ground("Ground", Vector3(0, -0.25, 0), Vector3(80, 0.5, 60), PAVING)
	_bldg("SilkExchange", -27, -30, -4, -19, 12, BRICKS)
	_bldg("ExchangeTower", -27, -30, -21, -23, 18, BRICKS)
	_bldg("TownHall", 4, -30, 15, -19, 10, BRICKS)
	_bldg("Courthouse", 15.5, -30, 27, -19, 10, BRICKS)
	_bldg("Cathedral", -14, 19, 14, 30, 16, PAVING)
	_bldg("CathedralTowerW", -14, 19, -9, 24, 24, PAVING)
	_bldg("CathedralTowerE", 9, 19, 14, 24, 24, PAVING)
	_bldg("ShopsWN", -40, -30, -29, -3, 8, BRICKS)
	_bldg("ShopsWS", -40, 3, -29, 30, 8, BRICKS)
	_bldg("ShopsEN", 29, -30, 40, -3, 8, BRICKS)
	_bldg("ShopsES", 29, 3, 40, 20, 8, BRICKS)
	_prop("Fountain", "town_fountain_center", Vector3(0, 0, 0))
	_bldg("Pillory", 21, -15, 23, -13, 1.2, ROCK)
	var stalls := ["town_stall", "town_stall_green", "town_stall_red"]
	for i in 6:
		_prop("StallW%d" % i, stalls[i % 3], Vector3(-22, 0, -10 + i * 4), 90)
		_prop("StallE%d" % i, stalls[(i + 1) % 3], Vector3(22, 0, -6 + i * 4), -90)
	for i in 4:
		_prop("Lantern%d" % i, "town_lantern", Vector3(-6 + i * 4, 0, 14))
	_person("Stann", "sc_stann", Vector3(-19, 0, -6))
	_person("Rood", "sc_rood", Vector3(19, 0, 2))
	_person("Iteakriven", "sc_iteakriven", Vector3(-26, 0, 8))
	_person("Gridge", "sc_gridge", Vector3(-5, 0, 5))
	_person("Hill", "sc_hill", Vector3(5, 0, 5))
	_person("Stone", "sc_stone", Vector3(0, 0, -6))
	_person("Stongraver", "sc_stongraver", Vector3(0, 0, 17))
	_spawn("FromGate", "from_gate", Vector3(-36, 0, 0))
	_spawn("Start", "start", Vector3(-36, 0, 0))
	_spawn("FromExchange", "from_exchange", Vector3(-15, 0, -16))
	_spawn("FromPalace", "from_palace", Vector3(36, 0, 0))
	_spawn("FromOutskirts", "from_outskirts", Vector3(25, 0, 25))
	_pexit("ToGate", "sc_merchant_gate", "from_market", Vector3(-39.4, 0, 0))
	_pexit("ToExchange", "sc_silk_exchange", "from_square", Vector3(-15, 0, -18.4))
	_pexit("ToPalace", "sc_palace", "from_square", Vector3(39.4, 0, 0))
	_pexit("ToOutskirts", "sc_outskirts_east", "from_city", Vector3(25, 0, 29.4))


## Silk Exchange: trading hall with eight spiral pillars, tower with the debtors' cell, consulate and vault, courtyard.
func _sc_silk_exchange() -> void:
	_begin("sc_silk_exchange")
	_mood("explore", Color("#a89878"), 0.5, 0.6, Color("#ffe8c0"), Color("#3a3028"))
	_ground("Ground", Vector3(0, -0.25, 0), Vector3(78, 0.5, 26), PAVING)
	_ground("Courtyard", Vector3(28.5, -0.24, 0), Vector3(21, 0.5, 26), GRASS)
	_walls("Hall", -30, -13, 6, 13, 4, BRICKS, "s", -12, 4)   # low cutaway walls: the camera sees in
	_bldg("Tower", -39, -13, -31, -1, 8, BRICKS)
	_bldg("Consulate", 7, -13, 18, 0, 4, BRICKS)
	_bldg("Vault", 7, 0.5, 18, 13, 4, ROCK)
	for i in 4:
		for row in [-4.5, 4.5]:
			_prop("Pillar%d_%d" % [i, int(row)], "nature_statue_column", Vector3(-23 + i * 7, 0, row))
	for i in 3:
		_prop("Table%d" % i, "town_stall_bench", Vector3(-20 + i * 7, 0, 0))
	_bldg("AssayTable", -8, -0.7, -6, 0.7, 1, ROCK)
	for i in 6:
		_prop("Tree%d" % i, "nature_tree_oak", Vector3(22 + (i % 2) * 12, 0, -8 + (i / 2) * 8))
	_person("Teakmood", "sc_teakmood", Vector3(3, 0, 0))
	_person("Karra", "sc_karra", Vector3(-20, 0, -2))
	_person("Stonghmark", "sc_stonghmark", Vector3(-13, 0, 2))
	_person("Longhhope", "sc_longhhope", Vector3(4, 0, 8))
	_spawn("FromSquare", "from_square", Vector3(-12, 0, 9))
	_spawn("Start", "start", Vector3(-12, 0, 9))
	_pexit("ToSquare", "sc_market_square", "from_exchange", Vector3(-12, 0, 12.4))


## East outskirts: tannery beside the slaughterhouse, cocoon reeling house, mulberry groves, fish market and jetty.
func _sc_outskirts_east() -> void:
	_begin("sc_outskirts_east")
	_mood("explore", Color("#9a9070"), 0.55, 0.7, Color("#f0e0c0"), Color("#506060"))
	_ground("Ground", Vector3(0, -0.25, -4), Vector3(80, 0.5, 52), DIRT)
	_ground("Sea", Vector3(0, -0.6, 26), Vector3(80, 0.5, 8), WATER)
	_bldg("Tannery", 10, -10, 22, 0, 6, BRICKS)
	_bldg("Slaughterhouse", 22.5, -12, 38, 4, 7, BRICKS)
	_bldg("ReelingHouse", -8, -22, 4, -12, 6, BRICKS)
	for i in 3:
		_bldg("Vat%d" % i, -6 + i * 4, -10, -4 + i * 4, -8, 1, ROCK)
	_bldg("FishMarket", 4, 12, 18, 18, 4, BRICKS)
	_bldg("Jetty", 18, 18, 20, 30, 0.4, ROCK)
	for i in 10:
		_prop("Mulberry%d" % i, "qnature_commontree_1", Vector3(-36 + (i % 5) * 6, 0, -26 + (i / 5) * 6))
	_person("Mount", "sc_mount", Vector3(-2, 0, -7))
	_person("Woodfor", "sc_woodfor", Vector3(17, 0, 19))
	_spawn("FromCity", "from_city", Vector3(-34, 0, 10))
	_spawn("Start", "start", Vector3(-34, 0, 10))
	_pexit("ToCity", "sc_market_square", "from_outskirts", Vector3(-39.4, 0, 10))


## West outskirts: lesser shrines of other domains, the orphanage, cottages.
func _sc_outskirts_west() -> void:
	_begin("sc_outskirts_west")
	_mood("explore", Color("#a09a80"), 0.6, 0.75, Color("#f4ecd0"), Color("#506070"))
	_ground("Ground", Vector3(0, -0.25, 0), Vector3(60, 0.5, 50), GRASS)
	_bldg("WarShrine", -20, -18, -15, -13, 4, ROCK)
	_bldg("TrickeryShrine", -4, -20, 1, -15, 4, ROCK)
	_bldg("DeathShrine", 10, -18, 15, -13, 4, ROCK)
	_bldg("Orphanage", 14, -8, 26, 0, 6, BRICKS)
	for i in 5:
		_bldg("Cottage%d" % i, -24 + i * 9, 12, -19 + i * 9, 17, 3.5, BRICKS)
	_person("Myrtield", "sc_myrtield", Vector3(-17.5, 0, -11))
	_person("Gridgezeen", "sc_gridgezeen", Vector3(-1.5, 0, -13))
	_person("Tebrow", "sc_tebrow", Vector3(12, 0, -4))
	_spawn("FromGate", "from_gate", Vector3(26, 0, 0))
	_spawn("Start", "start", Vector3(26, 0, 0))
	_pexit("ToGate", "sc_merchant_gate", "from_west", Vector3(29.4, 0, 0))


## Palace: the inner gate's courtyard and the hall; Lady LaGuerra holds court here.
func _sc_palace() -> void:
	_begin("sc_palace")
	_mood("explore", Color("#a8a8b0"), 0.6, 0.8, Color("#fff8e0"), Color("#404858"))
	_ground("Ground", Vector3(0, -0.25, 0), Vector3(50, 0.5, 50), COBBLE)
	_bldg("Hall", -15, -25, 15, -12, 14, BRICKS)
	_bldg("NobleWing", -25, -25, -15, 10, 10, BRICKS)
	_bldg("ClericalWing", 15, -25, 25, 10, 10, PAVING)
	_prop("BannerW", "castle_flag_banner_long", Vector3(-6, 0, -11))
	_prop("BannerE", "castle_flag_banner_long", Vector3(6, 0, -11))
	_person("LaGuerra", "sc_laguerra", Vector3(0, 0, -9))
	_person("PalaceGuard", "sc_gate_guard", Vector3(-3, 0, -9))
	_spawn("FromSquare", "from_square", Vector3(-20, 0, 18))
	_spawn("Start", "start", Vector3(-20, 0, 18))
	_pexit("ToSquare", "sc_market_square", "from_palace", Vector3(-24.4, 0, 20))
