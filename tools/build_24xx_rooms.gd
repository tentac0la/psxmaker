extends "res://tools/build_isle_rooms.gd"
## One-off: generates the 24XX "Dead Air" rooms (rooms/24xx_derelict_*.tscn) ONLY, then quits.
##     godot --headless --path . res://tools/build_24xx_rooms.tscn            # all four (overwrites them)
##     ... -- 24xx_derelict_hold                                              # just one
## Reuses the island builder's helpers; never builds the demo, island or other rulesets' rooms.
## Art already in the repo: Kenney Space and Factory kits (CC0), LPC terrain (CC-BY-SA / GPL).

const FLOOR := "res://art/textures/lpc_terrain_cement/001.png"
const DARK := "res://art/textures/lpc_terrain_dungeon/000.png"
const ROOMS := ["24xx_derelict_dock", "24xx_derelict_hold", "24xx_derelict_engine", "24xx_derelict_bridge"]
const NAMES := {"24xx_derelict_dock": "Dock", "24xx_derelict_hold": "Hold", "24xx_derelict_engine": "Engine room", "24xx_derelict_bridge": "Bridge"}
const CLUTTER := ["kenney_space_barrels", "kenney_space_barrel", "kenney_factory_box_large", "kenney_space_structure", "kenney_space_supports_high"]


func _ready() -> void:
	var only: Array = Array(OS.get_cmdline_user_args()).filter(func(a): return str(a).begins_with("24xx_"))
	for id in ROOMS:
		if only.is_empty() or id in only:
			call("_" + id)
			await _save(id)
	get_tree().quit()


func _xexit(n: String, to_room: String, to_spawn: String, pos: Vector3) -> void:
	var ex := RoomExit.new()
	ex.to_room = to_room
	ex.to_spawn = to_spawn
	ex.label = str(NAMES.get(to_room, ""))
	ex.radius = 1.2
	_marker(n, ex, pos)


func _crew(prefix: String, id: String, spots: Array, group: String, dialogue: String) -> void:
	for i in spots.size():
		var u := _unit("%s%d" % [prefix, i + 1], id, spots[i], "neutral", "aggressive")
		u.group = group
		u.dialogue = dialogue


## The dock: the deck-plan console (Know) and a supply crate (Fix).
func _24xx_derelict_dock() -> void:
	_begin("24xx_derelict_dock")
	_mood("explore", Color("#8090a8"), 0.5, 0.5, Color("#e0e8f0"), Color("#101820"))
	_ground("Deck", Vector3(0, -0.25, 0), Vector3(16, 0.5, 12), FLOOR)
	_edge("Wall", CLUTTER, Vector2(7.5, 5.5), 2.2, [{"side": "n", "from": -1.5, "to": 1.5}], 241)
	_prop("Hangar", "kenney_space_hangar_smalla", Vector3(-4.5, 0, 3.0), 0)
	_spawn("Start", "start", Vector3(0, 0, 3.5))
	_spawn("FromHold", "from_hold", Vector3(0, 0, -3.5))
	_xexit("ToHold", "24xx_derelict_hold", "from_dock", Vector3(0, 0, -5.4))
	_talk("Briefing", "sign", "24xx_derelict_briefing", "kenney_space_desk_computer", Vector3(3.5, 0, 0.5))
	_talk("Crate", "sign", "24xx_derelict_crate", "kenney_factory_box_large", Vector3(-3.5, 0, -1.5))


## The hold: two scrap drones (Sneak or fight) and an armory locker (Fix).
func _24xx_derelict_hold() -> void:
	_begin("24xx_derelict_hold")
	_mood("explore", Color("#706868"), 0.4, 0.4, Color("#d8c8b8"), Color("#101010"))
	_ground("Hold", Vector3(0, -0.25, 0), Vector3(16, 0.5, 16), FLOOR)
	_edge("Wall", CLUTTER, Vector2(7.5, 7.5), 2.0, [{"side": "n", "from": -1.5, "to": 1.5}, {"side": "s", "from": -1.5, "to": 1.5}], 242)
	_prop("Cover1", "kenney_factory_box_large", Vector3(-2.5, 0, 0.5), 20)
	_prop("Cover2", "kenney_factory_box_large", Vector3(2.5, 0, 0.5), -20)
	_spawn("Start", "start", Vector3(0, 0, 6))
	_spawn("FromDock", "from_dock", Vector3(0, 0, 6))
	_spawn("FromEngine", "from_engine", Vector3(0, 0, -6))
	_xexit("ToDock", "24xx_derelict_dock", "from_hold", Vector3(0, 0, 7.4))
	_xexit("ToEngine", "24xx_derelict_engine", "from_hold", Vector3(0, 0, -7.4))
	_talk("Locker", "sign", "24xx_derelict_locker", "kenney_space_barrels", Vector3(-5.0, 0, 4.5))
	_crew("Drone", "24xx_derelict_drone", [Vector3(-3, 0, -3), Vector3(3, 0, -3.5)], "drones", "24xx_derelict_drones")


## The engine room: rust crawlers (Sneak, hard, or fight) and the cold generator (Fix, hard).
func _24xx_derelict_engine() -> void:
	_begin("24xx_derelict_engine")
	_mood("explore", Color("#607088"), 0.4, 0.3, Color("#c0d0e8"), Color("#080c14"))
	_ground("Floor", Vector3(0, -0.25, 0), Vector3(16, 0.5, 16), DARK)
	_edge("Wall", CLUTTER, Vector2(7.5, 7.5), 2.0, [{"side": "n", "from": -1.5, "to": 1.5}, {"side": "s", "from": -1.5, "to": 1.5}], 243)
	_spawn("Start", "start", Vector3(0, 0, 6))
	_spawn("FromHold", "from_hold", Vector3(0, 0, 6))
	_spawn("FromBridge", "from_bridge", Vector3(0, 0, -6))
	_xexit("ToHold", "24xx_derelict_hold", "from_engine", Vector3(0, 0, 7.4))
	_xexit("ToBridge", "24xx_derelict_bridge", "from_engine", Vector3(0, 0, -7.4))
	_talk("Generator", "sign", "24xx_derelict_generator", "kenney_space_machine_generatorlarge", Vector3(5.0, 0, 3.5))
	_crew("Crawler", "24xx_derelict_crawler", [Vector3(-3, 0, -2), Vector3(3, 0, -2.5)], "crawlers", "24xx_derelict_crawlers")


## The bridge: the deck warden (Talk, hard, or fight) and the beacon console.
func _24xx_derelict_bridge() -> void:
	_begin("24xx_derelict_bridge")
	_mood("explore", Color("#806060"), 0.35, 0.2, Color("#e0a090"), Color("#100808"))
	_ground("Floor", Vector3(0, -0.25, 0), Vector3(14, 0.5, 14), DARK)
	_edge("Wall", CLUTTER, Vector2(6.5, 6.5), 2.0, [{"side": "s", "from": -1.5, "to": 1.5}], 244)
	_spawn("Start", "start", Vector3(0, 0, 5))
	_spawn("FromEngine", "from_engine", Vector3(0, 0, 5))
	_xexit("ToEngine", "24xx_derelict_engine", "from_bridge", Vector3(0, 0, 6.4))
	_talk("Console", "sign", "24xx_derelict_beacon", "kenney_space_desk_computer", Vector3(0, 0, -5.2))
	_crew("Warden", "24xx_derelict_warden", [Vector3(0, 0, -2.5)], "warden", "24xx_derelict_warden")
