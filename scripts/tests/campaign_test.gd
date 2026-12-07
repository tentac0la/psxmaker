class_name CampaignTest
extends IsleTest
## Campaigns (data/campaigns.json, scripts/campaign.gd): plays the "sampler" campaign headlessly by finishing each
## adventure early (setting its flags and firing the "end_adventure" event), checking carry rules, branching,
## the ruleset/system switch, save/load mid-campaign, an old (v4) save, the system rename migration and the end card.
##     godot --headless --path . --quit-after 400000 -- --campaign-test
## Prints "[campaign] CHECK name PASS/FAIL" lines and "[campaign] RESULT checks=n/m".

var passed := 0
var failed := 0


func say(t: String) -> void:
	log.append(t)
	print("[campaign] " + t)


func ok(name: String, cond: bool, detail := "") -> void:
	if cond:
		passed += 1
	else:
		failed += 1
	print("[campaign] CHECK %s %s %s" % [name, "PASS" if cond else "FAIL", detail])


func ids() -> Array:
	return main.party.map(func(u): return u.unit_id)


## Finish the current chapter the way its last dialogue would.
func end_chapter() -> void:
	await main._on_dialogue_event({"type": "end_adventure", "title": "[test] chapter over", "text": ""})
	await _wait(0.5)


func run(m) -> void:
	main = m
	Engine.time_scale = 6.0
	await _wait(1.0)
	await talk_through([])
	_pure_checks()
	# --- chapter 1: mouse heist (shoes)
	say("start: campaign %s adventure %s key %s party %s" % [GameState.campaign, GameState.adventure, GameState.system_key(), ids()])
	ok("starts_at_heist", GameState.campaign == "sampler" and GameState.adventure == "mouse_heist" and GameState.system_key() == "custom/shoes", GameState.system_key())
	GameState.set_flag("heist_cheese", true)
	GameState.set_flag("heist_alarm", 3)
	GameState.set_flag("not_carried_flag", true)
	GameState.gold = 7
	GameState.inventory["shoes_snack"] = 1
	await end_chapter()
	# --- chapter 2: Dead Air (custom ruleset, system 24xx)
	say("after ch1: adventure %s key %s party %s gold %d flags %s" % [GameState.adventure, GameState.system_key(), ids(), GameState.gold, GameState.flags.keys()])
	ok("branch_cheese_to_24xx", GameState.adventure == "24xx_derelict", GameState.adventure)
	ok("system_switched", Rules.ruleset is RulesetCustom and GameState.system_key() == "custom/24xx", GameState.system_key())
	ok("party_rebuilt", "24xx_derelict_pilot" in ids() or "24xx_derelict_tech" in ids(), str(ids()))
	ok("gold_carried", GameState.gold == 7 + int(GameData.table("adventures")["24xx_derelict"].get("gold", 0)), str(GameState.gold))
	ok("items_none", not GameState.inventory.has("shoes_snack"), str(GameState.inventory))
	ok("flags_prefix", GameState.get_flag("heist_cheese") and int(GameState.flags.get("heist_alarm", 0)) == 3 and not GameState.get_flag("not_carried_flag"), str(GameState.flags))
	ok("completion_flag", GameState.get_flag("adventure_complete_mouse_heist"))
	ok("chapter_card", main.last_card == "Chapter 2: Dead Air" or GameState.campaign_path == ["mouse_heist", "24xx_derelict"], main.last_card)
	ok("autosaved", GameState.has_save("auto") and str(_read_save("auto").get("campaign", {}).get("id", "")) == "sampler")
	# --- save / load mid-campaign
	GameState.save_game(main.party, "camp_test")
	var saved := _read_save("camp_test")
	ok("save_has_campaign", int(saved.get("version", 0)) == GameState.SAVE_VERSION and saved.get("campaign", {}).get("path", []) == ["mouse_heist", "24xx_derelict"]
		and str(saved.get("system", "")) == "custom/24xx", str(saved.get("campaign", {})))
	GameState.clear_campaign()
	await main.load_saved_game("camp_test")
	ok("load_resumes", GameState.campaign == "sampler" and GameState.adventure == "24xx_derelict" and GameState.system_key() == "custom/24xx", "%s %s" % [GameState.campaign, GameState.system_key()])
	# --- rename migration on load (Story > Systems wrote "renames" after edge was renamed from old_edge)
	await _rename_check(saved)
	# --- old v4 save (made on main before campaigns): a lone adventure
	await _old_save_check()
	await main.load_saved_game("camp_test")
	# --- the end
	GameState.campaign_done = false
	await end_chapter()
	ok("end_card", GameState.campaign_done and main.last_card == "The Dreamer Wakes" and GameState.get_flag("campaign_complete_sampler"), main.last_card)
	ok("credits", GameState.credits_campaign == "sampler" and Campaign.credits_text(Campaign.get_campaign("sampler"), GameData.table("adventures")).contains("Hollow Chapel"))
	GameState.credits_campaign = ""
	# --- other branch: no cheese -> Hollow Chapel (BRP)
	GameState.start_campaign("sampler")
	main._create_party()
	await main.load_room(GameState.current_room, GameState.start_spawn)
	await talk_through([])
	ok("restart_clean", GameState.campaign_path == ["mouse_heist"] and not GameState.get_flag("heist_cheese"))
	await end_chapter()
	ok("branch_else_to_brp", GameState.adventure == "brp_horror" and Rules.ruleset.id == "custom" and (Rules.ruleset as RulesetCustom).system_id() == "brp" and "brp_soldier" in ids(), "%s %s %s" % [GameState.adventure, Rules.ruleset.id, ids()])
	ok("level_reset", GameState.party_xp == 0, str(GameState.party_xp))
	await end_chapter()
	ok("brp_branch_ends", GameState.campaign_done and main.last_card == "The Dreamer Wakes")
	ok("validator_clean", Campaign.validate_all(GameData.table("adventures"), GameState.items_db).is_empty(), str(Campaign.validate_all(GameData.table("adventures"), GameState.items_db)))
	say("RESULT checks=%d/%d" % [passed, passed + failed])
	main.get_tree().quit()


func _read_save(slot: String) -> Dictionary:
	var d = JSON.parse_string(FileAccess.get_file_as_string(GameState.slot_path(slot)))
	return d if d is Dictionary else {}


func _rename_check(saved: Dictionary) -> void:
	var rs: RulesetCustom = Rules.ruleset
	var raw: Dictionary = GameState.load_json("res://data/systems/24xx/system.json")
	var patched: Dictionary = raw.duplicate(true)
	patched["renames"] = [{"kind": "resource", "from": "old_edge", "to": "edge"}]
	rs.set_system_data("24xx", patched)
	var d: Dictionary = saved.duplicate(true)
	for e in d["party"]:
		var prs: Dictionary = e["progress"]["rs"]
		prs.erase("edge")
		prs["old_edge"] = 2
	var f := FileAccess.open(GameState.slot_path("camp_rename"), FileAccess.WRITE)
	f.store_string(JSON.stringify(d))
	f.close()
	await main.load_saved_game("camp_rename")
	var vals: Array = main.party.map(func(u): return rs.meter(u, "edge"))
	var stale: bool = main.party.any(func(u): return u.rs.has("old_edge"))
	ok("rename_migration", not vals.is_empty() and vals.all(func(v): return int(v) == 2) and not stale, "edge=%s stale=%s" % [vals, stale])
	rs.set_system_data("24xx", raw)


func _old_save_check() -> void:
	var path := "res://scripts/tests/fixtures/save_v4_heist.json"   # written by the heist test on main (SAVE_VERSION 4)
	if not FileAccess.file_exists(path):
		ok("old_save_v4", false, "no fixture")
		return
	var f := FileAccess.open(GameState.slot_path("old_v4"), FileAccess.WRITE)
	f.store_string(FileAccess.get_file_as_string(path))
	f.close()
	await main.load_saved_game("old_v4")
	ok("old_save_v4", GameState.campaign == "" and GameState.adventure == "mouse_heist" and GameState.system_key() == "custom/shoes"
		and GameState.get_flag("heist_briefed") and not main.party.is_empty(), "%s %s %s" % [GameState.campaign, GameState.adventure, Rules.ruleset.id])


## Rules on plain dictionaries: carry (level number, item list, party across/same systems), choice, outline.
func _pure_checks() -> void:
	var snap := {"gold": 5, "inventory": {"healing_potion": 2, "rope": 1}, "flags": {"a": true, "b_x": 1, "adventure_complete_x": true},
		"party_xp": 900, "start_level": 1, "level": 3, "player": {"name": "Hero", "class": "fighter"}, "roster": ["wizard"],
		"active": ["wizard"], "bench": {}, "party": [{"id": "player", "hp": 3, "progress": {"level": 3}}, {"id": "wizard", "hp": 2, "progress": {"level": 3}}], "key": "dnd5e"}
	var fresh := {"gold": 1, "inventory": {}, "flags": {"chapter": 1}, "party_xp": 0, "start_level": 1, "player": {}, "roster": ["cleric"],
		"active": ["cleric"], "bench": {}, "party": [], "key": "dnd5e"}
	var items := {"healing_potion": {}}
	var r := Campaign.carry_state(snap, fresh, Campaign.CARRY_DEFAULT, items)
	ok("carry_same_system", r["player"].get("name", "") == "Hero" and "wizard" in r["roster"] and r["carry_party"].size() == 2
		and r["gold"] == 6 and r["inventory"].get("healing_potion", 0) == 2 and not r["inventory"].has("rope") and r["party_xp"] == 900 and r["start_level"] == 3, str(r))
	var c2: Dictionary = Campaign.CARRY_DEFAULT.duplicate()
	c2.merge({"level": 5, "items": ["rope"], "flags": ["b_*"], "gold": false}, true)
	var r2 := Campaign.carry_state(snap, fresh, c2, {"rope": {}})
	ok("carry_rules", r2["start_level"] == 5 and r2.get("level_set", 0) == 5 and r2["inventory"] == {"rope": 1} and r2["gold"] == 1
		and r2["flags"].has("b_x") and not r2["flags"].has("a") and r2["flags"].has("adventure_complete_x"), str(r2))
	fresh["key"] = "brp"
	var r3 := Campaign.carry_state(snap, fresh, Campaign.CARRY_DEFAULT, items)
	ok("carry_other_system", r3["player"].is_empty() and r3["roster"] == ["cleric"] and r3["carry_party"].is_empty(), str(r3["notes"]))
	var c4: Dictionary = Campaign.CARRY_DEFAULT.duplicate()
	c4["party"] = "always"
	ok("carry_always", not Campaign.carry_state(snap, fresh, c4, items)["player"].is_empty())
	var opts := [{"to": "x", "if": "false"}, {"to": "a", "if": "true", "choice": true}, {"to": "b", "choice": true}, {"to": "c"}]
	var ch := Campaign.choose(opts, func(cond): return cond != "false")
	ok("choice_card", ch["picked"].is_empty() and ch["choices"].map(func(o): return o["to"]) == ["a", "b"], str(ch))
	ok("first_true", Campaign.choose([{"to": "p", "if": "false"}, {"to": "q"}], func(cond): return cond != "false")["picked"]["to"] == "q")
	ok("none_true_ends", Campaign.choose([{"to": "p", "if": "false"}], func(cond): return cond != "false")["picked"]["to"] == Campaign.END)
	main.campaign_pick = 1
	ok("condition_check", Campaign.condition_error("heist_cheese and (") != "" and Campaign.condition_error("gold >= 5 and not x") == "")
	var pk := SystemPack.campaigns_for(["mouse_heist", "24xx_derelict", "brp_horror"], GameData.table("campaigns"))
	var pk2 := SystemPack.campaigns_for(["24xx_derelict"], GameData.table("campaigns"))
	ok("pack_campaigns", pk.has("sampler") and not pk2.has("sampler"))
