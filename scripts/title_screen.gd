extends Control
## Title: Continue (latest save), New game, Load, Settings, Credits, Quit.
## Test runs (--smoke / --shot) skip straight to the game.

const GAME := "res://scenes/main.tscn"

var _load: SaveLoadDialog
var _settings: SettingsDialog
var _credits: CreditsScreen
var _adv: OptionButton
var _adv_ids: Array = []   # option index -> adventures.json id ("" = main story)


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if PackCli.wants(args):   # headless pack export/import/test (scripts/pack_cli.gd)
		_pack_cli.call_deferred(args)
		return
	var title_shot := "--shot" in args and "title" in args   # -- --shot title: screenshot this screen
	if not title_shot and ("--smoke" in args or "--shot" in args or "--isle-test" in args or "--fitd-test" in args or "--adventure" in args):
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
	# adventure picker: the main story (start.json) first, then adventures.json entries, each with its ruleset
	_adv = OptionButton.new()
	_adv.custom_minimum_size.x = 220
	_adv.add_theme_font_size_override("font_size", 12)
	_adv_ids = [""]
	_adv.add_item("Main story  [%s]" % Ruleset.name_for(Rules.ruleset_id_for("")))
	for a in adv_ids:
		var ad: Dictionary = advs[a]
		_adv_ids.append(str(a))
		_adv.add_item("%s  [%s]" % [str(ad.get("name", a)), Ruleset.name_for(Rules.ruleset_id_for(str(ad.get("ruleset", ""))))])
	_adv.select(0)
	_adv.visible = not adv_ids.is_empty()
	col.add_child(_adv)
	UIKit.button(col, "New game", func(): _new_game(str(_adv_ids[_adv.selected])), 220)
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
	if title_shot:
		_shot()


func _pack_cli(args: PackedStringArray) -> void:
	await get_tree().process_frame
	get_tree().quit(PackCli.run(args))


func _shot() -> void:
	for i in 10:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://screenshot.png")
	print("[shot] title saved")
	get_tree().quit()


func _new_game(adv: String) -> void:
	GameState.next_adventure = adv
	var advs := GameState.load_json("res://data/adventures.json")
	Rules.use_ruleset(str(advs.get(adv, {}).get("ruleset", "")) if adv != "" else "")   # its creator
	var creator := Rules.ruleset.ui_path("creator")
	get_tree().change_scene_to_file(creator if creator != "" else GAME)   # no creator: the ruleset's start party


func _start(slot: String) -> void:
	GameState.reset()
	GameState.pending_load = slot
	get_tree().change_scene_to_file(GAME)
