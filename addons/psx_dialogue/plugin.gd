@tool
extends EditorPlugin
## Adds a "Story" screen next to 2D / 3D / Script: Dialogue, Cutscenes, Quests, Adventures, Campaigns, Systems and Abilities editors.

const Dialogue := preload("res://addons/psx_dialogue/dialogue_editor.gd")
const Cutscenes := preload("res://addons/psx_dialogue/cutscene_editor.gd")
const Quests := preload("res://addons/psx_dialogue/quest_editor.gd")
const Adventures := preload("res://addons/psx_dialogue/adventure_editor.gd")
const Systems := preload("res://addons/psx_dialogue/system_editor.gd")
const Campaigns := preload("res://addons/psx_dialogue/campaign_editor.gd")
const Abilities := preload("res://addons/psx_dialogue/ability_editor.gd")
const Events := preload("res://addons/psx_dialogue/event_editor.gd")
const StagedQuests := preload("res://addons/psx_dialogue/staged_quest_editor.gd")
const CampaignGenEd := preload("res://addons/psx_dialogue/campaign_gen_editor.gd")
const DbTabs := preload("res://addons/psx_dialogue/db_tabs.gd")

var panel: TabContainer
var root: VBoxContainer   # tab buttons (wrapping, grouped) above `panel`, whose own tab strip is hidden (L1)
var dialogue: Control
var cutscenes: Control
var quests: Control
var adventures: Control
var systems: Control
var campaigns: Control
var abilities: Control
var events: Control
var staged_quests: Control
var generator: Control   # Story > Generator (campaign_gen_editor.gd)
var db_tabs: Array = []   # Units, Items, Statuses, Shops, Classes, Animations (db_editor.gd)


func _enter_tree() -> void:
	panel = TabContainer.new()
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dialogue = Dialogue.new()
	dialogue.name = "Dialogue"
	cutscenes = Cutscenes.new()
	cutscenes.name = "Cutscenes"
	quests = Quests.new()
	quests.name = "Flag quests"
	adventures = Adventures.new()
	adventures.name = "Adventures"
	systems = Systems.new()
	systems.name = "Systems"
	campaigns = Campaigns.new()
	campaigns.name = "Campaigns"
	abilities = Abilities.new()
	abilities.name = "Abilities"
	events = Events.new()
	events.name = "Events"
	staged_quests = StagedQuests.new()
	staged_quests.name = "Quests"
	generator = CampaignGenEd.new()
	generator.name = "Generator"
	db_tabs = DbTabs.make_all(self)
	for ed in [dialogue, cutscenes, quests, adventures, systems, campaigns, abilities, events, staged_quests, generator] + db_tabs:
		ed.plugin = self
		panel.add_child(ed)
	root = VBoxContainer.new()
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(_tab_buttons())
	panel.tabs_visible = false
	root.add_child(panel)
	EditorInterface.get_editor_main_screen().add_child(root)
	_make_visible(false)
	if OS.get_environment("PSX_OPEN_DIALOGUE") != "":   # screenshots/docs
		_open_for_shot.call_deferred(OS.get_environment("PSX_OPEN_DIALOGUE"))
	if "--psx-dialogue-selftest" in OS.get_cmdline_user_args():
		_selftest.call_deferred()
	if "--psx-system-selftest" in OS.get_cmdline_user_args():
		_system_selftest.call_deferred()
	if "--psx-campaign-selftest" in OS.get_cmdline_user_args():
		_campaign_selftest.call_deferred()


## The tab strip had 16 tabs in one row and scrolled off at narrow widths. This wraps them over as many
## rows as needed, in three labelled groups. Tab order (and so panel.current_tab indices) is unchanged.
func _tab_buttons() -> Control:
	var flow := HFlowContainer.new()
	var group := ButtonGroup.new()
	var buttons := {}
	var sections := [
		["Story", [dialogue, cutscenes, events, staged_quests, quests, adventures, campaigns, generator]],
		["Rules", [systems, abilities]],
		["Database", db_tabs],
	]
	for sec in sections:
		var l := Label.new()
		l.text = "  %s:" % sec[0]
		l.modulate = Color(1, 1, 1, 0.6)
		flow.add_child(l)
		for ed in sec[1]:
			var b := Button.new()
			b.text = str(ed.name)
			b.toggle_mode = true
			b.button_group = group
			b.pressed.connect(func(): panel.current_tab = panel.get_tab_idx_from_control(ed))
			flow.add_child(b)
			buttons[ed] = b
	var sync := func(_i = 0):
		var cur := panel.get_current_tab_control()
		for ed in buttons:   # set every button: set_pressed_no_signal skips the ButtonGroup's unpressing
			buttons[ed].set_pressed_no_signal(ed == cur)
	panel.tab_changed.connect(sync)
	sync.call_deferred()
	return flow


func _exit_tree() -> void:
	if root:
		root.queue_free()


func _has_main_screen() -> bool:
	return true


func _make_visible(visible: bool) -> void:
	if panel:
		root.visible = visible
		if visible:
			for ed in [dialogue, cutscenes, quests, adventures, systems, campaigns, abilities, events, staged_quests, generator] + db_tabs:
				ed.refresh_files()


func _get_plugin_name() -> String:
	return "Story"


func _get_plugin_icon() -> Texture2D:
	return EditorInterface.get_editor_theme().get_icon("RichTextLabel", "EditorIcons")


## PSX_OPEN_DIALOGUE="lieutenant:first" (dialogue), "cutscene:watchpost_intro", "quest:toll_road"
func _open_for_shot(spec: String) -> void:
	await get_tree().create_timer(6.0).timeout
	EditorInterface.set_main_screen_editor("Story")
	var bits := spec.split(":")
	match bits[0]:
		"cutscene":
			panel.current_tab = 1
			cutscenes.open_file(bits[1])
		"quest":
			panel.current_tab = 2
			quests.sel = bits[1]
			quests.refresh_files()
		"system":
			panel.current_tab = 4
			systems.open_system(bits[1])
		"ability":   # "ability:<system id or 5e>:<ability id>"
			show_ability("" if bits[1] == "5e" else bits[1], bits[2] if bits.size() > 2 else "")
		"tab":   # "tab:<Tab name>[:<entry id>]" (Events, Units, Items, Statuses, Shops, Classes, Animations)
			var t: Control = panel.get_node_or_null(bits[1])
			if t:
				panel.current_tab = panel.get_tab_idx_from_control(t)
				if bits.size() > 2 and t.has_method("open_entry"):
					t.open_entry("", bits[2])
				elif bits.size() > 2 and t.has_method("_open"):
					t._open(bits[2])
		"adventure":
			panel.current_tab = 3
			adventures.sel = bits[1]
			adventures.refresh_files()
		_:
			dialogue.open_file(bits[0])
			if bits.size() > 1:
				dialogue.select_line(bits[1])


## Story > Abilities with one ability open (the Systems form's "Edit in Story > Abilities").
func show_system(id: String) -> void:
	panel.current_tab = panel.get_tab_idx_from_control(systems)
	systems.open_system(id)


func show_ability(src: String, id: String) -> void:
	panel.current_tab = panel.get_tab_idx_from_control(abilities)
	abilities.open_ability(src, id)


func _selftest() -> void:
	# Test in game: launches land in the owning adventure + room (PlaytestLaunch), not the 5e demo
	var pl_cut := PlaytestLaunch.args_for(PlaytestLaunch.candidates("heist_cat_watch")[0], "--cutscene heist_cat_watch")
	var pl_talk := PlaytestLaunch.args_for(PlaytestLaunch.candidates("merchant")[0], "--talk merchant")
	var pl_ok := pl_cut.begins_with("-- --adventure mouse_heist --room ") and pl_talk == "-- --room room_a --spawn start --talk merchant"
	print("[dlg-selftest] playtest launch: %s (%s | %s)" % ["PASS" if pl_ok else "FAIL", pl_cut, pl_talk])
	await dialogue.selftest_steps()
	# cutscenes: make one, add steps, reorder, save, read back
	await get_tree().create_timer(0.5).timeout
	cutscenes.refresh_files()
	cutscenes._new_name.text = "selftest_scene"
	cutscenes._new_file()
	cutscenes._add_step("camera")
	cutscenes._add_step("move")
	cutscenes._move(-1)
	cutscenes._show_step()
	cutscenes.save()
	var cs := StoryBase.read_json("res://data/cutscenes/selftest_scene.json")
	print("[dlg-selftest] cutscene steps: ", cs.get("steps", []).map(func(s): return CutsceneEditorStatic.type_of(s)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path("res://data/cutscenes/selftest_scene.json"))
	# quests: make one, add a stage and a rule, save, read back, then remove it again
	var before := FileAccess.get_file_as_string("res://data/quests.json")
	quests.refresh_files()
	quests._new_name.text = "selftest_quest"
	quests._new_quest()
	quests.data["selftest_quest"]["auto"].append({"when": "room_c_cleared", "stage": 99})
	quests._show()
	quests.save()
	var q := StoryBase.read_json("res://data/quests.json")
	print("[dlg-selftest] quest saved: ", q.has("selftest_quest"), " stages ", q.get("selftest_quest", {}).get("stages", {}).keys(), " problems ", quests._problems.get_parsed_text().strip_edges())
	var f := FileAccess.open("res://data/quests.json", FileAccess.WRITE)
	f.store_string(before)
	f.close()
	get_tree().quit()


## godot --headless --editor --path . -- --psx-system-selftest
func _system_selftest() -> void:
	await get_tree().create_timer(0.5).timeout
	var fails: Array = systems.selftest()
	fails.append_array(abilities.selftest())
	fails.append_array(await events.selftest())
	var sq: String = staged_quests.selftest()
	if sq != "ok":
		fails.append("staged quests: " + sq)
	for t in db_tabs:
		fails.append_array(await t.selftest())
	print("[system-selftest] OK" if fails.is_empty() else "[system-selftest] FAIL: " + " | ".join(fails))
	get_tree().quit()


## godot --headless --editor --path . -- --psx-campaign-selftest: Story > Campaigns, then the Systems editor's
## rename record (in memory: nothing is written to data/systems).
func _campaign_selftest() -> void:
	await get_tree().create_timer(0.5).timeout
	var fails: Array = campaigns.selftest()
	systems.sid = ""
	systems.data = {"stats": [{"id": "grit"}], "resources": [{"id": "hp", "role": "hp"}, {"id": "edge"}]}
	systems.snap_ids()
	systems.data["resources"][1]["id"] = "nerve"
	systems.data["stats"][0]["id"] = "guts"
	var made: Array = systems.record_renames()
	if made.size() != 2:
		fails.append("rename record: %s" % str(made))
	systems.data["resources"][1]["id"] = "spirit"
	systems.record_renames()
	var ren: Array = systems.data.get("renames", [])
	if not ren.any(func(r): return r["kind"] == "resource" and r["from"] == "edge" and r["to"] == "spirit"):
		fails.append("rename chain not collapsed: %s" % str(ren))
	systems.data["resources"].remove_at(1)
	if not systems.record_renames().is_empty():
		fails.append("a deleted resource was recorded as a rename")
	var rs_old := {"edge": 2, "stats": {"grit": 3}}
	RulesetCustom.apply_renames(rs_old, ren)
	if not (int(rs_old.get("spirit", 0)) == 2 and not rs_old.has("edge") and int(rs_old["stats"].get("guts", 0)) == 3):
		fails.append("apply_renames: %s" % str(rs_old))
	print("[campaign-selftest] OK" if fails.is_empty() else "[campaign-selftest] FAIL: " + " | ".join(fails))
	get_tree().quit()
