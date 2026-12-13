@tool
class_name CustomLancer
extends Ruleset
## The custom ruleset's `resolution.family: "lancer"` (docs/system_format.md, "Lancer"); was scripts/rulesets/lancer.
## RulesetCustom hands every rule method to this object while the active system uses that family (it extends Ruleset
## only for the interface defaults). Numbers, frames, NPC classes and tables are system.json's `lancer` section
## (data/systems/ln/); a new mech setting is a new system folder with family "lancer".
## Lancer (unofficial work published via the Lancer Third Party License; Lancer is copyright Massif Press).
## A small tactical mech ruleset in this project's own words: no Massif text, art or logos. The mechanics follow
## the published game's general shape (d20 + bonus against a target number, accuracy and difficulty as d6s,
## structure and stress tables, heat) but every number, table and sentence here is our own reading.
##
## UNITS. A pilot is a Unit whose class is a "pilot class" (one per frame: ln_pilot_everest...). The mech and the
## pilot are one unit: frame stats + HASE (hull, agility, systems, engineering) + grit give HP, Evasion,
## E-Defense, heat capacity, speed. The four HASE values ride on the shared six slots: STR = hull, DEX = agility,
## INT = systems, CON = engineering (WIS and CHA are unused). License level (LL) is Unit.level, 1..6; each level
## up raises one HASE value by 1 (Unit.asi). Enemies are NPC units: {"lancer": {"npc": "ln_npc_assault"}}.
##
## DICE. Checks and attacks are d20 + bonus. Accuracy (+N) adds the highest of N d6s, difficulty (-N) subtracts
## the highest of N d6s; they cancel one for one. Every check targets 10; a dialogue DC becomes difficulty dice
## (system.json lancer difficulty_by_dc). An attack hits at or above Evasion (tech attacks: E-Defense); a total of 20+
## is a crit (the damage is rolled twice, keep the higher). Armor takes flat damage off kinetic, explosive and
## energy hits; Exposed doubles them first. Heat damage goes on the heat meter instead of HP.
##
## STATE (Unit.rs, saved): heat, lost_structure, lost_stress, oc (Overcharge count this fight), offline
## (abilities knocked out), stab (Stabilize repair used this fight), destroyed. Derived numbers are rebuilt by
## recalc() and cached on the unit as meta "ln".
## - HP 0: structure damage. HP refills (less the overflow), a table roll (1d6 per structure lost, lowest) sets a
##   consequence, two or more 1s or the last structure = destroyed.
## - Heat over the cap: stress damage, same kind of table. Heat over the cap carries over. A weapon that would
##   push you over the cap will not fire (the interlock); Overcharge is the deliberate way to run hot.
## - Turn order alternates sides (order_turns). Full actions ("cost": "full") use both quick actions.
## - Heat, Overcharge and per-fight conditions clear when a fight ends; a long rest is a full repair.

const HASE := ["hull", "agility", "systems", "engineering"]
const HASE_STAT := {"hull": "str", "agility": "dex", "systems": "int", "engineering": "con"}
const STAT_HASE := {"str": "hull", "dex": "agility", "int": "systems", "con": "engineering", "wis": "systems", "cha": "agility"}
const DAMAGE_KINDS := ["kinetic", "explosive", "energy"]
const PILOT_PREFIX := "ln_pilot_"
const TARGET := 10

var _rules: Dictionary = {}
var _classes: Dictionary = {}


var owner_rs = null   # the RulesetCustom that owns this (null: standalone, reads data/systems/<id>/ itself)


func _init(owner = null, sid := "ln") -> void:
	owner_rs = owner
	id = sid


## The lancer rules of the running custom ruleset (dialogs, tests), else a fresh one on system "ln".
static func find() -> CustomLancer:
	var ml = Engine.get_main_loop()
	var rn = ml.root.get_node_or_null("Rules") if ml is SceneTree else null
	var cr = rn.ruleset if rn != null else null
	if cr is RulesetCustom and cr.family() == "lancer":
		return cr._ln
	return CustomLancer.new(null, "ln")


func _system() -> Dictionary:
	if owner_rs != null:
		return owner_rs.sys()
	return GameData.table("systems/%s/system" % id)


## "rules" is system.json's `lancer` section; content tables are data/systems/<id>/<name>.json.
func rule_table(table_name: String) -> Dictionary:
	if table_name == "rules":
		var v = _system().get("lancer", {})
		return v if v is Dictionary else {}
	return GameData.table("systems/%s/%s" % [id, table_name])


# --- Data access -----------------------------------------------------------------------

func lrules() -> Dictionary:
	if _rules.is_empty():
		_rules = rule_table("rules")
	return _rules


func frames() -> Dictionary:
	return lrules().get("frames", {})


func npc_classes() -> Dictionary:
	return lrules().get("npc_classes", {})


func _gs():
	var ml = Engine.get_main_loop()
	return ml.root.get_node_or_null("GameState") if ml is SceneTree else null


func _status_def(sid: String) -> Dictionary:
	var gs = _gs()
	if gs:
		return gs.statuses_db.get(sid, {})
	return GameData.content("statuses").get(sid, {})


func _ability_def(aid: String) -> Dictionary:
	var gs = _gs()
	if gs:
		return gs.abilities_db.get(aid, {})
	return GameData.content("abilities").get(aid, {})


func display_name() -> String:
	return str(_system().get("meta", {}).get("name", "Lancer (unofficial)"))


func tables() -> PackedStringArray:
	return PackedStringArray()   # content lives in data/systems/<id>/ (merged like every system's)


func supports_module(_module_id: String) -> bool:
	return false


## "ln_everest" -> the pilot class id "ln_pilot_everest".
static func class_id_for(frame_id: String) -> String:
	return PILOT_PREFIX + frame_id.trim_prefix("ln_")


## Pilot classes: one per frame (Unit.class_def). "frame" names the frame, "preset" the recommended HASE spread.
func class_table() -> Dictionary:
	if not _classes.is_empty():
		return _classes
	var presets: Dictionary = lrules().get("hase_presets", {})
	var levels := {}
	for l in range(3, int(lrules().get("ll_cap", 6)) + 1):
		levels[str(l)] = {"asi": true}   # every license level raises one HASE value
	for fid in frames():
		var f: Dictionary = frames()[fid]
		var ps: Dictionary = presets.get(fid, {})
		_classes[class_id_for(fid)] = {"name": "%s pilot" % f.get("name", fid), "frame": fid, "hp": int(f.get("hp", 8)),
			"desc": "%s (%s). %s" % [f.get("name", fid), f.get("manufacturer", ""), f.get("role", "")],
			"preset": {"str": int(ps.get("hull", 0)), "dex": int(ps.get("agility", 0)), "int": int(ps.get("systems", 0)),
				"con": int(ps.get("engineering", 0)), "wis": 0, "cha": 0},
			"levels": levels, "equipment": {}}
	return _classes


func default_class() -> String:
	return class_id_for("ln_everest")


func frame_of(u) -> Dictionary:
	var c: Dictionary = class_table().get(str(u.cls), {})
	return frames().get(str(c.get("frame", "")), {})


func is_pilot(u) -> bool:
	return u != null and class_table().has(str(u.cls))


func is_npc(u) -> bool:
	return u != null and npc_classes().has(str(u.base.get("lancer", {}).get("npc", "")))


## The derived numbers recalc() cached on the unit ({} for units that are not Lancer units).
func li(u) -> Dictionary:
	if u == null or not u.has_meta("ln"):
		return {}
	return u.get_meta("ln")


## Saved per-unit state with defaults filled in.
func st(u) -> Dictionary:
	var s: Dictionary = u.rs
	if not s.has("heat"):
		s["heat"] = 0
		s["lost_structure"] = 0
		s["lost_stress"] = 0
		s["oc"] = 0
		s["offline"] = []
		s["stab"] = false
		s["destroyed"] = false
	return s


func _post(text: String) -> void:
	print("[lancer] ", text)
	var ml = Engine.get_main_loop()
	if ml is SceneTree and ml.current_scene != null and "hud" in ml.current_scene and ml.current_scene.hud != null:
		ml.current_scene.hud.post(text)


# --- Hooks into the engine ------------------------------------------------------------------

func attach(rules_node: Node) -> void:
	rules_node.hook("unit_abilities", _on_unit_abilities)
	rules_node.hook("ability_used", _on_ability_used)
	rules_node.hook("attack_resolved", _on_attack_resolved)
	rules_node.hook("perform_special", _on_special)
	rules_node.hook("ai_special", _on_ai_special)
	rules_node.hook("ai_turn", _on_ai_turn)
	rules_node.hook("combat_end", _on_combat_end)


## Pilots always have the generic actions (Barrage, Overcharge, Stabilize, Lock On).
func _on_unit_abilities(ctx: Dictionary) -> void:
	var u = ctx["unit"]
	if not is_pilot(u):
		return
	var abil: Array = ctx["abilities"]
	for a in lrules().get("generic_actions", []):
		if a not in abil:
			abil.append(a)


# --- Units: derived stats -------------------------------------------------------------------

func _tech_bonus(u) -> int:
	var n := 0
	for sid in u.all_status_ids():
		n += int(_status_def(str(sid)).get("ln_tech_bonus", 0))
	return n


func recalc(u, m: Dictionary) -> void:
	var sq := float(lrules().get("square", 1.5))
	var info := {}
	if is_pilot(u):
		var f := frame_of(u)
		var hase := {}
		for k in HASE:
			hase[k] = clampi(int(u.scores.get(HASE_STAT[k], 0)), 0, int(lrules().get("hase_cap", 6)))
		var grit := ceili(float(u.level) / 2.0)
		var trig: Dictionary = u.base.get("lancer", {}).get("triggers", {})
		if trig.is_empty():
			for t in lrules().get("default_triggers", []):
				trig[str(t)] = 1
		info = {"pilot": true, "frame": f.get("name", "?"), "hase": hase, "grit": grit,
			"hp": int(f.get("hp", 8)) + int(lrules().get("hull_hp", 2)) * int(hase["hull"]) + int(m.get("hp", 0)),
			"evasion": int(f.get("evasion", 8)) + int(hase["agility"]) + int(m.get("ac", 0)),
			"edef": int(f.get("edef", 8)) + int(hase["systems"]),
			"armor": int(f.get("armor", 0)) + int(m.get("armor", 0)),
			"heat_cap": int(f.get("heat", 6)) + int(hase["engineering"]),
			"speed": (float(f.get("speed", 4)) + floorf(float(hase["agility"]) / 2.0)) * sq + float(m.get("speed", 0.0)),
			"attack": grit + int(m.get("hit", 0)),
			"tech": int(f.get("tech", 0)) + grit + _tech_bonus(u),
			"save": int(f.get("save", 10)),
			"repair": int(f.get("repair", 4)) + int(hase["hull"]) / 2,
			"structure_max": int(lrules().get("pilot_structure", 4)), "stress_max": int(lrules().get("pilot_stress", 4)),
			"triggers": trig}
	elif is_npc(u):
		var c: Dictionary = npc_classes()[str(u.base["lancer"]["npc"])]
		var hs: Dictionary = c.get("hase", {})
		var hase2 := {}
		for k in HASE:
			hase2[k] = int(hs.get(k, 0))
		info = {"pilot": false, "frame": c.get("name", "?"), "hase": hase2, "grit": 0,
			"hp": int(c.get("hp", 5)) + int(m.get("hp", 0)),
			"evasion": int(c.get("evasion", 8)) + int(m.get("ac", 0)),
			"edef": int(c.get("edef", 8)), "armor": int(c.get("armor", 0)) + int(m.get("armor", 0)),
			"heat_cap": int(c.get("heat", 0)),
			"speed": float(c.get("speed", 4)) * sq + float(m.get("speed", 0.0)),
			"attack": int(c.get("attack", 0)) + int(m.get("hit", 0)),
			"tech": int(c.get("tech", 0)) + _tech_bonus(u), "save": int(c.get("save", 10)), "repair": 0,
			"structure_max": int(c.get("structure", 1)), "stress_max": int(c.get("stress", 1)), "triggers": {}}
	else:
		if u.has_meta("ln"):
			u.remove_meta("ln")
		return
	u.set_meta("ln", info)
	u.max_hp = int(info["hp"])
	u.ac = int(info["evasion"])
	u.speed = maxf(float(info["speed"]), 1.5)
	u.hit_bonus = int(info["attack"])
	u.attacks = 1
	st(u)


## A long rest is a full repair.
func on_long_rest(u) -> void:
	if li(u).is_empty():
		return
	u.rs = {}
	st(u)


# --- Stats, skills, checks ----------------------------------------------------------------

func stats() -> PackedStringArray:
	return PackedStringArray(HASE)


## Pilot triggers (flat +2 per rank) are the "skills"; value = the HASE value they are usually paired with.
func skills() -> Dictionary:
	var out := {}
	for t in lrules().get("triggers", []):
		out[str(t)] = ""
	return out


func is_check_id(what: String) -> bool:
	return skills().has(what) or what in HASE or what.trim_prefix("save_") in HASE or what.trim_prefix("save_") in STAT_HASE


func hase_value(u, key: String) -> int:
	var k := key.trim_prefix("save_")
	k = str(STAT_HASE.get(k, k))
	return int(li(u).get("hase", {}).get(k, 0))


func check_bonus(u, what: String) -> int:
	var info := li(u)
	if info.is_empty():
		return 0
	var k := what.trim_prefix("save_")
	if k in HASE or k in STAT_HASE:
		return hase_value(u, k)
	return 2 * int(info.get("triggers", {}).get(what, 0)) + (CustomEffects.bonus(owner_rs, u, what) if owner_rs else 0)


## How many difficulty dice a dialogue DC means (negative = accuracy). DC 10 is a plain roll.
func difficulty_for(dc: int) -> int:
	var table: Dictionary = lrules().get("difficulty_by_dc", {})
	var best := 0
	var best_dc := -999
	for k in table:
		if str(k).begins_with("_"):
			continue
		if dc >= int(k) and int(k) > best_dc:
			best_dc = int(k)
			best = int(table[k])
	return best if best_dc != -999 else -1   # below the table: an easy task, +1 accuracy


## Highest of n d6 (n > 0), as {"die", "rolls"}.
static func _best_d6(n: int) -> Dictionary:
	var rolls: Array = []
	var best := 0
	for i in n:
		var r := randi_range(1, 6)
		rolls.append(r)
		best = maxi(best, r)
	return {"die": best, "rolls": rolls}


## Net accuracy (+) or difficulty (-) as a signed bonus: {"acc": int signed, "rolls": []}.
static func accuracy_roll(net: int) -> Dictionary:
	if net == 0:
		return {"acc": 0, "rolls": []}
	var r := _best_d6(absi(net))
	return {"acc": int(r["die"]) * (1 if net > 0 else -1), "rolls": r["rolls"]}


func check(u, what: String, dc: int, advantage := false, disadvantage := false) -> Dictionary:
	var net := (1 if advantage else 0) - (1 if disadvantage else 0) - difficulty_for(dc)
	if u != null and u.all_status_ids().has("ln_impaired"):
		net -= 1
	var d := Dice.d20()
	var a := accuracy_roll(net)
	var bonus := check_bonus(u, what)
	var total: int = d + bonus + int(a["acc"])
	return {"total": total, "roll": d, "rolls": [d] + a["rolls"], "bonus": bonus, "acc": int(a["acc"]), "net": net,
		"dc": dc, "success": total >= TARGET}


func roll_die(advantage := false, disadvantage := false) -> Dictionary:
	var d := Dice.d20()
	return {"roll": d, "rolls": [d]}


## The other side of a contested check: it rolls a difficulty of its own.
func opposed_roll(_stat_block: Dictionary, _stat: String) -> int:
	return 10 + 3 * clampi(Dice.d20() / 7, 0, 2)


func saving_throw(u, stat: String, dc: int, advantage := false) -> Dictionary:
	return check(u, "save_" + stat, dc, advantage)


func stat_save(u, stat: String, dc: int) -> bool:
	return bool(check(u, stat, dc)["success"])


func save_fail_chance(u, stat: String, dc: int) -> float:
	var net := -difficulty_for(dc)
	return 1.0 - hit_chance(check_bonus(u, "save_" + stat), TARGET, net > 0, net < 0)


func die_faces() -> int:
	return 20


func dc_text(dc: int) -> String:
	var d := difficulty_for(dc)
	if d > 0:
		return "vs %d, difficulty %d" % [TARGET, d]
	if d < 0:
		return "vs %d, accuracy" % TARGET
	return "vs %d" % TARGET


func dc_hint() -> String:
	return "Every check targets 10. DC 10 = plain d20; 13 = 1 difficulty die, 16 = 2, 19 = 3 (each subtracts the highest of N d6); below 10 = accuracy."


func roll_text(r: Dictionary) -> String:
	var acc := int(r.get("acc", 0))
	return "[ %d ] %+d%s = %d" % [int(r["roll"]), int(r["bonus"]), (" %+d (d6)" % acc) if acc != 0 else "", int(r["total"])]


func roll_text_short(r: Dictionary) -> String:
	var acc := int(r.get("acc", 0))
	return "[%d]%+d%s = %d" % [int(r["roll"]), int(r["bonus"]), ("%+d" % acc) if acc != 0 else "", int(r["total"])]


func result_text(r: Dictionary) -> String:
	return "SUCCESS" if r["success"] else "FAILURE"


# --- Combat -------------------------------------------------------------------------------

func initiative(_u) -> int:
	return Dice.d20()   # only used inside a side; order_turns alternates the sides


## Sides alternate (the side holding the best roll starts); inside a side, highest roll first.
func order_turns(order: Array, rolls: Dictionary) -> Array:
	var a: Array = order.filter(func(u): return u.party_side())
	var b: Array = order.filter(func(u): return not u.party_side())
	a.sort_custom(func(x, y): return rolls[x] > rolls[y])
	b.sort_custom(func(x, y): return rolls[x] > rolls[y])
	if not a.is_empty() and not b.is_empty() and rolls[b[0]] > rolls[a[0]]:
		var t := a
		a = b
		b = t
	var out: Array = []
	var i := 0
	while i < a.size() or i < b.size():
		if i < a.size():
			out.append(a[i])
		if i < b.size():
			out.append(b[i])
		i += 1
	return out


func attack_bonus(user, ability: Dictionary) -> int:
	var info := li(user)
	if info.is_empty():
		return int(user.hit_bonus)
	if ability.get("tech", false):
		return int(info["tech"])
	return int(user.hit_bonus)


func defense(u) -> int:
	return int(u.ac)


func edefense(u) -> int:
	var info := li(u)
	return int(info["edef"]) if not info.is_empty() else int(u.ac)


func hit_chance(bonus: int, target_defense: int, adv: bool, dis: bool) -> float:
	var net := (1 if adv else 0) - (1 if dis else 0)
	var p := 0.0
	if net == 0:
		return clampf((21.0 - (target_defense - bonus)) / 20.0, 0.0, 1.0)
	for k in range(1, 7):
		p += clampf((21.0 - (target_defense - bonus - net * k)) / 20.0, 0.0, 1.0) / 6.0
	return p


## d20 + bonus + accuracy dice against Evasion (E-Defense for tech). Locked On gives +1 accuracy and is used up.
func attack_roll(user, ability: Dictionary, target, adv: bool, dis: bool, bonus: int, target_defense: int) -> Dictionary:
	var net := int(ability.get("accuracy", 0)) + (1 if adv else 0) - (1 if dis else 0)
	var note := ""
	var tdef := target_defense
	if ability.get("tech", false) and target is Unit:
		tdef = edefense(target)
	if target is Unit and target.all_status_ids().has("ln_locked_on") and not ability.get("auto_hit", false):
		net += 1
		target.remove_status("ln_locked_on")
		note = "locked on"
	var d := Dice.d20()
	var a := accuracy_roll(net)
	var total: int = d + bonus + int(a["acc"])
	var crit := total >= 20
	if int(a["acc"]) != 0 or note != "":
		note = ("%s d6 %+d %s" % ["acc" if net > 0 else "diff", int(a["acc"]), note]).strip_edges() if net != 0 else note
	return {"roll": d, "total": total, "crit": crit, "hit": crit or total >= tdef, "note": note}


## Crits roll the damage twice and keep the better; Exposed doubles, armor then takes its share; heat goes on the meter.
func final_damage(user, ability: Dictionary, target, dmg: int, dmg_expr: String, roll: Dictionary) -> int:
	var info := li(target)
	if info.is_empty():
		return dmg
	var element := str(ability.get("element", ""))
	if roll.get("crit", false) and dmg > 0 and dmg_expr != "" and dmg_expr != "0":
		var alt := Dice.roll(dmg_expr) + (int(user.dmg_bonus) if ability.get("weapon", false) else 0)
		dmg = maxi(dmg, alt)
	if element == "heat":
		add_heat(target, dmg)
		return 0
	if dmg > 0 and (element == "" or element in DAMAGE_KINDS):
		if target.all_status_ids().has("ln_exposed"):
			dmg *= 2
		if not ability.get("ap", false):
			dmg = maxi(dmg - int(info["armor"]), 0)
	return dmg


func effect_dc(u) -> int:
	var info := li(u)
	return int(info.get("save", 10)) if not info.is_empty() else 10


## Abilities that need more than their cost: systems knocked offline, Overcharge timing, the heat interlock.
func can_use_ability(u, ability_id: String, ab: Dictionary) -> bool:
	var info := li(u)
	if info.is_empty():
		return true
	var s := st(u)
	if ability_id in s["offline"]:
		return false
	if ability_id == "ln_overcharge":
		return not u.turn_flags.get("ln_oc", false) and not u.has_action
	if ability_id == "ln_stabilize":
		return int(s["heat"]) > 0 or u.all_status_ids().has("ln_impaired") or u.all_status_ids().has("ln_exposed") or (not s["stab"] and u.hp < u.max_hp)
	var heat := str(ab.get("heat", ""))
	if heat != "" and int(info["heat_cap"]) > 0:
		if int(s["heat"]) + ceili(Dice.average(heat)) > int(info["heat_cap"]):
			return false
	return true


# --- Heat, structure, stress ----------------------------------------------------------------

func add_heat(u, n: int) -> void:
	var info := li(u)
	if n <= 0 or info.is_empty() or int(info["heat_cap"]) <= 0 or not u.alive:
		return
	var s := st(u)
	var cap := int(info["heat_cap"])
	s["heat"] = int(s["heat"]) + n
	_post("  %s heat +%d (%d/%d)" % [u.display_name, n, int(s["heat"]), cap])
	while int(s["heat"]) > cap and u.alive:
		s["heat"] = int(s["heat"]) - cap   # the excess carries over
		overheat(u)
	u.update_label()


## Rolls the structure or stress table: one d6 per point lost, keep the lowest; two or more 1s are a crush.
func table_roll(lost: int, table: String) -> String:
	var rolls: Array = []
	var lowest := 6
	var ones := 0
	for i in clampi(lost, 1, 3):
		var r := randi_range(1, 6)
		rolls.append(r)
		lowest = mini(lowest, r)
		if r == 1:
			ones += 1
	if ones >= 2:
		return "crush"
	return str(lrules().get(table, {}).get(str(lowest), ""))


func overheat(u) -> void:
	var s := st(u)
	s["lost_stress"] = int(s["lost_stress"]) + 1
	var maxs := int(li(u).get("stress_max", 1))
	if int(s["lost_stress"]) >= maxs:
		_post("  %s suffers a meltdown!" % u.display_name)
		destroy(u)
		return
	var res := table_roll(int(s["lost_stress"]), "stress_table")
	if res == "crush":
		_post("  %s overheats: meltdown!" % u.display_name)
		destroy(u)
		return
	_apply_effect(u, str(lrules().get("stress_effects", {}).get(res, {}).get("text", "overheat")), lrules().get("stress_effects", {}).get(res, {}))
	_post("  %s overheats (stress %d/%d)" % [u.display_name, maxs - int(s["lost_stress"]), maxs])


func _apply_effect(u, text: String, eff: Dictionary) -> void:
	if eff.has("status"):
		u.add_status(str(eff["status"]), int(eff.get("rounds", 1)))
	if int(eff.get("offline", 0)) > 0:
		var s := st(u)
		var cands: Array = u.abilities.filter(func(a): return GameState.abilities_db.get(a, {}).has("mount") or str(a).begins_with("ln_s_"))
		cands = cands.filter(func(a): return a not in s["offline"])
		if not cands.is_empty():
			var pick: String = cands[randi() % cands.size()]
			s["offline"].append(pick)
			text += " (%s)" % GameState.abilities_db.get(pick, {}).get("name", pick)
	_post("  %s: %s" % [u.display_name, text])


func destroy(u) -> void:
	st(u)["destroyed"] = true
	u.take_damage(99999, "")


## A unit hits 0 HP: it loses a structure point and refills, unless that was its last.
func on_zero_hp(u, overflow: int) -> bool:
	var info := li(u)
	if info.is_empty():
		return false
	var s := st(u)
	if s["destroyed"]:
		return false
	s["lost_structure"] = int(s["lost_structure"]) + 1
	var maxs := int(info["structure_max"])
	if int(s["lost_structure"]) >= maxs:
		_post("  %s is destroyed!" % u.display_name)
		return false
	u.hp = clampi(u.max_hp - overflow, 1, u.max_hp)
	if info["pilot"]:
		var res := table_roll(int(s["lost_structure"]), "structure_table")
		if res == "crush":
			_post("  %s takes a crushing hit!" % u.display_name)
			s["destroyed"] = true
			u.hp = 0
			return false
		var eff: Dictionary = lrules().get("structure_effects", {}).get(res, {})
		_apply_effect(u, str(eff.get("text", "structure damage")), eff)
	_post("  %s takes structure damage (%d/%d left)" % [u.display_name, maxs - int(s["lost_structure"]), maxs])
	return true


# --- Event hooks ---------------------------------------------------------------------------

func _on_ability_used(ctx: Dictionary) -> void:
	var u = ctx["user"]
	if li(u).is_empty():
		return
	var ab: Dictionary = ctx["ability"]
	var id := str(ctx["ability_id"])
	if id == "ln_overcharge":
		var s := st(u)
		var table: Array = lrules().get("overcharge_heat", ["1"])
		var expr := str(table[mini(int(s["oc"]), table.size() - 1)])
		s["oc"] = int(s["oc"]) + 1
		u.turn_flags["ln_oc"] = true
		add_heat(u, Dice.roll(expr))
		return
	if str(ab.get("heat", "")) != "":
		add_heat(u, Dice.roll(str(ab["heat"])))


## Reliable weapons deal their listed damage even on a miss.
func _on_attack_resolved(ctx: Dictionary) -> void:
	var ab: Dictionary = ctx["ability"]
	var target = ctx["target"]
	if ctx["hit"] or not target is Unit or not target.alive or int(ab.get("reliable", 0)) <= 0:
		return
	var n := int(ab["reliable"])
	var info := li(target)
	if not info.is_empty():
		n = maxi(n - int(info["armor"]), 0)
	if n > 0:
		var taken: int = target.take_damage(n, str(ab.get("element", "")))
		_post("  reliable: %s takes %d" % [target.display_name, taken])


func _on_special(ctx: Dictionary) -> void:
	match str(ctx["ability_id"]):
		"ln_barrage":
			ctx["handled"] = true
			_barrage(ctx)
		"ln_stabilize":
			ctx["handled"] = true
			_stabilize(ctx["user"])


func _barrage(ctx: Dictionary) -> void:
	var user = ctx["user"]
	var target = ctx["target"]
	var combat: Combat = ctx["combat"]
	if not target is Unit:
		_post("%s: Barrage needs a target" % user.display_name)
		return
	var s := st(user)
	var fired := 0
	for aid in user.abilities.duplicate():
		var wab: Dictionary = user.ability(aid)
		if not wab.has("mount") or str(wab.get("type", "")) != "attack" or aid in s["offline"] or not target.alive:
			continue
		if not combat.in_range_and_los(user.global_position, wab, combat.aim(target)):
			continue
		fired += 1
		if str(wab.get("heat", "")) != "":
			add_heat(user, Dice.roll(str(wab["heat"])))
		combat._resolve_hit(user, wab, str(wab.get("name", aid)), target)
	_post("%s opens up: Barrage (%d weapons)" % [user.display_name, fired])


func _stabilize(u) -> void:
	var s := st(u)
	var info := li(u)
	s["heat"] = 0
	for sid in ["ln_impaired", "ln_exposed"]:
		if u.all_status_ids().has(sid):
			u.remove_status(sid)
	var healed := 0
	if not s["stab"] and u.hp < u.max_hp:
		s["stab"] = true
		healed = mini(int(info.get("repair", 0)), u.max_hp - u.hp)
		u.heal(healed)
	_post("%s stabilizes: heat vented%s" % [u.display_name, (", repaired %d HP" % healed) if healed > 0 else ""])


## AI: Barrage is worth it when two or more weapons reach and the heat fits.
func _on_ai_special(ctx: Dictionary) -> void:
	if str(ctx["ability_id"]) != "ln_barrage":
		return
	var u = ctx["unit"]
	var t = ctx["target"]
	var combat: Combat = ctx["combat"]
	var from: Vector3 = ctx["from"]
	var s := st(u)
	var info := li(u)
	var total := 0.0
	var n := 0
	var heat := 0.0
	for aid in u.abilities:
		var wab: Dictionary = u.ability(aid)
		if not wab.has("mount") or str(wab.get("type", "")) != "attack" or aid in s["offline"]:
			continue
		if not combat.in_range_and_los(from, wab, combat.aim(t)):
			continue
		n += 1
		total += combat.hit_chance(u, wab, t, from) * maxf(combat.avg_damage(u, wab) - float(li(t).get("armor", 0)), 0.0)
		heat += Dice.average(str(wab.get("heat", "0")))
	if n < 2 or (int(info.get("heat_cap", 0)) > 0 and float(s["heat"]) + heat > float(info["heat_cap"])):
		return
	ctx["score"] = total + 1.0 - float(t.hp) / t.max_hp


## AI pilots vent heat (and stabilize when hurt) before acting.
func _on_ai_turn(ctx: Dictionary) -> void:
	var u = ctx["unit"]
	var info := li(u)
	if info.is_empty() or not info["pilot"] or not u.alive:
		return
	var s := st(u)
	var cap := int(info["heat_cap"])
	var hot: bool = cap > 0 and int(s["heat"]) >= cap - 1
	var hurt: bool = u.hp <= u.max_hp * 0.4 and not s["stab"]
	var bad: bool = u.all_status_ids().has("ln_exposed") and int(s["lost_structure"]) > 0
	if (hot or hurt or bad) and u.can_use("ln_stabilize"):
		await ctx["combat"].perform_ability(u, "ln_stabilize", u)


func _on_combat_end(ctx: Dictionary) -> void:
	var combat: Combat = ctx["combat"]
	for u in combat.order:
		var info := li(u)
		if info.is_empty():
			continue
		var s := st(u)
		s["heat"] = 0
		s["oc"] = 0
		s["stab"] = false
		if not u.alive and info["pilot"]:   # a destroyed pilot is pulled out on its last structure
			s["destroyed"] = false
			s["lost_structure"] = maxi(int(info["structure_max"]) - 1, 0)
		for sd in u.statuses.duplicate():
			if str(sd["id"]).begins_with("ln_"):
				u.remove_status(str(sd["id"]))


# --- Advancement ---------------------------------------------------------------------------

func level_cap() -> int:
	return int(lrules().get("ll_cap", 6))


func xp_for_level(level: int) -> int:
	return int(lrules().get("ll_xp", {}).get(str(level), 0))


func proficiency(_level: int) -> int:
	return 0


func asi_amount() -> int:
	return 1


func can_level_up(u) -> bool:
	return is_pilot(u) and super.can_level_up(u)


# --- Presentation ----------------------------------------------------------------------------

func health_label() -> String:
	return "HP"


func defense_label() -> String:
	return "Evasion"


func hud_line(u) -> String:
	var info := li(u)
	if info.is_empty():
		return ""
	var s := st(u)
	var heat := ("Heat %d/%d   " % [int(s["heat"]), int(info["heat_cap"])]) if int(info["heat_cap"]) > 0 else ""
	return "%sStructure %d/%d   Stress %d/%d   Armor %d   Evasion %d   E-Def %d" % [heat,
		int(info["structure_max"]) - int(s["lost_structure"]), int(info["structure_max"]),
		int(info["stress_max"]) - int(s["lost_stress"]), int(info["stress_max"]), int(info["armor"]), u.ac, int(info["edef"])]


func unit_label(u) -> String:
	if not u.alive:
		return "%s DOWN" % u.display_name
	var info := li(u)
	if info.is_empty() or int(info["heat_cap"]) <= 0:
		return "%s %d/%d" % [u.display_name, u.hp, u.max_hp]
	return "%s %d/%d  H%d/%d" % [u.display_name, u.hp, u.max_hp, int(st(u)["heat"]), int(info["heat_cap"])]


func sheet_lines(u) -> Array:
	var info := li(u)
	if info.is_empty():
		return super.sheet_lines(u)
	var s := st(u)
	var out: Array = ["%s   HP %d / %d   Evasion %d   E-Def %d   Armor %d   Move %.1f m" % [info["frame"], u.hp, u.max_hp, u.ac,
		int(info["edef"]), int(info["armor"]), u.speed]]
	out.append("Structure %d/%d   Stress %d/%d   Heat %d/%d   Repair %d" % [int(info["structure_max"]) - int(s["lost_structure"]),
		int(info["structure_max"]), int(info["stress_max"]) - int(s["lost_stress"]), int(info["stress_max"]),
		int(s["heat"]), int(info["heat_cap"]), int(info["repair"])])
	if info["pilot"]:
		var h: Dictionary = info["hase"]
		out.append("HASE  H%d A%d S%d E%d   Grit %d   Tech %+d   LL %d" % [int(h["hull"]), int(h["agility"]), int(h["systems"]), int(h["engineering"]),
			int(info["grit"]), int(info["tech"]), u.level])
		var trig: Array = []
		for t in info["triggers"]:
			trig.append("%s %+d" % [check_label(str(t)), 2 * int(info["triggers"][t])])
		out.append("Triggers: " + ", ".join(trig))
	return out


func ui_path(kind: String) -> String:
	match kind:
		"creator": return "res://scenes/character_creator.tscn"
		"level_up": return "res://scripts/ui/lancer_level_up.gd"
	return ""   # no spellbook


# --- Character creator (shared creator, array mode) -----------------------------------------

func creator_scores() -> Dictionary:
	var total := 2 + int(lrules().get("start_ll", 2))
	var arr: Array = [2, 1, 1, 0, 0, 0]
	if total != 4:
		arr = [total - 2, 1, 1, 0, 0, 0]
	return {"mode": "array", "array": arr,
		"note": "STR = Hull, DEX = Agility, INT = Systems, CON = Engineering (HP, Evasion, E-Defense, heat capacity). WIS and CHA are unused: put the zeros there. Each license level adds 1 to one value."}


func creator_tabs() -> PackedStringArray:
	return PackedStringArray(["Identity", "Picks", "Abilities", "Look"])


func creator_picks_title() -> String:
	return "Loadout"


func creator_picks(cls: String) -> Array:
	var cd: Dictionary = class_table().get(cls, {})
	var f: Dictionary = frames().get(str(cd.get("frame", "")), {})
	var out: Array = []
	var weapons: Array = f.get("weapons", [])
	var sys: Array = f.get("systems", [])
	var w_opts: Array = weapons.map(func(a): return _opt(str(a)))
	var s_opts: Array = sys.map(func(a): return _opt(str(a)))
	for i in int(f.get("mounts", 2)):
		out.append({"id": "weapon%d" % (i + 1), "label": "Weapon %d" % (i + 1), "options": _rotate(w_opts, i)})
	for i in int(lrules().get("system_picks", 2)):
		out.append({"id": "system%d" % (i + 1), "label": "System %d" % (i + 1), "options": _rotate(s_opts, i)})
	var t_opts: Array = []
	for t in lrules().get("triggers", []):
		t_opts.append({"id": str(t), "name": check_label(str(t)), "desc": "Pilot trigger: +2 to checks that fit it (stacks if taken twice)."})
	for i in int(lrules().get("trigger_picks", 4)):
		out.append({"id": "trigger%d" % (i + 1), "label": "Trigger %d" % (i + 1), "options": _rotate(t_opts, i * 5)})
	var tal_opts: Array = []
	for tid in lrules().get("talents", {}):
		tal_opts.append({"id": str(tid), "name": str(lrules()["talents"][tid]), "desc": str(_status_def(str(tid)).get("desc", ""))})
	for i in int(lrules().get("talent_picks", 3)):
		out.append({"id": "talent%d" % (i + 1), "label": "Talent %d" % (i + 1), "options": _rotate(tal_opts, i)})
	return out


func _opt(aid: String) -> Dictionary:
	var ab := _ability_def(aid)
	return {"id": aid, "name": str(ab.get("name", aid)), "desc": str(ab.get("desc", ""))}


static func _rotate(a: Array, n: int) -> Array:
	if a.is_empty():
		return a
	var k := n % a.size()
	return a.slice(k) + a.slice(0, k)


## Turns the creator's picks into a units.json-style pilot.
func creator_finish(def: Dictionary, picks: Dictionary) -> void:
	var cid := str(def.get("class", default_class()))
	if not class_table().has(cid):
		cid = default_class()
	def["class"] = cid
	var f: Dictionary = frames().get(str(class_table()[cid]["frame"]), {})
	var sc: Dictionary = def.get("stats", {})
	var vals := {"str": int(sc.get("str", 0)), "dex": int(sc.get("dex", 0)), "int": int(sc.get("int", 0)), "con": int(sc.get("con", 0))}
	var stray := int(sc.get("wis", 0)) + int(sc.get("cha", 0))   # points left on the unused slots go to the lowest skill
	while stray > 0:
		var low := "str"
		for k in vals:
			if int(vals[k]) < int(vals[low]):
				low = k
		vals[low] = int(vals[low]) + 1
		stray -= 1
	def["stats"] = {"str": vals["str"], "dex": vals["dex"], "con": vals["con"], "int": vals["int"], "wis": 0, "cha": 0}
	def["level"] = int(lrules().get("start_ll", 2))
	var trig := {}
	for i in int(lrules().get("trigger_picks", 4)):
		var t := str(picks.get("trigger%d" % (i + 1), ""))
		if t in lrules().get("triggers", []):
			trig[t] = int(trig.get(t, 0)) + 1
	if trig.is_empty():
		for t in lrules().get("default_triggers", []):
			trig[str(t)] = 1
	var tal: Array = []
	for i in int(lrules().get("talent_picks", 3)):
		var tid := str(picks.get("talent%d" % (i + 1), ""))
		if lrules().get("talents", {}).has(tid) and tid not in tal:
			tal.append(tid)
	for tid in lrules().get("talents", {}):   # duplicates: fill up
		if tal.size() >= int(lrules().get("talent_picks", 3)):
			break
		if str(tid) not in tal:
			tal.append(str(tid))
	var weps := _unique_picks(picks, "weapon", int(f.get("mounts", 2)), f.get("weapons", []))
	var syss := _unique_picks(picks, "system", int(lrules().get("system_picks", 2)), f.get("systems", []))
	var abil: Array = weps + syss
	if str(f.get("core", "")) != "":
		abil.append(str(f["core"]))
	def["abilities"] = abil
	def["passives"] = tal
	def["lancer"] = {"triggers": trig}
	def["model"] = str(f.get("model", "kenney_space_astronauta"))
	def["scale"] = float(lrules().get("model_scale", 1.4))
	def["speed"] = float(f.get("speed", 4)) * float(lrules().get("square", 1.5))
	for k in ["skills", "resists", "background", "deity", "feats", "choices", "equipment", "ac"]:
		def.erase(k)


func _unique_picks(picks: Dictionary, prefix: String, count: int, pool: Array) -> Array:
	var out: Array = []
	for i in count:
		var a := str(picks.get("%s%d" % [prefix, i + 1], ""))
		if a in pool and a not in out:
			out.append(a)
	for a in pool:
		if out.size() >= count:
			break
		if str(a) not in out:
			out.append(str(a))
	return out


func starting_hp(c: Dictionary, scores: Dictionary) -> int:
	return int(c.get("hp", 8)) + int(lrules().get("hull_hp", 2)) * int(scores.get("str", 0))


func class_summary(c: Dictionary) -> String:
	var f: Dictionary = frames().get(str(c.get("frame", "")), {})
	if f.is_empty():
		return str(c.get("desc", ""))
	return "%s\nHP %d  Evasion %d  E-Def %d  Heat %d  Speed %d  Tech %+d\nCore power: %s" % [c.get("desc", ""), int(f["hp"]), int(f["evasion"]),
		int(f["edef"]), int(f["heat"]), int(f["speed"]), int(f.get("tech", 0)), str(_ability_def(str(f.get("core", ""))).get("name", ""))]


# --- Dialogue events -----------------------------------------------------------------------

## {"type": "ruleset", "do": "repair"}: a field repair for the whole party (HP, structure, stress, heat, offline systems).
func dialogue_event(ev: Dictionary, party: Array) -> Array:
	var out: Array = []
	if str(ev.get("do", "")) == "repair":
		for u in party:
			if li(u).is_empty():
				continue
			if not u.alive:
				u.revive(1)
			on_long_rest(u)
			u.heal(u.max_hp)
		out.append("Field repair: structure, stress and systems restored")
	return out


# --- Validation ----------------------------------------------------------------------------

func validate(p: Array) -> void:
	var r := lrules()
	if r.is_empty():
		p.append("data/systems/%s/system.json: the lancer section is missing" % id)
		return
	var abil := GameData.content("abilities")
	var stat := GameData.content("statuses")
	var units := GameData.content("units")
	var props := GameData.table("props")
	for a in r.get("generic_actions", []):
		if not abil.has(str(a)):
			p.append("lancer system.json lancer generic_actions: unknown ability '%s'" % a)
	for fid in frames():
		var f: Dictionary = frames()[fid]
		for a in f.get("weapons", []) + f.get("systems", []) + [f.get("core", "")]:
			if not abil.has(str(a)):
				p.append("lancer frame %s: unknown ability '%s'" % [fid, a])
		for a in f.get("weapons", []):
			if not abil.get(str(a), {}).has("mount"):
				p.append("lancer frame %s: weapon '%s' has no mount" % [fid, a])
		if not props.has(str(f.get("model", ""))):
			p.append("lancer frame %s: model '%s' is not in props.json" % [fid, f.get("model", "")])
		if not r.get("hase_presets", {}).has(fid):
			p.append("lancer system.json lancer hase_presets: missing %s" % fid)
		else:
			var tot := 0
			for k in HASE:
				tot += int(r["hase_presets"][fid].get(k, 0))
			if tot != 2 + int(r.get("start_ll", 2)):
				p.append("lancer hase_presets %s: points sum to %d, not %d" % [fid, tot, 2 + int(r.get("start_ll", 2))])
	for nid in npc_classes():
		if str(nid).begins_with("_"):
			continue
		for a in npc_classes()[nid].get("weapons", []) + npc_classes()[nid].get("systems", []):
			if not abil.has(str(a)):
				p.append("lancer npc class %s: unknown ability '%s'" % [nid, a])
	for tid in r.get("talents", {}):
		if not stat.has(str(tid)):
			p.append("lancer system.json lancer talents: '%s' is not in statuses.json" % tid)
	for key in ["structure_effects", "stress_effects"]:
		for res in r.get(key, {}):
			if str(res).begins_with("_"):
				continue
			var sid := str(r[key][res].get("status", ""))
			if sid != "" and not stat.has(sid):
				p.append("lancer system.json lancer %s %s: unknown status '%s'" % [key, res, sid])
	for tkey in ["structure_table", "stress_table"]:
		var allowed: Array = r.get(tkey.replace("table", "effects"), {}).keys()
		for roll in r.get(tkey, {}):
			if not str(roll).begins_with("_") and str(r[tkey][roll]) not in allowed:
				p.append("lancer system.json lancer %s %s: '%s' has no entry in %s" % [tkey, roll, r[tkey][roll], tkey.replace("table", "effects")])
	for uid in units:
		if not str(uid).begins_with("ln_") or not units[uid] is Dictionary:
			continue
		var u: Dictionary = units[uid]
		var npc := str(u.get("lancer", {}).get("npc", ""))
		if npc != "" and not npc_classes().has(npc):
			p.append("lancer unit %s: unknown npc class '%s'" % [uid, npc])
		if npc == "" and not class_table().has(str(u.get("class", ""))):
			p.append("lancer unit %s: neither an npc nor a pilot class" % uid)
		for a in u.get("abilities", []):
			if not abil.has(str(a)):
				p.append("lancer unit %s: unknown ability '%s'" % [uid, a])
		if u.has("model") and not props.has(str(u["model"])):
			p.append("lancer unit %s: model '%s' is not in props.json" % [uid, u["model"]])


static func _json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}
