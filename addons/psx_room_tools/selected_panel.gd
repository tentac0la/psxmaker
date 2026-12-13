@tool
extends VBoxContainer
## PSX Room › Build › "Selected": the few fields that matter on the selected marker (unit, exit, spawn point,
## object, cutscene) plus its position, with dropdowns for ids. Every change is undoable, like the Inspector.

var plugin: EditorPlugin
var _node: Node3D


func _ready() -> void:
	EditorInterface.get_selection().selection_changed.connect(_rebuild)
	_rebuild()


func _rebuild() -> void:
	for c in get_children():
		c.queue_free()
	var sel := EditorInterface.get_selection().get_selected_nodes()
	_node = sel[0] if sel.size() == 1 and sel[0] is Node3D else null
	if _node == null or not is_instance_valid(_node):
		_hint("Select one thing in the room to edit it here.")
		return
	_hint("%s (%s)" % [_node.name, _kind(_node)])
	if _node is UnitSpawn:
		_pick("Unit", "unit_id", _ids(GameData.content("units")))
		_pick("Side", "faction", ["enemy", "neutral"])
		_pick("AI role", "role", ["aggressive", "ranged", "trickster", "cautious", "hold"])
		_text("Group", "group", "units sharing it turn hostile together")
		_pick("Dialogue", "dialogue", [""] + Array(GameData.file_ids("res://data/dialogue", "json")))
		_pick("Event", "event", [""] + Array(GameData.file_ids("res://data/events", "json")))
		_pick("Allegiance", "allegiance", [""] + _ids(GameData.table("factions")))
	elif _node is RoomExit:
		_pick("To room", "to_room", [""] + Array(GameData.file_ids("res://rooms", "tscn")))
		var to := str(_node.to_room)
		_pick("To spawn", "to_spawn", Array(GameData.room_spawns(to)) if to != "" else ["start"])
		_text("Label", "label", "shown on the exit")
	elif _node is SpawnPoint:
		_text("Spawn name", "spawn_name", "exits and adventures name it")
	elif _node is CutsceneTrigger:
		_pick("Cutscene", "cutscene", [""] + Array(GameData.file_ids("res://data/cutscenes", "json")))
	elif _node is InteractableSpawn:
		_pick("Kind", "kind", _ids(GameData.table("interactables")))
		_pick("Dialogue", "dialogue", [""] + Array(GameData.file_ids("res://data/dialogue", "json")))
		_pick("Event", "event", [""] + Array(GameData.file_ids("res://data/events", "json")))
	_position_row()


static func _kind(n: Node) -> String:
	for k in [["UnitSpawn", "unit"], ["RoomExit", "exit"], ["SpawnPoint", "spawn point"], ["CutsceneTrigger", "cutscene"],
			["InteractableSpawn", "object"], ["PSXBlock", "block"], ["PSXProp", "prop"]]:
		if n.get_script() and str(n.get_script().get_global_name()) == k[0]:
			return k[1]
	return n.get_class()


static func _ids(d: Dictionary) -> Array:
	var out: Array = d.keys().filter(func(k): return not str(k).begins_with("_"))
	out.sort()
	return out


func _hint(t: String) -> void:
	var l := Label.new()
	l.text = t
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", 11)
	add_child(l)


func _row(label: String) -> HBoxContainer:
	var r := HBoxContainer.new()
	add_child(r)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size.x = 80
	r.add_child(l)
	return r


func _apply(prop: String, v) -> void:
	if _node == null or _node.get(prop) == v:
		return
	var ur := plugin.get_undo_redo()
	ur.create_action("Set %s %s" % [_node.name, prop])
	ur.add_do_property(_node, prop, v)
	ur.add_undo_property(_node, prop, _node.get(prop))
	ur.commit_action()


func _pick(label: String, prop: String, options: Array) -> OptionButton:
	var r := _row(label)
	var ob := OptionButton.new()
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ob.clip_text = true
	var cur := str(_node.get(prop))
	var opts := options.duplicate()
	if cur not in opts:
		opts.append(cur)
	for o in opts:
		ob.add_item("(none)" if str(o) == "" else str(o))
		ob.set_item_metadata(ob.item_count - 1, str(o))
		if str(o) == cur:
			ob.select(ob.item_count - 1)
	ob.item_selected.connect(func(i):
		_apply(prop, str(ob.get_item_metadata(i)))
		if prop == "to_room":
			_rebuild.call_deferred())
	r.add_child(ob)
	return ob


func _text(label: String, prop: String, hint: String) -> LineEdit:
	var r := _row(label)
	var e := LineEdit.new()
	e.text = str(_node.get(prop))
	e.placeholder_text = hint
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.text_submitted.connect(func(t): _apply(prop, t))
	e.focus_exited.connect(func(): _apply(prop, e.text))
	r.add_child(e)
	return e


func _position_row() -> void:
	var r := _row("Position")
	for axis in [0, 2]:
		var l := Label.new()
		l.text = "x" if axis == 0 else "z"
		r.add_child(l)
		var sb := SpinBox.new()
		sb.min_value = -200
		sb.max_value = 200
		sb.step = 0.5
		sb.value = _node.position[axis]
		sb.custom_minimum_size.x = 70
		sb.value_changed.connect(func(v):
			var p: Vector3 = _node.position
			p[axis] = v
			_apply("position", p))
		r.add_child(sb)
