class_name TestRunner
extends RefCounted
## Headless test entry points: `godot --headless --path . --quit-after 90000 -- <flag>`.
## TESTS maps each command-line flag to its script (scripts/tests/*.gd, each with run(main));
## the first flag present wins, in this order. `--smoke` runs the 5e smoke test below (or BrpTest
## under `--ruleset custom --system brp`). `--pack-test` is separate: it runs from the title screen (scripts/pack_cli.gd).
## To add a test: write scripts/tests/<name>.gd with `func run(m) -> void`, add its flag here.

const Main := preload("res://scripts/main.gd")

const TESTS := {
	"--campaign-test": "res://scripts/tests/campaign_test.gd",        # -- --campaign-test
	"--event-test": "res://scripts/tests/event_test.gd",              # -- --event-test
	"--isle-test": "res://scripts/tests/isle_test.gd",                # -- --adventure island --isle-test clan
	"--hunt-test": "res://scripts/tests/pbta_hunt_test.gd",           # -- --adventure pbta_hunters --hunt-test
	"--pbta-pack-smoke": "res://scripts/tests/pbta_pack_smoke.gd",    # -- --adventure pbta_hunters --pbta-pack-smoke
	"--shoes-test": "res://scripts/tests/shoes_test.gd",              # -- --adventure shoes_demo --shoes-test
	"--noir-test": "res://scripts/tests/noir_test.gd",                # -- --adventure noir_case --noir-test
	"--heist-test": "res://scripts/tests/heist_test.gd",              # -- --adventure mouse_heist --heist-test
	"--majestic-test": "res://scripts/tests/majestic_test.gd",        # -- --adventure majestic --majestic-test
	"--ironsworn-test": "res://scripts/tests/ironsworn_test.gd",      # -- --adventure ironsworn --ironsworn-test
	"--lancer-test": "res://scripts/tests/lancer_test.gd",            # -- --adventure lancer --lancer-test
	"--fitd-test": "res://scripts/tests/fitd_test.gd",                # -- --adventure fitd_vampires --fitd-test
	"--custom-test": "res://scripts/tests/custom_test.gd",            # -- --adventure 24xx_derelict --custom-test
	"--reach-test": "res://scripts/tests/reach_test.gd",              # -- --adventure <id> --reach-test <room>,<room>
	"--occ-test": "res://scripts/tests/occ_test.gd",                  # -- --adventure occ_noir --occ-test bargain|fight
	"--brp-test": "res://scripts/tests/brp_adventure_test.gd",        # -- --adventure brp_horror --brp-test
	"--cellar-test": "res://scripts/tests/cellar_test.gd",            # -- --adventure cellar --cellar-test
	"--worldgen-test": "res://scripts/tests/worldgen_test.gd",        # -- --worldgen-test (generates the example campaign, plays it)
	"--silk-test": "res://scripts/tests/silk_test.gd",                # -- --adventure silk_city --silk-test (walk check, city systems, main quest paths, crime)
	"--flicker-test": "res://scripts/tests/flicker_test.gd",          # -- --adventure <id> --flicker-test room@x,y,z@size;... (needs a display)
	"--silk-shots": "res://scripts/tests/silk_shots.gd",              # -- --adventure silk_city --silk-shots <dir> (needs a display)
	"--name-gen": "res://scripts/tests/name_gen_test.gd",             # -- --adventure silk_city --name-gen <seed> (markov_name draws)
}

var main: Main
var _test: RefCounted   # keep a reference, or the test's coroutine dies with the object


## True when the command line asks for any scripted run (main.smoke_test: AI plays the party).
static func requested(args := OS.get_cmdline_user_args()) -> bool:
	return "--smoke" in args or TESTS.keys().any(func(f): return f in args)


## Starts the requested test, if any. Returns false when there is none (normal play).
func start(m: Main) -> bool:
	main = m
	var args := OS.get_cmdline_user_args()
	for flag in TESTS:
		if flag in args:
			_test = load(TESTS[flag]).new()
			_test.run(main)
			return true
	if "--smoke" in args:
		if Rules.ruleset is RulesetCustom and (Rules.ruleset as RulesetCustom).family() == "percentile":   # -- --smoke --ruleset custom --system brp
			_test = BrpTest.new()
			_test.run(main)
		else:
			_run_smoke_test()
		return true
	return false


# --- Smoke test (5e: godot --headless -- --smoke) ---------------------------------------------

func _run_smoke_test() -> void:
	Engine.time_scale = 6.0
	# --- items / equipment / statuses / menu
	var fighter: Unit = main.party[0]
	var wizard: Unit = main.party[2]
	var cleric: Unit = main.party[3]
	main.hud.post("[smoke] fighter AC %d speed %.0f abilities %s (expect AC 16, speed 8, has throw_firebomb)" % [fighter.ac, fighter.speed, fighter.abilities])
	wizard.equip("ring_of_regen")
	cleric.equip("ember_amulet")
	main.hud.post("[smoke] wizard statuses %s, cleric resists %s" % [wizard.all_status_ids(), cleric.resists])
	var burn := cleric.take_damage(8, "fire")
	main.hud.post("[smoke] cleric took %d from 8 fire (expect 4)" % burn)
	fighter.take_damage(6)
	main.hud.post("[smoke] " + ItemRules.use_consumable("healing_potion", fighter))
	main.hud.post("[smoke] " + ItemRules.use_consumable("elixir_of_haste", fighter) + " (none left -> empty)")
	cleric.add_status("burning", 1)
	main.hud.post("[smoke] tick: %s" % [cleric.tick_statuses()])
	main.pause_menu.open(PauseMenu.TAB_PARTY)
	for t in 3:
		main.pause_menu._tabs.current_tab = t
		await main.get_tree().process_frame
	main.pause_menu._sel_item = "healing_potion"
	main.pause_menu.refresh()
	main.pause_menu.close()
	main.hud.post("[smoke] menu opened/closed; paused=%s" % main.get_tree().paused)
	main.hud.post("[smoke] room_a: wizard opens with Fire Bolt from exploration (surprise)")
	var wiz: Unit = main.party[2]
	var bandit: Unit = main.room.get_units()[0]
	wiz.global_position = main._snap_to_nav(bandit.global_position + Vector3(-6, 0, 0))
	await main.explore_ability_on(wiz, "fire_bolt", bandit)
	main.hud.post("[smoke] mode after opener=%s" % Main.Mode.keys()[main.mode])
	if main.mode != Main.Mode.COMBAT:
		main.start_combat()
	while main.combat.active:
		await main.get_tree().process_frame
	main.hud.post("[smoke] room_a combat over, mode=%s" % Main.Mode.keys()[main.mode])
	# --- containers, drops, shop, camp
	var gold0 := GameState.gold
	for it in main.room.get_interactables():
		if it.is_container():
			it.open_container(main)
	main.hud.post("[smoke] looted chest+bags: gold %d -> %d, bags left %d" % [gold0, GameState.gold, GameState.room("room_a")["drops"].size()])
	var merchant: Unit = main.room.get_units().filter(func(u): return u.unit_id == "merchant")[0]
	main._talk(merchant)
	await main.get_tree().process_frame
	Dialogue.debug_choose(0)   # [Trade]
	await main.get_tree().process_frame
	Dialogue.debug_choose(0)   # [Continue] -> open_shop
	await main.get_tree().process_frame
	main.hud.post("[smoke] shop open=%s paused=%s" % [main.shop_menu.visible, main.get_tree().paused])
	var pot0 := GameState.count("healing_potion")
	var r1 := main.shop_menu.buy("healing_potion")
	var r2 := main.shop_menu.sell("boots_of_speed")
	var r3 := main.shop_menu.buy("ember_amulet")   # 90g: may fail for gold
	main.shop_menu.refresh()
	main.hud.post("[smoke] buy='%s' sell='%s' buy2='%s' potions %d->%d gold=%d" % [r1, r2, r3, pot0, GameState.count("healing_potion"), GameState.gold])
	main.shop_menu.close()
	await main.get_tree().process_frame
	main.party[0].take_damage(5)
	main.drop_item("antidote")
	main.hud.post("[smoke] dropped antidote; bags=%d" % GameState.room("room_a")["drops"].size())
	main.start_camp()
	await main.get_tree().process_frame
	while main.mode == Main.Mode.BUSY:
		if Dialogue.active:
			Dialogue.debug_choose(0)
		await main.get_tree().process_frame
	main.hud.post("[smoke] camp done: fighter hp %d/%d, camps=%s, flags=%s" % [main.party[0].hp, main.party[0].max_hp, GameState.get_flag("camps_made"), GameState.flags.keys()])
	for u in main.party:
		if not u.alive:
			u.revive(5)
	await main.load_room("room_b", "from_a")
	main.hud.post("[smoke] room_b loaded; units=%d interactables=%d surfaces=%d" % [main.room.get_units().size(), main.room.get_interactables().size(), main.room.get_surfaces().size()])
	# --- rules: conditions, levelling
	GameState.set_flag("approval_wizard", 4)
	main.hud.post("[smoke] eval: %s %s %s %s" % [Rules.eval("approval_wizard > 3 and not bandits_paid"), Rules.eval("!room_a_cleared"),
		Rules.eval("gold >= 1 or nonexistent"), Rules.eval("(camps_made == 1) and party_level == 1")])
	GameState.add_xp(2700)
	for u in main.party:
		while u.can_level_up():
			var p: Dictionary = u.next_level_preview()
			var choice: String = p["choose"][0]["id"] if not p["choose"].is_empty() else ""
			u.level_up(choice, "con" if p["asi"] else "")
		u.long_rest()
	for u in main.party:
		main.hud.post("[smoke] %s L%d HP %d AC %d prof +%d abil %s choices %s CON %d" % [u.display_name, u.level, u.max_hp, u.ac, u.proficiency(), u.abilities, u.choices, u.scores["con"]])
	# walk the main.party under the chandelier, then talk: try the duel challenge (intimidation check)
	var spots := [Vector3(1.5, 0, 0.6), Vector3(1.0, 0, -0.6), Vector3(2.2, 0, -0.4), Vector3(0.6, 0, 0.4)]
	for i in main.party.size():
		main.party[i].global_position = main._snap_to_nav(spots[i])
	var npc: Unit = main.room.get_units().filter(func(u): return u.dialogue_id != "")[0]
	main._talk(npc)
	await main.get_tree().process_frame
	Dialogue.debug_choose(2)   # [Intimidation DC 12] challenge to a duel
	var guard := 0
	while Dialogue.active and guard < 600:
		await main.get_tree().create_timer(0.05).timeout
		Dialogue.debug_choose(0)
		guard += 1
	main.hud.post("[smoke] check: %s  duel=%s mode=%s" % [Dialogue.last_check, GameState.get_flag("lt_duel_accepted"), Main.Mode.keys()[main.mode]])
	await main.get_tree().process_frame
	if main.combat.active:
		# --- shove (both modes) on an archer, then force the duel clash
		var shove_m = Rules.modules.get("shove")
		var archer: Unit = main.room.get_units().filter(func(u): return u.unit_id == "bandit_archer")[0]
		var f: Unit = main.party[0]
		for m in ["bg3", "5e"]:
			shove_m.set_mode(m)
			f.recalc_stats()
			f.global_position = main._snap_to_nav(archer.global_position + Vector3(-1.0, 0, 0))
			var before := archer.global_position
			f.has_action = true
			f.has_bonus = true
			await main.combat.perform_ability(f, "shove", archer)
			main.hud.post("[smoke] shove %s: cost=%s moved %.2f m, action=%s bonus=%s" % [m, GameState.abilities_db["shove"]["cost"],
				before.distance_to(archer.global_position), f.has_action, f.has_bonus])
		shove_m.set_mode("bg3")
		GameState.set_flag("lt_duel_accepted")
		var lt_list: Array = main.room.get_units().filter(func(u): return u.unit_id == "bandit_lieutenant")
		if not lt_list.is_empty() and main.combat.active:
			f.global_position = main._snap_to_nav(lt_list[0].global_position + Vector3(-1.2, 0, 0))
			await Rules.emit("after_move", {"unit": f, "combat": main.combat})
			main.hud.post("[smoke] clash done=%s beaten=%s won_by_lt=%s combat_active=%s" % [GameState.get_flag("lt_clash_done"),
				GameState.get_flag("lt_beaten_in_duel"), GameState.get_flag("lt_won_duel"), main.combat.active])
	while main.combat.active:
		await main.get_tree().process_frame
	main.hud.post("[smoke] room_b combat over. chandelier used=%s" % GameState.is_used("room_b", "room_b_Chandelier"))
	if main.mode == Main.Mode.EXPLORE:
		GameState.save_game(main.party)
		await main.load_saved_game()
		main.hud.post("[smoke] save/load: flags=%s inventory=%s wizard eq=%s" % [GameState.flags, GameState.inventory, main.party[2].equipment])
	await _smoke_phase1()
	main.game_over.show_screen()
	await main.get_tree().process_frame
	main.hud.post("[smoke] game over shown=%s" % main.game_over.visible)
	main.game_over.hide_screen()
	main.hud.post("[smoke] DONE")
	main.get_tree().quit()


## Phase 1 gate: every system checked directly. Lines read "[P1] <system>: PASS/FAIL ...".
func _smoke_phase1() -> void:
	var ok := func(name: String, cond: bool, detail := "") -> void:
		main.hud.post("[P1] %s: %s %s" % [name, "PASS" if cond else "FAIL", detail])
	main.combat.abort()
	for u in main.party:
		u.long_rest()
	# data validator (clean, then catches an injected error)
	var probs := DataValidator.validate()
	GameState.classes_db["fighter"]["levels"]["1"]["abilities"].append("no_such_ability")
	var caught := DataValidator.validate().size()
	GameState.classes_db["fighter"]["levels"]["1"]["abilities"].erase("no_such_ability")
	ok.call("validator", probs.is_empty() and caught == 1, "clean=%d injected=%d" % [probs.size(), caught])
	# character creator: build a character, install it, main.party = player + 3 companions (same class allowed), layered sprite
	var cc: Control = load("res://scenes/character_creator.tscn").instantiate()
	main.add_child(cc)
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
	ok.call("creator", over and species_ok and ids.size() == 4 and ids[0] == "player" and main.party[0].unit_id == "player"
		and main.party[0]._anim != null and main.party[0]._anim.material_override is ShaderMaterial, "party %s" % [ids])
	# all 12 classes at level 10: every granted ability exists, pools sized, key mechanics work
	var cls_bad: Array = []
	for cid in GameState.classes_db:
		if cid.begins_with("_"):
			continue
		var tu := Unit.new()
		tu.setup("class_test", {"class": cid, "level": 10, "stats": GameState.classes_db[cid].get("preset", {})})
		main.add_child(tu)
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
		if cid == "rogue" and main.combat._scaled(tu, tu.status_value("sneak_attack")) != "5d6":
			cls_bad.append("sneak attack at 10: " + str(main.combat._scaled(tu, tu.status_value("sneak_attack"))))
		if cid == "monk" and tu.ac != 10 + tu.mod("dex") + tu.mod("wis"):
			cls_bad.append("monk unarmored AC %d" % tu.ac)
		tu.queue_free()
	ok.call("classes", cls_bad.is_empty(), "12 classes at L10 %s" % [cls_bad])
	# an area ability thrown at empty floor outside main.combat (target is a Vector3, not a unit)
	var bombs0 := GameState.count("firebomb")
	GameState.add_item("firebomb")
	await main.explore_ability_on(main.leader(), "throw_firebomb", main.leader().global_position + Vector3(0, 0, 6))
	var cond_ok := Rules.eval("never_set_quest == 0") and not Rules.eval("never_set_quest > 0") and Rules.eval("not never_set_flag")
	ok.call("conditions", cond_ok, "unset flags compare as 0")
	Portraits.clear_cache()
	var pr_ok: bool = Portraits.resolve("player")["texture"] != null and Portraits.resolve("bandit_lieutenant:angry")["texture"] != null \
		and Portraits.resolve("", "Bandit Lieutenant")["id"] == "bandit_lieutenant" and Portraits.resolve("player", "", true)["texture"] != null \
		and main.hud._party_slots.size() == main.party.size() and main.hud._party_slots.all(func(s): return s["tex"].texture != null)
	ok.call("portraits", pr_ok and Rules.eval("chapter >= 1"), "sprite faces, full figures, speaker-name lookup, start flags")
	await main._on_dialogue_event({"type": "chapter", "title": "Chapter 2", "text": "[PLACEHOLDER]", "set": {"chapter": 2}})
	ok.call("chapter card", GameState.get_flag("chapter") == 2 and main.mode == Main.Mode.EXPLORE, "")
	ok.call("ground target", GameState.count("firebomb") == bombs0, "firebomb on the floor outside combat")
	main.combat.abort()
	# downed outside main.combat: control passes on, a click helps them up
	var down: Unit = main.party[1]
	down.take_damage(999, "force")
	main._explore_process(0.0)
	var moved_on := main.leader() != down
	main.help_up(main.leader(), down)
	ok.call("downed explore", moved_on and down.alive and down.hp == 1, "leader %s" % main.leader().display_name)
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
	# reveal on demand: nothing marked until the reveal key / eye toggle, then on-screen usable things are
	var marked := func() -> int:
		main._update_reveal()
		return main.room.get_interactables().filter(func(i): return i._reveal != null and i._reveal.visible).size() \
			+ main.room.get_units().filter(func(u): return u._reveal != null and u._reveal.visible).size()
	var mode0 = main.mode
	main.mode = Main.Mode.EXPLORE
	var off_n: int = marked.call()
	main.reveal_toggled = true
	var on_n: int = marked.call()
	main.reveal_toggled = false
	var off2: int = marked.call()
	main.mode = mode0
	ok.call("controls", q_rot and not r_rot and InputMap.has_action("cursor_left") and InputMap.has_action("reveal") and off_n == 0 and on_n > 0 and off2 == 0,
		"Q=%s after-rebind=%s reveal off/on/off=%d/%d/%d" % [q_rot, r_rot, off_n, on_n, off2])
	# settings
	Settings.set_value("text_speed", 0.0)
	Settings.set_value("wobble", false)
	var wob: float = Placeholder._material_cache.values()[0].get_shader_parameter("snap_resolution")
	Settings.set_value("wobble", true)
	ok.call("settings", FileAccess.file_exists(Settings.PATH) and wob > 1000.0, "wobble off -> snap %.0f" % wob)
	# save slots
	GameState.save_game(main.party, "1")
	var listed := GameState.list_saves().any(func(x): return x["slot"] == "1")
	var loaded := GameState.load_game("1")
	ok.call("save slots", listed and loaded and GameState.has_save("1"), "latest=%s" % GameState.latest_slot())

	# --- the Watchpost: cutscene, quest, door, key, trap, stealth, height, cover
	await main.load_room("room_c", "from_b")
	var guard := 0
	while (not GameState.get_flag("seen_watchpost_intro") or main.busy or Dialogue.active) and guard < 400:
		if Dialogue.active:
			Dialogue.debug_choose(0)
		await main.get_tree().create_timer(0.05).timeout
		guard += 1
	ok.call("cutscene", GameState.get_flag("seen_watchpost_intro") and main.mode == Main.Mode.EXPLORE, "")
	ok.call("quest start", GameState.quest_stage("watchpost") == 1, "stage %d" % GameState.quest_stage("watchpost"))
	var door: Interactable = main.room.get_doors()[0]
	var blocked := main.nav_path(Vector3(3, 0, -5), Vector3(3, 0, 2))
	var stops_short: bool = blocked[blocked.size() - 1].z < -3.3
	main._door_interact(door)
	var menu_up := Dialogue.active
	if Dialogue.active:
		Dialogue.debug_choose(2)   # leave it
	await main.get_tree().process_frame
	ok.call("locked door", stops_short and menu_up and not door.open, "path ends z=%.1f, lock menu=%s" % [blocked[blocked.size() - 1].z, menu_up])
	GameState.add_item("watch_key")
	main._door_interact(door)
	var opened := main.nav_path(Vector3(3, 0, -5), Vector3(3, 0, 2))
	ok.call("key + door", door.open and GameState.get_flag("watch_door_open") and GameState.quest_stage("watchpost") == 2
		and opened[opened.size() - 1].z > 1.0, "quest stage %d" % GameState.quest_stage("watchpost"))
	var traps: Array = main.room.get_traps()
	var spike: Interactable = traps.filter(func(t): return t.kind == "spike_trap")[0]
	var rune: Interactable = traps.filter(func(t): return t.kind == "fire_rune")[0]
	rune.detected = true
	rune.disarm(main)
	var hp0: int = main.party[3].hp
	main.party[3].global_position = spike.global_position
	main.room.check_traps(main.party[3], main)
	ok.call("traps", spike.used and rune.used, "spike hit cleric %d -> %d; rune disarmed" % [hp0, main.party[3].hp])
	# stealth: sentry2 looks at the entrance; someone in its cone vs. behind it
	var st = Rules.modules["stealth"]
	var sentry: Unit = main.room.get_units().filter(func(u): return u.unit_id == "bandit")[0]
	var probe: Unit = main.party[1]
	probe.global_position = sentry.global_position + sentry.facing * 3.0
	var seen_front: bool = st.in_view(sentry, probe)
	probe.global_position = sentry.global_position - sentry.facing * 3.0
	var seen_back: bool = st.in_view(sentry, probe)
	main.set_sneaking(true)
	Rules.emit_sync("explore_tick", {"main": main})
	ok.call("stealth", seen_front and not seen_back and st._cones.size() >= 2, "front=%s back=%s cones=%d" % [seen_front, seen_back, st._cones.size()])
	main.set_sneaking(false)
	for i in main.party.size():
		main.party[i].global_position = main._snap_to_nav(Vector3(1 + i * 0.6, 0, -1.5))
		main.party[i].snap_to_ground()
	# height + cover + reactions + spell slots, in a real fight
	main.start_combat()
	await main.get_tree().process_frame
	main.combat.abort()   # take manual control for the checks
	var archer: Unit = main.room.get_units().filter(func(u): return u.unit_id == "bandit_archer")[0]
	var bow: Dictionary = GameState.abilities_db["bow"]
	var hg: Dictionary = main.combat.attack_mods(archer, bow, main.party[0])
	ok.call("high ground", archer.global_position.y > 1.0 and "high ground +2" in hg["notes"], "archer y=%.2f notes=%s" % [archer.global_position.y, hg["notes"]])
	main.party[1].global_position = Vector3(1, 0, -2.2)
	main.party[0].global_position = Vector3(1, 0, 1.1)
	var cov: Dictionary = main.combat.attack_mods(main.party[1], bow, main.party[0])
	ok.call("cover", cov["ac"] >= 2, "notes=%s" % [cov["notes"]])
	main.combat.active = true
	main.combat.order = main.party.duplicate() + main.room.get_units().filter(func(u): return u.faction == "enemy")
	sentry.global_position = main.party[0].global_position + Vector3(1.0, 0, 0)
	sentry.has_reaction = true
	main.party[0].movement_left = 9.0
	var plan: Dictionary = main.combat.plan_move(main.party[0], main.party[0].global_position + Vector3(-4, 0, 0))
	var warns: Array = main.combat.plan_info(main.party[0], plan)["warnings"]
	await main.combat.execute_move(main.party[0], plan)
	ok.call("reactions", not sentry.has_reaction and not warns.is_empty(), "warning=%s" % [warns])
	var wiz: Unit = main.party[2]
	var used0: int = wiz.slots_used[0]
	wiz.has_action = true
	await main.combat.perform_ability(wiz, "magic_missile", sentry if sentry.alive else archer)
	var used1: int = wiz.slots_used[0]
	for i in wiz.slots_used.size():
		wiz.slots_used[i] = wiz.slots_max[i]   # out of slots: blocked in and out of combat (menus grey it out)
	var no_slot: bool = not wiz.can_use("magic_missile") and wiz.use_block_reason("magic_missile", false) != ""
	wiz.long_rest()
	ok.call("spell slots", used1 == used0 + 1 and no_slot and wiz.slots_used[0] == 0, "L1 used %d -> %d, empty blocked=%s -> rest %d (%s)" % [used0, used1, no_slot, wiz.slots_used[0], wiz.slots_text()])
	main.combat.abort()
	# finish the main.room with AI on both sides -> quest complete, approval line
	GameState.add_flag("approval_cleric", 2)
	for u in main.party:
		u.long_rest()
	main.mode = Main.Mode.EXPLORE
	main.start_combat()
	guard = 0
	while main.combat.active and guard < 4000:
		await main.get_tree().process_frame
		guard += 1
	ok.call("quest complete", GameState.quest_stage("watchpost") == 99 or not main.party.any(func(u): return u.alive),
		"stage %d (party %s)" % [GameState.quest_stage("watchpost"), "won" if GameState.get_flag("room_c_cleared") else "lost"])
	main.pause_menu.open(PauseMenu.TAB_JOURNAL)
	await main.get_tree().process_frame
	var jt: String = main.pause_menu._journal.text
	ok.call("journal", "Watchpost" in jt and main.party.filter(func(u): return u.unit_id != "player").all(func(u): return u.display_name in jt), "")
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
		main.room._units.add_child(mu)
		mons[mid] = mu
		if mu.abilities.is_empty() or mu.hp <= 0:
			mon_bad.append(mid)
	var zhp: int = mons["zombie"].hp
	mons["zombie"].take_damage(5, "poison")
	var w1: Unit = mons["wolf"]
	var w2: Unit = mons["dire_wolf"]
	w1.global_position = main.party[0].global_position + Vector3(1, 0, 0)
	w2.global_position = main.party[0].global_position + Vector3(-1, 0, 0)
	var pack: Dictionary = main.combat.attack_advantage(w1, GameState.abilities_db["wolf_bite"], main.party[0])
	var in_melee: Dictionary = main.combat.attack_advantage(main.party[0], GameState.abilities_db["fire_bolt"], w1)   # 5e: ranged with an enemy adjacent
	var fan: Unit = mons["cult_fanatic"]
	fan.has_action = true
	var hold_ok: bool = fan.can_use("hold_person")
	fan.has_action = true
	fan.spend("hold_person")
	fan.has_action = true
	var hold_after: bool = fan.can_use("hold_person")
	ok.call("monsters", mon_bad.is_empty() and mons.size() >= 30 and mons["zombie"].hp == zhp and pack.get("adv", false) and hold_ok and not hold_after and in_melee["dis"],
		"%d spawned bad=%s zombie %d->%d pack=%s hold %s->%s ranged-in-melee %s" % [mons.size(), mon_bad, zhp, mons["zombie"].hp, pack.get("adv", false), hold_ok, hold_after, in_melee["why"]])
	for mu in mons.values():
		main.room._units.remove_child(mu)
		mu.free()
	# approval: only companions in the main.party react; tiers; leaving at the threshold
	var here_c: String = main.party[1].unit_id
	var away_c: String = GameState.roster.filter(func(c): return GameState.available(c) and c not in GameState.party_ids())[0]
	var a0: int = int(GameState.flags.get("approval_" + here_c, 0))
	var b0: int = int(GameState.flags.get("approval_" + away_c, 0))
	GameState.flags["approval_" + here_c] = 0
	a0 = 0
	GameState.approve({here_c: 5, away_c: 5})
	var appr_ok: bool = int(GameState.flags.get("approval_" + here_c, 0)) == a0 + 5 and int(GameState.flags.get("approval_" + away_c, 0)) == b0 \
		and GameState.approval_mood(here_c) == "friendly"
	GameState.approve({here_c: -50})
	await main.get_tree().process_frame
	await main.get_tree().process_frame
	var left_ok: bool = here_c not in GameState.roster and here_c not in GameState.party_ids() and GameState.get_flag("left_" + here_c) \
		and not main.party.any(func(pu): return pu.unit_id == here_c) and int(GameState.flags.get("approval_" + here_c, 0)) == -20
	ok.call("approval", appr_ok and left_ok, "%s %+d -> %s, then left=%s, party %d" % [here_c, a0 + 5, GameState.approval_mood(here_c), left_ok, main.party.size()])
	GameState.roster.append(here_c)   # undo for the checks below
	GameState.flags["approval_" + here_c] = 0
	GameState.flags.erase("left_" + here_c)
	main.set_companions(GameState.active + [here_c])
	# prepared spells: SRD counts, list-only picks, swaps change the abilities, saved with the unit
	var wz := Unit.new()
	wz.setup("wizard", GameState.units_db["wizard"])
	main.add_child(wz)
	var lim: Dictionary = wz.spell_limits()
	var auto_ok: bool = int(lim["cantrips"]) == 3 and wz.cantrips.size() == 3 and wz.prepared.size() == int(lim["prepared"]) \
		and "magic_missile" in wz.prepared and "fire_bolt" in wz.abilities and "fireball" not in wz.learnable(false)
	var swap_ok: bool = wz.set_spells(wz.cantrips, ["sleep"]) and "sleep" in wz.abilities and not "magic_missile" in wz.abilities \
		and not wz.set_spells(wz.cantrips, ["fireball"]) and not wz.set_spells(["fire_bolt", "ray_of_frost", "shocking_grasp", "sleep"], [])
	var saved_sp: Dictionary = wz.to_save()
	var wz2 := Unit.new()
	wz2.setup("wizard", GameState.units_db["wizard"])
	main.add_child(wz2)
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
	main.add_child(ftr)
	var w1h: String = str(ftr.ability("melee")["damage"])
	var ac_sh: int = ftr.ac
	ftr.equipment["shield"] = ""
	ftr.recalc_stats()
	var w2h: String = str(ftr.ability("melee")["damage"])
	ftr.equipment["weapon"] = "longsword_plus1"
	var mag: Dictionary = ftr.ability("melee")
	var rgr := Unit.new()
	rgr.setup("ranger", GameState.units_db["ranger"])
	main.add_child(rgr)
	var bowr: float = float(rgr.ability("bow")["range"])
	var wm = Rules.modules.get("weapon_mastery")
	var mast_ok: bool = wm == null or (wm.mastered(ftr) == ["longsword_plus1", "light_crossbow"] and wm.mastery_of(ftr, ftr.ability("melee")) == "sap" \
		and wm.mastery_of(rgr, rgr.ability("bow")) == "slow")
	ftr.global_position = main.party[0].global_position + Vector3(0, 0, 30)
	var dummy := Unit.new()
	dummy.setup("bandit", GameState.units_db["bandit"])
	dummy.faction = "enemy"
	main.add_child(dummy)
	dummy.global_position = ftr.global_position + Vector3(1, 0, 0)
	dummy.max_hp = 999
	dummy.hp = 999
	var sapped := false
	for i in 12:
		main.combat._resolve_hit(ftr, ftr.ability("melee"), "test", dummy)
		sapped = sapped or dummy.all_status_ids().has("sapped")
	mast_ok = mast_ok and (wm == null or sapped)
	dummy.free()
	ok.call("weapons", mast_ok and w1h == "1d8+MOD" and w2h == "1d10+MOD" and ac_sh == 18 and ftr.ac == 16 and int(mag["magic"]) == 1 \
		and str(mag["damage"]).ends_with("+1") and bowr == 24.0 and str(rgr.ability("bow")["stat"]) == "dex",
		"longsword %s / two-handed %s, AC %d -> %d, +1 %s, longbow %.0f m, mastery %s" % [w1h, w2h, ac_sh, ftr.ac, mag["damage"], bowr, mast_ok])
	ftr.free()
	rgr.free()
	# recruitment and main.party choice: swap companions (benched state kept), recruit into a full main.party,
	# conditional spawn of the room_b warlock
	var before: Array = GameState.party_ids()
	var swap_out: Unit = main.party[1]
	var out_id: String = swap_out.unit_id
	swap_out.take_damage(3)
	var out_hp: int = swap_out.hp
	var pick: Array = GameState.roster.filter(func(c): return GameState.available(c) and c not in before).slice(0, 3)
	main.set_companions(pick)
	await main.get_tree().process_frame
	var swapped_ok: bool = main.party.size() == 4 and main.party.slice(1).map(func(u): return u.unit_id) == pick \
		and GameState.bench.has(out_id) and int(GameState.bench[out_id]["hp"]) == out_hp
	swapped_ok = swapped_ok and Rules.eval("with_%s and not with_%s" % [pick[0], out_id]) \
		and Dialogue.pick_speaker([out_id, pick[1], pick[0]]) == pick[1]   # "from": whoever's along speaks
	main.set_companions(before.filter(func(c): return c != "player"))
	await main.get_tree().process_frame
	var back: Unit = main.party.filter(func(u): return u.unit_id == out_id)[0] if main.party.any(func(u): return u.unit_id == out_id) else null
	# party screen at camp while a companion leads (that leader is benched: the camp must not keep the freed node)
	main.pause_menu.close()   # still open from the journal check (pauses the tree)
	main.leader_index = 1
	main.camera_rig.target = main.leader()
	main.start_camp()
	await main.get_tree().process_frame
	if main.active_camp:
		main.active_camp.want_party = true
	var camp_guard := 0
	while main.mode == Main.Mode.BUSY and camp_guard < 6000:
		if Dialogue.active:
			Dialogue._end()   # skip the camp talk: this checks the party screen
		if main.party_menu.visible:
			main.party_menu._picked = pick
			main.party_menu._confirm()
		await main.get_tree().process_frame
		camp_guard += 1
	var camp_swap_ok: bool = main.mode != Main.Mode.BUSY and is_instance_valid(main.camera_rig.target) \
		and main.party.slice(1).map(func(u): return u.unit_id) == pick
	main.set_companions(before.filter(func(c): return c != "player"))
	await main.get_tree().process_frame
	swapped_ok = swapped_ok and camp_swap_ok
	back = main.party.filter(func(u): return u.unit_id == out_id)[0] if main.party.any(func(u): return u.unit_id == out_id) else null
	var hidden_before: bool = not Rules.eval("quest_watch == 99") or GameState.get_flag("quest_watch") == 99
	var rec: String = GameState.recruit("warlock") if not "warlock" in GameState.roster else "camp"
	ok.call("recruitment", swapped_ok and back != null and back.hp == out_hp and GameState.party_ids() == before and rec == "camp" \
		and "warlock" in GameState.roster and hidden_before,
		"swap %s -> %s, %s hp %d, recruit=%s, camp swap %s" % [before, pick, out_id, out_hp, rec, camp_swap_ok])
	main.pause_menu.close()
