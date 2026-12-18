@tool
class_name RulesetDnd5e
extends Ruleset
## D&D 5e (SRD 5.2.1) with BG3 flavour: six ability scores, proficiency bonus, d20 + mod vs DC/AC,
## advantage/disadvantage, natural 20 crits that double the dice, saving throws, XP levels.
## Its tables stay in data/ (see tables()); rule tables (skills, XP, proficiency) in data/rules.json.

const STATS := ["str", "dex", "con", "int", "wis", "cha"]
const MODULES := ["shove", "clash", "terrain", "reactions", "stealth", "weapon_mastery", "cellar"]


func display_name() -> String:
	return "D&D 5e (SRD 5.2.1)"


func tables() -> PackedStringArray:
	return PackedStringArray(["classes", "spell_lists", "backgrounds", "feats", "deities", "abilities", "statuses", "units", "items"])


## 5e typical DCs: very easy 5, easy 10, medium 15, hard 20, very hard 25, nearly impossible 30.
func difficulty_dc(level: String) -> int:
	return {"very_easy": 5, "easy": 10, "medium": 15, "hard": 20, "very_hard": 25, "nearly_impossible": 30}.get(level, 15)


func supports_module(module_id: String) -> bool:
	return module_id in MODULES


## classes.json (GameState in game, GameData in editor tools).
func class_table() -> Dictionary:
	var gs = Engine.get_main_loop().root.get_node_or_null("GameState") if Engine.get_main_loop() is SceneTree else null
	return gs.classes_db if gs else GameData.table("classes")


func default_class() -> String:
	return "fighter"


# --- Character creator: 27-point buy, background (Origin), extra skills ------------------

const POINT_COST := {8: 0, 9: 1, 10: 2, 11: 3, 12: 4, 13: 5, 14: 7, 15: 9}


func creator_scores() -> Dictionary:
	return {"mode": "point_buy", "points": 27, "min": 8, "max": 15, "cost": POINT_COST, "extra_skills": 2}


## 5e standard array (15, 14, 13, 12, 10, 8) dealt in priority order; unlisted stats are shuffled into the rest.
func npc_scores(rng: RandomNumberGenerator, priority: Array) -> Dictionary:
	var order: Array = priority.filter(func(x): return x in STATS)
	var rest: Array = STATS.filter(func(x): return not x in order)
	for i in range(rest.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = rest[i]
		rest[i] = rest[j]
		rest[j] = tmp
	order.append_array(rest)
	var arr := [15, 14, 13, 12, 10, 8]
	var out := {}
	for i in order.size():
		out[order[i]] = arr[i]
	return out


func creator_tabs() -> PackedStringArray:
	return PackedStringArray(["Identity", "Origin", "Abilities", "Skills", "Look"])


func starting_hp(c: Dictionary, scores: Dictionary) -> int:
	return int(c.get("hit_die", 8)) + ability_mod(int(scores.get("con", 10)))


func class_summary(c: Dictionary) -> String:
	return "Hit die d%d   Saves: %s\nSkills: %s\nSpellcasting: %s" % [int(c.get("hit_die", 8)),
		", ".join(c.get("saves", [])).to_upper(), ", ".join(c.get("skills", []).map(func(k): return check_label(k))),
		str(c.get("spell_stat", "")).to_upper() if str(c.get("spell_stat", "")) != "" else "none"]


# --- Stats, skills, checks ----------------------------------------------------------

static func ability_mod(score: int) -> int:
	return floori((score - 10) / 2.0)


func stats() -> PackedStringArray:
	return PackedStringArray(STATS)


func skills() -> Dictionary:
	return data.get("skills", {})


func skill_stat(skill: String) -> String:
	return str(skills().get(skill, "str"))


## Skills, then the six stats, then the six saves ("save_dex").
func check_ids() -> PackedStringArray:
	var out := super.check_ids()
	for st in STATS:
		out.append("save_" + st)
	return out


func is_check_id(what: String) -> bool:
	return skills().has(what) or what.trim_prefix("save_") in STATS


## Bonus for a skill ("persuasion"), a save ("save_dex") or a raw stat ("str").
func check_bonus(u, what: String) -> int:
	if what.begins_with("save_"):
		var st := what.substr(5)
		return u.mod(st) + (u.proficiency() if st in u.proficient_saves else 0) + int(u.save_bonus_all)
	if what in STATS:
		return u.mod(what)
	var st := skill_stat(what)
	return u.mod(st) + (u.proficiency() if what in u.proficient_skills else 0)


## d20 with advantage/disadvantage (they cancel). Returns {"roll", "rolls"}.
func roll_die(advantage := false, disadvantage := false) -> Dictionary:
	var a := Dice.d20()
	if advantage == disadvantage:
		return {"roll": a, "rolls": [a]}
	var b := Dice.d20()
	return {"roll": max(a, b) if advantage else min(a, b), "rolls": [a, b]}


## Contested dialogue check: the other side rolls d20 + their stat modifier.
func opposed_roll(stat_block: Dictionary, stat: String) -> int:
	return Dice.d20() + (int(stat_block.get(stat, 10)) - 10) / 2


func saving_throw(u, stat: String, dc: int, advantage := false) -> Dictionary:
	return check(u, "save_" + stat, dc, advantage)


# --- Combat ------------------------------------------------------------------------

func initiative(u) -> int:
	return Dice.d20() + int(u.initiative_mod())


func attack_bonus(user, ability: Dictionary) -> int:
	if ability.has("attack_bonus"):
		return int(ability["attack_bonus"])
	return user.mod_for(str(ability.get("stat", "str"))) + user.proficiency() + int(user.hit_bonus) + int(ability.get("magic", 0))


func defense(u) -> int:
	return int(u.ac)


## Natural 1 always misses; a natural roll at or above crit_min (20, Champion 19) crits and hits.
func attack_roll(user, ability: Dictionary, _target, adv: bool, dis: bool, bonus: int, target_defense: int) -> Dictionary:
	var r := roll_die(adv, dis)
	var roll := int(r["roll"])
	var total := roll + bonus
	var crit_min: int = int(user.crit_min) if ability.get("weapon", false) else 20
	var crit := roll >= crit_min
	return {"roll": roll, "total": total, "crit": crit, "hit": crit or (roll != 1 and total >= target_defense)}


func hit_chance(bonus: int, target_defense: int, adv: bool, dis: bool) -> float:
	var p: float = clamp((21.0 - (target_defense - bonus)) / 20.0, 0.05, 0.95)
	if adv and not dis:
		p = 1.0 - (1.0 - p) * (1.0 - p)
	elif dis and not adv:
		p = p * p
	return p


func save_fail_chance(u, stat: String, dc: int) -> float:
	return clamp((dc - int(u.save_bonus(stat)) - 1) / 20.0, 0.05, 0.95)


## Crits double the dice, not the modifier.
func crit_extra(dmg_expr: String) -> int:
	return Dice.roll(dmg_expr.split("+")[0])


func effect_dc(u) -> int:
	return 8 + u.proficiency() + u.mod(u.spell_stat())


# --- Advancement -------------------------------------------------------------------

func level_cap() -> int:
	return int(data.get("level_cap", 10))


func xp_for_level(level: int) -> int:
	var t: Array = data.get("xp_thresholds", [0])
	return int(t[clampi(level - 1, 0, t.size() - 1)])


func proficiency(level: int) -> int:
	var t: Array = data.get("proficiency_by_level", [2])
	return int(t[clampi(level - 1, 0, t.size() - 1)])


func asi_amount() -> int:
	return int(data.get("asi_amount", 2))


# --- Presentation --------------------------------------------------------------------

func defense_label() -> String:
	return "AC"


func sheet_lines(u) -> Array:
	var stats: Array = []
	for st in STATS:
		stats.append("%s %d(%+d)" % [st.to_upper(), u.scores[st], u.mod(st)])
	return [
		"HP %d / %d   AC %d   Move %.0f m   Prof +%d   Spell DC %d" % [u.hp, u.max_hp, u.ac, u.speed, u.proficiency(), u.spell_dc()],
		"  ".join(stats),
		"Saves: %s   Skills: %s" % [", ".join(u.proficient_saves).to_upper(), ", ".join(u.proficient_skills.map(func(k): return check_label(k)))],
	]


func ui_path(kind: String) -> String:
	match kind:
		"creator": return "res://scenes/character_creator.tscn"
		"level_up": return "res://scripts/level_up_dialog.gd"
		"spellbook": return "res://scripts/ui/spellbook_dialog.gd"
	return ""


# --- Validation ----------------------------------------------------------------------
## 5e tables: classes, spell lists, class pools, feats, backgrounds, unit feats/deities.
## Runs in game (DataValidator) where GameState is loaded.

func validate(p: Array) -> void:
	var gs = Engine.get_main_loop().root.get_node_or_null("GameState")
	if gs == null:
		return
	var ab: Dictionary = gs.abilities_db
	var st: Dictionary = gs.statuses_db
	var need_ability := func(aid, where):
		if not ab.has(str(aid)):
			p.append("%s: unknown ability '%s'" % [where, aid])
	var need_status := func(sid, where):
		if not st.has(str(sid)):
			p.append("%s: unknown status '%s'" % [where, sid])
	# classes
	for c in gs.classes_db:
		if c.begins_with("_"):
			continue
		for lvl in gs.classes_db[c].get("levels", {}):
			var f: Dictionary = gs.classes_db[c]["levels"][lvl]
			var feats: Array = [f] + f.get("choose", [])
			for x in feats:
				for a in x.get("abilities", []):
					need_ability.call(a, "class %s level %s" % [c, lvl])
				for s in x.get("passives", []):
					need_status.call(s, "class %s level %s" % [c, lvl])
		for slot in gs.classes_db[c].get("equipment", {}):
			var iid := str(gs.classes_db[c]["equipment"][slot])
			if not gs.items_db.has(iid):
				p.append("class %s: starting %s '%s' is not an item" % [c, slot, iid])
			elif str(gs.items_db[iid].get("slot", "")) != str(slot):
				p.append("class %s: '%s' goes in the %s slot, not %s" % [c, iid, gs.items_db[iid].get("slot", ""), slot])
	for c in gs.spell_lists_db:
		if str(c).begins_with("_"):
			continue
		if not gs.classes_db.has(c):
			p.append("spell_lists.json: '%s' is not a class" % c)
		for spl in gs.spell_lists_db[c]:
			need_ability.call(spl, "spell_lists %s" % c)
	# pools: every ability's pool must be granted by some class
	var pools := {}
	for c in gs.classes_db:
		if not c.begins_with("_"):
			for pl in gs.classes_db[c].get("pools", {}):
				pools[pl] = true
	for aid in ab:
		var abd = ab[aid]
		if abd is Dictionary and abd.has("pool") and not pools.has(str(abd["pool"])):
			p.append("ability %s: pool '%s' isn't given by any class (classes.json pools)" % [aid, abd["pool"]])
	# feats, backgrounds, deities
	for fid in gs.feats_db:
		if fid.begins_with("_"):
			continue
		for a in gs.feats_db[fid].get("abilities", []):
			need_ability.call(a, "feat " + fid)
		for s in gs.feats_db[fid].get("passives", []):
			need_status.call(s, "feat " + fid)
	for bid in gs.backgrounds_db:
		if bid.begins_with("_"):
			continue
		var b: Dictionary = gs.backgrounds_db[bid]
		if not gs.feats_db.has(str(b.get("feat", ""))):
			p.append("background %s: feat '%s' not in feats.json" % [bid, b.get("feat", "")])
		for bst in b.get("abilities", []):
			if not bst in STATS:
				p.append("background %s: '%s' is not a stat" % [bid, bst])
		for sk in b.get("skills", []):
			if not skills().has(sk):
				p.append("background %s: unknown skill '%s'" % [bid, sk])
	for uid in gs.units_db:
		var ud = gs.units_db[uid]
		if ud is Dictionary:
			for f in ud.get("feats", []):
				if not gs.feats_db.has(str(f)):
					p.append("unit %s: feat '%s' not in feats.json" % [uid, f])
			if ud.has("deity") and not gs.deities_db.has(str(ud["deity"])):
				p.append("unit %s: deity '%s' not in deities.json" % [uid, ud["deity"]])
	for t in tables():
		if not FileAccess.file_exists("res://data/%s.json" % t):
			p.append("ruleset %s: table data/%s.json is missing" % [id, t])


## SRD: a ranged attack roll has Disadvantage while a hostile enemy who can see you and isn't
## Incapacitated is within 5 feet. Ranged = range over melee reach (Combat's 2.0 m line).
func attack_advantage_sources(user, ability: Dictionary, _target, units: Array) -> Dictionary:
	var out := {"adv": [], "dis": []}
	if float(ability.get("range", 1.5)) <= 2.0 or ability.has("save") or ability.get("auto_hit", false):
		return out
	for o in units:
		if o == user or not o.alive or o.faction == "neutral" or o.party_side() == user.party_side():
			continue
		if o.status_value("skip_turn"):
			continue   # Incapacitated (stunned, asleep, held...) doesn't threaten
		if MoveRules.flat_dist(o.global_position, user.global_position) <= 1.6 + 0.4:
			out["dis"].append("%s in melee" % o.display_name)
			break
	return out


## Shop prices: the buyer's Charisma modifier.
func price_modifier(u) -> int:
	return int(u.mod_for("cha")) if u != null else 0
