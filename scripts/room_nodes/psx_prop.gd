@tool
@icon("res://addons/psx_room_tools/icon_object.svg")
class_name PSXProp
extends Node3D
## Scenery: an imported pixel object (barrel, bed, bookshelf...) standing upright like the
## characters. Pick props from the PSX Room panel's prop palette. Catalogue: data/props.json
## (written by the importer (PSX Room panel → Import)). Solid props block movement and line of sight and are
## carved out of the navmesh when it is baked (keep them under Geometry).

const PX := 1.6 / 64.0   # same pixel size as characters, so LPC art lines up

@export var prop := "":
	set(v):
		prop = v
		_rebuild()
## default = what props.json says; solid / walk_through override it for this one.
@export_enum("default", "solid", "walk_through") var collision := "default":
	set(v):
		collision = v
		_rebuild()


func _ready() -> void:
	_rebuild()


func _validate_property(property: Dictionary) -> void:
	if property["name"] == "prop":
		GameData.enum_hint(property, GameData.keys("props"))


static var _cache: Dictionary = {}


static func info(id: String) -> Dictionary:
	if _cache.is_empty() or Engine.is_editor_hint():   # editor: always fresh after an import
		_cache = GameData.table("props")
	var d = _cache.get(id, {})
	return d if d is Dictionary else {}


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
	var s := make_sprite(prop)
	if s == null:
		if Engine.is_editor_hint():
			var l := Label3D.new()
			l.name = "_prop_missing"
			l.text = "pick a prop" if prop == "" else "missing prop: " + prop
			l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			l.pixel_size = 0.006
			l.position.y = 0.5
			add_child(l)
		return
	s.name = "_prop_sprite"
	add_child(s)   # no owner: rebuilt from `prop`, never saved into the scene
	if is_solid():
		var tex_size: Vector2 = s.texture.get_size() * PX
		var body := StaticBody3D.new()
		body.name = "_prop_body"
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(max(tex_size.x * 0.9, 0.3), max(tex_size.y, 0.4), max(tex_size.x * 0.6, 0.3))
		cs.shape = box
		cs.position.y = box.size.y / 2.0
		body.add_child(cs)
		add_child(body)
