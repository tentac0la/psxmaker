@tool
@icon("res://addons/psx_room_tools/icon_exit.svg")
class_name RoomExit
extends RoomMarker
## Walking the leader into this circle (with the party gathered) loads another room.

@export var to_room := "":
	set(v):
		to_room = v
		refresh_preview()
@export var to_spawn := "start":
	set(v):
		to_spawn = v
		refresh_preview()
## Shown over the exit in game, e.g. "East: overgrown path" (blank = just the glowing circle).
@export var label := "":
	set(v):
		label = v
		refresh_preview()
@export_range(0.5, 3.0, 0.1) var radius := 0.8:
	set(v):
		radius = v
		refresh_preview()


func _validate_property(property: Dictionary) -> void:
	if property["name"] == "to_room":
		GameData.enum_hint(property, GameData.file_ids("res://rooms", "tscn"))


func to_def(_room_id: String) -> Dictionary:
	return {"pos": global_position, "radius": radius, "to_room": to_room, "to_spawn": to_spawn, "label": label}


func _build_preview(root: Node3D) -> void:
	_disc(root, radius, Color("#3fd0ff"), 0.6)
	_text(root, "exit -> %s : %s" % [to_room, to_spawn], 0.6, Color("#9fe8ff"))
