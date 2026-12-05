@tool
class_name RulesetFitdCore
extends Ruleset
## Forged in the Dark core (Blades in the Dark SRD, CC-BY 3.0; see data/rulesets/fitd/LICENSE.md).
## Hack-neutral: every number and list comes from the hack's data folder (data/rulesets/<id>/: rules.json,
## playbooks.json, crews.json, clocks.json + merged units/abilities/items/statuses). A hack (the vampire
## game in scripts/rulesets/fitd/, a later monster-hunter one) extends this class and only overrides
## names or adds its own rules.
##
## How a fiction-first, turn-less system runs in the tactical layer (docs/ruleset_fitd.md):
##   - Turn order: the crew acts first (party initiative 100+), then the GM (every threat, in turn).
##   - A PC's action = an action roll: pool = action dots (+1d assist, push, specials, crew, gear;
##     -1d from harm). Highest die: 6 full, two 6s critical, 4-5 partial, 1-3 bad (0 dots: 2d, keep lowest).
##   - Position (controlled / risky / desperate) comes from the engagement roll and the map; effect
##     (limited / standard / great) from gear, specials, the threat's scale, armor and weakness.
##     Effect ticks the threat's clock (a threat's hp IS its clock).
##   - Partial and bad results bring a consequence: the target makes a GM move and inflicts harm sized by
##     position. A threat's own turn is a GM move too: it inflicts its harm level, no roll.
##   - The PC may resist harm: roll the attribute, pay 6 - highest stress, harm drops a level. Armor
##     reduces it for free once per fight. Stress past the max = trauma and out of the fight.
##   - Desperate rolls mark attribute XP; dialogue events mark playbook XP triggers.

const POSITIONS := ["controlled", "risky", "desperate"]
const EFFECTS := ["zero", "limited", "standard", "great", "extreme"]

var _rules_cache: Dictionary = {}
var _tables: Dictionary = {}


func display_name() -> String:
	return "Forged in the Dark"


func tables() -> PackedStringArray:
	return PackedStringArray()   # shared 5e tables are not used; own data via table()


func supports_module(_module_id: String) -> bool:
	return false   # the 5e modules (shove, clash, reactions...) don't apply


func r() -> Dictionary:
	if _rules_cache.is_empty():
		_rules_cache = table("rules")
	return _rules_cache


func t(name: String) -> Dictionary:
	if not _tables.has(name):
		_tables[name] = table(name)
	return _tables[name]


# --- Actions and attributes -----------------------------------------------------------

func attributes() -> Dictionary:
	return r().get("attributes", {})


func actions() -> PackedStringArray:
	var out := PackedStringArray()
	for a in attributes():
		for act in attributes()[a]:
			out.append(str(act))
	return out


func attribute_of(action: String) -> String:
	for a in attributes():
		if action in attributes()[a]:
			return str(a)
	return ""


func stats() -> PackedStringArray:
	return PackedStringArray(attributes().keys())


func skills() -> Dictionary:
	var out := {}
	for act in actions():
		out[act] = attribute_of(act)
	return out


func check_ids() -> PackedStringArray:
	var out := actions()
	out.append_array(stats())
	return out


func is_check_id(what: String) -> bool:
	return what in check_ids()


static func is_pc(u) -> bool:
	return u != null and u.base.has("actions")


static func is_threat(u) -> bool:
	return u != null and u.base.has("threat")


func dots(u, action: String) -> int:
	var n: int = int(u.base.get("actions", {}).get(action, 0)) + int(u.rs.get("dots", {}).get(action, 0))
	return mini(n, int(r().get("max_dots", 4)))


## Attribute rating: how many of its actions have at least one dot.
func rating(u, attr: String) -> int:
	var n := 0
	for act in attributes().get(attr, []):
		if dots(u, str(act)) > 0:
			n += 1
	return n


func check_bonus(u, what: String) -> int:
	if not is_pc(u):
		return int(u.base.get("threat", {}).get("tier", 1))
	if what in stats():
		return rating(u, what)
	return dots(u, what) + bonus_dice(u, what) - harm_penalty(u)


# --- Specials, crew and gear: data-driven effects -------------------------------------------

## Every effect block that applies to a PC: its specials, its gear's "fitd", the crew type.
func effect_sources(u) -> Array:
	var out: Array = []
	var pb: Dictionary = t("playbooks").get(str(u.base.get("playbook", "")), {})
	for sid in specials_of(u):
		out.append(pb.get("specials", {}).get(sid, {}))
	for slot in u.equipment:
		var it: Dictionary = GameState.item(str(u.equipment[slot]))
		if it.has("fitd"):
			out.append(it["fitd"])
	if u.faction == "party":
		out.append(t("crews").get(str(GameState.flags.get("fitd_crew", "")), {}))
	return out


func specials_of(u) -> Array:
	return u.base.get("specials", []) + u.rs.get("specials", [])


func bonus_dice(u, action: String) -> int:
	var n := 0
	for src in effect_sources(u):
		if action in src.get("bonus_die", []):
			n += 1
	return n


func effect_bonus(u, action: String) -> int:
	var n := 0
	for src in effect_sources(u):
		if action in src.get("effect_up", []):
			n += 1
	return n


func armor_total(u) -> int:
	var n := 0
	for src in effect_sources(u):
		n += int(src.get("armor", 0))
	return n


func stress_max(u) -> int:
	var n: int = int(r().get("stress_max", 9))
	for src in effect_sources(u):
		n += int(src.get("stress_max", 0))
	return n


# --- Dice --------------------------------------------------------------------------------

## A d6 pool. n <= 0: roll 2d and keep the lowest. Returns {dice, highest, tier}.
func roll_pool(n: int) -> Dictionary:
	var dice: Array = []
	var zero := n <= 0
	for i in (2 if zero else n):
		dice.append(Dice.roll("1d6"))
	var top: int = dice.min() if zero else dice.max()
	var sixes := dice.filter(func(d): return d == 6).size()
	var tier := "bad"
	if not zero and sixes >= 2:
		tier = "critical"
	elif top == 6:
		tier = "full"
	elif top >= 4:
		tier = "partial"
	return {"dice": dice, "highest": top, "tier": tier}


func roll_die(advantage := false, _disadvantage := false) -> Dictionary:
	var p := roll_pool(2 if advantage else 1)
	return {"roll": p["highest"], "rolls": p["dice"]}


func position_for_dc(dc: int) -> String:
	var dp: Dictionary = r().get("dc_position", {})
	if dc <= int(dp.get("controlled_max", 10)):
		return "controlled"
	if dc <= int(dp.get("risky_max", 15)):
		return "risky"
	return "desperate"


## A check outside combat: an action roll (or a resistance roll for an attribute).
## Result keeps the shared keys (total/roll/rolls/bonus/success/dc) plus tier and position.
func check(u, what: String, dc: int, advantage := false, _disadvantage := false) -> Dictionary:
	var pool: int = check_bonus(u, what) + (1 if advantage else 0)
	var p := roll_pool(pool)
	return {"total": p["highest"], "roll": p["highest"], "rolls": p["dice"], "bonus": pool, "dc": dc,
		"success": p["tier"] != "bad", "tier": p["tier"], "position": position_for_dc(dc), "action": what}


## Contested: the other side's tier sets the position ("dc" 8 / 13 / 18).
func opposed_roll(stat_block: Dictionary, _stat: String) -> int:
	return 3 + 5 * clampi(int(stat_block.get("tier", 1)) + randi_range(0, 1), 1, 3)


func saving_throw(u, stat: String, dc: int, advantage := false) -> Dictionary:
	var attr := stat if stat in stats() else str(r().get("resist_attribute", "prowess"))
	return check(u, attr, dc, advantage)


func save_fail_chance(_u, _stat: String, _dc: int) -> float:
	return 0.5


# --- Harm and stress ---------------------------------------------------------------------

func harm_of(u) -> Dictionary:
	if not u.rs.has("harm"):
		u.rs["harm"] = {"1": [], "2": [], "3": []}
	return u.rs["harm"]


func worst_harm(u) -> int:
	var h := harm_of(u)
	for lv in [3, 2, 1]:
		if not h.get(str(lv), []).is_empty():
			return lv
	return 0


## Level 2 harm: -1d. Level 3: -1d more ("needs help" in the SRD; here, a heavier penalty).
func harm_penalty(u) -> int:
	var h := harm_of(u)
	return (1 if not h.get("2", []).is_empty() else 0) + (1 if not h.get("3", []).is_empty() else 0)


## Free harm boxes are the unit's hp (5 for PCs); keeps the HUD's bar honest.
func sync_hp(u) -> void:
	var rows: Dictionary = r().get("harm_rows", {"1": 2, "2": 2, "3": 1})
	var free := 0
	for k in rows:
		free += int(rows[k]) - harm_of(u).get(str(k), []).size()
	u.max_hp = 0
	for k in rows:
		u.max_hp += int(rows[k])
	if u.alive:
		u.hp = maxi(free, 1)
	u.update_label()


## Mark harm; a full row bumps it up a level. Level 4 = fatal (taken out). Returns the level marked.
func mark_harm(u, level: int, what: String) -> int:
	var rows: Dictionary = r().get("harm_rows", {"1": 2, "2": 2, "3": 1})
	var h := harm_of(u)
	while level <= 3 and h.get(str(level), []).size() >= int(rows.get(str(level), 1)):
		level += 1
	if level >= 4:
		u.take_damage(u.hp + u.temp_hp + 99)
		return 4
	h[str(level)].append(what)
	sync_hp(u)
	u.hit_flash()
	return level


func stress(u) -> int:
	return int(u.rs.get("stress", 0))


## Add (or clear, n < 0) stress. Past the max: a trauma, stress resets, and the PC is out of the fight.
func add_stress(u, n: int, main = null) -> void:
	u.rs["stress"] = maxi(stress(u) + n, 0)
	if stress(u) <= stress_max(u):
		return
	u.rs["stress"] = 0
	var tr: Array = u.rs.get("trauma", [])
	var pool: Array = r().get("traumas", ["cold"]).filter(func(x): return x not in tr)
	tr.append(pool[randi() % pool.size()] if not pool.is_empty() else "broken")
	u.rs["trauma"] = tr
	_post(main, "  %s takes a TRAUMA (%s) and is out of the fight" % [u.display_name, tr[-1]])
	if u.alive:
		u.take_damage(u.hp + u.temp_hp + 99)


## Resistance: roll the attribute, pay 6 - highest stress (critical: clear 1).
func resist(u, attr: String) -> Dictionary:
	var pool := rating(u, attr)
	for src in effect_sources(u):
		if attr in src.get("resist_die", []):
			pool += 1
	var p := roll_pool(pool)
	var cost: int = -1 if p["tier"] == "critical" else 6 - int(p["highest"])
	return {"dice": p["dice"], "cost": cost}


## The AI (and the player's auto-resist) resists when it can afford the worst case.
func wants_to_resist(u, level: int) -> bool:
	var room := stress_max(u) - stress(u)
	return level >= 3 and room >= 2 or room >= 6


## Harm arriving at a PC: armor first, then a resistance roll. Returns a log line.
func suffer_harm(u, level: int, what: String, attr: String, main) -> String:
	if level <= 0 or not u.alive:
		return ""
	var notes: Array = []
	var used: int = int(u.rs.get("armor_used", 0))
	if used < armor_total(u):
		u.rs["armor_used"] = used + 1
		level -= 1
		notes.append("armor")
	if level > 0 and wants_to_resist(u, level):
		var rr := resist(u, attr)
		add_stress(u, int(rr["cost"]), main)
		level -= 1
		notes.append("resists %s %s, %+d stress" % [attr, rr["dice"], rr["cost"]])
	if not u.alive:
		return "  %s: %s" % [u.display_name, ", ".join(notes)]
	if level <= 0:
		return "  %s avoids the harm (%s)" % [u.display_name, ", ".join(notes)]
	var got := mark_harm(u, level, what)
	return "  %s suffers %s harm: %s%s" % [u.display_name, harm_name(got), what, (" (" + ", ".join(notes) + ")") if not notes.is_empty() else ""]


func harm_name(level: int) -> String:
	return str(r().get("harm_names", {}).get(str(level), str(level)))


# --- Clocks and XP --------------------------------------------------------------------------

func tick_clock(id: String, n: int, main = null) -> void:
	var c: Dictionary = t("clocks").get(id, {})
	if c.is_empty():
		return
	var size: int = int(c.get("size", 4))
	var before: int = int(GameState.flags.get("clock_" + id, 0))
	var now := clampi(before + n, 0, size)
	GameState.set_flag("clock_" + id, now)
	_post(main, "Clock %s: %d/%d" % [str(c.get("name", id)), now, size])
	if now >= size and before < size:
		for k in c.get("on_full", {}):
			GameState.set_flag(str(k), c["on_full"][k])


func mark_xp(u, track: String, n := 1, main = null) -> void:
	var xp: Dictionary = u.rs.get("xp", {})
	xp[track] = int(xp.get(track, 0)) + n
	u.rs["xp"] = xp
	var cap: int = int(r().get("playbook_xp" if track == "playbook" else "attribute_xp", 6))
	if int(xp[track]) < cap:
		return
	xp[track] = int(xp[track]) - cap
	if track == "playbook":   # a new special ability: the next one the playbook offers
		var pb: Dictionary = t("playbooks").get(str(u.base.get("playbook", "")), {})
		for sid in pb.get("specials", {}):
			if sid not in specials_of(u):
				var sp: Array = u.rs.get("specials", [])
				sp.append(sid)
				u.rs["specials"] = sp
				_post(main, "%s learns %s" % [u.display_name, pb["specials"][sid].get("name", sid)])
				u.recalc_stats()
				break
	else:   # an action dot in that attribute: the lowest-rated action
		var best := ""
		for act in attributes().get(track, []):
			if best == "" or dots(u, str(act)) < dots(u, best):
				best = str(act)
		var d: Dictionary = u.rs.get("dots", {})
		d[best] = int(d.get(best, 0)) + 1
		u.rs["dots"] = d
		_post(main, "%s gains a dot in %s" % [u.display_name, best.capitalize()])


# --- Combat --------------------------------------------------------------------------------

func initiative(u) -> int:
	return (100 if u.party_side() else 0) + Dice.roll("1d6")   # the crew acts, then the GM moves


func attack_bonus(user, ability: Dictionary) -> int:
	if not is_pc(user):
		return 99
	return check_bonus(user, str(ability.get("action", "skirmish")))


func defense(_u) -> int:
	return 0


## P(at least partial): highest die >= 4.
func hit_chance(bonus: int, _target_defense: int, _adv: bool, _dis: bool) -> float:
	if bonus >= 99:
		return 1.0
	if bonus <= 0:
		return 0.25
	return 1.0 - pow(0.5, bonus)


func attack_roll(_user, _ability: Dictionary, _target, _adv: bool, _dis: bool, bonus: int, _target_defense: int) -> Dictionary:
	var p := roll_pool(bonus)
	return {"roll": p["highest"], "total": p["highest"], "hit": p["tier"] != "bad", "crit": p["tier"] == "critical"}


func position(combat, user, ability: Dictionary) -> String:
	var i := POSITIONS.find(str(GameState.flags.get("fitd_position", "risky")))
	if i < 0:
		i = 1
	var near := 0
	var close := 0
	for o in combat.opponents_of(user):
		var d := MoveRules.flat_dist(o.global_position, user.global_position)
		if d <= 2.0:
			near += 1
		if d <= 3.0:
			close += 1
	if near >= 2 or worst_harm(user) >= 3:
		i += 1
	elif close == 0 and float(ability.get("range", 1.5)) >= 4.0:
		i -= 1
	return POSITIONS[clampi(i, 0, 2)]


func effect_level(user, ability: Dictionary, target, action: String) -> int:
	var e := 2 + int(ability.get("fitd_effect", 0)) + effect_bonus(user, action)
	var th: Dictionary = target.base.get("threat", {})
	e -= maxi(int(th.get("scale", 0)), 0) + int(th.get("armor", 0))
	for tag in ability.get("tags", []):
		if tag in th.get("weakness", []):
			e += 1
	if not harm_of(user).get("1", []).is_empty():
		e -= 1   # lesser harm: less effect
	return clampi(e, 0, 4)


func resolve_hit(combat, user, ab: Dictionary, ab_name: String, target) -> bool:
	var main = combat.main
	if not is_pc(user):   # a threat's turn: a GM move, no roll
		var lvl: int = int(ab.get("harm", user.base.get("threat", {}).get("harm", 1)))
		Audio.sfx("hit")
		main.hud.post("%s %s -> %s (GM move, %s harm)" % [user.display_name, ab_name, target.display_name, harm_name(lvl)])
		if is_pc(target):
			main.hud.post(suffer_harm(target, lvl, ab_name, str(ab.get("resist", r().get("resist_attribute", "prowess"))), main))
		else:
			target.take_damage(lvl)
		_status(main, user, ab, target)
		return true
	var action := str(ab.get("action", "skirmish"))
	var pos := position(combat, user, ab)
	var pool := check_bonus(user, action)
	var notes: Array = []
	for o in combat.allies_of(user):   # assist: an ally next to the target adds 1d for 1 stress
		if o != user and is_pc(o) and MoveRules.flat_dist(o.global_position, target.global_position) <= 1.8 \
				and stress(o) + int(r().get("assist_stress", 1)) < stress_max(o):
			add_stress(o, int(r().get("assist_stress", 1)), main)
			pool += 1
			notes.append("%s assists" % o.display_name)
			break
	if pos == "desperate" and stress(user) + int(r().get("push_stress", 2)) < stress_max(user) - 2:
		add_stress(user, int(r().get("push_stress", 2)), main)   # push yourself
		pool += 1
		notes.append("pushes")
	var p := roll_pool(pool)
	var tier: String = p["tier"]
	var eff := effect_level(user, ab, target, action) + (1 if tier == "critical" else 0)
	var ticks: int = int(r().get("effect_ticks", {}).get(EFFECTS[clampi(eff, 0, 4)], eff))
	Audio.sfx("miss" if tier == "bad" else ("crit" if tier == "critical" else "hit"))
	main.hud.post("%s %s -> %s: %s %dd %s %s, %s/%s%s" % [user.display_name, ab_name, target.display_name, action.capitalize(), pool,
		p["dice"], tier.to_upper(), pos, EFFECTS[clampi(eff, 0, 4)], (" [" + ", ".join(notes) + "]") if not notes.is_empty() else ""])
	if pos == "desperate":
		mark_xp(user, attribute_of(action), 1, main)
	if tier != "bad":
		if not ab.get("no_harm", false) and ticks > 0:
			var taken: int = target.take_damage(ticks)
			main.hud.post("  %s's clock +%d (%d/%d)" % [target.display_name, taken, target.max_hp - target.hp, target.max_hp])
		if ab.get("fitd_feed", false):
			_feed(user, main)
		_status(main, user, ab, target)
	else:
		var clock := str(r().get("combat_clock", ""))
		if clock != "":
			tick_clock(clock, 1, main)
	if tier in ["partial", "bad"] and target.alive and target.faction not in ["neutral"]:
		var lvl: int = int(r().get("consequence", {}).get(pos, {}).get(tier, 1))
		if lvl > 0:
			main.hud.post("  Consequence: %s strikes back" % target.display_name)
			main.hud.post(suffer_harm(user, lvl, "wounded by " + target.display_name, str(r().get("resist_attribute", "prowess")), main))
	Rules.emit_sync("attack_resolved", {"user": user, "ability": ab, "target": target, "hit": tier != "bad", "crit": tier == "critical", "damage": ticks, "combat": combat})
	return true


func _feed(u, main) -> void:
	var h := harm_of(u)
	for lv in ["1", "2", "3"]:
		if not h[lv].is_empty():
			h[lv].pop_back()
			break
	add_stress(u, -2, main)
	sync_hp(u)
	_post(main, "  %s feeds: harm eases, stress -2" % u.display_name)


func _status(main, _user, ab: Dictionary, target) -> void:
	if ab.has("apply_status") and target.alive:
		target.add_status(str(ab["apply_status"]), int(ab.get("status_rounds", 2)))
		_post(main, "  %s is %s" % [target.display_name, GameState.statuses_db.get(ab["apply_status"], {}).get("name", "")])


func crit_extra(_dmg_expr: String) -> int:
	return 0


func effect_dc(_u) -> int:
	return 0


# --- Advancement (XP tracks; no levels) -----------------------------------------------------

func level_cap() -> int:
	return 1


func xp_for_level(_level: int) -> int:
	return 0


func proficiency(_level: int) -> int:
	return 0


## Downtime at a rest: indulge vice (clear stress = the lowest attribute's highest die), and harm
## heals one level (the SRD's healing clock, shortened).
func on_long_rest(u) -> void:
	if not is_pc(u):
		return
	var low := ""
	for a in stats():
		if low == "" or rating(u, a) < rating(u, low):
			low = a
	var p := roll_pool(rating(u, low))
	add_stress(u, -int(p["highest"]))
	var h := harm_of(u)
	h["1"] = h["2"].duplicate()
	h["2"] = h["3"].duplicate()
	h["3"] = []
	u.rs["armor_used"] = 0
	sync_hp(u)


# --- Hooks: unit abilities, rounds, dialogue events ------------------------------------------

func register(rules) -> void:
	rules.hook("unit_abilities", _on_unit_abilities)
	rules.hook("round_start", _on_round_start)
	rules.hook("dialogue_event", _on_dialogue_event)


func _on_unit_abilities(ctx: Dictionary) -> void:
	var u = ctx["unit"]
	if not is_pc(u):
		return
	var pb: Dictionary = t("playbooks").get(str(u.base.get("playbook", "")), {})
	for sid in specials_of(u):
		var g := str(pb.get("specials", {}).get(sid, {}).get("grants", ""))
		if g != "" and g not in ctx["abilities"]:
			ctx["abilities"].append(g)
	if not u.rs.has("harm"):
		sync_hp(u)


func _on_round_start(ctx: Dictionary) -> void:
	var combat = ctx["combat"]
	for u in combat.order:
		if u.alive and u.status_value("fitd_clear_stress") != null:
			add_stress(u, -int(u.status_value("fitd_clear_stress")))
			u.remove_status("fitd_vitae")


func dialogue_events() -> PackedStringArray:
	return PackedStringArray(["fitd_clock", "fitd_xp", "fitd_stress", "fitd_downtime", "fitd_crew", "fitd_engagement"])


func _on_dialogue_event(ctx: Dictionary) -> void:
	var ev: Dictionary = ctx["event"]
	var main = ctx["main"]
	var pcs: Array = main.party.filter(func(u): return is_pc(u))
	match str(ev.get("type", "")):
		"fitd_clock":   # {"clock": "dawn", "ticks": 1}
			tick_clock(str(ev.get("clock", "")), int(ev.get("ticks", 1)), main)
		"fitd_xp":   # {"trigger": "playbook"|"beliefs"|"vice", "amount": 1}: playbook XP for the crew
			for u in pcs:
				mark_xp(u, "playbook", int(ev.get("amount", 1)), main)
			_post(main, "XP: " + str(r().get("xp_triggers", {}).get(str(ev.get("trigger", "")), "")))
		"fitd_stress":   # {"amount": 1}
			for u in pcs:
				add_stress(u, int(ev.get("amount", 1)), main)
		"fitd_downtime":
			for u in pcs:
				on_long_rest(u)
			_post(main, "Downtime: vices indulged, harm eases.")
		"fitd_crew":   # {"rep": 2, "heat": 1, "coin": 2, "xp": 1}
			for k in ["rep", "heat", "coin", "xp"]:
				if ev.has(k):
					var key := "fitd_crew_" + k if k in ["rep", "xp"] else "fitd_" + k
					GameState.add_flag(key, int(ev[k]))
			_post(main, "Crew: rep %d, heat %d, coin %d" % [int(GameState.flags.get("fitd_crew_rep", 0)),
				int(GameState.flags.get("fitd_heat", 0)), int(GameState.flags.get("fitd_coin", 0))])
		"fitd_engagement":   # {"bonus": n, "bonus_if": "flag"}: 1d + bonuses -> the score's starting position
			var n: int = 1 + int(ev.get("bonus", 0))
			if ev.has("bonus_if") and GameState.check(str(ev["bonus_if"])):
				n += 1
			var p := roll_pool(n)
			var pos := "desperate" if p["tier"] == "bad" else ("risky" if p["tier"] == "partial" else "controlled")
			GameState.set_flag("fitd_position", pos)
			_post(main, "Engagement roll %dd %s: %s, you start in a %s position" % [n, p["dice"], str(p["tier"]).to_upper(), pos])
		_:
			return
	ctx["handled"] = true


static func _post(main, line: String) -> void:
	if main != null and line != "":
		main.hud.post(line)


# --- Dialogue check display ---------------------------------------------------------------

func check_label(what: String) -> String:
	return what.capitalize()


func check_choice_label(c: Dictionary, label: String, roller, vs_name: String) -> String:
	var what := str(c.get("skill", "sway"))
	var pos := "vs " + vs_name if c.has("vs") else position_for_dc(int(c.get("dc", 10)))
	label = "[%s, %s%s] %s" % [check_label(what), pos, ", +1d" if c.get("_adv", false) else "", label]
	if roller:
		label += "   (%s %dd)" % [roller.display_name, maxi(roller.check_bonus(what), 0)]
	return label


func check_spin_text(dc: int) -> String:
	return "%s\n\n[ %d ]" % [position_for_dc(dc).capitalize(), randi_range(1, 6)]


func check_result_text(res: Dictionary, dc: int, adv: bool) -> String:
	var word: String = {"critical": "CRITICAL", "full": "FULL SUCCESS", "partial": "PARTIAL (success with a cost)", "bad": "BAD OUTCOME"}.get(str(res.get("tier", "bad")), "")
	return "%s%s\n\n%dd %s -> %d   %s" % [position_for_dc(dc).capitalize(), "  (+1d)" if adv else "", int(res["bonus"]), res["rolls"], int(res["roll"]), word]


func check_member_text(name: String, res: Dictionary) -> String:
	return "%s %s %s" % [name, res["rolls"], str(res.get("tier", ""))]


func check_branch(res: Dictionary) -> String:
	match str(res.get("tier", "")):
		"critical": return "critical"
		"partial": return "partial"
		"bad": return "failure"
	return "success"


## Group action: the best roll counts.
func group_success(results: Array) -> bool:
	return results.any(func(x): return x["success"])


## Partial and bad results cost stress (sized by the rules' dialogue_stress); desperate rolls mark XP.
func after_check(u, what: String, res: Dictionary) -> void:
	if not is_pc(u):
		return
	add_stress(u, int(r().get("dialogue_stress", {}).get(str(res.get("tier", "")), 0)))
	if str(res.get("position", "")) == "desperate" and attribute_of(what) != "":
		mark_xp(u, attribute_of(what))


# --- Presentation ----------------------------------------------------------------------------

func health_label() -> String:
	return "Harm"


func defense_label() -> String:
	return "Armor"


func sheet_lines(u) -> Array:
	if not is_pc(u):
		var th: Dictionary = u.base.get("threat", {})
		return ["Clock %d/%d   Harm %s   Scale %d   Armor %d" % [u.max_hp - u.hp, u.max_hp, harm_name(int(th.get("harm", 1))),
			int(th.get("scale", 0)), int(th.get("armor", 0)))]
	var pb: Dictionary = t("playbooks").get(str(u.base.get("playbook", "")), {})
	var h := harm_of(u)
	var out: Array = ["%s   Stress %d/%d   Trauma %s   Armor %d   Move %.0f m" % [str(pb.get("name", "")), stress(u), stress_max(u),
		", ".join(u.rs.get("trauma", [])) if not u.rs.get("trauma", []).is_empty() else "-", armor_total(u), u.speed]]
	out.append("Harm  1: %s   2: %s   3: %s" % [", ".join(h["1"]) if not h["1"].is_empty() else "-",
		", ".join(h["2"]) if not h["2"].is_empty() else "-", ", ".join(h["3"]) if not h["3"].is_empty() else "-"])
	for a in stats():
		var parts: Array = []
		for act in attributes()[a]:
			parts.append("%s %s" % [str(act).capitalize(), "*".repeat(dots(u, str(act))) if dots(u, str(act)) > 0 else "-"])
		out.append("%s %d (xp %d): %s" % [str(a).to_upper(), rating(u, a), int(u.rs.get("xp", {}).get(a, 0)), "  ".join(parts)])
	var sp: Array = specials_of(u).map(func(s): return str(pb.get("specials", {}).get(s, {}).get("name", s)))
	var load := 0
	for slot in u.equipment:
		load += int(GameState.item(str(u.equipment[slot])).get("load", 0))
	out.append("Specials: %s   Playbook xp %d   Vice: %s   Load %d" % [", ".join(sp), int(u.rs.get("xp", {}).get("playbook", 0)), str(u.base.get("vice", "")), load])
	var crew: Dictionary = t("crews").get(str(GameState.flags.get("fitd_crew", "")), {})
	var clocks: Array = []
	for cid in t("clocks"):
		if not str(cid).begins_with("_") and GameState.flags.has("clock_" + str(cid)):
			clocks.append("%s %d/%d" % [t("clocks")[cid].get("name", cid), int(GameState.flags["clock_" + str(cid)]), int(t("clocks")[cid].get("size", 4))])
	out.append("Crew: %s (rep %d, heat %d, coin %d)   Clocks: %s" % [str(crew.get("name", "-")), int(GameState.flags.get("fitd_crew_rep", 0)),
		int(GameState.flags.get("fitd_heat", 0)), int(GameState.flags.get("fitd_coin", 0)), ", ".join(clocks) if not clocks.is_empty() else "-"])
	return out


func ui_path(kind: String) -> String:
	return "res://scenes/character_creator.tscn" if kind == "creator" else ""


# --- Character creator: playbook, action dots, special, crew, vice --------------------------------

func creator_build(cr, tabs: TabContainer) -> bool:
	var pbs: Dictionary = t("playbooks")
	var ids: Array = pbs.keys().filter(func(k): return not str(k).begins_with("_"))
	cr.rs_state = {"playbook": ids[0], "dots": {}, "special": "", "crew": "", "vice": "hunger", "labels": {}}
	var pt := VBoxContainer.new()
	pt.name = "Playbook"
	tabs.add_child(pt)
	UIKit.label(pt, "Playbook")
	var pick := OptionButton.new()
	for id in ids:
		pick.add_item(str(pbs[id].get("name", id)))
		pick.set_item_metadata(pick.item_count - 1, id)
	pt.add_child(pick)
	var info := UIKit.label(pt, "", 11)
	UIKit.label(pt, "Special ability")
	var sp := OptionButton.new()
	pt.add_child(sp)
	UIKit.label(pt, "Vice")
	var vice := OptionButton.new()
	for v in ["hunger", "pleasure", "obligation", "stupor", "faith"]:
		vice.add_item(v.capitalize())
		vice.set_item_metadata(vice.item_count - 1, v)
	vice.item_selected.connect(func(i): cr.rs_state["vice"] = vice.get_item_metadata(i))
	pt.add_child(vice)
	UIKit.label(pt, "Your character replaces the sample character of the same playbook.", 11).modulate = Color(1, 1, 1, 0.6)

	var at := VBoxContainer.new()
	at.name = "Actions"
	tabs.add_child(at)
	var left := UIKit.label(at, "")
	cr.rs_state["left_label"] = left
	for a in stats():
		UIKit.label(at, str(a).to_upper(), 11)
		for act in attributes()[a]:
			var row := HBoxContainer.new()
			at.add_child(row)
			UIKit.button(row, "-", func(): _creator_dot(cr, str(act), -1), 28)
			UIKit.button(row, "+", func(): _creator_dot(cr, str(act), 1), 28)
			cr.rs_state["labels"][str(act)] = UIKit.label(row, "")

	var ct := VBoxContainer.new()
	ct.name = "Crew"
	tabs.add_child(ct)
	UIKit.label(ct, "Crew type")
	var crews: Dictionary = t("crews")
	var cpick := OptionButton.new()
	for cid in crews:
		if not str(cid).begins_with("_"):
			cpick.add_item(str(crews[cid].get("name", cid)))
			cpick.set_item_metadata(cpick.item_count - 1, cid)
	ct.add_child(cpick)
	var cinfo := UIKit.label(ct, "", 11)
	var on_crew := func(i: int):
		cr.rs_state["crew"] = cpick.get_item_metadata(i)
		var cd: Dictionary = crews[cr.rs_state["crew"]]
		cinfo.text = "%s\n%s" % [cd.get("desc", ""), cd.get("ability", "")]
		cr._refresh_summary()
	cpick.item_selected.connect(on_crew)
	on_crew.call(0)

	var on_pb := func(i: int):
		var pid: String = pick.get_item_metadata(i)
		cr.rs_state["playbook"] = pid
		var pb: Dictionary = pbs[pid]
		cr.rs_state["dots"] = pb.get("dots", {}).duplicate()
		info.text = "%s\nStarting dots: %s\nXP: %s" % [pb.get("desc", ""), pb.get("dots", {}), pb.get("xp", "")]
		sp.clear()
		for sid in pb.get("specials", {}):
			sp.add_item("%s - %s" % [pb["specials"][sid].get("name", sid), pb["specials"][sid].get("desc", "")])
			sp.set_item_metadata(sp.item_count - 1, sid)
		cr.rs_state["special"] = sp.get_item_metadata(0) if sp.item_count > 0 else ""
		_creator_refresh(cr)
	pick.item_selected.connect(on_pb)
	sp.item_selected.connect(func(i): cr.rs_state["special"] = sp.get_item_metadata(i); cr._refresh_summary())
	on_pb.call(0)
	return true


func _creator_dots_used(cr) -> int:
	var n := 0
	for k in cr.rs_state["dots"]:
		n += int(cr.rs_state["dots"][k])
	return n


func _creator_dot(cr, act: String, d: int) -> void:
	var base_dots: int = int(t("playbooks")[cr.rs_state["playbook"]].get("dots", {}).get(act, 0))
	var v: int = int(cr.rs_state["dots"].get(act, 0)) + d
	if v < base_dots or v > int(r().get("max_creation_dots", 2)):
		return
	if d > 0 and _creator_dots_used(cr) >= int(r().get("creation_dots", 7)):
		return
	cr.rs_state["dots"][act] = v
	_creator_refresh(cr)


func _creator_refresh(cr) -> void:
	for act in cr.rs_state["labels"]:
		var n: int = int(cr.rs_state["dots"].get(act, 0))
		cr.rs_state["labels"][act].text = "%s  %s" % [str(act).capitalize(), "*".repeat(n) if n > 0 else "-"]
	cr.rs_state["left_label"].text = "Action dots: %d of %d placed (max %d per action at creation)" % [_creator_dots_used(cr),
		int(r().get("creation_dots", 7)), int(r().get("max_creation_dots", 2))]
	cr._refresh_summary()


func creator_def(cr) -> Dictionary:
	var st: Dictionary = cr.rs_state
	var sample: Dictionary = GameState.units_db.get("fitd_" + str(st["playbook"]), {})
	var pb: Dictionary = t("playbooks").get(str(st["playbook"]), {})
	var abil: Array = ["fitd_claws", "fitd_feed"]
	return {"playbook": st["playbook"], "actions": st["dots"].duplicate(), "specials": [st["special"]] if st["special"] != "" else [],
		"vice": st["vice"], "hp": 5, "ac": 10, "abilities": abil,
		"equipment": sample.get("equipment", {"weapon": "fitd_blade"}).duplicate(), "_playbook_name": pb.get("name", "")}


func creator_summary(cr) -> String:
	var st: Dictionary = cr.rs_state
	if st.is_empty() or not st.has("left_label"):
		return ""
	var left: int = int(r().get("creation_dots", 7)) - _creator_dots_used(cr)
	cr._begin.disabled = left != 0
	return "%s the %s   Crew: %s\n%s" % [cr._name.text if cr._name.text != "" else "Hero",
		str(t("playbooks").get(str(st["playbook"]), {}).get("name", "")), str(t("crews").get(str(st["crew"]), {}).get("name", "")),
		"" if left == 0 else "(place %d more action dots)" % left]


func creator_begin(cr) -> void:
	GameState.set_flag("fitd_crew", str(cr.rs_state.get("crew", "")))


# --- Validation ------------------------------------------------------------------------------

func validate(p: Array) -> void:
	var acts := actions()
	if acts.is_empty():
		p.append("ruleset %s: rules.json has no attributes/actions" % id)
	var ab: Dictionary = GameData.table("abilities")
	var it: Dictionary = GameData.table("items")
	var pbs: Dictionary = t("playbooks")
	for pid in pbs:
		if str(pid).begins_with("_"):
			continue
		for a in pbs[pid].get("dots", {}):
			if not str(a) in acts:
				p.append("%s playbook %s: unknown action '%s'" % [id, pid, a])
		for sid in pbs[pid].get("specials", {}):
			var s: Dictionary = pbs[pid]["specials"][sid]
			if s.has("grants") and not ab.has(str(s["grants"])):
				p.append("%s playbook %s special %s: unknown ability '%s'" % [id, pid, sid, s["grants"]])
			for k in ["bonus_die", "effect_up"]:
				for a in s.get(k, []):
					if not str(a) in acts:
						p.append("%s playbook %s special %s: unknown action '%s'" % [id, pid, sid, a])
	for cid in t("crews"):
		if not str(cid).begins_with("_"):
			for k in ["bonus_die", "effect_up"]:
				for a in t("crews")[cid].get(k, []):
					if not str(a) in acts:
						p.append("%s crew %s: unknown action '%s'" % [id, cid, a])
	for cid in t("clocks"):
		if not str(cid).begins_with("_") and int(t("clocks")[cid].get("size", 0)) not in [4, 6, 8, 10, 12]:
			p.append("%s clock %s: size must be 4, 6, 8, 10 or 12" % [id, cid])
	var clock := str(r().get("combat_clock", ""))
	if clock != "" and not t("clocks").has(clock):
		p.append("%s rules.json: combat_clock '%s' not in clocks.json" % [id, clock])
	for aid in table("abilities"):
		var a = table("abilities")[aid]
		if a is Dictionary and a.has("action") and not str(a["action"]) in acts:
			p.append("%s ability %s: unknown action '%s'" % [id, aid, a["action"]])
	for iid in table("items"):
		var itd = table("items")[iid]
		if itd is Dictionary:
			for k in ["bonus_die", "effect_up"]:
				for a in itd.get("fitd", {}).get(k, []):
					if not str(a) in acts:
						p.append("%s item %s: unknown action '%s'" % [id, iid, a])
	var units := table("units")
	for uid in units:
		var u = units[uid]
		if not u is Dictionary:
			continue
		if u.has("actions"):
			if not pbs.has(str(u.get("playbook", ""))):
				p.append("%s unit %s: unknown playbook '%s'" % [id, uid, u.get("playbook", "")])
			for a in u["actions"]:
				if not str(a) in acts:
					p.append("%s unit %s: unknown action '%s'" % [id, uid, a])
			for s in u.get("specials", []):
				if not pbs.get(str(u.get("playbook", "")), {}).get("specials", {}).has(str(s)):
					p.append("%s unit %s: special '%s' not in its playbook" % [id, uid, s])
		elif not u.has("threat"):
			p.append("%s unit %s: neither a PC (actions) nor a threat" % [id, uid])
	# ids merged into the shared tables must not clash with them
	for tb in GameData.RULESET_TABLES:
		var shared := GameData.raw_table(tb)
		for k in table(tb):
			if not str(k).begins_with("_") and shared.has(k):
				p.append("data/rulesets/%s/%s.json: id '%s' clashes with data/%s.json" % [id, tb, k, tb])
	for pid in pbs:
		if not str(pid).begins_with("_") and not GameData.table("units").has("fitd_" + str(pid)) and id == "fitd":
			p.append("%s playbook %s: no sample character fitd_%s" % [id, pid, pid])
	if it.is_empty():
		p.append("items table empty")
