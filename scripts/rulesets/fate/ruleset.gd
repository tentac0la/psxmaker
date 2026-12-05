@tool
class_name RulesetFate
extends Ruleset
## A generic Fate engine (Fate Core System SRD, Evil Hat Productions, CC BY 3.0: data/rulesets/fate/LICENSE.md),
## kept genre-neutral. Genres are PACKS: data/rulesets/fate/packs/<pack>/pack.json (approaches, stunts, archetypes,
## consequence sizes) plus that pack's units/abilities/items/statuses. An adventure names its pack
## ("ruleset": "fate", "pack": "majestic"). See docs/ruleset_layer.md ("Fate").
##
## Core rules implemented:
##  - Roll 4dF + approach rating (+ stunt) against a difficulty on the ladder (Mediocre 0 ... Legendary +8).
##    Shifts = total - opposition. Success is shifts >= 0 (a tie is "success at a cost": the "partial" branch),
##    success with style is 3+ shifts.
##  - The four actions: Overcome (dialogue/interactable checks), Create an Advantage (a +2 "advantage" from a
##    check's advantage_if flag), Attack and Defend (opposed rolls in combat: attacker's approach vs the
##    defender's better of the pack's defend_with approaches).
##  - Aspects, invoking and compels: invoking an aspect spends a fate point for +2 (or a reroll); the dialogue
##    roll picker lets the player choose, everything else invokes automatically only when it turns a miss into a
##    hit. A compel (dialogue event {"type": "ruleset", "do": "compel"}) gives a fate point. Refresh on rest.
##  - Stunts: pack stunts add a bonus to an ability ("stunt": id) or to the approaches they name.
##  - Stress (the unit's hp) and consequences (mild/moderate/severe absorb 2/4/6); when neither is left a unit is
##    taken out (down). Rest clears stress, steps consequences down, and each one recovered is a growth point.
##  - Advancement: milestones spend growth to raise an approach or learn a stunt (party menu's level-up button).
##
## Unit data: a units.json entry carries a "fate" block.
##   heroes:  {"archetype", "approaches": {name: rating}, "aspects": [..], "stunts": [ids], "refresh": 3}
##   threats: {"rating": n, "consequences": ["mild"], "fp": n}   (one rating for every approach)
## "stats" holds the same ratings ({"rating": n} for threats) so dialogue "vs" checks can roll the other side.
## Persistent state is Unit.rs: fp, cons, growth, spent, up {approach: +n}, stunts [extra ids].

const DIR := "res://data/rulesets/fate/"
const PACKS := DIR + "packs/"
## 5e saves/stats some shared data still names (trap saves, effect saves) -> approach.
const STAT_MAP := {"str": "forceful", "con": "forceful", "dex": "quick", "int": "clever", "wis": "careful", "cha": "flashy"}

static var _dist8: Array = []   # P(8dF difference of two 4dF rolls == k - 8), lazily built
var _pack_cache: Dictionary = {}
var pack_override := ""   # tests: force a pack
var _rules: Dictionary = {}


func _init() -> void:
	_rules = GameData.table("rulesets/fate/rules")


func display_name() -> String:
	return "Fate (Fate Core SRD engine)"


func supports_module(_module_id: String) -> bool:
	return false   # shove/clash/terrain/... are 5e modules


# --- Packs ----------------------------------------------------------------------------

static func pack_ids() -> PackedStringArray:
	var out := PackedStringArray()
	var da := DirAccess.open(PACKS)
	if da:
		for d in da.get_directories():
			if FileAccess.file_exists(PACKS + "%s/pack.json" % d):
				out.append(d)
	out.sort()
	return out


func load_pack(pid: String) -> Dictionary:
	if not _pack_cache.has(pid):
		_pack_cache[pid] = GameData.table("rulesets/fate/packs/%s/pack" % pid)
	return _pack_cache[pid]


## The pack in play: --fate-pack <id>, else the adventure's "pack", else rules.json default_pack.
func pack_id() -> String:
	if pack_override != "":
		return pack_override
	var args := OS.get_cmdline_user_args()
	var at := args.find("--fate-pack")
	if at >= 0 and at + 1 < args.size():
		return args[at + 1]
	var gs = _gs()
	if gs:
		var adv := str(gs.adventure) if str(gs.adventure) != "" else str(gs.next_adventure)
		if adv != "":
			var a = GameData.table("adventures").get(adv, {})
			if a is Dictionary and a.has("pack"):
				return str(a["pack"])
	return str(_rules.get("default_pack", "majestic"))


func pack() -> Dictionary:
	return load_pack(pack_id())


func _gs():
	var ml = Engine.get_main_loop()
	return ml.root.get_node_or_null("GameState") if ml is SceneTree else null


## Approaches of the pack in play (the editors and validator see every pack's: see check_ids).
func approaches() -> Array:
	return pack().get("approaches", [])


func stunt_table() -> Dictionary:
	var out := {}
	for pid in pack_ids():
		out.merge(load_pack(pid).get("stunts", {}))
	return out


func ladder_name(n: int) -> String:
	var lad: Dictionary = _rules.get("ladder", {})
	var k := clampi(n, -2, 8)
	return str(lad.get(str(k), str(k)))


## Every pack's archetype sample heroes keyed by unit id, so any pack's hero resolves its class.
func class_table() -> Dictionary:
	var out := {}
	for pid in pack_ids():
		var arch: Dictionary = load_pack(pid).get("archetypes", {})
		for aid in arch:
			var a: Dictionary = arch[aid]
			out[str(a.get("unit", ""))] = {"name": a.get("name", aid), "desc": a.get("desc", ""), "archetype": aid, "pack": pid}
	return out


func creator_classes() -> Dictionary:
	var out := {}
	for aid in pack().get("archetypes", {}):
		var a: Dictionary = pack()["archetypes"][aid]
		out[str(a.get("unit", ""))] = {"name": a.get("name", aid), "desc": a.get("desc", "")}
	return out


func default_class() -> String:
	var ids: Array = creator_classes().keys()
	return str(ids[0]) if not ids.is_empty() else ""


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

static func is_hero(u) -> bool:
	return u.base.get("fate", {}).has("approaches")


func fate_block(u) -> Dictionary:
	return u.base.get("fate", {})


func approach_for(what: String) -> String:
	if what in approaches() or what in check_ids():
		return what
	return str(STAT_MAP.get(what.trim_prefix("save_"), approaches()[0] if not approaches().is_empty() else "careful"))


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


func refresh_of(u) -> int:
	var f := fate_block(u)
	return int(f.get("refresh", f.get("fp", _rules.get("default_refresh", 3)) if not is_hero(u) else _rules.get("default_refresh", 3)))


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
	r["bonus"] = int(r["bonus"]) + int(_rules.get("invoke_bonus", 2))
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
	var bonus := int(_rules.get("invoke_bonus", 2))
	for a in aspects_of(u):
		if int(r["total"]) >= need:
			return
		if int(r["total"]) + bonus >= need and fate_points(u) > 0:
			invoke(u, r, str(a))
			return


## A roll against a difficulty -> the check() result shape the dialogue box shows.
func finish(_u, r: Dictionary, dc: int) -> Dictionary:
	var shifts := int(r["total"]) - dc
	var style: bool = shifts >= int(_rules.get("style_shifts", 3))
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

func stats() -> PackedStringArray:
	return PackedStringArray()


func skills() -> Dictionary:
	var out := {}
	for ap in check_ids():
		out[ap] = ap
	return out


## A dialogue (checked against every pack: they ship together) or the pack in play.
func check_ids() -> PackedStringArray:
	var out := PackedStringArray()
	for pid in pack_ids():
		for ap in load_pack(pid).get("approaches", []):
			if str(ap) not in out:
				out.append(str(ap))
	return out


func is_check_id(what: String) -> bool:
	return what in check_ids()


func check_label(what: String) -> String:
	return what.replace("_", " ").capitalize()


func check_bonus(u, what: String) -> int:
	var ap := approach_for(what)
	return rating(u, ap) + stunt_bonus(u, ap)


func check(u, what: String, dc: int, advantage := false, disadvantage := false) -> Dictionary:
	var ap := approach_for(what)
	var r := roll_for(u, ap, "", advantage, disadvantage)
	auto_invoke(u, r, dc)
	return finish(u, r, dc)


## Dialogue/interactable check with the interactive roll screen (invoke aspects, reroll, confirm).
## Coroutine: the dialogue box awaits it. Threats and runs with no scene tree roll straight away.
func check_def(u, c: Dictionary, dc: int, advantage := false) -> Dictionary:
	var ml = Engine.get_main_loop()
	var host: Node = ml.root if ml is SceneTree else null
	var what := str(c.get("skill", "careful"))
	if host == null or not is_hero(u):
		return check(u, what, dc, advantage)
	var picker: Node = load("res://scripts/rulesets/fate/roll_picker.gd").new()
	host.add_child(picker)
	var r: Dictionary = await picker.pick(u, what, dc, advantage)
	picker.queue_free()
	return r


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
	var ap: String = str(pack().get("defend_with", ["quick"])[0])
	return _sum(roll_4df()) + rating(u, ap)


func attack_bonus(user, ability: Dictionary) -> int:
	var ap := approach_for(str(ability.get("approach", "forceful")))
	return rating(user, ap) + stunt_bonus(user, ap, str(ability.get("stunt", ""))) + int(user.hit_bonus) + int(ability.get("magic", 0))


func defense(u) -> int:
	var best := -99
	for ap in pack().get("defend_with", ["quick", "careful"]):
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
	var style: bool = shifts >= int(_rules.get("style_shifts", 3))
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

func consequence_sizes() -> Dictionary:
	var out: Dictionary = pack().get("consequences", {})
	return out if not out.is_empty() else {"mild": 2, "moderate": 4, "severe": 6}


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


## Health is the stress track (the unit's "hp"); the shared 5e class math doesn't apply.
func recalc(u, mods: Dictionary) -> void:
	u.max_hp = int(u.base.get("hp", 6)) + int(mods.get("hp", 0))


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

func growth_xp() -> int:
	return maxi(1, int(pack().get("growth_xp", 100)))


func growth(u) -> int:
	var gs = _gs()
	var xp: int = int(gs.party_xp) if gs else 0
	return int(u.rs.get("growth", 0)) + xp / growth_xp() - int(u.rs.get("spent", 0))


## Spend one growth: "approach" (+1 to an approach, up to the pack's approach_cap) or "stunt" (learn one).
func advance(u, kind: String, what: String) -> bool:
	if growth(u) < 1 or not is_hero(u):
		return false
	match kind:
		"approach":
			if what not in fate_block(u).get("approaches", {}) or rating(u, what) >= int(pack().get("approach_cap", 4)):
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
	u.level = 1 + int(u.rs["spent"])   # the unit's level counts the milestones taken, so the menu's button follows XP
	return true


## The party menu's level-up button shows whenever a hero has growth to spend (XP milestones and recovered
## consequences). Unit.level only counts the milestones taken.
func can_level_up(u) -> bool:
	return is_hero(u) and growth(u) > 0


func level_cap() -> int:
	return 30


func xp_for_level(level: int) -> int:
	return maxi(0, level - 1) * growth_xp()


# --- Presentation ---------------------------------------------------------------------------------

func health_label() -> String:
	return "Stress"


func defense_label() -> String:
	return "Def"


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


func ui_path(kind: String) -> String:
	match kind:
		"creator": return "res://scenes/fate_creator.tscn"
		"level_up": return "res://scripts/rulesets/fate/advance_dialog.gd"
	return ""


# --- Validation ------------------------------------------------------------------------------------

func validate(p: Array) -> void:
	var gs = _gs()
	if gs == null:
		return
	if _rules.is_empty():
		p.append("fate: %srules.json is missing or bad" % DIR)
		return
	if pack_ids().is_empty():
		p.append("fate: no packs in %s" % PACKS)
	if not FileAccess.file_exists(DIR + "LICENSE.md"):
		p.append("fate: %sLICENSE.md (attribution) is missing" % DIR)
	var all_stunts := stunt_table()
	for pid in pack_ids():
		var pk := load_pack(pid)
		var w := "fate pack " + pid
		var aps: Array = pk.get("approaches", [])
		if aps.is_empty():
			p.append("%s: approaches missing" % w)
		if pk.get("approach_array", []).size() != aps.size():
			p.append("%s: approach_array needs %d ratings" % [w, aps.size()])
		for ap in pk.get("defend_with", []):
			if ap not in aps:
				p.append("%s: defend_with '%s' is not an approach" % [w, ap])
		for sid in pk.get("stunts", {}):
			for ap in pk["stunts"][sid].get("approaches", []):
				if ap not in aps:
					p.append("%s stunt %s: '%s' is not an approach" % [w, sid, ap])
		for aid in pk.get("archetypes", {}):
			var a: Dictionary = pk["archetypes"][aid]
			if not gs.units_db.has(str(a.get("unit", ""))):
				p.append("%s archetype %s: sample unit '%s' not in units" % [w, aid, a.get("unit", "")])
			for s in a.get("stunts", []):
				if not pk.get("stunts", {}).has(s):
					p.append("%s archetype %s: unknown stunt '%s'" % [w, aid, s])
			for ab in a.get("abilities", []):
				if not gs.abilities_db.has(str(ab)):
					p.append("%s archetype %s: unknown ability '%s'" % [w, aid, ab])
			for ap in a.get("approach_order", []):
				if ap not in aps:
					p.append("%s archetype %s: approach_order '%s' is not an approach" % [w, aid, ap])
		for uid in GameData.table("rulesets/fate/packs/%s/units" % pid):
			var ud = GameData.table("rulesets/fate/packs/%s/units" % pid)[uid]
			if not ud is Dictionary or not ud.has("fate"):
				continue
			var f: Dictionary = ud["fate"]
			if f.has("approaches"):
				for ap in aps:
					if not f["approaches"].has(ap):
						p.append("unit %s: missing approach '%s'" % [uid, ap])
				for s in f.get("stunts", []):
					if not all_stunts.has(s):
						p.append("unit %s: unknown stunt '%s'" % [uid, s])
				if not pk.get("archetypes", {}).has(str(f.get("archetype", ""))):
					p.append("unit %s: unknown archetype '%s'" % [uid, f.get("archetype", "")])
			elif not f.has("rating"):
				p.append("unit %s: fate block needs approaches (hero) or rating (threat)" % uid)
			for k in f.get("consequences", []):
				if not pk.get("consequences", {}).has(str(k)):
					p.append("unit %s: unknown consequence '%s'" % [uid, k])
		var abs_table := GameData.table("rulesets/fate/packs/%s/abilities" % pid)
		for aid in abs_table:
			var ab = abs_table[aid]
			if not ab is Dictionary:
				continue
			if ab.has("approach") and str(ab["approach"]) not in aps:
				p.append("ability %s: '%s' is not an approach" % [aid, ab["approach"]])
			if ab.has("stunt") and not pk.get("stunts", {}).has(str(ab["stunt"])):
				p.append("ability %s: unknown stunt '%s'" % [aid, ab["stunt"]])
