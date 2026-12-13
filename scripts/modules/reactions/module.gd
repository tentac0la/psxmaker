extends RuleModule
## REACTIONS: opportunity attacks (5e).
##   Each unit has one reaction per round (refreshed at the start of its turn).
##   Leaving an enemy's melee reach provokes a free melee attack from it,
##   unless the mover is Disengaged (the Disengage action, added to everyone).
##   Units that can't act (asleep, stunned, surrendered) don't react.
## The path preview shows "provokes N", and the AI weighs the expected damage.

const REACH_PAD := 0.1


func register() -> void:
	GameState.abilities_db["disengage"] = {"name": "Disengage", "icon": "gi:felbrigg/dodge", "anim": "idle", "type": "self", "cost": "action", "range": 0,
		"effects": {"status": "disengaged", "rounds": 1}, "_doc": "Added by the reactions module."}
	rules.hook("unit_abilities", _on_unit_abilities)
	rules.hook("before_move", _on_before_move)
	rules.hook("plan_info", _on_plan_info)


func _on_unit_abilities(ctx: Dictionary) -> void:
	var u: Unit = ctx["unit"]
	if u.faction in ["party", "ally", "enemy"] and "disengage" not in ctx["abilities"]:
		ctx["abilities"].append("disengage")


static func melee_ability(u: Unit) -> String:
	for a in u.abilities:
		var ab: Dictionary = GameState.abilities_db.get(a, {})
		if ab.get("type") == "attack" and ab.get("weapon", false) and float(ab.get("range", 9)) <= 2.0:
			return a
	return ""


## Enemies whose reach the path leaves.
func provokers(combat: Combat, u: Unit, points: PackedVector3Array) -> Array:
	var out: Array = []
	if points.size() < 2 or u.status_value("disengaged"):
		return out
	for e in combat.opponents_of(u):
		if not e.has_reaction or e.status_value("skip_turn") or e.faction not in ["party", "ally", "enemy"]:
			continue
		var ab_id := melee_ability(e)
		if ab_id == "":
			continue
		var reach := float(e.ability(ab_id).get("range", 1.6)) + REACH_PAD
		if MoveRules.flat_dist(points[0], e.global_position) > reach:
			continue
		for p in points:
			if MoveRules.flat_dist(p, e.global_position) > reach:
				out.append(e)
				break
	return out


func _on_before_move(ctx: Dictionary) -> void:
	var combat: Combat = ctx["combat"]
	var u: Unit = ctx["unit"]
	for e in provokers(combat, u, ctx["plan"]["points"]):
		if not u.alive:
			break
		e.has_reaction = false
		var ab_id := melee_ability(e)
		var ab: Dictionary = e.ability(ab_id)
		combat.main.hud.post("%s makes an opportunity attack!" % e.display_name)
		e.act(str(ab.get("anim", "slash")), u.global_position)
		await combat.get_tree().create_timer(0.25, false).timeout
		combat._resolve_hit(e, ab, "Opportunity Attack", u)
	if not u.alive:
		ctx["cancel"] = true


func _on_plan_info(ctx: Dictionary) -> void:
	var combat: Combat = ctx["combat"]
	var u: Unit = ctx["unit"]
	var ps := provokers(combat, u, ctx["plan"]["points"])
	if ps.is_empty():
		return
	ctx["warnings"].append("provokes %d attack%s" % [ps.size(), "" if ps.size() == 1 else "s"])
	for e in ps:
		var ab: Dictionary = e.ability(melee_ability(e))
		ctx["penalty"] += combat.hit_chance(e, ab, u) * combat.avg_damage(e, ab)
