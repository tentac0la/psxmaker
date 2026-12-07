class_name FitdTest
extends IsleTest
## Scripted playthrough of the Forged in the Dark adventure "The Relic Under the Chapel" (the AI fights for the party):
##     godot --headless --path . --quit-after 400000 -- --adventure fitd_vampires --fitd-test
## First a few rule checks (dice pool, harm, stress and trauma, the save round trip, the creator), then the haven
## (haggle, engagement roll), the streets (checkpoint, fight), the chapel (notes, fight), rest, the vault (fight, relic).
## Prints "[fitd] ..." and "[fitd] RESULT ...". Dice are real.


func say(t: String) -> void:
	log.append(t)
	print("[fitd] " + t)


func _check(name: String, ok: bool) -> void:
	say("rule %s: %s" % [name, "PASS" if ok else "FAIL"])


## Between areas the crew patches up (a short-downtime stand-in): the downed stand with their harm cleared, and the
## rest ease one level, so one bad fight doesn't leave a PC one scratch from death for the rest of the run.
func go(room: String, spawn: String) -> void:
	var rs: CustomFitdCore = CustomFitdCore.find()
	for u in main.party:
		var was_down: bool = not u.alive
		if was_down:
			u.revive(1)
		if was_down or rs.worst_harm(u) >= 2:
			u.rs["harm"] = {"1": [], "2": [], "3": []}
		rs.sync_hp(u)
	await super.go(room, spawn)


func rule_checks() -> void:
	var rs: CustomFitdCore = CustomFitdCore.find()
	var tiers := {}
	for i in 300:
		tiers[rs.roll_pool(2)["tier"]] = true
		tiers[rs.roll_pool(0)["tier"]] = true
	_check("pool tiers", tiers.has("bad") and tiers.has("partial") and tiers.has("full") and tiers.has("critical"))
	_check("zero dice keep lowest", rs.roll_pool(0)["dice"].size() == 2 and rs.roll_pool(0)["tier"] != "critical")
	var u: Unit = main.party[0]
	var hp0 := u.hp
	rs.mark_harm(u, 1, "test")
	rs.mark_harm(u, 1, "test")
	var bumped := rs.mark_harm(u, 1, "test")   # the lesser row is full: this one is moderate
	_check("harm bumps up a level", bumped == 2 and rs.worst_harm(u) == 2 and u.hp < hp0)
	var saved: Dictionary = u.to_save()
	var twin := Unit.new()
	twin.setup(u.unit_id, u.base)
	twin.from_save(JSON.parse_string(JSON.stringify(saved)))   # as written to a save file
	_check("rs survives a save", rs.worst_harm(twin) == 2 and rs.harm_of(twin)["1"].size() == 2)
	twin.free()
	rs.on_long_rest(u)
	rs.sync_hp(u)
	_check("rest eases harm", rs.worst_harm(u) <= 1)
	u.rs["stress"] = rs.stress_max(u)
	rs.add_stress(u, 1)
	_check("stress past the max is trauma", u.rs.get("trauma", []).size() == 1 and rs.stress(u) == 0)
	u.rs["trauma"] = []
	u.revive(u.max_hp)
	rs.sync_hp(u)
	_check("group check: best roll counts", rs.group_success([{"success": false}, {"success": true}]) and not rs.group_success([{"success": false}]))
	var b0: int = rs.check(u, "skirmish", 15)["bonus"]
	var alarm0: int = int(GameState.flags.get("clock_alarm", 0))
	rs.dialogue_event({"type": "ruleset", "do": "bargain", "clock": "alarm", "ticks": 1}, [u])
	var b1: int = rs.check(u, "skirmish", 15)["bonus"]
	var b2: int = rs.check(u, "skirmish", 15)["bonus"]
	_check("devil's bargain: +1d once, clock ticks", b1 == b0 + 1 and b2 == b0 and int(GameState.flags.get("clock_alarm", 0)) == alarm0 + 1)
	GameState.flags["clock_alarm"] = alarm0
	for pid in rs.class_table():
		var cr = load("res://scripts/rulesets/custom/fitd_creator.gd").new()
		main.add_child(cr)
		var d: Dictionary = cr.auto_build(str(pid))
		var total := 0
		for a in d["actions"]:
			total += int(d["actions"][a])
		_check("creator %s: %d dots, special %s" % [pid, total, d["specials"]], total == int(rs.r().get("creation_dots", 7)) and d["class"] == pid and cr.dots_left() == 0)
		cr.queue_free()


func run(m) -> void:
	main = m
	Engine.time_scale = 6.0
	await _wait(1.0)
	await talk_through([])
	say("start: ruleset %s room %s party %s hp %s crew %s" % [Rules.ruleset.id, GameState.current_room, GameState.party_ids(),
		main.party.map(func(u): return "%d/%d" % [u.hp, u.max_hp]), GameState.flags.get("fitd_crew", "-")])
	rule_checks()
	for i in 4:
		if GameState.get_flag("fitd_paid"):
			break
		await talk_unit("fitd_patron", ["Haggle"])
	await talk_unit("fitd_patron", ["plan"])
	say("haven: paid=%s briefed=%s position=%s dawn=%s coin=%s" % [GameState.get_flag("fitd_paid"), GameState.get_flag("fitd_briefed"),
		GameState.flags.get("fitd_position", "-"), GameState.flags.get("clock_dawn", 0), GameState.flags.get("fitd_coin", 0)])
	await go("fitd_streets", "from_haven")
	await _wait(1.0)
	if Dialogue.active:   # the watch confronted the crew on sight
		await talk_through(["Slip"])
	else:
		await use_talk("Gate", ["Slip"])
	await _wait(3.0)
	if GameState.get_flag("fitd_gate_open"):   # through unseen: nobody left to engage
		var watch: int = main.room.get_units().filter(func(u): return is_instance_valid(u) and not u.is_queued_for_deletion() and u.alive and u.group_tag == "checkpoint").size()
		_check("unseen leaves nobody to fight", watch == 0 and main.mode != main.Mode.COMBAT)
	say("streets: gate_open=%s alarm=%s" % [GameState.get_flag("fitd_gate_open"), GameState.flags.get("clock_alarm", 0)])
	await fight("streets")
	await go("fitd_chapel", "from_streets")
	for i in 4:
		if GameState.get_flag("fitd_key"):
			break
		await use_talk("Notes", ["Study"])
	await fight("chapel")
	say("chapel: key=%s lock clock=%s" % [GameState.get_flag("fitd_key"), GameState.flags.get("clock_vault", 0)])
	await rest()
	await go("fitd_vault", "from_chapel")
	await fight("vault")
	await use_talk("Relic", ["Take"])
	await _wait(1.0)
	var rs: CustomFitdCore = CustomFitdCore.find()
	say("RESULT crew=%s key=%s gate=%s alarm=%s dawn=%s inquisitor_killed=%s done=%s complete=%s party alive %d stress %s trauma %s" % [
		GameState.flags.get("fitd_crew", "-"), GameState.get_flag("fitd_key"), GameState.get_flag("fitd_gate_open"),
		GameState.flags.get("clock_alarm", 0), GameState.flags.get("clock_dawn", 0), GameState.flags.get("killed_fitd_inquisitor", 0),
		GameState.get_flag("fitd_done"), GameState.get_flag("adventure_complete_fitd_vampires"),
		main.party.filter(func(u): return u.alive).size(), main.party.map(func(u): return rs.stress(u)),
		main.party.map(func(u): return u.rs.get("trauma", []).size())])
	main.get_tree().quit()
