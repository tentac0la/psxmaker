@tool
extends EditorPlugin
## "PSX Room" dock: one-click room building in the normal Godot editor.
## New nodes are dropped where the 3D view is looking (snapped to 0.5 m), selected,
## and undoable. Everything they create is ordinary nodes you can move/resize/duplicate.

const ROOM_DIR := "res://rooms/"
const SNAP := 0.5

var dock: VBoxContainer   # the Build tab
var tabs: TabContainer    # the whole panel: Build / Props / Textures / Import
var _room_name: LineEdit
var _props_list: ItemList
var _props_filter: LineEdit
var _tex_list: ItemList
var _tex_filter: LineEdit
var _imp: Dictionary = {}   # Import tab controls


func _enter_tree() -> void:
	tabs = TabContainer.new()
	tabs.name = "PSX Room"
	dock = VBoxContainer.new()
	dock.name = "Build"
	tabs.add_child(dock)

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

	_build_props_tab()
	_build_textures_tab()
	_build_import_tab()
	EditorInterface.get_resource_filesystem().filesystem_changed.connect(_refresh_palettes)
	add_control_to_dock(DOCK_SLOT_RIGHT_BL, tabs)   # own panel under the Inspector
	if OS.get_environment("PSX_PANEL_TAB") != "":   # screenshots/docs: open on a given tab
		tabs.current_tab = int(OS.get_environment("PSX_PANEL_TAB"))
		_refresh_palettes.call_deferred()
	if "--psx-plugin-selftest" in OS.get_cmdline_user_args():
		_selftest.call_deferred()


func _exit_tree() -> void:
	if tabs:
		var fs := EditorInterface.get_resource_filesystem()
		if fs.filesystem_changed.is_connected(_refresh_palettes):
			fs.filesystem_changed.disconnect(_refresh_palettes)
		remove_control_from_docks(tabs)
		tabs.queue_free()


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
	var units := GameData.content("units")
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
	# palettes: place the first prop, paint a block with the first texture
	_refresh_palettes()
	print("[selftest] palettes: props=%d textures=%d" % [_props_list.item_count, _tex_list.item_count])
	if _props_list.item_count > 0:
		EditorInterface.get_selection().clear()
		_place_prop(_props_list.get_item_metadata(0))
	var blocks := EditorInterface.get_edited_scene_root().find_children("*", "PSXBlock", true, false)
	if _tex_list.item_count > 1 and not blocks.is_empty():
		EditorInterface.get_selection().clear()
		EditorInterface.get_selection().add_node(blocks[0])
		_paint(_tex_list.get_item_metadata(1))
	var props := EditorInterface.get_edited_scene_root().find_children("*", "PSXProp", true, false)
	print("[selftest] placed props=%d, block textured=%s, prop solid body=%s" % [props.size(),
		blocks[0].texture != null if not blocks.is_empty() else false,
		props[0].get_node_or_null("_prop_body") != null if not props.is_empty() else false])
	# Import tab, end to end: env PSX_IMPORT_TEST = a folder of PNGs outside the project
	var it := OS.get_environment("PSX_IMPORT_TEST")
	if it != "":
		_set_import_dir(it)
		_imp["authors"].text = "Test Artist"
		_imp["kind"].select(2)   # props
		await _run_import()
		print("[selftest] import log: ", _imp["log"].text.replace("\n", " | "))
	_validate()
	EditorInterface.save_scene()
	await get_tree().create_timer(1.0).timeout
	print("[selftest] saved")
	get_tree().quit()


# --- Props and Textures palettes ---------------------------------------------------------

func _palette(tab_name: String, hint: String, on_pick: Callable) -> Array:
	var v := VBoxContainer.new()
	v.name = tab_name
	tabs.add_child(v)
	var l := Label.new()
	l.text = hint
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", 11)
	l.modulate = Color(1, 1, 1, 0.75)
	v.add_child(l)
	var f := LineEdit.new()
	f.placeholder_text = "Search"
	f.clear_button_enabled = true
	v.add_child(f)
	var list := ItemList.new()
	list.icon_mode = ItemList.ICON_MODE_TOP
	list.max_columns = 0
	list.same_column_width = true
	list.fixed_column_width = 76
	list.fixed_icon_size = Vector2i(56, 56)
	list.max_text_lines = 2
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.custom_minimum_size.y = 260
	list.item_selected.connect(func(i):
		on_pick.call(list.get_item_metadata(i))
		list.deselect_all())
	v.add_child(list)
	f.text_changed.connect(func(_t): _refresh_palettes())
	return [list, f]


func _build_props_tab() -> void:
	var r := _palette("Props", "Click a prop to place it where the 3D view is looking (drag with W, turn with E). "
		+ "(box) = 3D furniture, (billboard) = always faces the camera, (floor) = lies flat, (model) = 3D model. "
		+ "With an Object (chest, barrel...) selected, clicking gives it that art instead.", _place_prop)
	_props_list = r[0]
	_props_filter = r[1]


func _build_textures_tab() -> void:
	var r := _palette("Paint", "Select floors or walls in the room, then click a texture to paint them. "
		+ "Click \"(none)\" to go back to plain colours. Get more from the Import tab (tilesets).", _paint)
	_tex_list = r[0]
	_tex_filter = r[1]


func _refresh_palettes() -> void:
	if _props_list == null:
		return
	_props_list.clear()
	var props: Dictionary = GameData.table("props")
	var ids: Array = props.keys().filter(func(k): return not str(k).begins_with("_"))
	ids.sort()
	var q := _props_filter.text.to_lower()
	for id in ids:
		var d: Dictionary = props[id]
		var nm := str(d.get("name", id))
		if q != "" and not (q in nm.to_lower() or q in str(id)):
			continue
		var path := str(d.get("texture", ""))
		var st := PSXProp.style_of(id)
		var i := _props_list.add_item("%s\n(%s)" % [nm, st], load(path) if ResourceLoader.exists(path) else null)
		_props_list.set_item_metadata(i, id)
		_props_list.set_item_tooltip(i, "%s\n%s, %s\nChange how it turns with the camera in the Inspector: Style, Top Px." % [id, st,
			"solid" if d.get("solid", true) else "walk-through"])
		if st == "model" and ResourceLoader.exists(str(d.get("model", ""))):
			EditorInterface.get_resource_previewer().queue_resource_preview(str(d["model"]), self, "_model_thumb", i)
	_tex_list.clear()
	var none := _tex_list.add_item("(none)")
	_tex_list.set_item_metadata(none, "")
	q = _tex_filter.text.to_lower()
	for path in _files("res://art/textures", ".png"):
		if q != "" and not q in path.to_lower():
			continue
		var i := _tex_list.add_item(path.get_base_dir().get_file() + "\n" + path.get_file().get_basename(), load(path) if ResourceLoader.exists(path) else null)
		_tex_list.set_item_metadata(i, path)
		_tex_list.set_item_tooltip(i, path)


func _files(dir: String, ext: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		if f.ends_with(ext):
			out.append(dir + "/" + f)
	for sub in d.get_directories():
		out.append_array(_files(dir + "/" + sub, ext))
	return out


func _place_prop(id: String) -> void:
	var sel := EditorInterface.get_selection().get_selected_nodes()
	if sel.size() == 1 and (sel[0] is InteractableSpawn or sel[0] is PSXProp):
		var ur := get_undo_redo()
		ur.create_action("Set prop art")
		ur.add_do_property(sel[0], "prop", id)
		ur.add_undo_property(sel[0], "prop", sel[0].prop)
		ur.commit_action()
		return
	var root := _room_root()
	if root == null:
		return
	var geo := root.get_node_or_null(Room.GEOMETRY)
	if geo == null:
		_popup("This room has no 'Geometry' NavigationRegion3D.")
		return
	var p := PSXProp.new()
	p.prop = id
	p.position = _drop_point()
	_commit(geo, p, str(PSXProp.info(id).get("name", "Prop")).to_pascal_case().left(24), root)


func _model_thumb(_path: String, preview: Texture2D, _thumb: Texture2D, index: int) -> void:
	if preview and _props_list and index < _props_list.item_count:
		_props_list.set_item_icon(index, preview)


func _paint(path: String) -> void:
	_set_texture(load(path) if path != "" else null)


# --- Import tab: a downloaded folder -> credited, converted, ready to place ----------------

const LICENSES := ["CC-BY-SA 3.0 / GPL 3.0 (LPC)", "CC0", "CC-BY 3.0", "CC-BY 4.0", "CC-BY-SA 3.0", "CC-BY-SA 4.0",
	"OGA-BY 3.0", "GPL 3.0", "Other (type it below)"]
const KINDS := [["Let it guess", ""], ["Floor and wall textures (tileset)", "tiles"], ["Props (objects, furniture)", "props"],
	["Characters (LPC sheets)", "character"], ["Item icons", "icons"], ["Music", "music"], ["Sound effects", "sfx"]]


func _build_import_tab() -> void:
	var v := VBoxContainer.new()
	v.name = "Import"
	var sc := ScrollContainer.new()
	sc.name = "Import"
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(v)
	tabs.add_child(sc)
	var intro := Label.new()
	intro.text = "Works with no other software. (Optional: ffmpeg converts FLAC music and shrinks sound effects.)\n1. Download a pack (OpenGameArt, LPC, itch.io) and unzip it.\n2. Choose the folder.\n3. Say who made it and the license (check its page or readme).\n4. Import. New art shows up in the Props and Paint tabs."
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.add_theme_font_size_override("font_size", 11)
	v.add_child(intro)
	var pick := Button.new()
	pick.text = "Choose downloaded folder..."
	pick.pressed.connect(_choose_import_dir)
	v.add_child(pick)
	_imp["folder"] = _field_label(v, "(no folder yet)")
	_imp["name"] = _field(v, "Pack name", "e.g. lpc_castle")
	_imp["authors"] = _field(v, "Made by (comma-separated)", "e.g. Lanea Zimmerman (Sharm)")
	var lic := OptionButton.new()
	for t in LICENSES:
		lic.add_item(t)
	_label(v, "License")
	v.add_child(lic)
	_imp["license"] = lic
	_imp["license_other"] = _field(v, "", "only for Other")
	_imp["source"] = _field(v, "Where you got it (web address)", "https://opengameart.org/content/...")
	var kind := OptionButton.new()
	for k in KINDS:
		kind.add_item(k[0])
	_label(v, "What's in it")
	v.add_child(kind)
	_imp["kind"] = kind
	var go := Button.new()
	go.text = "Import"
	go.pressed.connect(_run_import)
	v.add_child(go)
	var again := Button.new()
	again.text = "Re-run every pack in import/"
	again.pressed.connect(func(): _run_importer([]))
	v.add_child(again)
	_label(v, "Credits and readme found in the folder:")
	var notes := TextEdit.new()
	notes.editable = false
	notes.custom_minimum_size.y = 110
	notes.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	v.add_child(notes)
	_imp["notes"] = notes
	_label(v, "Result:")
	var lg := TextEdit.new()
	lg.editable = false
	lg.custom_minimum_size.y = 140
	v.add_child(lg)
	_imp["log"] = lg


func _label(parent: Control, text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 11)
	parent.add_child(l)
	return l


func _field_label(parent: Control, text: String) -> Label:
	var l := _label(parent, text)
	l.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	l.modulate = Color(1, 1, 1, 0.7)
	return l


func _field(parent: Control, label: String, hint: String) -> LineEdit:
	if label != "":
		_label(parent, label)
	var e := LineEdit.new()
	e.placeholder_text = hint
	parent.add_child(e)
	return e


func _choose_import_dir() -> void:
	var fd := EditorFileDialog.new()
	fd.file_mode = EditorFileDialog.FILE_MODE_OPEN_DIR
	fd.access = EditorFileDialog.ACCESS_FILESYSTEM
	fd.title = "Choose the unzipped pack folder"
	fd.dir_selected.connect(func(path): _set_import_dir(path); fd.queue_free())
	fd.canceled.connect(fd.queue_free)
	EditorInterface.get_base_control().add_child(fd)
	fd.popup_file_dialog()


func _set_import_dir(path: String) -> void:
	_imp["dir"] = path
	_imp["folder"].text = path
	_imp["name"].text = path.get_file().to_snake_case().replace("-", "_").replace(" ", "_")
	# show any credits/readme text, and pre-fill what we can
	var text := ""
	for f in _files_any(path, 2):
		var low: String = str(f).get_file().to_lower()
		if low.begins_with("credit") or low.begins_with("licen") or low.begins_with("readme") or low.begins_with("attribution") or low.begins_with("authors"):
			text += "== " + f.get_file() + " ==\n" + FileAccess.get_file_as_string(f).left(1500) + "\n\n"
	_imp["notes"].text = text if text != "" else "(none found: check the download page for the author and license)"
	var flat := text.to_lower().replace("-", "").replace(" ", "")
	for i in LICENSES.size():
		var key := str(LICENSES[i]).split(" (")[0].split(" / ")[0].to_lower().replace("-", "").replace(" ", "")
		if key != "other" and key in flat and (not "(LPC)" in str(LICENSES[i]) or "gpl" in flat):
			_imp["license"].select(i)
			break
	var old := path.path_join("pack.json")
	if FileAccess.file_exists(old):
		var d = JSON.parse_string(FileAccess.get_file_as_string(old))
		if d is Dictionary:
			_imp["authors"].text = ", ".join(d.get("authors", []))
			_imp["source"].text = str(d.get("source", ""))


func _files_any(dir: String, depth: int) -> Array:
	var out: Array = []
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		out.append(dir.path_join(f))
	if depth > 0:
		for sub in d.get_directories():
			out.append_array(_files_any(dir.path_join(sub), depth - 1))
	return out


func _run_import() -> void:
	var src := str(_imp.get("dir", ""))
	var nm: String = _imp["name"].text.strip_edges().to_snake_case()
	var authors: Array = Array(_imp["authors"].text.split(",", false)).map(func(a): return a.strip_edges())
	var lic_i: int = _imp["license"].selected
	var lic: String = _imp["license_other"].text.strip_edges() if lic_i == LICENSES.size() - 1 else str(LICENSES[lic_i]).replace(" (LPC)", "")
	if src == "" or nm == "":
		_popup("Choose the pack folder first.")
		return
	if authors.is_empty() or lic == "":
		_popup("Fill in who made it and the license. It goes on the Credits screen, and the game's data check won't pass without it.")
		return
	var dest := ProjectSettings.globalize_path("res://import").path_join(nm)
	if src.simplify_path() != dest.simplify_path():
		_copy_dir(src, dest)
	var meta := {}
	if FileAccess.file_exists(dest.path_join("pack.json")):
		var d = JSON.parse_string(FileAccess.get_file_as_string(dest.path_join("pack.json")))
		if d is Dictionary:
			meta = d
	meta["authors"] = authors
	meta["license"] = lic
	meta["source"] = _imp["source"].text.strip_edges()
	var kind: String = KINDS[_imp["kind"].selected][1]
	if kind != "":
		meta["kinds"] = {"*": kind}
	elif meta.has("kinds") and meta["kinds"].get("*", "") != "":
		meta["kinds"].erase("*")
	var f := FileAccess.open(dest.path_join("pack.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(meta, "\t"))
	f.close()
	await _run_importer(["--pack", nm])


func _copy_dir(from: String, to: String) -> void:
	DirAccess.make_dir_recursive_absolute(to)
	var d := DirAccess.open(from)
	if d == null:
		return
	for f in d.get_files():
		d.copy(from.path_join(f), to.path_join(f))
	for sub in d.get_directories():
		_copy_dir(from.path_join(sub), to.path_join(sub))


## Runs the importer (tools/asset_importer.gd) right here in the editor, then rescans the project.
func _run_importer(extra: Array) -> void:
	var lg: TextEdit = _imp["log"]
	lg.text = "Importing..."
	await get_tree().process_frame   # let the panel redraw before the work starts
	var only := str(extra[1]) if extra.size() >= 2 and extra[0] == "--pack" else ""
	lg.text = AssetImporter.new().run(only)
	EditorInterface.get_resource_filesystem().scan()
