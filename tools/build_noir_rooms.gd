extends "res://tools/build_isle_rooms.gd"
## One-off: generates the noir apartment-complex rooms (rooms/noir_*.tscn) ONLY, then quits. A first pass
## for the owner to reshape in the editor; don't re-run over rooms that have been changed by hand.
##     godot --headless --path . res://tools/build_noir_rooms.tscn            # all of them (overwrites)
##     ... -- noir_lobby                                                      # just one
## Layout: lobby -> 1st-floor hall (apartments 1A, 1B) -> 2nd-floor hall (2A, 2B = the detective's) -> roof.
## Spawns sit at least 1.8 m from exits so arriving never re-triggers an exit.
## Furniture is blockout (PSX blocks) plus the few indoor props already in the repo.

const FLOOR := "res://art/textures/lpc_terrain_cement/001.png"
const WOOD := "res://art/textures/lpc_terrain_dirt2/010.png"
const ROOMS := ["noir_lobby", "noir_hall_1", "noir_hall_2", "noir_apt_1a", "noir_apt_1b", "noir_apt_2a", "noir_apt_2b", "noir_roof"]
const NAMES := {"noir_lobby": "Lobby", "noir_hall_1": "First floor", "noir_hall_2": "Second floor", "noir_apt_1a": "Apartment 1A",
	"noir_apt_1b": "Apartment 1B", "noir_apt_2a": "Apartment 2A", "noir_apt_2b": "Your apartment (2B)", "noir_roof": "Roof"}
const DOOR := 1.6   # door gap width (m)
const WALL_H := 2.6


func _ready() -> void:
	var only: Array = Array(OS.get_cmdline_user_args()).filter(func(a): return str(a).begins_with("noir_"))
	for id in ROOMS:
		if only.is_empty() or id in only:
			call("_" + id)
			await _save(id)
	get_tree().quit()


func _nexit(n: String, to_room: String, to_spawn: String, pos: Vector3) -> void:
	var ex := RoomExit.new()
	ex.to_room = to_room
	ex.to_spawn = to_spawn
	ex.label = str(NAMES.get(to_room, ""))
	ex.radius = 1.0
	_marker(n, ex, pos)


## Four walls around a w x d room, with door gaps: doors = {"n": x, "s": x, "e": z, "w": z} (gap centres).
func _walls(w: float, d: float, doors: Dictionary) -> void:
	var t := 0.25
	for side in ["n", "s", "e", "w"]:
		var horizontal: bool = side in ["n", "s"]
		var length := w if horizontal else d
		var fixed := (-d / 2.0 if side == "n" else d / 2.0) if horizontal else (w / 2.0 if side == "e" else -w / 2.0)
		var segs: Array = [[-length / 2.0, length / 2.0]]
		if doors.has(side):
			var c := float(doors[side])
			segs = [[-length / 2.0, c - DOOR / 2.0], [c + DOOR / 2.0, length / 2.0]]
		var i := 0
		for sg in segs:
			var a: float = sg[0]
			var b: float = sg[1]
			if b - a < 0.05:
				continue
			var mid := (a + b) / 2.0
			var pos := Vector3(mid, WALL_H / 2.0, fixed) if horizontal else Vector3(fixed, WALL_H / 2.0, mid)
			var size := Vector3(b - a, WALL_H, t) if horizontal else Vector3(t, WALL_H, b - a)
			_block("Wall_%s%d" % [side.to_upper(), i], pos, size, "wall")
			i += 1


## Blockout furniture: a low solid block the navmesh walks around.
func _furn(n: String, center: Vector3, size: Vector3) -> void:
	_block(n, Vector3(center.x, size.y / 2.0, center.z), size, "crate")


func _apartment(id: String, door_x: float, to_hall: String, hall_spawn: String, seed_n: int) -> void:
	_begin(id)
	_mood("explore", Color("#8a7a68"), 0.45, 0.25, Color("#ffd8a0"), Color("#141010"))
	_ground("Floor", Vector3(0, -0.25, 0), Vector3(10, 0.5, 8), WOOD)
	_walls(10, 8, {"s": door_x})
	_spawn("Start", "start", Vector3(door_x, 0, 1.8))
	_spawn("FromHall", "from_hall", Vector3(door_x, 0, 1.8))
	_nexit("ToHall", to_hall, hall_spawn, Vector3(door_x, 0, 3.8))
	_furn("Bed", Vector3(-3.6, 0, -2.6), Vector3(2.0, 0.5, 1.4))
	_furn("Table", Vector3(1.0, 0, -0.5), Vector3(1.2, 0.75, 0.8))
	_furn("Sofa", Vector3(3.6, 0, -2.8), Vector3(1.0, 0.6, 2.0))
	_prop("Kitchen", "lpc_objects_kitchen_0%d" % (seed_n % 3), Vector3(-4.2, 0, 1.8), 90)
	_prop("Cabinet", "lpc_objects_cabinets_%02d" % (seed_n % 23), Vector3(4.3, 0, 0.8), -90)
	_prop("Chair", "dungeon_chair", Vector3(1.0, 0, 0.4), 180)
	if id != "noir_apt_2b":   # resident slots: the noir case generator decides who lives here (or nobody)
		_resident("Resident1", Vector3(-1.5, 0, -1.0))
		_resident("Resident2", Vector3(2.0, 0, 0.8))
		_talk("Search", "sign", "noir_scene", "survival_box_open", Vector3(-2.6, 0, 0.4))   # only the victim's has clues


func _resident(n: String, pos: Vector3) -> void:
	var u := _unit(n, "noir_resident", pos, "neutral", "hold")
	u.wander = -1.0


func _noir_lobby() -> void:
	_begin("noir_lobby")
	_mood("explore", Color("#6a6a78"), 0.4, 0.2, Color("#e0d8c8"), Color("#0c0c10"))
	_ground("Floor", Vector3(0, -0.25, 0), Vector3(12, 0.5, 10), FLOOR)
	_walls(12, 10, {"n": 4.0})
	_spawn("Start", "start", Vector3(0, 0, 3))
	_spawn("FromHall", "from_hall", Vector3(4.0, 0, -2.8))
	_nexit("ToHall", "noir_hall_1", "from_lobby", Vector3(4.0, 0, -4.8))
	_furn("Desk", Vector3(-3.0, 0, -2.5), Vector3(2.4, 0.9, 0.8))
	_furn("Bench", Vector3(3.5, 0, 3.6), Vector3(2.2, 0.45, 0.6))
	_resident("Super", Vector3(-3.0, 0, -1.4))
	_talk("Mailboxes", "sign", "noir_mailboxes", "lpc_objects_cabinets_05", Vector3(-5.6, 0, 1.0))


func _hall(id: String, below: String, below_spawn: String, above: String, above_spawn: String, west: String, east: String) -> void:
	_begin(id)
	_mood("explore", Color("#6a6070"), 0.35, 0.15, Color("#e8d0a8"), Color("#0a0a0e"))
	_ground("Floor", Vector3(0, -0.25, 0), Vector3(4, 0.5, 14), FLOOR)
	_walls(4, 14, {"s": 0.0, "n": 0.0, "w": 0.0, "e": 0.0})
	_spawn("Start", "start", Vector3(0, 0, 4.8))
	_spawn("FromBelow", "from_below", Vector3(0, 0, 4.8))
	_spawn("FromAbove", "from_above", Vector3(0, 0, -4.8))
	_spawn("FromWest", "from_west", Vector3(0, 0, 1.2))
	_spawn("FromEast", "from_east", Vector3(0, 0, -1.2))
	_nexit("Down", below, below_spawn, Vector3(0, 0, 6.8))
	_nexit("Up", above, above_spawn, Vector3(0, 0, -6.8))
	_nexit("West", west, "from_hall", Vector3(-1.9, 0, 0))
	_nexit("East", east, "from_hall", Vector3(1.9, 0, 0))


func _noir_hall_1() -> void:
	_hall("noir_hall_1", "noir_lobby", "from_hall", "noir_hall_2", "from_below", "noir_apt_1a", "noir_apt_1b")


func _noir_hall_2() -> void:
	_hall("noir_hall_2", "noir_hall_1", "from_above", "noir_roof", "from_stairs", "noir_apt_2a", "noir_apt_2b")


func _noir_apt_1a() -> void:
	_apartment("noir_apt_1a", 3.0, "noir_hall_1", "from_west", 1)


func _noir_apt_1b() -> void:
	_apartment("noir_apt_1b", -3.0, "noir_hall_1", "from_east", 2)


func _noir_apt_2a() -> void:
	_apartment("noir_apt_2a", 3.0, "noir_hall_2", "from_west", 3)


## The detective's apartment: the same shell plus the habits (coffee, fridge, ashtray, bed) and the brooding window.
func _noir_apt_2b() -> void:
	_apartment("noir_apt_2b", -3.0, "noir_hall_2", "from_east", 4)
	_talk("Window", "sign", "noir_brood", "lpc_objects_cabinets_12", Vector3(0.0, 0, -3.6))
	_talk("CoffeePot", "sign", "noir_coffee", "lpc_objects_kitchen_01", Vector3(-4.2, 0, 0.4))
	_talk("Fridge", "sign", "noir_fridge", "lpc_objects_cabinets_03", Vector3(-4.2, 0, -0.9))
	_talk("Ashtray", "sign", "noir_smokes", "dungeon_table", Vector3(2.4, 0, 2.6))
	_talk("BedRest", "sign", "noir_sleep", "survival_bedroll", Vector3(-3.6, 0, -1.4))
	_talk("Note", "sign", "noir_note", "survival_box", Vector3(-1.6, 0, 2.6))


func _noir_roof() -> void:
	_begin("noir_roof")
	_mood("explore", Color("#405068"), 0.5, 0.1, Color("#a8b8d8"), Color("#05070c"))
	_ground("Roof", Vector3(0, -0.25, 0), Vector3(12, 0.5, 12), FLOOR)
	_walls(12, 12, {"s": 0.0})
	_spawn("Start", "start", Vector3(0, 0, 3.8))
	_spawn("FromStairs", "from_stairs", Vector3(0, 0, 3.8))
	_nexit("Stairs", "noir_hall_2", "from_above", Vector3(0, 0, 5.8))
	_furn("WaterTank", Vector3(-3.5, 0, -3.5), Vector3(2.0, 2.2, 2.0))
	_furn("Vent", Vector3(3.0, 0, -1.0), Vector3(1.0, 1.0, 1.0))
