class_name MenuBackdrop
extends ColorRect
## Menu backdrop: the PS2 haze (shaders/ps2_bg.gdshader), the game's wordmark tiled in diagonal rows that scroll
## slowly, and (title screen only) a "parade": now and then a hero or creature from sprites.json walks on along the
## bottom, uses an ability or takes a hit, and walks off. Everything is set in data/menu.json "backdrop".

const DIR_LEFT := 1
const DIR_DOWN := 2
const DIR_RIGHT := 3
const SCALE := 1.5

var parade := false
var _cfg: Dictionary = {}
var _font: Font
var _t := 0.0
var _stage: Node2D
var _wait := 2.0
var _busy := false


static func load_config() -> Dictionary:
	if not FileAccess.file_exists("res://data/menu.json"):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/menu.json"))
	return d if d is Dictionary else {}


func _ready() -> void:
	color = Color("#0c0c14")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true   # the rotated wordmark rows reach past the rect; a side bar must not draw over the game
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/ps2_bg.gdshader")
	material = m
	_cfg = load_config().get("backdrop", {})
	var th := ThemeDB.get_project_theme()
	_font = th.default_font if th and th.default_font else ThemeDB.fallback_font
	var words := Control.new()   # drawn without the shader material
	words.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.clip_contents = true
	words.draw.connect(_draw_words.bind(words))
	add_child(words)
	_stage = Node2D.new()
	add_child(_stage)
	set_process(true)


func _process(delta: float) -> void:
	_t += delta
	for c in get_children():
		if c is Control:
			c.queue_redraw()
	if not parade or _busy or "--smoke" in OS.get_cmdline_user_args():
		return
	_wait -= delta
	if _wait <= 0.0:
		_visit()


func _draw_words(on: Control) -> void:
	var text := str(_cfg.get("wordmark", ""))
	if text == "":
		return
	var fs := 22
	var a := float(_cfg.get("alpha", 0.06))
	var w := _font.get_string_size(text + "    ", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var row_h := fs * 2.2
	var s := on.size
	var diag := s.length()
	on.draw_set_transform(s / 2.0, deg_to_rad(float(_cfg.get("angle", -18))), Vector2.ONE)
	var shift := fmod(_t * float(_cfg.get("speed", 14)), w)
	var rows := int(diag / row_h) + 2
	for r in rows:
		var y := -diag / 2.0 + r * row_h
		var off := shift * (1.0 if r % 2 == 0 else -1.0) + (w / 2.0 if r % 2 else 0.0)   # rows drift both ways
		var x := -diag / 2.0 - w + fmod(off, w)
		while x < diag / 2.0:
			on.draw_string(_font, Vector2(x, y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.55, 0.7, 1.0, a))
			x += w
	on.draw_set_transform(Vector2.ZERO)


# --- parade ---------------------------------------------------------------------------------------------------

func _visit() -> void:
	var p: Dictionary = _cfg.get("parade", {})
	var heroes: Array = _valid(p.get("heroes", []))
	var foes: Array = _valid(p.get("creatures", []))
	if heroes.is_empty() and foes.is_empty():
		parade = false
		return
	_busy = true
	var y := size.y - 34.0
	var from_left := randf() < 0.5
	if randf() < float(p.get("pair_chance", 0.4)) and not heroes.is_empty() and not foes.is_empty():
		await _pair(heroes.pick_random(), foes.pick_random(), y, from_left)
	else:
		var pool: Array = heroes + foes
		await _solo(pool.pick_random(), y, from_left)
	var ev: Array = p.get("every", [3, 7])
	_wait = randf_range(float(ev[0]), float(ev[1]))
	_busy = false


func _valid(ids: Array) -> Array:
	var sp := _sprites()
	return ids.filter(func(i): return sp.has(str(i)) and ResourceLoader.exists(str(sp[str(i)].get("texture", ""))))


static var _sp_cache: Dictionary = {}
static func _sprites() -> Dictionary:
	if _sp_cache.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/sprites.json"))
		_sp_cache = d if d is Dictionary else {}
	return _sp_cache


func _actor(id: String, x: float, y: float) -> Sprite2D:
	var def: Dictionary = _sprites()[id]
	var s := Sprite2D.new()
	s.texture = load(str(def["texture"]))
	var fr: Array = def.get("frame", [64, 64])
	s.hframes = maxi(1, int(s.texture.get_width() / int(fr[0])))
	s.vframes = maxi(1, int(s.texture.get_height() / int(fr[1])))
	s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	s.scale = Vector2(SCALE, SCALE)
	s.offset = Vector2(0, -int(fr[1]) / 2.0)
	s.position = Vector2(x, y)
	s.set_meta("def", def)
	_stage.add_child(s)
	return s


## Plays one animation on `s`. Looping animations run for `secs`; one-shots run once.
func _anim(s: Sprite2D, name: String, dir: int, secs := 0.0) -> void:
	var anims: Dictionary = s.get_meta("def").get("anims", {})
	if not anims.has(name):
		name = "idle" if anims.has("idle") else str(anims.keys()[0])
	var a: Dictionary = anims[name]
	var row := int(a.get("row", 0)) + (dir if int(a.get("dirs", 1)) == 4 else 0)
	var n := maxi(1, int(a.get("frames", 1)))
	var first := int(a.get("first", 0))
	var step := 1.0 / maxf(1.0, float(a.get("fps", 8)))
	var total := secs if bool(a.get("loop", false)) else n * step
	var t := 0.0
	var i := 0
	while t < total and is_instance_valid(s):
		s.frame = mini(row * s.hframes + first + (i % maxi(1, n - first if bool(a.get("loop", false)) else n)), s.hframes * s.vframes - 1)
		await get_tree().create_timer(step).timeout
		t += step
		i += 1


func _walk(s: Sprite2D, to_x: float, speed := 70.0) -> void:
	var dir := DIR_RIGHT if to_x > s.position.x else DIR_LEFT
	var secs := absf(to_x - s.position.x) / speed
	create_tween().tween_property(s, "position:x", to_x, secs)
	await _anim(s, "walk", dir, secs)


func _solo(id: String, y: float, from_left: bool) -> void:
	var edge := -40.0 if from_left else size.x + 40.0
	var s := _actor(id, edge, y)
	var stop := size.x * randf_range(0.15, 0.35)
	if not from_left:
		stop = size.x - stop
	await _walk(s, stop)
	var facing := DIR_RIGHT if from_left else DIR_LEFT
	if randf() < 0.5:
		await _use_ability(s, facing, s.position + Vector2(40 if from_left else -40, -30))
	else:
		_burst(s.position + Vector2(0, -40), Color(1, 0.3, 0.2), 10.0)
		await _hit(s, from_left)
	await _walk(s, size.x + 40.0 if from_left else -40.0)
	s.queue_free()


func _pair(hero: String, foe: String, y: float, hero_left: bool) -> void:
	var h := _actor(hero, -40.0 if hero_left else size.x + 40.0, y)
	var f := _actor(foe, size.x + 40.0 if hero_left else -40.0, y)
	var hx := size.x * 0.3 if hero_left else size.x * 0.7
	var fx := size.x * 0.7 if hero_left else size.x * 0.3
	_walk(f, fx)
	await _walk(h, hx)
	var attacker := h if randf() < 0.7 else f
	var target := f if attacker == h else h
	var facing := DIR_RIGHT if attacker.position.x < target.position.x else DIR_LEFT
	await _use_ability(attacker, facing, target.position + Vector2(0, -36))
	await _hit(target, attacker.position.x < target.position.x)
	await get_tree().create_timer(0.3).timeout
	_walk(f, size.x + 40.0 if hero_left else -40.0)
	await _walk(h, -40.0 if hero_left else size.x + 40.0)
	await get_tree().create_timer(0.2).timeout
	h.queue_free()
	f.queue_free()


func _use_ability(s: Sprite2D, facing: int, at: Vector2) -> void:
	var anims: Dictionary = s.get_meta("def").get("anims", {})
	var kinds: Array = ["spellcast", "slash", "shoot"].filter(func(k): return anims.has(k))
	var kind: String = kinds.pick_random() if not kinds.is_empty() else "idle"
	var col: Color = {"spellcast": Color(0.4, 0.7, 1.0), "slash": Color(1.0, 0.85, 0.3), "shoot": Color(0.6, 1.0, 0.5)}.get(kind, Color.WHITE)
	_burst(s.position + Vector2(0, -36), col, 6.0)   # wind-up glow
	await _anim(s, kind, facing)
	_burst(at, col, 18.0)


func _hit(s: Sprite2D, knocked_right: bool) -> void:
	_popup(s.position + Vector2(0, -60), str(randi_range(2, 14)))
	s.modulate = Color(1, 0.35, 0.35)
	create_tween().tween_property(s, "modulate", Color.WHITE, 0.4)
	create_tween().tween_property(s, "position:x", s.position.x + (10.0 if knocked_right else -10.0), 0.15)
	await _anim(s, "hurt", DIR_DOWN)
	s.frame = int(s.get_meta("def").get("anims", {}).get("idle", {}).get("row", 0)) * s.hframes + DIR_DOWN * s.hframes


func _popup(at: Vector2, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 18)
	l.add_theme_color_override("font_color", Color(1, 0.9, 0.3))
	l.position = at - Vector2(10, 0)
	add_child(l)
	var tw := create_tween().set_parallel()
	tw.tween_property(l, "position:y", at.y - 26.0, 0.7).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	tw.tween_property(l, "modulate:a", 0.0, 0.5).set_delay(0.4)
	tw.chain().tween_callback(l.queue_free)


## An expanding ring of sparks.
func _burst(at: Vector2, col: Color, radius: float) -> void:
	var fx := Node2D.new()
	fx.position = at
	_stage.add_child(fx)
	var k := {"r": radius * 0.3, "a": 1.0}
	fx.draw.connect(func() -> void:
		for i in 8:
			var ang: float = TAU * i / 8.0 + float(k.r) * 0.05
			fx.draw_circle(Vector2.from_angle(ang) * k.r, 2.0, Color(col, k.a))
		fx.draw_arc(Vector2.ZERO, k.r, 0, TAU, 24, Color(col, k.a * 0.6), 2.0))
	var tw := create_tween().set_parallel()
	tw.tween_method(func(v: float) -> void:
		k.r = radius * v
		k.a = 1.0 - (v - 0.3) / 0.7
		fx.queue_redraw(), 0.3, 1.0, 0.35)
	tw.chain().tween_callback(fx.queue_free)
