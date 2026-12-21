@tool
@icon("res://addons/psx_room_tools/icon_block.svg")
class_name PSXBuilding
extends Node3D
## A building assembled from kit pieces (Kenney fantasy-town / castle models from data/props.json), from a
## spec in data/buildings.json plus per-node overrides. Place it under Geometry: its collision walls (with the
## door gap) are baked into the navmesh. The kit's own colours, orange trim included, are kept; `tint`
## multiplies them like paint.
##
## The building's origin is the centre of its footprint at ground level; `size` is (width x, height y, depth z)
## in metres. The kit's 1 m cells are stretched to fit: cells across = round(size / module).
##
## Cutaway: while the party leader stands inside the footprint, every storey above the ground floor and the roof
## are hidden (the x-ray circle, scripts/xray.gd, still cuts through walls that hide someone from outside).
##
## Spec fields (all optional; the node's exports override them when set):
##   walls     "plaster" | "wood" | "stone"      kit family for the walls
##   floors    storeys (int)
##   roof      "thatch" | "tile" | "flat" | "crown" | "none"
##   tint      "#rrggbb" paint over the kit colours
##   module    target cell size in metres (default 2.0)
##   balcony   true: balcony rails on the door side of storey 2
##   band      "" | texture path: a tile band (dado) round the ground floor outside
##   band_h    band height in metres (default 1.0)
##   light     brightness multiplier on top of tint (white plaster > 1)
##   windows   false: blank upper storeys (city walls, towers)
##   banners   number of crest banners hung on the door side
##   ground    ["wall", "wall-door", ...] kit names for the door-side ground-floor cells (left to right); "door"
##             marks the door cell. Default: plain walls with a door at door_at.

const SPEC_TABLE := "buildings"
const CREST := "res://art/textures/silk_city/crest.png"
const THATCH := "res://art/textures/silk_city/thatch.png"
const ROOF_TILE := Color(0.72, 0.36, 0.22)
const FLAT_ROOF := Color(0.5, 0.4, 0.32)
const CROWN := Color(0.84, 0.7, 0.5)
const WALL_SETS := {
	"plaster": {"wall": "town_wall", "door": "town_wall_door", "win": ["town_wall_window_shutters", "town_wall_window_small"]},
	"wood": {"wall": "town_wall_wood", "door": "town_wall_wood_door", "win": ["town_wall_wood_window_shutters", "town_wall_wood_window_small"]},
	"stone": {"wall": "town_wall", "door": "town_wall_doorway_round", "win": ["town_wall_window_stone", "town_wall_window_stone"]},
}

## data/buildings.json key (defaults); empty = only this node's settings.
@export var spec := "":
	set(v):
		spec = v
		_rebuild()
@export var size := Vector3(8, 6, 6):
	set(v):
		size = v
		_rebuild()
## Which side the door is on: n (-z), s (+z), w (-x), e (+x), or none.
@export_enum("s", "n", "e", "w", "none") var door_side := "s":
	set(v):
		door_side = v
		_rebuild()
## Door centre along its side, metres from the building's centre (x for n/s, z for e/w).
@export var door_at := 0.0:
	set(v):
		door_at = v
		_rebuild()
## Width of the walkable door gap (metres).
@export var door_gap := 2.4:
	set(v):
		door_gap = v
		_rebuild()
## Sides drawn without kit pieces (collision stays), e.g. "se" for an interior's camera-facing cutaway walls.
@export var open_sides := "":
	set(v):
		open_sides = v
		_rebuild()
## Overrides (0 / "" / transparent = use the spec).
@export var floors := 0:
	set(v):
		floors = v
		_rebuild()
@export_enum("default", "thatch", "tile", "flat", "crown", "none") var roof := "default":
	set(v):
		roof = v
		_rebuild()
@export var tint := Color(0, 0, 0, 0):
	set(v):
		tint = v
		_rebuild()

static var _specs: Dictionary = {}
var _upper: Node3D
var _footprint := AABB()
var _check := 0.0


func _ready() -> void:
	_rebuild()


func _validate_property(property: Dictionary) -> void:
	if property["name"] == "spec":
		GameData.enum_hint(property, GameData.keys(SPEC_TABLE))


## The merged spec: buildings.json entry, then this node's overrides.
func settings() -> Dictionary:
	var out := {"walls": "plaster", "floors": 1, "roof": "tile", "tint": "#ffffff", "module": 2.0, "balcony": false,
		"band": "", "band_h": 1.0, "banners": 0, "ground": [], "windows": true, "light": 1.0}
	if _specs.is_empty() or Engine.is_editor_hint():
		_specs = GameData.table(SPEC_TABLE)
	var d = _specs.get(spec, {}) if spec != "" else {}
	if d is Dictionary:
		out.merge(d, true)
	if floors > 0:
		out["floors"] = floors
	if roof != "default" and roof != "":
		out["roof"] = roof
	if tint.a > 0.0:
		out["tint"] = tint.to_html(false)
	return out


func _rebuild() -> void:
	if not is_inside_tree():
		return
	for c in get_children():
		if c.name.begins_with("_b"):
			remove_child(c)
			c.queue_free()
	var s := settings()
	var mod: float = maxf(0.5, float(s["module"]))
	var nf: int = maxi(1, int(s["floors"]))
	var cw: int = maxi(1, roundi(size.x / mod))
	var cd: int = maxi(1, roundi(size.z / mod))
	var col := Color(str(s["tint"])) * float(s["light"])
	col.a = 1.0
	_footprint = AABB(Vector3(-size.x / 2.0, 0, -size.z / 2.0), Vector3(size.x, size.y, size.z))
	# kit space: 1 unit = one cell; the parent's scale stretches cells to the footprint
	var kit := Node3D.new()
	kit.name = "_bkit"
	kit.scale = Vector3(size.x / cw, size.y / nf, size.z / cd)
	kit.position = Vector3(-size.x / 2.0, 0, -size.z / 2.0)
	add_child(kit)
	var ground := Node3D.new()
	ground.name = "GroundFloor"
	kit.add_child(ground)
	_upper = Node3D.new()
	_upper.name = "Upper"
	kit.add_child(_upper)
	var ws: Dictionary = WALL_SETS.get(str(s["walls"]), WALL_SETS["plaster"])
	var wins: Array = ws["win"]
	var door_cell := _door_cell(cw, cd, mod)
	var gnames: Array = s["ground"]
	for f in nf:
		var parent: Node3D = ground if f == 0 else _upper
		for side in ["n", "s", "w", "e"]:
			if side in open_sides:
				continue
			var horiz: bool = side in ["n", "s"]
			var n: int = cw if horiz else cd
			for i in n:
				var piece: String = ws["wall"]
				if f == 0:
					if side == door_side and i == door_cell:
						piece = ws["door"]
					elif side == door_side and i < gnames.size() and str(gnames[i]) != "":
						piece = "town_" + str(gnames[i]).replace("-", "_")
				elif bool(s["windows"]) and (side in ["s", "e"] or (i + f) % 2 == 0):
					piece = str(wins[(i + f) % wins.size()])
				_piece(parent, piece, _cell_pos(side, i, f, cw, cd), _yaw(side), col)
		if f == 1 and bool(s["balcony"]) and door_side in ["n", "s", "e", "w"]:
			var n2: int = cw if door_side in ["n", "s"] else cd
			for i in n2:
				var p := _cell_pos(door_side, i, f, cw, cd) + _out(door_side)
				_piece(_upper, "town_balcony_wall_fence", p, _yaw(door_side), Color.WHITE)
	_roof(str(s["roof"]), cw, cd, nf)
	_band(str(s["band"]), float(s["band_h"]))
	_banners(int(s["banners"]))
	_collision()


func _door_cell(cw: int, cd: int, mod: float) -> int:
	if door_side == "none":
		return -1
	var along: float = (door_at + size.x / 2.0) / (size.x / cw) if door_side in ["n", "s"] else (door_at + size.z / 2.0) / (size.z / cd)
	return clampi(int(floor(along)), 0, (cw if door_side in ["n", "s"] else cd) - 1)


## Cell centre (kit space) for the wall piece on `side`, index i, storey f. Kit walls sit on the +x edge of
## their cell at yaw 0, so the yaw picks the edge (as in drafts/silk_city/concept/city.gd.txt house()).
func _cell_pos(side: String, i: int, f: int, cw: int, cd: int) -> Vector3:
	match side:
		"n": return Vector3(i + 0.5, f, 0.5)
		"s": return Vector3(i + 0.5, f, cd - 0.5)
		"w": return Vector3(0.5, f, i + 0.5)
	return Vector3(cw - 0.5, f, i + 0.5)


static func _yaw(side: String) -> float:
	match side:
		"n": return 90.0
		"s": return -90.0
		"w": return 180.0
	return 0.0


static func _out(side: String) -> Vector3:
	match side:
		"n": return Vector3(0, 0, -1)
		"s": return Vector3(0, 0, 1)
		"w": return Vector3(-1, 0, 0)
	return Vector3(1, 0, 0)


func _piece(parent: Node3D, id: String, pos: Vector3, yaw: float, col: Color) -> Node3D:
	var v := PSXProp.make_visual(id)
	if v == null:
		return null
	v.position = pos
	v.rotation_degrees.y = yaw
	parent.add_child(v)
	if col != Color.WHITE:
		paint_tint(v, col)
	return v


## Multiply every PS1 material under `n` by `col` (keeps the kit's colours, trim included, as paint).
static func paint_tint(n: Node, col: Color) -> void:
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = mi
		if m.mesh == null:
			continue
		for i in m.mesh.get_surface_count():
			var src := m.get_surface_override_material(i)
			if src is ShaderMaterial:
				var c: ShaderMaterial = src.duplicate()
				var t: Color = c.get_shader_parameter("tint") if c.get_shader_parameter("tint") != null else Color.WHITE
				c.set_shader_parameter("tint", t * col)
				m.set_surface_override_material(i, c)


static func paint_material(n: Node, mat: Material) -> void:
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).material_override = mat


func _box(parent: Node3D, center: Vector3, sz: Vector3, mat: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = sz
	m.mesh = b
	m.material_override = mat
	m.position = center
	parent.add_child(m)
	return m


func _roof(kind: String, cw: int, cd: int, nf: int) -> void:
	var top := float(nf)
	match kind:
		"thatch", "tile":
			var mat: Material = Placeholder.psx_textured(load(THATCH), 1.0) if kind == "thatch" and ResourceLoader.exists(THATCH) \
				else Placeholder.psx_material(ROOF_TILE, ROOF_TILE.darkened(0.12))
			for x in cw:
				var r := _piece(_upper, "town_roof_high_gable" if kind == "thatch" else "town_roof_gable", Vector3(x + 0.5, top, cd / 2.0), 0.0, Color.WHITE)
				if r:
					r.scale.z = cd
					paint_material(r, mat)
		"flat", "crown":
			# in metres (outside the stretched kit space, so merlons keep their shape)
			var h := size.y
			_box(_upper_m(), Vector3(0, h + 0.06, 0), Vector3(size.x + 0.15, 0.12, size.z + 0.15), Placeholder.psx_material(FLAT_ROOF, FLAT_ROOF.darkened(0.1)))
			if kind == "crown":
				var mat := Placeholder.psx_material(CROWN, CROWN.darkened(0.1))
				var step := 0.9
				for side in ["n", "s", "w", "e"]:
					var horiz: bool = side in ["n", "s"]
					var length: float = size.x if horiz else size.z
					var n: int = maxi(2, int(length / step))
					for i in n:
						if i % 2:
							continue
						var t := -length / 2.0 + (i + 0.5) * length / n
						var edge := (size.z if horiz else size.x) / 2.0
						var p := Vector3(t, h + 0.4, edge * (1 if side in ["s"] else -1)) if horiz else Vector3(edge * (1 if side == "e" else -1), h + 0.4, t)
						_box(_upper_m(), p, Vector3(0.45, 0.6, 0.3) if horiz else Vector3(0.3, 0.6, 0.45), mat)


## A metre-space twin of Upper (not stretched) for roof boxes and banners; hidden together with Upper.
func _upper_m() -> Node3D:
	var n := get_node_or_null("_bupper_m") as Node3D
	if n == null:
		n = Node3D.new()
		n.name = "_bupper_m"
		add_child(n)
	return n


func _band(path: String, h: float) -> void:
	if path == "" or not ResourceLoader.exists(path):
		return
	var mat := Placeholder.psx_textured(load(path), 1.0)
	var g := Node3D.new()
	g.name = "_bband"
	add_child(g)
	var t := 0.06
	_box(g, Vector3(0, h / 2.0, size.z / 2.0 + t), Vector3(size.x, h, t), mat)
	_box(g, Vector3(0, h / 2.0, -size.z / 2.0 - t), Vector3(size.x, h, t), mat)
	_box(g, Vector3(size.x / 2.0 + t, h / 2.0, 0), Vector3(t, h, size.z), mat)
	_box(g, Vector3(-size.x / 2.0 - t, h / 2.0, 0), Vector3(t, h, size.z), mat)


func _banners(n: int) -> void:
	if n <= 0:
		return
	var side := door_side if door_side != "none" else "s"
	var horiz := side in ["n", "s"]
	var length: float = size.x if horiz else size.z
	var edge: float = (size.z if horiz else size.x) / 2.0 + 0.08
	for i in n:
		var t := -length / 2.0 + (i + 0.5) * length / n
		if n > 1 and door_side != "none" and absf(t - door_at) < 1.2:
			t += 1.6
		var out := _out(side)
		var p := (Vector3(t, 0, 0) if horiz else Vector3(0, 0, t)) + out * edge
		p.y = size.y * (0.62 if n > 1 else 0.7)
		var b := PSXDressing.banner(minf(2.2, size.y * 0.35))
		b.name = "_bbanner%d" % i
		b.position = p
		b.rotation_degrees.y = {"s": 0.0, "n": 180.0, "e": 90.0, "w": -90.0}[side]
		add_child(b)


func _collision() -> void:
	var body := StaticBody3D.new()
	body.name = "_bbody"
	add_child(body)
	var t := 0.4
	var hx := size.x / 2.0
	var hz := size.z / 2.0
	for side in ["n", "s", "w", "e"]:
		var horiz: bool = side in ["n", "s"]
		var a: float = -hx if horiz else -hz
		var b: float = hx if horiz else hz
		var parts: Array = [[a, b]]
		if side == door_side:
			parts = [[a, door_at - door_gap / 2.0], [door_at + door_gap / 2.0, b]]
		for p in parts:
			var p0: float = p[0]
			var p1: float = p[1]
			if p1 - p0 < 0.1:
				continue
			var c := (p0 + p1) / 2.0
			var fixed: float = (-hz + t / 2.0 if side == "n" else hz - t / 2.0) if horiz else (-hx + t / 2.0 if side == "w" else hx - t / 2.0)
			var cs := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(p1 - p0, size.y, t) if horiz else Vector3(t, size.y, p1 - p0)
			cs.shape = box
			cs.position = Vector3(c, size.y / 2.0, fixed) if horiz else Vector3(fixed, size.y / 2.0, c)
			body.add_child(cs)


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or _upper == null:
		return
	_check -= delta
	if _check > 0.0:
		return
	_check = 0.2
	var inside := false
	var m = get_tree().current_scene
	if m and m.has_method("leader"):
		var lead = m.leader()
		if lead is Node3D and is_instance_valid(lead):
			var local: Vector3 = global_transform.affine_inverse() * (lead as Node3D).global_position
			inside = _footprint.grow(0.2).has_point(Vector3(local.x, 0.5, local.z))
	if _upper.visible == inside:
		_upper.visible = not inside
		var um := get_node_or_null("_bupper_m") as Node3D
		if um:
			um.visible = not inside
