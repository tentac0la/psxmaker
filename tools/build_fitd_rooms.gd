extends "res://tools/build_isle_rooms.gd"
## One-off: generates the Forged in the Dark rooms (rooms/fitd_*.tscn) ONLY, then quits.
##     godot --headless --path . res://tools/build_fitd_rooms.tscn            # all four (overwrites them)
##     ... -- fitd_chapel                                                     # just one
## Reuses the island builder's helpers (this file only extends it); never builds the demo, island, PbtA or other rooms.
## Adventure: data/adventures.json "fitd_vampires". Art already in the repo: Kenney Graveyard / Nature / Mini Dungeon
## kits (CC0), LPC terrain (CC-BY-SA / GPL). After the first run, edit the rooms in the editor like any other.

const DUNGEON := "res://art/textures/lpc_terrain_dungeon/010.png"
const CEMENT := "res://art/textures/lpc_terrain_cement/010.png"
const DIRT := "res://art/textures/lpc_terrain_dirt/010.png"
const ROOMS := ["fitd_haven", "fitd_streets", "fitd_chapel", "fitd_vault"]
const FITD_SIGNS := {"fitd_haven": "Haven", "fitd_streets": "Streets", "fitd_chapel": "Chapel", "fitd_vault": "Vault"}


func _ready() -> void:
	var only: Array = Array(OS.get_cmdline_user_args()).filter(func(a): return str(a).begins_with("fitd_"))
	for id in ROOMS:
		if only.is_empty() or id in only:
			call("_" + id)
			await _save(id)
	get_tree().quit()


func _tex(n: String, path: String) -> void:
	(geo.get_node(n) as PSXBlock).texture = load(path) if ResourceLoader.exists(path) else null


func _fexit(n: String, to_room: String, to_spawn: String, pos: Vector3) -> void:
	var ex := RoomExit.new()
	ex.to_room = to_room
	ex.to_spawn = to_spawn
	ex.label = str(FITD_SIGNS.get(to_room, ""))
	ex.radius = 1.2
	_marker(n, ex, pos)


func _walls(w: float, d: float) -> void:
	for x in [["WallW", Vector3(-w / 2 - 0.2, 1.5, 0), Vector3(0.4, 3, d)], ["WallE", Vector3(w / 2 + 0.2, 1.5, 0), Vector3(0.4, 3, d)],
			["WallN1", Vector3(-w / 4 - 0.75, 1.5, -d / 2 - 0.2), Vector3(w / 2 - 1.5, 3, 0.4)], ["WallN2", Vector3(w / 4 + 0.75, 1.5, -d / 2 - 0.2), Vector3(w / 2 - 1.5, 3, 0.4)],
			["WallS1", Vector3(-w / 4 - 0.75, 1.5, d / 2 + 0.2), Vector3(w / 2 - 1.5, 3, 0.4)], ["WallS2", Vector3(w / 4 + 0.75, 1.5, d / 2 + 0.2), Vector3(w / 2 - 1.5, 3, 0.4)]]:
		_block(x[0], x[1], x[2], "wall")
		_tex(x[0], CEMENT)


## The crew's haven: the patron and the job. Start of the adventure; exit north to the streets.
func _fitd_haven() -> void:
	_begin("fitd_haven")
	_mood("explore", Color("#605070"), 0.35, 0.1, Color("#a080a0"), Color("#000000"))
	_ground("Floor", Vector3(0, -0.25, 0), Vector3(12, 0.5, 10), DUNGEON)
	_walls(12, 10)
	_block("WallSGap", Vector3(0, 1.5, 5.2), Vector3(3, 3, 0.4), "wall")   # no south exit here
	_tex("WallSGap", CEMENT)
	_spawn("Start", "start", Vector3(0, 0, 2.5))
	_spawn("FromStreets", "from_streets", Vector3(0, 0, -3.5))
	_fexit("ToStreets", "fitd_streets", "from_haven", Vector3(0, 0, -4.8))
	var p := _unit("Patron", "fitd_patron", Vector3(-2.5, 0, -1), "neutral", "cautious")
	p.dialogue = "fitd_patron"


## Streets: the checkpoint (group Prowl or Sway) and the hunters on patrol.
func _fitd_streets() -> void:
	_begin("fitd_streets")
	_mood("explore", Color("#506080"), 0.35, 0.25, Color("#a0b0d0"), Color("#080814"))
	_ground("Street", Vector3(0, -0.25, 0), Vector3(14, 0.5, 18), DIRT)
	_edge("Tree", ["nature_tree_default_dark", "nature_tree_oak_dark"], Vector2(6.5, 8.5), 1.6,
		[{"side": "n", "from": -1.5, "to": 1.5}, {"side": "s", "from": -1.5, "to": 1.5}], 61)
	_spawn("Start", "start", Vector3(0, 0, 7.0))
	_spawn("FromHaven", "from_haven", Vector3(0, 0, 7.0))
	_spawn("FromChapel", "from_chapel", Vector3(0, 0, -7.0))
	_fexit("ToHaven", "fitd_haven", "from_streets", Vector3(0, 0, 8.7))
	_fexit("ToChapel", "fitd_chapel", "from_streets", Vector3(0, 0, -8.7))
	_talk("Gate", "sign", "fitd_gate", "nature_sign", Vector3(-2.5, 0, 3.5))
	# the checkpoint: they stop you on sight (units.json "confront") and you Prowl/Sway past (they're gone for good)
	# or it comes to blows; slipping by unseen leaves nobody to fight
	for w in [["Hunters1", "fitd_hunter", Vector3(2.5, 0, -1.5)], ["Hunters2", "fitd_hunter", Vector3(-3, 0, -3.5)], ["Hound", "fitd_hound", Vector3(0, 0, -5)]]:
		var u := _unit(str(w[0]), str(w[1]), w[2], "neutral", "aggressive")
		u.group = "checkpoint"
		u.dialogue = "fitd_gate"


## Chapel: the sexton's notes (the vault key) and its guards.
func _fitd_chapel() -> void:
	_begin("fitd_chapel")
	_mood("explore", Color("#706060"), 0.35, 0.15, Color("#c0a0a0"), Color("#000000"))
	_ground("Floor", Vector3(0, -0.25, 0), Vector3(12, 0.5, 14), DUNGEON)
	_walls(12, 14)
	_block("Dais", Vector3(-3.2, 0.25, -3.5), Vector3(3.6, 0.5, 2.5), "platform")   # off to the side: the aisle to the back exit stays clear
	_tex("Dais", CEMENT)
	_block("DaisStep", Vector3(-3.2, 0.125, -1.85), Vector3(2.4, 0.25, 0.8), "platform")   # one navmesh climb (0.25) per step
	_tex("DaisStep", CEMENT)
	_spawn("Start", "start", Vector3(0, 0, 5))
	_spawn("FromStreets", "from_streets", Vector3(0, 0, 5))
	_spawn("FromVault", "from_vault", Vector3(0, 0, -5.8))
	_fexit("ToStreets", "fitd_streets", "from_chapel", Vector3(0, 0, 6.8))
	_fexit("ToVault", "fitd_vault", "from_chapel", Vector3(0, 0, -6.9))
	_talk("Alcove", "sign", "fitd_alcove", "survival_bedroll", Vector3(3.6, 0, -5.6))   # one rest before the vault
	_talk("Notes", "sign", "fitd_notes", "graveyard_bench", Vector3(3.5, 0, 1))
	_unit("Marksman", "fitd_crossbow", Vector3(2.5, 0, -2.5), "enemy", "aggressive")
	_unit("SunPriest", "fitd_sun_priest", Vector3(0.8, 0, -4.0), "enemy", "aggressive")
	_unit("Ghoul", "fitd_ghoul", Vector3(0, 0, -1), "enemy", "aggressive")


## Vault: the Inquisitor guards the relic; taking it ends the adventure.
func _fitd_vault() -> void:
	_begin("fitd_vault")
	_mood("explore", Color("#605870"), 0.3, 0.1, Color("#806080"), Color("#000000"))
	_ground("Floor", Vector3(0, -0.25, 0), Vector3(10, 0.5, 10), DUNGEON)
	_walls(10, 10)
	_spawn("Start", "start", Vector3(0, 0, 3.5))
	_spawn("FromChapel", "from_chapel", Vector3(0, 0, 3.5))
	_fexit("ToChapel", "fitd_chapel", "from_vault", Vector3(0, 0, 4.8))
	_talk("Relic", "altar", "fitd_relic", "graveyard_altar_stone", Vector3(0, 0, -3.8))
	_unit("Inquisitor", "fitd_inquisitor", Vector3(0, 0, -1.5), "enemy", "aggressive")
	_unit("Ghoul", "fitd_ghoul", Vector3(-2.5, 0, -2.5), "enemy", "aggressive")
