class_name SpellbookDialog
extends CanvasLayer
## Spells screen (Party tab): pick a caster's cantrips and prepared spells from their class list
## (data/spell_lists.json), up to the SRD counts in classes.json "spellcasting". Outside combat only.

signal done

var unit: Unit
var _pick_c: Array = []
var _pick_p: Array = []
var _title: Label
var _list: VBoxContainer


func _ready() -> void:
	layer = 25
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.8)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var box := VBoxContainer.new()
	box.position = Vector2(60, 20)
	box.size = Vector2(520, 440)
	add_child(box)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 15)
	box.add_child(_title)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(520, 360)
	box.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)
	var row := HBoxContainer.new()
	box.add_child(row)
	var ok := Button.new()
	ok.text = "Done"
	ok.pressed.connect(_confirm)
	row.add_child(ok)
	var reset := Button.new()
	reset.text = "Suggested picks"
	reset.pressed.connect(func():
		var keep_c := unit.cantrips.duplicate()
		var keep_p := unit.prepared.duplicate()
		unit.cantrips = []
		unit.prepared = []
		unit.auto_prepare()
		_pick_c = unit.cantrips.duplicate()
		_pick_p = unit.prepared.duplicate()
		unit.cantrips = keep_c
		unit.prepared = keep_p
		_refresh())
	row.add_child(reset)


func open(u: Unit) -> void:
	unit = u
	_pick_c = u.cantrips.duplicate()
	_pick_p = u.prepared.duplicate()
	visible = true
	_refresh()


func _refresh() -> void:
	for c in _list.get_children():
		c.queue_free()
	var lim := unit.spell_limits()
	_title.text = "%s - spells" % unit.display_name
	if int(lim["cantrips"]) > 0:
		_section("Cantrips  %d / %d" % [_pick_c.size(), int(lim["cantrips"])], unit.learnable(true), _pick_c, int(lim["cantrips"]))
	_section("Prepared  %d / %d   (up to level %d)" % [_pick_p.size(), int(lim["prepared"]), unit.max_spell_level()],
		unit.learnable(false), _pick_p, int(lim["prepared"]))
	var fixed: Array = unit.abilities.filter(func(a): return int(GameState.abilities_db.get(a, {}).get("slot", -1)) >= 0 \
		and GameState.abilities_db[a].has("slot") and a not in unit.spell_list())
	if not fixed.is_empty():
		var l := Label.new()
		l.text = "Always prepared (class features): " + ", ".join(fixed.map(func(a): return ItemRules.ability_name(a)))
		l.autowrap_mode = TextServer.AUTOWRAP_WORD
		l.add_theme_font_size_override("font_size", 10)
		l.add_theme_color_override("font_color", Color("#aaaaaa"))
		_list.add_child(l)


func _section(title: String, pool: Array, picked: Array, cap: int) -> void:
	var h := Label.new()
	h.text = title
	h.add_theme_color_override("font_color", Color("#e8d27a"))
	_list.add_child(h)
	for a in pool:
		var ab: Dictionary = GameState.abilities_db.get(a, {})
		var cb := CheckBox.new()
		var lvl := int(ab.get("slot", 0))
		cb.text = "%s%s  -  %s" % [ab.get("name", a), "" if lvl == 0 else " (level %d)" % lvl, str(ab.get("desc", ab.get("damage", "") if str(ab.get("damage", "0")) != "0" else str(ab.get("apply_status", "")).capitalize()))]
		cb.button_pressed = a in picked
		cb.disabled = not cb.button_pressed and picked.size() >= cap
		cb.add_theme_font_size_override("font_size", 11)
		cb.toggled.connect(func(on):
			if on and a not in picked:
				picked.append(a)
			elif not on:
				picked.erase(a)
			_refresh.call_deferred())
		_list.add_child(cb)


func _confirm() -> void:
	unit.set_spells(_pick_c, _pick_p)
	visible = false
	done.emit()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("cancel"):
		visible = false
		done.emit()
		get_viewport().set_input_as_handled()
