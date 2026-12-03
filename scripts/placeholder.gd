@tool
class_name Placeholder
## Generated placeholder art so the project runs with zero asset files.
## Replace with real textures/sprites later.

static var _psx_shader: Shader
static var _material_cache: Dictionary = {}


static func character_texture(col: Color) -> ImageTexture:
	var w := 16
	var h := 24
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for x in range(4, 12):
		for y in range(9, 23):
			img.set_pixel(x, y, col)
	for x in range(5, 11):
		for y in range(2, 9):
			img.set_pixel(x, y, col.lightened(0.45))
	img.set_pixel(6, 5, Color.BLACK)
	img.set_pixel(9, 5, Color.BLACK)
	# 1px dark outline around opaque pixels
	var src := img.duplicate() as Image
	var dark := col.darkened(0.6)
	for x in w:
		for y in h:
			if src.get_pixel(x, y).a > 0.0:
				continue
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q: Vector2i = Vector2i(x, y) + d
				if q.x >= 0 and q.y >= 0 and q.x < w and q.y < h and src.get_pixelv(q).a > 0.0:
					img.set_pixel(x, y, dark)
					break
	return ImageTexture.create_from_image(img)


## Generated sheet matching the "placeholder" layout in sprites.json, so the animation
## system (directions, walk cycle, attack, hurt, down) works before real art exists.
static func character_sheet(col: Color, def: Dictionary) -> ImageTexture:
	var fs: Array = def.get("frame_size", [16, 24])
	var fw := int(fs[0])
	var fh := int(fs[1])
	var anims: Dictionary = def.get("animations", {})
	var dirs := int(def.get("directions", 4))
	var rows_per := dirs / 2 + 1 if def.get("mirror", true) else dirs
	var rows := 0
	var cols := 1
	for name in anims:
		var a: Dictionary = anims[name]
		rows = max(rows, int(a["row"]) + (1 if a.get("single_direction", false) else rows_per))
		cols = max(cols, int(a.get("frames", 1)))
	var sheet := Image.create(fw * cols, fh * rows, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0, 0, 0, 0))
	for name in anims:
		var a: Dictionary = anims[name]
		var n_dirs := 1 if a.get("single_direction", false) else rows_per
		for d in n_dirs:
			for f in int(a.get("frames", 1)):
				var img := _pose(col, fw, fh, name, d, f)
				sheet.blit_rect(img, Rect2i(0, 0, fw, fh), Vector2i(f * fw, (int(a["row"]) + d) * fh))
	return ImageTexture.create_from_image(sheet)


## dir: 0 front, 1 right (side), 2 back. Drawn for a 16x24 frame.
static func _pose(col: Color, w: int, h: int, anim: String, dir: int, f: int) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var skin := col.lightened(0.45)
	var dark := col.darkened(0.35)
	if anim == "down":
		_rect(img, 2, 18, 13, 22, col)
		_rect(img, 0, 17, 4, 22, skin)
		return _outline(img, col.darkened(0.6))
	var bob := 1 if (anim == "idle" and f == 1) else 0
	# legs (walk: alternate lifting one leg)
	var lift_l := 1 if anim == "walk" and f == 1 else 0
	var lift_r := 1 if anim == "walk" and f == 3 else 0
	if dir == 1:
		_rect(img, 6, 18, 7, 23 - lift_l, dark)
		_rect(img, 8, 18, 9, 23 - lift_r, dark.darkened(0.2))
	else:
		_rect(img, 5, 18, 6, 23 - lift_l, dark)
		_rect(img, 9, 18, 10, 23 - lift_r, dark)
	# torso + head
	if dir == 1:
		_rect(img, 5, 9 + bob, 10, 17, col)
		_rect(img, 5, 2 + bob, 10, 8 + bob, skin)
	else:
		_rect(img, 4, 9 + bob, 11, 17, col)
		_rect(img, 5, 2 + bob, 10, 8 + bob, skin)
	# face shows direction: front = two eyes, side = one eye + nose, back = hair
	match dir:
		0:
			img.set_pixel(6, 5 + bob, Color.BLACK)
			img.set_pixel(9, 5 + bob, Color.BLACK)
		1:
			img.set_pixel(9, 5 + bob, Color.BLACK)
			img.set_pixel(11, 6 + bob, skin)
		2:
			_rect(img, 5, 2 + bob, 10, 7 + bob, dark)
	# arms (attack: wind up, strike, recover)
	var strike := anim == "attack" and f == 1
	var windup := anim == "attack" and f == 0
	if dir == 1:
		if strike:
			_rect(img, 10, 11, 15, 12, skin)
		elif windup:
			_rect(img, 7, 6 + bob, 8, 10, skin)
		else:
			_rect(img, 7, 10 + bob, 8, 15, skin)
	else:
		_rect(img, 3, 10 + bob, 3, 15, skin)
		if strike:
			_rect(img, 12, 9, 15, 10, skin)
		elif windup:
			_rect(img, 12, 5 + bob, 12, 10, skin)
		else:
			_rect(img, 12, 10 + bob, 12, 15, skin)
	img = _outline(img, col.darkened(0.6))
	if anim == "hurt":   # flash white, then red tint
		for x in w:
			for y in h:
				var c := img.get_pixel(x, y)
				if c.a > 0.0:
					img.set_pixel(x, y, Color.WHITE if f == 0 else c.lerp(Color("#ff3030"), 0.5))
	return img


static func _rect(img: Image, x0: int, y0: int, x1: int, y1: int, c: Color) -> void:
	for x in range(max(x0, 0), min(x1, img.get_width() - 1) + 1):
		for y in range(max(y0, 0), min(y1, img.get_height() - 1) + 1):
			img.set_pixel(x, y, c)


static func _outline(img: Image, dark: Color) -> Image:
	var src := img.duplicate() as Image
	for x in img.get_width():
		for y in img.get_height():
			if src.get_pixel(x, y).a > 0.0:
				continue
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q: Vector2i = Vector2i(x, y) + d
				if q.x >= 0 and q.y >= 0 and q.x < img.get_width() and q.y < img.get_height() and src.get_pixelv(q).a > 0.0:
					img.set_pixel(x, y, dark)
					break
	return img


static func checker_texture(a: Color, b: Color) -> ImageTexture:
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	for x in 16:
		for y in 16:
			var c := a if ((x / 4) + (y / 4)) % 2 == 0 else b
			# a little noise so the affine warp/dither has something to show
			img.set_pixel(x, y, c.lerp(Color.BLACK, randf() * 0.12))
	return ImageTexture.create_from_image(img)


static func psx_material(a: Color, b: Color) -> ShaderMaterial:
	var key := a.to_html() + b.to_html()
	if _material_cache.has(key):
		return _material_cache[key]
	if _psx_shader == null:
		_psx_shader = load("res://shaders/psx.gdshader")
	var m := ShaderMaterial.new()
	m.shader = _psx_shader
	m.set_shader_parameter("albedo_tex", checker_texture(a, b))
	_material_cache[key] = m
	return m


static func psx_textured(tex: Texture2D, tiles: float) -> ShaderMaterial:
	var key := "%s@%s" % [tex.resource_path if tex.resource_path != "" else str(tex.get_instance_id()), tiles]
	if _material_cache.has(key):
		return _material_cache[key]
	if _psx_shader == null:
		_psx_shader = load("res://shaders/psx.gdshader")
	var m := ShaderMaterial.new()
	m.shader = _psx_shader
	m.set_shader_parameter("albedo_tex", tex)
	m.set_shader_parameter("tiles_per_meter", tiles)
	_material_cache[key] = m
	return m


static func flat_material(col: Color, alpha := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(col, alpha)
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


## PS1-style blob shadow: a dark low-poly disc just above the floor.
static func blob_shadow(radius: float, alpha := 0.55) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = 0.01
	cyl.radial_segments = 10
	mi.mesh = cyl
	mi.position.y = 0.025
	mi.material_override = flat_material(Color.BLACK, alpha)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Thin flat ring on the ground (area-of-effect outline).
static func ground_ring(radius: float, col: Color, alpha := 0.5) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = radius - 0.06
	torus.outer_radius = radius
	torus.rings = 24
	torus.ring_segments = 3
	mi.mesh = torus
	mi.scale = Vector3(1, 0.05, 1)
	mi.position.y = 0.04
	mi.material_override = flat_material(col, alpha)
	return mi
