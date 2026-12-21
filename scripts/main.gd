extends Node
## Owns the low-res 3D viewport, the party, the current room, and mode switching:
## EXPLORE <-> DIALOGUE <-> COMBAT. Player input lives here; rules live in Combat/MoveRules.

enum Mode { EXPLORE, DIALOGUE, COMBAT, BUSY }

const ROOM_DIR := "res://rooms/%s.tscn"   # room id = scene file name
const LOW_RES := Vector2i(320, 240)
const TALK_RANGE := 2.5
const GATHER_RANGE := 6.0
const EXPLORE_ROUND_SECONDS := 6.0   # surfaces tick once per "round" outside combat too

var mode := Mode.BUSY
var busy := false            # a player action is resolving
var sneaking := false
var _post: ShaderMaterial
var smoke_test := false      # `-- --smoke`: AI plays the party, scripted run, then quits
var selected_ability := ""

var world: Node3D
var subviewport: SubViewport
var camera_rig: CameraRig
var path_preview: PathPreview
var hud: Hud
var pause_menu: PauseMenu
var shop_menu: ShopMenu
var party_menu: PartyMenu
var active_camp: CampScene   # set while the long-rest scene runs
var dev: DevOverlay
var cutscenes: CutscenePlayer
var events: EventRunner
var city: CityLife      # barks, cats, crime (scripts/city/)
var environment: Environment
var sun: DirectionalLight3D
var game_over: GameOverScreen
var combat: Combat
var room: Room
var party: Array = []
var leader_index := 0

var _pending_talk: Unit
var _queued_dialogue := ""
var _pending_open: Interactable
var _pending_help: Unit
const LOOT_RANGE := 1.6
var _gather_msg_cooldown := 0.0
var _follow_timer := 0.0
var _explore_round_timer := 0.0


func _ready() -> void:
	smoke_test = TestRunner.requested()
	_build_viewport()
	hud = Hud.new()
	add_child(hud)
	_setup_touch_ui()
	combat = Combat.new()
	combat.main = self
	add_child(combat)
	Dialogue.finished.connect(_on_dialogue_finished)
	Dialogue.event_triggered.connect(_on_dialogue_event)
	pause_menu = PauseMenu.new()
	pause_menu.main = self
	add_child(pause_menu)
	cutscenes = CutscenePlayer.new()
	cutscenes.main = self
	add_child(cutscenes)
	events = EventRunner.new()
	events.main = self
	add_child(events)
	city = CityLife.new()
	city.main = self
	add_child(city)
	Rules.flag_changed.connect(func(_f, _v): _check_condition_events.call_deferred())
	dev = DevOverlay.new()
	dev.main = self
	add_child(dev)
	shop_menu = ShopMenu.new()
	shop_menu.main = self
	add_child(shop_menu)
	party_menu = PartyMenu.new()
	add_child(party_menu)
	game_over = GameOverScreen.new()
	game_over.main = self
	add_child(game_over)
	GameState.inventory_changed.connect(_on_inventory_changed)
	GameState.approval_changed.connect(func(who, delta):
		var nm := str(GameState.units_db.get(who, {}).get("name", who.capitalize()))
		hud.post("%s %s (%+d)" % [nm, "approves" if delta > 0 else "disapproves", delta])
		if GameState.should_leave(who):
			_companion_leaves.call_deferred(who))
	GameState.quest_changed.connect(func(qid, stage):
		var q: Dictionary = GameState.quests_db.get(qid, {})
		var tag := "Quest complete" if stage == 99 else ("Quest failed" if stage == -1 else ("New quest" if stage == 1 else "Quest updated"))
		hud.post("%s: %s" % [tag, q.get("name", qid)]))
	GameState.quest_announce.connect(func(_qid, text): hud.post(text))
	Rules.flag_changed.connect(_on_faction_flag)
	var camp_at := OS.get_cmdline_user_args().find("--campaign")   # play a campaign: -- --campaign sampler [--chapter <adventure>]
	if camp_at >= 0 and camp_at + 1 < OS.get_cmdline_user_args().size() and GameState.pending_load == "":
		var ch_at := OS.get_cmdline_user_args().find("--chapter")
		GameState.start_campaign(OS.get_cmdline_user_args()[camp_at + 1], OS.get_cmdline_user_args()[ch_at + 1] if ch_at >= 0 and ch_at + 1 < OS.get_cmdline_user_args().size() else "")
	elif "--campaign-test" in OS.get_cmdline_user_args() and GameState.pending_load == "":
		GameState.start_campaign("sampler")
	var adv_at := OS.get_cmdline_user_args().find("--adventure")   # test an adventure: -- --adventure island
	if adv_at >= 0 and adv_at + 1 < OS.get_cmdline_user_args().size() and GameState.pending_load == "":
		GameState.reset(OS.get_cmdline_user_args()[adv_at + 1])
	var room_at := OS.get_cmdline_user_args().find("--room")   # playtest a room: -- --adventure a --room r [--spawn s]
	var playtest := room_at >= 0 and room_at + 1 < OS.get_cmdline_user_args().size() and GameState.pending_load == ""
	if playtest:
		GameState.current_room = OS.get_cmdline_user_args()[room_at + 1]
		var sp_at := OS.get_cmdline_user_args().find("--spawn")
		GameState.start_spawn = OS.get_cmdline_user_args()[sp_at + 1] if sp_at >= 0 and sp_at + 1 < OS.get_cmdline_user_args().size() else "start"
	_create_party()
	Settings.changed.connect(func(k): if k == "dither": _apply_dither())
	_apply_dither()
	if GameState.pending_load != "":
		var slot := GameState.pending_load
		GameState.pending_load = ""
		await load_saved_game(slot)
	else:
		await load_room(GameState.current_room, GameState.start_spawn)
		var testing_one := ["--cutscene", "--talk", "--dialogue", "--event"].any(func(f): return f in OS.get_cmdline_user_args())
		if not playtest and not testing_one and not GameState.skip_intro:   # editor Test buttons skip the intro card
			await _adventure_intro()
			if not smoke_test:
				await run_start_event()
		GameState.skip_intro = false
	var ev_at := OS.get_cmdline_user_args().find("--event")   # Events editor's Run from here: -- --event id [--event-from n]
	if ev_at >= 0 and ev_at + 1 < OS.get_cmdline_user_args().size():
		var from_at := OS.get_cmdline_user_args().find("--event-from")
		await get_tree().process_frame
		await events.run(OS.get_cmdline_user_args()[ev_at + 1], int(OS.get_cmdline_user_args()[from_at + 1]) if from_at >= 0 and from_at + 1 < OS.get_cmdline_user_args().size() else 0)
	var cut_at := OS.get_cmdline_user_args().find("--cutscene")   # Cutscene editor's Test button
	if cut_at >= 0 and cut_at + 1 < OS.get_cmdline_user_args().size():
		await cutscenes.play(OS.get_cmdline_user_args()[cut_at + 1])
	var talk_at := OS.get_cmdline_user_args().find("--talk")   # Dialogue editor's Test button (--dialogue = same)
	if talk_at < 0:
		talk_at = OS.get_cmdline_user_args().find("--dialogue")
	if talk_at >= 0 and talk_at + 1 < OS.get_cmdline_user_args().size():
		_queued_dialogue = OS.get_cmdline_user_args()[talk_at + 1]
	if tests.start(self):   # scripts/tests/runner.gd: --smoke and every --*-test flag
		pass
	elif "--shot" in OS.get_cmdline_user_args():
		var args := OS.get_cmdline_user_args()
		if "party" in args:
			pause_menu.open(PauseMenu.TAB_PARTY)
		elif "inventory" in args:
			pause_menu._sel_item = "ring_of_regen"
			pause_menu.open(PauseMenu.TAB_INVENTORY)
		elif "gameover" in args:
			game_over.show_screen()
		elif "shop" in args:
			shop_menu.open("traveling_merchant")
		elif "spells" in args:
			var sbd := SpellbookDialog.new()
			add_child(sbd)
			sbd.open(party.filter(func(pu): return pu.unit_id == "wizard")[0])
		elif "intro" in args:   # -- --adventure <id> --shot intro: the adventure's opening card
			var ad: Dictionary = GameState.adventures().get(GameState.adventure, {})
			chapter_card(str(ad.get("name", "")), str(ad.get("desc", "")), 30.0)
		elif "partymenu" in args:
			party_menu.open_menu(self)
		elif "rotate" in args:
			camera_rig.rotate_step(1)
			leader().follow_path(nav_path(leader().global_position, Vector3(2, 0, 2)))
		elif "camp" in args:
			room.get_units().map(func(u): u.faction = "neutral")   # let the camp start in room_a
			start_camp()
		elif "reveal" in args:   # -- --shot reveal: the reveal key held (usable things highlighted)
			reveal_toggled = true
		for arg in args:
			if arg.begins_with("room="):
				GameState.set_flag("seen_watchpost_intro")
				await load_room(arg.substr(5), "start")
				if "sneak" in args:
					set_sneaking(true)
				if "tower" in args:
					camera_rig.target = room.get_units()[0]
		for arg in args:   # -- --shot room=<id> at=x,z zoom=<size>: party moved to x,z, camera size set
			if arg.begins_with("at="):
				var xz := arg.substr(3).split(",")
				for i in party.size():
					party[i].global_position = _snap_to_nav(Vector3(float(xz[0]) + (i % 2) * 0.9, 0, float(xz[1]) + (i / 2) * 0.9))
			elif arg.begins_with("zoom="):
				camera_rig.max_size = maxf(camera_rig.max_size, float(arg.substr(5)))
				camera_rig.camera.size = float(arg.substr(5))
		if "clash" in args or "ult" in args:
			await load_room("room_b", "start")
			GameState.set_flag("lt_duel_accepted")
			var lt: Unit = room.get_units().filter(func(u): return u.unit_id == "bandit_lieutenant")[0]
			party[0].global_position = _snap_to_nav(lt.global_position + Vector3(-1.2, 0, 0))
			Rules.modules["clash"].run("lieutenant_duel", party[0], lt, self)
			await get_tree().create_timer(1.6 if "clash" in args else float(OS.get_environment("ULT_T") if OS.get_environment("ULT_T") != "" else "4.4"), true, false, true).timeout
			_screenshot("res://screenshot.png")
			get_tree().quit()
			return
		if "look" in args:   # test: two creator-made characters beside the party
			var kinds := ["elf", "dwarf", "tiefling", "dragonborn", "lizardfolk", "minotaur", "wolfkin", "halfling", "orc", "goblin"]
			for i in kinds.size():
				var look := Appearance.default_look()
				look["body_type"] = ["a", "b"][i % 2]
				Appearance.apply_species(look, kinds[i])
				var skins: Array = Appearance.species(kinds[i]).get("skin", [])
				if skins.size() > 1:
					look["colors"]["skin"] = skins[1]
				look["hair"] = ["afro", "curtains_long", "plain", "none"][i % 4]
				look["armor"] = ["leather", "none", "plate"][i % 3]
				look["colors"]["cloth1"] = ["#a02a2a", "#2a8a7a", "#6a3aa8"][i % 3]
				var t := Unit.new()
				t.setup("look_test", {"name": kinds[i], "hp": 10, "appearance": look})
				world.add_child(t)
				t.global_position = _snap_to_nav(leader().global_position + Vector3(1.0 + (i % 5) * 1.0, 0, -0.6 + (i / 5) * 1.3))
				t.snap_to_ground()
			camera_rig.camera.size = 7.0
			# imported LPC props and a textured floor patch
			var pids := ["dungeon_table", "dungeon_chair", "dungeon_barrel", "dungeon_chest", "survival_workbench", "survival_campfire_pit",
				"survival_tent", "lpc_objects_country_00", "lpc_objects_cabinets_06", "lpc_castle_props_castle_lightsources_01"]
			var x := -4.5
			for i in pids.size():
				var pr := PSXProp.new()
				pr.prop = pids[i]
				world.add_child(pr)
				var fw := PSXProp.footprint(pids[i]).x if PSXProp.style_of(pids[i]) != "model" else 1.2
				pr.global_position = _snap_to_nav(leader().global_position + Vector3(x + fw / 2.0, 0, 2.2))
				x += fw + 0.3
			if "turn" in args:
				camera_rig.rotate_step(1)
			for b in world.find_children("*", "PSXBlock", true, false):
				if b.size.y < 1.0 and b.size.x >= 6.0:
					b.texture = load("res://art/textures/lpc_castle_castlefloors/012.png")
		if "journal" in args:
			GameState.set_flag("quest_toll", 1)
			GameState.set_flag("quest_watch", 2)
			GameState.add_flag("approval_cleric", 3)
			GameState.add_flag("approval_wizard", -2)
			pause_menu.open(PauseMenu.TAB_JOURNAL)
		if "settings" in args:
			pause_menu.open(PauseMenu.TAB_SYSTEM)
			pause_menu._settings.open()
		if "lock" in args:
			_door_interact(room.get_doors()[0])
		if "levelup" in args:
			GameState.add_xp(900)
			pause_menu.open(PauseMenu.TAB_PARTY)
			await get_tree().process_frame
			pause_menu._level_dialog.open(party[0])
		if "combat" in args:   # -- --shot combat [--ability-menu radial|command]: a fight with the ability menu open
			GameState.set_flag("seen_watchpost_intro")
			await load_room("room_b", "start")
			room.get_units().map(func(u): u.faction = "enemy")   # the bandits here talk first; skip to the fight
			start_combat()
			for i in 1800:
				if combat.current and combat.current.faction == "party" and not combat.is_ai_controlled(combat.current) and not busy:
					break
				await get_tree().process_frame
			await get_tree().create_timer(0.5, false).timeout
			if hud.toggle_ability_menu():
				hud._radial._set_hover(0)
			elif hud._command:
				hud._command.open_first_list()
		if "check" in args:
			await load_room("room_b", "start")
			_talk(room.get_units().filter(func(u): return u.dialogue_id != "")[0])
		var frames := 260 if "camp" in args else 120
		for i in frames:
			await get_tree().process_frame
		_screenshot("res://screenshot.png")
		get_tree().quit()


# --- Setup ---------------------------------------------------------------------------

var _game_box: Control        # the SubViewportContainer the game is drawn in
var touch_bar: TouchBar        # on-screen buttons (touch devices / --touch-ui)


## Touch devices: widen the window's logical area so the bars outside the 640x480 game can hold
## buttons, keep the game and HUD in a centred 640x480 rect, and put a TouchBar in the margins.
func _setup_touch_ui() -> void:
	if not (DisplayServer.is_touchscreen_available() or OS.has_feature("mobile") or "--touch-ui" in OS.get_cmdline_user_args()):
		return
	get_window().content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	touch_bar = TouchBar.new()
	add_child(touch_bar)
	get_viewport().size_changed.connect(_layout_touch_ui)
	get_tree().node_added.connect(func(n: Node):
		if n is Control and n.get_parent() is CanvasLayer and n.get_parent() != touch_bar:
			_fit_to_game.call_deferred(n))
	_layout_touch_ui.call_deferred()


func _layout_touch_ui() -> void:
	var whole := get_viewport().get_visible_rect()
	var game := touch_game_rect(whole)
	for c in [_game_box, hud.get_child(0) if hud and hud.get_child_count() > 0 else null]:
		if c is Control:
			(c as Control).set_meta("touch_placed", true)   # already sized to the game rect
			(c as Control).set_anchors_preset(Control.PRESET_TOP_LEFT)
			(c as Control).position = game.position
			(c as Control).size = game.size
	touch_bar.layout(game, whole)
	for layer in _all_canvas_layers(get_tree().root):
		if layer != touch_bar:
			for c in layer.get_children():
				if c is Control:
					_fit_to_game(c)


## Where the 640x480 game sits when the touch bar shows: centred between side bars in landscape,
## at the top (buttons underneath, in thumb reach) in portrait.
func touch_game_rect(whole: Rect2) -> Rect2:
	var spare := whole.size - Vector2(640, 480)
	var y := spare.y / 2.0 if spare.x >= spare.y else 0.0
	return Rect2(Vector2(spare.x / 2.0, y), Vector2(640, 480))


func _all_canvas_layers(n: Node) -> Array:
	var out: Array = []
	for c in n.get_children():
		if c is CanvasLayer:
			out.append(c)
		out += _all_canvas_layers(c)
	return out


## Keep a top-level overlay (dialogue box, shop, menus...) inside the game rect: anything stretched
## across the screen gets its stretched edges pulled in to the game picture, so no text runs under
## the touch buttons; edge-pinned ones move in by the margin. Centred controls are left alone.
func _fit_to_game(c: Control) -> void:
	if touch_bar == null or not is_instance_valid(c) or c == _game_box or c.has_meta("touch_placed"):
		return
	var whole := get_viewport().get_visible_rect()
	var game := touch_game_rect(whole)
	if not c.has_meta("touch_offsets"):
		c.set_meta("touch_offsets", [c.offset_left, c.offset_top, c.offset_right, c.offset_bottom])
	var o: Array = c.get_meta("touch_offsets")
	var mx := game.position.x
	var my := game.position.y
	var mb := whole.size.y - game.end.y   # space under the game (portrait puts the buttons there)
	if c.anchor_left == 0.0 and c.anchor_right == 1.0:
		c.offset_left = float(o[0]) + mx
		c.offset_right = float(o[2]) - mx
	elif c.anchor_left == 0.0 and c.anchor_right == 0.0:   # left-pinned (VN figure on the left)
		c.offset_left = float(o[0]) + mx
		c.offset_right = float(o[2]) + mx
	elif c.anchor_left == 1.0 and c.anchor_right == 1.0:   # right-pinned
		c.offset_left = float(o[0]) - mx
		c.offset_right = float(o[2]) - mx
	if c.anchor_top == 0.0 and c.anchor_bottom == 1.0:
		c.offset_top = float(o[1]) + my
		c.offset_bottom = float(o[3]) - mb
	elif c.anchor_top == 1.0 and c.anchor_bottom == 1.0:   # bottom strips (dialogue box)
		c.offset_top = float(o[1]) - mb
		c.offset_bottom = float(o[3]) - mb
	elif c.anchor_top == 0.0 and c.anchor_bottom == 0.0:   # top strips
		c.offset_top = float(o[1]) + my
		c.offset_bottom = float(o[3]) + my


## The rect the game image covers on screen (the whole window unless the touch bars are showing).
func game_rect() -> Rect2:
	return _game_box.get_global_rect() if _game_box else get_viewport().get_visible_rect()


func _build_viewport() -> void:
	var container := SubViewportContainer.new()
	container.set_anchors_preset(Control.PRESET_FULL_RECT)
	container.stretch = true
	container.stretch_shrink = 2                      # 640x480 window area -> 320x240 3D
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_game_box = container
	container.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var post := ShaderMaterial.new()
	post.shader = load("res://shaders/psx_post.gdshader")
	container.material = post
	_post = post
	add_child(container)

	subviewport = SubViewport.new()
	subviewport.own_world_3d = true
	subviewport.size = LOW_RES
	container.add_child(subviewport)

	world = Node3D.new()
	world.name = "World"
	subviewport.add_child(world)

	var env := Environment.new()
	environment = env
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#101018")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#8088a0")
	env.ambient_light_energy = 0.6
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)

	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 30, 0)
	sun.light_energy = 0.9
	world.add_child(sun)

	camera_rig = CameraRig.new()
	world.add_child(camera_rig)
	var xray := XRay.new()   # see-through circle around hidden party members
	xray.main = self
	add_child(xray)
	path_preview = PathPreview.new()
	world.add_child(path_preview)


var _party_ruleset := ""
var tests := TestRunner.new()   # the test this run started, if any (keeps it alive)


func _create_party() -> void:
	_party_ruleset = Rules.ruleset.id
	var rs_party: Array = Rules.ruleset.start_party()   # rulesets without a creator (BRP): a fixed party
	if not rs_party.is_empty() and GameState.player_def.is_empty() and GameState.pending_load == "" \
			and not GameState.active.all(func(c): return c in rs_party):
		GameState.active = rs_party.duplicate()
		GameState.roster = rs_party.duplicate()
	if rs_party.is_empty() and GameState.player_def.is_empty() and GameState.pending_load == "":
		var pc_at := OS.get_cmdline_user_args().find("--player-class")   # test any class: -- --smoke --player-class monk
		var pc := OS.get_cmdline_user_args()[pc_at + 1] if pc_at >= 0 else Rules.ruleset.default_class()
		GameState.set_player(GameState.default_player(pc))   # test runs / F6 on a room skip the creator
	for u in party:
		u.queue_free()
	party = []
	leader_index = 0
	for id in GameState.party_ids():
		var u := Unit.new()
		u.setup(id, GameState.units_db.get(id, {}))
		u.uid = id
		u.faction = "party"
		u.died.connect(_on_unit_died)
		world.add_child(u)
		party.append(u)
		if GameState.pending_load == "" and not u.class_def().is_empty():
			u.catch_up(GameState.start_level)   # adventures that start at a higher level
	GameState.party_ref = party


# --- Rooms ---------------------------------------------------------------------------

## positions: optional [{id, pos:[x,z]}] from a save file.
func load_room(id: String, spawn: String, positions: Array = []) -> void:
	mode = Mode.BUSY
	_pending_talk = null
	path_preview.clear()
	for u in party:
		u.stop()
	if room:
		_store_allies()
		await hud.fade(true)
		room.queue_free()
		room = null
		await get_tree().process_frame
	if not ResourceLoader.exists(ROOM_DIR % id):
		push_error("No room scene: " + ROOM_DIR % id)
		id = "room_a"
	room = load(ROOM_DIR % id).instantiate()
	world.add_child(room)
	await room.build()
	for d in pending_units:   # units added for this visit only (road encounters): placed at their spawn point
		var ud: Dictionary = {"pos": room.spawns.get(str(d.get("spawn", "")), room.spawns.get("start", Vector3.ZERO)), "when": "", "dialogue": "",
			"event": "", "hostile_flag": "", "allegiance": "", "wander": 0.0, "group": "", "role": "aggressive", "faction": "enemy"}
		ud.merge(d, true)
		room.unit_defs.append(ud)
	pending_units = []
	var base: Vector3 = room.spawns.get(spawn, room.spawns.get("start", Vector3.ZERO))
	# Wait until the navigation map has synced the freshly baked mesh
	# (the first sync after a region is added can still be empty).
	var nav_map := world.get_world_3d().navigation_map
	for i in 120:
		await get_tree().physics_frame
		if NavigationServer3D.map_get_iteration_id(nav_map) > 0 \
				and NavigationServer3D.map_get_closest_point(nav_map, base).distance_to(base) < 1.0:
			break
	room.spawn_contents(self)
	GameState.current_room = id
	WorldgenTravel.note_room(id)
	if not GameState.get_flag("visited_" + id):   # "visited_<room id>": the party has been here (quest conditions)
		GameState.set_flag("visited_" + id)

	var offsets := [Vector3.ZERO, Vector3(-0.8, 0, 0.8), Vector3(0.8, 0, 0.8), Vector3(0, 0, 1.6)]
	for i in party.size():
		var u: Unit = party[i]
		var p: Vector3 = base + offsets[i % offsets.size()]
		for saved in positions:
			if saved["id"] == u.unit_id:
				p = Vector3(saved["pos"][0], 0, saved["pos"][1])
		u.global_position = _snap_to_nav(p)
		u.snap_to_ground()
	_ensure_leader_alive()
	spawn_allies()
	camera_rig.target = leader()
	_frame_room()
	camera_rig.snap_to_target()
	_update_highlights()
	environment.ambient_light_color = room.ambient_color
	environment.ambient_light_energy = room.ambient_energy
	environment.background_color = room.background
	sun.light_energy = room.sun_energy
	sun.light_color = room.sun_color
	hud.post("Entered %s." % (room.title if room.title != "" else id))
	if not smoke_test and positions.is_empty():
		GameState.save_game(party, "auto")   # autosave on entering a room
	Audio.music(GameState.explore_music(id, room.music), GameState.music_fade())
	city.room_loaded(id)
	await hud.fade(false)
	mode = Mode.EXPLORE
	_room_enter_events.call_deferred()


var pending_units: Array = []   # unit defs the next load_room adds (scripts/worldgen/worldgen_travel.gd)
var _zoom_before := -1.0   # the player's zoom while an overview room (Room.camera_size) overrides it


## Overview rooms (a generated world map): frame the whole room and hold the camera on its centre.
func _frame_room() -> void:
	if room.camera_size > 0.0:
		if _zoom_before < 0.0:
			_zoom_before = camera_rig.camera.size
		camera_rig.max_size = maxf(26.0, room.camera_size)
		camera_rig.camera.size = room.camera_size
	elif _zoom_before > 0.0:
		camera_rig.max_size = 26.0
		camera_rig.camera.size = _zoom_before
		_zoom_before = -1.0
	camera_rig.anchor = room.global_position if room.camera_fixed else null


## Room "events": "enter" ones run on arrival (in order), then "condition" ones are checked.
func _room_enter_events() -> void:
	if room == null:
		return
	for id in room.events:
		if str(EventRunner.load_event(id).get("trigger", "enter")) == "enter" and events.can_run(id) and not in_combat():
			await events.run(id)
	_check_condition_events()


## A room's "condition" events start as soon as their "if" holds (while exploring).
func _check_condition_events() -> void:
	if room == null or events.running != "" or mode != Mode.EXPLORE:
		return
	for id in room.events:
		var ev := EventRunner.load_event(id)
		if str(ev.get("trigger", "")) == "condition" and str(ev.get("if", "")) != "" and events.can_run(id):
			events.run(id)
			return


## Navmesh path, cut short in front of closed doors (and spotted traps, for followers).
func nav_path(from: Vector3, to: Vector3, avoid_known_traps := false) -> PackedVector3Array:
	var raw := NavigationServer3D.map_get_path(world.get_world_3d().navigation_map, from, to, true)
	if room == null or raw.size() < 2:
		return raw
	var out := PackedVector3Array([raw[0]])
	for i in range(1, raw.size()):
		var a := raw[i - 1]
		var b := raw[i]
		var n := maxi(1, ceili(a.distance_to(b) / 0.25))
		for k in range(1, n + 1):
			var p := a.lerp(b, float(k) / n)
			if room.blocked_at(p, avoid_known_traps):
				return out
		out.append(b)
	return out


func _snap_to_nav(p: Vector3) -> Vector3:
	var q := NavigationServer3D.map_get_closest_point(world.get_world_3d().navigation_map, p)
	return q   # units glue themselves to the floor (snap_to_ground) once placed


func all_units() -> Array:
	var out: Array = party.duplicate()
	if room:
		out.append_array(room.get_units())
	return out


func exploring() -> bool:
	return mode == Mode.EXPLORE


func leader() -> Unit:
	return party[leader_index] if leader_index < party.size() else null


func in_combat() -> bool:
	return mode == Mode.COMBAT


# --- Frame loop ------------------------------------------------------------------------

func _process(delta: float) -> void:
	if room == null:
		return
	match mode:
		Mode.EXPLORE:
			_explore_process(delta)
			_explore_hover()
		Mode.COMBAT:
			_combat_hover()
	_update_reveal()
	hud.refresh(self)


var reveal_toggled := false   # touch bar eye button: reveal stays on until pressed again


## True while usable things should be highlighted: the reveal key held (Left Alt) or the eye toggle on.
func reveal_on() -> bool:
	return (reveal_toggled or Input.is_action_pressed("reveal")) and mode in [Mode.EXPLORE, Mode.COMBAT] \
		and not Dialogue.active


## BG3-style reveal: while reveal_on(), every usable interactable (closed door, unopened chest, detected
## trap, sign / talk prop) and every neutral character with dialogue that is on screen gets a soft glow and
## its name, at any distance. Nothing is marked otherwise.
func _update_reveal() -> void:
	var on := reveal_on()
	var cam: Camera3D = camera_rig.camera if camera_rig else null
	for it in room.get_interactables():
		(it as Interactable).set_revealed(on and cam != null and cam.is_position_in_frustum(it.global_position))
	for u in room.get_units():
		var talk: bool = u.faction == "neutral" and u.dialogue_id != "" and u.hp > 0 and u.visible
		u.set_revealed(on and talk and cam != null and cam.is_position_in_frustum(u.global_position))


## Play a dialogue as soon as the game is back in exploration (e.g. after a clash ends a fight).
func queue_dialogue(id: String) -> void:
	_queued_dialogue = id


func _explore_process(delta: float) -> void:
	if not leader() or not leader().alive:
		if not party.any(func(u): return u.alive):
			_party_wiped()
			return
		var old := leader()
		_ensure_leader_alive()
		camera_rig.target = leader()
		_update_highlights()
		if old:
			hud.post("%s is down. Now controlling %s." % [old.display_name, leader().display_name])
	var lead := leader()
	if _queued_dialogue != "" and not Dialogue.active:
		var id := _queued_dialogue
		_queued_dialogue = ""
		mode = Mode.DIALOGUE
		Dialogue.start(id)
		return
	_follow_timer -= delta
	if _follow_timer <= 0.0:
		_follow_timer = 0.25
		_update_followers()

	_explore_round_timer += delta
	if _explore_round_timer >= EXPLORE_ROUND_SECONDS:
		_explore_round_timer = 0.0
		for s in room.get_surfaces():
			s.tick_round()
		for u in party:   # regen, timed buffs etc. also run while exploring
			for line in u.tick_statuses():
				hud.post(line)

	_npc_wander(delta)
	room.detect_traps(self)
	for p in party:
		room.check_traps(p, self)
	for trig in room.event_triggers:
		var inside: bool = MoveRules.flat_dist(lead.global_position, trig["pos"]) <= float(trig["radius"])
		if inside and not trig.get("_inside", false):
			trig["_inside"] = true
			if events.can_run(str(trig["event"])):
				events.run(str(trig["event"]))
				return
		elif not inside:
			trig["_inside"] = false
	for trig in room.cutscene_triggers:
		if MoveRules.flat_dist(lead.global_position, trig["pos"]) <= float(trig["radius"]) and cutscenes.can_play(str(trig["cutscene"])):
			cutscenes.play(str(trig["cutscene"]))
			return
	if _pending_help and is_instance_valid(_pending_help):
		if _pending_help.alive:
			_pending_help = null
		elif MoveRules.flat_dist(lead.global_position, _pending_help.global_position) <= TALK_RANGE:
			lead.stop()
			help_up(lead, _pending_help)
			_pending_help = null
	if _pending_open and is_instance_valid(_pending_open):
		if MoveRules.flat_dist(lead.global_position, _pending_open.global_position) <= LOOT_RANGE:
			lead.stop()
			var box := _pending_open
			_pending_open = null
			interact(box)

	if _pending_talk and is_instance_valid(_pending_talk):
		if MoveRules.flat_dist(lead.global_position, _pending_talk.global_position) <= TALK_RANGE:
			var npc := _pending_talk
			_pending_talk = null
			_talk(npc)
			return

	_gather_msg_cooldown -= delta
	for ex in room.exits:
		if MoveRules.flat_dist(lead.global_position, ex["pos"]) > ex["radius"]:
			continue
		var gathered := party.all(func(u): return not u.alive or MoveRules.flat_dist(u.global_position, lead.global_position) <= GATHER_RANGE)
		if gathered:
			take_exit(ex)
			return
		elif _gather_msg_cooldown <= 0.0:
			hud.post("Gather your party before venturing forth.")
			_gather_msg_cooldown = 2.0

	_check_sight()
	Rules.emit_sync("explore_tick", {"main": self})


## Follows an exit or world map node: "@world_map" = the adventure's "world_map" room; a node's "adventure"
## switches the current adventure first (same ruleset; party, flags and inventory carry over).
func take_exit(ex: Dictionary) -> void:
	var adv := str(ex.get("adventure", ""))
	if adv != "" and adv != GameState.adventure and GameState.adventures().has(adv):
		GameState.adventure = adv
	if ex.get("map_node", false) and await WorldgenTravel.maybe_encounter(self, ex):   # generated campaigns: road encounters
		return
	var to_spawn := str(ex.get("to_spawn", "start"))
	if str(ex.get("to_room", "")) == "@road_dest":
		to_spawn = str(GameState.get_flag("wg_road_spawn", "start"))
	await load_room(resolve_room(str(ex.get("to_room", ""))), to_spawn)


## "@world_map" -> the current adventure's world_map room id (else unchanged).
func resolve_room(rid: String) -> String:
	if rid == "@world_map":
		return str(GameState.adventure_data().get("world_map", GameState.current_room))
	if rid == "@road_dest":   # a road encounter's way on: where the party was travelling (scripts/worldgen/worldgen_travel.gd)
		return str(GameState.get_flag("wg_road_room", GameState.adventure_data().get("world_map", GameState.current_room)))
	return rid


## Party option 1 from the design: one controller, followers trail the leader.
## Positions are stored per unit, so real splitting can be added later.
func _update_followers() -> void:
	var lead := leader()
	var back := -lead.facing
	var right := lead.facing.cross(Vector3.UP).normalized()
	var slots := [back * 1.2 + right * 0.8, back * 1.2 - right * 0.8, back * 2.2]
	var i := 0
	for u in party:
		if u == lead or not u.alive:
			continue
		var target: Vector3 = lead.global_position + slots[i % slots.size()]
		i += 1
		if MoveRules.flat_dist(u.global_position, target) < 0.9:
			continue
		if u.is_moving() and u.follow_target.distance_to(target) < 0.75:
			continue
		u.follow_target = target
		u.follow_path(nav_path(u.global_position, target, true))
	for a in room.get_units():   # allies trail further back
		if a.faction != "ally" or not a.alive:
			continue
		var target: Vector3 = lead.global_position + back * (3.0 + 0.8 * (i % 3)) + right * (float(i % 3) - 1.0) * 1.2
		i += 1
		if MoveRules.flat_dist(a.global_position, target) < 1.2 or (a.is_moving() and a.follow_target.distance_to(target) < 1.0):
			continue
		a.follow_target = target
		a.follow_path(nav_path(a.global_position, target, true))


func _check_sight() -> void:
	for e in room.get_units():
		if e.faction == "neutral" and e.alive and e.dialogue_id != "" and e.base.has("confront"):
			# a threat that talks first (units.json "confront": condition, e.g. "!drones_passed"): on sight it
			# opens its dialogue (sneak past / fight) instead of standing around like an NPC
			if not e.has_meta("confronted") and Rules.eval(str(e.base["confront"])) and not Dialogue.active and _sees_party(e):
				for g in room.get_units():   # once per visit: backing off doesn't loop the same scene
					if g == e or (e.group_tag != "" and g.group_tag == e.group_tag):
						g.set_meta("confronted", true)
				hud.post("%s spotted you!" % e.display_name)
				Audio.slot("spotted")
				set_sneaking(false)
				_talk(e)
				return
			continue
		if e.faction != "enemy":
			continue
		for p in party:
			if not p.alive:
				continue
			# modules (stealth) can take over detection; default = radius + line of sight
			var ctx := Rules.emit_sync("sight_check", {"enemy": e, "unit": p, "main": self, "detected": false, "handled": false})
			if not ctx["handled"]:
				ctx["detected"] = MoveRules.flat_dist(e.global_position, p.global_position) <= e.sight_radius \
					and combat.has_los(e.global_position, combat.aim(p))
			if ctx["detected"]:
				hud.post("%s spotted %s!" % [e.display_name, p.display_name])
				set_sneaking(false)   # no "spotted" sting here: start_combat plays the combat_start slot, as every battle does
				var amb := int(e.base.get("ambush_dc", 0))   # hidden attackers (awakened trees): low passive Perception = Surprised
				var caught: Array = party.filter(func(m): return m.alive and amb > 0 and 10 + m.check_bonus("perception") < amb)
				if not caught.is_empty():
					hud.post("Ambush! Surprised: " + ", ".join(caught.map(func(m): return m.display_name)))
				start_combat(caught)
				return


func _sees_party(e: Unit) -> bool:
	for p in party:
		if p.alive and MoveRules.flat_dist(e.global_position, p.global_position) <= e.sight_radius \
				and combat.has_los(e.global_position, combat.aim(p)):
			return true
	return false


func _apply_dither() -> void:
	var on: bool = Settings.get_value("dither")
	_post.set_shader_parameter("dither_strength", 1.0 if on else 0.0)
	_post.set_shader_parameter("color_depth", 24.0 if on else 255.0)


## Party-wide sneaking (Z). Slower movement; stealth module rolls against vision cones.
func set_sneaking(on: bool) -> void:
	sneaking = on
	for u in party:
		u.move_speed = 2.4 if on else 4.0


# --- Mode switching --------------------------------------------------------------------

## surprised: units that lose their first turn (they were hit before noticing you).
## Idle life while exploring: units with a "wander" radius stroll to random reachable spots around where they
## were placed, pausing a few seconds between walks. They hold still while the party is close (so you can talk
## to them), during dialogue and in fights (start_combat stops everyone).
func _npc_wander(delta: float) -> void:
	if Dialogue.active or room == null:
		return
	var lead := leader()
	for u in room.get_units():
		if not u.alive or u.faction == "party" or u == _pending_talk:
			continue
		var r := float(u.get_meta("wander", 0.0))
		if r <= 0.0:
			continue
		if lead and MoveRules.flat_dist(lead.global_position, u.global_position) <= TALK_RANGE * 1.6:
			if u.is_moving():
				u.stop()
				u.act("", lead.global_position)   # turn to face whoever walked up
			continue
		if u.is_moving():
			continue
		var t := float(u.get_meta("wander_t", randf_range(0.5, 4.0))) - delta
		if t > 0.0:
			u.set_meta("wander_t", t)
			continue
		u.set_meta("wander_t", randf_range(3.0, 8.0))
		var home: Vector3 = u.get_meta("home", u.global_position)
		var ang := randf() * TAU
		var to := home + Vector3(cos(ang), 0.0, sin(ang)) * randf_range(0.4, 1.0) * r
		var path := nav_path(u.global_position, to)
		if path.size() > 1:
			u.follow_path(path)


func start_combat(surprised: Array = []) -> void:
	if mode == Mode.COMBAT:
		return
	mode = Mode.COMBAT
	_pending_talk = null
	selected_ability = ""
	for u in all_units():
		u.stop()
	# Everyone in the room joins (room-based combat, see design notes).
	var participants: Array = party.filter(func(u): return u.alive)
	participants.append_array(room.get_units().filter(func(u): return u.faction in ["enemy", "ally"] and u.alive))
	combat.start(participants, surprised)


func on_turn_started(u: Unit) -> void:
	selected_ability = ""
	path_preview.clear()
	hud.set_hover("")
	camera_rig.target = u
	for o in all_units():
		o.set_highlight("")
	u.set_highlight("turn")
	if u.faction == "party":
		Audio.slot("turn_start")


## defeat_handled: a rule module took over the defeat (the cellar's reset), so no game over screen.
func on_combat_ended(victory: bool, defeat_handled := false) -> void:
	path_preview.clear()
	hud.set_hover("")
	for o in all_units():
		o.set_highlight("")
	Audio.music(GameState.explore_music(room.room_id, str(room.get("music")) if room.get("music") else ""))
	if victory:
		Audio.slot("combat_end")
		hud.post("-- Victory.")
		GameState.set_flag(room.room_id + "_cleared")
		for u in party:
			if not u.alive:
				u.revive(1)   # downed members get back up after a won fight
		_ensure_leader_alive()
		camera_rig.target = leader()
		mode = Mode.EXPLORE
		_update_highlights()
	else:
		Audio.slot("defeat")
		hud.post("-- Party defeated.")
		mode = Mode.BUSY
		if not smoke_test and not defeat_handled:
			game_over.show_screen()


## Long rest cutscene. Refused when enemies are around or mid-fight.
func start_camp() -> bool:
	if mode != Mode.EXPLORE:
		hud.post("You can't make camp right now.")
		return false
	if room.get_units().any(func(u): return u.faction == "enemy"):
		hud.post("You can't make camp with enemies nearby.")
		return false
	var camp := CampScene.new()
	world.add_child(camp)
	active_camp = camp
	await camp.play(self)
	active_camp = null
	return true


## Drop one of an item at the leader's feet.
func drop_item(id: String) -> void:
	if mode != Mode.EXPLORE or not GameState.remove_item(id):
		return
	room.add_drop(leader().global_position + leader().facing * 0.6, {id: 1})
	hud.post("Dropped %s." % GameState.item_name(id))


## BG3's Help: get a downed ally back up at 1 HP.
## A group (or one unit uid) leaves: they head for the nearest exit, then vanish and stay gone (room "dead" list,
## the same record that keeps the slain from respawning). Used when a dialogue says they go (Compel, sneak past).
func leave_room(group: String) -> void:
	var goers: Array = room.get_units().filter(func(u): return u.alive and (u.group_tag == group or u.uid == group))
	for u in goers:
		GameState.mark_dead(room.room_id, u.uid)
		u.faction = "neutral"
		u.dialogue_id = ""
		var best: Vector3 = u.global_position + (u.global_position - leader().global_position).normalized() * 6.0
		var best_d := INF
		for ex in room.exits:
			var d := MoveRules.flat_dist(u.global_position, ex["pos"])
			if d < best_d:
				best_d = d
				best = ex["pos"]
		u.follow_path(nav_path(u.global_position, best))
	if goers.is_empty():
		return
	await get_tree().create_timer(2.0).timeout
	for u in goers:
		if is_instance_valid(u):
			u.queue_free()


func help_up(helper: Unit, downed: Unit) -> void:
	downed.revive(1)
	helper.act("", downed.global_position)
	hud.post("%s helps %s up." % [helper.display_name, downed.display_name])
	Audio.sfx("ui_open")


## Everyone is down outside combat (traps, fire): same as losing a fight.
func _party_wiped() -> void:
	mode = Mode.BUSY
	hud.post("-- The party has fallen.")
	if not smoke_test:
		game_over.show_screen()


## Using an object while exploring (the leader is next to it).
func interact(it: Interactable) -> void:
	if it.has_meta("event") and events.can_run(str(it.get_meta("event"))):
		events.run(str(it.get_meta("event")))
		return
	if it.is_container():
		it.open_container(self)
	elif it.is_talk():
		var dlg := str(it.get_meta("dialogue", "")) if it.has_meta("dialogue") and str(it.get_meta("dialogue")) != "" else str(it.data.get("dialogue", ""))
		if dlg != "":
			Dialogue.context = {"room": room.room_id if room else "", "object": str(it.name)}
			Dialogue.start(dlg)
	elif it.is_door():
		_door_interact(it)
	elif it.is_trap() and it.detected:
		_trap_interact(it)


func _door_interact(door: Interactable) -> void:
	if door.open:
		return
	if not door.is_locked():
		door.open_door(self)
		return
	var key := str(door.data.get("key", ""))
	if key != "" and GameState.count(key) > 0:
		hud.post("Used the %s." % GameState.item_name(key))
		door.open_door(self)
		return
	var choices: Array = []
	if door.data.has("lock_dc"):
		choices.append({"text": "Pick the lock.", "check": _learn_check({"skill": "sleight_of_hand", "dc": int(door.data["lock_dc"])}, door.data), "success": "ok", "failure": "fail"})
	if door.data.has("break_dc"):
		choices.append({"text": "Force it open.", "check": _learn_check({"skill": "athletics", "dc": int(door.data["break_dc"])}, door.data), "success": "ok", "failure": "fail"})
	choices.append({"text": "Leave it.", "next": ""})
	mode = Mode.DIALOGUE
	Dialogue.start_data({"start": "menu", "nodes": {
		"menu": {"speaker": door.display_name(), "portrait": "#5a4a5a", "text": "It's locked." + ("" if key == "" else " (Needs: %s)" % GameState.item_name(key)), "choices": choices},
		"ok": {"speaker": door.display_name(), "portrait": "#5a4a5a", "text": "The lock gives.", "event": {"type": "open_door", "uid": door.uid}},
		"fail": {"speaker": door.display_name(), "portrait": "#5a4a5a", "text": "It holds. You can try again."}}})


## An interactable's "learn" (skill name a ruleset may teach, e.g. Do Anything) rides on its checks.
func _learn_check(c: Dictionary, idata: Dictionary) -> Dictionary:
	if idata.has("learn"):
		c["learn"] = str(idata["learn"])
	return c


func _trap_interact(trap: Interactable) -> void:
	mode = Mode.DIALOGUE
	Dialogue.start_data({"start": "menu", "nodes": {
		"menu": {"speaker": trap.display_name(), "portrait": "#8a2a2a", "text": "A trap. Carefully...", "choices": [
			{"text": "Disarm it.", "check": _learn_check({"skill": "sleight_of_hand", "dc": int(trap.data.get("disarm_dc", 12))}, trap.data), "success": "ok", "failure": "fail"},
			{"text": "Leave it.", "next": ""}]},
		"ok": {"speaker": trap.display_name(), "portrait": "#8a2a2a", "text": "Disarmed.", "event": {"type": "disarm_trap", "uid": trap.uid}},
		"fail": {"speaker": trap.display_name(), "portrait": "#8a2a2a", "text": "Click.", "event": {"type": "spring_trap", "uid": trap.uid}}}})


func _find_interactable(uid: String) -> Interactable:
	for it in room._interactables.get_children():
		if it.uid == uid:
			return it
	return null


func _talk(npc: Unit) -> void:
	if npc.event_id != "" and events.can_run(npc.event_id):
		events.run(npc.event_id)
		return
	if npc.dialogue_id == "@event":
		return
	if city.hooks.talk(npc):   # a main quest hook point (scripts/city/hooks.gd)
		return
	mode = Mode.DIALOGUE
	for u in party:
		u.stop()
	Dialogue.context = {"unit": npc, "room": room.room_id if room else ""}
	Dialogue.start(npc.dialogue_id)


func _on_dialogue_finished() -> void:
	if mode == Mode.DIALOGUE:
		mode = Mode.EXPLORE


func _on_dialogue_event(ev: Dictionary) -> void:
	match ev.get("type", ""):
		"open_shop":
			mode = Mode.BUSY
			shop_menu.open(str(ev.get("shop", "")))
			await shop_menu.closed
			mode = Mode.EXPLORE
		"camp":
			start_camp()
		"noir":   # the noir slice: time, needs, brooding (scripts/noir/noir_story.gd)
			NoirStory.on_event(ev, self)
		"ruleset":   # ruleset-specific event (BRP: {"type": "ruleset", "sanity": ["0", "1d4"]})
			for line in Rules.ruleset.dialogue_event(ev, party.filter(func(u): return u.alive)):
				hud.post(str(line))
		"cutscene":
			await get_tree().process_frame
			cutscenes.play(str(ev.get("id", "")))
		"open_door":
			var d := _find_interactable(str(ev.get("uid", "")))
			if d:
				d.open_door(self)
		"disarm_trap":
			var t := _find_interactable(str(ev.get("uid", "")))
			if t:
				t.disarm(self)
		"spring_trap":
			var t := _find_interactable(str(ev.get("uid", "")))
			if t:
				t.spring(leader(), self)
		"travel":   # {"type": "travel", "room": "room_b", "spawn": "from_a", "text": "Next morning..."}
			if ev.has("text"):
				await chapter_card(str(ev.get("title", "")), str(ev["text"]))
			await load_room(resolve_room(str(ev.get("room", GameState.current_room))), str(ev.get("spawn", "start")))
		"end_adventure":   # {"type": "end_adventure", "title": "The End", "text": "..."}: card, autosave, credits, title
			for k in ev.get("set", {}):
				GameState.set_flag(k, ev["set"][k])
			GameState.set_flag("adventure_complete_" + (GameState.adventure if GameState.adventure != "" else "main"), true)
			if GameState.campaign != "" and not GameState.campaign_done:   # a campaign chapter: on to the next one
				await chapter_card(str(ev.get("title", "The End")), str(ev.get("text", "")), 4.0)
				await campaign_next()
				return
			if not smoke_test:
				GameState.save_game(party, "auto")   # flags like island_boon stay in the save
			var cm := str(ev.get("music", load_json_adv().get("credits_music", "")))
			if cm != "":
				Audio.music(cm)   # adventures.json "credits_music" (or the event's "music") carries into the credits
			GameState.credits_music = cm
			await chapter_card(str(ev.get("title", "The End")), str(ev.get("text", "")), 4.0)
			if not smoke_test:
				GameState.show_credits_next = true
				get_tree().change_scene_to_file("res://scenes/title.tscn")
			else:
				hud.post("[smoke] adventure ended")
		"chapter":   # {"type": "chapter", "title": "Chapter 2", "text": "[PLACEHOLDER]", "set": {"chapter": 2}}
			for k in ev.get("set", {}):
				GameState.set_flag(k, ev["set"][k])
			await chapter_card(str(ev.get("title", "")), str(ev.get("text", "")))
		"recruit":   # {"type": "recruit", "unit": "warlock"}: joins the party, or waits at camp if it's full
			var rid := str(ev.get("unit", ""))
			var res := GameState.recruit(rid)
			var rname := str(GameState.units_db.get(rid, {}).get("name", rid))
			if res == "joined":
				set_companions(GameState.active)
				hud.post("%s joins the party." % rname)
			elif res == "camp":
				hud.post("%s will wait at camp. Change the party when you make camp." % rname)
			if ev.get("remove", true):   # the room's copy of them leaves with you ("remove": false keeps it)
				for u in room.get_units():
					if u.unit_id == rid:
						GameState.mark_dead(room.room_id, u.uid)
						u.queue_free()
		"allies":   # {"type": "allies", "unit": "lizardfolk", "count": 3}: AI-run helpers follow and fight with you
			for i in int(ev.get("count", 1)):
				GameState.allies.append({"id": str(ev.get("unit", "")), "hp": -1})
			spawn_allies()
			hud.post("%s join you." % str(GameState.units_db.get(str(ev.get("unit", "")), {}).get("name", "Allies")))
			if ev.get("remove", true):   # the room's copies of them come along instead of staying
				var n := int(ev.get("count", 1))
				for u in room.get_units():
					if n > 0 and u.unit_id == str(ev.get("unit", "")) and u.faction != "ally":
						GameState.mark_dead(room.room_id, u.uid)
						u.queue_free()
						n -= 1
		"dismiss_allies":
			GameState.allies.clear()
			spawn_allies()
		"heal_party":   # {"type": "heal_party", "amount": "4d4+4", "once": "pool"}: each member at most once (flag once_<id>)
			for u in party:
				var once := str(ev.get("once", ""))
				if once != "" and GameState.get_flag("%s_%s" % [once, u.unit_id]):
					continue
				if once != "":
					GameState.set_flag("%s_%s" % [once, u.unit_id], true)
				if not u.alive:
					u.revive(1)
				u.heal(Dice.roll(str(ev.get("amount", "4d4+4"))))
			hud.refresh(self)
		"party_select":   # choose who travels; at camp, the camp opens it before the rest
			if active_camp:
				active_camp.want_party = true
			else:
				await party_menu.open_menu(self)
		"leave":   # {"type": "leave", "group": "raiders"}: they walk off and are gone from this room for good
			leave_room(str(ev.get("group", "")))
		"start_combat":
			if ev.has("flag"):
				GameState.set_flag(ev["flag"])
			room.make_group_hostile(str(ev.get("group", "")))
			var caught_off: Array = []
			if ev.get("surprise", false):   # "surprise": true - you struck first; that group loses its first turn
				caught_off = room.get_units().filter(func(u): return u.alive and u.group_tag == str(ev.get("group", "")))
			start_combat(caught_off)
		_:
			if await city.crime.dialogue_event(ev):   # city_surrender / city_resist / city_escape / city_recover
				return
			# rule modules (e.g. clash) can handle their own event types
			var ctx: Dictionary = await Rules.emit("dialogue_event", {"event": ev, "main": self, "handled": false})
			if not ctx["handled"]:
				push_warning("Unhandled dialogue event: %s" % ev)


# --- Campaigns ------------------------------------------------------------------------------

var campaign_pick := -1          # tests: which option a chapter-select card picks (-1 = wait for the player)
var last_card := ""              # title of the last chapter card (tests)
signal _campaign_picked(i: int)


## The adventure just ended inside a campaign: pick the next chapter (data/campaigns.json "next"), carry the
## party's state over by the carry rules, show the chapter card, autosave and play it; or end the campaign.
func campaign_next() -> void:
	var c := Campaign.get_campaign(GameState.campaign)
	var res := Campaign.choose(Campaign.next_options(c, GameState.adventure), func(cond): return Rules.eval(cond))
	var picked: Dictionary = res["picked"]
	if picked.is_empty():
		var choices: Array = res["choices"]
		picked = choices[await _choose_chapter(choices)]
	var to := str(picked.get("to", Campaign.END))
	if to == Campaign.END or Campaign.chapter(c, to).is_empty():
		await campaign_end()
		return
	var r := GameState.advance_campaign(to, party)
	for n in r["notes"]:
		print("[campaign] ", n)
	var ch := Campaign.chapter(c, to)
	await chapter_card(str(ch.get("title", to)), str(ch.get("intro", "")), 4.0)
	_create_party()
	for u in party:
		for e in r["carry_party"]:
			if str(e.get("id", "")) == u.unit_id:
				_apply_saved(u, e)
				u.revive(u.max_hp)   # a new chapter starts rested
	hud.refresh(self)
	await load_room(GameState.current_room, GameState.start_spawn)
	GameState.save_game(party, "auto")
	hud.post("%s" % str(ch.get("title", to)))


func campaign_end() -> void:
	var c := Campaign.get_campaign(GameState.campaign)
	GameState.campaign_done = true
	GameState.set_flag("campaign_complete_" + GameState.campaign, true)
	var e: Dictionary = c.get("ending", {})
	await chapter_card(str(e.get("title", "The End")), str(e.get("text", str(c.get("name", "")))), 5.0)
	GameState.save_game(party, "auto")
	GameState.credits_campaign = GameState.campaign
	if not smoke_test:
		GameState.show_credits_next = true
		get_tree().change_scene_to_file("res://scenes/title.tscn")
	else:
		hud.post("[campaign] campaign ended")


## Chapter-select card: one button per option whose condition holds. Returns the picked index.
func _choose_chapter(options: Array) -> int:
	if campaign_pick >= 0:
		last_card = "choose:" + ",".join(options.map(func(o): return str(o.get("to", ""))))
		return mini(campaign_pick, options.size() - 1)
	mode = Mode.BUSY
	var layer := CanvasLayer.new()
	layer.layer = 30
	add_child(layer)
	var col := UIKit.panel(layer, Vector2(420, 120 + 40 * options.size()))
	UIKit.title(col, "Where next?")
	var c := Campaign.get_campaign(GameState.campaign)
	for i in options.size():
		var o: Dictionary = options[i]
		var ch := Campaign.chapter(c, str(o.get("to", "")))
		var txt := str(o.get("label", "")) if str(o.get("label", "")) != "" else str(ch.get("title", o.get("to", "")))
		UIKit.button(col, txt, func(): _campaign_picked.emit(i), 380)
	var picked: int = await _campaign_picked
	layer.queue_free()
	mode = Mode.EXPLORE
	return picked


## A new adventure (not a campaign chapter, which has its own intro) opens on its name and set-up (adventures.json "desc").
func _adventure_intro() -> void:
	if GameState.adventure == "" or GameState.campaign != "" or smoke_test:
		return
	var ad: Dictionary = GameState.adventures().get(GameState.adventure, {})
	if str(ad.get("desc", "")) != "":
		await chapter_card(str(ad.get("name", GameState.adventure)), str(ad["desc"]), 6.0)


## adventures.json "start_event": a data/events id run once at the start of a new game (after the intro card).
func run_start_event() -> void:
	var se := str(GameState.adventure_data().get("start_event", ""))
	if se != "" and events.can_run(se):
		await events.run(se)


## Full-screen title card over black: a chapter heading and/or a line ("Three days later...").
func chapter_card(title: String, text: String, seconds := 2.5) -> void:
	last_card = title
	mode = Mode.BUSY
	var layer := CanvasLayer.new()
	layer.layer = 30
	add_child(layer)
	var bg := ColorRect.new()
	bg.color = Color.BLACK
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.modulate.a = 0.0
	layer.add_child(bg)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	bg.add_child(box)
	for pair in [[title, 22, Color("#e8d27a")], [text, 13, Color.WHITE]]:
		if str(pair[0]) == "":
			continue
		var l := Label.new()
		l.text = pair[0]
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", pair[1])
		l.add_theme_color_override("font_color", pair[2])
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART   # long set-up text wraps instead of running off screen
		l.custom_minimum_size.x = minf(560.0, get_viewport().get_visible_rect().size.x - 40.0)
		box.add_child(l)
	var tw := create_tween()
	tw.tween_property(bg, "modulate:a", 1.0, 0.4)
	tw.tween_interval(seconds if not smoke_test else 0.1)
	tw.tween_property(bg, "modulate:a", 0.0, 0.4)
	await tw.finished
	layer.queue_free()
	mode = Mode.EXPLORE


func _on_unit_died(u: Unit) -> void:
	hud.post("%s falls." % u.display_name)
	if u.faction == "party" and mode != Mode.COMBAT:
		u.stop()
		hud.post("  Click %s to help them up." % u.display_name)
	if u.faction == "ally":
		return
	if u.faction != "party" and room:
		GameState.mark_dead(room.room_id, u.uid)
		GameState.add_flag("killed_" + u.unit_id)   # story checks: "killed_awakened_tree > 0", "killed_dryad"
		var xp := int(u.base.get("xp", 0))
		if xp > 0:
			GameState.add_xp(xp)
			hud.post("  +%d XP" % xp)
		# loot + unused carried items drop as a bag (the dead list stops it dropping twice)
		var drop: Dictionary = u.loot.duplicate()
		for k in u.bag:
			drop[k] = int(drop.get(k, 0)) + int(u.bag[k])
		if not drop.is_empty():
			room.add_drop(u.global_position, drop)
			hud.post("  %s dropped something." % u.display_name)


## Quick-use consumables (firebombs) show on action bars only while you have some.
func _on_inventory_changed() -> void:
	for u in party:
		u.recalc_stats()
	if selected_ability != "" and acting_unit() and selected_ability not in acting_unit().abilities:
		selected_ability = ""


# --- Input -------------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("dev"):
		dev.toggle()
		get_viewport().set_input_as_handled()


## All controls go through named actions (autoload/controls.gd), so they can be rebound
## and work on a gamepad. The pause/shop menus handle their own close keys.
func _unhandled_input(event: InputEvent) -> void:
	if Dialogue.active or room == null or dev.visible:
		return
	if _touch_input(event):
		return
	if event is InputEventKey and event.echo:
		return
	if event.is_action_pressed("rotate_left"):
		camera_rig.rotate_step(-1)
	elif event.is_action_pressed("rotate_right"):
		camera_rig.rotate_step(1)
	elif event.is_action_pressed("next_leader"):
		_cycle_leader()
	elif event.is_action_pressed("end_turn"):
		_player_end_turn()
	elif event.is_action_pressed("menu"):
		if selected_ability != "":
			_cancel_ability()
		elif not busy:
			pause_menu.open(PauseMenu.TAB_PARTY)
			get_viewport().set_input_as_handled()
	elif event.is_action_pressed("reveal_toggle"):
		reveal_toggled = not reveal_toggled
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("party") and not busy:
		pause_menu.open(PauseMenu.TAB_PARTY)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("inventory") and not busy:
		pause_menu.open(PauseMenu.TAB_INVENTORY)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("journal") and not busy:
		pause_menu.open(PauseMenu.TAB_JOURNAL)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("sneak") and mode == Mode.EXPLORE:
		set_sneaking(not sneaking)
		hud.post("Sneaking." if sneaking else "Stopped sneaking.")
	elif event.is_action_pressed("quicksave"):
		_save()
	elif event.is_action_pressed("quickload"):
		load_saved_game("quick")
	elif event.is_action_pressed("screenshot"):
		_screenshot("user://screenshot_%d.png" % Time.get_ticks_msec())
	elif event.is_action_pressed("zoom_in"):
		camera_rig.zoom(-1.0)
	elif event.is_action_pressed("zoom_out"):
		camera_rig.zoom(1.0)
	elif event.is_action_pressed("cancel"):
		_cancel_ability()
	elif event.is_action_pressed("ability_menu"):
		hud.toggle_ability_menu()
	elif event.is_action_pressed("ability_next") or event.is_action_pressed("ability_prev"):
		_cycle_ability(1 if event.is_action_pressed("ability_next") else -1)
	elif event.is_action_pressed("select"):
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return   # a finger's emulated click: _touch_input decides on release (tap vs swipe vs pinch)
		if mode == Mode.EXPLORE:
			_explore_click()
		elif mode == Mode.COMBAT:
			_combat_click()
	else:
		for i in 6:
			if event.is_action_pressed("ability_%d" % (i + 1)):
				_select_ability_index(i)
				break


## Gamepad: step through the acting unit's abilities (D-pad), then press A on a target.
func _cycle_ability(dir: int) -> void:
	var u := acting_unit()
	if u == null or u.hotbar().is_empty():
		return
	var bar := u.hotbar()
	var i := bar.find(selected_ability)
	i = wrapi(i + dir, -1, bar.size())
	if i == -1:
		selected_ability = ""
		hud.post("No ability selected.")
	else:
		selected_ability = bar[i]
		hud.post("Selected: %s" % ItemRules.ability_name(selected_ability))


func _explore_click() -> void:
	var lead := leader()
	if busy:
		return
	if selected_ability != "":
		_explore_ability(lead)
		return
	var picked = _pick_object()
	if city.click(picked):
		return
	if picked is Unit and picked.faction == "neutral" and picked.dialogue_id != "":
		_pending_talk = picked
		if MoveRules.flat_dist(lead.global_position, picked.global_position) > TALK_RANGE:
			lead.follow_path(nav_path(lead.global_position, picked.global_position))
		return
	if picked is Unit and picked.faction == "party" and not picked.alive:
		_pending_help = picked
		_pending_open = null
		if MoveRules.flat_dist(lead.global_position, picked.global_position) > TALK_RANGE:
			lead.follow_path(nav_path(lead.global_position, picked.global_position))
		return
	if picked is Unit and picked.faction == "enemy":
		hud.post("%s attacks!" % lead.display_name)
		start_combat()
		return
	if picked is Interactable and (picked.is_container() or picked.is_door() or picked.is_trap() or picked.is_talk() or picked.has_meta("event")):
		_pending_talk = null
		_pending_open = picked
		if MoveRules.flat_dist(lead.global_position, picked.global_position) > LOOT_RANGE:
			lead.follow_path(nav_path(lead.global_position, picked.global_position))
		return
	_pending_talk = null
	_pending_open = null
	var hit := _ray_ground()
	if not hit.is_empty():
		lead.follow_path(nav_path(lead.global_position, hit["position"]))


func _combat_click() -> void:
	var u := combat.current
	if busy or u == null or combat.is_ai_controlled(u):
		return
	var obj = _pick_object()
	if selected_ability == "" and obj is Unit and obj.faction == "party" and not obj.alive and Rules.ruleset.help_action():
		if MoveRules.flat_dist(u.global_position, obj.global_position) > TALK_RANGE:
			hud.post("Get next to %s to help them up." % obj.display_name)
		elif not u.has_action:
			hud.post("Helping takes an action.")
		else:
			u.has_action = false
			help_up(u, obj)
			if not obj in combat.order:
				combat.order.append(obj)
		return
	if selected_ability == "" and obj is Interactable and obj.is_door() and not obj.open \
			and MoveRules.flat_dist(u.global_position, obj.global_position) <= LOOT_RANGE:
		if obj.is_locked():
			hud.post("Locked. No time to pick it mid-fight.")
		elif u.has_action:
			u.has_action = false
			obj.open_door(self)
		return
	if selected_ability != "":
		_use_selected_ability(u)
		return
	var hit := _ray_ground()
	if hit.is_empty():
		return
	var plan := combat.plan_move(u, hit["position"])
	if plan["points"].size() < 2:
		return
	busy = true
	path_preview.clear()
	await combat.execute_move(u, plan)
	busy = false
	_maybe_auto_end(u)


## Shared by combat and exploration. Returns the target (Unit / Interactable / Vector3)
## or null after posting why it's invalid.
func _resolve_ability_target(u: Unit, ab: Dictionary):
	if float(ab.get("range", 1.5)) == 0.0:
		return u   # self / centered on self
	var target = _pick_object()
	if target == null and ab.get("can_target_ground", false):
		var hit := _ray_ground()
		if not hit.is_empty():
			target = hit["position"]
	if target == null:
		hud.post("No target.")
		return null
	if target is Unit:
		if ab.get("type") in ["heal", "buff"] and target.faction != "party":
			hud.post("That targets allies.")
			return null
		if ab.get("type") == "attack" and target.faction == "party":
			hud.post("Can't attack allies.")
			return null
	if not combat.in_range_and_los(u.global_position, ab, combat.aim(target)):
		hud.post("Out of range or no line of sight.")
		return null
	return target


func _use_selected_ability(u: Unit) -> void:
	if not u.can_use(selected_ability):
		hud.post("Can't use that now (no action / bonus action / uses left).")
		return
	var ab: Dictionary = u.ability(selected_ability)
	var target = _resolve_ability_target(u, ab)
	if target == null:
		return
	busy = true
	path_preview.clear()
	var ab_id := selected_ability
	selected_ability = ""
	await combat.perform_ability(u, ab_id, target)
	busy = false
	_maybe_auto_end(u)


## Using an ability while exploring. Attacking a unit, or hurting anyone with an
## environment trick (shoot the chandelier, ignite oil), turns the victims and their
## group hostile and starts combat; anyone hit first is surprised and loses turn 1.
func _explore_ability(u: Unit) -> void:
	var ab_id := selected_ability
	var ab: Dictionary = u.ability(ab_id)
	var target = _resolve_ability_target(u, ab)
	if target == null:
		return
	selected_ability = ""
	await explore_ability_on(u, ab_id, target)


func explore_ability_on(u: Unit, ab_id: String, target) -> void:
	for p in party:
		p.stop()
	var hp_before := {}
	for e in room.get_units():
		hp_before[e] = e.hp
	busy = true
	path_preview.clear()
	if target is Unit and target.faction != "party":
		hud.post("%s strikes first!" % u.display_name)
	await combat.perform_ability(u, ab_id, target)
	busy = false

	var provoked: Array = []
	var ambush := sneaking   # attacking from hiding: everyone is caught off guard
	for e in hp_before:
		if is_instance_valid(e) and ((target is Unit and e == target) or e.hp < hp_before[e]):   # target may be a floor point
			provoked.append(e)
	if provoked.is_empty():
		return
	if await city.crime.on_provoked(provoked):   # attacking townsfolk in a city: guards, arrest (scripts/city/crime.gd)
		return
	for e in provoked:
		_turn_hostile(e)
	if ambush:
		provoked = room.get_units().filter(func(e): return e.faction == "enemy")
		hud.post("Ambush! The enemy is surprised.")
		set_sneaking(false)
	if room.get_units().any(func(e): return e.faction == "enemy"):
		start_combat(provoked)


## A faction's affinity dropped below its hostile_below: its neutral members in this room turn on the party.
func _on_faction_flag(flag_name: String, _value) -> void:
	if not flag_name.begins_with(Factions.PREFIX) or room == null:
		return
	var fid := flag_name.substr(Factions.PREFIX.length())
	if not Factions.is_hostile(fid):
		return
	var turned := false
	for u in room.get_units():
		if u.alive and u.allegiance == fid and u.faction == "neutral":
			_turn_hostile(u)
			turned = true
	if turned:
		hud.post("%s turns hostile." % str(Factions.def(fid).get("name", fid)))
		get_tree().create_timer(0.3).timeout.connect(func():
			if mode == Mode.EXPLORE and not combat.active and room.get_units().any(func(e): return e.faction == "enemy" and e.alive):
				start_combat([]))


func _turn_hostile(e: Unit) -> void:
	e.faction = "enemy"
	if e.hostile_flag != "":
		GameState.set_flag(e.hostile_flag)
	if e.group_tag != "":
		room.make_group_hostile(e.group_tag)


func _maybe_auto_end(u: Unit) -> void:
	if combat.active and combat.current == u and u.movement_left < MoveRules.STEP \
			and not u.abilities.any(func(a): return u.can_use(a) and GameState.abilities_db.get(a, {}).get("cost", "action") != "free"):
		combat.end_turn()


func _player_end_turn() -> void:
	if mode == Mode.COMBAT and combat.active and not busy and not combat.is_ai_controlled(combat.current):
		combat.end_turn()


## The unit whose action bar is showing: current turn in combat, leader while exploring.
func acting_unit() -> Unit:
	if mode == Mode.COMBAT:
		return combat.current if combat.current and not combat.is_ai_controlled(combat.current) else null
	if mode == Mode.EXPLORE:
		return leader()
	return null


func select_ability(ab_id: String) -> void:
	var u := acting_unit()
	if u == null or (mode == Mode.COMBAT and not u.can_use(ab_id)):
		return
	selected_ability = "" if selected_ability == ab_id else ab_id
	# self-targeted abilities fire immediately
	if selected_ability != "" and float(GameState.abilities_db.get(ab_id, {}).get("range", 1.5)) == 0.0 \
			and GameState.abilities_db.get(ab_id, {}).get("type") in ["self", "heal", "attack"]:
		if mode == Mode.COMBAT:
			_use_selected_ability(u)
		else:
			_explore_ability(u)


func _select_ability_index(i: int) -> void:
	var u := acting_unit()
	if u and i < u.hotbar().size():
		select_ability(u.hotbar()[i])


func _cancel_ability() -> void:
	selected_ability = ""


func _cycle_leader() -> void:
	if mode != Mode.EXPLORE:
		return
	for i in party.size():
		leader_index = (leader_index + 1) % party.size()
		if party[leader_index].alive:
			break
	camera_rig.target = leader()
	_update_highlights()


## Party portrait clicked: lead with that member (exploring only).
func set_leader(u: Unit) -> void:
	if mode != Mode.EXPLORE or not u.alive or not u in party:
		return
	leader_index = party.find(u)
	camera_rig.target = u
	_update_highlights()


func _ensure_leader_alive() -> void:
	if leader() and leader().alive:
		return
	for i in party.size():
		if party[i].alive:
			leader_index = i
			return


func _update_highlights() -> void:
	for u in all_units():
		u.set_highlight("leader" if u == leader() and mode != Mode.COMBAT else "")


# --- Combat hover preview ------------------------------------------------------------------

func _combat_hover() -> void:
	var u := combat.current
	if not combat.active or u == null or busy or combat.is_ai_controlled(u):
		return
	if selected_ability != "":
		_ability_hover(u)
		return
	var hit := _ray_ground()
	if hit.is_empty():
		path_preview.clear()
		return
	var plan := combat.plan_move(u, hit["position"])
	path_preview.draw_plan(plan)
	var warn := " (!) crosses %s" % ", ".join(plan["hazards"].map(func(s): return s.type)) if not plan["hazards"].is_empty() else ""
	for w in combat.plan_info(u, plan)["warnings"]:
		warn += " (!) " + w
	hud.set_hover("Move cost %.1fm / %.1fm left%s" % [plan["cost"], u.movement_left, warn])


func _explore_hover() -> void:
	if busy:
		return
	if selected_ability != "":
		_ability_hover(leader())
	else:
		path_preview.clear()
		hud.set_hover("")


func _ability_hover(u: Unit) -> void:
	var ab: Dictionary = u.ability(selected_ability)
	var rings := [[u.global_position, float(ab.get("range", 1.5)), Color("#ffd23f")]]
	var t = _pick_object()
	if t is Unit and ab.get("type") == "attack":
		var mods := combat.attack_mods(u, ab, t)
		var notes: Array = mods["notes"] + combat.attack_advantage(u, ab, t)["why"]
		hud.set_hover("%s -> %s: %d%% to hit%s%s" % [ab.get("name"), t.display_name,
			roundi(combat.hit_chance(u, ab, t) * 100), "" if notes.is_empty() else " (" + ", ".join(notes) + ")",
			"" if in_combat() else " (starts combat)"])
	elif t is Interactable:
		rings.append([t.global_position, t.radius(), Color("#ff6a3f")])
		hud.set_hover("%s: hits everything in the ring" % t.advertise().get("label", ""))
	else:
		hud.set_hover(str(ab.get("name", "")))
	path_preview.draw_rings(rings)


# --- Touch (phones, tablets) ----------------------------------------------------------------
# Tap = click (move / pick / act). One-finger horizontal swipe = rotate the camera 90°.
# Two-finger pinch = zoom. UI buttons get taps through Godot's touch-to-mouse emulation as usual.

const TAP_MAX_MOVE := 14.0      # px a finger may wander and still count as a tap
const SWIPE_MIN := 60.0         # px of horizontal travel for a rotate swipe
var _touches := {}              # finger index -> {"start": Vector2, "pos": Vector2}
var _touch_multi := false       # two fingers were down during this gesture: no tap, no swipe
var _pinch_dist := 0.0


func _touch_input(event: InputEvent) -> bool:
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed and not game_rect().has_point(t.position):
			return true   # outside the game picture (touch bar margins)
		if t.pressed:
			_touches[t.index] = {"start": t.position, "pos": t.position}
			if _touches.size() >= 2:
				_touch_multi = true
				_pinch_dist = _finger_spread()
			return true
		var info: Dictionary = _touches.get(t.index, {})
		_touches.erase(t.index)
		if info.is_empty() or _touch_multi:
			if _touches.is_empty():
				_touch_multi = false
			return true
		var d: Vector2 = t.position - (info["start"] as Vector2)
		if d.length() <= TAP_MAX_MOVE:
			if mode == Mode.EXPLORE:
				_explore_click()
			elif mode == Mode.COMBAT:
				_combat_click()
		elif absf(d.x) >= SWIPE_MIN and absf(d.x) > absf(d.y) * 1.5:
			camera_rig.rotate_step(-1 if d.x > 0 else 1)
		return true
	if event is InputEventScreenDrag:
		var dr := event as InputEventScreenDrag
		if _touches.has(dr.index):
			_touches[dr.index]["pos"] = dr.position
		if _touches.size() >= 2 and _pinch_dist > 0.0:
			var now := _finger_spread()
			if absf(now - _pinch_dist) > 24.0:
				camera_rig.zoom(-1.0 if now > _pinch_dist else 1.0)   # spread = zoom in
				_pinch_dist = now
		return true
	return false


func _finger_spread() -> float:
	var ps: Array = _touches.values().map(func(v): return v["pos"])
	return (ps[0] as Vector2).distance_to(ps[1]) if ps.size() >= 2 else 0.0


# --- Picking -----------------------------------------------------------------------------

func _sv_mouse() -> Vector2:
	# Root viewport (640x480) -> low-res subviewport coordinates
	var r := game_rect()
	return (get_viewport().get_mouse_position() - r.position) * Vector2(subviewport.size) / r.size


func _ray_ground() -> Dictionary:
	var cam := camera_rig.camera
	var mp := _sv_mouse()
	var from := cam.project_ray_origin(mp)
	var to := from + cam.project_ray_normal(mp) * 300.0
	return world.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to))


## Screen-space pick of units and interactables (sprites have no colliders).
func _pick_object():
	var cam := camera_rig.camera
	var mp := _sv_mouse()
	var best = null
	var best_d := 10.0   # pixels in the 320x240 view
	for u in all_units():
		if not u.alive and u.faction != "party":   # downed allies stay clickable (Help)
			continue
		var d := cam.unproject_position(u.global_position + Vector3(0, 0.75 if u.alive else 0.3, 0)).distance_to(mp)
		if d < best_d:
			best_d = d
			best = u
	for it in room.get_interactables():
		if it.is_trap() and not it.detected:
			continue
		var d := cam.unproject_position(it.target_point()).distance_to(mp)
		if d < best_d:
			best_d = d
			best = it
	if best == null and mode == Mode.EXPLORE:
		best = city.pick(cam, mp, best_d)   # a city cat (scripts/city/cats.gd)
	return best


func _screenshot(path: String) -> void:
	get_viewport().get_texture().get_image().save_png(path)
	hud.post("Screenshot: " + ProjectSettings.globalize_path(path))


# --- Save / load ---------------------------------------------------------------------------

func _save(slot := "quick") -> void:
	if mode != Mode.EXPLORE:
		hud.post("Can only save while exploring.")
		return
	GameState.save_game(party, slot)
	hud.post("Saved (%s)." % slot)


func load_saved_game(slot := "quick") -> void:
	if slot == "":
		slot = GameState.latest_slot()
	if not GameState.load_game(slot):
		hud.post("No save found.")
		return
	if party.map(func(u): return u.unit_id) != GameState.party_ids() or _party_ruleset != Rules.ruleset.id:
		_create_party()   # a save made with a different protagonist
	combat.abort()
	selected_ability = ""
	busy = false
	for u in party:
		for saved in GameState.party_saved:
			if saved["id"] == u.unit_id:
				_apply_saved(u, saved)
	hud.post("Loaded.")
	await load_room(GameState.current_room, "start", GameState.party_saved)


## Approval hit rules.json leave_at: play data/dialogue/leave_<id>.json if there is one, then
## they're gone for good (off the roster, flag left_<id>).
func _companion_leaves(who: String) -> void:
	if who not in GameState.roster:
		return
	while Dialogue.active:
		await Dialogue.finished
	if ResourceLoader.exists("res://data/dialogue/leave_%s.json" % who) or FileAccess.file_exists("res://data/dialogue/leave_%s.json" % who):
		Dialogue.start("leave_" + who)
		if Dialogue.active:
			await Dialogue.finished
	GameState.roster.erase(who)
	GameState.bench.erase(who)
	GameState.set_flag("left_" + who, true)
	set_companions(GameState.active.filter(func(c): return c != who))
	hud.post("%s has left the party." % str(GameState.units_db.get(who, {}).get("name", who)))


## Remember allies' HP before the room goes away (they're re-made in the next room).
func _store_allies() -> void:
	if room == null:
		return
	var alive: Array = room.get_units().filter(func(u): return u.faction == "ally" and u.alive)
	for i in GameState.allies.size():
		var a: Dictionary = GameState.allies[i]
		for u in alive:
			if u.uid == "ally_%d" % i:
				a["hp"] = u.hp


## (Re)create the allies from GameState.allies next to the leader (after room loads, joins, dismissals).
func spawn_allies() -> void:
	if room == null:
		return
	_store_allies()
	for u in room.get_units():
		if u.faction == "ally":
			room._units.remove_child(u)
			u.queue_free()
	var lead := leader()
	for i in GameState.allies.size():
		var a: Dictionary = GameState.allies[i]
		var u := Unit.new()
		u.setup(str(a["id"]), GameState.units_db.get(str(a["id"]), {}))
		u.uid = "ally_%d" % i
		u.faction = "ally"
		u.ai_role = "aggressive"
		room._units.add_child(u)
		u.global_position = (lead.global_position if lead else Vector3.ZERO) + Vector3(randf_range(-1.5, 1.5), 0, randf_range(-1.5, 1.5))
		u.snap_to_ground()
		if int(a.get("hp", -1)) > 0:
			u.hp = mini(int(a["hp"]), u.max_hp)
		u.died.connect(func(_d): GameState.allies.erase(a))
		u.update_label()


## Restore a party member from a save entry (or from the camp bench).
func _apply_saved(u: Unit, saved: Dictionary) -> void:
	for eq_slot in saved.get("equipment", {}):
		u.equipment[eq_slot] = str(saved["equipment"][eq_slot])
	u.from_save(saved.get("progress", {}))
	u.statuses = []
	for st in saved.get("statuses", []):
		u.statuses.append({"id": str(st["id"]), "rounds": int(st["rounds"])})
	u.recalc_stats()
	if int(saved["hp"]) > 0:
		u.revive(int(saved["hp"]))
	else:
		u.take_damage(u.hp)


static func _save_entry(u: Unit) -> Dictionary:
	return {"id": u.unit_id, "hp": u.hp, "pos": [u.global_position.x, u.global_position.z],
		"equipment": u.equipment.duplicate(), "statuses": u.statuses.duplicate(true), "progress": u.to_save()}


## Swap the travelling companions (camp party screen, recruits). Members who stay keep their
## node; those who leave wait on GameState.bench with their HP, gear and progress.
func set_companions(ids: Array) -> void:
	var keep := {}
	for u in party:
		if u.unit_id == "player" or u.unit_id in ids:
			keep[u.unit_id] = u
		else:
			GameState.bench[u.unit_id] = _save_entry(u)
			u.queue_free()
	GameState.active = ids.filter(func(c): return GameState.available(c)).slice(0, GameState.MAX_COMPANIONS) \
		+ GameState.active.filter(func(c): return c not in ids and not GameState.available(c))
	var anchor: Vector3 = leader().global_position if leader() and keep.has(leader().unit_id) else \
		(party[0].global_position if not party.is_empty() else Vector3.ZERO)
	var new_party: Array = []
	for id in GameState.party_ids():
		if keep.has(id):
			new_party.append(keep[id])
			continue
		var u := Unit.new()
		u.setup(id, GameState.units_db.get(id, {}))
		u.uid = id
		u.faction = "party"
		u.died.connect(_on_unit_died)
		world.add_child(u)
		u.global_position = anchor + Vector3(randf_range(-1, 1), 0, randf_range(-1, 1))
		if GameState.bench.has(id):
			_apply_saved(u, GameState.bench[id])
			GameState.bench.erase(id)
		elif not u.class_def().is_empty():
			u.catch_up(maxi(GameState.start_level, party[0].level if not party.is_empty() else 1))   # recruits arrive at the party's level
		new_party.append(u)
	party = new_party
	GameState.party_ref = party
	leader_index = 0
	_ensure_leader_alive()
	camera_rig.target = leader()
	_update_highlights()
	hud.refresh(self)   # portraits/hotbar still pointed at the benched units


func load_json_adv() -> Dictionary:
	return GameState.adventure_data() if GameState.adventure != "" else {}
