extends CanvasLayer
## The big anime moment. play(a, b, def) runs the whole sequence and returns
## {"winner": "a"|"b", "log": [...]}. Pauses the game while it runs.
##
## Sequence: flash + letterbox -> speed lines -> portraits slam in -> "CLASH!" ->
## best-of-N opposed rolls (spinning numbers, tally pips) -> winner's ULT
## (ult-color flash, winner centered + scaled, attack frames cycling, ult name
## sweeping across) -> white-out -> back to the game.
## Restyle: the constants below, or replace pieces of _build().

const PORTRAIT := Vector2(192, 192)
const TITLE_TEXT := "CLASH!"
const BAR_H := 56.0

var _root: Control
var _bg: ColorRect
var _lines: Control
var _bar_top: ColorRect
var _bar_bot: ColorRect
var _flash: ColorRect
var _title: Label
var _ult: Label
var _info: Label
var _side := {}   # "a"/"b" -> {portrait, name, roll, pips}


func _ready() -> void:
	layer = 28
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_build()


func play(a: Unit, b: Unit, def: Dictionary) -> Dictionary:
	visible = true
	get_tree().paused = true
	var W: Vector2 = _root.get_viewport_rect().size
	_reset(W)
	_set_side("a", a, "right")
	_set_side("b", b, "left")
	_info.text = str(def.get("name", ""))

	# 1. impact flash + letterbox + lines
	Audio.sfx("clash")
	_flash.color = Color(1, 1, 1, 1)
	_tween(_flash, "color:a", 0.0, 0.25)
	_tween(_bg, "color:a", 0.88, 0.15)
	_tween(_bar_top, "position:y", 0.0, 0.2)
	_tween(_bar_bot, "position:y", W.y - BAR_H, 0.2)
	_lines.visible = true
	await _wait(0.2)

	# 2. portraits slam in
	_tween(_side["a"]["box"], "position:x", 40.0, 0.3, Tween.TRANS_BACK)
	await _tween(_side["b"]["box"], "position:x", W.x - 40.0 - PORTRAIT.x, 0.3, Tween.TRANS_BACK).finished

	# 3. CLASH!
	_title.visible = true
	_title.scale = Vector2(3, 3)
	_title.modulate.a = 0.0
	_tween(_title, "modulate:a", 1.0, 0.12)
	await _tween(_title, "scale", Vector2.ONE, 0.18, Tween.TRANS_BACK).finished
	_shake(10.0, 0.25)
	await _wait(0.55)
	_tween(_title, "modulate:a", 0.0, 0.2)

	# 4. exchanges
	var need := int(ceil(int(def.get("exchanges", 3)) / 2.0 + 0.01))
	var score := {"a": 0, "b": 0}
	var lines: Array = []
	var roll_a := str(def.get("a_roll", def.get("roll", "str")))
	var roll_b := str(def.get("b_roll", def.get("roll", "str")))
	var n := 0
	while score["a"] < need and score["b"] < need:
		n += 1
		_info.text = "%s  -  EXCHANGE %d" % [def.get("name", ""), n]
		var ra := Rules.check(a, roll_a, 0)
		var rb := Rules.check(b, roll_b, 0)
		for i in 10:
			Audio.sfx("dice")
			_side["a"]["roll"].text = str(randi_range(1, 20))
			_side["b"]["roll"].text = str(randi_range(1, 20))
			await _wait(0.045)
		_side["a"]["roll"].text = "%d%+d = %d" % [ra["roll"], ra["bonus"], ra["total"]]
		_side["b"]["roll"].text = "%d%+d = %d" % [rb["roll"], rb["bonus"], rb["total"]]
		var line := "%s %d vs %s %d" % [a.display_name, ra["total"], b.display_name, rb["total"]]
		if int(ra["total"]) == int(rb["total"]):
			lines.append(line + " (tie)")
			_info.text = "DEADLOCK!"
			_shake(6.0, 0.2)
			await _wait(0.6)
			continue
		var w := "a" if int(ra["total"]) > int(rb["total"]) else "b"
		var l := "b" if w == "a" else "a"
		score[w] += 1
		lines.append(line + " -> " + (a.display_name if w == "a" else b.display_name))
		_side[w]["pips"].text = "◆".repeat(score[w]) + "◇".repeat(need - score[w])
		_side[w]["portrait"].modulate = Color(2, 2, 2)
		_tween(_side[w]["portrait"], "modulate", Color.WHITE, 0.3)
		_shake_node(_side[l]["box"], 12.0, 0.25)
		await _wait(0.75)

	var winner := "a" if score["a"] >= need else "b"
	var loser := "b" if winner == "a" else "a"
	var wu: Unit = a if winner == "a" else b
	var ult: Dictionary = def.get(winner + "_ult", {})
	var col := Color(str(ult.get("color", "#ffffff")))

	# 5. ULT
	Audio.sfx("ult")
	_info.text = ""
	_tween(_side[loser]["box"], "modulate", Color(0.15, 0.15, 0.15, 0.0), 0.3)
	_side[winner]["roll"].text = ""
	_side[winner]["pips"].text = ""
	_lines.line_color = Color(col, 0.7)
	_flash.color = Color(col, 0.9)
	_tween(_flash, "color:a", 0.0, 0.4)
	var box: Control = _side[winner]["box"]
	_tween(box, "position", Vector2(W.x / 2.0 - PORTRAIT.x * 0.7, W.y / 2.0 - PORTRAIT.y * 0.75), 0.35, Tween.TRANS_EXPO)
	_tween(box, "scale", Vector2(1.4, 1.4), 0.35, Tween.TRANS_EXPO)
	_ult.text = str(ult.get("name", "ULTIMATE"))
	_ult.add_theme_color_override("font_outline_color", col)
	_ult.visible = true
	_side[winner]["name"].text = ""
	_ult.reset_size()
	var center_x := (W.x - _ult.size.x) / 2.0
	_ult.position = Vector2(W.x, W.y - BAR_H - 90)
	# slam in to center, then drift slowly: readable but still moving
	var sweep := create_tween()
	sweep.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	sweep.tween_property(_ult, "position:x", center_x, 0.22).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	sweep.tween_property(_ult, "position:x", center_x - 40.0, 1.1)
	# cycle the winner's attack frames
	var anim := str(ult.get("anim", "slash"))
	var dir := "right" if winner == "a" else "left"
	var frames := _frames(wu, anim, dir)
	for i in 18:
		if not frames.is_empty():
			_side[winner]["portrait"].texture = frames[i % frames.size()]
		if i == 12:
			_shake(16.0, 0.35)
		await _wait(0.07)
	_flash.color = Color(1, 1, 1, 1)
	await _wait(0.12)
	_ult.visible = false
	_side["a"]["box"].visible = false
	_side["b"]["box"].visible = false
	_info.text = "%s WINS THE CLASH" % wu.display_name.to_upper()
	_tween(_flash, "color:a", 0.0, 0.5)
	await _wait(0.9)

	# 6. out
	_tween(_bar_top, "position:y", -BAR_H, 0.2)
	_tween(_bar_bot, "position:y", W.y, 0.2)
	await _tween(_bg, "color:a", 0.0, 0.25).finished
	visible = false
	get_tree().paused = false
	return {"winner": winner, "log": lines}


# --- helpers ---------------------------------------------------------------------------

func _wait(t: float) -> void:
	await get_tree().create_timer(t, true, false, true).timeout


func _tween(obj: Object, prop: String, to, t: float, trans := Tween.TRANS_SINE, ease := Tween.EASE_OUT) -> Tween:
	var tw := create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(obj, prop, to, t).set_trans(trans).set_ease(ease)
	return tw


func _shake(amount: float, t: float) -> void:
	_shake_node(_root, amount, t)


func _shake_node(node: Control, amount: float, t: float) -> void:
	var base := node.position
	var tw := create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	for i in int(t / 0.04):
		tw.tween_property(node, "position", base + Vector2(randf_range(-amount, amount), randf_range(-amount, amount)), 0.04)
	tw.tween_property(node, "position", base, 0.04)


## Portrait frames from the unit's sprite sheet (or its placeholder sprite).
func _frames(u: Unit, anim: String, dir: String) -> Array:
	var out: Array = []
	var a: SpriteAnimator = u._anim
	if a == null:
		return [u._sprite.texture]
	var ad: Dictionary = a.def["anims"].get(anim, a.def["anims"].get("idle", {}))
	var fs := Vector2(a.def["frame"][0], a.def["frame"][1])
	var row := int(ad["row"]) + (int(SpriteAnimator.DIR_ROWS[dir]) if int(ad.get("dirs", 1)) == 4 else 0)
	for f in range(int(ad.get("first", 0)), int(ad["frames"])):
		var at := AtlasTexture.new()
		at.atlas = a.texture
		at.region = Rect2(f * fs.x, row * fs.y, fs.x, fs.y)
		out.append(at)
	return out


func _set_side(k: String, u: Unit, dir: String) -> void:
	var fr := _frames(u, "idle", dir)
	_side[k]["portrait"].texture = fr[0] if not fr.is_empty() else null
	_side[k]["portrait"].modulate = Color.WHITE
	_side[k]["name"].text = u.display_name.to_upper()
	_side[k]["roll"].text = ""
	_side[k]["pips"].text = ""
	_side[k]["box"].modulate = Color.WHITE
	_side[k]["box"].scale = Vector2.ONE
	_side[k]["box"].visible = true


func _reset(W: Vector2) -> void:
	_root.position = Vector2.ZERO
	_bg.color = Color(0.02, 0.02, 0.05, 0.0)
	_bar_top.position = Vector2(0, -BAR_H)
	_bar_bot.position = Vector2(0, W.y)
	_bar_top.size = Vector2(W.x, BAR_H)
	_bar_bot.size = Vector2(W.x, BAR_H)
	_lines.line_color = Color(1, 1, 1, 0.5)
	_lines.visible = false
	_title.visible = false
	_title.pivot_offset = _title.size / 2.0
	_ult.visible = false
	_side["a"]["box"].position = Vector2(-PORTRAIT.x - 40, W.y / 2.0 - PORTRAIT.y / 2.0 - 20)
	_side["b"]["box"].position = Vector2(W.x + 40, W.y / 2.0 - PORTRAIT.y / 2.0 - 20)


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	_bg = ColorRect.new()
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg.offset_left = -40
	_bg.offset_right = 40
	_bg.offset_top = -40
	_bg.offset_bottom = 40
	_root.add_child(_bg)
	_lines = load("res://scripts/modules/clash/speed_lines.gd").new()
	_lines.set_anchors_preset(Control.PRESET_FULL_RECT)
	_lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_lines)
	for k in ["a", "b"]:
		var box := VBoxContainer.new()
		box.alignment = BoxContainer.ALIGNMENT_CENTER
		box.custom_minimum_size = PORTRAIT
		var p := TextureRect.new()
		p.custom_minimum_size = PORTRAIT
		p.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		p.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		p.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		box.add_child(p)
		var name_l := _label(18, Color.WHITE)
		box.add_child(name_l)
		var roll_l := _label(22, Color("#ffd23f"))
		box.add_child(roll_l)
		var pips := _label(18, Color("#ffd23f"))
		box.add_child(pips)
		_root.add_child(box)
		_side[k] = {"box": box, "portrait": p, "name": name_l, "roll": roll_l, "pips": pips}
	_title = _label(64, Color("#ffeb3b"))
	_title.text = TITLE_TEXT
	_title.set_anchors_preset(Control.PRESET_CENTER)
	_title.position = Vector2(320 - 120, 200)
	_title.size = Vector2(240, 80)
	_root.add_child(_title)
	_ult = _label(52, Color.WHITE)
	_ult.add_theme_constant_override("outline_size", 14)
	_root.add_child(_ult)
	_bar_top = ColorRect.new()
	_bar_top.color = Color.BLACK
	_root.add_child(_bar_top)
	_bar_bot = ColorRect.new()
	_bar_bot.color = Color.BLACK
	_root.add_child(_bar_bot)
	_info = _label(14, Color(1, 1, 1, 0.85))
	_info.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_info.position.y = 18
	_root.add_child(_info)
	_flash = ColorRect.new()
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.color = Color(1, 1, 1, 0)
	_root.add_child(_flash)


func _label(size: int, col: Color) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_constant_override("outline_size", 6)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	return l
