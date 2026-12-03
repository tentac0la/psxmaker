class_name ItemRules
## Using consumables and describing items/units in text. Shared by the menu and combat.


## Returns a log line, or "" if nothing happened.
## user: whose items are spent (null = the party's shared inventory).
static func use_consumable(item_id: String, target: Unit, user: Unit = null) -> String:
	var it := GameState.item(item_id)
	var use: Dictionary = it.get("use", {})
	var have: int = GameState.count(item_id) if user == null else int(user.carried().get(item_id, 0))
	if use.is_empty() or have <= 0:
		return ""
	if not target.alive and not use.has("heal"):
		return ""
	if user == null:
		GameState.remove_item(item_id)
	else:
		user.consume(item_id)
	var parts: Array = []
	if use.has("heal"):
		var n := Dice.roll(str(use["heal"]))
		if target.alive:
			target.heal(n)
			parts.append("heals %d" % n)
		else:
			target.revive(n)
			parts.append("revived with %d HP" % target.hp)
	for st in use.get("cure", []):
		if target.statuses.any(func(s): return s["id"] == st):
			target.remove_status(st)
			parts.append("cures %s" % status_name(st))
	if use.has("status"):
		target.add_status(str(use["status"]), int(use.get("rounds", 3)))
		parts.append("%s for %d rounds" % [status_name(str(use["status"])), int(use.get("rounds", 3))])
	return "%s%s on %s: %s" % ["" if user == null else user.display_name + " uses ", it.get("name", item_id), target.display_name, ", ".join(parts) if parts else "no effect"]


static func status_name(id: String) -> String:
	return str(GameState.statuses_db.get(id, {}).get("name", id))


static func ability_name(id: String) -> String:
	return str(GameState.abilities_db.get(id, {}).get("name", id))


static func describe_item(item_id: String) -> String:
	var it := GameState.item(item_id)
	if it.is_empty():
		return ""
	var lines: Array = ["[b]%s[/b]  (%s)" % [it.get("name", item_id), it.get("slot", "")]]
	lines.append(str(it.get("desc", "")))
	var mods: Dictionary = it.get("mods", {})
	if not mods.is_empty():
		lines.append("Stats: " + ", ".join(mods.keys().map(func(k): return "%s %+d" % [k.to_upper(), mods[k]])))
	for p in it.get("passives", []):
		lines.append("Passive: %s - %s" % [status_name(p), GameState.statuses_db.get(p, {}).get("desc", "")])
	for a in it.get("grants", []):
		lines.append("Grants: %s" % ability_name(a))
	if it.has("ability"):
		lines.append("Action bar: %s (uses one)" % ability_name(str(it["ability"])))
	return "\n".join(lines)


static func describe_unit(u: Unit) -> String:
	var head := "[b]%s[/b]" % u.display_name
	if u.cls != "":
		var nxt := Rules.xp_for_level(u.level + 1) if u.level < Rules.level_cap() else 0
		head += "  %s %d   XP %d%s" % [u.class_def().get("name", u.cls), u.level, GameState.party_xp,
			"/%d" % nxt if nxt > 0 else " (max)"]
		if u.can_level_up():
			head += "  [color=#ffd23f]LEVEL UP![/color]"
	if not u.alive:
		head += "  [color=#ff6a6a](DOWN)[/color]"
	var stats: Array = []
	for st in Unit.STATS:
		stats.append("%s %d(%+d)" % [st.to_upper(), u.scores[st], u.mod(st)])
	var lines: Array = [
		head,
		"HP %d / %d   AC %d   Move %.0f m   Prof +%d   Spell DC %d" % [u.hp, u.max_hp, u.ac, u.speed, u.proficiency(), u.spell_dc()],
		"  ".join(stats),
		"Saves: %s   Skills: %s" % [", ".join(u.proficient_saves).to_upper(), ", ".join(u.proficient_skills.map(func(k): return Rules.pretty(k)))],
		"Abilities: " + ", ".join(u.abilities.map(func(a): return ability_name(a) + ("" if int(GameState.abilities_db.get(a, {}).get("uses", 0)) == 0 else " [%d]" % int(u.uses.get(a, 0))))),
	]
	if not u.slots_max.is_empty():
		lines.append("Spell slots: " + u.slots_text())
	if not u.pools_max.is_empty():
		var pools: Array = []
		for p in u.pools_max:
			pools.append("%s %d/%d" % [str(p).replace("_", " ").capitalize(), int(u.uses.get(p, 0)), int(u.pools_max[p])])
		lines.append("Resources: " + "  ".join(pools))
	var origin: Array = []
	if u.base.has("background"):
		origin.append("Background: " + str(GameState.backgrounds_db.get(u.base["background"], {}).get("name", u.base["background"])))
	if str(u.base.get("deity", "none")) != "none":
		origin.append("Deity: " + str(GameState.deities_db.get(u.base["deity"], {}).get("name", u.base["deity"])))
	var feats: Array = u.base.get("feats", []) + u.choices.filter(func(c): return str(c).begins_with("feat:")).map(func(c): return str(c).substr(5))
	if not feats.is_empty():
		origin.append("Feats: " + ", ".join(feats.map(func(f): return str(GameState.feats_db.get(f, {}).get("name", f)))))
	if u.cls != "" and u.level >= 3 and u.class_def().has("subclass"):
		origin.append("Subclass: " + str(u.class_def()["subclass"]))
	if not origin.is_empty():
		lines.append("   ".join(origin))
	var feats_text: Array = []   # every class feature so far (incl. sheet-only ones)
	for l in range(1, u.level + 1):
		for f in u.class_def().get("levels", {}).get(str(l), {}).get("features", []):
			feats_text.append("%d %s" % [l, f.get("name", "")])
	if not feats_text.is_empty():
		lines.append("[color=#aaaaaa]Features: " + ", ".join(feats_text) + "[/color]")
	if not u.resists.is_empty():
		lines.append("Resists: " + ", ".join(u.resists))
	var st: Array = []
	for id in u.all_status_ids():
		var rounds := -1
		for s in u.statuses:
			if s["id"] == id:
				rounds = int(s["rounds"])
		st.append(status_name(id) + ("" if rounds < 0 else " (%d)" % rounds))
	lines.append("Statuses: " + (", ".join(st) if st else "none"))
	return "\n".join(lines)
