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
var _isle_test: RefCounted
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
	smoke_test = "--smoke" in OS.get_cmdline_user_args() or "--isle-test" in OS.get_cmdline_user_args() or "--brp-test" in OS.get_cmdline_user_args() or "--hunt-test" in OS.get_cmdline_user_args() or "--pbta-pack-smoke" in OS.get_cmdline_user_args() or "--shoes-test" in OS.get_cmdline_user_args() or "--ironsworn-test" in OS.get_cmdline_user_args() or "--lancer-test" in OS.get_cmdline_user_args() or "--majestic-test" in OS.get_cmdline_user_args() or "--fitd-test" in OS.get_cmdline_user_args() or "--heist-test" in OS.get_cmdline_user_args() or "--custom-test" in OS.get_cmdline_user_args() or "--campaign-test" in OS.get_cmdline_user_args() or "--reach-test" in OS.get_cmdline_user_args() or "--noir-test" in OS.get_cmdline_user_args()
	_build_viewport()
	hud = Hud.new()
	add_child(hud)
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
	var camp_at := OS.get_cmdline_user_args().find("--campaign")   # play a campaign: -- --campaign sampler [--chapter <adventure>]
	if camp_at >= 0 and camp_at + 1 < OS.get_cmdline_user_args().size() and GameState.pending_load == "":
		var ch_at := OS.get_cmdline_user_args().find("--chapter")
		GameState.start_campaign(OS.get_cmdline_user_args()[camp_at + 1], OS.get_cmdline_user_args()[ch_at + 1] if ch_at >= 0 and ch_at + 1 < OS.get_cmdline_user_args().size() else "")
	elif "--campaign-test" in OS.get_cmdline_user_args() and GameState.pending_load == "":
		GameState.start_campaign("sampler")
	var adv_at := OS.get_cmdline_user_args().find("--adventure")   # test an adventure: -- --adventure island
	if adv_at >= 0 and adv_at + 1 < OS.get_cmdline_user_args().size() and GameState.pending_load == "":
		GameState.reset(OS.get_cmdline_user_args()[adv_at + 1])
	_create_party()
	Settings.changed.connect(func(k): if k == "dither": _apply_dither())
	_apply_dither()
	if GameState.pending_load != "":
		var slot := GameState.pending_load
		GameState.pending_load = ""
		await load_saved_game(slot)
	else:
		await load_room(GameState.current_room, GameState.start_spawn)
		await _adventure_intro()
	var cut_at := OS.get_cmdline_user_args().find("--cutscene")   # Cutscene editor's Test button
	if cut_at >= 0 and cut_at + 1 < OS.get_cmdline_user_args().size():
		await cutscenes.play(OS.get_cmdline_user_args()[cut_at + 1])
	var talk_at := OS.get_cmdline_user_args().find("--talk")   # Dialogue editor's Test button
	if talk_at >= 0 and talk_at + 1 < OS.get_cmdline_user_args().size():
		_queued_dialogue = OS.get_cmdline_user_args()[talk_at + 1]
	if "--campaign-test" in OS.get_cmdline_user_args():   # -- --campaign-test
		_pbta_test = CampaignTest.new()
		_pbta_test.run(self)
	elif "--isle-test" in OS.get_cmdline_user_args():
		_isle_test = IsleTest.new()   # keep a reference, or the coroutine dies with the object
		_isle_test.run(self)
	elif "--hunt-test" in OS.get_cmdline_user_args():   # -- --adventure pbta_hunters --hunt-test
		_pbta_test = PbtaHuntTest.new()
		_pbta_test.run(self)
	elif "--pbta-pack-smoke" in OS.get_cmdline_user_args():   # -- --adventure pbta_hearth --pbta-pack-smoke
		_pbta_test = PbtaPackSmoke.new()
		_pbta_test.run(self)
	elif "--shoes-test" in OS.get_cmdline_user_args():   # -- --adventure shoes_demo --shoes-test
		_pbta_test = ShoesTest.new()
		_pbta_test.run(self)
	elif "--noir-test" in OS.get_cmdline_user_args():   # -- --adventure noir_case --noir-test
		_pbta_test = NoirTest.new()
		_pbta_test.run(self)
	elif "--heist-test" in OS.get_cmdline_user_args():   # -- --adventure mouse_heist --heist-test
		_pbta_test = HeistTest.new()
		_pbta_test.run(self)
	elif "--majestic-test" in OS.get_cmdline_user_args():   # -- --adventure majestic --majestic-test
		_pbta_test = MajesticTest.new()
		_pbta_test.run(self)
	elif "--ironsworn-test" in OS.get_cmdline_user_args():   # -- --adventure ironsworn --ironsworn-test
		_pbta_test = IronswornTest.new()
		_pbta_test.run(self)
	elif "--lancer-test" in OS.get_cmdline_user_args():   # -- --adventure lancer --lancer-test
		_pbta_test = LancerTest.new()
		_pbta_test.run(self)
	elif "--fitd-test" in OS.get_cmdline_user_args():   # -- --adventure fitd_vampires --fitd-test
		_pbta_test = FitdTest.new()
		_pbta_test.run(self)
	elif "--custom-test" in OS.get_cmdline_user_args():   # -- --adventure 24xx_derelict_data --custom-test
		_pbta_test = CustomTest.new()
		_pbta_test.run(self)
	elif "--reach-test" in OS.get_cmdline_user_args():   # -- --adventure <id> --reach-test <room>,<room>
		_pbta_test = ReachTest.new()
		_pbta_test.run(self)
	elif "--brp-test" in OS.get_cmdline_user_args():   # -- --adventure brp_horror --brp-test
		_brp_adv_test = BrpAdventureTest.new()
		_brp_adv_test.run(self)
	elif smoke_test and Rules.ruleset is RulesetBrp:   # -- --smoke --ruleset brp
		_brp_test = BrpTest.new()
		_brp_test.run(self)
	elif smoke_test:
		_run_smoke_test()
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
			var ad: Dictionary = GameState.load_json("res://data/adventures.json").get(GameState.adventure, {})
			chapter_card(str(ad.get("name", "")), str(ad.get("desc", "")), 30.0)
		elif "partymenu" in args:
			party_menu.open_menu(self)
		elif "rotate" in args:
			camera_rig.rotate_step(1)
			leader().follow_path(nav_path(leader().global_position, Vector3(2, 0, 2)))
		elif "camp" in args:
			room.get_units().map(func(u): u.faction = "neutral")   # let the camp start in room_a
			start_camp()
		for arg in args:
			if arg.begins_with("room="):
				GameState.set_flag("seen_watchpost_intro")
				await load_room(arg.substr(5), "start")
				if "sneak" in args:
					set_sneaking(true)
				if "tower" in args:
					camera_rig.target = room.get_units()[0]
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
		if "check" in args:
			await load_room("room_b", "start")
			_talk(room.get_units().filter(func(u): return u.dialogue_id != "")[0])
		var frames := 260 if "camp" in args else 120
		for i in frames:
			await get_tree().process_frame
		_screenshot("res://screenshot.png")
		get_tree().quit()


# --- Setup ---------------------------------------------------------------------------

func _build_viewport() -> void:
	var container := SubViewportContainer.new()
	container.set_anchors_preset(Control.PRESET_FULL_RECT)
	container.stretch = true
	container.stretch_shrink = 2                      # 640x480 window area -> 320x240 3D
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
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
	path_preview = PathPreview.new()
	world.add_child(path_preview)


var _party_ruleset := ""
var _brp_test: BrpTest
var _pbta_test: RefCounted
var _brp_adv_test: BrpAdventureTest   # the ruleset the party units were built under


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
	camera_rig.snap_to_target()
	_update_highlights()
	environment.ambient_light_color = room.ambient_color
	environment.ambient_light_energy = room.ambient_energy
	environment.background_color = room.background
	sun.light_energy = room.sun_energy
	sun.light_color = room.sun_color
	hud.post("Entered %s." % id)
	if not smoke_test and positions.is_empty():
		GameState.save_game(party, "auto")   # autosave on entering a room
	Audio.music(GameState.explore_music(id, room.music))
	await hud.fade(false)
	mode = Mode.EXPLORE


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
	hud.refresh(self)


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
			load_room(ex["to_room"], ex["to_spawn"])
			return
		elif _gather_msg_cooldown <= 0.0:
			hud.post("Gather your party before venturing forth.")
			_gather_msg_cooldown = 2.0

	_check_sight()
	Rules.emit_sync("explore_tick", {"main": self})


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
				Audio.sfx("spotted")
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
				Audio.sfx("spotted")
				set_sneaking(false)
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


func on_combat_ended(victory: bool) -> void:
	path_preview.clear()
	hud.set_hover("")
	for o in all_units():
		o.set_highlight("")
	Audio.music(GameState.explore_music(room.room_id, str(room.get("music")) if room.get("music") else ""))
	if victory:
		Audio.sfx("level_up")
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
		hud.post("-- Party defeated.")
		mode = Mode.BUSY
		if not smoke_test:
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
			await load_room(str(ev.get("room", GameState.current_room)), str(ev.get("spawn", "start")))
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
	var ad: Dictionary = GameState.load_json("res://data/adventures.json").get(GameState.adventure, {})
	if str(ad.get("desc", "")) != "":
		await chapter_card(str(ad.get("name", GameState.adventure)), str(ad["desc"]), 6.0)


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
	elif event.is_action_pressed("ability_next") or event.is_action_pressed("ability_prev"):
		_cycle_ability(1 if event.is_action_pressed("ability_next") else -1)
	elif event.is_action_pressed("select"):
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
	if picked is Interactable and (picked.is_container() or picked.is_door() or picked.is_trap() or picked.is_talk()):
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
	for e in provoked:
		_turn_hostile(e)
	if ambush:
		provoked = room.get_units().filter(func(e): return e.faction == "enemy")
		hud.post("Ambush! The enemy is surprised.")
		set_sneaking(false)
	if room.get_units().any(func(e): return e.faction == "enemy"):
		start_combat(provoked)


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
		hud.set_hover("%s -> %s: %d%% to hit%s%s" % [ab.get("name"), t.display_name,
			roundi(combat.hit_chance(u, ab, t) * 100), "" if mods["notes"].is_empty() else " (" + ", ".join(mods["notes"]) + ")",
			"" if in_combat() else " (starts combat)"])
	elif t is Interactable:
		rings.append([t.global_position, t.radius(), Color("#ff6a3f")])
		hud.set_hover("%s: hits everything in the ring" % t.advertise().get("label", ""))
	else:
		hud.set_hover(str(ab.get("name", "")))
	path_preview.draw_rings(rings)


# --- Picking -----------------------------------------------------------------------------

func _sv_mouse() -> Vector2:
	# Root viewport (640x480) -> low-res subviewport coordinates
	var root_size := get_viewport().get_visible_rect().size
	return get_viewport().get_mouse_position() * Vector2(subviewport.size) / root_size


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


# --- Smoke test (headless: godot --headless -- --smoke) --------------------------------------

func _run_smoke_test() -> void:
	Engine.time_scale = 6.0
	# --- items / equipment / statuses / menu
	var fighter: Unit = party[0]
	var wizard: Unit = party[2]
	var cleric: Unit = party[3]
	hud.post("[smoke] fighter AC %d speed %.0f abilities %s (expect AC 16, speed 8, has throw_firebomb)" % [fighter.ac, fighter.speed, fighter.abilities])
	wizard.equip("ring_of_regen")
	cleric.equip("ember_amulet")
	hud.post("[smoke] wizard statuses %s, cleric resists %s" % [wizard.all_status_ids(), cleric.resists])
	var burn := cleric.take_damage(8, "fire")
	hud.post("[smoke] cleric took %d from 8 fire (expect 4)" % burn)
	fighter.take_damage(6)
	hud.post("[smoke] " + ItemRules.use_consumable("healing_potion", fighter))
	hud.post("[smoke] " + ItemRules.use_consumable("elixir_of_haste", fighter) + " (none left -> empty)")
	cleric.add_status("burning", 1)
	hud.post("[smoke] tick: %s" % [cleric.tick_statuses()])
	pause_menu.open(PauseMenu.TAB_PARTY)
	for t in 3:
		pause_menu._tabs.current_tab = t
		await get_tree().process_frame
	pause_menu._sel_item = "healing_potion"
	pause_menu.refresh()
	pause_menu.close()
	hud.post("[smoke] menu opened/closed; paused=%s" % get_tree().paused)
	hud.post("[smoke] room_a: wizard opens with Fire Bolt from exploration (surprise)")
	var wiz: Unit = party[2]
	var bandit: Unit = room.get_units()[0]
	wiz.global_position = _snap_to_nav(bandit.global_position + Vector3(-6, 0, 0))
	await explore_ability_on(wiz, "fire_bolt", bandit)
	hud.post("[smoke] mode after opener=%s" % Mode.keys()[mode])
	if mode != Mode.COMBAT:
		start_combat()
	while combat.active:
		await get_tree().process_frame
	hud.post("[smoke] room_a combat over, mode=%s" % Mode.keys()[mode])
	# --- containers, drops, shop, camp
	var gold0 := GameState.gold
	for it in room.get_interactables():
		if it.is_container():
			it.open_container(self)
	hud.post("[smoke] looted chest+bags: gold %d -> %d, bags left %d" % [gold0, GameState.gold, GameState.room("room_a")["drops"].size()])
	var merchant: Unit = room.get_units().filter(func(u): return u.unit_id == "merchant")[0]
	_talk(merchant)
	await get_tree().process_frame
	Dialogue.debug_choose(0)   # [Trade]
	await get_tree().process_frame
	Dialogue.debug_choose(0)   # [Continue] -> open_shop
	await get_tree().process_frame
	hud.post("[smoke] shop open=%s paused=%s" % [shop_menu.visible, get_tree().paused])
	var pot0 := GameState.count("healing_potion")
	var r1 := shop_menu.buy("healing_potion")
	var r2 := shop_menu.sell("boots_of_speed")
	var r3 := shop_menu.buy("ember_amulet")   # 90g: may fail for gold
	shop_menu.refresh()
	hud.post("[smoke] buy='%s' sell='%s' buy2='%s' potions %d->%d gold=%d" % [r1, r2, r3, pot0, GameState.count("healing_potion"), GameState.gold])
	shop_menu.close()
	await get_tree().process_frame
	party[0].take_damage(5)
	drop_item("antidote")
	hud.post("[smoke] dropped antidote; bags=%d" % GameState.room("room_a")["drops"].size())
	start_camp()
	await get_tree().process_frame
	while mode == Mode.BUSY:
		if Dialogue.active:
			Dialogue.debug_choose(0)
		await get_tree().process_frame
	hud.post("[smoke] camp done: fighter hp %d/%d, camps=%s, flags=%s" % [party[0].hp, party[0].max_hp, GameState.get_flag("camps_made"), GameState.flags.keys()])
	for u in party:
		if not u.alive:
			u.revive(5)
	await load_room("room_b", "from_a")
	hud.post("[smoke] room_b loaded; units=%d interactables=%d surfaces=%d" % [room.get_units().size(), room.get_interactables().size(), room.get_surfaces().size()])
	# --- rules: conditions, levelling
	GameState.set_flag("approval_wizard", 4)
	hud.post("[smoke] eval: %s %s %s %s" % [Rules.eval("approval_wizard > 3 and not bandits_paid"), Rules.eval("!room_a_cleared"),
		Rules.eval("gold >= 1 or nonexistent"), Rules.eval("(camps_made == 1) and party_level == 1")])
	GameState.add_xp(2700)
	for u in party:
		while u.can_level_up():
			var p: Dictionary = u.next_level_preview()
			var choice: String = p["choose"][0]["id"] if not p["choose"].is_empty() else ""
			u.level_up(choice, "con" if p["asi"] else "")
		u.long_rest()
	for u in party:
		hud.post("[smoke] %s L%d HP %d AC %d prof +%d abil %s choices %s CON %d" % [u.display_name, u.level, u.max_hp, u.ac, u.proficiency(), u.abilities, u.choices, u.scores["con"]])
	# walk the party under the chandelier, then talk: try the duel challenge (intimidation check)
	var spots := [Vector3(1.5, 0, 0.6), Vector3(1.0, 0, -0.6), Vector3(2.2, 0, -0.4), Vector3(0.6, 0, 0.4)]
	for i in party.size():
		party[i].global_position = _snap_to_nav(spots[i])
	var npc: Unit = room.get_units().filter(func(u): return u.dialogue_id != "")[0]
	_talk(npc)
	await get_tree().process_frame
	Dialogue.debug_choose(2)   # [Intimidation DC 12] challenge to a duel
	var guard := 0
	while Dialogue.active and guard < 600:
		await get_tree().create_timer(0.05).timeout
		Dialogue.debug_choose(0)
		guard += 1
	hud.post("[smoke] check: %s  duel=%s mode=%s" % [Dialogue.last_check, GameState.get_flag("lt_duel_accepted"), Mode.keys()[mode]])
	await get_tree().process_frame
	if combat.active:
		# --- shove (both modes) on an archer, then force the duel clash
		var shove_m = Rules.modules.get("shove")
		var archer: Unit = room.get_units().filter(func(u): return u.unit_id == "bandit_archer")[0]
		var f: Unit = party[0]
		for m in ["bg3", "5e"]:
			shove_m.set_mode(m)
			f.recalc_stats()
			f.global_position = _snap_to_nav(archer.global_position + Vector3(-1.0, 0, 0))
			var before := archer.global_position
			f.has_action = true
			f.has_bonus = true
			await combat.perform_ability(f, "shove", archer)
			hud.post("[smoke] shove %s: cost=%s moved %.2f m, action=%s bonus=%s" % [m, GameState.abilities_db["shove"]["cost"],
				before.distance_to(archer.global_position), f.has_action, f.has_bonus])
		shove_m.set_mode("bg3")
		GameState.set_flag("lt_duel_accepted")
		var lt_list: Array = room.get_units().filter(func(u): return u.unit_id == "bandit_lieutenant")
		if not lt_list.is_empty() and combat.active:
			f.global_position = _snap_to_nav(lt_list[0].global_position + Vector3(-1.2, 0, 0))
			await Rules.emit("after_move", {"unit": f, "combat": combat})
			hud.post("[smoke] clash done=%s beaten=%s won_by_lt=%s combat_active=%s" % [GameState.get_flag("lt_clash_done"),
				GameState.get_flag("lt_beaten_in_duel"), GameState.get_flag("lt_won_duel"), combat.active])
	while combat.active:
		await get_tree().process_frame
	hud.post("[smoke] room_b combat over. chandelier used=%s" % GameState.is_used("room_b", "room_b_Chandelier"))
	if mode == Mode.EXPLORE:
		GameState.save_game(party)
		await load_saved_game()
		hud.post("[smoke] save/load: flags=%s inventory=%s wizard eq=%s" % [GameState.flags, GameState.inventory, party[2].equipment])
	await _smoke_phase1()
	game_over.show_screen()
	await get_tree().process_frame
	hud.post("[smoke] game over shown=%s" % game_over.visible)
	game_over.hide_screen()
	hud.post("[smoke] DONE")
	get_tree().quit()


## Phase 1 gate: every system checked directly. Lines read "[P1] <system>: PASS/FAIL ...".
func _smoke_phase1() -> void:
	var ok := func(name: String, cond: bool, detail := "") -> void:
		hud.post("[P1] %s: %s %s" % [name, "PASS" if cond else "FAIL", detail])
	combat.abort()
	for u in party:
		u.long_rest()
	# data validator (clean, then catches an injected error)
	var probs := DataValidator.validate()
	GameState.classes_db["fighter"]["levels"]["1"]["abilities"].append("no_such_ability")
	var caught := DataValidator.validate().size()
	GameState.classes_db["fighter"]["levels"]["1"]["abilities"].erase("no_such_ability")
	ok.call("validator", probs.is_empty() and caught == 1, "clean=%d injected=%d" % [probs.size(), caught])
	# character creator: build a character, install it, party = player + 3 companions, layered sprite
	var cc: Control = load("res://scenes/character_creator.tscn").instantiate()
	add_child(cc)
	cc.stats["str"] = 15
	cc.stats["cha"] = 15   # over budget: must be refused by the UI rule
	var over: bool = cc.points_left() < 0
	cc.stats = cc.preset("wizard")
	cc.cls = "wizard"
	Appearance.apply_species(cc.look, "tiefling")
	var def: Dictionary = cc.build_def()
	var species_ok: bool = "fire" in def["resists"] and ResourceLoader.exists(Appearance.layer_path("tail_bg", cc.look)) \
		and ResourceLoader.exists(Appearance.layer_path("horns", cc.look))
	cc.queue_free()
	var saved_player := GameState.player_def.duplicate(true)
	GameState.set_player(def)
	var ids := GameState.party_ids()
	GameState.set_player(saved_player)
	ok.call("creator", over and species_ok and ids.size() == 4 and ids[0] == "player" and "wizard" not in ids and party[0].unit_id == "player"
		and party[0]._anim != null and party[0]._anim.material_override is ShaderMaterial, "party %s" % [ids])
	# all 12 classes at level 10: every granted ability exists, pools sized, key mechanics work
	var cls_bad: Array = []
	for cid in GameState.classes_db:
		if cid.begins_with("_"):
			continue
		var tu := Unit.new()
		tu.setup("class_test", {"class": cid, "level": 10, "stats": GameState.classes_db[cid].get("preset", {})})
		add_child(tu)
		for a2 in tu.abilities:
			if not GameState.abilities_db.has(a2):
				cls_bad.append("%s:%s" % [cid, a2])
		for pl in GameState.classes_db[cid].get("pools", {}):
			if int(tu.pools_max.get(pl, 0)) <= 0:
				cls_bad.append("%s pool %s" % [cid, pl])
		if cid == "barbarian":
			tu.add_status("raging", 3)
			tu.temp_hp = 5
			var hp0 := tu.hp
			tu.take_damage(20, "")   # rage halves to 10, temp HP soaks 5
			if hp0 - tu.hp != 5:
				cls_bad.append("rage/temp hp: lost %d" % (hp0 - tu.hp))
		if cid == "rogue" and combat._scaled(tu, tu.status_value("sneak_attack")) != "5d6":
			cls_bad.append("sneak attack at 10: " + str(combat._scaled(tu, tu.status_value("sneak_attack"))))
		if cid == "monk" and tu.ac != 10 + tu.mod("dex") + tu.mod("wis"):
			cls_bad.append("monk unarmored AC %d" % tu.ac)
		tu.queue_free()
	ok.call("classes", cls_bad.is_empty(), "12 classes at L10 %s" % [cls_bad])
	# an area ability thrown at empty floor outside combat (target is a Vector3, not a unit)
	var bombs0 := GameState.count("firebomb")
	GameState.add_item("firebomb")
	await explore_ability_on(leader(), "throw_firebomb", leader().global_position + Vector3(0, 0, 6))
	var cond_ok := Rules.eval("never_set_quest == 0") and not Rules.eval("never_set_quest > 0") and Rules.eval("not never_set_flag")
	ok.call("conditions", cond_ok, "unset flags compare as 0")
	Portraits.clear_cache()
	var pr_ok: bool = Portraits.resolve("player")["texture"] != null and Portraits.resolve("bandit_lieutenant:angry")["texture"] != null \
		and Portraits.resolve("", "Bandit Lieutenant")["id"] == "bandit_lieutenant" and Portraits.resolve("player", "", true)["texture"] != null \
		and hud._party_slots.size() == party.size() and hud._party_slots.all(func(s): return s["tex"].texture != null)
	ok.call("portraits", pr_ok and Rules.eval("chapter >= 1"), "sprite faces, full figures, speaker-name lookup, start flags")
	await _on_dialogue_event({"type": "chapter", "title": "Chapter 2", "text": "[PLACEHOLDER]", "set": {"chapter": 2}})
	ok.call("chapter card", GameState.get_flag("chapter") == 2 and mode == Mode.EXPLORE, "")
	ok.call("ground target", GameState.count("firebomb") == bombs0, "firebomb on the floor outside combat")
	combat.abort()
	# downed outside combat: control passes on, a click helps them up
	var down: Unit = party[1]
	down.take_damage(999, "force")
	_explore_process(0.0)
	var moved_on := leader() != down
	help_up(leader(), down)
	ok.call("downed explore", moved_on and down.alive and down.hp == 1, "leader %s" % leader().display_name)
	# audio
	Audio.sfx("hit")
	Audio.music("combat")
	ok.call("audio", Audio._streams.size() >= 15, "%d synth sounds" % Audio._streams.size())
	# controls
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_Q
	var q_rot := ev.is_action("rotate_left")
	Controls.rebind("rotate_left", KEY_R)
	var r_rot := ev.is_action("rotate_left")
	Controls.rebind("rotate_left", KEY_Q)
	ok.call("controls", q_rot and not r_rot and InputMap.has_action("cursor_left"), "Q=%s after-rebind=%s" % [q_rot, r_rot])
	# settings
	Settings.set_value("text_speed", 0.0)
	Settings.set_value("wobble", false)
	var wob: float = Placeholder._material_cache.values()[0].get_shader_parameter("snap_resolution")
	Settings.set_value("wobble", true)
	ok.call("settings", FileAccess.file_exists(Settings.PATH) and wob > 1000.0, "wobble off -> snap %.0f" % wob)
	# save slots
	GameState.save_game(party, "1")
	var listed := GameState.list_saves().any(func(x): return x["slot"] == "1")
	var loaded := GameState.load_game("1")
	ok.call("save slots", listed and loaded and GameState.has_save("1"), "latest=%s" % GameState.latest_slot())

	# --- the Watchpost: cutscene, quest, door, key, trap, stealth, height, cover
	await load_room("room_c", "from_b")
	var guard := 0
	while (not GameState.get_flag("seen_watchpost_intro") or busy or Dialogue.active) and guard < 400:
		if Dialogue.active:
			Dialogue.debug_choose(0)
		await get_tree().create_timer(0.05).timeout
		guard += 1
	ok.call("cutscene", GameState.get_flag("seen_watchpost_intro") and mode == Mode.EXPLORE, "")
	ok.call("quest start", GameState.quest_stage("watchpost") == 1, "stage %d" % GameState.quest_stage("watchpost"))
	var door: Interactable = room.get_doors()[0]
	var blocked := nav_path(Vector3(3, 0, -5), Vector3(3, 0, 2))
	var stops_short: bool = blocked[blocked.size() - 1].z < -3.3
	_door_interact(door)
	var menu_up := Dialogue.active
	if Dialogue.active:
		Dialogue.debug_choose(2)   # leave it
	await get_tree().process_frame
	ok.call("locked door", stops_short and menu_up and not door.open, "path ends z=%.1f, lock menu=%s" % [blocked[blocked.size() - 1].z, menu_up])
	GameState.add_item("watch_key")
	_door_interact(door)
	var opened := nav_path(Vector3(3, 0, -5), Vector3(3, 0, 2))
	ok.call("key + door", door.open and GameState.get_flag("watch_door_open") and GameState.quest_stage("watchpost") == 2
		and opened[opened.size() - 1].z > 1.0, "quest stage %d" % GameState.quest_stage("watchpost"))
	var traps: Array = room.get_traps()
	var spike: Interactable = traps.filter(func(t): return t.kind == "spike_trap")[0]
	var rune: Interactable = traps.filter(func(t): return t.kind == "fire_rune")[0]
	rune.detected = true
	rune.disarm(self)
	var hp0: int = party[3].hp
	party[3].global_position = spike.global_position
	room.check_traps(party[3], self)
	ok.call("traps", spike.used and rune.used, "spike hit cleric %d -> %d; rune disarmed" % [hp0, party[3].hp])
	# stealth: sentry2 looks at the entrance; someone in its cone vs. behind it
	var st = Rules.modules["stealth"]
	var sentry: Unit = room.get_units().filter(func(u): return u.unit_id == "bandit")[0]
	var probe: Unit = party[1]
	probe.global_position = sentry.global_position + sentry.facing * 3.0
	var seen_front: bool = st.in_view(sentry, probe)
	probe.global_position = sentry.global_position - sentry.facing * 3.0
	var seen_back: bool = st.in_view(sentry, probe)
	set_sneaking(true)
	Rules.emit_sync("explore_tick", {"main": self})
	ok.call("stealth", seen_front and not seen_back and st._cones.size() >= 2, "front=%s back=%s cones=%d" % [seen_front, seen_back, st._cones.size()])
	set_sneaking(false)
	for i in party.size():
		party[i].global_position = _snap_to_nav(Vector3(1 + i * 0.6, 0, -1.5))
		party[i].snap_to_ground()
	# height + cover + reactions + spell slots, in a real fight
	start_combat()
	await get_tree().process_frame
	combat.abort()   # take manual control for the checks
	var archer: Unit = room.get_units().filter(func(u): return u.unit_id == "bandit_archer")[0]
	var bow: Dictionary = GameState.abilities_db["bow"]
	var hg: Dictionary = combat.attack_mods(archer, bow, party[0])
	ok.call("high ground", archer.global_position.y > 1.0 and "high ground +2" in hg["notes"], "archer y=%.2f notes=%s" % [archer.global_position.y, hg["notes"]])
	party[1].global_position = Vector3(1, 0, -2.2)
	party[0].global_position = Vector3(1, 0, 1.1)
	var cov: Dictionary = combat.attack_mods(party[1], bow, party[0])
	ok.call("cover", cov["ac"] >= 2, "notes=%s" % [cov["notes"]])
	combat.active = true
	combat.order = party.duplicate() + room.get_units().filter(func(u): return u.faction == "enemy")
	sentry.global_position = party[0].global_position + Vector3(1.0, 0, 0)
	sentry.has_reaction = true
	party[0].movement_left = 9.0
	var plan: Dictionary = combat.plan_move(party[0], party[0].global_position + Vector3(-4, 0, 0))
	var warns: Array = combat.plan_info(party[0], plan)["warnings"]
	await combat.execute_move(party[0], plan)
	ok.call("reactions", not sentry.has_reaction and not warns.is_empty(), "warning=%s" % [warns])
	var wiz: Unit = party[2]
	var used0: int = wiz.slots_used[0]
	wiz.has_action = true
	await combat.perform_ability(wiz, "magic_missile", sentry if sentry.alive else archer)
	var used1: int = wiz.slots_used[0]
	wiz.long_rest()
	ok.call("spell slots", used1 == used0 + 1 and wiz.slots_used[0] == 0, "L1 used %d -> %d -> rest %d (%s)" % [used0, used1, wiz.slots_used[0], wiz.slots_text()])
	combat.abort()
	# finish the room with AI on both sides -> quest complete, approval line
	GameState.add_flag("approval_cleric", 2)
	for u in party:
		u.long_rest()
	mode = Mode.EXPLORE
	start_combat()
	guard = 0
	while combat.active and guard < 4000:
		await get_tree().process_frame
		guard += 1
	ok.call("quest complete", GameState.quest_stage("watchpost") == 99 or not party.any(func(u): return u.alive),
		"stage %d (party %s)" % [GameState.quest_stage("watchpost"), "won" if GameState.get_flag("room_c_cleared") else "lost"])
	pause_menu.open(PauseMenu.TAB_JOURNAL)
	await get_tree().process_frame
	var jt: String = pause_menu._journal.text
	ok.call("journal", "Watchpost" in jt and party.filter(func(u): return u.unit_id != "player").all(func(u): return u.display_name in jt), "")
	# SRD monsters: every one spawns with its abilities; immunity, Pack Tactics and innate spells work
	var mon_bad: Array = []
	var mons := {}
	for mid in GameState.units_db:
		var md = GameState.units_db[mid]
		if not (md is Dictionary and md.has("srd")):
			continue
		var mu := Unit.new()
		mu.setup(mid, md)
		mu.faction = "enemy"
		room._units.add_child(mu)
		mons[mid] = mu
		if mu.abilities.is_empty() or mu.hp <= 0:
			mon_bad.append(mid)
	var zhp: int = mons["zombie"].hp
	mons["zombie"].take_damage(5, "poison")
	var w1: Unit = mons["wolf"]
	var w2: Unit = mons["dire_wolf"]
	w1.global_position = party[0].global_position + Vector3(1, 0, 0)
	w2.global_position = party[0].global_position + Vector3(-1, 0, 0)
	var pack: Dictionary = combat.attack_advantage(w1, GameState.abilities_db["wolf_bite"], party[0])
	var fan: Unit = mons["cult_fanatic"]
	fan.has_action = true
	var hold_ok: bool = fan.can_use("hold_person")
	fan.has_action = true
	fan.spend("hold_person")
	fan.has_action = true
	var hold_after: bool = fan.can_use("hold_person")
	ok.call("monsters", mon_bad.is_empty() and mons.size() >= 30 and mons["zombie"].hp == zhp and pack.get("adv", false) and hold_ok and not hold_after,
		"%d spawned bad=%s zombie %d->%d pack=%s hold %s->%s" % [mons.size(), mon_bad, zhp, mons["zombie"].hp, pack.get("adv", false), hold_ok, hold_after])
	for mu in mons.values():
		room._units.remove_child(mu)
		mu.free()
	# approval: only companions in the party react; tiers; leaving at the threshold
	var here_c: String = party[1].unit_id
	var away_c: String = GameState.roster.filter(func(c): return GameState.available(c) and c not in GameState.party_ids())[0]
	var a0: int = int(GameState.flags.get("approval_" + here_c, 0))
	var b0: int = int(GameState.flags.get("approval_" + away_c, 0))
	GameState.flags["approval_" + here_c] = 0
	a0 = 0
	GameState.approve({here_c: 5, away_c: 5})
	var appr_ok: bool = int(GameState.flags.get("approval_" + here_c, 0)) == a0 + 5 and int(GameState.flags.get("approval_" + away_c, 0)) == b0 \
		and GameState.approval_mood(here_c) == "friendly"
	GameState.approve({here_c: -50})
	await get_tree().process_frame
	await get_tree().process_frame
	var left_ok: bool = here_c not in GameState.roster and here_c not in GameState.party_ids() and GameState.get_flag("left_" + here_c) \
		and not party.any(func(pu): return pu.unit_id == here_c) and int(GameState.flags.get("approval_" + here_c, 0)) == -20
	ok.call("approval", appr_ok and left_ok, "%s %+d -> %s, then left=%s, party %d" % [here_c, a0 + 5, GameState.approval_mood(here_c), left_ok, party.size()])
	GameState.roster.append(here_c)   # undo for the checks below
	GameState.flags["approval_" + here_c] = 0
	GameState.flags.erase("left_" + here_c)
	set_companions(GameState.active + [here_c])
	# prepared spells: SRD counts, list-only picks, swaps change the abilities, saved with the unit
	var wz := Unit.new()
	wz.setup("wizard", GameState.units_db["wizard"])
	add_child(wz)
	var lim: Dictionary = wz.spell_limits()
	var auto_ok: bool = int(lim["cantrips"]) == 3 and wz.cantrips.size() == 3 and wz.prepared.size() == int(lim["prepared"]) \
		and "magic_missile" in wz.prepared and "fire_bolt" in wz.abilities and "fireball" not in wz.learnable(false)
	var swap_ok: bool = wz.set_spells(wz.cantrips, ["sleep"]) and "sleep" in wz.abilities and not "magic_missile" in wz.abilities \
		and not wz.set_spells(wz.cantrips, ["fireball"]) and not wz.set_spells(["fire_bolt", "ray_of_frost", "shocking_grasp", "sleep"], [])
	var saved_sp: Dictionary = wz.to_save()
	var wz2 := Unit.new()
	wz2.setup("wizard", GameState.units_db["wizard"])
	add_child(wz2)
	wz2.from_save(saved_sp)
	wz2.recalc_stats()
	for i in 4:
		wz2.level_up()
	var spell_ok: bool = auto_ok and swap_ok and wz2.prepared.has("sleep") and "fireball" in wz2.learnable(false) \
		and wz2.prepared.size() == int(wz2.spell_limits()["prepared"])
	ok.call("spells", spell_ok, "L1 %s cantrips %s prepared %s; L5 prepared %s" % [lim, wz.cantrips, ["sleep"], wz2.prepared])
	wz.free()
	wz2.free()
	# weapons and armor: the equipped weapon sets the Attack's dice; SRD armor + shield set AC
	var ftr := Unit.new()
	ftr.setup("fighter", GameState.units_db["fighter"])
	add_child(ftr)
	var w1h: String = str(ftr.ability("melee")["damage"])
	var ac_sh: int = ftr.ac
	ftr.equipment["shield"] = ""
	ftr.recalc_stats()
	var w2h: String = str(ftr.ability("melee")["damage"])
	ftr.equipment["weapon"] = "longsword_plus1"
	var mag: Dictionary = ftr.ability("melee")
	var rgr := Unit.new()
	rgr.setup("ranger", GameState.units_db["ranger"])
	add_child(rgr)
	var bowr: float = float(rgr.ability("bow")["range"])
	var wm = Rules.modules.get("weapon_mastery")
	var mast_ok: bool = wm == null or (wm.mastered(ftr) == ["longsword_plus1", "light_crossbow"] and wm.mastery_of(ftr, ftr.ability("melee")) == "sap" \
		and wm.mastery_of(rgr, rgr.ability("bow")) == "slow")
	ftr.global_position = party[0].global_position + Vector3(0, 0, 30)
	var dummy := Unit.new()
	dummy.setup("bandit", GameState.units_db["bandit"])
	dummy.faction = "enemy"
	add_child(dummy)
	dummy.global_position = ftr.global_position + Vector3(1, 0, 0)
	dummy.max_hp = 999
	dummy.hp = 999
	var sapped := false
	for i in 12:
		combat._resolve_hit(ftr, ftr.ability("melee"), "test", dummy)
		sapped = sapped or dummy.all_status_ids().has("sapped")
	mast_ok = mast_ok and (wm == null or sapped)
	dummy.free()
	ok.call("weapons", mast_ok and w1h == "1d8+MOD" and w2h == "1d10+MOD" and ac_sh == 18 and ftr.ac == 16 and int(mag["magic"]) == 1 \
		and str(mag["damage"]).ends_with("+1") and bowr == 24.0 and str(rgr.ability("bow")["stat"]) == "dex",
		"longsword %s / two-handed %s, AC %d -> %d, +1 %s, longbow %.0f m, mastery %s" % [w1h, w2h, ac_sh, ftr.ac, mag["damage"], bowr, mast_ok])
	ftr.free()
	rgr.free()
	# recruitment and party choice: swap companions (benched state kept), recruit into a full party,
	# conditional spawn of the room_b warlock
	var before: Array = GameState.party_ids()
	var swap_out: Unit = party[1]
	var out_id: String = swap_out.unit_id
	swap_out.take_damage(3)
	var out_hp: int = swap_out.hp
	var pick: Array = GameState.roster.filter(func(c): return GameState.available(c) and c not in before).slice(0, 3)
	set_companions(pick)
	await get_tree().process_frame
	var swapped_ok: bool = party.size() == 4 and party.slice(1).map(func(u): return u.unit_id) == pick \
		and GameState.bench.has(out_id) and int(GameState.bench[out_id]["hp"]) == out_hp
	swapped_ok = swapped_ok and Rules.eval("with_%s and not with_%s" % [pick[0], out_id]) \
		and Dialogue.pick_speaker([out_id, pick[1], pick[0]]) == pick[1]   # "from": whoever's along speaks
	set_companions(before.filter(func(c): return c != "player"))
	await get_tree().process_frame
	var back: Unit = party.filter(func(u): return u.unit_id == out_id)[0] if party.any(func(u): return u.unit_id == out_id) else null
	var hidden_before: bool = not Rules.eval("quest_watch == 99") or GameState.get_flag("quest_watch") == 99
	var rec: String = GameState.recruit("warlock") if not "warlock" in GameState.roster else "camp"
	ok.call("recruitment", swapped_ok and back != null and back.hp == out_hp and GameState.party_ids() == before and rec == "camp" \
		and "warlock" in GameState.roster and hidden_before,
		"swap %s -> %s, %s hp %d, recruit=%s" % [before, pick, out_id, out_hp, rec])
	pause_menu.close()


func load_json_adv() -> Dictionary:
	return GameState.load_json("res://data/adventures.json").get(GameState.adventure, {}) if GameState.adventure != "" else {}
