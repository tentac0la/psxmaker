class_name PathPreview
extends MeshInstance3D
## Draws the hovered move path (green = affordable, red = beyond budget) and range rings.

var _im := ImmediateMesh.new()


func _init() -> void:
	mesh = _im
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.no_depth_test = true
	material_override = m


func clear() -> void:
	_im.clear_surfaces()


func draw_plan(plan: Dictionary, extra_rings: Array = []) -> void:
	clear()
	var ok_col := Color("#ff9a3f") if not plan["hazards"].is_empty() else Color("#5fff7a")
	_strip(plan["points"], ok_col)
	_strip(plan["rest"], Color("#ff4f4f"))
	for r in extra_rings:
		_ring(r[0], r[1], r[2])


func draw_rings(rings: Array) -> void:
	clear()
	for r in rings:
		_ring(r[0], r[1], r[2])


func _strip(points: PackedVector3Array, col: Color) -> void:
	if points.size() < 2:
		return
	_im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for p in points:
		_im.surface_set_color(col)
		_im.surface_add_vertex(p + Vector3(0, 0.06, 0))
	_im.surface_end()


func _ring(center: Vector3, radius: float, col: Color) -> void:
	var pts := PackedVector3Array()
	for i in 33:
		var a := TAU * i / 32.0
		pts.append(Vector3(center.x + cos(a) * radius, 0.0, center.z + sin(a) * radius))
	_strip(pts, col)
