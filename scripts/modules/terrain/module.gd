extends RuleModule
## TERRAIN: high ground and cover (BG3/5e flavored).
##   High ground: attacker's feet >= 1 m above the target -> +2 to hit; >= 1 m below -> -2.
##   Cover (ranged attacks only): rays from the attacker's eye to the target's waist and
##   shoulders; an obstacle within 2 m of the target blocking one -> half cover (+2 AC),
##   blocking both -> three-quarter cover (+5 AC). Crates, low walls, door frames count.
## Options (rules.json): high_ground_bonus, half_cover, three_quarter_cover.

func register() -> void:
	rules.hook("attack_mods", _on_attack_mods)
	rules.hook("ai_position", _on_ai_position)


func _on_attack_mods(ctx: Dictionary) -> void:
	var ab: Dictionary = ctx["ability"]
	if ab.get("auto_hit", false) or ab.has("save"):
		return
	var user: Unit = ctx["user"]
	var target: Unit = ctx["target"]
	var from: Vector3 = ctx["from"]
	var hg := int(option("high_ground_bonus", 2))
	var dy := from.y - target.global_position.y
	if dy >= 1.0:
		ctx["hit"] += hg
		ctx["notes"].append("high ground +%d" % hg)
	elif dy <= -1.0:
		ctx["hit"] -= hg
		ctx["notes"].append("low ground -%d" % hg)
	if float(ab.get("range", 1.5)) <= 2.0:
		return
	var blocked := 0
	var space := user.get_world_3d().direct_space_state
	var eye := from + Vector3(0, Combat.EYE, 0)
	for h in [0.5, 0.95]:
		var to := target.global_position + Vector3(0, h, 0)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, to))
		if not hit.is_empty() and MoveRules.flat_dist(hit["position"], target.global_position) <= 2.0:
			blocked += 1
	if blocked == 1:
		ctx["ac"] += int(option("half_cover", 2))
		ctx["notes"].append("half cover")
	elif blocked >= 2:
		ctx["ac"] += int(option("three_quarter_cover", 5))
		ctx["notes"].append("3/4 cover")


## Ranged-minded AI likes high ground.
func _on_ai_position(ctx: Dictionary) -> void:
	var unit: Unit = ctx["unit"]
	var pos: Vector3 = ctx["pos"]
	var foes: Array = ctx["foes"]
	if foes.is_empty():
		return
	var avg := 0.0
	for f in foes:
		avg += f.global_position.y
	avg /= foes.size()
	if pos.y - avg >= 1.0:
		ctx["score"] += 1.5 if unit.ai_role == "ranged" else 0.5
