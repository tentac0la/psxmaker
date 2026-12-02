extends RuleModule
## CLASH: story-gated forced roll-offs with an ult finisher (data/clashes.json).
## Watches after_move / round_start / dialogue events; when a clash's condition holds
## and its trigger fires, the fight freezes and the overlay plays. Outcomes usually
## end the conflict (surrender / defeat / flee / retreat).

var clashes: Dictionary = {}
var overlay
var _running := false


func register() -> void:
	clashes = GameState.load_json("res://data/clashes.json")
	overlay = load("res://scripts/modules/clash/clash_overlay.gd").new()
	add_child(overlay)
	rules.hook("after_move", _on_after_move)
	rules.hook("round_start", _on_round_start)
	rules.hook("dialogue_event", _on_dialogue_event)


func armed() -> Array:
	var out: Array = []
	for cid in clashes:
		if cid.begins_with("_"):
			continue
		var d: Dictionary = clashes[cid]
		if GameState.get_flag(str(d.get("once_flag", cid + "_done"))):
			continue
		if not Rules.eval(str(d.get("when", ""))):
			continue
		out.append(cid)
	return out


func _find(main, who: String, party_side: bool) -> Array:
	var pool: Array = main.party if party_side else main.room.get_units()
	if who == "party":
		return pool.filter(func(u): return u.alive)
	return pool.filter(func(u): return u.alive and (u.unit_id == who or u.uid == who))


## Returns [a, b] if this clash's trigger is satisfied right now, else [].
func _match(cid: String, main, event: String) -> Array:
	var d: Dictionary = clashes[cid]
	var trig := str(d.get("trigger", "adjacent"))
	if trig == "dialogue":
		return []
	var bs := _find(main, str(d.get("b", "")), false)
	if bs.is_empty():
		return []
	var b: Unit = bs[0]
	var as_ := _find(main, str(d.get("a", "party")), true)
	if as_.is_empty():
		return []
	match trig:
		"adjacent":
			for a in as_:
				if MoveRules.flat_dist(a.global_position, b.global_position) <= 1.8:
					return [a, b]
		"round_start":
			if event == "round_start":
				return [as_[0], b]
		"hp_below":
			if float(b.hp) / max(b.max_hp, 1) < float(d.get("hp_below", 0.3)):
				as_.sort_custom(func(x, y): return MoveRules.flat_dist(x.global_position, b.global_position) < MoveRules.flat_dist(y.global_position, b.global_position))
				return [as_[0], b]
	return []


func _check(combat: Combat, event: String) -> void:
	if _running or not combat.active:
		return
	for cid in armed():
		var pair := _match(cid, combat.main, event)
		if not pair.is_empty():
			await run(cid, pair[0], pair[1], combat.main)
			return


func _on_after_move(ctx: Dictionary) -> void:
	await _check(ctx["combat"], "after_move")


func _on_round_start(ctx: Dictionary) -> void:
	await _check(ctx["combat"], "round_start")


func _on_dialogue_event(ctx: Dictionary) -> void:
	var ev: Dictionary = ctx["event"]
	if ev.get("type", "") != "clash":
		return
	ctx["handled"] = true
	var main = ctx["main"]
	var cid := str(ev.get("id", ""))
	if not clashes.has(cid):
		push_warning("Unknown clash " + cid)
		return
	var d: Dictionary = clashes[cid]
	var as_ := _find(main, str(d.get("a", "party")), true)
	var bs := _find(main, str(d.get("b", "")), false)
	if as_.is_empty() or bs.is_empty():
		return
	await run(cid, as_[0], bs[0], main)


## Plays the clash and applies its outcome.
func run(cid: String, a: Unit, b: Unit, main) -> void:
	if _running:
		return
	_running = true
	var d: Dictionary = clashes[cid]
	GameState.set_flag(str(d.get("once_flag", cid + "_done")))
	main.hud.post("== CLASH: %s vs %s ==" % [a.display_name, b.display_name])
	a.act("", b.global_position)
	b.act("", a.global_position)
	var result: Dictionary = await overlay.play(a, b, d)
	for line in result["log"]:
		main.hud.post("  " + line)
	var won: bool = result["winner"] == "a"
	var out: Dictionary = d.get("win" if won else "lose", {})
	var winner: Unit = a if won else b
	var loser: Unit = b if won else a
	winner.act(str(d.get(("a" if won else "b") + "_ult", {}).get("anim", "slash")), loser.global_position)
	if out.has("damage"):
		var dmg := Dice.roll(str(out["damage"]))
		var taken: int = loser.take_damage(dmg)
		main.hud.post("%s's %s hits %s for %d!" % [winner.display_name, d.get(("a" if won else "b") + "_ult", {}).get("name", "ult"), loser.display_name, taken])
	if out.has("status") and loser.alive:
		loser.add_status(str(out["status"]), int(out.get("rounds", 1)))
	for k in out.get("set", {}):
		GameState.set_flag(k, out["set"][k])
	if out.has("xp"):
		GameState.add_xp(int(out["xp"]))
		main.hud.post("  +%d XP" % int(out["xp"]))
	_end_conflict(str(out.get("end", "none")), loser, main)
	_running = false
	if out.has("dialogue") and ResourceLoader.exists("res://data/dialogue/%s.json" % out["dialogue"]):
		main.queue_dialogue(str(out["dialogue"]))


func _end_conflict(how: String, loser: Unit, main) -> void:
	var enemies: Array = main.room.get_units().filter(func(u): return u.faction == "enemy")
	match how:
		"defeat", "surrender":
			if how == "defeat" and loser.faction != "party" and loser.alive:
				loser.take_damage(loser.hp)
			for e in enemies:
				if e.alive:
					e.faction = "neutral"
					e.add_status("surrendered", 999)
					GameState.set_flag("surrendered_" + e.uid)
			main.hud.post("The enemy surrenders!")
		"flee":
			for e in enemies:
				if e.alive:
					GameState.mark_dead(main.room.room_id, e.uid)   # gone from this room
					e.alive = false
					e.visible = false
			main.hud.post("The enemy flees!")
		"retreat":
			main.hud.post("The party is forced to withdraw!")
			main.combat.abort()
			main.call_deferred("load_room", main.room.room_id, "start")
			return
	if main.combat.active:
		main.combat._check_end()
