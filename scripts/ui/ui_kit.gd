class_name UIKit
## Small helpers so every screen looks the same (with ui/n64_theme.tres).

## Palette: one set of colours for every menu.
const NAVY := Color(0.02, 0.04, 0.14)       # panel body
const EDGE := Color("#73a6ff")              # panel border (menus, dialogue)
const GOLD := Color("#e8d27a")              # titles, section heads; panel border for rewards (level-up, loot)
const HELP := Color("#b8c4e0")              # secondary text: hints, notes


## The one panel style: translucent N64 navy with a rounded light-blue (or `border`) edge.
static func panel_style(border := EDGE, alpha := 0.88, margin := 10) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = Color(NAVY, alpha)
	st.border_color = border
	st.set_border_width_all(3)
	st.set_corner_radius_all(10)
	st.set_content_margin_all(margin)
	return st

## Menu backdrop (PS2 haze + scrolling diagonal wordmark, scripts/ui/menu_backdrop.gd) inside a full-screen ColorRect.
## `parade`: characters walk on now and then (title screen).
static func backdrop(r: ColorRect, parade := false) -> MenuBackdrop:
	var b := MenuBackdrop.new()
	b.parade = parade
	r.add_child(b)
	return b


static func panel(parent: Node, size: Vector2, border := Color("#73a6ff")) -> VBoxContainer:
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
	st.bg_color = Color(0.02, 0.04, 0.14, 0.95)   # N64 menu blue; near-opaque so a modal never shows the screen under it (see ui/n64_theme.tres)
	st.border_color = border
	st.set_border_width_all(3)
	st.set_corner_radius_all(10)
	st.set_content_margin_all(12)
	p.add_theme_stylebox_override("panel", st)
	center.add_child(p)
	# the content scrolls inside a box that is at least `size`, grows with its content, and never outgrows the
	# screen (640x480 base): a tall dialog used to run off the bottom with its buttons out of reach
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	p.add_child(scroll)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(col)
	var fit := func() -> void:
		if not scroll.is_inside_tree():
			return
		var room: Vector2 = scroll.get_viewport_rect().size - Vector2(48, 48)
		var want: Vector2 = col.get_combined_minimum_size().max(size)
		scroll.custom_minimum_size = Vector2(minf(want.x, room.x), minf(want.y, room.y))
	col.minimum_size_changed.connect(fit)
	scroll.ready.connect(fit)
	scroll.custom_minimum_size = size
	return col


## A small "?" button: opens a scrollable panel over `host` with `text` (a ruleset's plain-language guide).
static func help_button(parent: Control, host: Control, title_text: String, text: String) -> Button:
	var b := button(parent, "?", func() -> void:
		var layer := CanvasLayer.new()
		layer.layer = 40
		host.add_child(layer)
		var root := Control.new()
		root.set_anchors_preset(Control.PRESET_FULL_RECT)
		layer.add_child(root)
		var col := panel(root, Vector2(520, 380))
		title(col, title_text, 16)
		var body := label(col, text if text != "" else "No guide written for this system yet.", 12)
		body.custom_minimum_size.x = 480
		button(col, "Close", layer.queue_free, 100), 28)
	b.tooltip_text = "How this system works"
	return b


## Keeps a hand-built popup (anchored or positioned Control) inside the visible 640x480 frame: caps its size to
## the viewport minus a margin and moves it back on screen. Call after its content is built (and on resize).
static func clamp_to_view(c: Control, margin := 8.0) -> void:
	if not c.is_inside_tree():
		return
	var vp: Vector2 = c.get_viewport_rect().size
	var sz: Vector2 = c.size.min(vp - Vector2(margin, margin) * 2.0)
	if sz != c.size:
		c.size = sz
	var gp: Vector2 = c.global_position
	gp.x = clampf(gp.x, margin, maxf(margin, vp.x - c.size.x - margin))
	gp.y = clampf(gp.y, margin, maxf(margin, vp.y - c.size.y - margin))
	c.global_position = gp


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
	# wrap in columns; in a row (HBox) a wrapping label has no minimum width and gets squeezed to one letter per line
	l.autowrap_mode = TextServer.AUTOWRAP_OFF if parent is HBoxContainer else TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	return l


static func button(parent: Control, text: String, cb: Callable, width := 0.0) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", 12)
	if width > 0:
		b.custom_minimum_size.x = width
	b.pressed.connect(func(): Audio.slot("menu"); cb.call())
	b.focus_entered.connect(func(): Audio.sfx("ui_move"))   # keyboard / pad moves between buttons
	parent.add_child(b)
	return b


static func slot_label(slot: String, meta: Dictionary) -> String:
	var name := "Slot %s" % slot if slot.is_valid_int() else slot.capitalize()
	if meta.is_empty():
		return "%s  -  empty" % name
	var pt := int(meta.get("playtime", 0))
	return "%s  -  %s  Lv %d  %s  (%dh %02dm)" % [name, meta.get("room", ""), int(meta.get("level", 0)),
		str(meta.get("time", "")), pt / 3600, (pt / 60) % 60]
