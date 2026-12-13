@tool
class_name CustomLearnedPool
extends RefCounted
## The custom ruleset's `resolution.family: "opposed_pool"` (docs/system_format.md, "Opposed pools and
## learned skills"): both sides roll d6 pools and the higher total wins (ties go to the opposition).
## RulesetCustom hands every rule method to this object while the active system uses that family.
##
## Skills are LEARNED IN PLAY (system.json "learning"): everyone starts with the base skill at 1. A dialogue or
## interactable check (check_def) may name "learn": "<Skill Name>" (else the check id, prettified). If every die
## shows a six, the character learns that skill one level above the skill rolled. Each failed roll gives
## learning.xp_per_fail XP (Unit.rs["xp"]); after a roll that was not all sixes, the XP is spent automatically
## (1 per non-six die) to earn the new skill. The check's own success never changes. Nothing is learned in combat.
## Matching: a learned skill is stored with tags [slug(name), the check id it was learned on, that id's aliases].
## A check looks for [slug(learn), check id, aliases of the id]; the highest level among matching skills is
## rolled (ties: learned later), else the base skill. learning.aliases maps check ids (5e ids too) to extra tags.
## Combat: attack and defense both roll the best skill tagged learning.combat_tag (monsters: their "threat" dice);
## damage = the margin, 1..opposed.damage_cap.
## State: Unit.rs = {"skills": [{"name", "level", "tags"}], "xp": n} (characters), {"threat": n} (monsters).

const BASE_TAG := "any"

var r   # the RulesetCustom that owns this
var _dists: Dictionary = {}


func _init(owner) -> void:
	r = owner


func _sys() -> Dictionary:
	return r.sys()


func _opp() -> Dictionary:
	var v = _sys().get("opposed", {})
	return v if v is Dictionary else {}


func _learn() -> Dictionary:
	var v = _sys().get("learning", {})
	return v if v is Dictionary else {}


func _n(sec: Dictionary, key: String, default_value: int) -> int:
	return int(sec.get(key, default_value))


func max_level() -> int:
	return _n(_learn(), "max_level", 6)


func aliases(what: String) -> Array:
	var a = _learn().get("aliases", {})
	return a.get(what, []) if a is Dictionary and a.get(what, []) is Array else []


func faces() -> int:
	return maxi(int(_sys().get("resolution", {}).get("die", 6)), 2)


# --- Classes / creator ------------------------------------------------------------------

## The system's classes, plus the 5e classes so 5e units (an adventure's guests) still build.
func class_table() -> Dictionary:
	var out: Dictionary = GameData.table("classes").duplicate()
	out.merge(_sys().get("classes", {}), true)
	return out


## Classes the creator offers: the system's classes without "hidden": true.
func creator_classes() -> Dictionary:
	var out := {}
	var cl: Dictionary = _sys().get("classes", {})
	for k in cl:
		if not bool(cl[k].get("hidden", false)):
			out[k] = cl[k]
	return out


func default_class() -> String:
	var ids: Array = creator_classes().keys()
	return str(ids[0]) if not ids.is_empty() else ""


func creator_scores() -> Dictionary:
	return {"mode": "array", "array": [10, 10, 10, 10, 10, 10]}


func creator_tabs() -> PackedStringArray:
	return PackedStringArray(["Identity", "Look"])


func creator_finish(def: Dictionary, _picks: Dictionary) -> void:
	def["ruleset"] = "custom"
	def["kind"] = "character"
	var cd: Dictionary = _sys().get("classes", {}).get(str(def.get("class", "")), {})
	def["abilities"] = cd.get("levels", {}).get("1", {}).get("abilities", []).duplicate()
	for k in ["ac", "skills", "background", "deity", "feats", "choices", "resists"]:
		def.erase(k)


func starting_hp() -> int:
	return _n(_opp(), "hp_character", 10)


func class_summary(c: Dictionary) -> String:
	return "%s\nStart: %s 1." % [c.get("desc", ""), base_name()]


# --- Skills (state in u.rs) --------------------------------------------------------------

static func slug(s: String) -> String:
	var out := ""
	for ch in s.to_lower():
		out += ch if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") else "_"
	return out.strip_edges().replace("__", "_").trim_prefix("_").trim_suffix("_")


func base_name() -> String:
	return str(_learn().get("base_skill", "Do Anything"))


func is_monster(u) -> bool:
	return u.rs.has("threat")


func base_skill() -> Dictionary:
	return {"name": base_name(), "level": 1, "tags": [BASE_TAG]}


## The unit's skills, the base skill first (added if missing).
func skill_list(u) -> Array:
	if not u.rs.has("skills") or not (u.rs["skills"] is Array) or u.rs["skills"].is_empty() or not (u.rs["skills"][0] is Dictionary):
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
	for a in aliases(what):
		keys.append(str(a))
	return keys


## The skill a check rolls: the highest level whose tags meet `keys` (ties: learned later), else the base skill.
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
	return clampi(int(match_skill(u, keys)["level"]), 1, max_level())


func combat_dice(u) -> int:
	return dice_for(u, [str(_learn().get("combat_tag", "combat"))])


func dc_dice(dc: int) -> int:
	return maxi(roundi(float(dc) / float(_n(_opp(), "dc_per_die", 5))), 1)


# --- Checks -----------------------------------------------------------------------------------

## The system's skill ids, stats, saves ("save_<stat>"), and any id starting "<system id>_".
func is_check_id(sid: String, what: String) -> bool:
	if what in r.check_ids_for(sid) or what.begins_with(sid + "_"):
		return true
	return what.begins_with("save_") and what.trim_prefix("save_") in r.check_ids_for(sid)


func check_label(what: String) -> String:
	var e: Dictionary = r._find("skills", what)
	if not e.is_empty():
		return str(e.get("name", what))
	return what.trim_prefix(r.system_id() + "_").replace("_", " ").capitalize()


func check_bonus(u, what: String) -> int:
	return dice_for(u, keys_for(what))


func dc_text(dc: int) -> String:
	return "vs %dd%d" % [dc_dice(dc), faces()]


func dc_hint() -> String:
	var per := _n(_opp(), "dc_per_die", 5)
	return "Opposing dice: %d = 1d%d · %d = 2d%d · %d = 3d%d · %d = 4d%d" % [per, faces(), per * 2, faces(), per * 3, faces(), per * 4, faces()]


func bonus_text(bonus: int) -> String:
	return "%dd%d" % [bonus, faces()]


func roll_text(rr: Dictionary) -> String:
	return "%s = %d   vs   %s = %d" % [str(rr.get("rolls", [])), rr["total"], str(rr.get("opp_rolls", [])), int(rr.get("opp_total", 0))]


func roll_text_short(rr: Dictionary) -> String:
	return "%d vs %d" % [rr["total"], int(rr.get("opp_total", 0))]


func _roll_dice(n: int) -> Array:
	var out: Array = []
	for i in n:
		out.append(randi_range(1, faces()))
	return out


static func _sum(a: Array) -> int:
	var t := 0
	for x in a:
		t += int(x)
	return t


func roll_die() -> Dictionary:
	var a := randi_range(1, faces())
	return {"roll": a, "rolls": [a]}


## A plain check (group checks, saves, shoves): never learns.
func check(u, what: String, dc: int, advantage := false, disadvantage := false) -> Dictionary:
	return _resolve(u, what, "", dc, advantage, disadvantage, false)


## A dialogue / interactable check dict {"skill", "dc", "learn"?}: may earn a skill (see header).
func check_def(u, c: Dictionary, dc: int, advantage := false) -> Dictionary:
	return _resolve(u, str(c.get("skill", str(_learn().get("default_check", "do_anything")))), str(c.get("learn", "")), dc, advantage, false, true)


func _resolve(u, what: String, learn: String, dc: int, adv: bool, dis: bool, learnable: bool) -> Dictionary:
	var keys := keys_for(what, learn)
	var sk := match_skill(u, keys) if not is_monster(u) else {"name": "Threat", "level": dice_for(u, keys), "tags": []}
	var level := int(sk["level"]) + CustomEffects.bonus(r, u, what)
	var n := clampi(level + (1 if adv and not dis else 0) - (1 if dis and not adv else 0), 1, max_level() + 1)
	var rolls := _roll_dice(n)
	if r.force_sixes and learnable:
		rolls = rolls.map(func(_d): return faces())
		r.force_sixes = false
	var opp := _roll_dice(dc_dice(dc))
	var total := _sum(rolls)
	var opp_total := _sum(opp)
	var ok := total > opp_total
	var out := {"total": total, "roll": total, "rolls": rolls, "bonus": n, "dc": dc, "success": ok,
		"opp_rolls": opp, "opp_total": opp_total, "skill": str(sk["name"])}
	if not ok:
		_gain_xp(u)
	if learnable and not is_monster(u):
		_consider_learning(u, out, what, learn, level)
	return out


func _gain_xp(u) -> void:
	if is_monster(u) or not u.party_side():
		return
	skill_list(u)
	u.rs["xp"] = xp_of(u) + _n(_learn(), "xp_per_fail", 1)


## All sixes: learn at once. Otherwise spend 1 XP per non-six die automatically, if the character has it.
## Never changes the check's success.
func _consider_learning(u, rr: Dictionary, what: String, learn: String, level: int) -> void:
	var nm := learn if learn != "" else check_label(what)
	if knows(u, nm) or level >= max_level():
		return
	var tags: Array = [slug(nm), what]
	for a in aliases(what):
		tags.append(str(a))
	var new_skill := {"name": nm, "level": level + 1, "tags": tags}
	var rolls: Array = rr["rolls"]
	var missing := rolls.filter(func(d): return int(d) != faces()).size()
	if missing == 0:
		skill_list(u).append(new_skill)
		rr["learned"] = nm
		rr["note"] = "Learned a new skill: %s %d (%dd%d)" % [nm, level + 1, level + 1, faces()]
	elif bool(_learn().get("spend_xp", true)) and xp_of(u) >= missing:
		u.rs["xp"] = xp_of(u) - missing
		skill_list(u).append(new_skill)
		rr["learned"] = nm
		rr["note"] = "Spent %d XP: learned %s %d (%dd%d)" % [missing, nm, level + 1, level + 1, faces()]


## Opposing side of a dialogue "vs": a stat block's threat (else its stat / dc_per_die), as a DC.
func opposed_roll(stat_block: Dictionary, stat: String) -> int:
	var per := _n(_opp(), "dc_per_die", 5)
	var dice := int(stat_block["threat"]) if stat_block.has("threat") else roundi(float(stat_block.get(stat, 10)) / float(per))
	return maxi(dice, 1) * per


func stat_save(u, stat: String, dc: int) -> bool:
	return _resolve(u, "save_" + stat, "", dc, false, false, false)["success"]


# --- Probabilities (AI, hit preview) --------------------------------------------------------

func _dist(n: int) -> Array:
	if _dists.has(n):
		return _dists[n]
	var f := faces()
	var d: Array = [1.0]
	for i in n:
		var nd: Array = []
		nd.resize(d.size() + f)
		nd.fill(0.0)
		for s in d.size():
			for x in range(1, f + 1):
				nd[s + x] += d[s] / float(f)
		d = nd
	_dists[n] = d
	return d


## P(sum of a dice > sum of b dice).
func win_chance(a: int, b: int) -> float:
	var da := _dist(maxi(a, 1))
	var db := _dist(maxi(b, 1))
	var p := 0.0
	for sa in da.size():
		for sb in mini(sa, db.size()):
			p += float(da[sa]) * float(db[sb])
	return p


func save_fail_chance(u, stat: String, dc: int) -> float:
	return 1.0 - win_chance(check_bonus(u, "save_" + stat), dc_dice(dc))


# --- Combat --------------------------------------------------------------------------------

func initiative(u) -> int:
	return _sum(_roll_dice(combat_dice(u)))


## Opposed roll: the attacker's dice against the target's. A failed attack still gives the party XP.
func attack_roll(user, bonus: int, target_defense: int) -> Dictionary:
	var mine := _roll_dice(maxi(bonus, 1))
	var theirs := _roll_dice(maxi(target_defense, 1))
	var a := _sum(mine)
	var b := _sum(theirs)
	var hit := a > b
	if not hit:
		_gain_xp(user)
	return {"roll": a, "total": a, "hit": hit, "crit": false, "margin": a - b, "note": "%s = %d vs %s = %d" % [str(mine), a, str(theirs), b]}


## HP lost = the margin, 1..damage_cap (saves and auto-hits: the rolled amount, capped).
func final_damage(dmg: int, roll: Dictionary) -> int:
	var cap := _n(_opp(), "damage_cap", 6)
	if roll.has("margin"):
		return clampi(int(roll["margin"]), 1, cap)
	return mini(dmg, cap) if dmg > 0 else dmg


# --- Units ---------------------------------------------------------------------------------

## Characters get the base skill and opposed.hp_character; monsters their threat. 5e stat blocks map their HP.
func recalc(u, m: Dictionary) -> void:
	var o := _opp()
	var is_char := str(u.cls) != "" or str(u.base.get("kind", "")) == "character"
	skill_list(u)
	if is_char:
		u.rs.erase("threat")
		u.max_hp = _n(o, "hp_character", 10) + int(m.get("hp", 0))
	else:
		var native: bool = u.base.has("threat")
		var raw_hp := int(u.base.get("hp", 10))
		u.rs["threat"] = clampi(int(u.base["threat"]) if native else 1 + raw_hp / _n(o, "threat_per_hp", 20), 1, _n(o, "max_threat", 6))
		if u.base.has("hp"):
			u.max_hp = (raw_hp if native else clampi(roundi(float(raw_hp) / _n(o, "threat_hp_divisor", 10)), 2, 15)) + int(m.get("hp", 0))
		else:
			u.max_hp = int(u.rs["threat"]) * _n(o, "hp_per_threat", 3) + int(m.get("hp", 0))
	u.crit_min = 99
	u.attacks = 1 + int(m.get("attacks", 0))
	u.ac = combat_dice(u)


func sheet_lines(u) -> Array:
	var lines := ["HP %d / %d   Combat %dd%d   Move %.0f m" % [u.hp, u.max_hp, combat_dice(u), faces(), u.speed]]
	if is_monster(u):
		lines.append("Threat %d" % int(u.rs["threat"]))
		return lines
	lines.append("Skills: %s" % ", ".join(skill_list(u).map(func(sk): return "%s %d" % [sk["name"], int(sk["level"])])))
	lines.append("XP %d" % xp_of(u))
	return lines


# --- Validation ----------------------------------------------------------------------------

## The opposed/learning sections; the system's units (threat, abilities); "learn" fields in dialogue and interactables.
func validate(sid: String, s: Dictionary, p: Array, ab: Dictionary, un: Dictionary) -> void:
	var w := "data/systems/%s/system.json" % sid
	var o = s.get("opposed", {})
	var l = s.get("learning", {})
	if not o is Dictionary or not l is Dictionary:
		p.append("%s: opposed and learning must be objects (family opposed_pool)" % w)
		return
	for k in ["dc_per_die", "max_threat", "damage_cap", "hp_character"]:
		if int(o.get(k, 1)) < 1:
			p.append("%s: opposed.%s must be a number >= 1" % [w, k])
	if int(l.get("max_level", 1)) < 1:
		p.append("%s: learning.max_level must be a number >= 1" % w)
	if str(l.get("base_skill", "x")).strip_edges() == "":
		p.append("%s: learning.base_skill must be a name" % w)
	var al = l.get("aliases", {})
	if not al is Dictionary:
		p.append("%s: learning.aliases must be an object {check id: [tags]}" % w)
	else:
		for aid in al:
			if not (al[aid] is Array) or not al[aid].all(func(t): return t is String and t != ""):
				p.append("%s: learning.aliases.%s must be a list of tags" % [w, aid])
	for uid in un:
		var d = un[uid]
		if not (d is Dictionary) or not str(uid).begins_with(sid + "_"):
			continue
		if str(d.get("kind", "")) != "character" and int(d.get("threat", 0)) < 1:
			p.append("unit %s: an opposed_pool monster needs 'threat' (dice, >= 1)" % uid)
		if d.get("abilities", []).is_empty():
			p.append("unit %s: has no abilities" % uid)
		for a in d.get("abilities", []):
			if not ab.has(str(a)):
				p.append("unit %s: unknown ability '%s'" % [uid, a])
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
