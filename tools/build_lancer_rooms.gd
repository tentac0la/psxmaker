extends "res://tools/build_isle_rooms.gd"
## One-off: generates the Lancer adventure rooms (rooms/ln_*.tscn) ONLY, then quits.
##     godot --headless --path . res://tools/build_lancer_rooms.tscn            # all four (overwrites them)
##     ... -- ln_yard                                                           # just one
## Reuses the island builder's helpers; never builds the demo, island or other rulesets' rooms.
## Art: Kenney Space, Factory and Tower Defense kits (CC0), LPC cement terrain.

const FLOOR := "res://art/textures/lpc_terrain_cement/001.png"
const DARK := "res://art/textures/lpc_terrain_dungeon/000.png"
const ROOMS := ["ln_dock", "ln_yard", "ln_relay", "ln_core"]
const NAMES := {"ln_dock": "Dock", "ln_yard": "Yard", "ln_relay": "Relay", "ln_core": "Core"}
const CLUTTER := ["kenney_space_barrels", "kenney_space_barrel", "kenney_factory_box_large", "kenney_space_rock_largea", "kenney_space_structure"]


func _ready() -> void:
	var only: Array = Array(OS.get_cmdline_user_args()).filter(func(a): return str(a).begins_with("ln_"))
	for id in ROOMS:
		if only.is_empty() or id in only:
			call("_" + id)
			await _save(id)
	get_tree().quit()


func _lexit(n: String, to_room: String, to_spawn: String, pos: Vector3) -> void:
	var ex := RoomExit.new()
	ex.to_room = to_room
	ex.to_spawn = to_spawn
	ex.label = str(NAMES.get(to_room, ""))
	ex.radius = 1.2
	_marker(n, ex, pos)


func _foes(prefix: String, ids: Array, spots: Array, group: String) -> void:
	for i in ids.size():
		var u := _unit("%s%d" % [prefix, i + 1], str(ids[i]), spots[i], "enemy", "aggressive")
		u.group = group


## The dock: briefing console, supply crate, the way out north.
func _ln_dock() -> void:
	_begin("ln_dock")
	_mood("explore", Color("#8090a8"), 0.5, 0.5, Color("#e0e8f0"), Color("#101820"))
	_ground("Deck", Vector3(0, -0.25, 0), Vector3(16, 0.5, 12), FLOOR)
	_edge("Wall", ["kenney_space_structure", "kenney_space_supports_high"], Vector2(7.5, 5.5), 2.2, [{"side": "n", "from": -1.5, "to": 1.5}], 201)
	_prop("Hangar", "kenney_space_hangar_smalla", Vector3(-4.5, 0, 3.0), 0)
	_spawn("Start", "start", Vector3(0, 0, 3.5))
	_spawn("FromYard", "from_yard", Vector3(0, 0, -3.5))
	_lexit("ToYard", "ln_yard", "from_dock", Vector3(0, 0, -5.4))
	_talk("Briefing", "sign", "ln_briefing", "kenney_space_desk_computer", Vector3(3.5, 0, 0.5))
	_talk("Crate", "sign", "ln_crate", "kenney_factory_box_large", Vector3(-3.5, 0, -1.5))


## The yard: a gate panel and a squad of drones.
func _ln_yard() -> void:
	_begin("ln_yard")
	_mood("explore", Color("#706868"), 0.4, 0.4, Color("#d8c8b8"), Color("#101010"))
	_ground("Yard", Vector3(0, -0.25, 0), Vector3(16, 0.5, 16), FLOOR)
	_edge("Wall", CLUTTER, Vector2(7.5, 7.5), 2.0, [{"side": "n", "from": -1.5, "to": 1.5}, {"side": "s", "from": -1.5, "to": 1.5}], 202)
	_spawn("Start", "start", Vector3(0, 0, 6))
	_spawn("FromDock", "from_dock", Vector3(0, 0, 6))
	_spawn("FromRelay", "from_relay", Vector3(0, 0, -6))
	_lexit("ToDock", "ln_dock", "from_yard", Vector3(0, 0, 7.4))
	_lexit("ToRelay", "ln_relay", "from_yard", Vector3(0, 0, -7.4))
	_talk("Gate", "sign", "ln_gate", "kenney_space_gate_complex", Vector3(-4.5, 0, 4.5))
	_prop("Crater", "kenney_space_crater", Vector3(3.5, 0, 0.5), 0)
	_foes("Foe", ["ln_grunt", "ln_grunt", "ln_grunt", "ln_assault"], [Vector3(-3, 0, -3), Vector3(3, 0, -3.5), Vector3(0, 0, -2), Vector3(0, 0, -5)], "yard")


## The relay: terminal, repair bay, a sniper behind scouts.
func _ln_relay() -> void:
	_begin("ln_relay")
	_mood("explore", Color("#607088"), 0.4, 0.3, Color("#c0d0e8"), Color("#080c14"))
	_ground("Floor", Vector3(0, -0.25, 0), Vector3(16, 0.5, 16), DARK)
	_edge("Wall", CLUTTER, Vector2(7.5, 7.5), 2.0, [{"side": "n", "from": -1.5, "to": 1.5}, {"side": "s", "from": -1.5, "to": 1.5}], 203)
	_prop("Cover1", "kenney_factory_box_large", Vector3(-2.5, 0, -1.0), 20)
	_prop("Cover2", "kenney_factory_box_large", Vector3(2.5, 0, -1.0), -20)
	_spawn("Start", "start", Vector3(0, 0, 6))
	_spawn("FromYard", "from_yard", Vector3(0, 0, 6))
	_spawn("FromCore", "from_core", Vector3(0, 0, -6))
	_lexit("ToYard", "ln_yard", "from_relay", Vector3(0, 0, 7.4))
	_lexit("ToCore", "ln_core", "from_relay", Vector3(0, 0, -7.4))
	_talk("Terminal", "sign", "ln_terminal", "kenney_space_desk_computer", Vector3(-5.0, 0, 3.5))
	_talk("Bay", "sign", "ln_camp", "kenney_factory_machine", Vector3(5.0, 0, 3.5))
	_foes("Foe", ["ln_scout", "ln_scout", "ln_sniper", "ln_grunt"], [Vector3(-3, 0, -3), Vector3(3, 0, -3), Vector3(0, 0, -5.5), Vector3(0, 0, -3)], "relay")


## The core: the demolisher and its berserker, the console.
func _ln_core() -> void:
	_begin("ln_core")
	_mood("explore", Color("#806060"), 0.35, 0.2, Color("#e0a090"), Color("#100808"))
	_ground("Floor", Vector3(0, -0.25, 0), Vector3(14, 0.5, 14), DARK)
	_edge("Wall", CLUTTER, Vector2(6.5, 6.5), 2.0, [{"side": "s", "from": -1.5, "to": 1.5}], 204)
	_spawn("Start", "start", Vector3(0, 0, 5))
	_spawn("FromRelay", "from_relay", Vector3(0, 0, 5))
	_lexit("ToRelay", "ln_relay", "from_core", Vector3(0, 0, 6.4))
	_talk("Console", "sign", "ln_console", "kenney_space_machine_generator", Vector3(0, 0, -5.2))
	_foes("Foe", ["ln_demolisher", "ln_berserker", "ln_grunt"], [Vector3(0, 0, -2.5), Vector3(-3, 0, -2), Vector3(3, 0, -1.5)], "core")
