@tool
class_name RulesetShoes
extends Ruleset
## "Do Anything": a dice-pool system where skills are learned from play. Inspired by the free game
## "I roll to see if I have shoes on!" (see data/rulesets/shoes/LICENSE.md); every rule is our own wording.
##
## A check rolls as many d6 as the level of the matching skill. The higher total wins against an opposing
## roll; a DC becomes opposing dice (rules.json dc_per_die: DC 10 = 2d6). Ties go to the opposition.
## Everyone starts with "Do Anything 1" and nothing else.
## Learning (ONLY from dialogue checks and interactable checks, never in combat): a check may name
## "learn": "<Skill Name>" (else the check id, prettified). If every die shows 6, the character learns that
## skill at one level above the skill that was rolled. Each failed roll gives 1 XP (u.rs["xp"]); after a
## roll that was not all sixes, the XP is spent automatically (1 per non-six die) to turn the dice into sixes, but only
## to earn the new skill: the check's own success never changes.
## MATCHING RULE: a skill is stored with tags: [slug(name), the check id it was learned on, that id's aliases].
## A check has keys: [slug(learn), check id, aliases of the id]. The skill to roll is the one whose tags share
## a key with the check, highest level first (ties: learned later); else Do Anything. rules.json "aliases"
## maps 5e ids (persuasion -> social...) so 5e content keeps working.
## Combat is opposed rolls: attacks roll the best skill tagged "combat" (else Do Anything), defense rolls the
## same; enemies roll their "threat" (dice) from units.json. Damage = the margin, clamped to 1..damage_cap.
## State: u.rs = {"skills": [{"name", "level", "tags"}], "xp": n} (characters), {"threat": n} (monsters).

const BASE_TAG := "any"

## Tests: the next check_def rolls all sixes for the character.
var force_sixes := false
var _rules: Dictionary = {}
var _dists: Dictionary = {}


func display_name() -> String:
	return "Do Anything"


func rules() -> Dictionary:
	if _rules.is_empty():
		_rules = rule_table("rules")
	return _rules


func _n(key: String, default_value: int) -> int:
	return int(rules().get(key, default_value))


func supports_module(_module_id: String) -> bool:
	return false   # the 5e modules assume d20 math


# --- Classes / creator ------------------------------------------------------------------

## The one shoes character class, plus the 5e classes so 5e content (the island's companions) still builds.
func class_table() -> Dictionary:
	var out: Dictionary = GameData.table("classes").duplicate()
	out.merge(rules().get("classes", {}), true)
	return out


func creator_classes() -> Dictionary:
	var out := {}
	for k in rules().get("classes", {}):
		if not rules()["classes"][k].get("hidden", false):
			out[k] = rules()["classes"][k]
	return out


func default_class() -> String:
	return "shoes_hero"


func creator_scores() -> Dictionary:
	return {"mode": "array", "array": [10, 10, 10, 10, 10, 10]}


func creator_tabs() -> PackedStringArray:
	return PackedStringArray(["Identity", "Look"])


func creator_finish(def: Dictionary, _picks: Dictionary) -> void:
	def["ruleset"] = "shoes"
	def["kind"] = "character"
	def["abilities"] = ["shoes_strike", "shoes_throw"]
	for k in ["ac", "skills", "background", "deity", "feats", "choices", "resists"]:
		def.erase(k)


func starting_hp(_c: Dictionary, _scores: Dictionary) -> int:
	return _n("hp_character", 10)


func class_summary(c: Dictionary) -> String:
	return "%s\nStart: %s 1." % [c.get("desc", ""), rules().get("base_skill", "Do Anything")]


# --- Skills (state in u.rs) --------------------------------------------------------------

static func slug(s: String) -> String:
	var out := ""
	for ch in s.to_lower():
		out += ch if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") else "_"
	return out.strip_edges().replace("__", "_").trim_prefix("_").trim_suffix("_")


func is_monster(u) -> bool:
	return u.rs.has("threat")


func base_skill() -> Dictionary:
	return {"name": str(rules().get("base_skill", "Do Anything")), "level": 1, "tags": [BASE_TAG]}


## The unit's skills, Do Anything first (added if missing).
func skill_list(u) -> Array:
	if not u.rs.has("skills") or not (u.rs["skills"] is Array) or u.rs["skills"].is_empty():
		u.rs["skills"] = [base_skill()]
	if not u.rs.has("xp"):
		u.rs["xp"] = 0
	return u.rs["skills"]


func xp_of(u) -> int:
	return int(u.rs.get("xp", 0))


## What a check looks for in skill tags: [slug(learn), id, aliases of id].
func keys_for(what: String, learn := "") -> Array:
	var keys: Array = []
	if learn != "":
		keys.append(slug(learn))
	keys.append(what)
	for a in rules().get("aliases", {}).get(what, []):
		keys.append(str(a))
	return keys


## The skill a check rolls: the highest level whose tags meet `keys` (ties: learned later), else Do Anything.
func match_skill(u, keys: Array) -> Dictionary:
	var best: Dictionary = {}
	for sk in skill_list(u):
		if BASE_TAG in sk.get("tags", []):
			continue
		if sk.get("tags", []).any(func(t): return str(t) in keys) and (best.is_empty() or int(sk["level"]) >= int(best["level"])):
			best = sk
	return best if not best.is_empty() else skill_list(u)[0]


func knows(u, skill_name: String) -> bool:
	var s := slug(skill_name)
	return skill_list(u).any(func(sk): return slug(str(sk["name"])) == s)


## Dice for a check on `keys`; monsters always roll their threat.
func dice_for(u, keys: Array) -> int:
	if is_monster(u):
		return maxi(int(u.rs["threat"]), 1)
	return clampi(int(match_skill(u, keys)["level"]), 1, _n("max_level", 6))


func combat_dice(u) -> int:
	return dice_for(u, ["combat"])


func dc_dice(dc: int) -> int:
	return maxi(roundi(float(dc) / float(_n("dc_per_die", 5))), 1)


# --- Checks -----------------------------------------------------------------------------------

func skills() -> Dictionary:
	return data.get("skills", {})   # the 5e skill ids, so 5e checks stay valid and the editors list them


func stats() -> PackedStringArray:
	return PackedStringArray(["str", "dex", "con", "int", "wis", "cha"])


func check_ids() -> PackedStringArray:
	var out := super.check_ids()
	out.append("do_anything")
	return out


## 5e ids, stats, saves ("save_dex") and any free id of your own ("shoes_*", "do_anything").
func is_check_id(what: String) -> bool:
	return skills().has(what) or what in stats() or what.trim_prefix("save_") in stats() or what == "do_anything" or what.begins_with("shoes_")


func check_label(what: String) -> String:
	return what.trim_prefix("shoes_").replace("_", " ").capitalize()


## Dice a unit rolls for `what` (the dialogue shows it as "2d6").
func check_bonus(u, what: String) -> int:
	return dice_for(u, keys_for(what))


func die_faces() -> int:
	return 6


func dc_text(dc: int) -> String:
	return "vs %dd6" % dc_dice(dc)


func dc_hint() -> String:
	return "Opposing dice: 5 = 1d6 (trivial) · 10 = 2d6 · 15 = 3d6 · 20 = 4d6 · 25 = 5d6"


func bonus_text(bonus: int) -> String:
	return "%dd6" % bonus


func roll_text(r: Dictionary) -> String:
	return "%s = %d   vs   %s = %d" % [str(r.get("rolls", [])), r["total"], str(r.get("opp_rolls", [])), int(r.get("opp_total", 0))]


func roll_text_short(r: Dictionary) -> String:
	return "%d vs %d" % [r["total"], int(r.get("opp_total", 0))]


func _roll_dice(n: int) -> Array:
	var out: Array = []
	for i in n:
		out.append(randi_range(1, 6))
	return out


static func _sum(a: Array) -> int:
	var t := 0
	for x in a:
		t += int(x)
	return t


func roll_die(_advantage := false, _disadvantage := false) -> Dictionary:
	var a := randi_range(1, 6)
	return {"roll": a, "rolls": [a]}


## A plain check (group checks, saves, shoves): never learns.
func check(u, what: String, dc: int, advantage := false, disadvantage := false) -> Dictionary:
	return _resolve(u, what, "", dc, advantage, disadvantage, false)


## A dialogue / interactable check dict {"skill", "dc", "learn"?}: may earn a skill (see header).
func check_def(u, c: Dictionary, dc: int, advantage := false) -> Dictionary:
	return _resolve(u, str(c.get("skill", "do_anything")), str(c.get("learn", "")), dc, advantage, false, true)


func _resolve(u, what: String, learn: String, dc: int, adv: bool, dis: bool, learnable: bool) -> Dictionary:
	var keys := keys_for(what, learn)
	var sk := match_skill(u, keys) if not is_monster(u) else {"name": "Threat", "level": dice_for(u, keys), "tags": []}
	var level := int(sk["level"])
	var n := clampi(level + (1 if adv and not dis else 0) - (1 if dis and not adv else 0), 1, _n("max_level", 6) + 1)
	var rolls := _roll_dice(n)
	if force_sixes and learnable:
		rolls = rolls.map(func(_d): return 6)
		force_sixes = false
	var opp := _roll_dice(dc_dice(dc))
	var total := _sum(rolls)
	var opp_total := _sum(opp)
	var ok := total > opp_total
	var r := {"total": total, "roll": total, "rolls": rolls, "bonus": n, "dc": dc, "success": ok,
		"opp_rolls": opp, "opp_total": opp_total, "skill": str(sk["name"])}
	if not ok:
		_gain_xp(u)
	if learnable and not is_monster(u):
		_consider_learning(u, r, what, learn, level)
	return r


func _gain_xp(u) -> void:
	if is_monster(u) or not u.party_side():
		return
	skill_list(u)
	u.rs["xp"] = xp_of(u) + _n("xp_per_fail", 1)


## All sixes: learn at once. Otherwise spend 1 XP per non-six die automatically, if the character has it. Never changes r["success"].
func _consider_learning(u, r: Dictionary, what: String, learn: String, level: int) -> void:
	var nm := learn if learn != "" else check_label(what)
	if knows(u, nm) or level >= _n("max_level", 6):
		return
	var tags: Array = [slug(nm), what]
	for a in rules().get("aliases", {}).get(what, []):
		tags.append(str(a))
	var new_skill := {"name": nm, "level": level + 1, "tags": tags}
	var rolls: Array = r["rolls"]
	var missing := rolls.filter(func(d): return int(d) != 6).size()
	if missing == 0:
		skill_list(u).append(new_skill)
		r["learned"] = nm
		r["note"] = "Learned a new skill: %s %d (%dd6)" % [nm, level + 1, level + 1]
	elif xp_of(u) >= missing:   # XP is spent automatically when it earns the skill
		u.rs["xp"] = xp_of(u) - missing
		skill_list(u).append(new_skill)
		r["learned"] = nm
		r["note"] = "Spent %d XP: learned %s %d (%dd6)" % [missing, nm, level + 1, level + 1]


## Opposing side of a dialogue "vs": a stat block's threat (else its stat / 5). Returned as a DC so check() turns it back into dice.
func opposed_roll(stat_block: Dictionary, stat: String) -> int:
	var dice := int(stat_block["threat"]) if stat_block.has("threat") else roundi(float(stat_block.get(stat, 10)) / 5.0)
	return maxi(dice, 1) * _n("dc_per_die", 5)


func saving_throw(u, stat: String, dc: int, advantage := false) -> Dictionary:
	return check(u, "save_" + stat, dc, advantage)


func stat_save(u, stat: String, dc: int) -> bool:
	return _resolve(u, "save_" + stat, "", dc, false, false, false)["success"]


# --- Probabilities (AI, hit preview) --------------------------------------------------------

func _dist(n: int) -> Array:
	if _dists.has(n):
		return _dists[n]
	var d: Array = [1.0]
	for i in n:
		var nd: Array = []
		nd.resize(d.size() + 6)
		nd.fill(0.0)
		for s in d.size():
			for f in range(1, 7):
				nd[s + f] += d[s] / 6.0
		d = nd
	_dists[n] = d
	return d


## P(sum of a d6 > sum of b d6).
func win_chance(a: int, b: int) -> float:
	var da := _dist(maxi(a, 1))
	var db := _dist(maxi(b, 1))
	var p := 0.0
	for sa in da.size():
		for sb in mini(sa, db.size()):
			p += float(da[sa]) * float(db[sb])
	return p


func hit_chance(bonus: int, target_defense: int, _adv: bool, _dis: bool) -> float:
	return win_chance(bonus, target_defense)


func save_fail_chance(u, stat: String, dc: int) -> float:
	return 1.0 - win_chance(check_bonus(u, "save_" + stat), dc_dice(dc))


# --- Combat --------------------------------------------------------------------------------

func initiative(u) -> int:
	return _sum(_roll_dice(combat_dice(u)))


## Dice an attack rolls (the best combat skill, or the threat).
func attack_bonus(user, _ability: Dictionary) -> int:
	return combat_dice(user)


func defense(u) -> int:
	return combat_dice(u)


func defense_against(_attacker, target) -> int:
	return combat_dice(target)


## Opposed roll: attacker's dice (`bonus`) against the target's dice (`target_defense`). No XP-to-skill
## conversion here: nothing is learned in combat. A failed attack still gives the party 1 XP.
func attack_roll(user, _ability: Dictionary, _target, _adv: bool, _dis: bool, bonus: int, target_defense: int) -> Dictionary:
	var mine := _roll_dice(maxi(bonus, 1))
	var theirs := _roll_dice(maxi(target_defense, 1))
	var a := _sum(mine)
	var b := _sum(theirs)
	var hit := a > b
	if not hit:
		_gain_xp(user)
	return {"roll": a, "total": a, "hit": hit, "crit": false, "margin": a - b, "note": "%s = %d vs %s = %d" % [str(mine), a, str(theirs), b]}


## HP lost = the margin, 1..damage_cap (saves and auto-hits: the rolled amount, capped).
func final_damage(_user, _ability: Dictionary, _target, dmg: int, _dmg_expr: String, roll: Dictionary) -> int:
	if roll.has("margin"):
		return clampi(int(roll["margin"]), 1, _n("damage_cap", 6))
	return mini(dmg, _n("damage_cap", 6)) if dmg > 0 else dmg


func damage_mod(_u, _stat: String) -> int:
	return 0


func crit_extra(_dmg_expr: String) -> int:
	return 0


func effect_dc(_u) -> int:
	return 10


# --- Units ---------------------------------------------------------------------------------

## Health and defense; characters get Do Anything 1, monsters their threat. 5e stat blocks borrow from their HP.
func recalc(u, m: Dictionary) -> void:
	var is_char := str(u.cls) != "" or str(u.base.get("kind", "")) == "character"
	if is_char:
		skill_list(u)
		u.rs.erase("threat")
		u.max_hp = _n("hp_character", 10) + int(m.get("hp", 0))
	else:
		skill_list(u)
		var native: bool = u.base.has("threat")
		var raw_hp := int(u.base.get("hp", 10))
		u.rs["threat"] = clampi(int(u.base["threat"]) if native else 1 + raw_hp / _n("threat_per_hp", 20), 1, _n("max_threat", 6))
		if u.base.has("hp"):
			u.max_hp = (raw_hp if native else clampi(roundi(float(raw_hp) / _n("threat_hp_divisor", 10)), 2, 15)) + int(m.get("hp", 0))
		else:
			u.max_hp = int(u.rs["threat"]) * _n("hp_per_threat", 3) + int(m.get("hp", 0))
	u.crit_min = 99
	u.attacks = 1 + int(m.get("attacks", 0))
	u.ac = combat_dice(u)


# --- Presentation --------------------------------------------------------------------------

func defense_label() -> String:
	return "Dice"


func sheet_lines(u) -> Array:
	var lines := ["HP %d / %d   Combat %dd6   Move %.0f m" % [u.hp, u.max_hp, combat_dice(u), u.speed]]
	if is_monster(u):
		lines.append("Threat %d" % int(u.rs["threat"]))
		return lines
	lines.append("Skills: %s" % ", ".join(skill_list(u).map(func(sk): return "%s %d" % [sk["name"], int(sk["level"])])))
	lines.append("XP %d" % xp_of(u))
	return lines


func ui_path(kind: String) -> String:
	return "res://scenes/character_creator.tscn" if kind == "creator" else ""


# --- Validation ----------------------------------------------------------------------------

## rules.json sanity; shoes_ units (threat, abilities); "learn" fields in dialogue and interactables.
func validate(p: Array) -> void:
	var r := rules()
	if r.is_empty():
		p.append("shoes: data/rulesets/shoes/rules.json is missing or empty")
		return
	for k in ["dc_per_die", "max_level", "max_threat", "damage_cap", "hp_character"]:
		if int(r.get(k, 0)) < 1:
			p.append("shoes rules.json: '%s' must be a number >= 1" % k)
	for aid in r.get("aliases", {}):
		if not (r["aliases"][aid] is Array) or not r["aliases"][aid].all(func(t): return t is String and t != ""):
			p.append("shoes rules.json: aliases.%s must be a list of tags" % aid)
	if not r.get("classes", {}).has(default_class()):
		p.append("shoes rules.json: classes.%s is missing" % default_class())
	var units := GameData.content("units")
	var abilities := GameData.content("abilities")
	for uid in units:
		var d = units[uid]
		if not (d is Dictionary) or str(d.get("ruleset", "")) != "shoes":
			continue
		if not str(uid).begins_with("shoes_"):
			p.append("unit %s: shoes units must have ids starting with 'shoes_'" % uid)
		if str(d.get("kind", "")) != "character" and int(d.get("threat", 0)) < 1:
			p.append("unit %s: a shoes monster needs 'threat' (dice, >= 1)" % uid)
		if d.get("abilities", []).is_empty():
			p.append("unit %s: shoes unit has no abilities" % uid)
		for a in d.get("abilities", []):
			if not abilities.has(str(a)):
				p.append("unit %s: unknown ability '%s'" % [uid, a])
	# "learn" is a non-empty name wherever a check carries one
	var learn_ok := func(v) -> bool: return v is String and v.strip_edges() != ""
	for f in GameData.file_ids("res://data/dialogue", "json"):
		var dd = GameData.table("dialogue/" + f)
		for n in dd.get("nodes", {}):
			for ch in dd["nodes"][n].get("choices", []):
				if ch.has("check") and ch["check"].has("learn") and not learn_ok.call(ch["check"]["learn"]):
					p.append("dialogue %s/%s: check 'learn' must be a skill name" % [f, n])
	var inter := GameData.table("interactables")
	for k in inter:
		if inter[k] is Dictionary and inter[k].has("learn") and not learn_ok.call(inter[k]["learn"]):
			p.append("interactable %s: 'learn' must be a skill name" % k)
