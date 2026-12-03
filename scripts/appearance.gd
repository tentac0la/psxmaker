class_name Appearance
## Character-creator looks: a small dictionary of choices -> stacked, tinted LPC layers.
##   {"body_type": "a", "hair": "plain", "shirt": "longsleeve", "armor": "none", "legs": "pants", "feet": "boots",
##    "colors": {"skin": "#...", "hair": "#...", "cloth1": "#...", "cloth2": "#...", "armor": "#..."}}
## Rendered by shaders/layered_sprite*.gdshader. Catalogue: data/appearance.json.

const MAX_LAYERS := 7
static var _shader: Shader
static var _canvas_shader: Shader


static func catalogue() -> Dictionary:
	return GameState.appearance_db


static func default_look() -> Dictionary:
	return catalogue().get("default", {}).duplicate(true)


static func option(slot: String, id: String) -> Dictionary:
	for o in catalogue().get("options", {}).get(slot, []):
		if o.get("id", "") == id:
			return o
	return {}


## res:// path of one layer sheet, or "" when the slot is empty ("none").
static func layer_path(slot: String, look: Dictionary) -> String:
	var bt := str(look.get("body_type", "a"))
	if slot == "body" or slot == "head":
		return "res://art/layers/%s/%s.png" % [slot, bt]
	var id := str(look.get(slot, ""))
	var o := option(slot, id)
	if o.is_empty() or not o.has("path"):
		return ""
	var per_body: bool = "{v}" in str(o["path"]) or "{l}" in str(o["path"])
	return "res://art/layers/%s/%s.png" % [slot, (id + "_" + bt) if per_body else id]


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
