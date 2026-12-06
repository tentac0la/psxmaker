class_name Portraits
## Speaker portraits for dialogue. A dialogue node's "portrait" is one of:
##   "guard"          the guard's neutral portrait
##   "guard:angry"    an expression
##   "#7a2020"        a plain colour block (old style)
##   (missing)        tries the speaker's name ("Bandit Lieutenant" -> "bandit_lieutenant")
## Where pictures come from, first match wins:
##   1. art/portraits/<id>/<expression>.png   (your art; any size, drawn pixel-sharp)
##   2. art/portraits/<id>/neutral.png, then any PNG in that folder
##   3. an automatic close-up of the character's sprite face: "player" (the creator character),
##      or any unit in units.json with a sprite ("fighter", "bandit"), or data/portraits.json "sprite"
##   4. data/portraits.json "color", else grey
## data/portraits.json (optional): {"guard": {"name": "Gate Guard", "color": "#406080", "sprite": "bandit"}}
## Works in the editor too (no autoloads): reads data files directly.

const DIR := "res://art/portraits/"
const FACE := Rect2i(16, 6, 32, 32)   # where the head sits in a 64x64 LPC frame (facing down)
static var _cache: Dictionary = {}


static func clear_cache() -> void:
	_cache.clear()


## {"texture": Texture2D or null, "color": Color, "id": String, "expression": String}
## full = true: a standing figure for the VN stage (drawn art is used as-is; sprites give the whole body).
static func resolve(spec: String, speaker := "", full := false) -> Dictionary:
	if spec.begins_with("#"):
		return {"texture": null, "color": Color(spec), "id": "", "expression": ""}
	if spec == "" and speaker != "":
		spec = "player" if speaker == _player_name() else AssetImporter.slug(speaker)
	var id := spec.split(":")[0]
	var expr: String = spec.split(":")[1] if ":" in spec else "neutral"
	var key := id + ":" + expr + (":full" if full else "")
	if _cache.has(key):
		return _cache[key]
	var info: Dictionary = _table().get(id, {})
	var out := {"texture": null, "color": Color(str(info.get("color", "#444444"))), "id": id, "expression": expr}
	for path in [DIR + id + "/" + expr + ".png", DIR + id + "/neutral.png"]:
		if ResourceLoader.exists(path):
			out["texture"] = load(path)
			break
	if out["texture"] == null:
		var files := expressions(id)
		if not files.is_empty():
			out["texture"] = load(DIR + id + "/" + files[0] + ".png")
	if out["texture"] == null:
		out["texture"] = _sprite_face(id, info, full)
	_cache[key] = out
	return out


## Expressions drawn for an id (file names in art/portraits/<id>/).
static func expressions(id: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(DIR + id)
	if d:
		for f in d.get_files():
			if f.ends_with(".png"):
				out.append(f.get_basename())
	out.sort()
	return out


## Every portrait id you can use: drawn ones, portraits.json, units with sprites, the player.
static func known_ids() -> Array:
	var seen := {"player": true}
	var d := DirAccess.open(DIR)
	if d:
		for sub in d.get_directories():
			seen[sub] = true
	for k in _table():
		if not str(k).begins_with("_"):
			seen[k] = true
	var units := GameData.content("units")
	var sprites := GameData.table("sprites")
	for u in units:
		if sprites.has(str(units[u].get("sprite", u))) if units[u] is Dictionary else false:
			seen[u] = true
	var out := seen.keys()
	out.sort()
	return out


static func _player_name() -> String:
	var ml := Engine.get_main_loop()
	if ml and ml.root.has_node("GameState"):
		return str(ml.root.get_node("GameState").player_def.get("name", "\u0000"))
	return "\u0000"


static func _table() -> Dictionary:
	return GameData.table("portraits")


## A close-up of the character's face from its sprite sheet, scaled up pixel-sharp. null if none.
static func _sprite_face(id: String, info: Dictionary, full := false) -> Texture2D:
	var img: Image = null
	var unit_look: Dictionary = GameData.content("units").get(id, {}).get("appearance", {}) if GameData.content("units").get(id, {}) is Dictionary else {}
	if id == "player":
		img = _player_face(full)
	elif not unit_look.is_empty():   # layered companions (units.json "appearance")
		img = _look_face(unit_look, full)
	else:
		var units := GameData.content("units")
		var sprite_id := str(info.get("sprite", units.get(id, {}).get("sprite", id) if units.get(id, {}) is Dictionary else id))
		var def: Dictionary = GameData.table("sprites").get(sprite_id, {})
		if def.has("texture") and ResourceLoader.exists(str(def["texture"])):
			var sheet: Image = load(str(def["texture"])).get_image()
			img = _face_from(sheet, def, full)
	var model_def = GameData.content("units").get(id, null)
	if img == null and id != "player" and model_def is Dictionary and model_def.has("class") and model_def.has("model"):
		img = _look_face(Appearance.default_look(), full)   # party members drawn as 3D models (Lancer pilots): a face from the default look
	if img == null:
		return null
	if full:
		img = img.get_region(img.get_used_rect())
	var k := 3 if full else 4
	img.resize(img.get_width() * k, img.get_height() * k, Image.INTERPOLATE_NEAREST)
	return ImageTexture.create_from_image(img)


static func _face_from(sheet: Image, def: Dictionary, full := false) -> Image:
	var idle: Dictionary = def.get("anims", {}).get("idle", {})
	var row := int(idle.get("row", 0)) + (2 if int(idle.get("dirs", 4)) == 4 else 0)   # 2 = facing down
	var fs: Array = def.get("frame", [64, 64])
	# Taller frames (e.g. 64x96 golem) stand on the frame's bottom like a 64x64 one; sprites.json "face": [x, y, w, h] overrides.
	var face := FACE
	face.position.y += maxi(0, int(fs[1]) - 64)
	if def.get("face") is Array and (def["face"] as Array).size() == 4:
		var fa: Array = def["face"]
		face = Rect2i(int(fa[0]), int(fa[1]), int(fa[2]), int(fa[3]))
	var r := Rect2i(face.position + Vector2i(0, row * int(fs[1])), face.size)
	if full:
		r = Rect2i(0, row * int(fs[1]), int(fs[0]), int(fs[1]))
	if sheet.is_compressed():
		sheet.decompress()
	sheet.convert(Image.FORMAT_RGBA8)
	return sheet.get_region(r)


## The creator character: stack its tinted layers on the CPU (same order as the GPU shader).
static func _player_face(full := false) -> Image:
	if not Engine.get_main_loop() or not Engine.get_main_loop().root.has_node("GameState"):
		return null
	var gs = Engine.get_main_loop().root.get_node("GameState")
	var pdef: Dictionary = gs.player_def
	var look: Dictionary = pdef.get("appearance", {})
	if not look.is_empty():
		return _look_face(look, full)
	# No layered look (BRP/FitD creators, data systems without a look step, model-only units):
	# use the player's sprite if it has one, else a face generated from the default appearance.
	var sdef: Dictionary = GameData.table("sprites").get(str(pdef.get("sprite", "")), {})
	if sdef.has("texture") and ResourceLoader.exists(str(sdef["texture"])):
		var sheet: Image = load(str(sdef["texture"])).get_image()
		return _face_from(sheet, sdef, full)
	return _look_face(Appearance.default_look(), full)


## Any layered look (creator character or a companion with "appearance"), stacked on the CPU.
static func _look_face(look: Dictionary, full := false) -> Image:
	if look.is_empty():
		return null
	var def := Appearance.frame_def()
	var sz: Vector2i = Vector2i(64, 64) if full else FACE.size
	var out := Image.create_empty(sz.x, sz.y, false, Image.FORMAT_RGBA8)
	for pair in Appearance.layers(look):
		var tex: Texture2D = pair[0]
		var tint: Color = pair[1]
		var part := _face_from(tex.get_image(), def, full)
		for y in part.get_height():
			for x in part.get_width():
				var c := part.get_pixel(x, y) * tint
				if c.a > 0.0:
					out.set_pixel(x, y, out.get_pixel(x, y).blend(c))
	return out
