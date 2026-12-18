extends "res://tools/room_builder_helpers.gd"
## One-off: generates the silk city rooms (rooms/sc_*.tscn) ONLY, then quits.
##     godot --headless --path . res://tools/build_silk_city_rooms.tscn            # all (overwrites them)
##     ... -- sc_market_square sc_tavern                                          # just these
## Adventure: data/adventures.json "silk_city" (tagged CLAUDE-DRAFT). Layout follows the "Round coastal city
## plan" whiteboard at real scale (1 unit = 1 m). District rooms hold walled buildings (walls, a door gap and a
## floor) whose doors lead into interior rooms; interiors use low cutaway walls (2.4 m) so the isometric camera
## sees in, and the x-ray circle covers what is still in the way. People stand where drafts/silk_city/README.md
## says; each talks through the dialogue with its own unit id.

const PAVING := "res://art/textures/acg_paving/000.png"
const COBBLE := "res://art/textures/acg_cobble/000.png"
const BRICKS := "res://art/textures/acg_bricks/000.png"
const GRAVEL := "res://art/textures/acg_gravel/000.png"
const ROCK := "res://art/textures/acg_rock/000.png"
const CWALL := "res://art/textures/lpc_castle_castlewalls/010.png"
const CFLOOR := "res://art/textures/lpc_castle_castlefloors_outside/010.png"
const LOW := 2.4          # interior wall height (cutaway)
const DOOR := 2.4         # door gap width
const KERB := 0.6         # south and east interior walls (they face the default camera): a cutaway kerb

## Room id -> display name (exit labels and the room title). Order = build order.
const NAMES := {
	"sc_merchant_gate": "Merchant gate", "sc_search_compound": "Search compound",
	"sc_market_square": "Market square", "sc_silk_exchange": "Silk Exchange", "sc_cathedral": "Cathedral of Light",
	"sc_town_hall": "Town hall and courthouse", "sc_shop_house": "Shop-house", "sc_tavern": "Tavern",
	"sc_consul_chambers": "Teakmood consul chambers",
	"sc_palace": "Palace courtyard", "sc_palace_hall": "Palace hall",
	"sc_weavers_streets": "Silk weavers' streets", "sc_weaving_hall": "Stann weaving hall",
	"sc_waterfront": "Waterfront", "sc_harbour_office": "Longhhope harbour office",
	"sc_outskirts_east": "East outskirts", "sc_reeling_house": "Stonghmark reeling house",
	"sc_mulberry_groves": "Mulberry groves", "sc_counting_house": "Karra counting house",
	"sc_outskirts_west": "West outskirts", "sc_orphanage": "Orphanage"}


func _ready() -> void:
	var only: Array = Array(OS.get_cmdline_user_args()).filter(func(a): return str(a).begins_with("sc_"))
	for id in NAMES:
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


## A solid block standing on the ground (h metres tall): towers, posts, vats, piers.
func _bldg(n: String, x0: float, z0: float, x1: float, z1: float, h: float, tex: String) -> void:
	_texb(n, Vector3((x0 + x1) / 2.0, h / 2.0, (z0 + z1) / 2.0), Vector3(absf(x1 - x0), h, absf(z1 - z0)), tex)


## Four walls round a rectangle with one gap (side n/s/e/w, centred on `at`, `gap` wide).
func _walls(prefix: String, x0: float, z0: float, x1: float, z1: float, h: float, tex: String, side: String, at: float, gap: float, front_h := -1.0) -> void:
	var t := 0.5
	var full := h
	for s in ["n", "s", "w", "e"]:
		h = front_h if front_h > 0.0 and s in ["s", "e"] else full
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


## A straight wall from a to b (x or z aligned) with an optional door gap centred at `at` (NAN = none).
func _wall(n: String, a: Vector2, b: Vector2, h: float, tex: String, at := NAN, gap := DOOR) -> void:
	var horiz := absf(b.y - a.y) < 0.01
	var lo: float = minf(a.x, b.x) if horiz else minf(a.y, b.y)
	var hi: float = maxf(a.x, b.x) if horiz else maxf(a.y, b.y)
	var parts: Array = [[lo, hi]] if is_nan(at) else [[lo, at - gap / 2.0], [at + gap / 2.0, hi]]
	var i := 0
	for p in parts:
		var p0: float = p[0]
		var p1: float = p[1]
		if p1 - p0 < 0.1:
			continue
		var c := (p0 + p1) / 2.0
		var center := Vector3(c, h / 2.0, a.y) if horiz else Vector3(a.x, h / 2.0, c)
		var size := Vector3(p1 - p0, h, 0.4) if horiz else Vector3(0.4, h, p1 - p0)
		_texb("%s%d" % [n, i], center, size, tex)
		i += 1


## A district building: walls `h` tall round a floor, one door gap (side, centred on `at`), stone door posts and a
## lantern beside it. With `to_room` set, an exit just inside the door leads to that interior ("from_<spawn>").
func _shell(n: String, x0: float, z0: float, x1: float, z1: float, h: float, tex: String, side: String, at: float,
		to_room := "", to_spawn := "from_street") -> void:
	_ground(n + "Floor", Vector3((x0 + x1) / 2.0, -0.2, (z0 + z1) / 2.0), Vector3(absf(x1 - x0) - 0.4, 0.44, absf(z1 - z0) - 0.4), FLOOR)
	_walls(n, x0, z0, x1, z1, h, tex, side, at, DOOR)
	var door := _door_point(x0, z0, x1, z1, side, at)
	var along := Vector3(1, 0, 0) if side in ["n", "s"] else Vector3(0, 0, 1)
	_prop(n + "PostA", "town_pillar_stone", door - along * (DOOR / 2.0 + 0.3))
	_prop(n + "PostB", "town_pillar_stone", door + along * (DOOR / 2.0 + 0.3))
	_prop(n + "Lamp", "town_lantern", door - along * (DOOR / 2.0 + 1.1) + _outward(side) * 0.8)
	if to_room != "":
		_pexit(n + "Door", to_room, to_spawn, door - _outward(side) * 0.9)


func _door_point(x0: float, z0: float, x1: float, z1: float, side: String, at: float) -> Vector3:
	match side:
		"n": return Vector3(at, 0, z0)
		"s": return Vector3(at, 0, z1)
		"w": return Vector3(x0, 0, at)
	return Vector3(x1, 0, at)


func _outward(side: String) -> Vector3:
	match side:
		"n": return Vector3(0, 0, -1)
		"s": return Vector3(0, 0, 1)
		"w": return Vector3(-1, 0, 0)
	return Vector3(1, 0, 0)


## An interior room: floor w x d centred on the origin, low cutaway walls, the street door in the south wall at
## x = door_x. The door is the "from_street" spawn and an exit back to `out_room` / `out_spawn`.
func _interior(id: String, w: float, d: float, floor_tex: String, wall_tex: String, out_room: String, out_spawn: String, door_x := 0.0) -> void:
	_begin(id)
	_mood("explore", Color("#8a7a68"), 0.75, 0.35, Color("#ffe0b0"), Color("#100c0a"))
	room_root.camera_size = 12.0
	_ground("Ground", Vector3(0, -0.25, 0), Vector3(w + 6, 0.5, d + 6), GRAVEL)   # a strip of street outside
	_ground("Floor", Vector3(0, -0.2, 0), Vector3(w, 0.44, d), floor_tex)
	_walls("Outer", -w / 2.0, -d / 2.0, w / 2.0, d / 2.0, LOW, wall_tex, "s", door_x, DOOR, KERB)
	_spawn("FromStreet", "from_street", Vector3(door_x, 0, d / 2.0 - 1.6))
	_spawn("Start", "start", Vector3(door_x, 0, d / 2.0 - 1.6))
	_pexit("ToStreet", out_room, out_spawn, Vector3(door_x, 0, d / 2.0 + 1.0))


# --- districts -------------------------------------------------------------------------

## Merchant gate: foot lane and wagon lane outside, gate towers and detection arch, intake office, staging yard,
## search compound (its own interior).
func _sc_merchant_gate() -> void:
	_begin("sc_merchant_gate")
	_mood("explore", Color("#a0988a"), 0.6, 0.8, Color("#fff0d0"), Color("#4a5868"))
	_ground("Ground", Vector3(0, -0.25, 0), Vector3(80, 0.5, 52), GRAVEL)
	_ground("Road", Vector3(-31, -0.24, 0), Vector3(18, 0.5, 8), COBBLE)
	_bldg("WallN", -23, -26, -21, -6, 7, BRICKS)
	_bldg("WallS", -23, 6, -21, 26, 7, BRICKS)
	_bldg("TowerN", -25, -9, -19, -3.5, 10, BRICKS)
	_bldg("TowerS", -25, 3.5, -19, 9, 10, BRICKS)
	_prop("GateFlagN", "castle_flag", Vector3(-22, 10, -6))
	_prop("GateFlagS", "castle_flag", Vector3(-22, 10, 6))
	_bldg("ArchPostN", -18, -3.6, -17.4, -3, 3, ROCK)
	_bldg("ArchPostS", -18, 3, -17.4, 3.6, 3, ROCK)
	_bldg("ArchBeam", -18, -3.6, -17.4, 3.6, 0.4, ROCK)
	(geo.get_node("ArchBeam") as PSXBlock).position.y = 3.2
	_shell("IntakeOffice", -18, -12, -10, -5, 4, BRICKS, "s", -14)
	_prop("IntakeDesk", "dungeon_table", Vector3(-14, 0, -9))
	_prop("IntakeChair", "dungeon_chair", Vector3(-14, 0, -10.2))
	_bldg("Scales", -8, -1, -5, 2, 0.6, ROCK)
	_shell("Search", -17, -25, 13, -15, 4, BRICKS, "s", -3, "sc_search_compound")
	_prop("Trough", "town_fountain_edge", Vector3(0, 0, 10))
	for i in 4:
		_prop("Wagon%d" % i, "town_cart", Vector3(-38 + i * 4.5, 0, 2.2), 90)
	for i in 8:
		_prop("YardCart%d" % i, "town_cart_high", Vector3(-8 + (i % 4) * 7, 0, 15 + (i / 4) * 6), 0)
	for i in 4:
		_prop("Crates%d" % i, "qrts_crate_stack1", Vector3(24, 0, 12 + i * 3))
	_person("GateClerk", "sc_gate_clerk", Vector3(-16, 0, -1.5))
	_person("GateGuardN", "sc_gate_guard", Vector3(-17, 0, -6))
	_person("GateGuardS", "sc_gate_guard", Vector3(-17, 0, 6))
	_spawn("Start", "start", Vector3(-35, 0, -2))
	_spawn("FromMarket", "from_market", Vector3(35, 0, 0))
	_spawn("FromWest", "from_west", Vector3(-34, 0, 21))
	_spawn("FromCompound", "from_compound", Vector3(-3, 0, -12))
	_pexit("ToMarket", "sc_market_square", "from_gate", Vector3(39.4, 0, 0))
	_pexit("ToWest", "sc_outskirts_west", "from_gate", Vector3(-38, 0, 25.4))


## Market square: Silk Exchange (NW), town hall and courthouse (NE), Light cathedral (S), shop-houses W and E
## (one is the tavern, one Teakmood's consul chambers), fountain, stalls, pillory.
func _sc_market_square() -> void:
	_begin("sc_market_square")
	room_root.camera_size = 20.0
	_mood("explore", Color("#b0a890"), 0.65, 0.85, Color("#fff4d8"), Color("#506070"))
	_ground("Ground", Vector3(0, -0.25, 0), Vector3(80, 0.5, 60), PAVING)
	_shell("SilkExchange", -27, -30, -4, -19, 7, BRICKS, "s", -15, "sc_silk_exchange", "from_square")
	_bldg("ExchangeTower", -27, -30, -22, -25, 18, BRICKS)
	_shell("TownHall", 4, -30, 27, -19, 6, BRICKS, "s", 10, "sc_town_hall")
	_bldg("TownHallTower", 22, -30, 27, -25, 12, BRICKS)
	_shell("Cathedral", -14, 19, 14, 30, 8, CWALL, "n", 0, "sc_cathedral")
	_bldg("CathedralTowerW", -14, 25, -9, 30, 24, CWALL)
	_bldg("CathedralTowerE", 9, 25, 14, 30, 24, CWALL)
	_prop("CathedralFlagW", "castle_flag_pennant", Vector3(-11.5, 24, 27.5))
	_prop("CathedralFlagE", "castle_flag_pennant", Vector3(11.5, 24, 27.5))
	# Shop-houses (shops below, homes above): west and east rows, each a walled house with its own door.
	_shell("ShopWN", -40, -30, -29, -18, 6, BRICKS, "e", -24, "sc_shop_house")
	_shell("ShopWN2", -40, -16, -29, -3, 6, BRICKS, "e", -9)
	_shell("ShopWS", -40, 3, -29, 16, 6, BRICKS, "e", 9, "sc_tavern")
	_shell("ShopWS2", -40, 18, -29, 30, 6, BRICKS, "e", 24)
	_shell("ShopEN", 29, -30, 40, -18, 6, BRICKS, "w", -24, "sc_consul_chambers")
	_shell("ShopEN2", 29, -16, 40, -3, 6, BRICKS, "w", -9)
	_shell("ShopES", 29, 3, 40, 20, 6, BRICKS, "w", 11)
	_prop("TavernSign", "town_banner_red", Vector3(-28.4, 0, 6.5), 90)
	_prop("ConsulSign", "town_banner_green", Vector3(28.4, 0, -21.5), -90)
	_prop("Fountain", "town_fountain_center", Vector3(0, 0, 0))
	_bldg("Pillory", 21, -15, 23, -13, 1.2, ROCK)
	var stalls := ["town_stall", "town_stall_green", "town_stall_red"]
	for i in 6:
		_prop("StallW%d" % i, stalls[i % 3], Vector3(-22, 0, -10 + i * 4), 90)
		_prop("StallE%d" % i, stalls[(i + 1) % 3], Vector3(22, 0, -6 + i * 4), -90)
	for i in 4:
		_prop("Lantern%d" % i, "town_lantern", Vector3(-6 + i * 4, 0, 14))
	_person("Rood", "sc_rood", Vector3(19, 0, 2))
	_person("Iteakriven", "sc_iteakriven", Vector3(-26, 0, -12))
	_person("Gridge", "sc_gridge", Vector3(-5, 0, 5))
	_person("Hill", "sc_hill", Vector3(5, 0, 5))
	_person("Stone", "sc_stone", Vector3(0, 0, -6))
	_person("Stongraver", "sc_stongraver", Vector3(0, 0, 16))
	_spawn("FromGate", "from_gate", Vector3(-36, 0, 0))
	_spawn("Start", "start", Vector3(-36, 0, 0))
	_spawn("FromExchange", "from_exchange", Vector3(-15, 0, -16))
	_spawn("FromTownHall", "from_town_hall", Vector3(10, 0, -16))
	_spawn("FromCathedral", "from_cathedral", Vector3(0, 0, 16))
	_spawn("FromShopHouse", "from_shop_house", Vector3(-26, 0, -24))
	_spawn("FromTavern", "from_tavern", Vector3(-26, 0, 9))
	_spawn("FromConsul", "from_consul", Vector3(26, 0, -24))
	_spawn("FromPalace", "from_palace", Vector3(36, 0, 0))
	_spawn("FromOutskirts", "from_outskirts", Vector3(25, 0, 25))
	_spawn("FromWeavers", "from_weavers", Vector3(-22, 0, 26))
	_pexit("ToGate", "sc_merchant_gate", "from_market", Vector3(-39.4, 0, 0))
	_pexit("ToPalace", "sc_palace", "from_square", Vector3(39.4, 0, 0))
	_pexit("ToOutskirts", "sc_outskirts_east", "from_city", Vector3(25, 0, 29.4))
	_pexit("ToWeavers", "sc_weavers_streets", "from_square", Vector3(-22, 0, 29.4))


## Palace: inner gate, courtyard, the hall's front (its interior is sc_palace_hall), noble and clerical wings.
func _sc_palace() -> void:
	_begin("sc_palace")
	_mood("explore", Color("#a8a8b0"), 0.6, 0.8, Color("#fff8e0"), Color("#404858"))
	_ground("Ground", Vector3(0, -0.25, 0), Vector3(50, 0.5, 50), COBBLE)
	_shell("Hall", -15, -25, 15, -12, 9, CWALL, "s", 0, "sc_palace_hall", "from_courtyard")
	_shell("NobleWing", -25, -25, -16, 10, 7, CWALL, "e", -5)
	_shell("ClericalWing", 16, -25, 25, 10, 7, CWALL, "w", -5)
	_bldg("InnerGateW", -25, 18, -22, 25, 6, CWALL)
	_prop("BannerW", "castle_flag_banner_long", Vector3(-6, 0, -11.4))
	_prop("BannerE", "castle_flag_banner_long", Vector3(6, 0, -11.4))
	for i in 4:
		_prop("Hedge%d" % i, "town_hedge_large", Vector3(-9 + i * 6, 0, 2))
	_prop("Fountain", "town_fountain_round", Vector3(0, 0, 8))
	_person("PalaceGuard", "sc_gate_guard", Vector3(-3, 0, -9))
	_person("PalaceGuard2", "sc_gate_guard", Vector3(3, 0, -9))
	_spawn("FromSquare", "from_square", Vector3(-20, 0, 18))
	_spawn("Start", "start", Vector3(-20, 0, 18))
	_spawn("FromHall", "from_hall", Vector3(0, 0, -9))
	_pexit("ToSquare", "sc_market_square", "from_palace", Vector3(-24.4, 0, 20))


## Silk weavers' streets: two lanes of weavers' workshops and dyers' vats; Stann's weaving hall has an interior.
func _sc_weavers_streets() -> void:
	_begin("sc_weavers_streets")
	_mood("explore", Color("#a8a090"), 0.65, 0.8, Color("#fff0d8"), Color("#506070"))
	_ground("Ground", Vector3(0, -0.25, 0), Vector3(70, 0.5, 44), COBBLE)
	_shell("WeavingHall", -30, -20, -8, -6, 6, BRICKS, "s", -19, "sc_weaving_hall")
	for i in 3:
		_shell("WorkshopN%d" % i, -4 + i * 11, -20, 5 + i * 11, -8, 5, BRICKS, "s", 0.5 + i * 11)
		_shell("WorkshopS%d" % i, -30 + i * 11, 8, -21 + i * 11, 20, 5, BRICKS, "n", -25.5 + i * 11)
	_shell("DyeHouse", 6, 8, 30, 20, 4, ROCK, "n", 18)
	for i in 4:
		_bldg("DyeVat%d" % i, 9 + i * 5, 12, 12 + i * 5, 15, 0.9, ROCK)
	for i in 6:
		_prop("SilkLine%d" % i, "town_poles_horizontal", Vector3(-24 + i * 9, 0, 0))
	_prop("Bench", "town_stall_bench", Vector3(4, 0, 3))
	_spawn("FromSquare", "from_square", Vector3(32, 0, 0))
	_spawn("Start", "start", Vector3(32, 0, 0))
	_spawn("FromHall", "from_hall", Vector3(-19, 0, -3))
	_spawn("FromWaterfront", "from_waterfront", Vector3(-32, 0, 0))
	_pexit("ToSquare", "sc_market_square", "from_weavers", Vector3(34.4, 0, 0))
	_pexit("ToWaterfront", "sc_waterfront", "from_weavers", Vector3(-34.4, 0, 0))


## Waterfront: the quay, three inner piers with boats, warehouses, Longhhope's harbour office.
func _sc_waterfront() -> void:
	_begin("sc_waterfront")
	_mood("explore", Color("#98a0a8"), 0.65, 0.85, Color("#fff4e0"), Color("#5a6a7a"))
	_ground("Quay", Vector3(0, -0.25, -12), Vector3(80, 0.5, 26), PAVING)
	_ground("Sea", Vector3(0, -0.8, 13), Vector3(80, 0.5, 24), WATER)
	_shell("HarbourOffice", -30, -24, -16, -12, 6, BRICKS, "s", -23, "sc_harbour_office")
	for i in 3:
		_shell("Warehouse%d" % i, -10 + i * 14, -24, 2 + i * 14, -14, 7, BRICKS, "s", -4 + i * 14)
	for i in 3:
		_ground("Pier%d" % i, Vector3(-20 + i * 20, -0.15, 7), Vector3(4, 0.5, 14), ROCK)
		_prop("Boat%d" % i, "pirate_boat_row_large", Vector3(-16.5 + i * 20, -0.4, 9), 90)
	for i in 8:
		_prop("Cargo%d" % i, "qrts_crate_stack2" if i % 2 else "pirate_barrel", Vector3(-24 + i * 6, 0, -6))
	_spawn("FromWeavers", "from_weavers", Vector3(32, 0, -8))
	_spawn("Start", "start", Vector3(32, 0, -8))
	_spawn("FromOffice", "from_office", Vector3(-23, 0, -9))
	_spawn("FromEast", "from_east", Vector3(-32, 0, -8))
	_pexit("ToWeavers", "sc_weavers_streets", "from_waterfront", Vector3(39.4, 0, -8))
	_pexit("ToEast", "sc_outskirts_east", "from_waterfront", Vector3(-39.4, 0, -8))


## East outskirts (outside the walls): tannery beside the slaughterhouse, cocoon reeling house (interior), fish
## market and jetty. Paths to the city, the waterfront and the mulberry groves.
func _sc_outskirts_east() -> void:
	_begin("sc_outskirts_east")
	_mood("explore", Color("#9a9070"), 0.55, 0.7, Color("#f0e0c0"), Color("#506060"))
	_ground("Ground", Vector3(0, -0.25, -4), Vector3(80, 0.5, 52), DIRT)
	_ground("Sea", Vector3(0, -0.6, 26), Vector3(80, 0.5, 8), WATER)
	_shell("Tannery", 10, -10, 22, 0, 5, BRICKS, "s", 16)
	for i in 3:
		_bldg("TanPit%d" % i, 12 + i * 3.5, -7, 14.5 + i * 3.5, -4.5, 0.6, ROCK)
	_shell("Slaughterhouse", 22.5, -12, 38, 4, 6, BRICKS, "w", -2)
	_shell("ReelingHouse", -8, -22, 4, -12, 5, BRICKS, "s", -2, "sc_reeling_house")
	_shell("FishMarket", 4, 10, 18, 18, 3, BRICKS, "n", 11)
	_bldg("Jetty", 18, 18, 20, 30, 0.4, ROCK)
	for i in 4:
		_prop("FishCrate%d" % i, "pirate_crate", Vector3(6 + i * 3, 0, 14))
	_spawn("FromCity", "from_city", Vector3(-34, 0, 10))
	_spawn("Start", "start", Vector3(-34, 0, 10))
	_spawn("FromReeling", "from_reeling", Vector3(-2, 0, -9))
	_spawn("FromWaterfront", "from_waterfront", Vector3(-34, 0, 18))
	_spawn("FromGroves", "from_groves", Vector3(-20, 0, -26))
	_pexit("ToCity", "sc_market_square", "from_outskirts", Vector3(-39.4, 0, 10))
	_pexit("ToWaterfront", "sc_waterfront", "from_east", Vector3(-39.4, 0, 18))
	_pexit("ToGroves", "sc_mulberry_groves", "from_outskirts", Vector3(-20, 0, -29.4))
	_person("Woodfor", "sc_woodfor", Vector3(17, 0, 19))


## Mulberry groves: rows of mulberry trees, silkworm sheds, a pipeweed patch and vines; Karra's counting house.
func _sc_mulberry_groves() -> void:
	_begin("sc_mulberry_groves")
	_mood("explore", Color("#9aa080"), 0.6, 0.85, Color("#fff0c8"), Color("#607050"))
	_ground("Ground", Vector3(0, -0.25, 0), Vector3(80, 0.5, 60), GRASS)
	_ground("Track", Vector3(0, -0.24, 26), Vector3(6, 0.5, 8), DIRT)
	for row in 4:
		for i in 8:
			_prop("Mulberry%d_%d" % [row, i], "qnature_commontree_%d" % (1 + (row + i) % 3), Vector3(-34 + i * 5, 0, -24 + row * 7))
	for i in 3:
		_shell("WormShed%d" % i, 10 + i * 9, -26, 17 + i * 9, -18, 3, BRICKS, "s", 13.5 + i * 9)
	_shell("CountingHouse", 14, -6, 32, 6, 6, BRICKS, "w", 0, "sc_counting_house")
	_prop("Vineyard", "qrts_farm_secondage_level1", Vector3(-20, 0, 14))
	_prop("Wheat", "qrts_farm_firstage_level1_wheat", Vector3(-4, 0, 16))
	for i in 5:
		_prop("Fence%d" % i, "town_fence", Vector3(-30 + i * 4, 0, 22))
	_spawn("FromOutskirts", "from_outskirts", Vector3(0, 0, 26))
	_spawn("Start", "start", Vector3(0, 0, 26))
	_spawn("FromCounting", "from_counting", Vector3(11, 0, 0))
	_pexit("ToOutskirts", "sc_outskirts_east", "from_groves", Vector3(0, 0, 29.4))


## West outskirts (outside the walls): lesser shrines of other domains, the orphanage (interior), cottages.
func _sc_outskirts_west() -> void:
	_begin("sc_outskirts_west")
	_mood("explore", Color("#a09a80"), 0.6, 0.75, Color("#f4ecd0"), Color("#506070"))
	_ground("Ground", Vector3(0, -0.25, 0), Vector3(60, 0.5, 50), GRASS)
	_shell("WarShrine", -21, -19, -14, -12, 3.5, ROCK, "s", -17.5)
	_prop("WarAltar", "graveyard_altar_stone", Vector3(-17.5, 0, -16.5))
	_shell("TrickeryShrine", -5, -20, 2, -13, 3.5, ROCK, "s", -1.5)
	_prop("TrickAltar", "nature_statue_obelisk", Vector3(-1.5, 0, -17.5))
	_shell("DeathShrine", 9, -19, 16, -12, 3.5, ROCK, "s", 12.5)
	_prop("DeathAltar", "graveyard_crypt_small", Vector3(12.5, 0, -16.5))
	_shell("Orphanage", 14, -8, 26, 2, 5, BRICKS, "w", -3, "sc_orphanage")
	for i in 5:
		_prop("Cottage%d" % i, "qrts_houses_firstage_%d_level1" % (1 + i % 3), Vector3(-21.5 + i * 9, 0, 14.5))
	_person("Myrtield", "sc_myrtield", Vector3(-17.5, 0, -10.5))
	_person("Gridgezeen", "sc_gridgezeen", Vector3(-1.5, 0, -11.5))
	_spawn("FromGate", "from_gate", Vector3(26, 0, 8))
	_spawn("Start", "start", Vector3(26, 0, 8))
	_spawn("FromOrphanage", "from_orphanage", Vector3(11, 0, -3))
	_pexit("ToGate", "sc_merchant_gate", "from_west", Vector3(29.4, 0, 8))


# --- interiors ---------------------------------------------------------------------------

## Silk Exchange: trading hall (8 spiral pillars, racks, tables, assay table, vestment alcoves, consul's desk);
## corner tower with the stair and the debtors' cell; consulate chamber and ledger vault; orange-tree courtyard.
func _sc_silk_exchange() -> void:
	_begin("sc_silk_exchange")
	_mood("explore", Color("#a89878"), 0.6, 0.6, Color("#ffe8c0"), Color("#3a3028"))
	room_root.camera_size = 14.0
	_ground("Ground", Vector3(0, -0.25, 3), Vector3(78, 0.5, 32), GRAVEL)
	_ground("HallFloor", Vector3(-12, -0.2, 0), Vector3(36, 0.44, 26), PAVING)
	_ground("Courtyard", Vector3(28.5, -0.24, 0), Vector3(21, 0.5, 26), GRASS)
	_walls("Hall", -30, -13, 6, 13, LOW, BRICKS, "s", -12, DOOR, KERB)
	# Tower (west): stair and the debtors' cell behind a barred door.
	_ground("TowerFloor", Vector3(-35, -0.2, -5), Vector3(8, 0.44, 16), DUNGEON)
	_walls("Tower", -39, -13, -31, 3, LOW, ROCK, "e", -9, 1.6, KERB)
	_wall("CellWall", Vector2(-39, -4), Vector2(-31, -4), LOW, ROCK, -35, 1.2)
	_prop("TowerStair", "town_stairs_stone", Vector3(-37, 0, -11), 90)
	_prop("CellBars", "castle_metal_gate", Vector3(-35, 0, -4))
	_prop("CellBed", "survival_bedroll", Vector3(-36, 0, 0))
	# Consulate chamber (north) and ledger vault (south) east of the hall.
	_ground("ConsulFloor", Vector3(12.5, -0.2, -6.5), Vector3(11, 0.44, 13), FLOOR)
	_walls("Consulate", 7, -13, 18, 0, LOW, BRICKS, "w", -6, DOOR, KERB)
	_ground("VaultFloor", Vector3(12.5, -0.2, 6.75), Vector3(11, 0.44, 12.5), DUNGEON)
	_walls("Vault", 7, 0.5, 18, 13, LOW + 0.6, ROCK, "w", 6, 1.6, KERB)
	_prop("VaultDoor", "castle_metal_gate", Vector3(6.6, 0, 6), 90)
	for i in 4:
		_prop("Ledger%d" % i, "dungeon_chest", Vector3(10 + i * 2, 0, 11))
	_prop("ConsulTable", "dungeon_table", Vector3(13, 0, -7))
	_prop("ConsulBanner", "dungeon_banner", Vector3(13, 0, -12.5))
	# Hall: two rows of four spiral pillars, trading tables, silk racks, assay table, alcoves.
	for i in 4:
		for row in [-4.5, 4.5]:
			_prop("Pillar%d_%d" % [i, int(row)], "nature_statue_column", Vector3(-23 + i * 7, 0, row))
	for i in 3:
		_prop("Table%d" % i, "town_stall_bench", Vector3(-20 + i * 7, 0, 0))
	for i in 5:
		_prop("Rack%d" % i, "town_poles", Vector3(-26 + i * 6, 0, -11.5))
	_bldg("AssayTable", -8, -0.7, -6, 0.7, 1, ROCK)
	for i in 3:
		_prop("Alcove%d" % i, "castle_flag_banner_short", Vector3(-28, 0, -6 + i * 6), 90)
	_prop("ConsulDesk", "dungeon_table", Vector3(3, 0, 0))
	for i in 6:
		_prop("Orange%d" % i, "nature_tree_oak", Vector3(22 + (i % 2) * 12, 0, -8 + (i / 2) * 8))
	_person("Teakmood", "sc_teakmood", Vector3(3, 0, -1.5))
	_person("Longhhope", "sc_longhhope", Vector3(4, 0, 8))
	_spawn("FromSquare", "from_square", Vector3(-12, 0, 10.5))
	_spawn("Start", "start", Vector3(-12, 0, 10.5))
	_pexit("ToSquare", "sc_market_square", "from_exchange", Vector3(-12, 0, 14.4))


## Cathedral of Light: nave with pews, the altar, side chapels north and south of the crossing, crypt below
## (a walled undercroft reached by the stair in the north chapel).
func _sc_cathedral() -> void:
	_interior("sc_cathedral", 26, 34, CFLOOR, CWALL, "sc_market_square", "from_cathedral")
	_mood("explore", Color("#9890a8"), 0.7, 0.3, Color("#fff0d0"), Color("#0c0c14"))
	for row in 6:
		for side in [-1, 1]:
			_prop("Pew%d_%d" % [row, side], "graveyard_bench", Vector3(side * 4, 0, 12 - row * 3.2))
	_prop("Altar", "graveyard_altar_stone", Vector3(0, 0, -13))
	_prop("AltarBannerW", "castle_flag_banner_long", Vector3(-3, 0, -16.4))
	_prop("AltarBannerE", "castle_flag_banner_long", Vector3(3, 0, -16.4))
	for i in 4:
		_prop("Column%d" % i, "nature_statue_column", Vector3(-8 if i % 2 else 8, 0, 6 - (i / 2) * 10))
	_wall("ChapelW", Vector2(-13, -6), Vector2(-7, -6), LOW, CWALL)
	_wall("ChapelWIn", Vector2(-7, -14), Vector2(-7, -6), LOW, CWALL, -10)
	_prop("ChapelWAltar", "nature_statue_obelisk", Vector3(-11, 0, -12))
	_wall("ChapelE", Vector2(7, -6), Vector2(13, -6), LOW, CWALL)
	_wall("ChapelEIn", Vector2(7, -14), Vector2(7, -6), LOW, CWALL, -10)
	_prop("CryptStair", "town_stairs_stone", Vector3(11, 0, -12), 180)
	_pexit("ToCrypt", "sc_cathedral", "crypt", Vector3(11, 0, -9))
	(room_root.get_node("ToCrypt") as RoomExit).label = "Crypt"
	# The crypt sits west of the nave, out of sight (a separate floor area at the same height).
	_ground("CryptFloor", Vector3(-30, -0.2, 0), Vector3(14, 0.44, 20), DUNGEON)
	_walls("Crypt", -37, -10, -23, 10, LOW, ROCK, "", 0, 0, KERB)
	for i in 6:
		_prop("Coffin%d" % i, "graveyard_coffin", Vector3(-34 + (i % 3) * 4, 0, -5 + (i / 3) * 6))
	_spawn("Crypt", "crypt", Vector3(-30, 0, 7))
	_pexit("CryptUp", "sc_cathedral", "chapel", Vector3(-30, 0, 8.5))
	(room_root.get_node("CryptUp") as RoomExit).label = "Chapel"
	_spawn("Chapel", "chapel", Vector3(10, 0, -8))


## Town hall and courthouse: the council hall (west), the courtroom with its bench and dock (east), and the
## holding cell behind the court.
func _sc_town_hall() -> void:
	_interior("sc_town_hall", 30, 16, FLOOR, BRICKS, "sc_market_square", "from_town_hall", -8)
	_wall("Divide", Vector2(2, -8), Vector2(2, 8), LOW, BRICKS, 2)
	_prop("CouncilTable", "dungeon_table", Vector3(-8, 0, -3))
	for i in 6:
		_prop("CouncilChair%d" % i, "dungeon_chair", Vector3(-11 + (i % 3) * 3, 0, -4.6 + (i / 3) * 3.2))
	_prop("TownBanner", "castle_flag_banner_long", Vector3(-8, 0, -7.6))
	_bldg("Bench", 8, -6, 13, -4.5, 1.2, ROCK)
	_prop("JudgeChair", "dungeon_chair", Vector3(10.5, 0, -6.6))
	_bldg("Dock", 9, 1, 11, 3, 1.0, ROCK)
	for i in 3:
		_prop("CourtBench%d" % i, "graveyard_bench", Vector3(6 + i * 3, 0, 5.5))
	_wall("CellW", Vector2(13, -8), Vector2(13, 8), LOW, ROCK, 0, 1.2)
	_prop("CellBars", "castle_metal_gate", Vector3(13, 0, 0), 90)
	_ground("CellFloor", Vector3(14, -0.18, 0), Vector3(2, 0.44, 15.6), DUNGEON)
	_spawn("Cell", "cell", Vector3(14, 0, 3))
	_person("CourtGuard", "sc_gate_guard", Vector3(12, 0, -1.5))


## Shop-house: a shop on the ground floor (counter, shelves) and the family's home above, reached by the stair
## (the upper floor is laid out beside the shop, raised 3 m).
func _sc_shop_house() -> void:
	_interior("sc_shop_house", 10, 12, FLOOR, BRICKS, "sc_market_square", "from_shop_house")
	_prop("Counter", "town_stall_bench", Vector3(0, 0, -1))
	for i in 3:
		_prop("Shelf%d" % i, "qrts_crate_stack1", Vector3(-3.5 + i * 3.5, 0, -5))
	_prop("Stair", "town_stairs_wood", Vector3(4, 0, 3), -90)
	_pexit("Upstairs", "sc_shop_house", "upstairs", Vector3(4, 0, 1.5))
	(room_root.get_node("Upstairs") as RoomExit).label = "Upstairs (home)"
	# Upper floor (home): east of the shop, raised.
	_ground("UpperFloor", Vector3(18, 2.8, 0), Vector3(10, 0.44, 12), FLOOR)
	_walls("Upper", 13, -6, 23, 6, LOW, BRICKS, "", 0, 0, KERB)
	_prop("Bed", "survival_bedroll_frame", Vector3(20, 3, -3))
	_prop("HomeTable", "dungeon_table", Vector3(16, 3, 1))
	_prop("HomeChest", "dungeon_chest", Vector3(21, 3, 3))
	_spawn("Upstairs", "upstairs", Vector3(15, 3, 4))
	_pexit("Downstairs", "sc_shop_house", "downstairs", Vector3(14, 3, 5))
	(room_root.get_node("Downstairs") as RoomExit).label = "Downstairs (shop)"
	_spawn("Downstairs", "downstairs", Vector3(2.5, 0, 2))
	_person("Shopkeeper", "sc_iteakriven", Vector3(0, 0, -2.5))


## A tavern: the taproom with tables and the bar, the brew room behind.
func _sc_tavern() -> void:
	_interior("sc_tavern", 18, 14, FLOOR, BRICKS, "sc_market_square", "from_tavern")
	_bldg("Bar", -8, -4, -2, -3, 1.1, ROCK)
	for i in 4:
		_prop("Keg%d" % i, "dungeon_barrel", Vector3(-7.5 + i * 1.6, 0, -6))
	for i in 4:
		var c := Vector3(2 + (i % 2) * 4, 0, -3 + (i / 2) * 5)
		_prop("Table%d" % i, "dungeon_table", c)
		_prop("ChairA%d" % i, "dungeon_chair", c + Vector3(-1, 0, 0), 90)
		_prop("ChairB%d" % i, "dungeon_chair", c + Vector3(1, 0, 0), -90)
	_wall("BrewWall", Vector2(-9, 2), Vector2(-3, 2), LOW, BRICKS)
	_prop("BrewVat", "survival_barrel_open", Vector3(-6, 0, 4.5))
	_prop("Hearth", "town_chimney_base", Vector3(8, 0, -6))


## Teakmood consul chambers: a reception room and the consul's writing room.
func _sc_consul_chambers() -> void:
	_interior("sc_consul_chambers", 12, 12, FLOOR, BRICKS, "sc_market_square", "from_consul")
	_wall("Divide", Vector2(-6, -1), Vector2(6, -1), LOW, BRICKS, 2)
	_prop("Desk", "dungeon_table", Vector3(-2, 0, -4))
	_prop("Chair", "dungeon_chair", Vector3(-2, 0, -5))
	_prop("Chest", "dungeon_chest", Vector3(3.5, 0, -4.5))
	for i in 3:
		_prop("Seat%d" % i, "graveyard_bench", Vector3(-3 + i * 3, 0, 3))
	_prop("Banner", "town_banner_green", Vector3(0, 0, -5.6))


## Palace hall: the long hall with LaGuerra's seat and the guard, her study behind (desk, maps, armour stand).
func _sc_palace_hall() -> void:
	_interior("sc_palace_hall", 28, 18, CFLOOR, CWALL, "sc_palace", "from_hall")
	_spawn("FromCourtyard", "from_courtyard", Vector3(0, 0, 7.4))
	_bldg("Dais", -4, -5, 4, -3, 0.3, ROCK)
	_prop("Seat", "dungeon_chair", Vector3(0, 0.3, -4.2))
	for i in 4:
		_prop("Column%d" % i, "nature_statue_column", Vector3(-9 + (i % 2) * 18, 0, -2 + (i / 2) * 6))
	_prop("BannerW", "castle_flag_banner_long", Vector3(-3, 0, -8.6))
	_prop("BannerE", "castle_flag_banner_long", Vector3(3, 0, -8.6))
	_wall("StudyWall", Vector2(8, -9), Vector2(8, 1), LOW, CWALL, -3)
	_wall("StudyFront", Vector2(8, 1), Vector2(14, 1), LOW, CWALL)
	_prop("StudyDesk", "dungeon_table", Vector3(11, 0, -5))
	_prop("StudyChest", "dungeon_chest", Vector3(13, 0, -1))
	_prop("ArmourStand", "survival_workbench_anvil", Vector3(9.5, 0, -8))
	_person("LaGuerra", "sc_laguerra", Vector3(0, 0, -2))
	_person("HallGuard", "sc_gate_guard", Vector3(-3, 0, -2.5))


## Stann weaving hall: rows of enchanted looms, the vestment bench and the shop counter.
func _sc_weaving_hall() -> void:
	_interior("sc_weaving_hall", 22, 14, FLOOR, BRICKS, "sc_weavers_streets", "from_hall")
	for row in 2:
		for i in 4:
			_prop("Loom%d_%d" % [row, i], "survival_workbench", Vector3(-8 + i * 4, 0, -4 + row * 4))
	_prop("VestmentBench", "town_stall_bench", Vector3(6, 0, -5))
	_prop("VestmentRack", "town_poles", Vector3(9, 0, -5))
	_prop("Counter", "town_stall_green", Vector3(7, 0, 2))
	_person("Stann", "sc_stann", Vector3(6, 0, 0.5))


## Longhhope harbour office: clerks' desks, the strongroom and a window on the piers.
func _sc_harbour_office() -> void:
	_interior("sc_harbour_office", 14, 12, FLOOR, BRICKS, "sc_waterfront", "from_office")
	for i in 3:
		_prop("Desk%d" % i, "dungeon_table", Vector3(-4 + i * 4, 0, -1))
	_wall("Strong", Vector2(-7, -2.5), Vector2(-1, -2.5), LOW, ROCK, -4, 1.2)
	_prop("StrongDoor", "castle_metal_gate", Vector3(-4, 0, -2.5))
	_prop("StrongChest", "pirate_chest", Vector3(-4, 0, -4.5))
	_prop("Charts", "dungeon_banner", Vector3(3, 0, -5.6))


## Stonghmark reeling house: the boiling vats and reels where cocoons are unwound; Mount works the vats.
func _sc_reeling_house() -> void:
	_interior("sc_reeling_house", 18, 12, FLOOR, BRICKS, "sc_outskirts_east", "from_reeling")
	for i in 4:
		_bldg("Vat%d" % i, -7 + i * 4, -4, -5 + i * 4, -2, 1, ROCK)
		_prop("Reel%d" % i, "town_wheel", Vector3(-6 + i * 4, 0, -5))
	for i in 3:
		_prop("CocoonSacks%d" % i, "qrts_crate_stack2", Vector3(-6 + i * 3, 0, 3.5))
	_prop("BuyerTable", "dungeon_table", Vector3(5, 0, 2))
	_person("Mount", "sc_mount", Vector3(-1, 0, -0.8))
	_person("Stonghmark", "sc_stonghmark", Vector3(5, 0, 0.6))


## Karra counting house: the grove-masters' office, the worm-stock ledgers and a seed store.
func _sc_counting_house() -> void:
	_interior("sc_counting_house", 16, 10, FLOOR, BRICKS, "sc_mulberry_groves", "from_counting")
	_prop("CountTable", "dungeon_table", Vector3(-2, 0, -2))
	for i in 3:
		_prop("Stool%d" % i, "town_stall_stool", Vector3(-4 + i * 2, 0, -0.8))
	for i in 4:
		_prop("Ledger%d" % i, "dungeon_chest", Vector3(-6 + i * 1.6, 0, -4))
	_prop("SeedStore", "qrts_crate_big_stack2", Vector3(5, 0, -2.5))
	_person("Karra", "sc_karra", Vector3(-2, 0, 1))


## Orphanage (kept by the death-shrine keeper): the dormitory, a long table, the keeper's corner.
func _sc_orphanage() -> void:
	_interior("sc_orphanage", 16, 12, FLOOR, BRICKS, "sc_outskirts_west", "from_orphanage")
	for i in 6:
		_prop("Cot%d" % i, "survival_bedroll", Vector3(-6 + i * 2.2, 0, -4.5))
	_prop("LongTable", "dungeon_table", Vector3(-1, 0, 1))
	_prop("BenchA", "graveyard_bench", Vector3(-1, 0, 2.3))
	_prop("Chest", "dungeon_chest", Vector3(6, 0, -1))
	_person("Tebrow", "sc_tebrow", Vector3(4, 0, 1))


## Search compound: three inspection bays, the clerk's office, the seizure lockup and the holding pen.
func _sc_search_compound() -> void:
	_interior("sc_search_compound", 30, 10, GRAVEL, BRICKS, "sc_merchant_gate", "from_compound", 0)
	room_root.camera_size = 14.0
	for i in 3:
		_wall("Bay%d" % i, Vector2(-14 + i * 6, -5), Vector2(-14 + i * 6, 0), LOW, BRICKS)
		_prop("BayCart%d" % i, "town_cart", Vector3(-11 + i * 6, 0, -2.5), 90)
	_wall("Office", Vector2(5, -5), Vector2(5, 1), LOW, BRICKS, -1, 1.4)
	_prop("ClerkDesk", "dungeon_table", Vector3(7, 0, -3))
	_wall("Lockup", Vector2(10, -5), Vector2(10, 1), LOW, ROCK, -2, 1.2)
	_prop("LockupGate", "castle_metal_gate", Vector3(10, 0, -2), 90)
	for i in 3:
		_prop("Seized%d" % i, "dungeon_chest", Vector3(12 + (i % 2) * 1.5, 0, -4 + i * 1.5))
	_prop("PenFence", "town_fence", Vector3(-12, 0, 3.5))
	_person("SearchGuard", "sc_gate_guard", Vector3(-4, 0, 1))
