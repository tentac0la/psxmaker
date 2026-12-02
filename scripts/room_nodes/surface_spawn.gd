@tool
@icon("res://addons/psx_room_tools/icon_surface.svg")
class_name SurfaceSpawn
extends RoomMarker
## A ground surface (mud, oil, fire...). Types come from data/surfaces.json.

@export var surface_type := "mud":
	set(v):
		surface_type = v
		refresh_preview()
@export_range(0.5, 8.0, 0.25) var radius := 1.5:
	set(v):
		radius = v
		refresh_preview()
## -1 = permanent (or the type's default_rounds).
@export var rounds := -1


func _validate_property(property: Dictionary) -> void:
	if property["name"] == "surface_type":
		GameData.enum_hint(property, GameData.keys("surfaces", "types"))


func to_def(_room_id: String) -> Dictionary:
	return {"type": surface_type, "pos": global_position, "radius": radius, "rounds": rounds}


func _build_preview(root: Node3D) -> void:
	var rules: Dictionary = GameData.table("surfaces").get("types", {}).get(surface_type, {})
	_disc(root, radius, Color(str(rules.get("color", "#888888"))), 0.75)
	_text(root, surface_type, 0.4)
