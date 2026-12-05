@tool
class_name Ruleset24xx
extends Ruleset
## 24XX (Jason Tocci's tiny universal system, SRD v1.4, CC BY 4.0, see data/rulesets/24xx/LICENSE.md),
## written in our own words as a generic core. No genre lives here: skills, careers, backgrounds, gear,
## threats and trackers come from a PACK, data/rulesets/24xx/packs/<pack>/pack.json (plus the pack's own
## units/abilities/items/statuses). An adventure picks its pack ("ruleset": "24xx", "pack": "derelict").
##
## Resolution: a check is one d6 at STEPS 0. Each step up (a relevant skill or background, good gear, help,
## an easy task) rolls one more d6 and keeps the HIGHEST; each step down (injury, a hindrance, a hard task)
## rolls one more and keeps the LOWEST. Steps are capped at +-2 (three dice). Bands on the kept die:
## 1-2 failure, 3-4 partial (dialogue "partial": success with a cost), 5-6 full success.
## Edge: each character holds Edge points (Unit.rs["edge"], refilled by a long rest); a failed roll is
## rerolled once for 1 Edge and the better die is kept.
## Risk: a dialogue check may carry "risk": n (harm taken on failure; half of it on a partial).
## Harm: HP. Below half HP a character is Bloodied (one step down on everything).
##
## Tactical layer (24XX has no turn order, so, as in the PbtA ruleset):
##  - Turn order is the spotlight: the party acts first, then the threats.
##  - A party action is the ability's skill roll (the target's armor is steps against it): full = hit; partial = hit and the attacker is Exposed
##    (one step down for a round); failure = miss.
##  - A threat's turn: the TARGET rolls to defend (steps = armor + help - injury): full = avoided,
##    partial = half harm, failure = full harm. Threats never roll.

const DIR := "res://data/rulesets/24xx/"
const PREFIX := "24xx_"

var _pack_cache: Dictionary = {}   # pack id -> pack.json
var _rules: Dictionary = {}
var pack_override := ""   # tests: force a pack


func display_name() -> String:
	return "24XX (Jason Tocci, CC BY 4.0)"


func rules() -> Dictionary:
	if _rules.is_empty():
		_rules = GameData.table("rulesets/24xx/rules")
	return _rules


func _gs():
	var ml = Engine.get_main_loop()
	return ml.root.get_node_or_null("GameState") if ml is SceneTree else null


func supports_module(_module_id: String) -> bool:
	return false   # the 5e modules assume d20 math


# --- Packs -----------------------------------------------------------------------------

static func pack_ids() -> PackedStringArray:
	var out := PackedStringArray()
	var da := DirAccess.open(DIR + "packs")
	if da:
		for d in da.get_directories():
			if FileAccess.file_exists(DIR + "packs/%s/pack.json" % d):
				out.append(d)
	out.sort()
	return out


func load_pack(pid: String) -> Dictionary:
	if not _pack_cache.has(pid):
		_pack_cache[pid] = GameData.table("rulesets/24xx/packs/%s/pack" % pid)
	return _pack_cache[pid]


## The pack in play: tests' pack_override, --24xx-pack <id>, the adventure's "pack", else rules.json default_pack.
func pack_id() -> String:
	if pack_override != "":
		return pack_override
	var args := OS.get_cmdline_user_args()
	var at := args.find("--24xx-pack")
	if at >= 0 and at + 1 < args.size():
		return args[at + 1]
	var gs = _gs()
	if gs:
		var adv := str(gs.adventure) if str(gs.adventure) != "" else str(gs.next_adventure)
		if adv != "":
			var a = GameData.table("adventures").get(adv, {})
			if a is Dictionary and a.has("pack"):
				return str(a["pack"])
	return str(rules().get("default_pack", "derelict"))


func pack() -> Dictionary:
	return load_pack(pack_id())


# --- Careers (classes) and backgrounds ----------------------------------------------------

## Every pack's careers (ids are unique: 24xx_<pack>_<name>), so any pack's unit resolves its career.
func class_table() -> Dictionary:
	var out := {}
	for pid in pack_ids():
		out.merge(load_pack(pid).get("careers", {}))
	return out


## The creator offers only the pack in play.
func creator_classes() -> Dictionary:
	return pack().get("careers", {})


func default_class() -> String:
	var ids: Array = creator_classes().keys()
	return str(ids[0]) if not ids.is_empty() else ""


func backgrounds() -> Dictionary:
	return pack().get("backgrounds", {})


# --- Skills ----------------------------------------------------------------------------------

## Core skills merged with the pack in play (a pack may rename a core skill or add its own): id -> {name, text}.
func skill_defs(pid := "") -> Dictionary:
	var out: Dictionary = rules().get("skills", {}).duplicate(true)
	var pk := load_pack(pid) if pid != "" else pack()
	for k in pk.get("skills", {}):
		out[k] = pk["skills"][k]
	return out


func stats() -> PackedStringArray:
	return PackedStringArray()   # no ability scores in 24XX


## skill id -> "" (no governing stat); the editors list the keys.
func skills() -> Dictionary:
	var out := {}
	for k in skill_defs():
		out[k] = ""
	return out


func check_ids() -> PackedStringArray:
	var out := PackedStringArray(skill_defs().keys())
	out.sort()
	return out


## Any pack's skill or a core skill (a dialogue is checked against every pack: they ship together).
func is_check_id(what: String) -> bool:
	if rules().get("skills", {}).has(what):
		return true
	for pid in pack_ids():
		if load_pack(pid).get("skills", {}).has(what):
			return true
	return false


func check_label(what: String) -> String:
	return str(skill_defs().get(what, {}).get("name", what.replace("_", " ").capitalize()))


# --- Dice: steps and bands -----------------------------------------------------------------

func max_steps() -> int:
	return int(rules().get("max_steps", 2))


func band_partial() -> int:
	return int(rules().get("band_partial", 3))


func band_full() -> int:
	return int(rules().get("band_full", 5))


## Roll the pool for `steps`: 1 + |steps| d6, keep the highest (steps >= 0) or the lowest.
func roll_pool(steps: int) -> Dictionary:
	steps = clampi(steps, -max_steps(), max_steps())
	var dice: Array = []
	for i in 1 + absi(steps):
		dice.append(Dice.roll("1d6"))
	var kept: int = int(dice.max()) if steps >= 0 else int(dice.min())
	return {"roll": kept, "rolls": dice, "steps": steps}


func tier(kept: int) -> String:
	if kept >= band_full():
		return "full"
	if kept >= band_partial():
		return "mixed"
	return "fail"


## Chance (0..1) that a pool at `steps` keeps a die of at least `n`.
static func p_at_least(steps: int, n: int) -> float:
	var single := clampf((7 - n) / 6.0, 0.0, 1.0)   # one d6 >= n
	var k := 1 + mini(absi(steps), 2)
	if steps >= 0:
		return 1.0 - pow(1.0 - single, k)
	return pow(single, k)


func roll_die(advantage := false, disadvantage := false) -> Dictionary:
	return roll_pool((1 if advantage else 0) - (1 if disadvantage else 0))


## A dialogue check's "dc" is a difficulty word: 10 = standard; easier is +1 step, harder -1 or -2.
func dc_step(dc: int) -> int:
	if dc <= 7:
		return 1
	if dc <= 12:
		return 0
	if dc <= 16:
		return -1
	return -2


# --- Steps of a unit -----------------------------------------------------------------------

func injury_steps(u) -> int:
	if u and u.alive and int(u.max_hp) > 0 and int(u.hp) * 2 <= int(u.max_hp):
		return int(rules().get("injury_steps", -1))
	return 0


## Steps a unit has on skill `what`: proficiency (career or background skill), gear, help/hindrance
## (statuses ride on hit_bonus) and injury. Capped at +-max_steps.
func steps_for(u, what: String) -> int:
	if u == null:
		return 0
	var s := 0
	if what != "" and what in u.proficient_skills:
		s += 1
	var gs = _gs()
	if gs:
		for slot in u.equipment:
			var iid := str(u.equipment[slot])
			if iid == "":
				continue
			var st: Dictionary = gs.item(iid).get("steps", {})
			s += int(st.get(what, 0)) + int(st.get("*", 0))
	s += int(u.hit_bonus) + injury_steps(u)
	return clampi(s, -max_steps(), max_steps())


## Steps a unit has when defending: armor, help/hindrance, injury.
func defend_steps(u) -> int:
	return clampi(int(u.ac) + int(u.hit_bonus) + injury_steps(u), -max_steps(), max_steps())


func check_bonus(u, what: String) -> int:
	return steps_for(u, what)


# --- Edge ------------------------------------------------------------------------------------

func edge_of(u) -> int:
	return int(u.rs.get("edge", int(rules().get("edge_start", 1)))) if u else 0


func spend_edge(u) -> void:
	u.rs["edge"] = maxi(edge_of(u) - 1, 0)


func on_long_rest(u) -> void:
	u.rs["edge"] = int(rules().get("edge_start", 1))


## One roll for `u` at `steps`; a failed party roll spends 1 Edge to roll again and keep the better.
func roll_for(u, steps: int) -> Dictionary:
	var r := roll_pool(steps)
	r["edge"] = false
	if tier(int(r["roll"])) == "fail" and u and u.party_side() and edge_of(u) > 0:
		var r2 := roll_pool(steps)
		spend_edge(u)
		r["edge"] = true
		r["rolls"] = r["rolls"] + r2["rolls"]
		r["roll"] = maxi(int(r["roll"]), int(r2["roll"]))
	return r


# --- Checks ---------------------------------------------------------------------------------

## dc is a difficulty word (see dc_step). A partial (3-4) succeeds with "branch": "partial".
func check(u, what: String, dc: int, advantage := false, disadvantage := false) -> Dictionary:
	var st := steps_for(u, what) + dc_step(dc) + (1 if advantage else 0) - (1 if disadvantage else 0)
	var r := roll_for(u, st)
	var t := tier(int(r["roll"]))
	return {"total": int(r["roll"]), "roll": int(r["roll"]), "rolls": r["rolls"], "bonus": int(r["steps"]), "dc": dc,
		"success": t != "fail", "tier": t, "branch": "partial" if t == "mixed" else "", "edge": r["edge"]}


## A dialogue/interactable check dict. "risk": n = harm the roller takes on a failure (half on a partial).
func check_def(u, c: Dictionary, dc: int, advantage := false) -> Dictionary:
	var r := check(u, str(c.get("skill", "")), dc, advantage)
	var notes: Array = []
	if r["edge"]:
		notes.append("Edge spent: rolled again.")
	var risk := int(c.get("risk", 0))
	if risk > 0 and u and r["tier"] != "full":
		var harm := risk if r["tier"] == "fail" else int(risk / 2.0)
		if harm > 0:
			var taken: int = u.take_damage(harm)
			notes.append("%s takes %d harm." % [u.display_name, taken])
	if not notes.is_empty():
		r["note"] = " ".join(notes)
	return r


func stat_save(u, stat: String, dc: int) -> bool:
	return bool(check(u, stat, dc)["success"])


func saving_throw(u, stat: String, dc: int, advantage := false) -> Dictionary:
	return check(u, stat, dc, advantage)


## A contested difficulty: standard.
func opposed_roll(_stat_block: Dictionary, _stat: String) -> int:
	return 10


func save_fail_chance(u, stat: String, dc: int) -> float:
	return 1.0 - p_at_least(steps_for(u, stat) + dc_step(dc), band_partial())


func die_faces() -> int:
	return 6


func dc_text(dc: int) -> String:
	match dc_step(dc):
		1: return "Easy"
		0: return "Standard"
		-1: return "Hard"
	return "Daunting"


func dc_hint() -> String:
	return "Difficulty word. 6 easy (+1 step) · 10 standard · 14 hard (-1 step) · 18 daunting (-2 steps)."


func bonus_text(bonus: int) -> String:
	return "even" if bonus == 0 else "%+d step" % bonus


func roll_text(r: Dictionary) -> String:
	var rolls: Array = r.get("rolls", [r["roll"]])
	var s := "[ %s ]" % " ".join(rolls.map(func(x): return str(x)))
	if rolls.size() > 1:
		s += " keep %s: %d" % ["best" if int(r["bonus"]) >= 0 else "worst", int(r["roll"])]
	return s


func roll_text_short(r: Dictionary) -> String:
	return "[%d]" % int(r["roll"])


func result_text(r: Dictionary) -> String:
	match str(r.get("tier", "")):
		"full": return "FULL SUCCESS"
		"mixed": return "PARTIAL: SUCCESS WITH A COST"
	return "FAILURE"


func has_partial_results() -> bool:
	return true


# --- Combat ---------------------------------------------------------------------------------

func initiative(u) -> int:
	return (100 if u.party_side() else 0) + steps_for(u, "notice") * 2 + randi() % 2   # spotlight: the party, then the threats


func attack_bonus(user, ability: Dictionary) -> int:
	if not user.party_side():
		return 0
	return steps_for(user, str(ability.get("skill", "scrap")))


func defense(u) -> int:
	return int(u.ac)


## The number Combat/AI pass to attack_roll/hit_chance, so armor can ride along as steps:
## party attacker: 20 + the target's armor (each point is a step down for the attacker);
## threat attacker: 10 + the target's defending steps (the target rolls to avoid).
func defense_against(attacker, target) -> int:
	if attacker.party_side():
		return 20 + int(target.ac)
	return 10 + defend_steps(target)


func attack_roll(user, ability: Dictionary, target, adv: bool, dis: bool, bonus: int, _target_defense: int) -> Dictionary:
	if user.party_side():
		var r := roll_for(user, bonus + (1 if adv else 0) - (1 if dis else 0) - maxi(int(target.ac), 0))
		var t := tier(int(r["roll"]))
		var sk := str(ability.get("skill", "scrap"))
		return {"roll": int(r["roll"]), "total": int(r["roll"]), "hit": t != "fail", "crit": false, "tier": t, "rolls": r["rolls"],
			"note": "%s %s%s" % [check_label(sk), {"full": "full", "mixed": "partial", "fail": "fail"}[t], " (Edge)" if r["edge"] else ""]}
	# a threat's turn: the target rolls to defend
	var d := roll_for(target, defend_steps(target) - (1 if adv else 0) + (1 if dis else 0))
	var t2 := tier(int(d["roll"]))
	return {"roll": int(d["roll"]), "total": int(d["roll"]), "hit": t2 != "full", "crit": false, "tier": t2, "rolls": d["rolls"],
		"damage_scale": 0.5 if t2 == "mixed" else 1.0,
		"note": "%s defends: %s%s" % [target.display_name, {"full": "avoided", "mixed": "half harm", "fail": "full harm"}[t2], " (Edge)" if d["edge"] else ""]}


func hit_chance(bonus: int, target_defense: int, adv: bool, dis: bool) -> float:
	var a := (1 if adv else 0) - (1 if dis else 0)
	if target_defense >= 20:   # a party attack: the target's armor is steps against the attacker
		return p_at_least(bonus + a - (target_defense - 20), band_partial())
	if target_defense >= 8:   # a threat's attack: the target must roll a full success to avoid it
		return 1.0 - p_at_least(target_defense - 10 - a, band_full())
	return p_at_least(bonus + a, maxi(target_defense, 1))


func crit_extra(_dmg_expr: String) -> int:
	return 0


func damage_mod(_u, _stat: String) -> int:
	return 0   # harm is the weapon's die; no ability modifier


## A partial defense halves the harm (never below 1).
func final_damage(_user, _ability: Dictionary, _target, dmg: int, _dmg_expr: String, roll: Dictionary) -> int:
	var scale := float(roll.get("damage_scale", 1.0))
	if dmg <= 0 or scale >= 1.0:
		return maxi(dmg, 0)
	return maxi(ceili(dmg * scale), 1)


func effect_dc(_u) -> int:
	return 10


func attach(rules_node: Node) -> void:
	rules_node.hook("attack_resolved", _on_attack)


## A party partial leaves the attacker Exposed (one step down) until its next turn.
func _on_attack(ctx: Dictionary) -> void:
	var roll: Dictionary = ctx.get("roll", {})
	var user = ctx["user"]
	if user.party_side() and str(roll.get("tier", "")) == "mixed" and user.alive:
		user.add_status("24xx_exposed", 2)


# --- Units ------------------------------------------------------------------------------------

func recalc(u, m: Dictionary) -> void:
	var cd: Dictionary = u.class_def()
	if not cd.is_empty():
		u.max_hp = int(cd.get("base_hp", 6)) + int(m.get("hp", 0))
	else:
		u.max_hp = int(u.base.get("hp", 4)) + int(m.get("hp", 0))
	u.ac = clampi(int(u.base.get("armor", 0)) + int(m.get("ac", 0)), 0, max_steps())


# --- Trackers and dialogue events ------------------------------------------------------------

func track_value(id: String) -> int:
	var gs = _gs()
	var def: Dictionary = pack().get("trackers", {}).get(id, {})
	return int(gs.flags.get("x24_track_" + id, int(def.get("start", 0)))) if gs else 0


func track(id: String, add: int) -> Array:
	var gs = _gs()
	var def: Dictionary = pack().get("trackers", {}).get(id, {})
	if gs == null or def.is_empty():
		return []
	var mx := int(def.get("max", 4))
	var v := clampi(track_value(id) + add, 0, mx)
	gs.set_flag("x24_track_" + id, v)
	if v >= mx:
		gs.set_flag("x24_track_%s_full" % id, true)
	return ["%s: %d / %d%s" % [def.get("name", id), v, mx, " (full!)" if v >= mx else ""]]


## {"type": "ruleset", "clock": "alarm", "add": 1}  |  {"harm": 1, "who": "leader"|"all"}  |  {"edge": 1}
func dialogue_event(ev: Dictionary, party: Array) -> Array:
	var out: Array = []
	if ev.has("clock"):
		out.append_array(track(str(ev["clock"]), int(ev.get("add", 1))))
	if ev.has("harm"):
		var who: Array = party.filter(func(u): return u.alive)
		if str(ev.get("who", "leader")) != "all" and not who.is_empty():
			who = [who[0]]
		for u in who:
			out.append("%s takes %d harm." % [u.display_name, u.take_damage(int(ev["harm"]))])
	if ev.has("edge"):
		for u in party:
			u.rs["edge"] = clampi(edge_of(u) + int(ev["edge"]), 0, int(rules().get("edge_max", 3)))
		out.append("Edge %+d for the party." % int(ev["edge"]))
	return out


# --- Advancement (stubbed: one tier, no level-up screen) ----------------------------------------

func level_cap() -> int:
	return int(rules().get("level_cap", 1))


func xp_for_level(_level: int) -> int:
	return 0


func proficiency(_level: int) -> int:
	return 0


# --- Presentation -------------------------------------------------------------------------------

func defense_label() -> String:
	return "Armor"


func hud_line(u) -> String:
	return "Edge %d" % edge_of(u) if u.party_side() else ""


func sheet_lines(u) -> Array:
	var sk: Array = u.proficient_skills.map(func(k): return check_label(str(k)))
	var lines := ["HP %d / %d   Armor %d   Edge %d   Move %.0f m" % [u.hp, u.max_hp, u.ac, edge_of(u), u.speed],
		"Skills: %s" % (", ".join(sk) if not sk.is_empty() else "none")]
	for tid in pack().get("trackers", {}):
		lines.append("%s %d / %d" % [pack()["trackers"][tid].get("name", tid), track_value(tid), int(pack()["trackers"][tid].get("max", 4))])
	return lines


func ui_path(kind: String) -> String:
	return "res://scenes/character_creator.tscn" if kind == "creator" else ""


# --- Creator (shared creator hooks) -------------------------------------------------------------

func creator_scores() -> Dictionary:
	return {"mode": "array", "array": [10, 10, 10, 10, 10, 10],
		"note": "24XX has no ability scores: leave this tab as it is. Your career and background are on the Career tab."}


func creator_tabs() -> PackedStringArray:
	return PackedStringArray(["Identity", "Picks", "Look"])


func creator_picks_title() -> String:
	return "Career"


## The pack's backgrounds (one extra skill) first, then the career's own picks (gear, drive...).
func creator_picks(cls: String) -> Array:
	var out: Array = []
	var bg := backgrounds()
	if not bg.is_empty():
		var opts: Array = []
		for bid in bg:
			opts.append({"id": bid, "name": bg[bid].get("name", bid), "skill": bg[bid].get("skill", ""),
				"desc": "%s (skill: %s)" % [bg[bid].get("desc", ""), check_label(str(bg[bid].get("skill", "")))]})
		out.append({"id": "background", "label": "Background", "options": opts})
	out.append_array(class_table().get(cls, {}).get("picks", []))
	return out


func creator_finish(def: Dictionary, picks: Dictionary) -> void:
	def["ruleset"] = "24xx"
	def["kind"] = "character"
	def["pack"] = pack_id()
	def["picks"] = picks.duplicate()
	def.erase("ac")
	var skills_now: Array = def.get("skills", []).duplicate()
	for pk in creator_picks(str(def.get("class", ""))):
		for o in pk.get("options", []):
			if str(o.get("id", "")) != str(picks.get(pk.get("id", ""), "")):
				continue
			if str(o.get("skill", "")) != "" and not str(o["skill"]) in skills_now:
				skills_now.append(str(o["skill"]))
			for slot in o.get("equipment", {}):
				def["equipment"][slot] = o["equipment"][slot]
			if o.has("abilities"):
				def["abilities"] = def.get("abilities", []) + o["abilities"]
			if o.has("items"):
				def["start_items"] = o["items"].duplicate()
	def["skills"] = skills_now


func starting_hp(c: Dictionary, _scores: Dictionary) -> int:
	return int(c.get("base_hp", 6))


func class_summary(c: Dictionary) -> String:
	var ab: Array = c.get("levels", {}).get("1", {}).get("abilities", [])
	return "%s   HP %d\nSkills: %s   Actions: %s\n%s" % [pack().get("name", ""), int(c.get("base_hp", 6)),
		", ".join(c.get("skills", []).map(func(k): return check_label(str(k)))),
		", ".join(ab.map(func(a): return str(GameData.content("abilities").get(a, {}).get("name", a)))), c.get("desc", "")]


# --- Validation ------------------------------------------------------------------------------------

func validate(p: Array) -> void:
	var ab := GameData.content("abilities")
	var it := GameData.content("items")
	var st := GameData.content("statuses")
	var un := GameData.content("units")
	var core_skills: Dictionary = rules().get("skills", {})
	if core_skills.is_empty():
		p.append("24xx: rules.json has no core 'skills'")
	if band_partial() >= band_full() or band_partial() < 2 or band_full() > 6:
		p.append("24xx: rules.json bands must satisfy 2 <= band_partial < band_full <= 6")
	if pack_ids().is_empty():
		p.append("24xx: no packs in data/rulesets/24xx/packs/")
	for pid in pack_ids():
		var pk := load_pack(pid)
		var w := "24xx pack " + pid
		for k in ["name", "careers", "backgrounds", "threats"]:
			if not pk.has(k):
				p.append("%s: missing '%s'" % [w, k])
		var skill_ids: Dictionary = skill_defs(pid)
		for sid in pk.get("skills", {}):
			if not pk["skills"][sid].has("name"):
				p.append("%s skill %s: missing name" % [w, sid])
		for bid in pk.get("backgrounds", {}):
			if not skill_ids.has(str(pk["backgrounds"][bid].get("skill", ""))):
				p.append("%s background %s: skill '%s' unknown" % [w, bid, pk["backgrounds"][bid].get("skill", "")])
		for cid in pk.get("careers", {}):
			var c: Dictionary = pk["careers"][cid]
			if not str(cid).begins_with("24xx_%s_" % pid):
				p.append("%s: career id '%s' must start with 24xx_%s_" % [w, cid, pid])
			if int(c.get("base_hp", 0)) <= 0:
				p.append("%s career %s: base_hp must be > 0" % [w, cid])
			for sk in c.get("skills", []):
				if not skill_ids.has(str(sk)):
					p.append("%s career %s: skill '%s' unknown" % [w, cid, sk])
			var pre: Dictionary = c.get("preset", {})
			for sname in Unit.STATS:
				if int(pre.get(sname, 0)) != 10:
					p.append("%s career %s: preset.%s must be 10 (the creator's array is all 10s)" % [w, cid, sname])
			for a in c.get("levels", {}).get("1", {}).get("abilities", []):
				if not ab.has(str(a)):
					p.append("%s career %s: unknown ability '%s'" % [w, cid, a])
			for slot in c.get("equipment", {}):
				var iid := str(c["equipment"][slot])
				if not it.has(iid) or str(it[iid].get("slot", "")) != str(slot):
					p.append("%s career %s: '%s' is not a %s item" % [w, cid, iid, slot])
			for pick in c.get("picks", []):
				for o in pick.get("options", []):
					for iid in o.get("items", {}):
						if not it.has(str(iid)):
							p.append("%s career %s pick: unknown item '%s'" % [w, cid, iid])
					for slot in o.get("equipment", {}):
						if not it.has(str(o["equipment"][slot])):
							p.append("%s career %s pick: unknown item '%s'" % [w, cid, o["equipment"][slot]])
					for a in o.get("abilities", []):
						if not ab.has(str(a)):
							p.append("%s career %s pick: unknown ability '%s'" % [w, cid, a])
			if not un.has(cid):
				p.append("%s: career %s has no sample character (unit '%s')" % [w, cid, cid])
		for tid in pk.get("threats", []):
			if not un.has(str(tid)):
				p.append("%s: threat '%s' not a unit" % [w, tid])
			elif not str(tid).begins_with("24xx_"):
				p.append("%s: threat '%s' must start with 24xx_" % [w, tid])
	# content-pack ids carry the ruleset prefix
	for t in ["units", "abilities", "items", "statuses"]:
		for path in GameData.pack_files(t):
			if not path.begins_with(DIR):
				continue
			var d := GameData.table(path.trim_prefix("res://data/").trim_suffix(".json"))
			for k in d:
				if not str(k).begins_with("_") and not str(k).begins_with(PREFIX):
					p.append("%s: id '%s' must start with 24xx_" % [path, k])
	for iid in it:
		if not str(iid).begins_with(PREFIX) or not it[iid] is Dictionary:
			continue
		for sk in it[iid].get("steps", {}):
			if sk != "*" and not is_check_id(str(sk)):
				p.append("item %s: steps names unknown skill '%s'" % [iid, sk])
	for aid in ab:
		if str(aid).begins_with(PREFIX) and ab[aid] is Dictionary and ab[aid].has("skill") and not is_check_id(str(ab[aid]["skill"])):
			p.append("ability %s: skill '%s' unknown" % [aid, ab[aid]["skill"]])
	for sid in st:
		if str(sid).begins_with(PREFIX) and st[sid] is Dictionary and not st[sid].has("name"):
			p.append("status %s: missing name" % sid)
	# adventures that run on 24xx name a real pack; dialogue tracker events name a real tracker
	var advs := GameData.table("adventures")
	for aid in advs:
		if advs[aid] is Dictionary and str(advs[aid].get("ruleset", "")) == "24xx" and not str(advs[aid].get("pack", "")) in pack_ids():
			p.append("adventures.json %s: 24xx pack '%s' doesn't exist" % [aid, advs[aid].get("pack", "")])
	var all_tracks := {}
	for pid in pack_ids():
		all_tracks.merge(load_pack(pid).get("trackers", {}))
	for f in GameData.file_ids("res://data/dialogue", "json"):
		var dd := GameData.table("dialogue/" + f)
		if str(dd.get("ruleset", "")) != "24xx":
			continue
		for n in dd.get("nodes", {}):
			var ev = dd["nodes"][n].get("event", {})
			if ev is Dictionary and str(ev.get("type", "")) == "ruleset" and ev.has("clock") and not all_tracks.has(str(ev["clock"])):
				p.append("dialogue %s/%s: clock '%s' isn't in any 24xx pack" % [f, n, ev["clock"]])
