extends RuleModule
## WEAPON MASTERY (SRD 5.2.1). Classes with "weapon_mastery" (a count per level in classes.json:
## barbarian, fighter, paladin, ranger, rogue) master the weapons they carry: whatever is in the
## weapon and ranged slots, up to that count. Each SRD weapon has one property (items.json
## weapon.mastery), applied after its attack:
##   cleave  hit: a free swing at another foe next to the target (no ability modifier), once per turn
##   graze   miss: the ability modifier as damage anyway
##   nick    (light weapons) hit: one extra swing, no modifier, once per turn - our stand-in for the
##           off-hand attack the engine doesn't model
##   push    hit: pushed 3 m away (Large or smaller)
##   sap     hit: the target's next attack has disadvantage
##   slow    hit with damage: -3 m speed until your next turn
##   topple  hit: CON save (DC 8 + modifier + proficiency) or Prone
##   vex     hit with damage: advantage on your next attack against that target
## Options (rules.json): enabled.

const SHORT := {"push": 3.0, "slow": 3.0}


func register() -> void:
	rules.hook("attack_resolved", _on_attack)
	rules.hook("attack_advantage", _on_mods)


## The mastery property this unit gets from this ability right now, or "".
func mastery_of(u: Unit, ab: Dictionary) -> String:
	var slot := str(ab.get("uses", ""))
	if slot == "" or u.class_def().get("weapon_mastery", {}).is_empty():
		return ""
	var item_id := str(u.equipment.get("weapon" if slot == "melee" else slot, ""))
	if item_id == "" or item_id not in mastered(u):
		return ""
	return str(GameState.item(item_id).get("weapon", {}).get("mastery", ""))


## Mastered weapons: what's carried (melee first), up to the class's count at this level.
func mastered(u: Unit) -> Array:
	var table: Dictionary = u.class_def().get("weapon_mastery", {})
	var n := 0
	for l in range(u.level, 0, -1):
		if table.has(str(l)):
			n = int(table[str(l)])
			break
	var out: Array = []
	for slot in ["weapon", "ranged"]:
		var it := str(u.equipment.get(slot, ""))
		if it != "" and GameState.item(it).has("weapon") and out.size() < n:
			out.append(it)
	return out


func _on_mods(ctx: Dictionary) -> void:
	var u: Unit = ctx["user"]
	if u.has_meta("vex_target") and u.get_meta("vex_target") == ctx["target"]:
		ctx["adv"] = true
		u.remove_meta("vex_target")   # the next attack only


func _on_attack(ctx: Dictionary) -> void:
	var u: Unit = ctx["user"]
	var t: Unit = ctx["target"]
	var ab: Dictionary = ctx["ability"]
	var combat: Combat = ctx["combat"]
	if ab.get("_mastery_swing", false):
		return   # bonus swings don't chain
	var m := mastery_of(u, ab)
	if m == "":
		return
	var hud = combat.main.hud
	var mod := u.mod_for(str(ab.get("stat", "str")))
	if not ctx["hit"]:
		if m == "graze" and mod > 0 and t.alive:
			var taken: int = t.take_damage(mod, str(ab.get("element", "")))
			hud.post("  Graze: %d damage" % taken)
		return
	match m:
		"vex":
			if int(ctx["damage"]) > 0 and t.alive:
				u.set_meta("vex_target", t)
				hud.post("  Vex: advantage on the next attack")
		"sap":
			if t.alive:
				t.add_status("sapped", 1)
				hud.post("  Sap: %s's next attack has disadvantage" % t.display_name)
		"slow":
			if int(ctx["damage"]) > 0 and t.alive:
				t.add_status("slowed_mastery", 1)
				hud.post("  Slow: %s loses 3 m of speed" % t.display_name)
		"topple":
			if t.alive:
				var dc := 8 + mod + u.proficiency()
				var r := Rules.check(t, "save_con", dc)
				if not r["success"]:
					t.add_status("prone", 1)
				hud.post("  Topple: CON %d vs DC %d - %s" % [r["total"], dc, "PRONE" if not r["success"] else "keeps footing"])
		"push":
			if t.alive and float(t.base.get("scale", 1.0)) <= 1.6:
				var dir := t.global_position - u.global_position
				dir.y = 0
				dir = dir.normalized() if dir.length() > 0.01 else u.facing
				var dest := t.global_position + dir * SHORT["push"]
				var q := PhysicsRayQueryParameters3D.create(t.global_position + Vector3(0, 0.5, 0), dest + Vector3(0, 0.5, 0))
				var hit: Dictionary = combat.main.world.get_world_3d().direct_space_state.intersect_ray(q)
				if not hit.is_empty():
					dest = t.global_position + dir * maxf(0.0, (hit["position"] - t.global_position - Vector3(0, 0.5, 0)).length() - 0.35)
				t.global_position = dest
				t.snap_to_ground(0.6)
				hud.post("  Push: %s is pushed back" % t.display_name)
		"cleave", "nick":
			if u.turn_flags.has("mastery_extra"):
				return
			var other: Unit = t
			if m == "cleave":   # a different foe next to the target and in reach
				other = null
				for o in combat.opponents_of(u):
					if o != t and o.alive and MoveRules.flat_dist(o.global_position, t.global_position) <= 1.6 \
							and MoveRules.flat_dist(o.global_position, u.global_position) <= float(ab.get("range", 1.6)) + 0.2:
						other = o
						break
			if other == null or not other.alive:
				return
			u.turn_flags["mastery_extra"] = true
			var extra := ab.duplicate()
			extra["damage"] = str(ab["damage"]).replace("+MOD", "")   # no ability modifier
			extra["_mastery_swing"] = true
			hud.post("  %s: extra swing" % m.capitalize())
			combat._resolve_hit(u, extra, str(ab.get("name", "")), other)
