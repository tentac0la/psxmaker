extends "res://tools/build_isle_rooms.gd"
## One-off: generates the Majestic adventure's rooms (rooms/msr_*.tscn) and only those, then quits.
##     godot --headless --path . res://tools/build_msr_rooms.tscn            # all four (overwrites them)
##     ... -- msr_lab                                                        # just one
## Adventure: data/adventures.json "majestic". Art already in the repo: Kenney Mini Dungeon / Survival /
## Graveyard kits (CC0), LPC terrain and characters (see art/*/CREDITS.md).

const FLOOR := "res://art/textures/lpc_terrain_mountains/010.png"
const ASPHALT := "res://art/textures/lpc_terrain_dirt2/010.png"
const CRATES := ["survival_box", "survival_box_large", "survival_box_open", "survival_barrel", "dungeon_barrel"]


func _ready() -> void:
	var only: Array = Array(OS.get_cmdline_user_args()).filter(func(a): return str(a).begins_with("msr_"))
	for id in ["msr_street", "msr_warehouse", "msr_lab", "msr_rooftop"]:
		if only.is_empty() or id in only:
			call("_" + id)
			await _save(id)
	get_tree().quit()


func _walls(half: Vector2, gaps: Array) -> void:
	# four walls with door gaps: gaps = [{"side", "from", "to"}]
	for side in ["n", "s", "e", "w"]:
		var along := half.x if side in ["n", "s"] else half.y
		var cuts: Array = [-along]
		for g in gaps:
			if g["side"] == side:
				cuts.append(float(g["from"]))
				cuts.append(float(g["to"]))
		cuts.append(along)
		for i in range(0, cuts.size(), 2):
			var a: float = cuts[i]
			var b: float = cuts[i + 1]
			if b - a < 0.1:
				continue
			var mid := (a + b) / 2.0
			var pos := Vector3(mid, 1.0, -half.y if side == "n" else half.y) if side in ["n", "s"] else Vector3(-half.x if side == "w" else half.x, 1.0, mid)
			var size := Vector3(b - a, 2.0, 0.4) if side in ["n", "s"] else Vector3(0.4, 2.0, b - a)
			_block("Wall_%s%d" % [side, i], pos, size, "wall")


func _msr_street() -> void:
	_begin("msr_street")
	_mood("explore", Color("#8090b0"), 0.45, 0.4, Color("#c0c8ff"), Color("#101828"))
	_ground("Street", Vector3(0, -0.25, 0), Vector3(16, 0.5, 16), ASPHALT)
	_walls(Vector2(8, 8), [{"side": "n", "from": -1.5, "to": 1.5}])
	_scatter("Junk", CRATES, Rect2(-7, -7, 14, 14), 10, [Vector3(0, 5, 2.5), Vector3(0, -6, 2.5), Vector3(-3, 3, 2)], 71)
	_spawn("Start", "start", Vector3(0, 0, 6))
	_spawn("FromWarehouse", "from_warehouse", Vector3(0, 0, -6))
	_exit("ToWarehouse", "msr_warehouse", "from_street", Vector3(0, 0, -7.6))
	var c := _unit("Contact", "msr_contact", Vector3(-3, 0, 3), "neutral", "hold")
	c.dialogue = "msr_briefing"
	for p in [Vector3(-3, 0, -4), Vector3(3, 0, -4.5), Vector3(0, 0, -3)]:
		_unit("Thug%d" % (int(p.x) + 5), "msr_thug", p, "enemy", "aggressive")


func _msr_warehouse() -> void:
	_begin("msr_warehouse")
	_mood("explore", Color("#a09080"), 0.4, 0.3, Color("#ffe0c0"), Color("#100c08"))
	_ground("Floor", Vector3(0, -0.25, 0), Vector3(16, 0.5, 16), FLOOR)
	_walls(Vector2(8, 8), [{"side": "s", "from": -1.5, "to": 1.5}, {"side": "n", "from": -1.5, "to": 1.5}])
	for i in 4:
		_prop("Column%d" % i, "dungeon_column", Vector3(-4 + (i % 2) * 8, 0, -2 + (i / 2) * 4), 0)
	_scatter("Crate", CRATES, Rect2(-7, -7, 14, 14), 14, [Vector3(0, 6, 2.5), Vector3(0, -6, 2.5), Vector3(4, 4, 1.5)], 72)
	_spawn("FromStreet", "from_street", Vector3(0, 0, 6))
	_spawn("FromLab", "from_lab", Vector3(0, 0, -6))
	_exit("ToStreet", "msr_street", "from_warehouse", Vector3(0, 0, 7.6))
	_exit("ToLab", "msr_lab", "from_warehouse", Vector3(0, 0, -7.6))
	_talk("Crates", "sign", "msr_crates", "survival_chest", Vector3(4, 0, 4))
	_unit("Gunner1", "msr_gunner", Vector3(-4, 0, -5), "enemy", "ranged")
	_unit("Gunner2", "msr_gunner", Vector3(4, 0, -5), "enemy", "ranged")
	_unit("Drone1", "msr_drone", Vector3(0, 0, -4), "enemy", "ranged")


func _msr_lab() -> void:
	_begin("msr_lab")
	_mood("explore", Color("#80b0c0"), 0.5, 0.3, Color("#c0f0ff"), Color("#081018"))
	_ground("Floor", Vector3(0, -0.25, 0), Vector3(14, 0.5, 14), FLOOR)
	_walls(Vector2(7, 7), [{"side": "s", "from": -1.5, "to": 1.5}, {"side": "n", "from": -1.5, "to": 1.5}])
	_prop("Bench1", "survival_workbench", Vector3(-5, 0, 0), 90)
	_prop("Bench2", "survival_workbench_anvil", Vector3(5, 0, 0), -90)
	_prop("Table", "dungeon_table", Vector3(-4, 0, 4), 0)
	_spawn("FromWarehouse", "from_warehouse", Vector3(0, 0, 5))
	_spawn("FromRoof", "from_rooftop", Vector3(0, 0, -5))
	_exit("ToWarehouse", "msr_warehouse", "from_lab", Vector3(0, 0, 6.6))
	_exit("ToRoof", "msr_rooftop", "from_lab", Vector3(0, 0, -6.6))
	_talk("Console", "sign", "msr_console", "dungeon_table", Vector3(4, 0, 4))
	_unit("Lieutenant", "msr_lieutenant", Vector3(0, 0, -3.5), "enemy", "aggressive")
	_unit("Drone1", "msr_drone", Vector3(-3, 0, -4), "enemy", "ranged")
	_unit("Drone2", "msr_drone", Vector3(3, 0, -4), "enemy", "ranged")


func _msr_rooftop() -> void:
	_begin("msr_rooftop")
	_mood("explore", Color("#9090c0"), 0.5, 0.5, Color("#d0d0ff"), Color("#181830"))
	_ground("Roof", Vector3(0, -0.25, 0), Vector3(16, 0.5, 16), FLOOR)
	_walls(Vector2(8, 8), [{"side": "s", "from": -1.5, "to": 1.5}])
	_scatter("Vent", ["survival_barrel", "dungeon_wood_structure", "survival_box_large"], Rect2(-7, -7, 14, 14), 6,
		[Vector3(0, 6, 2.5), Vector3(0, -3, 3.5)], 74)
	_spawn("FromLab", "from_lab", Vector3(0, 0, 6))
	_exit("ToLab", "msr_lab", "from_rooftop", Vector3(0, 0, 7.6))
	_talk("Beacon", "msr_beacon", "msr_finale", "dungeon_banner", Vector3(0, 0, -5.6))   # off the wall, with a use ring
	_unit("Overlord", "msr_overlord", Vector3(0, 0, -4), "enemy", "aggressive")
	_unit("Thug1", "msr_thug", Vector3(-3, 0, -3), "enemy", "aggressive")
	_unit("Thug2", "msr_thug", Vector3(3, 0, -3), "enemy", "aggressive")
