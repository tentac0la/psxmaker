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
const ASHLAR := "res://art/textures/silk_city/ashlar.png"
const WOOD := "res://art/textures/silk_city/wood.png"
const GRASS_SC := "res://art/textures/silk_city/lpc_grass.png"
const LOW := 2.4          # interior wall height (cutaway)
const DOOR := 2.4         # door gap width
const KERB := 0.6         # south and east interior walls (they face the default camera): a cutaway kerb

## Interior room id -> data/buildings.json spec for its kit walls (default interior_plaster).
const INTERIOR_SPEC := {"sc_silk_exchange": "interior_tiled", "sc_palace_hall": "interior_tiled",
	"sc_consul_chambers": "interior_tiled", "sc_cathedral": "interior_stone", "sc_town_hall": "interior_stone",
	"sc_harbour_office": "interior_stone", "sc_search_compound": "interior_stone", "sc_weaving_hall": "interior_wood",
	"sc_reeling_house": "interior_wood"}

## Crowd (room/name) -> its worksheet bark pool (data/barks.json); other crowds use "townsfolk", armoured ones "guard".
const CROWD_BARK := {"sc_merchant_gate/Queue": "SC-008", "sc_market_square/MarketW": "SC-043",
	"sc_market_square/MarketE": "SC-044", "sc_market_square/Fountain": "SC-045", "sc_weavers_streets/LaneW": "SC-060",
	"sc_weavers_streets/LaneE": "SC-061", "sc_waterfront/Quay": "SC-068", "sc_waterfront/Dockers": "SC-069"}

## Room id -> display name (exit labels and the room title). Order = build order.
const NAMES := {
	"sc_merchant_gate": "Merchant gate", "sc_search_compound": "Search compound",
	"sc_market_square": "Market square", "sc_silk_exchange": "Silk Exchange", "sc_cathedral": "Cathedral of Light",
	"sc_town_hall": "Town hall and courthouse", "sc_shop_house": "Shop-house", "sc_tavern": "Tavern",
	"sc_guild": "Adventurers' Guild", "sc_jail": "Town jail", "sc_caravan_road": "Road outside the walls",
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
			if has_method("_dress_" + id):
				call("_dress_" + id)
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


## A district building: a kit building (PSXBuilding, data/buildings.json `spec`) `h` tall round a floor, one
## door gap (side, centred on `at`), stone door posts and a lantern beside it. With `to_room` set, an exit just
## inside the door leads to that interior ("from_<spawn>"). Without a spec the wall texture picks one.
func _shell(n: String, x0: float, z0: float, x1: float, z1: float, h: float, tex: String, side: String, at: float,
		to_room := "", to_spawn := "from_street", spec := "") -> void:
	_ground(n + "Floor", Vector3((x0 + x1) / 2.0, -0.2, (z0 + z1) / 2.0), Vector3(absf(x1 - x0) - 0.4, 0.44, absf(z1 - z0) - 0.4), FLOOR)
	if spec == "":
		spec = {CWALL: "hall", ROCK: "shrine"}.get(tex, "plaster_house")
	var cx := (x0 + x1) / 2.0
	var cz := (z0 + z1) / 2.0
	_kit(n, spec, x0, z0, x1, z1, h, side, at - (cx if side in ["n", "s"] else cz))
	var door := _door_point(x0, z0, x1, z1, side, at)
	var along := Vector3(1, 0, 0) if side in ["n", "s"] else Vector3(0, 0, 1)
	_prop(n + "PostA", "town_pillar_stone", door - along * (DOOR / 2.0 + 0.3))
	_prop(n + "PostB", "town_pillar_stone", door + along * (DOOR / 2.0 + 0.3))
	_prop(n + "Lamp", "town_lantern", door - along * (DOOR / 2.0 + 1.1) + _outward(side) * 0.8)
	if to_room != "":
		_pexit(n + "Door", to_room, to_spawn, door - _outward(side) * 0.9)


## A kit building over the rectangle x0..x1, z0..z1, h metres tall (PSXBuilding under Geometry, so its
## collision bakes into the navmesh). door_at is relative to the building's centre; side "none" = no door.
func _kit(n: String, spec: String, x0: float, z0: float, x1: float, z1: float, h: float, side := "none", door_at := 0.0,
		floors := 0, roof := "default") -> PSXBuilding:
	var b := PSXBuilding.new()
	b.name = n
	b.spec = spec
	b.size = Vector3(absf(x1 - x0), h, absf(z1 - z0))
	b.position = Vector3((x0 + x1) / 2.0, 0, (z0 + z1) / 2.0)
	b.door_side = side
	b.door_at = door_at
	b.door_gap = DOOR
	b.floors = floors
	b.roof = roof
	_add(geo, b)
	return b


## Set dressing (PSXDressing): a crest banner (centre at pos, facing `yaw`), drying silk, a tiled patch.
func _crest(n: String, pos: Vector3, yaw := 0.0, h := 1.8) -> void:
	var d := PSXDressing.new()
	d.name = n
	d.kind = "banner"
	d.size = Vector3(h * 0.75, h, 0.1)
	d.position = pos
	d.rotation_degrees.y = yaw
	_add(room_root, d)


func _silk(n: String, a: Vector3, b: Vector3, col: Color) -> void:
	var d := PSXDressing.new()
	d.name = n
	d.kind = "cloth"
	d.size = Vector3(1, 1.8, 1)
	d.position = a
	d.to = b - a
	d.color = col
	_add(room_root, d)


func _tiles(n: String, center: Vector3, w: float, d: float, tiles := 0.7) -> void:
	var t := PSXDressing.new()
	t.name = n
	t.kind = "tiles"
	t.size = Vector3(w, 0.04, d)
	t.position = center
	t.tiles_per_meter = tiles
	_add(room_root, t)


## Ambient townsfolk (CrowdSpawn): `count` people within `radius` m, `wander` of them walking about.
func _crowd(n: String, pos: Vector3, count: int, radius: float, wander := 0.5, armor: Array = []) -> void:
	var c := CrowdSpawn.new()
	c.name = n
	c.count = count
	c.radius = radius
	c.wander = wander
	c.seed = hash(str(room_root.name) + n) & 0xffff
	c.armor = PackedStringArray(armor)
	c.bark = "guard" if not armor.is_empty() else str(CROWD_BARK.get("%s/%s" % [room_root.name, n], "townsfolk"))
	_marker_node(c, pos)


func _marker_node(n: Node3D, pos: Vector3) -> void:
	n.position = pos
	_add(room_root, n)


## A scaled kit prop (models are 1 m kit units; city props read better at 1.5-2x).
func _sprop(n: String, id: String, pos: Vector3, yaw := 0.0, sc := 1.0) -> void:
	_prop(n, id, pos, yaw)
	(geo.get_node(n) as Node3D).scale = Vector3.ONE * sc


## Keep hand-placed owner items: every node this builder makes carries the "built" meta; any node in the
## existing rooms/<id>.tscn without it (and not at a path the new build already uses) is copied into the rebuilt
## room before it is saved. Rooms saved before the meta existed (Dec 2026, checked: no hand edits) count as
## entirely built.
func _add(parent: Node, n: Node) -> Node:
	n.set_meta("built", true)
	return super(parent, n)


func _save(id: String) -> void:
	var path := "res://rooms/%s.tscn" % id
	if ResourceLoader.exists(path) and FileAccess.get_file_as_string(path).contains("metadata/built"):
		var old: Node = (load(path) as PackedScene).instantiate()
		var kept := 0
		for parent_path in [".", Room.GEOMETRY, "Units", "Surfaces", "Interactables"]:
			var op := old.get_node_or_null(parent_path)
			if op == null:
				continue
			for c in op.get_children():
				if c.owner != old or c.name.begins_with("_") or c.has_meta("built"):
					continue
				var rel := NodePath(str(parent_path) + "/" + str(c.name)) if parent_path != "." else NodePath(str(c.name))
				if room_root.get_node_or_null(rel) != null or c.name in [Room.GEOMETRY, "Units", "Surfaces", "Interactables"]:
					continue
				var np := room_root.get_node_or_null(parent_path)
				if np == null:
					continue
				var dup := c.duplicate()
				np.add_child(dup)
				_own(dup)
				kept += 1
		old.free()
		if kept:
			print("kept %d hand-placed node(s) in %s" % [kept, id])
	await super(id)


func _own(n: Node) -> void:
	n.owner = room_root
	for c in n.get_children():
		if c.owner == null or not c.name.begins_with("_"):
			_own(c)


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
	var spec: String = INTERIOR_SPEC.get(id, "interior_plaster")
	_begin(id)
	_mood("explore", Color("#8a7a68"), 0.75, 0.35, Color("#ffe0b0"), Color("#100c0a"))
	room_root.camera_size = 12.0
	_ground("Ground", Vector3(0, -0.25, 0), Vector3(w + 6, 0.5, d + 6), GRAVEL)   # a strip of street outside
	_ground("Floor", Vector3(0, -0.2, 0), Vector3(w, 0.44, d), floor_tex)
	# kit walls on the far (north, west) sides; the camera-facing south and east sides stay low kerbs
	var k := _kit("KitWalls", spec, -w / 2.0, -d / 2.0, w / 2.0, d / 2.0, LOW, "s", door_x)
	k.open_sides = "se"
	_walls("Outer", -w / 2.0, -d / 2.0, w / 2.0, d / 2.0, KERB, wall_tex, "s", door_x, DOOR)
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
	_kit("WallN", "city_wall", -23, -26, -21, -6, 7)
	_kit("WallS", "city_wall", -23, 6, -21, 26, 7)
	_kit("TowerN", "tower", -25, -9, -19, -3.5, 10).door_side = "w"
	_kit("TowerS", "tower", -25, 3.5, -19, 9, 10).door_side = "w"
	_prop("GateFlagN", "castle_flag", Vector3(-22, 10, -6))
	_prop("GateFlagS", "castle_flag", Vector3(-22, 10, 6))
	_bldg("ArchPostN", -18, -3.6, -17.4, -3, 3, ROCK)
	_bldg("ArchPostS", -18, 3, -17.4, 3.6, 3, ROCK)
	_bldg("ArchBeam", -18, -3.6, -17.4, 3.6, 0.4, ROCK)
	(geo.get_node("ArchBeam") as PSXBlock).position.y = 3.2
	_shell("IntakeOffice", -18, -12, -10, -5, 4, BRICKS, "s", -14, "", "", "plaster_house")
	_prop("IntakeDesk", "dungeon_table", Vector3(-14, 0, -9))
	_prop("IntakeChair", "dungeon_chair", Vector3(-14, 0, -10.2))
	_bldg("Scales", -8, -1, -5, 2, 0.6, ROCK)
	_shell("Search", -17, -25, 13, -15, 5, BRICKS, "s", -3, "sc_search_compound", "from_street", "warehouse")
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
	_shell("SilkExchange", -22, -30, -4, -19, 9, BRICKS, "s", -15, "sc_silk_exchange", "from_square", "lonja")
	_kit("ExchangeTower", "tower", -27, -30, -22, -24, 15, "s", 0, 5)
	_shell("TownHall", 4, -30, 22, -19, 7.5, BRICKS, "s", 10, "sc_town_hall", "from_street", "civic")
	_kit("TownHallTower", "tower", 22, -30, 27, -24, 12)
	_shell("Cathedral", -9, 19, 9, 30, 10, CWALL, "n", 0, "sc_cathedral", "from_street", "cathedral")
	_kit("CathedralTowerW", "bell_tower", -14, 23, -9, 30, 26)
	_kit("CathedralTowerE", "tower", 9, 23, 14, 30, 14)
	_prop("CathedralFlagW", "castle_flag_pennant", Vector3(-11.5, 24, 27.5))
	_prop("CathedralFlagE", "castle_flag_pennant", Vector3(11.5, 24, 27.5))
	# Shop-houses (shops below, homes above): west and east rows, each a walled house with its own door.
	_shell("ShopWN", -40, -30, -29, -18, 6, BRICKS, "e", -24, "sc_shop_house")
	_shell("ShopWN2", -40, -16, -29, -3, 6, BRICKS, "e", -9, "sc_guild")   # the Adventurers' Guild (SC-033)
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
	_spawn("FromGuild", "from_guild", Vector3(-26, 0, -9))
	_catdoor("CatDoorGuild", Vector3(-29, 0, -5), "e")
	_catdoor("CatDoorEN2", Vector3(29, 0, -6), "w")
	_catdoor("CatDoorExchange", Vector3(-7, 0, -19), "s")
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
	_shell("Hall", -15, -25, 15, -12, 9, CWALL, "s", 0, "sc_palace_hall", "from_courtyard", "palace")
	_shell("NobleWing", -25, -25, -16, 10, 7, CWALL, "e", -5, "", "", "palace_wing")
	_shell("ClericalWing", 16, -25, 25, 10, 7, CWALL, "w", -5, "", "", "palace_wing")
	_kit("InnerGateW", "city_wall", -25, 22.5, -22, 25, 6)   # the gate gap (z 18-22.5) holds the exit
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
	_shell("WeavingHall", -30, -20, -8, -6, 7, BRICKS, "s", -19, "sc_weaving_hall", "from_street", "workshop")
	for i in 3:
		_shell("WorkshopN%d" % i, -4 + i * 11, -20, 5 + i * 11, -8, 7.5, BRICKS, "s", 0.5 + i * 11, "", "", "weaver_house")
		_shell("WorkshopS%d" % i, -30 + i * 11, 8, -21 + i * 11, 20, 7.5, BRICKS, "n", -25.5 + i * 11, "", "", "weaver_house")
	_shell("DyeHouse", 6, 8, 30, 20, 5, ROCK, "n", 18, "", "", "workshop")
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
	_catdoor("CatDoorN0", Vector3(-2.5, 0, -8), "s")
	_catdoor("CatDoorS2", Vector3(-6, 0, 8), "n")
	_catdoor("CatDoorDye", Vector3(26, 0, 8), "n")


## Waterfront: the quay, three inner piers with boats, warehouses, Longhhope's harbour office.
func _sc_waterfront() -> void:
	_begin("sc_waterfront")
	_mood("explore", Color("#98a0a8"), 0.65, 0.85, Color("#fff4e0"), Color("#5a6a7a"))
	_ground("Quay", Vector3(0, -0.25, -12), Vector3(80, 0.5, 26), PAVING)
	_ground("Sea", Vector3(0, -0.8, 13), Vector3(80, 0.5, 24), WATER)
	_shell("HarbourOffice", -30, -24, -16, -12, 6, BRICKS, "s", -23, "sc_harbour_office", "from_street", "harbour_office")
	for i in 3:
		_shell("Warehouse%d" % i, -10 + i * 14, -24, 2 + i * 14, -14, 7, BRICKS, "s", -4 + i * 14, "", "", "warehouse")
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
	_catdoor("CatDoorW0", Vector3(-8, 0, -14), "s")
	_catdoor("CatDoorW2", Vector3(28, 0, -14), "s")
	_catdoor("CatDoorOffice", Vector3(-18, 0, -12), "s")


## East outskirts (outside the walls): tannery beside the slaughterhouse, cocoon reeling house (interior), fish
## market and jetty. Paths to the city, the waterfront and the mulberry groves.
func _sc_outskirts_east() -> void:
	_begin("sc_outskirts_east")
	_mood("explore", Color("#9a9070"), 0.55, 0.7, Color("#f0e0c0"), Color("#506060"))
	_ground("Ground", Vector3(0, -0.25, -4), Vector3(80, 0.5, 52), DIRT)
	_ground("Sea", Vector3(0, -0.6, 26), Vector3(80, 0.5, 8), WATER)
	_shell("Tannery", 10, -10, 22, 0, 4, BRICKS, "s", 16, "", "", "barraca")
	for i in 3:
		_bldg("TanPit%d" % i, 12 + i * 3.5, -7, 14.5 + i * 3.5, -4.5, 0.6, ROCK)
	_shell("Slaughterhouse", 22.5, -12, 38, 4, 5, BRICKS, "w", -2, "", "", "workshop")
	_shell("ReelingHouse", -8, -22, 4, -12, 4, BRICKS, "s", -2, "sc_reeling_house", "from_street", "barraca")
	_shell("FishMarket", 4, 10, 18, 18, 3.5, BRICKS, "n", 11, "", "", "barraca")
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
	_spawn("FromRoad", "from_road", Vector3(36, 0, 12))
	_pexit("ToRoad", "sc_caravan_road", "from_city", Vector3(39.4, 0, 12))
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
		_shell("WormShed%d" % i, 10 + i * 9, -26, 17 + i * 9, -18, 3.5, BRICKS, "s", 13.5 + i * 9, "", "", "barraca")
	_shell("CountingHouse", 14, -6, 32, 6, 6, BRICKS, "w", 0, "sc_counting_house", "from_street", "plaster_house")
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
	_shell("Orphanage", 14, -8, 26, 2, 5, BRICKS, "w", -3, "sc_orphanage", "from_street", "plaster_house")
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
	var hk := _kit("HallKit", "interior_tiled", -30, -13, 6, 13, LOW, "s", 0)
	hk.open_sides = "se"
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
	_person("Barkeep", "sc_barkeep", Vector3(-5, 0, -4.9))
	_person("RegularA", "sc_regular_a", Vector3(3, 0, -1.8))
	_person("RegularB", "sc_regular_b", Vector3(7, 0, 3.2))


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
	_person("ConsulNordheim", "sc_consul_nordheim", Vector3(1.5, 0, -3))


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
	_person("HarbourMaster", "sc_harbour_master", Vector3(4, 0, -3.2))


## The Adventurers' Guild (SC-033, in the market's empty shop ShopWN2 beside the tavern): the hall with the job
## board (data/dialogue/sc_guild_board.json lists the city's sidequests), the guild master's counter, tables.
func _sc_guild() -> void:
	_interior("sc_guild", 16, 12, FLOOR, BRICKS, "sc_market_square", "from_guild")
	_bldg("Counter", 1, -4, 6, -3, 1.1, ROCK)
	_person("GuildMaster", "sc_guild_master", Vector3(3.5, 0, -4.9))
	_talk("JobBoard", "sign", "sc_guild_board", "", Vector3(-5, 0, -5))
	_prop("BoardBanner", "dungeon_banner", Vector3(-5, 0, -5.7))
	_prop("Chest", "dungeon_chest", Vector3(7, 0, -5))
	for i in 2:
		var c := Vector3(-3 + i * 6, 0, 2)
		_prop("Table%d" % i, "dungeon_table", c)
		_prop("BenchA%d" % i, "graveyard_bench", c + Vector3(0, 0, -1.1))
		_prop("BenchB%d" % i, "graveyard_bench", c + Vector3(0, 0, 1.1))
	_prop("WeaponRack", "survival_workbench_anvil", Vector3(-7, 0, 0))


## The road outside the walls (worksheet SC-080): the destroyed caravan, its survivor (a companion who joins
## through the SC-080 hook) and the strongbox with the magic item (main quest step A/B 5).
func _sc_caravan_road() -> void:
	_begin("sc_caravan_road")
	_mood("explore", Color("#a09880"), 0.6, 0.8, Color("#fff0d0"), Color("#506070"))
	room_root.camera_size = 14.0
	_ground("Ground", Vector3(0, -0.25, 0), Vector3(40, 0.5, 24), GRASS_SC)
	_ground("Road", Vector3(0, -0.22, 0), Vector3(40, 0.5, 5), DIRT)
	_prop("CartWheelA", "town_wheel", Vector3(-2, 0, 1), 30)
	_prop("CartWheelB", "town_wheel", Vector3(1.5, 0, -1.5), 100)
	for i in 4:
		_prop("Spill%d" % i, "qrts_crate_stack2" if i % 2 else "pirate_barrel", Vector3(-5 + i * 2.6, 0, 2.6 - (i % 2) * 5))
	var box := InteractableSpawn.new()
	box.kind = "chest"
	box.contents = "sc_caravan_relic:1"
	_marker("Strongbox", box, Vector3(3, 0, 1.2))
	_spawn("Start", "start", Vector3(-17, 0, 0))
	_spawn("FromCity", "from_city", Vector3(-17, 0, 0))
	_pexit("ToCity", "sc_outskirts_east", "from_road", Vector3(-19.4, 0, 0))


## The town jail under the town hall (scripts/city/crime.gd): a walled cell (spawn "cell") with its barred door
## (lockpick), the cats' gap in its wall (squeeze through) and the jail guard outside (bribe); the guardroom
## ("yard" spawn, where an escape puts the party) with the evidence chest, and the stairs up to the square.
func _sc_jail() -> void:
	_interior("sc_jail", 18, 12, DUNGEON, ROCK, "sc_market_square", "from_town_hall")
	_wall("CellE", Vector2(-2, -6), Vector2(-2, 0.5), LOW, ROCK)
	_wall("CellS", Vector2(-9, 0.5), Vector2(-2, 0.5), LOW, ROCK)
	_prop("CellBars", "castle_metal_gate", Vector3(-2, 0, -3), 90)
	_spawn("Cell", "cell", Vector3(-5.5, 0, -3))
	_talk("CellDoor", "sign", "sc_jail_door", "", Vector3(-2.8, 0, -3))
	_talk("CatGap", "sign", "sc_jail_gap", "", Vector3(-8.2, 0, -1))
	_catdoor("CellCatDoor", Vector3(-9, 0, -1), "e")
	_prop("CellStraw", "survival_bedroll", Vector3(-6.5, 0, -5))
	_person("JailGuard", "sc_jail_guard", Vector3(-0.8, 0, -2.2))
	_spawn("Yard", "yard", Vector3(3, 0, 2))
	_prop("GuardTable", "dungeon_table", Vector3(4, 0, -3))
	_prop("GuardChair", "dungeon_chair", Vector3(4, 0, -4.2))
	_talk("EvidenceChest", "sign", "sc_jail_evidence", "dungeon_chest", Vector3(7.5, 0, -4.5))


## A cat door (scripts/city/cats.gd): a small dark opening at the foot of a wall (on the wall line `at`, `side` =
## the face the street is on) and a CatHole just outside it.
func _catdoor(n: String, at: Vector3, side: String) -> void:
	var out := _outward(side)
	var along := Vector3(1, 0, 0) if side in ["n", "s"] else Vector3(0, 0, 1)
	var size := along * 0.45 + Vector3(0, 0.4, 0) + out.abs() * 0.08
	_block(n, at + out * 0.04 + Vector3(0, 0.2, 0), size, "wall")
	var b := geo.get_node(n) as PSXBlock
	b.color_a = Color("#140e0a")
	b.color_b = Color("#140e0a")
	b.use_collision = false
	var h := CatHole.new()
	h.name = n + "Hole"
	_marker_node(h, at + out * 0.5)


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
	# The vermin nest (main quest Path A, step 4): only while that stage is active.
	for i in 4:
		var rat := _unit("Vermin%d" % i, "giant_rat", Vector3(-6 + i * 3.5, 0, 2.5), "enemy", "aggressive")
		rat.when = "quest_sc_main_a == 4"
		rat.group = "sc_nest"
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


# --- ring dressing (drafts/silk_city/concept/ring_*.jpg) -------------------------------------
# Tile richness rises toward the palace: none outside the walls, crests at the gate, a band and a forecourt
# at the Exchange, tile-clad walls and a tiled courtyard at the palace.

const SILKS := [Color(0.75, 0.1, 0.15), Color(0.9, 0.75, 0.2), Color(0.2, 0.35, 0.7), Color(0.1, 0.55, 0.45),
	Color(0.6, 0.2, 0.55), Color(0.95, 0.95, 0.9)]


## The city wall seen from outside: a run of crowned wall with a crested tower.
func _horizon_wall(n: String, x0: float, z0: float, x1: float, z1: float, tower_at: Vector2) -> void:
	_kit(n, "city_wall", x0, z0, x1, z1, 6)
	_kit(n + "Tower", "tower", tower_at.x - 2.5, tower_at.y - 2.5, tower_at.x + 2.5, tower_at.y + 2.5, 10)


func _dress_sc_outskirts_east() -> void:
	_crowd("Growers", Vector3(-24, 0, 2), 5, 6, 0.4)
	_crowd("Fishmongers", Vector3(11, 0, 13), 5, 4, 0.5)
	_tex("Ground", GRASS_SC)
	_horizon_wall("CityWall", -40, -29.5, -26, -27.5, Vector2(-29, -26))
	_kit("CityWall2", "city_wall", -14, -29.5, 40, -27.5, 6)
	# irrigation ditches (walk-through water strips) and mulberry rows
	_tiles("DitchA", Vector3(-16, -0.02, 4), 40, 0.8)
	_tiles("DitchB", Vector3(-12, -0.02, -6), 0.8, 18)
	for d in ["DitchA", "DitchB"]:
		(room_root.get_node(d) as PSXDressing).texture = load(WATER)
	for r in 3:
		for t in 7:
			_sprop("Mulberry%d_%d" % [r, t], "nature_tree_default_dark", Vector3(-34 + t * 3.2, 0, -2 + r * 3.6), t * 40, 0.7)
	_sprop("WaterWheel", "town_watermill", Vector3(-12, 0, 8), 90, 2.0)
	(geo.get_node("WaterWheel") as PSXProp).collision = "solid"
	for i in 4:
		_sprop("Fence%d" % i, "town_fence", Vector3(-32 + i * 2, 0, -9.5), 0, 2.0)
	_sprop("Cart", "town_cart", Vector3(0, 0, 3), 70, 1.6)


func _dress_sc_mulberry_groves() -> void:
	_crowd("Pickers", Vector3(-16, 0, -14), 6, 10, 0.5)
	_tiles("Ditch", Vector3(-12, -0.02, 18.5), 50, 0.8)
	(room_root.get_node("Ditch") as PSXDressing).texture = load(WATER)
	_sprop("Cart", "town_cart", Vector3(6, 0, 20), 70, 1.6)


func _dress_sc_outskirts_west() -> void:
	_crowd("Pilgrims", Vector3(-6, 0, -6), 5, 8, 0.6)
	_kit("CityWallN", "city_wall", 27.5, -25, 29.5, 4, 6)
	_kit("CityWallS", "city_wall", 27.5, 12, 29.5, 25, 6)
	_kit("GateTowerN", "tower", 26.5, -1, 30.5, 4, 9).door_side = "w"
	_kit("GateTowerS", "tower", 26.5, 12, 30.5, 17, 9).door_side = "w"


func _dress_sc_merchant_gate() -> void:
	_crowd("Queue", Vector3(-31, 0, 0), 8, 4, 0.2)
	_crowd("Yard", Vector3(4, 0, 12), 6, 8, 0.6)
	_crowd("Guards", Vector3(-15, 0, 0), 2, 2, 0.0, ["leather", "plate"])
	# the Bat of the Walls, in wright form, mending the north wall (CLAUDE-DRAFT, bat_knight.md)
	_person("BatKnight", "sc_bat_knight", Vector3(-19.6, 0, -14))
	_tex("ArchBeam", ASHLAR)
	_tex("ArchPostN", ASHLAR)
	_tex("ArchPostS", ASHLAR)
	_crest("ArchCrest", Vector3(-18.3, 4.4, 0), -90, 1.8)
	_crest("ArchCrestIn", Vector3(-17.1, 4.4, 0), 90, 1.4)
	var pc := PSXProp.new()   # portcullis, raised into the arch
	pc.name = "Portcullis"
	pc.prop = "castle_metal_gate"
	pc.collision = "walk_through"
	pc.position = Vector3(-17.7, 3.0, 0)
	pc.rotation_degrees.y = 90
	pc.scale = Vector3(3.0, 1.2, 3.0)
	_add(geo, pc)
	_sprop("TollStall", "town_stall_red", Vector3(-13, 0, 4.5), 180, 1.6)
	_sprop("TollBench", "town_stall_bench", Vector3(-13, 0, -3.5), 0, 1.6)
	for i in 3:
		_sprop("QueueCart%d" % i, "town_cart_high" if i % 2 else "town_cart", Vector3(-27 - i * 4, 0, -6.5), 90, 1.6)
	_sprop("QueueCrate", "pirate_crate", Vector3(-27, 0, 4.5), 20, 0.8)
	_sprop("QueueBarrel", "pirate_barrel", Vector3(-31, 0, 4.5), 0, 0.8)


func _dress_sc_weavers_streets() -> void:
	_crowd("LaneW", Vector3(-16, 0, 0), 6, 6, 0.6)
	_crowd("LaneE", Vector3(14, 0, 0), 6, 6, 0.6)
	# silk drying across the lane: north houses -> pole line (z 0) -> south houses
	for i in 12:
		var x := -28.0 + i * 5.2
		var y := 4.6 - (i % 2) * 0.6
		_silk("SilkN%d" % i, Vector3(x, y, -7.6), Vector3(x + 0.6, y, -0.2), SILKS[i % SILKS.size()])
		_silk("SilkS%d" % i, Vector3(x + 2.0, y - 0.3, 0.2), Vector3(x + 2.6, y - 0.3, 7.6), SILKS[(i + 3) % SILKS.size()])
	for i in 4:
		_sprop("LaneLantern%d" % i, "town_lantern", Vector3(-20 + i * 14, 0, -6.6), 0, 1.6)
	_sprop("LaneBarrel", "pirate_barrel", Vector3(-6, 0, -6.6), 0, 0.8)
	_sprop("LaneCrate", "pirate_crate", Vector3(12, 0, 6.6), 15, 0.8)


func _dress_sc_market_square() -> void:
	_crowd("MarketW", Vector3(-17, 0, 2), 10, 7, 0.5)
	_crowd("MarketE", Vector3(17, 0, 2), 10, 7, 0.5)
	_crowd("Forecourt", Vector3(-13, 0, -12), 6, 4, 0.3)
	_crowd("Fountain", Vector3(7, 0, 9), 6, 4, 0.6)
	_tiles("ExchangeForecourt", Vector3(-13, 0, -16.5), 18, 5)
	_tiles("FountainTiles", Vector3(0, 0, 0), 9, 9, 0.5)
	_crest("SquareCrestW", Vector3(-13, 3.2, -13.9), 0, 1.6)
	for i in 4:
		_sprop("ForecourtPillar%d" % i, "town_pillar_stone", Vector3(-20 + i * 4, 0, -14.5), 0, 1.6)
	(geo.get_node("Fountain") as Node3D).scale = Vector3.ONE * 1.6
	for i in 6:
		for side in ["W", "E"]:
			(geo.get_node("Stall%s%d" % [side, i]) as Node3D).scale = Vector3.ONE * 1.6


func _dress_sc_waterfront() -> void:
	_crowd("Quay", Vector3(-6, 0, -6), 10, 10, 0.6)
	_crowd("Dockers", Vector3(20, 0, -7), 6, 5, 0.5)
	# battlemented sea wall along the quay edge, gaps at the three piers
	var gaps := [-20.0, 0.0, 20.0]
	var x := -40.0
	var i := 0
	for g in gaps + [42.0]:
		var gx: float = g
		if gx - 2.5 - x > 1.0:
			_kit("SeaWall%d" % i, "sea_wall", x, 0.2, minf(gx - 2.5, 40.0), 1.2, 1.2)
			i += 1
		x = gx + 2.5
	for c in 4:
		_sprop("Cannon%d" % c, "pirate_cannon", Vector3(-30 + c * 20, 0, -0.6), 0, 1.4)
	_kit("Watchtower", "tower", 30, -4, 34, 0, 11)
	_sprop("ShipLarge", "pirate_ship_large", Vector3(-10, -0.6, 16), 90, 1.4)
	_sprop("ShipMedium", "pirate_ship_medium", Vector3(12, -0.6, 19), 80, 1.4)
	for p in 3:
		_tex("Pier%d" % p, WOOD)


func _dress_sc_palace() -> void:
	_crowd("Courtiers", Vector3(0, 0, 0), 5, 6, 0.4)
	_tiles("Courtyard", Vector3(0, 0, -1), 30, 20, 0.5)
	for ax in [-12, -8, -4, 4, 8, 12]:
		_sprop("Arcade%d" % (ax + 12), "town_pillar_stone", Vector3(ax, 0, -10.6), 0, 2.0)
	(geo.get_node("Fountain") as Node3D).scale = Vector3.ONE * 2.0
	for tp in [Vector3(-8, 0, 4), Vector3(8, 0, 4), Vector3(-8, 0, -6), Vector3(8, 0, -6)]:
		_block("Tub%d%d" % [int(tp.x), int(tp.z)], tp + Vector3(0, 0.3, 0), Vector3(0.9, 0.6, 0.9))
		_tex("Tub%d%d" % [int(tp.x), int(tp.z)], BRICKS)
		_sprop("OrangeTree%d%d" % [int(tp.x), int(tp.z)], "nature_tree_default", tp + Vector3(0, 0.6, 0), 0, 0.7)
		var fr := PSXDressing.new()
		fr.name = "Oranges%d%d" % [int(tp.x), int(tp.z)]
		fr.kind = "fruit"
		fr.color = Color(1.0, 0.55, 0.05)
		fr.size = Vector3(1.1, 2.1, 1.1)
		fr.position = tp
		_add(room_root, fr)
	_crest("PalaceCrest", Vector3(0, 5.6, -11.85), 0, 2.2)
	_crest("InnerGateCrest", Vector3(-21.9, 3.5, 23.75), 90, 1.6)


func _dress_sc_silk_exchange() -> void:
	_tiles("HallTiles", Vector3(-12, 0.05, 0), 34, 6, 0.6)


func _dress_sc_palace_hall() -> void:
	_tiles("Carpet", Vector3(0, 0.05, 0), 6, 16, 0.6)
