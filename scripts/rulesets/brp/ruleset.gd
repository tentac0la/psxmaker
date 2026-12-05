@tool
class_name RulesetBrp
extends Ruleset
## Basic Roleplaying (BRP) Universal Game Engine, Chaosium, under the ORC License (see LICENSES.md).
## d100 roll-under skills with critical / special / success / failure / fumble results; seven
## characteristics (STR CON SIZ INT POW DEX APP); hit points (CON+SIZ)/2; damage bonus from STR+SIZ;
## armour subtracts from damage; parry and dodge; skills improve through experience checks; Sanity.
## Its tables live in data/rulesets/brp/ (rules, skills, units, abilities, encounters); units and
## abilities are merged into GameState's tables at boot (GameState._merge_ruleset_content).
##
## Shared content written for 5e still runs: a dialogue "persuasion" check rolls Persuade (rules.json
## skill_map), a DC becomes a difficulty (easy / normal / difficult), a saving throw becomes a
## resistance roll, and 5e stat blocks borrow their scores (see recalc).

const DIR := "rulesets/brp/"
const FUMBLE := 0
const FAILURE := 1
const SUCCESS := 2
const SPECIAL := 3
const CRITICAL := 4
const LEVEL_NAMES := ["fumble", "failure", "success", "special", "critical"]
const MODULES := ["terrain"]   # high ground / cover only; the other modules are 5e rules

var _brp: Dictionary = {}
var _skills: Dictionary = {}


func display_name() -> String:
	return "Basic Roleplaying (BRP) Universal Game Engine"


## The ruleset's own rule table (data/rulesets/brp/rules.json).
func brp() -> Dictionary:
	if _brp.is_empty():
		_brp = GameData.table(DIR + "rules")
	return _brp


func skill_table() -> Dictionary:
	if _skills.is_empty():
		_skills = GameData.table(DIR + "skills")
		_skills.erase("_doc")
	return _skills


func tables() -> PackedStringArray:
	return PackedStringArray([DIR + "rules", DIR + "skills", DIR + "units", DIR + "abilities", DIR + "encounters"])


func supports_module(module_id: String) -> bool:
	return module_id in MODULES


func characteristics() -> Array:
	return brp().get("characteristics", ["str", "con", "siz", "int", "pow", "dex", "app"])


func _num(key: String, default_value: float) -> float:
	return float(brp().get(key, default_value))


# --- Units ---------------------------------------------------------------------------

static func is_native(u) -> bool:
	return str(u.base.get("ruleset", "")) == "brp"


## BRP stat block on top of the 5e-shaped Unit: characteristics, hit points, armour, sanity.
func recalc(u, mods: Dictionary) -> void:
	var bs: Dictionary = u.base.get("stats", {})
	var from5e: Dictionary = brp().get("characteristic_from_5e", {})
	for ch in characteristics():
		var v: int
		if bs.has(ch):
			v = int(bs[ch])
		elif ch == "siz":
			v = int(_num("siz_default", 12))
		else:
			v = int(bs.get(str(from5e.get(ch, ch)), 10))
		u.scores[ch] = v + int(mods.get(ch, 0))
	if is_native(u):
		u.max_hp = (int(u.base["hp"]) if u.base.has("hp") else hit_points(u)) + int(mods.get("hp", 0))
		u.ac = int(u.base.get("armor", 0)) + int(mods.get("ac", 0))
	else:   # a 5e stat block under BRP: derived HP, armour from how far its AC is above 10
		u.max_hp = hit_points(u) + int(mods.get("hp", 0))
		u.ac = clampi((u.ac - 10) / 2, 0, 8)
	u.crit_min = 99   # 5e crit threshold unused
	u.attacks = 1 + int(mods.get("attacks", 0))
	if not u.rs.has("san"):
		u.rs["san"] = max_sanity(u)


## (CON + SIZ) / 2, rounded up.
func hit_points(u) -> int:
	return maxi(ceili((int(u.scores.get("con", 10)) + int(u.scores.get("siz", 10))) / 2.0), 1)


func characteristic(u, ch: String) -> int:
	ch = str(brp().get("stat_map", {}).get(ch, ch))
	return int(u.scores.get(ch, 10))


## Damage bonus dice from STR + SIZ ("" = none, "-1d4" = a penalty).
func damage_bonus(u) -> String:
	var total := int(u.scores.get("str", 10)) + int(u.scores.get("siz", 10))
	var rows: Array = brp().get("damage_bonus", [])
	for row in rows:
		if total <= int(row["max"]):
			return str(row["dice"])
	if rows.is_empty():
		return ""
	var step := int(_num("damage_bonus_step", 16))
	var extra := ceili(float(total - int(rows[-1]["max"])) / step)
	return "%dd6" % (2 + extra)


func roll_damage_bonus(u, maximise := false) -> int:
	var db := damage_bonus(u)
	if db == "":
		return 0
	var neg := db.begins_with("-")
	var expr := db.trim_prefix("-")
	var n := dice_max(expr) if maximise and not neg else Dice.roll(expr)
	return -n if neg else n


static func dice_max(expr: String) -> int:
	var total := 0
	for part in expr.replace(" ", "").replace("-", "+-").split("+", false):
		if "d" in part:
			var bits := part.split("d")
			total += (1 if bits[0] == "" else int(bits[0])) * int(bits[1])
		else:
			total += int(part)
	return total


## Only the dice of "1d8+1" ("1d8"), for special/critical extra damage.
static func dice_part(expr: String) -> String:
	var out: Array = []
	for part in expr.replace(" ", "").replace("-", "+-").split("+", false):
		if "d" in part:
			out.append(part)
	return "+".join(out) if not out.is_empty() else "0"


# --- Skills and checks ---------------------------------------------------------------

func stats() -> PackedStringArray:
	return PackedStringArray(characteristics())


## skill id -> governing group (BRP skills have no governing characteristic; the editors list the ids).
func skills() -> Dictionary:
	var out := {}
	for k in skill_table():
		out[k] = str(skill_table()[k].get("group", ""))
	return out


func check_ids() -> PackedStringArray:
	var out := super.check_ids()
	out.append("sanity")
	return out


## BRP skills and characteristics, plus the 5e ids shared content uses (mapped by rules.json).
func is_check_id(what: String) -> bool:
	what = what.trim_prefix("save_")
	return skill_table().has(what) or brp().get("skill_map", {}).has(what) or what in characteristics() \
		or brp().get("stat_map", {}).has(what) or what == "sanity"


func check_label(what: String) -> String:
	var sk := _skill_id(what)
	if skill_table().has(sk):
		return str(skill_table()[sk].get("name", sk))
	return super.check_label(what)


func _skill_id(what: String) -> String:
	return str(brp().get("skill_map", {}).get(what, what))


func base_chance(u, skill: String) -> int:
	var b = skill_table().get(skill, {}).get("base", 0)
	if b is Dictionary:
		return int(u.scores.get(str(b.get("stat", "dex")), 10)) * int(b.get("x", 1))
	return int(b)


## A unit's percentage in a skill: its stat block's number (or the base chance) plus experience gains.
func skill_pct(u, skill: String) -> int:
	skill = _skill_id(skill)
	var own = u.base.get("skills", {})
	var v: int
	if own is Dictionary and own.has(skill):
		v = int(own[skill])
	else:
		v = base_chance(u, skill)
		if own is Array and _5e_proficient(own, skill):
			v += 25   # 5e proficient skill read as a trained one
	v += int(u.rs.get("gains", {}).get(skill, 0))
	return mini(v, int(_num("skill_max", 100)))


func _5e_proficient(own: Array, skill: String) -> bool:
	var sm: Dictionary = brp().get("skill_map", {})
	for k in own:
		if str(sm.get(str(k), "")) == skill:
			return true
	return false


## The percentage a check names: a skill, a characteristic (x5), save_<stat> (x5) or sanity.
func check_bonus(u, what: String) -> int:
	if what == "sanity":
		return int(u.rs.get("san", max_sanity(u)))
	var st := what.trim_prefix("save_")
	if st in characteristics() or brp().get("stat_map", {}).has(st):
		return characteristic(u, st) * int(_num("characteristic_roll_mult", 5))
	return skill_pct(u, what)


func roll_die(_advantage := false, _disadvantage := false) -> Dictionary:
	var a := randi_range(1, 100)
	return {"roll": a, "rolls": [a]}


## Success level of a d100 roll against a chance.
func success_level(roll: int, chance: int) -> int:
	var crit := maxi(1, roundi(chance / _num("critical_div", 20)))
	var special := roundi(chance / _num("special_div", 5))
	var ok := roll <= int(_num("auto_success", 5)) or (roll <= chance and roll < int(_num("auto_fail", 96)))
	if ok and roll <= crit:
		return CRITICAL
	if ok and roll <= special:
		return SPECIAL
	if ok:
		return SUCCESS
	var fumble_from := mini(100 - floori(maxf(100 - chance, 0) / _num("fumble_div", 20)), 100)
	return FUMBLE if roll >= fumble_from else FAILURE


## A 5e-style DC read as a BRP difficulty: Easy (x2), Normal, Difficult (/2).
func difficulty(dc: int) -> String:
	if dc <= int(_num("easy_max", 9)):
		return "easy"
	if dc >= int(_num("difficult_min", 15)):
		return "difficult"
	return "normal"


func apply_difficulty(chance: int, dc: int, advantage := false, disadvantage := false) -> int:
	var steps := {"easy": 1, "normal": 0, "difficult": -1}[difficulty(dc)] as int
	steps += (1 if advantage else 0) - (1 if disadvantage else 0)
	if steps > 0:
		return chance * 2
	if steps < 0:
		return ceili(chance / 2.0)
	return chance


## d100 under the skill (after difficulty). total = the roll; bonus = the chance rolled against.
func check(u, what: String, dc: int, advantage := false, disadvantage := false) -> Dictionary:
	var chance := apply_difficulty(check_bonus(u, what), dc, advantage, disadvantage)
	var roll := randi_range(1, 100)
	var lvl := success_level(roll, chance)
	if lvl >= SUCCESS:
		experience_check(u, what)
	return {"total": roll, "roll": roll, "rolls": [roll], "bonus": chance, "dc": dc, "success": lvl >= SUCCESS,
		"level": lvl, "result": LEVEL_NAMES[lvl]}


## A successful skill roll ticks the skill (party members only); improve_skills() rolls at a rest.
func experience_check(u, what: String) -> void:
	var sk := _skill_id(what)
	if u.faction != "party" or not skill_table().has(sk):
		return
	var checks: Dictionary = u.rs.get("checks", {})
	checks[sk] = true
	u.rs["checks"] = checks


## Resistance roll: 50 + (characteristic - opposing) x 5. A DC is read as the opposing characteristic.
func resistance_chance(active: int, passive: int) -> int:
	return clampi(int(_num("resistance_base", 50)) + (active - passive) * int(_num("resistance_step", 5)), 5, 95)


func saving_throw(u, stat: String, dc: int, advantage := false) -> Dictionary:
	var chance := resistance_chance(characteristic(u, stat), dc)
	if advantage:
		chance = mini(chance + 20, 95)
	var roll := randi_range(1, 100)
	var lvl := success_level(roll, chance)
	return {"total": roll, "roll": roll, "rolls": [roll], "bonus": chance, "dc": dc, "success": lvl >= SUCCESS, "level": lvl}


func stat_save(u, stat: String, dc: int) -> bool:
	return saving_throw(u, stat, dc)["success"]


func save_fail_chance(u, stat: String, dc: int) -> float:
	return 1.0 - resistance_chance(characteristic(u, stat), dc) / 100.0


## Contested dialogue check: the other side's characteristic, read by check() as the difficulty.
func opposed_roll(stat_block: Dictionary, stat: String) -> int:
	return int(stat_block.get(stat, stat_block.get(str(brp().get("stat_map", {}).get(stat, stat)), 10)))


func die_faces() -> int:
	return 100


func dc_text(dc: int) -> String:
	return difficulty(dc).capitalize()


func dc_hint() -> String:
	return "BRP reads the number as a difficulty: <= %d Easy (skill x2) · %d-%d Normal · >= %d Difficult (skill / 2)" % [
		int(_num("easy_max", 9)), int(_num("easy_max", 9)) + 1, int(_num("difficult_min", 15)) - 1, int(_num("difficult_min", 15))]


func bonus_text(bonus: int) -> String:
	return "%d%%" % bonus


func roll_text(r: Dictionary) -> String:
	return "[ %02d ] vs %d%%  %s" % [r["roll"], r["bonus"], str(r.get("result", "")).to_upper()]


func roll_text_short(r: Dictionary) -> String:
	return "[%02d] vs %d%%" % [r["roll"], r["bonus"]]


# --- Sanity (optional resource) ----------------------------------------------------------

func max_sanity(u) -> int:
	return mini(int(u.scores.get("pow", 10)) * int(_num("sanity_mult", 5)), 99)


## Roll d100 under current Sanity; lose `loss_success` or `loss_fail` (dice expressions).
func sanity_check(u, loss_success: String, loss_fail: String) -> Dictionary:
	var san := int(u.rs.get("san", max_sanity(u)))
	var roll := randi_range(1, 100)
	var ok := success_level(roll, san) >= SUCCESS
	var loss := Dice.roll(loss_success if ok else loss_fail)
	u.rs["san"] = maxi(san - loss, 0)
	return {"roll": roll, "success": ok, "loss": loss, "san": u.rs["san"]}


# --- Combat ------------------------------------------------------------------------

## DEX rank, d10 to break ties.
func initiative(u) -> int:
	return int(u.scores.get("dex", 10)) * 10 + randi_range(0, 9)


## The attack's percentage: its BRP skill, or (5e abilities) 30% + 5% per point of 5e attack bonus.
func attack_bonus(user, ability: Dictionary) -> int:
	if ability.has("skill"):
		return skill_pct(user, str(ability["skill"]))
	var b5 := int(ability["attack_bonus"]) if ability.has("attack_bonus") \
		else int(user.mod_for(str(ability.get("stat", "str")))) + 2
	return clampi(30 + b5 * 5, 5, 95)


## Armour does not make you harder to hit in BRP; cover/terrain mods arrive as +AC and cost 5% each.
func defense(_u) -> int:
	return 0


func _is_melee(ability: Dictionary) -> bool:
	return float(ability.get("range", 1.7)) <= 2.5


## Roll under the attack skill; a hit can be parried (melee, with a parry skill) or dodged. The
## defence works if its success level is at least the attack's. Each defence after the first
## since the defender's last turn is at -30%.
func attack_roll(user, ability: Dictionary, target, adv: bool, dis: bool, bonus: int, target_defense: int) -> Dictionary:
	var base := attack_bonus(user, ability)
	var chance := base + (bonus - base) * 5 - target_defense * 5 + (20 if adv else 0) - (20 if dis else 0)
	var roll := randi_range(1, 100)
	var lvl := success_level(roll, chance)
	var note := "[%d%% %s]" % [chance, LEVEL_NAMES[lvl]]
	var hit := lvl >= SUCCESS
	if hit:
		experience_check(user, str(ability.get("skill", "")))
	if hit and target != null and target is Object and target.get("alive"):
		var def_skill := "dodge"
		if _is_melee(ability) and str(target.base.get("parry", "")) != "":
			def_skill = str(target.base["parry"])
		var n := int(target.turn_flags.get("brp_defenses", 0))
		target.turn_flags["brp_defenses"] = n + 1
		var dchance := skill_pct(target, def_skill) - n * int(_num("defense_penalty", 30))
		var droll := randi_range(1, 100)
		var dl := success_level(droll, dchance)
		if dl >= SUCCESS:
			experience_check(target, def_skill)
		if dl >= SUCCESS and dl >= lvl:
			hit = false
			note += " %s %s" % ["parried" if def_skill != "dodge" else "dodged", LEVEL_NAMES[dl]]
	return {"roll": roll, "total": roll, "hit": hit, "crit": hit and lvl == CRITICAL, "level": lvl, "note": note}


func hit_chance(bonus: int, target_defense: int, adv: bool, dis: bool) -> float:
	var chance := bonus - target_defense * 5 + (20 if adv else 0) - (20 if dis else 0)
	return clampf(chance / 100.0, 0.05, 0.95)


func crit_extra(_dmg_expr: String) -> int:
	return 0   # handled in final_damage


func damage_mod(_u, _stat: String) -> int:
	return 0   # BRP adds the damage bonus dice instead (final_damage)


func effect_dc(u) -> int:
	return int(u.scores.get("pow", 10))   # resisted by the target's characteristic


## Special: the weapon's dice again (impale / crush, simplified). Critical: maximum special damage
## and armour ignored. Melee and thrown weapons add the damage bonus. Physical damage minus armour.
func final_damage(user, ability: Dictionary, target, dmg: int, dmg_expr: String, roll: Dictionary) -> int:
	var lvl := int(roll.get("level", SUCCESS))
	var dice := dice_part(dmg_expr)
	if lvl == SPECIAL:
		dmg += Dice.roll(dice)
	elif lvl == CRITICAL:
		dmg = dice_max(dmg_expr) + Dice.roll(dice)
	var use_db: bool = bool(ability.get("db", ability.get("weapon", false) and _is_melee(ability)))
	if use_db:
		dmg += roll_damage_bonus(user, lvl == CRITICAL)
	var element := str(ability.get("element", ""))
	if lvl != CRITICAL and element in ["", "slashing", "piercing", "bludgeoning"]:
		dmg -= int(target.ac)
	return maxi(dmg, 0)


# --- Advancement -------------------------------------------------------------------
## No levels: skills grow through experience checks at each long rest.

func level_cap() -> int:
	return 1


func xp_for_level(_level: int) -> int:
	return 0


func proficiency(_level: int) -> int:
	return 0


func on_long_rest(u) -> void:
	for line in improve_skills(u):
		print("[brp] ", line)


## Each ticked skill: d100 above the current percentage (or 96+) gains improvement_dice. Returns log lines.
func improve_skills(u) -> Array:
	var lines: Array = []
	var checks: Dictionary = u.rs.get("checks", {})
	var gains: Dictionary = u.rs.get("gains", {})
	for sk in checks:
		var cur := skill_pct(u, str(sk))
		var roll := randi_range(1, 100)
		if roll > cur or roll >= int(_num("auto_fail", 96)):
			var g := mini(Dice.roll(str(brp().get("improvement_dice", "1d6"))), int(_num("skill_max", 100)) - cur)
			gains[sk] = int(gains.get(sk, 0)) + g
			lines.append("%s: %s %d%% -> %d%%" % [u.display_name, check_label(str(sk)), cur, cur + g])
	u.rs["gains"] = gains
	u.rs["checks"] = {}
	return lines


func start_party() -> Array:
	return brp().get("party", []).duplicate()


# --- Presentation --------------------------------------------------------------------

func defense_label() -> String:
	return "Armour"


func sheet_lines(u) -> Array:
	var chs: Array = []
	for ch in characteristics():
		chs.append("%s %d" % [str(ch).to_upper(), int(u.scores.get(ch, 10))])
	var sk: Array = []
	var own = u.base.get("skills", {})
	if own is Dictionary:
		for k in own:
			sk.append("%s %d%%" % [check_label(str(k)), skill_pct(u, str(k))])
	var db := damage_bonus(u)
	return [
		"HP %d / %d   Armour %d   Move %.0f m   DB %s   SAN %d" % [u.hp, u.max_hp, u.ac, u.speed, db if db != "" else "+0", int(u.rs.get("san", max_sanity(u)))],
		"  ".join(chs),
		"Skills: " + ", ".join(sk),
	]


func ui_path(kind: String) -> String:
	return "res://scenes/brp_creator.tscn" if kind == "creator" else ""   # no levels, no spellbook


# --- Ruleset events and items ------------------------------------------------------------

## {"sanity": "1d3"}: restores Sanity up to the maximum.
func item_use(spec: Dictionary, target) -> Array:
	var out: Array = []
	if spec.has("sanity"):
		var n := Dice.roll(str(spec["sanity"]))
		target.rs["san"] = mini(int(target.rs.get("san", max_sanity(target))) + n, max_sanity(target))
		out.append("restores %d Sanity" % n)
	return out


## {"type": "ruleset", "sanity": ["0", "1d4"]}: every party member makes a Sanity roll.
## Sets flag "sanity_failed" if anyone failed.
func dialogue_event(ev: Dictionary, party: Array) -> Array:
	var out: Array = []
	if ev.has("sanity"):
		var loss: Array = ev["sanity"]
		var any_fail := false
		for u in party:
			var r := sanity_check(u, str(loss[0]), str(loss[1]))
			any_fail = any_fail or not r["success"]
			out.append("%s: Sanity [%02d] %s, loses %d (SAN %d)" % [u.display_name, r["roll"], "ok" if r["success"] else "FAILED", r["loss"], r["san"]])
		var gs = Engine.get_main_loop().root.get_node_or_null("GameState")
		if gs:
			gs.set_flag("sanity_failed", any_fail)
	return out


# --- Character creation (scenes/brp_creator.tscn) -----------------------------------------

func professions() -> Dictionary:
	var t := GameData.table(DIR + "professions")
	t.erase("_doc")
	return t


func creation() -> Dictionary:
	return brp().get("creation", {})


## Rolls the seven characteristics (3d6, SIZ and INT 2d6+6).
func roll_characteristics() -> Dictionary:
	var out := {}
	var rolls: Dictionary = creation().get("rolls", {})
	for ch in characteristics():
		out[ch] = Dice.roll(str(rolls.get(ch, "3d6")))
	return out


## {"profession": points for professional skills, "personal": INT x 10 for any skill}.
func skill_points(stats: Dictionary) -> Dictionary:
	return {"profession": int(creation().get("profession_points", 250)),
		"personal": int(stats.get("int", 10)) * int(creation().get("personal_mult", 10))}


## Base chance of a skill for raw characteristics (before a unit exists).
func base_for(stats: Dictionary, skill: String) -> int:
	var b = skill_table().get(skill, {}).get("base", 0)
	if b is Dictionary:
		return int(stats.get(str(b.get("stat", "dex")), 10)) * int(b.get("x", 1))
	return int(b)


## The protagonist's units.json-style definition. alloc: skill -> points added to the base.
func build_character(char_name: String, stats: Dictionary, prof_id: String, alloc: Dictionary) -> Dictionary:
	var pr: Dictionary = professions().get(prof_id, {})
	var sk := {}
	for k in alloc:
		if int(alloc[k]) > 0:
			sk[k] = base_for(stats, str(k)) + int(alloc[k])
	for k in pr.get("skills", []):   # the profession's skills always show on the sheet
		if not sk.has(k):
			sk[k] = base_for(stats, str(k))
	var d := {"name": char_name, "ruleset": "brp", "kind": "character", "profession": prof_id, "stats": stats.duplicate(),
		"skills": sk, "armor": int(pr.get("armor", 0)), "abilities": pr.get("abilities", []).duplicate(),
		"sprite": str(pr.get("sprite", "fighter")), "speed": 9, "color": "#e8d27a"}
	if pr.has("parry"):
		d["parry"] = pr["parry"]
	return d


# --- Validation ----------------------------------------------------------------------

func validate(p: Array) -> void:
	validate_content(p)


## Checks data/rulesets/brp/*. Runs whatever ruleset is active (the content is always loaded).
static func validate_content(p: Array) -> void:
	var rules := GameData.table(DIR + "rules")
	var skills := GameData.table(DIR + "skills")
	skills.erase("_doc")
	var units := GameData.table(DIR + "units")
	var abilities := GameData.table(DIR + "abilities")
	var enc := GameData.table(DIR + "encounters")
	if rules.is_empty() or skills.is_empty() or units.is_empty() or abilities.is_empty():
		p.append("brp: data/rulesets/brp/ rules, skills, units and abilities .json must all exist")
		return
	var chars: Array = rules.get("characteristics", [])
	if chars.size() != 7:
		p.append("brp rules.json: characteristics should be the seven BRP ones, got %s" % [chars])
	var last := -999
	for row in rules.get("damage_bonus", []):
		if int(row.get("max", 0)) <= last:
			p.append("brp rules.json: damage_bonus rows must rise (max %s)" % row.get("max", 0))
		last = int(row.get("max", 0))
	var all_skills: Dictionary = GameData.table("rules").get("skills", {})
	for k in rules.get("skill_map", {}):
		if not skills.has(str(rules["skill_map"][k])):
			p.append("brp rules.json skill_map: %s -> unknown BRP skill '%s'" % [k, rules["skill_map"][k]])
		if not all_skills.has(str(k)):
			p.append("brp rules.json skill_map: '%s' is not a check id of data/rules.json" % k)
	for sid in skills:
		var b = skills[sid].get("base", 0)
		if b is Dictionary and not str(b.get("stat", "")) in chars:
			p.append("brp skill %s: base stat '%s' is not a characteristic" % [sid, b.get("stat", "")])
	for aid in abilities:
		if str(aid).begins_with("_"):
			continue
		if not str(aid).begins_with("brp_"):
			p.append("brp ability %s: ids need the brp_ prefix (merged into abilities_db)" % aid)
		var ad: Dictionary = abilities[aid]
		if ad.has("skill") and not skills.has(str(ad["skill"])):
			p.append("brp ability %s: unknown skill '%s'" % [aid, ad["skill"]])
	var professions := {}
	for uid in units:
		if str(uid).begins_with("_"):
			continue
		var ud: Dictionary = units[uid]
		var where := "brp unit " + str(uid)
		if not str(uid).begins_with("brp_"):
			p.append("%s: ids need the brp_ prefix (merged into units_db)" % where)
		if str(ud.get("ruleset", "")) != "brp":
			p.append("%s: needs \"ruleset\": \"brp\"" % where)
		for ch in chars:
			if not ud.get("stats", {}).has(ch):
				p.append("%s: stats missing %s" % [where, str(ch).to_upper()])
		for sk in ud.get("skills", {}):
			if not skills.has(str(sk)):
				p.append("%s: unknown skill '%s'" % [where, sk])
			elif int(ud["skills"][sk]) < 0 or int(ud["skills"][sk]) > 100:
				p.append("%s: skill %s %s%% out of 0-100" % [where, sk, ud["skills"][sk]])
		if ud.has("parry") and not skills.has(str(ud["parry"])):
			p.append("%s: parry skill '%s' unknown" % [where, ud["parry"]])
		for a in ud.get("abilities", []):
			var ad2: Dictionary = abilities.get(str(a), {})
			if ad2.is_empty():
				p.append("%s: ability '%s' not in rulesets/brp/abilities.json" % [where, a])
			elif ad2.has("skill") and not ud.get("skills", {}).has(str(ad2["skill"])) and int(skills.get(str(ad2["skill"]), {}).get("base", 0) if skills.get(str(ad2["skill"]), {}).get("base", 0) is not Dictionary else 1) <= 0:
				p.append("%s: no %s skill for '%s' (base 0%%)" % [where, ad2["skill"], a])
		if str(ud.get("kind", "")) == "character":
			var prof := str(ud.get("profession", ""))
			if prof == "":
				p.append("%s: a character needs a profession" % where)
			elif professions.has(prof):
				p.append("%s: profession '%s' already has a sample character (%s)" % [where, prof, professions[prof]])
			professions[prof] = uid
	var profs := GameData.table(DIR + "professions")
	for pid in profs:
		if str(pid).begins_with("_"):
			continue
		var pd: Dictionary = profs[pid]
		for sk in pd.get("skills", []):
			if not skills.has(str(sk)):
				p.append("brp profession %s: unknown skill '%s'" % [pid, sk])
		for a in pd.get("abilities", []):
			if not abilities.has(str(a)):
				p.append("brp profession %s: unknown ability '%s'" % [pid, a])
		if pd.has("sample") and str(units.get(str(pd["sample"]), {}).get("profession", "")) != str(pid):
			p.append("brp profession %s: sample '%s' is not a %s" % [pid, pd["sample"], pid])
	for ch in rules.get("creation", {}).get("rolls", {}):
		if not ch in chars:
			p.append("brp rules.json creation: '%s' is not a characteristic" % ch)
	for pid in rules.get("party", []):
		if not units.has(str(pid)):
			p.append("brp rules.json party: unknown unit '%s'" % pid)
	for eid in enc:
		if str(eid).begins_with("_"):
			continue
		var e: Dictionary = enc[eid]
		if not ResourceLoader.exists("res://rooms/%s.tscn" % e.get("room", "")):
			p.append("brp encounter %s: no room rooms/%s.tscn" % [eid, e.get("room", "")])
		for en in e.get("enemies", []):
			if not units.has(str(en.get("unit", ""))):
				p.append("brp encounter %s: unknown unit '%s'" % [eid, en.get("unit", "")])
			if en.get("at", []).size() != 2:
				p.append("brp encounter %s: 'at' must be [x, z]" % eid)
