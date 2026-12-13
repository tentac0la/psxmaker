@tool
class_name CustomFateCore
extends RefCounted
## The custom ruleset's `resolution.family: "fate_core"` (docs/system_format.md, "Fate Core: aspects, stress and
## consequences"): the Fate Core SRD engine (Evil Hat Productions, CC BY 3.0) that was scripts/rulesets/fate.
## RulesetCustom hands every rule method to this object while the active system uses that family; the genre (stunts,
## archetypes, consequence sizes, the approach array, the ladder) is system.json's `fate_core` section and the
## approaches are its `stats`.
##
##  - Roll 4dF + approach rating (+ stunt) against a difficulty on the ladder. Shifts = total - opposition: >= 0
##    succeeds (a tie is "success at a cost": the "partial" branch), style_shifts+ succeeds with style.
##  - Overcome (dialogue checks: an interactive roll screen, fate_roll_picker.gd), Attack and Defend (opposed rolls:
##    the attacker's approach vs the defender's best defend_with approach; shifts become stress).
##  - Aspects: invoking one spends a fate point for +invoke_bonus or a reroll; rolls nobody steers invoke only when
##    it turns a miss into a hit. Compels (event {"do": "compel"}) give a fate point; rest refreshes.
##  - Stunts add a bonus to an ability ("stunt": id) or, with "checks", to rolls of their approaches.
##  - Stress (hp) and consequences (absorbing their size); with neither left a unit is taken out. Rest clears stress,
##    steps consequences down, each recovered one is a growth point. Milestones spend growth (fate_advance_dialog.gd).
## Unit data: units.json "fate" block. Heroes: {"archetype", "approaches", "aspects", "stunts", "refresh"};
## threats: {"rating", "consequences", "fp"}. State in Unit.rs: fp, cons, growth, spent, up {approach: +n}, stunts.

static var _dist8: Array = []   # P(difference of two 4dF rolls == k - 8), lazily built

var r   # the RulesetCustom that owns this


func _init(owner) -> void:
	r = owner


## The fate_core rules of the running custom ruleset (the creator and dialogs), else a fresh one on system "msr".
static func find() -> CustomFateCore:
	var cr := Rules.ruleset as RulesetCustom
	if cr == null or cr.family() != "fate_core":
		cr = RulesetCustom.new()
		cr.use_system("msr")
	return cr._fc


func cfg() -> Dictionary:
	var v = r.sys().get("fate_core", {})
	return v if v is Dictionary else {}


func display_name() -> String:
	return str(r.sys().get("meta", {}).get("name", "Fate"))


func help_text() -> String:
	return r.help_text()


func approaches() -> Array:
	return Array(r.stats())


## Archetypes keyed by id (the shape the creator reads).
func archetypes() -> Dictionary:
	var out := {}
	for a in cfg().get("archetypes", []):
		if a is Dictionary:
			out[str(a.get("id", ""))] = a
	return out


## The pack-shaped view the creator reads (approaches, approach_array, archetypes, refresh).
func pack() -> Dictionary:
	return {"approaches": approaches(), "approach_array": cfg().get("approach_array", [3, 2, 2, 1, 1, 0]),
		"archetypes": archetypes(), "refresh": int(cfg().get("refresh", 3))}


func stunt_table() -> Dictionary:
	var out := {}
	for s in cfg().get("stunts", []):
		if s is Dictionary:
			out[str(s.get("id", ""))] = s
	return out


func consequence_sizes() -> Dictionary:
	var out := {}
	for c in cfg().get("consequences", []):
		if c is Dictionary:
			out[str(c.get("id", ""))] = int(c.get("absorb", 2))
	return out if not out.is_empty() else {"mild": 2, "moderate": 4, "severe": 6}


func growth_xp() -> int:
	return maxi(1, int(cfg().get("growth_xp", 100)))


func ladder_name(n: int) -> String:
	var lo := 999
	var hi := -999
	for x in cfg().get("ladder", []):
		lo = mini(lo, int(x.get("value", 0)))
		hi = maxi(hi, int(x.get("value", 0)))
	var k := clampi(n, lo, hi) if lo <= hi else n
	for x in cfg().get("ladder", []):
		if int(x.get("value", 0)) == k:
			return str(x.get("label", k))
	return str(k)


func approach_for(what: String) -> String:
	if what in approaches():
		return what
	var sm := {}
	for x in cfg().get("stat_map", []):
		sm[str(x.get("from", ""))] = str(x.get("to", ""))
	return str(sm.get(what.trim_prefix("save_"), approaches()[0] if not approaches().is_empty() else "careful"))


func refresh_of(u) -> int:
	var f := fate_block(u)
	return int(f.get("refresh", f.get("fp", cfg().get("default_refresh", 3)) if not is_hero(u) else cfg().get("default_refresh", 3)))


func class_table() -> Dictionary:
	var out := {}
	for aid in archetypes():
		var a: Dictionary = archetypes()[aid]
		out[str(a.get("unit", ""))] = {"name": a.get("name", aid), "desc": a.get("desc", ""), "archetype": aid}
	return out


func default_class() -> String:
	var ids: Array = class_table().keys()
	return str(ids[0]) if not ids.is_empty() else ""


## Dialogue/interactable check with the interactive roll screen (invoke aspects, reroll, confirm).
## Coroutine: the dialogue box awaits it. Threats and runs with no scene tree roll straight away.
func check_def(u, c: Dictionary, dc: int, advantage := false) -> Dictionary:
	var ml = Engine.get_main_loop()
	var host: Node = ml.root if ml is SceneTree else null
	var what := str(c.get("skill", "careful"))
	if host == null or not is_hero(u):
		return check(u, what, dc, advantage)
	var picker: Node = load("res://scripts/rulesets/custom/fate_roll_picker.gd").new()
	host.add_child(picker)
	var res: Dictionary = await picker.pick(u, what, dc, advantage)
	picker.queue_free()
	return res


func recalc(u, mods: Dictionary) -> void:
	u.max_hp = int(u.base.get("hp", 6)) + int(mods.get("hp", 0))


## Spend one growth: "approach" (+1, up to approach_cap) or "stunt" (learn one).
func advance(u, kind: String, what: String) -> bool:
	if growth(u) < 1 or not is_hero(u):
		return false
	match kind:
		"approach":
			if what not in fate_block(u).get("approaches", {}) or rating(u, what) >= int(cfg().get("approach_cap", 4)):
				return false
			var up: Dictionary = u.rs.get("up", {}).duplicate()
			up[what] = int(up.get(what, 0)) + 1
			u.rs["up"] = up
		"stunt":
			if what in stunts_of(u) or not stunt_table().has(what):
				return false
			var st: Array = u.rs.get("stunts", []).duplicate()
			st.append(what)
			u.rs["stunts"] = st
		_:
			return false
	u.rs["spent"] = int(u.rs.get("spent", 0)) + 1
	u.level = 1 + int(u.rs["spent"])
	return true


func can_level_up(u) -> bool:
	return is_hero(u) and growth(u) > 0


# --- Dice and the ladder ---------------------------------------------------------------

## Four Fate dice: each -1, 0 or +1.
static func roll_4df() -> Array:
	return [randi_range(-1, 1), randi_range(-1, 1), randi_range(-1, 1), randi_range(-1, 1)]


static func dice_text(dice: Array) -> String:
	return " ".join(dice.map(func(d): return "+" if int(d) > 0 else ("-" if int(d) < 0 else "0")))


static func _sum(dice: Array) -> int:
	var t := 0
	for d in dice:
		t += int(d)
	return t


## P(4dF - 4dF == d) is the 8dF distribution; this is P(difference > k), for hit chances.
static func p_diff_greater(k: int) -> float:
	if _dist8.is_empty():
		var one: Array = [1.0, 1.0, 1.0]   # one dF: -1, 0, +1
		var cur: Array = [1.0]
		for i in 8:
			var nxt: Array = []
			nxt.resize(cur.size() + 2)
			nxt.fill(0.0)
			for j in cur.size():
				for d in 3:
					nxt[j + d] += float(cur[j]) * float(one[d])
			cur = nxt
		var total := 0.0
		for v in cur:
			total += float(v)
		_dist8 = cur.map(func(v): return float(v) / total)
	var p := 0.0
	for i in _dist8.size():
		if i - 8 > k:
			p += float(_dist8[i])
	return p


# --- Traits ------------------------------------------------------------------------------

func is_hero(u) -> bool:
	return u.base.get("fate", {}).has("approaches")


func fate_block(u) -> Dictionary:
	return u.base.get("fate", {})




## Approach rating (a number on the ladder), with milestone raises. Threats have one rating for everything.
func rating(u, ap: String) -> int:
	var f := fate_block(u)
	if not f.has("approaches"):
		return int(f.get("rating", 0))
	var up: Dictionary = u.rs.get("up", {})
	return int(f["approaches"].get(ap, 0)) + int(up.get(ap, 0))


func stunts_of(u) -> Array:
	var out: Array = fate_block(u).get("stunts", []).duplicate()
	for s in u.rs.get("stunts", []):
		if s not in out:
			out.append(s)
	return out


## Bonus from the unit's stunts for an action. `stunt` is an ability's named stunt; a stunt marked "checks"
## also adds to any roll of its approaches (when no ability is involved).
func stunt_bonus(u, ap: String, stunt := "") -> int:
	var tab := stunt_table()
	var bonus := 0
	for sid in stunts_of(u):
		var s: Dictionary = tab.get(sid, {})
		if s.is_empty():
			continue
		if stunt != "":
			if sid == stunt:
				bonus += int(s.get("bonus", 2))
		elif s.get("checks", false) and ap in s.get("approaches", []):
			bonus += int(s.get("bonus", 2))
	return bonus


func fate_points(u) -> int:
	return int(u.rs.get("fp", refresh_of(u)))




func aspects_of(u) -> Array:
	var out: Array = fate_block(u).get("aspects", []).duplicate()
	for c in u.rs.get("cons", []):
		out.append("%s consequence" % str(c).capitalize())
	return out


func stunt_name(sid: String) -> String:
	return str(stunt_table().get(sid, {}).get("name", sid))


# --- Rolls ---------------------------------------------------------------------------------

## One roll for an approach: {"dice", "dsum", "rating", "stunt", "mod", "invokes": [aspect names], "total", "ap"}.
## adv: a free +2 (advantage), dis: -2.
func roll_for(u, ap: String, stunt := "", adv := false, dis := false) -> Dictionary:
	var dice := roll_4df()
	var mod := (2 if adv else 0) - (2 if dis else 0)
	return _make(dice, ap, rating(u, ap), stunt_bonus(u, ap, stunt), mod, [])


static func _make(dice: Array, ap: String, rate: int, stunt: int, mod: int, invokes: Array) -> Dictionary:
	var bonus := rate + stunt + mod + 2 * invokes.size()
	return {"dice": dice, "dsum": _sum(dice), "rating": rate, "stunt": stunt, "mod": mod, "invokes": invokes, "ap": ap,
		"bonus": bonus, "total": _sum(dice) + bonus}


## Invoke an aspect: spend a fate point for +2 (once per aspect per roll). Returns false when it can't.
func invoke(u, r: Dictionary, aspect: String) -> bool:
	if fate_points(u) <= 0 or aspect in r["invokes"] or aspect not in aspects_of(u):
		return false
	u.rs["fp"] = fate_points(u) - 1
	r["invokes"].append(aspect)
	r["bonus"] = int(r["bonus"]) + int(cfg().get("invoke_bonus", 2))
	r["total"] = int(r["dsum"]) + int(r["bonus"])
	return true


## Invoke an aspect to reroll all four dice.
func reroll(u, r: Dictionary, aspect: String) -> bool:
	if fate_points(u) <= 0 or aspect in r["invokes"] or aspect not in aspects_of(u):
		return false
	u.rs["fp"] = fate_points(u) - 1
	r["invokes"].append(aspect + " (reroll)")
	r["dice"] = roll_4df()
	r["dsum"] = _sum(r["dice"])
	r["bonus"] = int(r["bonus"])   # the reroll is not worth +2
	r["total"] = int(r["dsum"]) + int(r["bonus"])
	return true


## Automatic invoking for rolls nobody is steering: spend fate points only when +2 turns a miss into `need`.
func auto_invoke(u, r: Dictionary, need: int) -> void:
	if fate_points(u) <= 0:
		return
	var bonus := int(cfg().get("invoke_bonus", 2))
	for a in aspects_of(u):
		if int(r["total"]) >= need:
			return
		if int(r["total"]) + bonus >= need and fate_points(u) > 0:
			invoke(u, r, str(a))
			return


## A roll against a difficulty -> the check() result shape the dialogue box shows.
func finish(_u, r: Dictionary, dc: int) -> Dictionary:
	var shifts := int(r["total"]) - dc
	var style: bool = shifts >= int(cfg().get("style_shifts", 3))
	var out := {"total": int(r["total"]), "roll": int(r["dsum"]), "rolls": r["dice"], "bonus": int(r["bonus"]), "dc": dc,
		"success": shifts >= 0, "shifts": shifts, "style": style, "detail": describe(r)}
	if shifts == 0:
		out["branch"] = "partial"   # a tie: success at a cost
	return out


func describe(r: Dictionary) -> String:
	var parts: Array = ["%s [%s] %+d" % [str(r["ap"]).capitalize(), dice_text(r["dice"]), int(r["rating"])]]
	if int(r["stunt"]) != 0:
		parts.append("stunt %+d" % int(r["stunt"]))
	if int(r["mod"]) != 0:
		parts.append("%+d" % int(r["mod"]))
	for a in r["invokes"]:
		parts.append("invoke %s" % str(a))
	return "%s = %d (%s)" % [", ".join(parts), int(r["total"]), ladder_name(int(r["total"]))]


# --- Checks (Overcome / Create an Advantage) ---------------------------------------------------------









func check_label(what: String) -> String:
	return what.replace("_", " ").capitalize()


func check_bonus(u, what: String) -> int:
	var ap := approach_for(what)
	return rating(u, ap) + stunt_bonus(u, ap) + CustomEffects.bonus(r, u, what)


func check(u, what: String, dc: int, advantage := false, disadvantage := false) -> Dictionary:
	var ap := approach_for(what)
	var r := roll_for(u, ap, "", advantage, disadvantage)
	auto_invoke(u, r, dc)
	return finish(u, r, dc)




## The other side of a contested check (dialogue "vs"): 4dF plus their rating. A unit's "stats" block holds
## its approach ratings (heroes) or {"rating": n} (threats).
func opposed_roll(stat_block: Dictionary, stat: String) -> int:
	var ap := approach_for(stat)
	var rate := int(stat_block.get(ap, stat_block.get("rating", 1)))
	return _sum(roll_4df()) + rate


func stat_save(u, stat: String, dc: int) -> bool:
	return bool(check(u, approach_for(stat), dc)["success"])


func saving_throw(u, stat: String, dc: int, advantage := false) -> Dictionary:
	return check(u, approach_for(stat), dc, advantage)


func has_partial_results() -> bool:
	return true   # a tie


func die_faces() -> int:
	return 3


func dc_text(dc: int) -> String:
	return "%s (%+d)" % [ladder_name(dc), dc]


func dc_hint() -> String:
	return "Ladder: 0 Mediocre · 1 Average · 2 Fair · 3 Good · 4 Great · 5 Superb · 6 Fantastic"


func bonus_text(bonus: int) -> String:
	return "%+d" % bonus


func roll_text(r: Dictionary) -> String:
	if r.has("detail"):
		return str(r["detail"])
	return "[%d] %+d = %d" % [int(r["roll"]), int(r["bonus"]), int(r["total"])]


func roll_text_short(r: Dictionary) -> String:
	return "[%+d]%+d = %d" % [int(r["roll"]), int(r["bonus"]), int(r["total"])]


func result_text(r: Dictionary) -> String:
	if not r["success"]:
		return "FAILURE"
	if r.get("branch", "") == "partial":
		return "TIE (success at a cost)"
	return "SUCCESS WITH STYLE" if r.get("style", false) else "SUCCESS"


# --- Combat: Attack and Defend --------------------------------------------------------------------
## Fate has no initiative roll; the tactical layer needs an order, so it is a Quick (first of the pack's
## defend_with approaches) roll. Every attack is an opposed roll: the attacker's approach (+ stunt) against the
## defender's better defend_with approach. Shifts become stress.

func initiative(u) -> int:
	var ap: String = str(cfg().get("defend_with", ["quick"])[0])
	return _sum(roll_4df()) + rating(u, ap)


func attack_bonus(user, ability: Dictionary) -> int:
	var ap := approach_for(str(ability.get("approach", "forceful")))
	return rating(user, ap) + stunt_bonus(user, ap, str(ability.get("stunt", ""))) + int(user.hit_bonus) + int(ability.get("magic", 0))


func defense(u) -> int:
	var best := -99
	for ap in cfg().get("defend_with", ["quick", "careful"]):
		best = maxi(best, rating(u, str(ap)))
	return best + (int(u.ac) - int(u.base.get("ac", 10)))   # statuses and armour mods ride on ac


func attack_roll(user, ability: Dictionary, target, adv: bool, dis: bool, bonus: int, target_defense: int) -> Dictionary:
	var mod := (2 if adv else 0) - (2 if dis else 0)
	var dice := roll_4df()
	var ddice := roll_4df()
	var ap := approach_for(str(ability.get("approach", "forceful")))
	var a := _make(dice, ap, bonus, 0, mod, [])
	var d_total := _sum(ddice) + target_defense
	if fate_points(user) > 0 and int(a["total"]) <= d_total:
		auto_invoke(user, a, d_total + 1)   # +2 only if it turns the miss into a hit
	var shifts := int(a["total"]) - d_total
	var style: bool = shifts >= int(cfg().get("style_shifts", 3))
	var dmg := 0
	if shifts > 0:
		dmg = shifts + int(ability.get("harm", 0)) + (1 if style else 0)
	var note := "vs %d [%s]%s%s" % [d_total, dice_text(ddice), " (style)" if style else "",
		" invoke " + ", ".join(a["invokes"]) if not a["invokes"].is_empty() else ""]
	return {"roll": int(a["dsum"]), "total": int(a["total"]), "hit": shifts > 0, "crit": false, "damage": maxi(dmg, 1) if shifts > 0 else 0, "note": note}


func hit_chance(bonus: int, target_defense: int, adv: bool, dis: bool) -> float:
	var k := target_defense - bonus - (2 if adv else 0) + (2 if dis else 0)
	return clampf(p_diff_greater(k), 0.02, 0.98)


func save_fail_chance(u, stat: String, dc: int) -> float:
	var k := dc - check_bonus(u, approach_for(stat))   # fails when 4dF + bonus < dc
	return clampf(1.0 - _p_4df_at_least(k), 0.02, 0.98)


static func _p_4df_at_least(k: int) -> float:
	var counts: Array = [1, 4, 10, 16, 19, 16, 10, 4, 1]   # sums -4..+4 of four dF, out of 81
	var n := 0
	for i in counts.size():
		if i - 4 >= k:
			n += int(counts[i])
	return n / 81.0


func effect_dc(u) -> int:
	return 2 + rating(u, approach_for("clever"))


# --- Harm: stress and consequences ------------------------------------------------------------------



## Shifts decide the harm (attack_roll's "damage"); the target's consequences then absorb part of it.
func final_damage(_user, _ability: Dictionary, target, dmg: int, _dmg_expr: String, roll: Dictionary) -> int:
	if roll.has("damage"):
		dmg = int(roll["damage"])
	return absorb_harm(target, dmg)


func absorb_harm(u, amount: int) -> int:
	if amount < u.hp:
		return amount   # stress boxes take it
	var sizes := consequence_sizes()
	var free: Array = []
	var have: Array = u.rs.get("cons", [])
	var slots: Array = sizes.keys() if is_hero(u) else fate_block(u).get("consequences", [])
	for k in slots:
		if k not in have:
			free.append(k)
	if free.is_empty():
		return amount   # nothing left to take it: taken out
	var pick := str(free[-1])
	for k in free:   # the smallest consequence that keeps them standing
		if amount - int(sizes.get(k, 2)) < u.hp:
			pick = str(k)
			break
	var cons: Array = have.duplicate()
	cons.append(pick)
	u.rs["cons"] = cons
	print("[fate] %s takes a %s consequence (absorbs %d)" % [u.display_name, pick, int(sizes.get(pick, 2))])
	return maxi(0, amount - int(sizes.get(pick, 2)))




## Rest: stress clears (the engine heals), fate points refresh, mild consequences go, moderate -> mild,
## severe -> moderate. Each consequence recovered from is one growth (a milestone).
func on_long_rest(u) -> void:
	var out: Array = []
	for k in u.rs.get("cons", []):
		u.rs["growth"] = int(u.rs.get("growth", 0)) + 1
		if k == "moderate":
			out.append("mild")
		elif k == "severe":
			out.append("moderate")
	u.rs["cons"] = out
	u.rs["fp"] = maxi(fate_points(u), refresh_of(u))


## A dialogue event {"type": "ruleset", "do": "compel", "aspect": index into the leader's aspects}: the
## leader accepts a complication and gains a fate point. {"do": "fate", "add": n} grants fate points.
func dialogue_event(ev: Dictionary, party: Array) -> Array:
	var out: Array = []
	if party.is_empty():
		return out
	var u = party[0]
	match str(ev.get("do", "")):
		"compel":
			var asp: Array = aspects_of(u)
			var i := clampi(int(ev.get("aspect", 0)), 0, maxi(0, asp.size() - 1))
			u.rs["fp"] = fate_points(u) + 1
			out.append("%s is compelled (%s) and gains a fate point (%d)" % [u.display_name, str(asp[i]) if not asp.is_empty() else "?", fate_points(u)])
		"fate":
			u.rs["fp"] = maxi(0, fate_points(u) + int(ev.get("add", 1)))
			out.append("%s: fate points %d" % [u.display_name, fate_points(u)])
	return out


# --- Advancement: milestones -------------------------------------------------------------------



func growth(u) -> int:
	var gs = r._gs()
	var xp: int = int(gs.party_xp) if gs else 0
	return int(u.rs.get("growth", 0)) + xp / growth_xp() - int(u.rs.get("spent", 0))










# --- Presentation ---------------------------------------------------------------------------------





func sheet_lines(u) -> Array:
	var cons: Array = u.rs.get("cons", [])
	var lines: Array = ["Stress %d / %d   Def %+d   Fate %d   Move %.0f m   Consequences: %s" % [u.hp, u.max_hp, defense(u), fate_points(u), u.speed,
		", ".join(cons) if not cons.is_empty() else "none"]]
	if not is_hero(u):
		lines.append("Rating: %s (%+d)" % [ladder_name(rating(u, "")), rating(u, "")])
		return lines
	var f := fate_block(u)
	lines.append("Approaches: " + "  ".join(f.get("approaches", {}).keys().map(func(a): return "%s %+d" % [str(a).capitalize(), rating(u, str(a))])))
	lines.append("Aspects: " + "; ".join(aspects_of(u)))
	lines.append("Stunts: " + ", ".join(stunts_of(u).map(func(s): return stunt_name(str(s)))))
	lines.append("Growth %d" % growth(u))
	return lines


# --- Validation ------------------------------------------------------------------------------------

func validate(sid: String, s: Dictionary, p: Array, ab: Dictionary, un: Dictionary) -> void:
	var w := "system " + sid
	var c = s.get("fate_core", {})
	if not c is Dictionary or c.is_empty():
		p.append("%s: family fate_core needs a 'fate_core' section" % w)
		return
	var aps: Array = RulesetCustom._list_of(s, "stats").map(func(x): return str(x.get("id", "")))
	if aps.is_empty():
		p.append("%s: fate_core: the approaches (stats) are missing" % w)
	if c.get("approach_array", []).size() != aps.size():
		p.append("%s: fate_core.approach_array needs %d ratings" % [w, aps.size()])
	for ap in c.get("defend_with", []):
		if not str(ap) in aps:
			p.append("%s: fate_core.defend_with '%s' is not an approach" % [w, ap])
	var stunts := {}
	for x in c.get("stunts", []):
		stunts[str(x.get("id", ""))] = true
		for ap in x.get("approaches", []):
			if not str(ap) in aps:
				p.append("%s: fate_core stunt %s: '%s' is not an approach" % [w, x.get("id", ""), ap])
	var cons := {}
	for x in c.get("consequences", []):
		cons[str(x.get("id", ""))] = true
	var arch := {}
	for a in c.get("archetypes", []):
		var aid := str(a.get("id", ""))
		arch[aid] = true
		if not un.has(str(a.get("unit", ""))):
			p.append("%s: archetype %s: sample unit '%s' not in units" % [w, aid, a.get("unit", "")])
		for x in a.get("stunts", []):
			if not stunts.has(str(x)):
				p.append("%s: archetype %s: unknown stunt '%s'" % [w, aid, x])
		for x in a.get("abilities", []):
			if not ab.has(str(x)):
				p.append("%s: archetype %s: unknown ability '%s'" % [w, aid, x])
		for ap in a.get("approach_order", []):
			if not str(ap) in aps:
				p.append("%s: archetype %s: approach_order '%s' is not an approach" % [w, aid, ap])
	var prefix := sid + "_"
	for uid in un:
		if not str(uid).begins_with(prefix) or not un[uid] is Dictionary or not un[uid].has("fate"):
			continue
		var f: Dictionary = un[uid]["fate"]
		if f.has("approaches"):
			for ap in aps:
				if not f["approaches"].has(ap):
					p.append("%s: unit %s: missing approach '%s'" % [w, uid, ap])
			for x in f.get("stunts", []):
				if not stunts.has(str(x)):
					p.append("%s: unit %s: unknown stunt '%s'" % [w, uid, x])
			if not arch.has(str(f.get("archetype", ""))):
				p.append("%s: unit %s: unknown archetype '%s'" % [w, uid, f.get("archetype", "")])
		elif not f.has("rating"):
			p.append("%s: unit %s: fate block needs approaches (hero) or rating (threat)" % [w, uid])
		for k in f.get("consequences", []):
			if not cons.has(str(k)):
				p.append("%s: unit %s: unknown consequence '%s'" % [w, uid, k])
	for aid in ab:
		if not str(aid).begins_with(prefix) or not ab[aid] is Dictionary:
			continue
		if ab[aid].has("approach") and not str(ab[aid]["approach"]) in aps:
			p.append("%s: ability %s: '%s' is not an approach" % [w, aid, ab[aid]["approach"]])
		if ab[aid].has("stunt") and not stunts.has(str(ab[aid]["stunt"])):
			p.append("%s: ability %s: unknown stunt '%s'" % [w, aid, ab[aid]["stunt"]])
