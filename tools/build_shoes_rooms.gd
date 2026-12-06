extends "res://tools/build_isle_rooms.gd"
## One-off: generates the shoes demo room (rooms/shoes_*.tscn) ONLY, then quits.
##     godot --headless --path . res://tools/build_shoes_rooms.tscn
## Reuses the island builder's helpers; never builds the demo, island, BRP or PbtA rooms.

const ROOMS := ["shoes_demo"]


func _ready() -> void:
	for id in ROOMS:
		call("_" + id)
		await _save(id)
	get_tree().quit()


## One room: a speaker sign (three checks that can teach skills), a brute you can get past many ways, a stuck door (learn: Lockwork),
## and the ending behind the door.
func _shoes_demo() -> void:
	_begin("shoes_demo")
	_mood("explore", Color("#a0b0a0"), 0.5, 0.6, Color("#fff0d0"), Color("#202028"))
	_ground("Ground", Vector3(0, -0.25, 0), Vector3(14, 0.5, 12), GRASS)
	_block("WallL", Vector3(-4, 0.6, -2), Vector3(6, 1.2, 0.4), "wall")
	_block("WallR", Vector3(4, 0.6, -2), Vector3(6, 1.2, 0.4), "wall")
	_spawn("Start", "start", Vector3(0, 0, 4))
	_talk("Talk", "sign", "shoes_demo", "nature_sign", Vector3(-3, 0, 2))
	var door := InteractableSpawn.new()
	door.kind = "shoes_door"
	_marker("StuckDoor", door, Vector3(0, 0, -2))
	_talk("Ending", "altar", "shoes_demo_end", "graveyard_altar_stone", Vector3(0, 0, -4.5))
	# the brute guards the yard but won't start anything: talk, trick, arm-wrestle or shove past (or pick a fight)
	var brute := _unit("Brute", "shoes_brute", Vector3(4, 0, 1.5), "neutral", "aggressive")
	brute.group = "brute"
	brute.hostile_flag = "brute_hostile"
	brute.dialogue = "shoes_brute"
