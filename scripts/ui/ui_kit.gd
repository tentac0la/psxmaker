class_name UIKit
## Small helpers so every screen looks the same. Replace with a Theme resource later.

static func panel(parent: Node, size: Vector2, border := Color("#5a5a72")) -> VBoxContainer:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	parent.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	parent.add_child(center)
	var p := PanelContainer.new()
	p.custom_minimum_size = size
	var st := StyleBoxFlat.new()
	st.bg_color = Color("#14141c")
	st.border_color = border
	st.set_border_width_all(2)
	st.set_content_margin_all(12)
	p.add_theme_stylebox_override("panel", st)
	center.add_child(p)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	p.add_child(col)
	return col


static func title(parent: Control, text: String, size := 18) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Color("#e8d27a"))
	parent.add_child(l)
	return l


static func label(parent: Control, text: String, size := 12) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	return l


static func button(parent: Control, text: String, cb: Callable, width := 0.0) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", 12)
	if width > 0:
		b.custom_minimum_size.x = width
	b.pressed.connect(func(): Audio.sfx("blip"); cb.call())
	parent.add_child(b)
	return b


static func slot_label(slot: String, meta: Dictionary) -> String:
	var name := "Slot %s" % slot if slot.is_valid_int() else slot.capitalize()
	if meta.is_empty():
		return "%s  -  empty" % name
	var pt := int(meta.get("playtime", 0))
	return "%s  -  %s  Lv %d  %s  (%dh %02dm)" % [name, meta.get("room", ""), int(meta.get("level", 0)),
		str(meta.get("time", "")), pt / 3600, (pt / 60) % 60]
