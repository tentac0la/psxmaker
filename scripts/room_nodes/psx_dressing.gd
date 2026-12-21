@tool
@icon("res://addons/psx_room_tools/icon_object.svg")
class_name PSXDressing
extends Node3D
## Small non-solid set dressing for city rooms (see drafts/silk_city/concept/city.gd.txt):
##   banner   the city crest on a hanging cloth, `size.y` tall, facing +z
##   cloth    a strip of drying silk from this node to `to` (local offset), hanging at this node's height
##   tiles    a flat tiled patch (azulejo forecourt), size.x by size.z, just above the floor
##   fruit    a dozen small fruit in `color` scattered round a crown of radius size.x at height size.y
## Walk-through: no collision, not baked into the navmesh.

const CREST := "res://art/textures/silk_city/crest.png"
const AZULEJO := "res://art/textures/silk_city/azulejo.png"

@export_enum("banner", "cloth", "tiles", "fruit") var kind := "banner":
	set(v):
		kind = v
		_rebuild()
@export var size := Vector3(1.0, 1.4, 1.0):
	set(v):
		size = v
		_rebuild()
## cloth: the far end, relative to this node.
@export var to := Vector3(0, 0, 3):
	set(v):
		to = v
		_rebuild()
@export var color := Color(0.75, 0.1, 0.15):
	set(v):
		color = v
		_rebuild()
## tiles: texture (default the azulejo) and tiles per metre.
@export var texture: Texture2D:
	set(v):
		texture = v
		_rebuild()
@export var tiles_per_meter := 0.7:
	set(v):
		tiles_per_meter = v
		_rebuild()


func _ready() -> void:
	_rebuild()


## A crest banner node (used by PSXBuilding too): h metres tall, its centre at the node.
static func banner(h: float) -> Node3D:
	var root := Node3D.new()
	if not ResourceLoader.exists(CREST):
		return root
	var q := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(h * 0.75, h)
	q.mesh = qm
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/psx_prop.gdshader")
	m.set_shader_parameter("albedo_tex", load(CREST))
	q.material_override = m
	root.add_child(q)
	return root


func _rebuild() -> void:
	if not is_inside_tree():
		return
	for c in get_children():
		if c.name.begins_with("_d"):
			remove_child(c)
			c.queue_free()
	var n: Node3D
	match kind:
		"banner":
			n = banner(size.y)
		"cloth":
			n = Node3D.new()
			var len := to.length()
			if len > 0.05:
				var mi := MeshInstance3D.new()
				var bm := BoxMesh.new()
				bm.size = Vector3(len, maxf(0.2, size.y * 0.5), 0.03)
				mi.mesh = bm
				mi.material_override = Placeholder.psx_material(color, color.darkened(0.15))
				n.add_child(mi)
				mi.position = to / 2.0 - Vector3(0, bm.size.y / 2.0, 0)
				mi.rotation.y = -atan2(to.z, to.x)
		"tiles":
			n = Node3D.new()
			var t: Texture2D = texture if texture else (load(AZULEJO) if ResourceLoader.exists(AZULEJO) else null)
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(size.x, 0.04, size.z)
			mi.mesh = bm
			mi.position.y = 0.03
			mi.material_override = Placeholder.psx_textured(t, tiles_per_meter) if t else Placeholder.psx_material(color, color)
			n.add_child(mi)
		"fruit":
			n = Node3D.new()
			var fm := Placeholder.psx_material(color, color.darkened(0.2))
			for k in 12:
				var f := MeshInstance3D.new()
				var fb := BoxMesh.new()
				fb.size = Vector3.ONE * 0.14
				f.mesh = fb
				f.material_override = fm
				var a := k * 2.4
				var r := size.x * (0.75 + 0.25 * sin(k * 1.7))
				f.position = Vector3(cos(a) * r, size.y + (k % 3) * 0.3 - 0.3, sin(a) * r)
				n.add_child(f)
	if n:
		n.name = "_dvisual"
		add_child(n)   # no owner: rebuilt from the exports, never saved
