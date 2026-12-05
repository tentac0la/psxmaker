class_name Appearance
## Character-creator looks: a small dictionary of choices -> stacked, tinted LPC layers.
##   {"body_type": "a", "hair": "plain", "shirt": "longsleeve", "armor": "none", "legs": "pants", "feet": "boots",
##    "colors": {"skin": "#...", "hair": "#...", "cloth1": "#...", "cloth2": "#...", "armor": "#..."}}
## Rendered by shaders/layered_sprite*.gdshader. Catalogue: data/appearance.json.

const MAX_LAYERS := 12
static var _shader: Shader
static var _canvas_shader: Shader


static var _editor_cat: Dictionary = {}


static func catalogue() -> Dictionary:
	if Engine.is_editor_hint():   # editor previews (Story > Dialogue portraits): the autoloads don't run there
		if _editor_cat.is_empty():
			_editor_cat = GameData.table("appearance")
		return _editor_cat
	return GameState.appearance_db


static func default_look() -> Dictionary:
	return catalogue().get("default", {}).duplicate(true)


static func option(slot: String, id: String) -> Dictionary:
	for o in catalogue().get("options", {}).get(slot, []):
		if o.get("id", "") == id:
			return o
	return {}


## res:// path of one layer sheet, or "" when the slot is empty ("none").
## Slots in "split" (tail_bg) draw the back half of another slot's option (tail).
static func layer_path(slot: String, look: Dictionary) -> String:
	var bt := str(look.get("body_type", "a"))
	var src := slot
	var side := ""
	var split: Dictionary = catalogue().get("split", {})
	if split.has(slot):
		src = str(split[slot])
		side = "bg"
	if slot == "body" or (slot == "head" and option("head", str(look.get("head", ""))).is_empty()):
		return "res://art/layers/%s/%s.png" % [slot, bt]
	var id := str(look.get(src, ""))
	var o := option(src, id)
	if o.is_empty() or not o.has("path"):
		return ""
	var path := str(o["path"])
	if "{side}" in path:
		side = "bg" if side == "bg" else "fg"
	elif side == "bg":
		return ""
	var per_body: bool = "{v}" in path or "{l}" in path or "{s}" in path
	var file := id + ("_" + bt if per_body else "") + ("_" + side if side != "" else "")
	return "res://art/layers/%s/%s.png" % [src, file]


static func species(id: String) -> Dictionary:
	var s = catalogue().get("species", {}).get(id, {})
	return s if s is Dictionary else {}


## Pick a species: its options and first skin swatch go into the look.
static func apply_species(look: Dictionary, id: String) -> void:
	var sp := species(id)
	if sp.is_empty():
		return
	look["species"] = id
	for k in sp.get("set", {}):
		look[k] = sp["set"][k]
	look["scale"] = float(sp.get("scale", 1.0))
	var skins: Array = sp.get("skin", [])
	if not skins.is_empty():
		look["colors"]["skin"] = str(skins[0])


## [[Texture2D, Color], ...] bottom to top.
static func layers(look: Dictionary) -> Array:
	var cat := catalogue()
	var out: Array = []
	var colors: Dictionary = look.get("colors", {})
	for slot in cat.get("order", []):
		var path := layer_path(slot, look)
		if path == "" or not ResourceLoader.exists(path):
			continue
		var group := str(cat.get("tint_of", {}).get(slot, ""))
		out.append([load(path), Color(str(colors.get(group, "#ffffff")))])
	return out


static func _apply(m: ShaderMaterial, look: Dictionary) -> void:
	var ls := layers(look)
	for i in MAX_LAYERS:
		if i < ls.size():
			m.set_shader_parameter("layer%d" % i, ls[i][0])
			m.set_shader_parameter("tint%d" % i, ls[i][1])
		else:
			m.set_shader_parameter("layer%d" % i, null)
			m.set_shader_parameter("tint%d" % i, Color(1, 1, 1, 0))


static func spatial_material(look: Dictionary) -> ShaderMaterial:
	if _shader == null:
		_shader = load("res://shaders/layered_sprite.gdshader")
	var m := ShaderMaterial.new()
	m.shader = _shader
	_apply(m, look)
	return m


static func canvas_material(look: Dictionary, existing: ShaderMaterial = null) -> ShaderMaterial:
	if _canvas_shader == null:
		_canvas_shader = load("res://shaders/layered_sprite_canvas.gdshader")
	var m := existing if existing else ShaderMaterial.new()
	m.shader = _canvas_shader
	_apply(m, look)
	return m


## Frame map for layer sheets (same layout as the composed atlases).
static func frame_def() -> Dictionary:
	var lay: Dictionary = catalogue().get("layout", {})
	return {"texture": "res://art/layers/body/a.png", "frame": lay.get("frame", [64, 64]), "anims": lay.get("anims", {})}
