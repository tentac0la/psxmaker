extends "res://tools/build_isle_rooms.gd"
## Shared helpers for small adventure room builders (build_tot_rooms.gd, build_feast_rooms.gd):
## textured walls, a walled box with gaps, labelled exits and grouped foes. Extend this, not
## build_isle_rooms.gd, and override _names() so exits are labelled with the target room's name.
## Not runnable on its own (its _ready is build_isle_rooms'; subclasses replace it).

const DUNGEON := "res://art/textures/lpc_terrain_dungeon/010.png"
const CEMENT := "res://art/textures/lpc_terrain_cement/010.png"
const DIRT := "res://art/textures/lpc_terrain_dirt/010.png"
const FLOOR := "res://art/textures/lpc_castle_castlefloors/010.png"


## Room id -> display name for exit labels (override).
func _names() -> Dictionary:
	return {}


func _tex(n: String, path: String) -> void:
	(geo.get_node(n) as PSXBlock).texture = load(path) if ResourceLoader.exists(path) else null


func _texb(n: String, c: Vector3, s: Vector3, path: String) -> void:
	_block(n, c, s, "wall")
	_tex(n, path)


func _pexit(n: String, to_room: String, to_spawn: String, pos: Vector3) -> void:
	var ex := RoomExit.new()
	ex.to_room = to_room
	ex.to_spawn = to_spawn
	ex.label = str(_names().get(to_room, ""))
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
