@tool
@icon("res://addons/psx_room_tools/icon_exit.svg")
class_name WorldMapNode
extends RoomExit
## A travel point on a world map room (tools/build_world_map_template.gd makes one). Walking the party onto it
## travels to `to_room` / `to_spawn`, in `adventure` when set (same ruleset: the party, flags and inventory carry
## over). Hidden until `unlock_if` holds (checked when the map loads). An adventure's "world_map": "<room id>"
## names its map; exits and events can go there with the room id "@world_map".

## Adventure the destination belongs to (adventures.json id); empty = the current one.
@export var adventure := ""
## Condition that shows this node, e.g. "quest_example_quest == 99". Empty = always open.
@export var unlock_if := ""


func _validate_property(property: Dictionary) -> void:
	super(property)
	if property["name"] == "adventure":
		GameData.enum_hint(property, PackedStringArray([""] + Array(GameData.keys("adventures"))))


func to_def(room_id: String) -> Dictionary:
	var d := super(room_id)
	d["adventure"] = adventure
	d["unlock_if"] = unlock_if
	d["map_node"] = true
	return d


func _build_preview(root: Node3D) -> void:
	_disc(root, radius, Color("#ffd040"), 0.6)
	_text(root, "%s -> %s%s : %s%s" % [label if label != "" else "node", (adventure + "/") if adventure != "" else "", to_room, to_spawn,
		("  [if %s]" % unlock_if) if unlock_if != "" else ""], 0.6, Color("#ffe8a0"))
