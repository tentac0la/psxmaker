extends "res://tools/room_builder_helpers.gd"
## Builds the world map TEMPLATE room (rooms/world_map_template.tscn), then quits:
##     godot --headless --path . res://tools/build_world_map_template.tscn [-- <room id>]
## Pass a room id to build a fresh copy under another name (e.g. "-- my_world"), then edit that copy in the
## PSX Room dock: set MapPlane's texture to your map image, move/add Map nodes (Build › Map node) and point them
## at rooms. An adventure uses it with "world_map": "<room id>" (Story › Adventures, or adventures.json).
## Placeholder art only: a flat coloured plane; node labels are [PLACEHOLDER].

const MAP_W := 24.0
const MAP_D := 16.0


func _ready() -> void:
	var args := Array(OS.get_cmdline_user_args()).filter(func(a): return not str(a).begins_with("-"))
	var id: String = str(args[0]) if not args.is_empty() else "world_map_template"
	build(id)
	await _save(id)
	get_tree().quit()


## Flat map plane (texture slot = MapPlane.texture), low rim so the party stays on it, a start spawn and
## two example nodes that travel between each other. Add nodes to real rooms when you use it.
func build(id: String) -> void:
	_begin(id)
	_mood("explore", Color("#8090a0"), 0.6, 0.6, Color("#ffffff"), Color("#202830"))
	_block("MapPlane", Vector3(0, -0.25, 0), Vector3(MAP_W, 0.5, MAP_D), "floor")
	var plane := geo.get_node("MapPlane") as PSXBlock
	plane.color_a = Color("#5a7a50")
	plane.color_b = Color("#5a7a50")
	_block("RimN", Vector3(0, 0.25, -MAP_D / 2 - 0.2), Vector3(MAP_W, 0.5, 0.4), "wall")
	_block("RimS", Vector3(0, 0.25, MAP_D / 2 + 0.2), Vector3(MAP_W, 0.5, 0.4), "wall")
	_block("RimW", Vector3(-MAP_W / 2 - 0.2, 0.25, 0), Vector3(0.4, 0.5, MAP_D), "wall")
	_block("RimE", Vector3(MAP_W / 2 + 0.2, 0.25, 0), Vector3(0.4, 0.5, MAP_D), "wall")
	_spawn("Start", "start", Vector3(0, 0, 0))
	_spawn("AtA", "at_a", Vector3(-6, 0, 2.5))
	_spawn("AtB", "at_b", Vector3(6, 0, -2.5))
	_node("NodeA", "[PLACEHOLDER] Place A", id, "at_b", Vector3(-6, 0, 0), "")
	_node("NodeB", "[PLACEHOLDER] Place B", id, "at_a", Vector3(6, 0, 0), "")


func _node(n: String, label: String, to_room: String, to_spawn: String, pos: Vector3, unlock_if: String) -> WorldMapNode:
	var w := WorldMapNode.new()
	w.label = label
	w.to_room = to_room
	w.to_spawn = to_spawn
	w.unlock_if = unlock_if
	w.radius = 1.0
	return _marker(n, w, pos)
