@tool
extends EditorPlugin
## Adds a "Dialogue" tab next to 2D / 3D / Script at the top of the editor.

const Editor := preload("res://addons/psx_dialogue/dialogue_editor.gd")

var panel: Control


func _enter_tree() -> void:
	panel = Editor.new()
	panel.plugin = self
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	EditorInterface.get_editor_main_screen().add_child(panel)
	_make_visible(false)
	if OS.get_environment("PSX_OPEN_DIALOGUE") != "":   # screenshots/docs
		_open_for_shot.call_deferred(OS.get_environment("PSX_OPEN_DIALOGUE"))
	if "--psx-dialogue-selftest" in OS.get_cmdline_user_args():
		panel.selftest.call_deferred()


func _exit_tree() -> void:
	if panel:
		panel.queue_free()


func _has_main_screen() -> bool:
	return true


func _make_visible(visible: bool) -> void:
	if panel:
		panel.visible = visible
		if visible:
			panel.refresh_files()


func _get_plugin_name() -> String:
	return "Dialogue"


func _get_plugin_icon() -> Texture2D:
	return EditorInterface.get_editor_theme().get_icon("RichTextLabel", "EditorIcons")


func _open_for_shot(spec: String) -> void:
	await get_tree().create_timer(6.0).timeout
	EditorInterface.set_main_screen_editor("Dialogue")
	var bits := spec.split(":")
	panel.open_file(bits[0])
	if bits.size() > 1:
		panel.select_line(bits[1])
