class_name PbtaPackSmoke
extends RefCounted
## Light check of every PbtA pack:  godot --headless --path . --quit-after 20000 -- --adventure pbta_hunters --pbta-pack-smoke
## Covers the coded ruleset's packs (data/rulesets/pbta/packs/*) and the PbtA packs already ported to data
## (data/systems/pbta_*/, run by the custom ruleset). Per pack: build each playbook's sample character, resolve a
## move (check + an attack), run one GM-move turn (a threat attacks: the hunter acts under pressure), tick a
## tracker if the pack has one. Prints "[pbta-pack] <pack> PASS|FAIL ..." and "[pbta-pack] DONE n/m".


func run(main) -> void:
	await main.get_tree().process_frame
	var ok := 0
	var total := 0
	var coded: RulesetPbta = Ruleset.create(Rules.data, "pbta")
	for pid in RulesetPbta.pack_ids():
		coded.pack_override = pid
		var pk := coded.pack()
		var good := _one(main, coded, pid, pk.get("playbooks", {}).keys(), pk["moves"].keys(), str(pk["threats"][0]), pk.get("trackers", {}).keys())
		ok += 1 if good else 0
		total += 1
	var custom: RulesetCustom = Ruleset.create(Rules.data, "custom")
	for sid in RulesetCustom.system_ids():
		if not sid.begins_with("pbta_"):
			continue
		custom.use_system(sid)
		var s := custom.sys()
		var threat := ""
		for uid in GameState.units_db:   # a threat: a unit of this system without a class
			if str(uid).begins_with(sid + "_") and GameState.units_db[uid] is Dictionary and not GameState.units_db[uid].has("class"):
				threat = str(uid)
				break
		var moves: Array = Array(s.get("skills", [])).map(func(m): return str(m.get("id", "")))
		var good2 := _one(main, custom, sid + " (data)", s.get("classes", {}).keys(), moves, threat, s.get("trackers", {}).keys())
		ok += 1 if good2 else 0
		total += 1
	print("[pbta-pack] DONE %d/%d" % [ok, total])
	main.get_tree().quit()


func _one(main, rs: Ruleset, label: String, playbooks: Array, moves: Array, tid: String, trackers: Array) -> bool:
	var notes: Array = []
	var good := true
	var hunters: Array = []
	var saved: Ruleset = Rules.ruleset
	Rules.ruleset = rs   # units read the ruleset in play when they build
	for cid in playbooks:
		var u := Unit.new()
		u.setup(cid, GameState.units_db.get(cid, {}))
		u.faction = "party"
		main.world.add_child(u)
		hunters.append(u)
		if u.max_hp <= 0 or u.class_def().is_empty() or u.abilities.is_empty():
			good = false
			notes.append("%s hp %d abilities %s" % [cid, u.max_hp, u.abilities])
	var h: Unit = hunters[0]
	var mv: String = moves[moves.size() - 1]
	var r: Dictionary = rs.check(h, mv, 0)
	notes.append("%s: %s %s" % [rs.check_label(mv), rs.roll_text(r), rs.result_text(r)])
	var threat := Unit.new()
	threat.setup(tid, GameState.units_db.get(tid, {}))
	threat.faction = "enemy"
	main.world.add_child(threat)
	var hab: Dictionary = h.ability(str(h.abilities[0]))
	var ar: Dictionary = rs.attack_roll(h, hab, threat, false, false, rs.attack_bonus(h, hab), rs.defense_against(h, threat))
	notes.append(str(ar.get("note", "")))
	var tab: Dictionary = threat.ability(str(threat.abilities[0]))
	var gr: Dictionary = rs.attack_roll(threat, tab, h, false, false, 0, rs.defense_against(threat, h))
	var dmg := rs.final_damage(threat, tab, h, Dice.roll(str(tab.get("damage", "1d4"))), "", gr) if gr["hit"] else 0
	notes.append("%s -> %d" % [gr.get("note", ""), dmg])
	if not gr.has("gm_move") or not ar.has("tier"):
		good = false
	for tr in trackers:
		notes.append(" ".join(rs.track(str(tr), 1)))
	for u in hunters + [threat]:
		u.queue_free()
	Rules.ruleset = saved
	print("[pbta-pack] %s %s  %s" % [label, "PASS" if good else "FAIL", " | ".join(notes)])
	return good
