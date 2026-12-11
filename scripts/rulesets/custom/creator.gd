extends "res://scripts/character_creator.gd"
## The custom ruleset's character creator (Ruleset.ui_path("creator") under `custom`): one tab per creator step of
## the system file (steps sharing a "tab" share one), drawn from CustomCreator (the state and validation). The
## preview, look options and companion tools are the shared creator's. Begin stays disabled while a step has a problem.
## Story > Systems "Preview creator" runs this scene with `-- --creator-preview --system <id>`.

var model: CustomCreator
var _step_boxes: Dictionary = {}   # step id -> VBoxContainer
var _problems_label: Label


func _ready() -> void:
	if "--creator-preview" in OS.get_cmdline_user_args() and Rules.ruleset.id != "custom":
		Rules.use_ruleset("custom")
	look = Appearance.default_look()
	model = CustomCreator.new(Rules.ruleset as RulesetCustom)
	model.look = look
	cls = model.cls
	_build()
	_refresh_look()
	_refresh_summary()
	if "--creator-shot" in OS.get_cmdline_user_args():   # screenshot: -- --creator-preview --system <id> --creator-shot
		await get_tree().create_timer(1.0).timeout
		get_viewport().get_texture().get_image().save_png("user://creator_shot.png")
		print("[shot] creator saved")
		get_tree().quit()


func build_def() -> Dictionary:
	model.name = _name.text if _name else model.name
	model.look = look
	return model.build_def()


func begin() -> void:
	if not model.can_begin():
		return
	GameState.reset()
	var def := build_def()
	var start_items: Dictionary = def.get("start_items", {})
	def.erase("start_items")
	GameState.set_player(def)
	for k in start_items:
		GameState.add_item(str(k), int(start_items[k]))
	get_tree().change_scene_to_file(GAME)


func load_companion(id: String) -> void:
	var d: Dictionary = GameState.units_db.get(id, {})
	if d.is_empty():
		return
	model.load_def(d)
	if model.look.is_empty():
		model.look = look
	look = model.look
	if _name:
		_name.text = model.name
	_comp_id.text = id
	for sid in _step_boxes:
		_render(model.step(sid))
	_refresh_look()
	_refresh_summary()
	_comp_status.text = "Loaded '%s'." % id


func _refresh_all() -> void:
	_refresh_look()
	_refresh_summary()


func _refresh_look() -> void:
	if _option_labels.has("body_type"):
		super._refresh_look()
		return
	var ls := Appearance.layers(look)
	(_preview.texture as AtlasTexture).atlas = ls[0][0] if not ls.is_empty() else null
	Appearance.canvas_material(look, _preview_mat)


func _refresh_summary() -> void:
	if _summary == null or model == null:
		return
	model.name = _name.text if _name else model.name
	var probs := model.problems()
	_begin.disabled = not probs.is_empty()
	_begin.tooltip_text = "" if probs.is_empty() else "\n".join(probs)
	var c: Dictionary = model.rs.creator_classes().get(model.cls, {})
	_summary.text = "%s the %s   %s %d" % [model.name if model.name.strip_edges() != "" else "Hero", c.get("name", model.cls),
		model.rs.health_label(), model.rs.starting_hp(c, {})]
	if _problems_label:
		_problems_label.text = "" if probs.is_empty() else "Before you begin:\n- " + "\n- ".join(probs)


# --- Build ------------------------------------------------------------------------------------------------

func _build() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bgr := ColorRect.new()
	bgr.color = Color("#0c0c14")
	UIKit.backdrop(bgr)
	bgr.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bgr)
	var root := HBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 12
	root.offset_top = 10
	root.offset_right = -12
	root.offset_bottom = -10
	root.add_theme_constant_override("separation", 12)
	add_child(root)
	var lscroll := ScrollContainer.new()   # the preview column scrolls instead of running off the 480 px frame
	lscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lscroll.custom_minimum_size.x = 210
	root.add_child(lscroll)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 200
	lscroll.add_child(left)
	var title_row := HBoxContainer.new()   # title + "?" (the ruleset's plain-language guide, data "help")
	left.add_child(title_row)
	UIKit.title(title_row, "New character")
	UIKit.help_button(title_row, self, "How %s works" % model.rs.display_name(), model.rs.help_text())
	UIKit.label(left, str(model.rs.sys().get("meta", {}).get("name", "")), 11).modulate = Color(1, 1, 1, 0.6)
	var frame := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#1a1a26")
	sb.border_color = Color("#5a5a72")
	sb.set_border_width_all(1)
	frame.add_theme_stylebox_override("panel", sb)
	left.add_child(frame)
	_preview = TextureRect.new()
	_preview.custom_minimum_size = Vector2(192, 192)
	_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_preview.texture = AtlasTexture.new()
	_preview_mat = ShaderMaterial.new()
	_preview.material = _preview_mat
	frame.add_child(_preview)
	var prow := HBoxContainer.new()
	left.add_child(prow)
	UIKit.button(prow, "<", func(): _dir = wrapi(_dir + 1, 0, 4), 32)
	UIKit.button(prow, "Pose", func(): _anim_i = wrapi(_anim_i + 1, 0, PREVIEW_ANIMS.size()); _t = 0.0, 90)
	UIKit.button(prow, ">", func(): _dir = wrapi(_dir - 1, 0, 4), 32)
	_summary = UIKit.label(left, "", 11)
	_problems_label = UIKit.label(left, "", 10)
	_problems_label.modulate = Color(1, 0.7, 0.6)
	var brow := HBoxContainer.new()
	left.add_child(brow)
	UIKit.button(brow, "Back", func(): get_tree().change_scene_to_file(TITLE), 80)
	_begin = UIKit.button(brow, "Begin", begin, 110)
	if OS.has_feature("editor"):
		_companion_tools(left)

	var tabs := TabContainer.new()
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(tabs)
	var tab_boxes := {}
	for st in model.steps():
		var tname := str(st.get("tab", st.get("title", st.get("id", "Step"))))
		if not tab_boxes.has(tname):
			var sc := ScrollContainer.new()
			sc.name = tname
			sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
			tabs.add_child(sc)
			var col := VBoxContainer.new()
			col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			sc.add_child(col)
			tab_boxes[tname] = col
		var col2: VBoxContainer = tab_boxes[tname]
		if tname != str(st.get("title", "")):
			UIKit.label(col2, str(st.get("title", "")))
		if str(st.get("help", "")) != "":
			UIKit.label(col2, str(st["help"]), 11).modulate = Color(1, 1, 1, 0.65)
		var box := VBoxContainer.new()
		col2.add_child(box)
		_step_boxes[str(st.get("id", ""))] = box
		if str(st.get("type", "")) == "name_look":
			_build_name_look(box, st)
			_build_look(tabs)
		else:
			_render(st)
	if _name == null:   # no name step: the character is "Hero" (companion tools still read a name box)
		_name = LineEdit.new()
		add_child(_name)
		_name.visible = false


func _build_name_look(box: VBoxContainer, st: Dictionary) -> void:
	UIKit.label(box, "Name")
	_name = LineEdit.new()
	_name.placeholder_text = "Hero"
	_name.max_length = int(st.get("max_length", 20))
	_name.text = model.name
	_name.text_changed.connect(func(_t2): _refresh_summary())
	box.add_child(_name)
	_option_row(box, "Body", "body_type")
	_option_row(box, "Species", "species")
	_species_info = UIKit.label(box, "", 11)


func _changed(st: Dictionary, redraw := true) -> void:
	if redraw:
		_render.call_deferred(st)
	_refresh_summary()


## (Re)draw one step's controls from the model.
func _render(st: Dictionary) -> void:
	var id := str(st.get("id", ""))
	var box: VBoxContainer = _step_boxes.get(id)
	if box == null or str(st.get("type", "")) == "name_look":
		return
	for c in box.get_children():
		c.queue_free()
	var v = model.values.get(id)
	match str(st.get("type", "")):
		"class":
			_render_class(box, st)
		"background":
			var ob := OptionButton.new()
			var bgs := model.rs.backgrounds()
			for bid in bgs:
				ob.add_item(str(bgs[bid].get("name", bid)))
				ob.set_item_metadata(ob.item_count - 1, bid)
				if bid == model.background:
					ob.select(ob.item_count - 1)
			ob.item_selected.connect(func(i): model.background = str(ob.get_item_metadata(i)); _changed(st))
			box.add_child(ob)
			var b: Dictionary = bgs.get(model.background, {})
			UIKit.label(box, "%s\nSkill: %s" % [b.get("desc", ""), model.rs.check_label(str(b.get("skill", "")))], 11)
		"stats":
			_render_stats(box, st)
		"skills":
			_render_skills(box, st)
		"tags":
			for sl in st.get("slots", []):
				var tid := str(sl.get("tag", ""))
				var td := model.rs._find("tags", tid)
				_text_with_suggestions(box, str(td.get("name", tid)), str(v.get(tid, "")), sl.get("suggestions", []),
					str(sl.get("placeholder", "")), int(st.get("max_length", 0)), func(t): v[tid] = t; _changed(st, false))
		"gear":
			if str(st.get("mode", "list")) == "text":
				for i in v.size():
					_text_with_suggestions(box, "%s %d" % [str(st.get("label", "Item")), i + 1], str(v[i]), st.get("suggestions", []),
						str(st.get("placeholder", "adjective + noun")), int(st.get("max_length", 0)), func(t): v[i] = t; _changed(st, false))
			else:
				_render_list_pick(box, st, v)
		"picks":
			_render_list_pick(box, st, v)
		"resources":
			for rid in model.resource_ids(st):
				var r := model.rs._find("resources", rid)
				var row := HBoxContainer.new()
				box.add_child(row)
				UIKit.label(row, str(r.get("name", rid))).custom_minimum_size.x = 110
				var sp := SpinBox.new()
				sp.min_value = int(r.get("min", 0))
				sp.max_value = int(r.get("max", 99))
				sp.value = int(v.get(rid, 0))
				sp.value_changed.connect(func(x): v[rid] = int(x); _changed(st, false))
				row.add_child(sp)
			if int(st.get("budget", 0)) > 0:
				UIKit.label(box, "Total at most %d." % int(st["budget"]), 11)
		"text":
			for f in st.get("fields", []):
				var fid := str(f.get("id", ""))
				UIKit.label(box, str(f.get("label", fid)))
				if bool(f.get("multiline", false)):
					var te := TextEdit.new()
					te.custom_minimum_size.y = 60
					te.text = str(v.get(fid, ""))
					te.placeholder_text = str(f.get("placeholder", ""))
					te.text_changed.connect(func(): v[fid] = te.text; _changed(st, false))
					box.add_child(te)
				else:
					var le := LineEdit.new()
					le.text = str(v.get(fid, ""))
					le.placeholder_text = str(f.get("placeholder", ""))
					if int(st.get("max_length", 0)) > 0:
						le.max_length = int(st["max_length"])
					le.text_changed.connect(func(t): v[fid] = t; _changed(st, false))
					box.add_child(le)


func _text_with_suggestions(box: Control, label: String, cur: String, sugg: Array, ph: String, max_len: int, set_fn: Callable) -> void:
	UIKit.label(box, label)
	var row := HBoxContainer.new()
	box.add_child(row)
	var le := LineEdit.new()
	le.text = cur
	le.placeholder_text = ph
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if max_len > 0:
		le.max_length = max_len
	le.text_changed.connect(set_fn)
	row.add_child(le)
	if not sugg.is_empty():
		var m := MenuButton.new()
		m.text = "Ideas ▾"
		for s in sugg:
			m.get_popup().add_item(str(s))
		m.get_popup().index_pressed.connect(func(i):
			le.text = m.get_popup().get_item_text(i)
			le.text_changed.emit(le.text))
		row.add_child(m)


func _render_class(box: VBoxContainer, st: Dictionary) -> void:
	var ob := OptionButton.new()
	var cs := model.rs.creator_classes()
	for c in cs:
		ob.add_item(str(cs[c].get("name", c)))
		ob.set_item_metadata(ob.item_count - 1, c)
		if c == model.cls:
			ob.select(ob.item_count - 1)
	ob.item_selected.connect(func(i):
		model.set_class(str(ob.get_item_metadata(i)))
		cls = model.cls
		_changed(st))
	box.add_child(ob)
	UIKit.label(box, model.rs.class_summary(cs.get(model.cls, {})), 11)
	for pk in cs.get(model.cls, {}).get("picks", []):
		var pid := str(pk.get("id", ""))
		var opts: Array = pk.get("options", [])
		if opts.is_empty():
			continue
		UIKit.label(box, str(pk.get("label", pid)))
		var po := OptionButton.new()
		var desc := ""
		for o in opts:
			po.add_item(str(o.get("name", o.get("id", ""))))
			po.set_item_metadata(po.item_count - 1, str(o.get("id", "")))
			if str(o.get("id", "")) == str(model.class_picks.get(pid, "")):
				po.select(po.item_count - 1)
				desc = str(o.get("desc", ""))
		po.item_selected.connect(func(i): model.class_picks[pid] = str(po.get_item_metadata(i)); _changed(st))
		box.add_child(po)
		UIKit.label(box, desc, 11)


func _render_stats(box: VBoxContainer, st: Dictionary) -> void:
	var id := str(st.get("id", ""))
	var mode := str(st.get("mode", "fixed"))
	var vals: Dictionary = model.values.get(id, {})
	match mode:
		"point_buy":
			UIKit.label(box, "Points left: %d / %d   (values %d-%d)" % [int(st.get("points", 0)) - model.points_spent(st, vals),
				int(st.get("points", 0)), int(st.get("min", 0)), int(st.get("max", 0))])
		"array":
			UIKit.label(box, "Assign %s (each once)" % ", ".join(st.get("array", []).map(func(x): return str(int(x)))))
		"roll":
			var row := HBoxContainer.new()
			box.add_child(row)
			var first := vals.is_empty()
			var btxt := ("Roll %s" % str(st.get("dice", ""))) if first else ("Reroll (%d left)" % int(model.rerolls_left.get(id, 0)))
			var b := UIKit.button(row, btxt, func(): model.roll(id); _changed(st), 160)
			b.disabled = not first and int(model.rerolls_left.get(id, 0)) <= 0
	for sid in model.stat_ids(st):
		var row := HBoxContainer.new()
		box.add_child(row)
		if mode == "point_buy":
			UIKit.button(row, "-", func():
				if model.buy(id, sid, -1):
					_changed(st), 28)
			UIKit.button(row, "+", func():
				if model.buy(id, sid, 1):
					_changed(st), 28)
		elif mode == "array":
			UIKit.button(row, "<", func(): model.cycle_array(id, sid, -1); _changed(st), 28)
			UIKit.button(row, ">", func(): model.cycle_array(id, sid, 1); _changed(st), 28)
		var shown := str(int(vals[sid])) if vals.has(sid) else "-"
		var extra := ("   cost %d" % RulesetCustom.point_cost(st, int(vals.get(sid, 0)))) if mode == "point_buy" else ""
		var l := UIKit.label(row, "%s  %s%s" % [model.rs.check_label(sid), shown, extra])
		l.autowrap_mode = TextServer.AUTOWRAP_OFF


func _render_skills(box: VBoxContainer, st: Dictionary) -> void:
	var id := str(st.get("id", ""))
	var v = model.values.get(id)
	if str(st.get("mode", "pick")) == "ranks":
		var used := 0
		for k in v:
			used += int(v[k])
		UIKit.label(box, "Ranks left: %d / %d (at most %d per skill)" % [int(st.get("budget", 0)) - used, int(st.get("budget", 0)), int(st.get("max_rank", 99))])
		for k in model.skill_choices(st):
			var row := HBoxContainer.new()
			box.add_child(row)
			UIKit.button(row, "-", func():
				if int(v.get(k, 0)) > 0:
					v[k] = int(v.get(k, 0)) - 1
					_changed(st), 28)
			UIKit.button(row, "+", func():
				if used < int(st.get("budget", 0)) and int(v.get(k, 0)) < int(st.get("max_rank", 99)):
					v[k] = int(v.get(k, 0)) + 1
					_changed(st), 28)
			UIKit.label(row, "%s  %d" % [model.rs.check_label(k), int(v.get(k, 0))]).autowrap_mode = TextServer.AUTOWRAP_OFF
		return
	UIKit.label(box, "Pick %d (%d chosen)" % [int(st.get("count", 0)), v.size()], 11)
	var grid := GridContainer.new()
	grid.columns = 2
	box.add_child(grid)
	for k in model.skill_choices(st):
		var cb := CheckBox.new()
		cb.text = model.rs.check_label(k)
		cb.button_pressed = k in v
		cb.disabled = not k in v and v.size() >= int(st.get("count", 0))
		cb.toggled.connect(func(on):
			if on and not k in v:
				v.append(k)
			elif not on:
				v.erase(k)
			_changed(st))
		grid.add_child(cb)


func _render_list_pick(box: VBoxContainer, st: Dictionary, v: Array) -> void:
	UIKit.label(box, "Choose %d (%d chosen)" % [int(st.get("count", 0)), v.size()], 11)
	for e in model.list_entries(st):
		var eid := str(e.get("id", ""))
		var cb := CheckBox.new()
		cb.text = str(e.get("name", eid)) + ("  - " + str(e["desc"]) if str(e.get("desc", "")) != "" else "")
		cb.button_pressed = eid in v
		cb.disabled = not eid in v and v.size() >= int(st.get("count", 0))
		cb.toggled.connect(func(on):
			if on and not eid in v:
				v.append(eid)
			elif not on:
				v.erase(eid)
			_changed(st))
		box.add_child(cb)
