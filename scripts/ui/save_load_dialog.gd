class_name SaveLoadDialog
extends CanvasLayer
## Slot picker. open("save") or open("load"); emits picked(slot) or closed.

signal picked(slot: String)
signal closed

var _mode := "load"
var _list: VBoxContainer
var _title: Label


func _ready() -> void:
	layer = 27
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	var col := UIKit.panel(self, Vector2(480, 340))
	_title = UIKit.title(col, "")
	_list = VBoxContainer.new()
	col.add_child(_list)
	UIKit.button(col, "Back", func(): visible = false; closed.emit())


func open(mode: String) -> void:
	_mode = mode
	_title.text = "Save game" if mode == "save" else "Load game"
	for c in _list.get_children():
		c.queue_free()
	var existing := {}
	for s in GameState.list_saves():
		existing[s["slot"]] = s["meta"]
	var slots: Array = GameState.SLOTS.duplicate()
	if mode == "load":
		slots = ["auto", "quick"] + slots + (["legacy"] if existing.has("legacy") else [])
	for slot in slots:
		var meta: Dictionary = existing.get(slot, {})
		var b := UIKit.button(_list, UIKit.slot_label(slot, meta), _pick.bind(slot))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.disabled = mode == "load" and meta.is_empty()
	visible = true


func _pick(slot: String) -> void:
	visible = false
	picked.emit(slot)


func _unhandled_input(event: InputEvent) -> void:
	if visible and (event.is_action_pressed("menu") or event.is_action_pressed("cancel")):
		visible = false
		closed.emit()
		get_viewport().set_input_as_handled()
