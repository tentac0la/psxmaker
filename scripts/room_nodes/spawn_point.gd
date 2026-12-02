@tool
@icon("res://addons/psx_room_tools/icon_spawn.svg")
class_name SpawnPoint
extends RoomMarker
## Where the party appears. Every room needs one named "start"; exits from other
## rooms arrive at the spawn whose name matches their to_spawn.

@export var spawn_name := "start":
	set(v):
		spawn_name = v
		refresh_preview()


func _build_preview(root: Node3D) -> void:
	_disc(root, 0.5, Color("#5fff7a"), 0.6)
	_text(root, "spawn: " + spawn_name, 0.6, Color("#9fffb0"))
