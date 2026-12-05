extends Control
## Title: Continue (latest save), New game, Load, Settings, Credits, Quit.
## Test runs (--smoke / --shot) skip straight to the game.

const GAME := "res://scenes/main.tscn"

var _load: SaveLoadDialog
var _settings: SettingsDialog
var _credits: CreditsScreen


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if "--smoke" in args or "--shot" in args or "--isle-test" in args or "--adventure" in args:
		get_tree().change_scene_to_file.call_deferred(GAME)
		return
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color("#0c0c14")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	center.add_child(col)
	var t := UIKit.title(col, "PSX TACTICS", 44)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var sub := UIKit.label(col, "[PLACEHOLDER] working title", 12)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(Control.new())
	var latest := GameState.latest_slot()
	var cont := UIKit.button(col, "Continue", func(): _start(latest), 220)
	cont.disabled = latest == ""
	var advs := GameState.load_json("res://data/adventures.json")
	var adv_ids: Array = advs.keys().filter(func(k): return not str(k).begins_with("_"))
	if adv_ids.is_empty():
		UIKit.button(col, "New game", func(): _new_game(""), 220)
	else:   # one button per adventure (adventures.json), plus the main story (start.json)
		UIKit.button(col, "New game", func(): _new_game(""), 220)
		for a in adv_ids:
			UIKit.button(col, "New: " + str(advs[a].get("name", a)), func(): _new_game(str(a)), 220)
	UIKit.button(col, "Load", func(): _load.open("load"), 220).disabled = latest == ""
	UIKit.button(col, "Settings", func(): _settings.open(), 220)
	UIKit.button(col, "Credits", func(): _credits.open(), 220)
	UIKit.button(col, "Quit", func(): get_tree().quit(), 220)
	_load = SaveLoadDialog.new()
	add_child(_load)
	_load.picked.connect(_start)
	_settings = SettingsDialog.new()
	add_child(_settings)
	_credits = CreditsScreen.new()
	add_child(_credits)
	Audio.music("explore")
	if GameState.show_credits_next:
		GameState.show_credits_next = false
		_credits.open.call_deferred()
	if not cont.disabled:
		cont.grab_focus.call_deferred()


func _new_game(adv: String) -> void:
	GameState.next_adventure = adv
	get_tree().change_scene_to_file("res://scenes/character_creator.tscn")


func _start(slot: String) -> void:
	GameState.reset()
	GameState.pending_load = slot
	get_tree().change_scene_to_file(GAME)
