@tool
@icon("res://addons/psx_room_tools/icon_object.svg")
class_name PSXProp
extends Node3D
## Scenery from data/props.json (imported art), placed from the PSX Room panel's Props tab.
## Each prop has a style, so it looks right when the camera turns:
##   box       furniture: the LPC sprite folded into a low-poly box (top strip -> lid, the rest -> front)
##   billboard round or thin things (barrels, torches): a flat sprite that always faces the camera
##   floor     rugs, puddles, floor clutter: lies flat on the ground
##   model     an imported .glb/.gltf model, with the PS1 shader
## Solid props block movement and line of sight, and are carved out of the navmesh on save
## (keep them under Geometry). Turn box props and models with E like any node.

const PX := 1.6 / 64.0      # same pixel size as characters, so LPC art lines up
const DEPTH_PER_TOP_PX := 1.3   # LPC's 3/4 view squashes depth: a 10 px lid is ~13 px deep
const MIN_DEPTH := 0.2

@export var prop := "":
	set(v):
		prop = v
		_rebuild()
## default = what props.json says.
@export_enum("default", "box", "billboard", "floor") var style := "default":
	set(v):
		style = v
		_rebuild()
## Box style: how many pixel rows at the top of the sprite are the lid. -1 = props.json's value.
## Drag it until the box looks right.
@export_range(-1, 64) var top_px := -1:
	set(v):
		top_px = v
		_rebuild()
## default = what props.json says; solid / walk_through override it for this one.
@export_enum("default", "solid", "walk_through") var collision := "default":
	set(v):
		collision = v
		_rebuild()

static var _cache: Dictionary = {}
static var _shader: Shader


func _ready() -> void:
	_rebuild()


func _validate_property(property: Dictionary) -> void:
	if property["name"] == "prop":
		GameData.enum_hint(property, GameData.keys("props"))


static func info(id: String) -> Dictionary:
	if _cache.is_empty() or Engine.is_editor_hint():   # editor: always fresh after an import
		_cache = GameData.table("props")
	var d = _cache.get(id, _cache.get(id.to_lower(), {}))   # builders wrote Kenney ids with capitals ("nature_rock_tallA"); props.json is lower case
	return d if d is Dictionary else {}


static func style_of(id: String, override := "default") -> String:
	if override != "default" and override != "":
		return override
	var d := info(id)
	return str(d.get("style", "model" if d.has("model") else "billboard"))


## The prop's visual as a node with its origin on the floor. null if the prop is unknown.
static func make_visual(id: String, style_override := "default", top_override := -1) -> Node3D:
	var d := info(id)
	var st := style_of(id, style_override)
	if st == "model":
		return _make_model(d)
	var path := str(d.get("texture", ""))
	if path == "" or not ResourceLoader.exists(path):
		return null
	var tex: Texture2D = load(path)
	match st:
		"box":
			return _make_box(tex, top_override if top_override >= 0 else int(d.get("top_px", 0)))
		"floor":
			return _make_floor(tex)
	return make_sprite(id)


## Size of the visual in meters (for collision): Vector3(width, height, depth).
static func footprint(id: String, style_override := "default", top_override := -1) -> Vector3:
	var d := info(id)
	var sz: Array = d.get("size", [32, 32])
	var w := float(sz[0]) * PX
	var h := float(sz[1]) * PX
	match style_of(id, style_override):
		"box":
			var top := float(top_override if top_override >= 0 else int(d.get("top_px", 0)))
			return Vector3(w, maxf(h - top * PX, 0.1), maxf(top * PX * DEPTH_PER_TOP_PX, MIN_DEPTH))
		"floor":
			return Vector3(w, 0.05, h)
		"model":
			return Vector3.ONE * float(d.get("scale", 1.0))
	return Vector3(maxf(w * 0.9, 0.3), maxf(h, 0.4), maxf(w * 0.6, 0.3))


## An upright, camera-facing sprite of a prop, feet on the ground. null if unknown.
static func make_sprite(id: String) -> Sprite3D:
	var d := info(id)
	var path := str(d.get("texture", ""))
	if path == "" or not ResourceLoader.exists(path):
		return null
	var s := Sprite3D.new()
	s.texture = load(path)
	s.pixel_size = PX
	s.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	s.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	s.shaded = false
	s.position.y = s.texture.get_height() * PX / 2.0
	return s


static func _material(tex: Texture2D) -> ShaderMaterial:
	if _shader == null:
		_shader = load("res://shaders/psx_prop.gdshader")
	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter("albedo_tex", tex)
	return m


static func _quad(st: SurfaceTool, p: Array, uv: Array, n: Vector3, col := Color.WHITE) -> void:
	for i in [0, 1, 2, 0, 2, 3]:
		st.set_color(col)
		st.set_normal(n)
		st.set_uv(uv[i])
		st.add_vertex(p[i])


## Fold a 3/4-view sprite into a box: rows [0, top) are the lid, the rest is the front (and back).
## The sides stretch the sprite's outermost columns, which carry the outline colour.
static func _make_box(tex: Texture2D, top: int) -> Node3D:
	var tw := float(tex.get_width())
	var th := float(tex.get_height())
	top = clampi(top, 0, int(th) - 1)
	var w := tw * PX
	var h := (th - top) * PX
	var dep := maxf(top * PX * DEPTH_PER_TOP_PX, MIN_DEPTH)
	var x0 := -w / 2.0
	var x1 := w / 2.0
	var z0 := -dep / 2.0
	var z1 := dep / 2.0
	var vt := top / th                       # where the front starts
	var vl := vt if top > 0 else 1.0 / th    # lid: the top strip (or the first front row)
	var u1 := 1.0 / tw
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# front and back
	_quad(st, [Vector3(x0, h, z1), Vector3(x1, h, z1), Vector3(x1, 0, z1), Vector3(x0, 0, z1)],
		[Vector2(0, vt), Vector2(1, vt), Vector2(1, 1), Vector2(0, 1)], Vector3.BACK)
	_quad(st, [Vector3(x1, h, z0), Vector3(x0, h, z0), Vector3(x0, 0, z0), Vector3(x1, 0, z0)],
		[Vector2(0, vt), Vector2(1, vt), Vector2(1, 1), Vector2(0, 1)], Vector3.FORWARD, Color(0.8, 0.8, 0.8))
	# lid
	_quad(st, [Vector3(x0, h, z0), Vector3(x1, h, z0), Vector3(x1, h, z1), Vector3(x0, h, z1)],
		[Vector2(0, 0), Vector2(1, 0), Vector2(1, vl), Vector2(0, vl)] if top > 0 else
		[Vector2(0, vt), Vector2(1, vt), Vector2(1, vt + vl), Vector2(0, vt + vl)], Vector3.UP)
	# sides: the outermost pixel columns of the front, stretched across the depth
	_quad(st, [Vector3(x0, h, z0), Vector3(x0, h, z1), Vector3(x0, 0, z1), Vector3(x0, 0, z0)],
		[Vector2(0, vt), Vector2(u1, vt), Vector2(u1, 1), Vector2(0, 1)], Vector3.LEFT, Color(0.85, 0.85, 0.85))
	_quad(st, [Vector3(x1, h, z1), Vector3(x1, h, z0), Vector3(x1, 0, z0), Vector3(x1, 0, z1)],
		[Vector2(1 - u1, vt), Vector2(1, vt), Vector2(1, 1), Vector2(1 - u1, 1)], Vector3.RIGHT, Color(0.85, 0.85, 0.85))
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _material(tex)
	return mi


static func _make_floor(tex: Texture2D) -> Node3D:
	var w := tex.get_width() * PX
	var d := tex.get_height() * PX
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_quad(st, [Vector3(-w / 2, 0.02, -d / 2), Vector3(w / 2, 0.02, -d / 2), Vector3(w / 2, 0.02, d / 2), Vector3(-w / 2, 0.02, d / 2)],
		[Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)], Vector3.UP)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _material(tex)
	return mi


## An imported model (.glb/.gltf scene or .obj mesh) with its textures run through the PS1 shader.
static func _make_model(d: Dictionary) -> Node3D:
	var path := str(d.get("model", ""))
	if path == "" or not ResourceLoader.exists(path):
		return null
	var res: Resource = load(path)
	var root := Node3D.new()
	var inst: Node3D
	if res is Mesh:   # .obj imports as a bare mesh
		inst = MeshInstance3D.new()
		(inst as MeshInstance3D).mesh = res
	elif res is PackedScene:
		inst = (res as PackedScene).instantiate()
	else:
		return null
	root.add_child(inst)
	root.scale = Vector3.ONE * float(d.get("scale", 1.0))
	var meshes := inst.find_children("*", "MeshInstance3D", true, false)
	if inst is MeshInstance3D:
		meshes.append(inst)
	for mi in meshes:
		var m: MeshInstance3D = mi
		if m.mesh == null:
			continue
		for s in m.mesh.get_surface_count():
			var src := m.get_active_material(s)
			var tex: Texture2D = src.albedo_texture if src is BaseMaterial3D else null
			var pm := _material(tex if tex else _white())
			if src is BaseMaterial3D and tex == null:
				var c := (src as BaseMaterial3D).albedo_color
				pm.set_shader_parameter("tint", c.linear_to_srgb() if res is Mesh else c)   # .obj Kd is linear
			m.set_surface_override_material(s, pm)
	return root


static func _white() -> Texture2D:
	var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	return ImageTexture.create_from_image(img)


static func _aabb(root: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = mi
		if m.mesh == null:
			continue
		var b: AABB = root.global_transform.affine_inverse() * m.global_transform * m.mesh.get_aabb() if root.is_inside_tree() \
			else m.mesh.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func is_solid() -> bool:
	if collision != "default":
		return collision == "solid"
	return bool(info(prop).get("solid", true))


func _rebuild() -> void:
	if not is_inside_tree():
		return
	for c in get_children():
		if c.name.begins_with("_prop"):
			remove_child(c)
			c.queue_free()
	var v := make_visual(prop, style, top_px)
	if v == null:
		if Engine.is_editor_hint():
			var l := Label3D.new()
			l.name = "_prop_missing"
			l.text = "pick a prop" if prop == "" else "missing prop: " + prop
			l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			l.pixel_size = 0.006
			l.position.y = 0.5
			add_child(l)
		return
	v.name = "_prop_visual"
	add_child(v)   # no owner: rebuilt from `prop`, never saved into the scene
	if is_solid() and style_of(prop, style) != "floor":
		var size := footprint(prop, style, top_px)
		if style_of(prop, style) == "model":
			size = _aabb(v).size
		var body := StaticBody3D.new()
		body.name = "_prop_body"
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(maxf(size.x, 0.2), maxf(size.y, 0.3), maxf(size.z, 0.2))
		cs.shape = box
		cs.position.y = box.size.y / 2.0
		body.add_child(cs)
		add_child(body)
