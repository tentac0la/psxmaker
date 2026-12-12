@tool
extends HBoxContainer
## The PSX Room buttons in the 3D toolbar: "▶ Playtest this room" (Alt+F6) and "⇪ Export".
## Playtest runs scenes/main.tscn with "-- --adventure <a> --room <open room> --spawn <s>" (scripts/main.gd
## skips title, creator and intro and uses a default party). The adventure is the one whose adventures.json
## "rooms" lists the room; a small popup asks only when several do (or to pick a spawn when there are several).
## Export runs Godot's exporter (export_presets.cfg) in a background process into build/<preset>/. Export
## templates must be installed (Editor > Manage Export Templates). "Starting in this room" writes
## res://test_start.json into that build only (scripts/title_screen.gd reads it) and removes it afterwards.

const PRESETS := "res://export_presets.cfg"
const TEST_START := "res://test_start.json"
const OUT_FILES := {"Web": "index.html", "Android": "%s.apk", "Windows Desktop": "%s.exe", "Linux": "%s.x86_64"}

var _play: Button
var _export: Button
var _dialog: ConfirmationDialog
var _adv_pick: OptionButton
var _spawn_pick: OptionButton
var _exp_dialog: ConfirmationDialog
var _preset_pick: OptionButton
var _in_room: CheckBox
var _exp_log: Label


func _ready() -> void:
	_play = Button.new()
	_play.text = "▶ Playtest this room"
	_play.tooltip_text = "Play the open room with the adventure that lists it, skipping title and creator (Alt+F6)"
	_play.flat = true
	_play.pressed.connect(playtest_open_room)
	add_child(_play)
	_export = Button.new()
	_export.text = "⇪ Export"
	_export.tooltip_text = "Export the game with a preset from export_presets.cfg into build/<preset>/"
	_export.flat = true
	_export.pressed.connect(open_export)
	add_child(_export)


func _shortcut_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F6 and event.alt_pressed:
		playtest_open_room()
		get_viewport().set_input_as_handled()


## Room id of the scene open in the editor, or "" when it isn't a room.
static func open_room() -> String:
	var root := EditorInterface.get_edited_scene_root()
	if root == null or not root is Room:
		return ""
	return root.scene_file_path.get_file().get_basename()


## The command line for a playtest: user args after "--".
static func playtest_args(room: String, spawn: String, adventure: String) -> String:
	var a := "-- --room %s --spawn %s" % [room, spawn]
	if adventure != "":
		a = "-- --adventure %s --room %s --spawn %s" % [adventure, room, spawn]
	return a


func playtest_open_room() -> void:
	var room := open_room()
	if room == "":
		_say("Open a room scene (rooms/*.tscn) first.")
		return
	var advs := GameData.adventures_with_room(room)
	var spawns := GameData.room_spawns(room)
	if advs.size() <= 1 and spawns.size() <= 1:
		_run(room, spawns[0], advs[0] if advs.size() == 1 else "")
		return
	if _dialog == null:
		_dialog = ConfirmationDialog.new()
		_dialog.title = "Playtest this room"
		_dialog.ok_button_text = "▶ Play"
		var v := VBoxContainer.new()
		_dialog.add_child(v)
		var l1 := Label.new()
		l1.text = "Adventure"
		v.add_child(l1)
		_adv_pick = OptionButton.new()
		v.add_child(_adv_pick)
		var l2 := Label.new()
		l2.text = "Start at spawn"
		v.add_child(l2)
		_spawn_pick = OptionButton.new()
		v.add_child(_spawn_pick)
		_dialog.confirmed.connect(func():
			_run(open_room(), _spawn_pick.get_item_text(_spawn_pick.selected),
				_adv_pick.get_item_text(_adv_pick.selected) if _adv_pick.item_count > 0 and _adv_pick.visible else ""))
		EditorInterface.get_base_control().add_child(_dialog)
	_adv_pick.clear()
	for a in advs:
		_adv_pick.add_item(a)
	_adv_pick.visible = not advs.is_empty()
	_spawn_pick.clear()
	for s in spawns:
		_spawn_pick.add_item(s)
	_dialog.popup_centered(Vector2i(320, 0))


func _run(room: String, spawn: String, adventure: String) -> void:
	if EditorInterface.get_edited_scene_root() and EditorInterface.get_edited_scene_root().scene_file_path != "":
		EditorInterface.save_scene()
	var key := "editor/run/main_run_args"
	var old := str(ProjectSettings.get_setting(key, ""))
	ProjectSettings.set_setting(key, playtest_args(room, spawn, adventure))
	EditorInterface.play_custom_scene("res://scenes/main.tscn")
	await get_tree().create_timer(3.0).timeout
	ProjectSettings.set_setting(key, old)


# --- Export -----------------------------------------------------------------------------------

## Preset names in export_presets.cfg, in order.
static func preset_names() -> PackedStringArray:
	var out := PackedStringArray()
	var cf := ConfigFile.new()
	if cf.load(PRESETS) != OK:
		return out
	for s in cf.get_sections():
		if s.begins_with("preset.") and not s.ends_with(".options"):
			out.append(str(cf.get_value(s, "name", s)))
	return out


## Where a preset's build goes: build/<preset slug>/<file>.
static func out_path(preset: String) -> String:
	var game := AssetImporter.slug(str(ProjectSettings.get_setting("application/config/name", "game")))
	var f := str(OUT_FILES.get(preset, "%s"))
	if "%s" in f:
		f = f % game
	return "build/%s/%s" % [AssetImporter.slug(preset), f]


func open_export() -> void:
	if _exp_dialog == null:
		_exp_dialog = ConfirmationDialog.new()
		_exp_dialog.title = "Export"
		_exp_dialog.ok_button_text = "⇪ Export"
		var v := VBoxContainer.new()
		_exp_dialog.add_child(v)
		_preset_pick = OptionButton.new()
		v.add_child(_preset_pick)
		_in_room = CheckBox.new()
		_in_room.text = "Export test build starting in this room"
		v.add_child(_in_room)
		_exp_log = Label.new()
		_exp_log.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_exp_log.custom_minimum_size = Vector2(380, 60)
		v.add_child(_exp_log)
		_exp_dialog.get_ok_button().pressed.connect(func(): export_build(_preset_pick.get_item_text(_preset_pick.selected), _in_room.button_pressed))
		_exp_dialog.dialog_hide_on_ok = false
		EditorInterface.get_base_control().add_child(_exp_dialog)
	_preset_pick.clear()
	for n in preset_names():
		_preset_pick.add_item(n)
	var room := open_room()
	_in_room.disabled = room == ""
	_in_room.button_pressed = false
	_in_room.text = "Export test build starting in this room (%s)" % room if room != "" else "Export test build starting in this room (open a room first)"
	_exp_log.text = "Needs Godot export templates (Editor > Manage Export Templates).\nOutput: build/<preset>/"
	_exp_dialog.popup_centered()


## Exports `preset` into build/<preset>/ in a separate headless Godot. Returns the process exit code.
func export_build(preset: String, start_in_room: bool) -> int:
	if preset == "":
		return -1
	var room := open_room()
	if start_in_room and room != "":
		var advs := GameData.adventures_with_room(room)
		var f := FileAccess.open(TEST_START, FileAccess.WRITE)
		f.store_string(JSON.stringify({"adventure": advs[0] if not advs.is_empty() else "", "room": room, "spawn": GameData.room_spawns(room)[0]}, "\t"))
		f.close()
	var out := out_path(preset)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + out.get_base_dir()))
	if _exp_log:
		_exp_log.text = "Exporting %s to %s ..." % [preset, out]
	await get_tree().process_frame
	var log: Array = []
	var code := OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--export-release", preset, out], log, true)
	if FileAccess.file_exists(TEST_START):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_START))
	var msg := ("Exported %s to %s" % [preset, out]) if code == 0 else ("Export failed (%d). Are the export templates installed? %s" % [code, str(log).right(300)])
	print("[PSX Room] ", msg)
	if _exp_log:
		_exp_log.text = msg
	return code


func _say(text: String) -> void:
	var d := AcceptDialog.new()
	d.dialog_text = text
	d.title = "PSX Room"
	EditorInterface.get_base_control().add_child(d)
	d.confirmed.connect(d.queue_free)
	d.popup_centered()
