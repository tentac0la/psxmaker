extends Control
## Title: Continue (latest save), New game, Load, Settings, Credits, Quit.
## Test runs (--smoke / --shot) skip straight to the game.

const GAME := "res://scenes/main.tscn"

var _load: SaveLoadDialog
var _settings: SettingsDialog
var _credits: CreditsScreen
var _adv: OptionButton
var _adv_ids: Array = []   # option index -> adventures.json id ("" = main story)
var _camp: OptionButton
var _camp_ids: Array = []  # option index -> campaigns.json id
var _camp_blurb: Label
var _camp_cont: Button


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if PackCli.wants(args):   # headless pack export/import/test (scripts/pack_cli.gd)
		_pack_cli.call_deferred(args)
		return
	if WorldgenCli.wants(args) and not "--worldgen-test" in args:   # headless campaign generator (scripts/worldgen/worldgen_cli.gd)
		_worldgen_cli.call_deferred(args)
		return
	if FileAccess.file_exists("res://test_start.json") and not "--smoke" in args:   # a test build from PSX Room > Export
		var ts = JSON.parse_string(FileAccess.get_file_as_string("res://test_start.json"))
		if ts is Dictionary and str(ts.get("room", "")) != "":
			if str(ts.get("adventure", "")) != "":
				GameState.reset(str(ts["adventure"]))
			GameState.current_room = str(ts["room"])
			GameState.start_spawn = str(ts.get("spawn", "start"))
			GameState.skip_intro = true
			get_tree().change_scene_to_file.call_deferred(GAME)
			return
	var title_shot := "--shot" in args and "title" in args   # -- --shot title: screenshot this screen
	if not title_shot and ("--smoke" in args or "--shot" in args or "--isle-test" in args or "--fitd-test" in args or "--adventure" in args or "--campaign" in args or "--campaign-test" in args or "--room" in args or "--event" in args or "--event-test" in args or "--worldgen-test" in args or "--cutscene" in args or "--talk" in args or "--dialogue" in args):
		get_tree().change_scene_to_file.call_deferred(GAME)
		return
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color("#0c0c14")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg_mat := ShaderMaterial.new()
	bg_mat.shader = load("res://shaders/ps2_bg.gdshader")   # PS2-style drifting haze and light pillars
	bg.material = bg_mat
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
	var advs := GameState.adventures()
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
	# the picked adventure's set-up in a line or three (adventures.json "desc")
	var blurb := UIKit.label(col, "", 11)
	blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	blurb.custom_minimum_size = Vector2(360, 0)
	blurb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	blurb.add_theme_color_override("font_color", Color("#c8c0a8"))
	var show_blurb := func(i: int) -> void:
		var aid := str(_adv_ids[i])
		blurb.text = str(advs.get(aid, {}).get("desc", "")) if aid != "" else ""
		blurb.visible = blurb.text != ""
	_adv.item_selected.connect(show_blurb)
	show_blurb.call(0)
	UIKit.button(col, "New game", func(): _new_game(str(_adv_ids[_adv.selected])), 220)
	_campaigns_ui(col)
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
	if GameState.show_credits_next and GameState.credits_music != "":
		Audio.music(GameState.credits_music)
	else:
		Audio.menu_music("explore")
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


func _worldgen_cli(args: PackedStringArray) -> void:
	await get_tree().process_frame
	get_tree().quit(WorldgenCli.run(args))


func _shot() -> void:
	for i in 10:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://screenshot.png")
	print("[shot] title saved")
	get_tree().quit()


## Campaigns (data/campaigns.json): a picker with the blurb and chapter count, New campaign and Continue campaign.
func _campaigns_ui(col: VBoxContainer) -> void:
	var camps := Campaign.table()
	if camps.is_empty():
		return
	col.add_child(HSeparator.new())
	UIKit.label(col, "Campaigns", 12)
	_camp = OptionButton.new()
	_camp.custom_minimum_size.x = 220
	_camp.add_theme_font_size_override("font_size", 12)
	_camp_ids = []
	for cid in camps:
		_camp_ids.append(cid)
		_camp.add_item("%s  (%d chapters)" % [str(camps[cid].get("name", cid)), Campaign.chapters(camps[cid]).size()])
	col.add_child(_camp)
	_camp_blurb = UIKit.label(col, "", 11)
	_camp_blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_camp_blurb.custom_minimum_size.x = 220
	var row := HBoxContainer.new()
	col.add_child(row)
	UIKit.button(row, "New campaign", func(): _new_campaign(str(_camp_ids[_camp.selected])), 108)
	var cont_cb := func():
		var s := campaign_slot(str(_camp_ids[_camp.selected]))
		if s != "":
			_start(s)
	_camp_cont = UIKit.button(row, "Continue", cont_cb, 108)
	_camp.item_selected.connect(func(_i): _show_campaign())
	_camp.select(0)
	_show_campaign()
	col.add_child(HSeparator.new())


func _show_campaign() -> void:
	var cid := str(_camp_ids[_camp.selected])
	_camp_blurb.text = str(Campaign.get_campaign(cid).get("desc", ""))
	_camp_cont.disabled = campaign_slot(cid) == ""


## The newest save of campaign `cid` that hasn't reached its end, or "".
static func campaign_slot(cid: String) -> String:
	for s in GameState.list_saves():
		var m: Dictionary = s["meta"]
		if str(m.get("campaign", "")) == cid:
			var d = JSON.parse_string(FileAccess.get_file_as_string(GameState.slot_path(str(s["slot"]))))
			if d is Dictionary and not bool(d.get("campaign", {}).get("done", false)):
				return str(s["slot"])
	return ""


func _new_campaign(cid: String) -> void:
	_new_game(Campaign.start_of(Campaign.get_campaign(cid)))
	GameState.campaign = cid
	GameState.campaign_path = [GameState.next_adventure]


func _new_game(adv: String) -> void:
	GameState.clear_campaign()
	GameState.next_adventure = adv
	GameState.adventure = ""   # else the creator reads the last-played adventure's system (Cairn after a Cairn run)
	var advs := GameState.adventures()
	Rules.use_ruleset(str(advs.get(adv, {}).get("ruleset", "")) if adv != "" else "")   # its creator
	var creator := Rules.ruleset.ui_path("creator")
	if adv != "" and str(advs.get(adv, {}).get("player", "")) != "":   # a pregenerated protagonist: no creator
		GameState.reset(adv)
		creator = ""
	get_tree().change_scene_to_file(creator if creator != "" else GAME)   # no creator: the ruleset's start party


func _start(slot: String) -> void:
	GameState.clear_campaign()
	GameState.reset()
	GameState.pending_load = slot
	get_tree().change_scene_to_file(GAME)
