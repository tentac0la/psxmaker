@tool
class_name BattleAnim
extends RefCounted
## Battle animations, data/animations.json: an ability's optional "animation" plays one on the target when it
## hits (scripts/combat.gd). Entry fields (all optional but a picture):
##   "sheet": "res://art/fx/x.png"  flipbook, "frames" across (or "frame": [w, h] for a grid read row by row)
##   "sprite": "<data/sprites.json id>"  instead of a sheet: its first row ("frame" size, anims' first row length)
##   "fps": 12, "scale": 1 (0.02 m per pixel), "flash": "#ffffff" (screen flash), "shake": 0.15 (metres),
##   "sfx": "<data/audio.json sfx id>", "sfx_frame": 0 (frame the sound plays on)


## The frame textures of an entry, in order.
static func frames(e: Dictionary, sprites_db: Dictionary) -> Array:
	var path := str(e.get("sheet", ""))
	var fr = e.get("frame")
	var count := int(e.get("frames", 1))
	if path == "" and str(e.get("sprite", "")) != "":
		var s: Dictionary = sprites_db.get(str(e["sprite"]), {})
		path = str(s.get("texture", ""))
		fr = s.get("frame")
		if not e.has("frames"):
			var an: Dictionary = s.get("anims", {})
			count = int(an.values()[0].get("frames", 1)) if not an.is_empty() and an.values()[0] is Dictionary else 1
	if path == "" or not ResourceLoader.exists(path):
		return []
	var t: Texture2D = load(path)
	var w := float(t.get_width()) / maxi(1, count)
	var h := float(t.get_height())
	if fr is Array and fr.size() == 2:
		w = float(fr[0])
		h = float(fr[1])
	var cols := maxi(1, int(t.get_width() / w))
	var out: Array = []
	for i in maxi(1, count):
		var at := AtlasTexture.new()
		at.atlas = t
		at.region = Rect2((i % cols) * w, (i / cols) * h, w, h)
		out.append(at)
	return out


## Plays animation `id` at `at` (world) under `main`; doesn't block the caller.
static func play(main, id: String, at: Vector3) -> void:
	var e: Dictionary = GameState.load_json("res://data/animations.json").get(id, {})
	if e.is_empty() or not is_instance_valid(main):
		return
	var fs := frames(e, GameState.load_json("res://data/sprites.json"))
	var spr := Sprite3D.new()
	spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	spr.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	spr.pixel_size = 0.02 * float(e.get("scale", 1.0))
	spr.no_depth_test = true
	spr.render_priority = 10
	if main.room:
		main.room.add_child(spr)
	else:
		main.add_child(spr)
	spr.global_position = at + Vector3(0, 0.8, 0)
	if str(e.get("flash", "")) != "":
		_flash(main, Color(str(e["flash"])))
	if float(e.get("shake", 0.0)) > 0.0:
		_shake(main, float(e["shake"]))
	var fps := maxf(1.0, float(e.get("fps", 12)))
	var sfx_at := int(e.get("sfx_frame", 0))
	for i in maxi(1, fs.size()):
		if not is_instance_valid(spr):
			return
		if i < fs.size():
			spr.texture = fs[i]
		if i == sfx_at and str(e.get("sfx", "")) != "":
			Audio.sfx(str(e["sfx"]))
		await main.get_tree().create_timer(1.0 / fps).timeout
	if is_instance_valid(spr):
		spr.queue_free()


static func _flash(main, c: Color) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 50
	var r := ColorRect.new()
	r.color = c
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(r)
	main.add_child(layer)
	var tw: Tween = main.create_tween()
	tw.tween_property(r, "color:a", 0.0, 0.25).from(0.6)
	tw.tween_callback(layer.queue_free)


static func _shake(main, amount: float) -> void:
	var cam: Camera3D = main.camera_rig.camera if main.camera_rig else null
	if cam == null:
		return
	var tw: Tween = main.create_tween()
	for i in 6:
		var k := amount * (1.0 - i / 6.0)
		tw.tween_property(cam, "h_offset", randf_range(-k, k), 0.03)
		tw.parallel().tween_property(cam, "v_offset", randf_range(-k, k), 0.03)
	tw.tween_property(cam, "h_offset", 0.0, 0.03)
	tw.parallel().tween_property(cam, "v_offset", 0.0, 0.03)
