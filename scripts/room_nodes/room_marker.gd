@tool
class_name RoomMarker
extends Marker3D
## Base for everything you place in a room scene that isn't geometry.
## In the editor it draws a preview (not saved into the scene). At runtime Room
## reads it with to_def() and spawns the real thing.

var _preview: Node3D


func _ready() -> void:
	if Engine.is_editor_hint():
		refresh_preview()


func refresh_preview() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	if _preview:
		_preview.free()
	_preview = Node3D.new()
	add_child(_preview, false, Node.INTERNAL_MODE_FRONT)   # internal: never saved, not in scene tree dock
	_build_preview(_preview)


## Override.
func _build_preview(_root: Node3D) -> void:
	pass


func _disc(root: Node3D, radius: float, col: Color, alpha := 0.5) -> void:
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = 0.02
	cyl.radial_segments = 16
	mi.mesh = cyl
	mi.position.y = 0.03
	mi.material_override = Placeholder.flat_material(col, alpha)
	root.add_child(mi)


func _text(root: Node3D, text: String, height := 1.6, col := Color.WHITE) -> void:
	var l := Label3D.new()
	l.text = text
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.font_size = 32
	l.pixel_size = 0.008
	l.outline_size = 6
	l.modulate = col
	l.position.y = height
	root.add_child(l)


func _uid(room_id: String) -> String:
	return "%s_%s" % [room_id, name]
