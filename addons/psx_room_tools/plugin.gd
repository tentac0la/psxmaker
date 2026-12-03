@tool
extends EditorPlugin
## "PSX Room" dock: one-click room building in the normal Godot editor.
## New nodes are dropped where the 3D view is looking (snapped to 0.5 m), selected,
## and undoable. Everything they create is ordinary nodes you can move/resize/duplicate.

const ROOM_DIR := "res://rooms/"
const SNAP := 0.5

var dock: VBoxContainer
var _room_name: LineEdit


func _enter_tree() -> void:
	dock = VBoxContainer.new()
	dock.name = "PSX Room"

	_header("Room")
	var row := HBoxContainer.new()
	_room_name = LineEdit.new()
	_room_name.placeholder_text = "room_c"
	_room_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_room_name)
	var nb := Button.new()
	nb.text = "New room"
	nb.pressed.connect(_new_room)
	row.add_child(nb)
	dock.add_child(row)

	_header("Geometry (goes under Geometry)")
	_grid([
		["Floor", func(): _add_block("floor")],
		["Wall", func(): _add_block("wall")],
		["Pillar", func(): _add_block("pillar")],
		["Crate", func(): _add_block("crate")],
		["Platform", func(): _add_block("platform")],
		["Ramp", func(): _add_block("ramp")],
	])
	_header("Texture (selected blocks)")
	_grid([
		["Pick texture...", _pick_texture],
		["Clear texture", func(): _set_texture(null)],
	])
	_header("Contents")
	_grid([
		["Unit", func(): _add_marker(UnitSpawn.new(), "Unit")],
		["Surface", func(): _add_marker(SurfaceSpawn.new(), "Surface")],
		["Object", func(): _add_marker(InteractableSpawn.new(), "Object")],
		["Spawn point", func(): _add_marker(SpawnPoint.new(), "Spawn")],
		["Exit", func(): _add_marker(RoomExit.new(), "Exit")],
		["Cutscene", func(): _add_marker(CutsceneTrigger.new(), "Cutscene")],
	])
	_header("Check")
	_grid([
		["Validate", _validate],
		["Bake navmesh", _bake],
		["Refresh previews", _refresh_previews],
	])
	var help := Label.new()
	help.text = "Tips:\n• F6 plays the open room.\n• Ctrl+D duplicates, W/E/R move/rotate/scale,\n  orange handles resize blocks.\n• Turn on grid snap (Y) in the 3D toolbar.\n• Unit node name = save id. Name them\n  before you ship."
	help.add_theme_font_size_override("font_size", 11)
	help.modulate = Color(1, 1, 1, 0.7)
	dock.add_child(help)

	add_control_to_dock(DOCK_SLOT_RIGHT_BL, dock)   # own panel under the Inspector
	if "--psx-plugin-selftest" in OS.get_cmdline_user_args():
		_selftest.call_deferred()


func _exit_tree() -> void:
	if dock:
		remove_control_from_docks(dock)
		dock.queue_free()


## Called by the editor right before saving: keep the room's navmesh in sync with its blocks.
func _apply_changes() -> void:
	var root := EditorInterface.get_edited_scene_root()
	if root is Room:
		var geo := root.get_node_or_null(Room.GEOMETRY) as NavigationRegion3D
		if geo:
			if geo.navigation_mesh == null:
				geo.navigation_mesh = Room.default_navmesh()
			geo.bake_navigation_mesh(false)


# --- UI helpers --------------------------------------------------------------------------

func _header(text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", Color("#e8d27a"))
	dock.add_child(l)


func _grid(buttons: Array) -> void:
	var g := GridContainer.new()
	g.columns = 2
	for b in buttons:
		var btn := Button.new()
		btn.text = b[0]
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(b[1])
		g.add_child(btn)
	dock.add_child(g)


# --- Adding nodes ------------------------------------------------------------------------

func _room_root() -> Room:
	var root := EditorInterface.get_edited_scene_root()
	if root is Room:
		return root
	_popup("Open a room scene first (rooms/*.tscn), or make one with New room.")
	return null


## Point on the floor plane (y = 0) under the center of the 3D view, snapped.
func _drop_point() -> Vector3:
	var vp := EditorInterface.get_editor_viewport_3d(0)
	var cam := vp.get_camera_3d() if vp else null
	if cam == null:
		return Vector3.ZERO
	var center := vp.get_visible_rect().size / 2.0
	var origin := cam.project_ray_origin(center)
	var dir := cam.project_ray_normal(center)
	var p := origin
	if absf(dir.y) > 0.001:
		p = origin + dir * (-origin.y / dir.y)
	return Vector3(snappedf(p.x, SNAP), 0, snappedf(p.z, SNAP))


func _add_block(kind: String) -> void:
	var root := _room_root()
	if root == null:
		return
	var geo := root.get_node_or_null(Room.GEOMETRY)
	if geo == null:
		_popup("This room has no 'Geometry' NavigationRegion3D.")
		return
	var b := PSXBlock.make(kind)
	var p := _drop_point()
	b.position = Vector3(p.x, b.position.y, p.z)
	_commit(geo, b, kind.capitalize(), root)


func _add_marker(m: RoomMarker, base: String) -> void:
	var root := _room_root()
	if root == null:
		return
	m.position = _drop_point()
	_commit(root, m, base, root)


## Imported textures live in art/textures/<pack>/ (tools/import_assets.py).
func _pick_texture() -> void:
	var fd := EditorFileDialog.new()
	fd.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
	fd.access = EditorFileDialog.ACCESS_RESOURCES
	fd.current_dir = "res://art/textures" if DirAccess.dir_exists_absolute("res://art/textures") else "res://art"
	fd.add_filter("*.png", "Textures")
	fd.file_selected.connect(func(path): _set_texture(load(path)); fd.queue_free())
	fd.canceled.connect(fd.queue_free)
	EditorInterface.get_base_control().add_child(fd)
	fd.popup_file_dialog()


func _set_texture(tex: Texture2D) -> void:
	var blocks := EditorInterface.get_selection().get_selected_nodes().filter(func(n): return n is PSXBlock)
	if blocks.is_empty():
		_popup("Select one or more blocks (floors, walls...) first.")
		return
	var ur := get_undo_redo()
	ur.create_action("Set block texture")
	for b in blocks:
		ur.add_do_property(b, "texture", tex)
		ur.add_undo_property(b, "texture", b.texture)
	ur.commit_action()


func _commit(parent: Node, n: Node, base: String, root: Node) -> void:
	n.name = _unique_name(parent, base)
	var ur := get_undo_redo()
	ur.create_action("Add " + n.name)
	ur.add_do_method(parent, "add_child", n, true)
	ur.add_do_method(n, "set_owner", root)
	ur.add_do_reference(n)
	ur.add_undo_method(parent, "remove_child", n)
	ur.commit_action()
	var sel := EditorInterface.get_selection()
	sel.clear()
	sel.add_node(n)


func _unique_name(parent: Node, base: String) -> String:
	var i := 1
	while parent.has_node(base + str(i)):
		i += 1
	return base + str(i)


# --- New room --------------------------------------------------------------------------

func _new_room() -> void:
	var id := _room_name.text.strip_edges().to_snake_case()
	if id == "":
		_popup("Type a room id first (e.g. room_c).")
		return
	var path := ROOM_DIR + id + ".tscn"
	if FileAccess.file_exists(path):
		_popup("%s already exists." % path)
		return
	var root := Room.new()
	root.name = id
	var geo := NavigationRegion3D.new()
	geo.name = Room.GEOMETRY
	geo.navigation_mesh = Room.default_navmesh()
	root.add_child(geo)
	geo.owner = root
	var floor := PSXBlock.make("floor")
	floor.name = "Floor"
	geo.add_child(floor)
	floor.owner = root
	var sp := SpawnPoint.new()
	sp.name = "Start"
	root.add_child(sp)
	sp.owner = root
	var ps := PackedScene.new()
	ps.pack(root)
	root.free()
	ResourceSaver.save(ps, path)
	EditorInterface.get_resource_filesystem().scan()
	EditorInterface.open_scene_from_path(path)


# --- Checks ----------------------------------------------------------------------------

func _bake() -> void:
	var root := _room_root()
	if root == null:
		return
	var geo := root.get_node_or_null(Room.GEOMETRY) as NavigationRegion3D
	if geo:
		if geo.navigation_mesh == null:
			geo.navigation_mesh = Room.default_navmesh()
		geo.bake_navigation_mesh(false)
		_popup("Baked. (Saving the room also re-bakes automatically.)")


func _refresh_previews() -> void:
	var root := EditorInterface.get_edited_scene_root()
	if root:
		for m in root.find_children("*", "Marker3D", true, false):
			if m is RoomMarker:
				m.refresh_preview()


func _validate() -> void:
	var root := _room_root()
	if root == null:
		return
	var problems: Array = []
	var units := GameData.table("units")
	var kinds := GameData.table("interactables")
	var surfaces: Dictionary = GameData.table("surfaces").get("types", {})
	var spawn_names: Array = []
	var markers := root.find_children("*", "Marker3D", true, false)
	for m in markers:
		if m is SpawnPoint:
			if m.spawn_name in spawn_names:
				problems.append("Duplicate spawn name '%s'" % m.spawn_name)
			spawn_names.append(m.spawn_name)
	if "start" not in spawn_names:
		problems.append("No SpawnPoint named 'start'.")
	for m in markers:
		if m is UnitSpawn:
			if not units.has(m.unit_id):
				problems.append("%s: unknown unit_id '%s'" % [m.name, m.unit_id])
			if m.dialogue != "" and not FileAccess.file_exists("res://data/dialogue/%s.json" % m.dialogue):
				problems.append("%s: missing dialogue file '%s'" % [m.name, m.dialogue])
			if m.faction == "neutral" and m.dialogue == "" and m.group == "":
				problems.append("%s: neutral with no dialogue or group (can never turn hostile except by attack)" % m.name)
		elif m is InteractableSpawn and not kinds.has(m.kind):
			problems.append("%s: unknown kind '%s'" % [m.name, m.kind])
		elif m is SurfaceSpawn and not surfaces.has(m.surface_type):
			problems.append("%s: unknown surface '%s'" % [m.name, m.surface_type])
		elif m is RoomExit:
			var target: String = ROOM_DIR + m.to_room + ".tscn"
			if m.to_room == "" or not FileAccess.file_exists(target):
				problems.append("%s: target room '%s' doesn't exist" % [m.name, m.to_room])
			else:
				var other: Node = load(target).instantiate()
				var names: Array = other.find_children("*", "Marker3D", true, false) \
					.filter(func(x): return x is SpawnPoint).map(func(x): return x.spawn_name)
				other.free()
				if m.to_spawn not in names:
					problems.append("%s: room '%s' has no spawn '%s' (has: %s)" % [m.name, m.to_room, m.to_spawn, ", ".join(names)])
	var geo := root.get_node_or_null(Room.GEOMETRY)
	if geo == null:
		problems.append("No 'Geometry' NavigationRegion3D.")
	elif geo.find_children("*", "CSGShape3D", true, false).is_empty():
		problems.append("Geometry has no blocks (nothing to walk on).")
	_popup("Room looks good." if problems.is_empty() else "Problems:\n• " + "\n• ".join(problems))


func _popup(text: String) -> void:
	print("[PSX Room] ", text)
	var d := AcceptDialog.new()
	d.dialog_text = text
	d.title = "PSX Room"
	EditorInterface.get_base_control().add_child(d)
	d.confirmed.connect(d.queue_free)
	d.canceled.connect(d.queue_free)
	d.popup_centered()


# --- Self-test: godot --editor --path . -- --psx-plugin-selftest -------------------------

func _selftest() -> void:
	await get_tree().create_timer(3.0).timeout
	_room_name.text = "selftest_room"
	_new_room()
	await get_tree().create_timer(2.0).timeout
	print("[selftest] edited root: ", EditorInterface.get_edited_scene_root())
	_add_block("wall")
	_add_block("crate")
	_add_marker(UnitSpawn.new(), "Unit")
	_add_marker(SurfaceSpawn.new(), "Surface")
	_add_marker(InteractableSpawn.new(), "Object")
	var ex := RoomExit.new()
	ex.to_room = "room_a"
	ex.to_spawn = "from_b"
	_add_marker(ex, "Exit")
	get_undo_redo().get_history_undo_redo(get_undo_redo().get_object_history_id(EditorInterface.get_edited_scene_root())).undo()   # undo the exit
	print("[selftest] after undo has Exit1: ", EditorInterface.get_edited_scene_root().has_node("Exit1"))
	var ex2 := RoomExit.new()
	ex2.to_room = "room_a"
	ex2.to_spawn = "from_b"
	_add_marker(ex2, "Exit")
	_validate()
	EditorInterface.save_scene()
	await get_tree().create_timer(1.0).timeout
	print("[selftest] saved")
	get_tree().quit()
