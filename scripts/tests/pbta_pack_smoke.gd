class_name PbtaPackSmoke
extends RefCounted
## Light check of every PbtA pack:  godot --headless --path . --quit-after 20000 -- --adventure pbta_hearth --pbta-pack-smoke
## Per pack: build each playbook's sample character, resolve a move (check + an attack), run one GM-move turn
## (a threat attacks: the hunter acts under pressure), tick a tracker if the pack has one.
## Prints "[pbta-pack] <pack> PASS|FAIL ..." and "[pbta-pack] DONE n/m".


func run(main) -> void:
	await main.get_tree().process_frame
	var rs: RulesetPbta = Rules.ruleset
	var ok := 0
	var packs := RulesetPbta.pack_ids()
	for pid in packs:
		rs.pack_override = pid
		var pk := rs.pack()
		var notes: Array = []
		var good := true
		var hunters: Array = []
		for cid in pk.get("playbooks", {}):
			var u := Unit.new()
			u.setup(cid, GameState.units_db.get(cid, {}))
			u.faction = "party"
			main.world.add_child(u)
			hunters.append(u)
			if u.max_hp <= 0 or u.class_def().is_empty() or u.abilities.is_empty():
				good = false
				notes.append("%s hp %d abilities %s" % [cid, u.max_hp, u.abilities])
		var h: Unit = hunters[0]
		var mv: String = pk["moves"].keys()[pk["moves"].size() - 1]
		var r: Dictionary = rs.check(h, mv, 0)
		notes.append("%s: %s %s" % [rs.check_label(mv), rs.roll_text(r), rs.result_text(r)])
		var threat := Unit.new()
		var tid := str(pk["threats"][0])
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
		for tr in pk.get("trackers", {}):
			notes.append(" ".join(rs.track(str(tr), 1)))
		for u in hunters + [threat]:
			u.queue_free()
		print("[pbta-pack] %s %s  %s" % [pid, "PASS" if good else "FAIL", " | ".join(notes)])
		ok += 1 if good else 0
	rs.pack_override = ""
	print("[pbta-pack] DONE %d/%d" % [ok, packs.size()])
	main.get_tree().quit()
