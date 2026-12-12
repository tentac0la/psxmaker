@tool
@icon("res://addons/psx_room_tools/icon_cutscene.svg")
class_name EventTrigger
extends RoomMarker
## Runs an event (data/events/<id>.json) when the party leader walks into this circle while exploring,
## if the event's "if" holds (and, with "once", it hasn't run). Walk out and back in to run it again.

@export var event := "":
	set(v):
		event = v
		refresh_preview()
@export_range(0.5, 8.0, 0.25) var radius := 2.0:
	set(v):
		radius = v
		refresh_preview()


func _validate_property(property: Dictionary) -> void:
	if property["name"] == "event":
		GameData.enum_hint(property, GameData.file_ids("res://data/events", "json"))


func to_def(_room_id: String) -> Dictionary:
	return {"pos": global_position, "radius": radius, "event": event}


func _build_preview(root: Node3D) -> void:
	_disc(root, radius, Color("#6ad0ff"), 0.25)
	_text(root, "event: " + event, 0.6, Color("#b0e8ff"))
