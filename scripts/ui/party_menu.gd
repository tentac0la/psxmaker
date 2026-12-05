class_name PartyMenu
extends CanvasLayer
## Choose who travels with the player (dialogue event {"type": "party_select"}, offered at camp).
## Shows every recruited companion (GameState.roster) as a card; pick up to MAX_COMPANIONS.
## The others wait at camp with their HP, gear and progress (GameState.bench).

signal closed

var main
var _picked: Array = []
var _grid: GridContainer
var _note: Label
var _ok: Button


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.75)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var box := VBoxContainer.new()
	box.position = Vector2(40, 24)
	box.size = Vector2(560, 430)
	box.add_theme_constant_override("separation", 6)
	add_child(box)
	var title := Label.new()
	title.text = "Who travels with you?"
	title.add_theme_font_size_override("font_size", 16)
	box.add_child(title)
	_note = Label.new()
	_note.add_theme_font_size_override("font_size", 10)
	_note.add_theme_color_override("font_color", Color("#aaaaaa"))
	box.add_child(_note)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(560, 340)
	box.add_child(scroll)
	_grid = GridContainer.new()
	_grid.columns = 4
	_grid.add_theme_constant_override("h_separation", 6)
	_grid.add_theme_constant_override("v_separation", 6)
	scroll.add_child(_grid)
	_ok = Button.new()
	_ok.text = "Set out"
	_ok.pressed.connect(_confirm)
	box.add_child(_ok)


func open_menu(m) -> void:
	main = m
	_picked = GameState.party_ids().filter(func(c): return c != "player")
	visible = true
	get_tree().paused = true
	_refresh()
	await closed


func _unhandled_input(event: InputEvent) -> void:
	if visible and (event.is_action_pressed("menu") or event.is_action_pressed("cancel")):
		_close()
		get_viewport().set_input_as_handled()


func _refresh() -> void:
	for c in _grid.get_children():
		c.queue_free()
	var ids: Array = GameState.roster.filter(func(c): return GameState.available(c))
	for id in ids:
		_grid.add_child(_card(id))
	_note.text = "Pick up to %d companions (%d picked). The rest wait here at camp." % [GameState.MAX_COMPANIONS, _picked.size()]


func _card(id: String) -> Control:
	var d: Dictionary = GameState.units_db.get(id, {})
	var on: bool = id in _picked
	var b := Button.new()
	b.custom_minimum_size = Vector2(132, 104)
	b.toggle_mode = true
	b.button_pressed = on
	b.disabled = not on and _picked.size() >= GameState.MAX_COMPANIONS
	b.tooltip_text = str(Rules.ruleset.class_table().get(str(d.get("class", "")), {}).get("subclass", ""))
	var face := TextureRect.new()
	face.texture = Portraits.resolve(id)["texture"]
	face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE   # before size, or the texture's size wins
	face.position = Vector2(42, 6)
	face.size = Vector2(48, 48)
	face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	face.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(face)
	var l := Label.new()
	var cls := str(Rules.ruleset.class_table().get(str(d.get("class", "")), {}).get("name", d.get("class", "")))
	var hp := ""
	if GameState.bench.has(id):
		hp = "\nHP %d (resting)" % int(GameState.bench[id]["hp"])
	hp += "\n%s" % GameState.approval_mood(id).capitalize()
	var nm := str(d.get("name", id))
	l.text = (nm if nm == cls else "%s\n%s" % [nm, cls]) + hp
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.position = Vector2(0, 56)
	l.size = Vector2(132, 44)
	l.add_theme_font_size_override("font_size", 10)
	l.add_theme_color_override("font_color", Color("#ffd24a") if on else Color("#dddddd"))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(l)
	b.toggled.connect(func(p):
		if p and id not in _picked:
			_picked.append(id)
		elif not p:
			_picked.erase(id)
		_refresh.call_deferred())
	return b


func _confirm() -> void:
	main.set_companions(_picked)
	_close()


func _close() -> void:
	visible = false
	get_tree().paused = false
	closed.emit()
