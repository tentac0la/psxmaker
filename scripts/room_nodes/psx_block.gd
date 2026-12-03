@tool
@icon("res://addons/psx_room_tools/icon_block.svg")
class_name PSXBlock
extends CSGBox3D
## Blockout geometry for rooms: floors, walls, pillars, crates.
## Resize with the orange handles in the editor. Has collision (for line of sight)
## and is baked into the room's navmesh when placed under the Geometry node.

@export var color_a := Color("#6a6a72"):
	set(v):
		color_a = v
		_apply()
@export var color_b := Color("#55555d"):
	set(v):
		color_b = v
		_apply()


## An imported texture (art/textures/...) instead of the checker colours. Tiles in world space.
@export var texture: Texture2D:
	set(v):
		texture = v
		_apply()
@export_range(0.1, 4.0, 0.05) var tiles_per_meter := 1.0:
	set(v):
		tiles_per_meter = v
		_apply()


func _init() -> void:
	use_collision = true


func _ready() -> void:
	use_collision = true
	_apply()


func _apply() -> void:
	if texture:
		material = Placeholder.psx_textured(texture, tiles_per_meter)
	else:
		material = Placeholder.psx_material(color_a, color_b)


## Presets used by the PSX Room dock.
static func make(kind: String) -> PSXBlock:
	var b := PSXBlock.new()
	match kind:
		"floor":
			b.size = Vector3(8, 0.5, 8)
			b.position.y = -0.25
			b.color_a = Color("#7a6a52")
			b.color_b = Color("#6a5a44")
		"wall":
			b.size = Vector3(4, 1.2, 0.5)
			b.position.y = 0.6
			b.color_a = Color("#5a5a66")
			b.color_b = Color("#4a4a55")
		"platform":
			b.size = Vector3(4, 1.5, 4)
			b.position.y = 0.75
			b.color_a = Color("#6a5a4a")
			b.color_b = Color("#5a4a3a")
		"ramp":
			# 4.6 m long, rises 1.5 m: walk-up access to a platform (rotate with E to aim it)
			b.size = Vector3(2, 0.3, 4.6)
			b.position.y = 0.72
			b.rotation_degrees.x = 19.5
			b.color_a = Color("#7a6a52")
			b.color_b = Color("#6a5a44")
		"crate":
			b.size = Vector3(1, 1, 1)
			b.position.y = 0.5
			b.color_a = Color("#7a5a3a")
			b.color_b = Color("#6a4a2a")
		_:
			b.size = Vector3(1, 1.5, 1)
			b.position.y = 0.75
	return b
