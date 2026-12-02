@tool
@icon("res://addons/psx_room_tools/icon_object.svg")
class_name InteractableSpawn
extends RoomMarker
## An environment object (chandelier, barrel...). Kinds come from data/interactables.json.
## The ring shows its area of effect.

@export var kind := "chandelier":
	set(v):
		kind = v
		refresh_preview()
## Containers only: "healing_potion:2, gold:30".
@export var contents := ""


static func parse_contents(text: String) -> Dictionary:
	var out := {}
	for part in text.split(",", false):
		var bits := part.strip_edges().split(":")
		if bits[0].strip_edges() != "":
			out[bits[0].strip_edges()] = int(bits[1]) if bits.size() > 1 else 1
	return out


func _validate_property(property: Dictionary) -> void:
	if property["name"] == "kind":
		GameData.enum_hint(property, GameData.keys("interactables"))


func to_def(room_id: String) -> Dictionary:
	return {"uid": _uid(room_id), "kind": kind, "pos": global_position, "yaw": global_rotation.y, "contents": parse_contents(contents)}


func _build_preview(root: Node3D) -> void:
	var data: Dictionary = GameData.table("interactables").get(kind, {})
	var h := float(data.get("height", 0.5))
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.8, 0.3, 0.8)
	mi.mesh = box
	mi.position.y = h
	mi.material_override = Placeholder.flat_material(Color("#d8b44a"))
	root.add_child(mi)
	if data.get("type", "trap") == "container":
		_text(root, "%s: %s" % [data.get("name", kind), contents if contents != "" else "(empty)"], h + 0.5, Color("#ffd27a"))
	else:
		_disc(root, float(data.get("area_radius", 2.0)), Color("#ff6a3f"), 0.15)
		_text(root, str(data.get("name", kind)), h + 0.5, Color("#ffd27a"))
