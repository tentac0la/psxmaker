@tool
@icon("res://addons/psx_room_tools/icon_cutscene.svg")
class_name CutsceneTrigger
extends RoomMarker
## Plays a cutscene when the party leader walks into this circle (while exploring),
## if the cutscene's "when" holds and its once_flag isn't set.

@export var cutscene := "":
	set(v):
		cutscene = v
		refresh_preview()
@export_range(0.5, 8.0, 0.25) var radius := 2.0:
	set(v):
		radius = v
		refresh_preview()


func _validate_property(property: Dictionary) -> void:
	if property["name"] == "cutscene":
		GameData.enum_hint(property, GameData.file_ids("res://data/cutscenes", "json"))


func to_def(_room_id: String) -> Dictionary:
	return {"pos": global_position, "radius": radius, "cutscene": cutscene}


func _build_preview(root: Node3D) -> void:
	_disc(root, radius, Color("#c06aff"), 0.25)
	_text(root, "cutscene: " + cutscene, 0.6, Color("#e0b0ff"))
