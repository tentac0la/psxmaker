@tool
class_name CustomFitdCore
extends Ruleset
## The custom ruleset's `resolution.family: "fitd"` (docs/system_format.md, "Forged in the Dark"): the Blades in the
## Dark SRD engine (CC BY 3.0; see data/systems/fitd/LICENSE.md) that was scripts/rulesets/fitd_core.
## Hack-neutral: every number and list comes from system.json's `fitd` section (rules, playbooks, crews, clocks)
## plus the system's own units/abilities/items/statuses. RulesetCustom hands every rule method to this object
## while the active system uses that family (it extends Ruleset only to keep the interface defaults); a
## crime/heist hack is a new data/systems/<id>/ folder with family "fitd", no code.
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
##   - Mapping onto the shared combat: attack_roll() is the action roll (it also spends assist/push stress),
##     final_damage() turns the result into clock ticks on the threat (or, for a threat's turn, the harm that
##     the PC resists), and the attack_resolved hook adds the consequence of a partial or bad result.
##   - Desperate rolls mark attribute XP; dialogue events mark playbook XP triggers.

const POSITIONS := ["controlled", "risky", "desperate"]
const EFFECTS := ["zero", "limited", "standard", "great", "extreme"]

var _rules_cache: Dictionary = {}
var _tables: Dictionary = {}
var _combat = null   # the running Combat (cached from the round_start hook; position and assists need the map)
var owner_rs = null   # the RulesetCustom that owns this (null: standalone, reads data/systems/<id>/ itself)


func _init(owner = null, sid := "fitd") -> void:
	owner_rs = owner
	id = sid


## The fitd rules of the running custom ruleset (the creator, tests), else a fresh one on system "fitd".
static func find() -> CustomFitdCore:
	var ml = Engine.get_main_loop()
	var rn = ml.root.get_node_or_null("Rules") if ml is SceneTree else null
	var cr = rn.ruleset if rn != null else null
	if cr is RulesetCustom and cr.family() == "fitd":
		return cr._fd
	return CustomFitdCore.new(null, "fitd")


func _system() -> Dictionary:
	if owner_rs != null:
		return owner_rs.sys()
	return GameData.table("systems/%s/system" % id)


## The hack's tables: system.json `fitd.<name>` (rules, playbooks, crews, clocks); the content files
## (units, abilities, items, statuses) are data/systems/<id>/<name>.json.
func rule_table(table_name: String) -> Dictionary:
	if table_name in ["units", "abilities", "items", "statuses"]:
		return GameData.table("systems/%s/%s" % [id, table_name])
	var v = _system().get("fitd", {}).get(table_name, {})
	return v if v is Dictionary else {}


func display_name() -> String:
	return str(_system().get("meta", {}).get("name", "Forged in the Dark"))


func tables() -> PackedStringArray:
	return PackedStringArray()   # shared 5e tables are not used; own data via rule_table()


func supports_module(_module_id: String) -> bool:
	return false   # the 5e modules (shove, clash, reactions...) don't apply


func _gs():
	var ml = Engine.get_main_loop()
	return ml.root.get_node_or_null("GameState") if ml is SceneTree else null


func _flag(key: String, default_value = 0):
	var gs = _gs()
	return gs.flags.get(key, default_value) if gs else default_value


## Playbooks are the ruleset's classes (unit "class" = playbook id, which is also its sample character's id).
func class_table() -> Dictionary:
	var out := {}
	var pb: Dictionary = t("playbooks")
	for k in pb:
		if not str(k).begins_with("_"):
			out[k] = pb[k]
	return out


func default_class() -> String:
	var ids: Array = class_table().keys()
	return str(ids[0]) if not ids.is_empty() else ""


func r() -> Dictionary:
	if _rules_cache.is_empty():
		_rules_cache = rule_table("rules")
	return _rules_cache


func t(name: String) -> Dictionary:
	if not _tables.has(name):
		_tables[name] = rule_table(name)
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


func playbook_of(u) -> Dictionary:
	return t("playbooks").get(str(u.cls), {})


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
	return dots(u, what) + bonus_dice(u, what) - harm_penalty(u) + (CustomEffects.bonus(owner_rs, u, what) if owner_rs else 0)


# --- Specials, crew and gear: data-driven effects -------------------------------------------

## Every effect block that applies to a PC: its specials, its gear's "fitd", the crew type.
func effect_sources(u) -> Array:
	var out: Array = []
	var pb: Dictionary = playbook_of(u)
	for sid in specials_of(u):
		out.append(pb.get("specials", {}).get(sid, {}))
	for slot in u.equipment:
		var it: Dictionary = _item(str(u.equipment[slot]))
		if it.has("fitd"):
			out.append(it["fitd"])
	if u.faction == "party":
		out.append(t("crews").get(str(_flag("fitd_crew", "")), {}))
	return out


func _item(id: String) -> Dictionary:
	var gs = _gs()
	return gs.item(id) if gs else GameData.content("items").get(id, {})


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
## Result keeps the shared keys (total/roll/rolls/bonus/success/dc) plus tier, position and the dialogue
## branch ("partial" / "critical"; a bad result is a plain failure).
func check(u, what: String, dc: int, advantage := false, _disadvantage := false) -> Dictionary:
	var pool: int = check_bonus(u, what) + (1 if advantage else 0)
	if int(_flag("fitd_bargain", 0)) > 0 and is_pc(u):   # a devil's bargain taken: +1d on this roll
		pool += 1
		_gs().set_flag("fitd_bargain", 0)
	var p := roll_pool(pool)
	var branch := ""
	if p["tier"] == "partial" or p["tier"] == "critical":
		branch = p["tier"]
	return {"total": p["highest"], "roll": p["highest"], "rolls": p["dice"], "bonus": pool, "dc": dc,
		"success": p["tier"] != "bad", "tier": p["tier"], "position": position_for_dc(dc), "action": what, "branch": branch}


func has_partial_results() -> bool:
	return true


## Contested: the other side's tier sets the position ("dc" 8 / 13 / 18).
func opposed_roll(stat_block: Dictionary, _stat: String) -> int:
	return 3 + 5 * clampi(int(stat_block.get("tier", 1)) + randi_range(0, 1), 1, 3)


func saving_throw(u, stat: String, dc: int, advantage := false) -> Dictionary:
	var attr := stat if stat in stats() else str(r().get("resist_attribute", "prowess"))
	return check(u, attr, dc, advantage)


func stat_save(u, stat: String, dc: int) -> bool:
	return bool(saving_throw(u, stat, dc)["success"])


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

## Tick a progress clock (flag clock_<id>). Returns the log line; a full clock sets its on_full flags.
func tick_clock(id: String, n: int, main = null) -> String:
	var c: Dictionary = t("clocks").get(id, {})
	var gs = _gs()
	if c.is_empty() or gs == null:
		return ""
	var size: int = int(c.get("size", 4))
	var before: int = int(gs.flags.get("clock_" + id, 0))
	var now := clampi(before + n, 0, size)
	gs.set_flag("clock_" + id, now)
	if now >= size and before < size:
		for k in c.get("on_full", {}):
			gs.set_flag(str(k), c["on_full"][k])
	var line := "Clock %s: %d/%d" % [str(c.get("name", id)), now, size]
	_post(main, line)
	return line


## Mark XP on a track ("playbook" or an attribute). A full track gives a new special ability or an action dot.
## Returns log lines (also posted when `main` is given).
func mark_xp(u, track: String, n := 1, main = null) -> Array:
	var out: Array = []
	var xp: Dictionary = u.rs.get("xp", {})
	xp[track] = int(xp.get(track, 0)) + n
	u.rs["xp"] = xp
	var cap: int = int(r().get("playbook_xp" if track == "playbook" else "attribute_xp", 6))
	if int(xp[track]) < cap:
		return out
	xp[track] = int(xp[track]) - cap
	if track == "playbook":   # a new special ability: the next one the playbook offers
		var pb: Dictionary = playbook_of(u)
		for sid in pb.get("specials", {}):
			if sid not in specials_of(u):
				var sp: Array = u.rs.get("specials", [])
				sp.append(sid)
				u.rs["specials"] = sp
				out.append("%s learns %s" % [u.display_name, pb["specials"][sid].get("name", sid)])
				u.recalc_stats()
				break
	else:   # an action dot in that attribute: the lowest-rated action
		var best := ""
		for act in attributes().get(track, []):
			if best == "" or dots(u, str(act)) < dots(u, best):
				best = str(act)
		if best != "":
			var d: Dictionary = u.rs.get("dots", {})
			d[best] = int(d.get(best, 0)) + 1
			u.rs["dots"] = d
			out.append("%s gains a dot in %s" % [u.display_name, best.capitalize()])
	for line in out:
		_post(main, str(line))
	return out


# --- Combat --------------------------------------------------------------------------------
# A PC's turn is one action roll (attack_roll), the result sets ticks on the threat's clock (final_damage),
# and a partial or bad result brings a consequence (attack_resolved hook). A threat's turn is a GM move:
# it inflicts harm on the target, no roll (attack_roll flags it, final_damage applies it).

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


func position(user, ability: Dictionary) -> String:
	var i := POSITIONS.find(str(_flag("fitd_position", "risky")))
	if i < 0:
		i = 1
	if _combat == null or not is_instance_valid(_combat):
		return POSITIONS[i]
	var near := 0
	var close := 0
	for o in _combat.opponents_of(user):
		var d: float = MoveRules.flat_dist(o.global_position, user.global_position)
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


func _hud_post(line: String) -> void:
	if _combat != null and is_instance_valid(_combat) and line != "":
		_combat.main.hud.post(line)


func attack_roll(user, ability: Dictionary, target, _adv: bool, _dis: bool, bonus: int, _target_defense: int) -> Dictionary:
	if not is_pc(user):   # a threat's turn: a GM move, no roll; the harm level rides on the result
		var lvl: int = int(ability.get("harm", user.base.get("threat", {}).get("harm", 1)))
		return {"roll": lvl, "total": lvl, "hit": true, "crit": false, "tier": "gm", "harm": lvl,
			"note": "GM move, %s harm" % harm_name(lvl)}
	var action := str(ability.get("action", "skirmish"))
	var pos := position(user, ability)
	var pool := bonus
	var notes: Array = []
	if _combat != null and is_instance_valid(_combat):
		for o in _combat.allies_of(user):   # assist: an ally next to the target adds 1d for 1 stress
			if o != user and is_pc(o) and MoveRules.flat_dist(o.global_position, target.global_position) <= 1.8 \
					and stress(o) + int(r().get("assist_stress", 1)) < stress_max(o):
				add_stress(o, int(r().get("assist_stress", 1)), _combat.main)
				pool += 1
				notes.append("%s assists" % o.display_name)
				break
	if pos == "desperate" and stress(user) + int(r().get("push_stress", 2)) < stress_max(user) - 2:
		add_stress(user, int(r().get("push_stress", 2)), _combat.main if _combat != null else null)   # push yourself
		pool += 1
		notes.append("pushes")
	var p := roll_pool(pool)
	var tier: String = p["tier"]
	var eff := effect_level(user, ability, target, action) + (1 if tier == "critical" else 0)
	var eff_name: String = EFFECTS[clampi(eff, 0, 4)]
	var ticks: int = int(r().get("effect_ticks", {}).get(eff_name, eff))
	if pos == "desperate":
		mark_xp(user, attribute_of(action), 1, _combat.main if _combat != null else null)
	return {"roll": p["highest"], "total": p["highest"], "hit": tier != "bad", "crit": tier == "critical", "tier": tier,
		"position": pos, "effect": eff_name, "ticks": ticks, "dice": p["dice"],
		"note": "%s %dd %s %s, %s/%s%s" % [action.capitalize(), pool, p["dice"], tier.to_upper(), pos, eff_name,
			(" [" + ", ".join(notes) + "]") if not notes.is_empty() else ""]}


## PC: the clock ticks the effect earned. Threat: the harm lands on the PC here (armor, resistance, harm boxes)
## and no hit points are removed; against a non-PC it is plain damage of the harm level.
func final_damage(user, ability: Dictionary, target, dmg: int, _dmg_expr: String, roll: Dictionary) -> int:
	if is_pc(user):
		if ability.get("no_harm", false):
			return 0
		return int(roll.get("ticks", dmg)) if roll.has("ticks") else maxi(dmg, 0)
	var lvl: int = int(roll.get("harm", ability.get("harm", 1)))
	if not is_pc(target):
		return lvl
	var main = _combat.main if _combat != null and is_instance_valid(_combat) else null
	_hud_post(suffer_harm(target, lvl, str(ability.get("name", "an attack")), str(ability.get("resist", r().get("resist_attribute", "prowess"))), main))
	return 0


## After the roll: feeding, the alarm clock on a bad result, and the consequence of a partial or bad result.
func _on_attack(ctx: Dictionary) -> void:
	var user = ctx["user"]
	var target = ctx["target"]
	var roll: Dictionary = ctx.get("roll", {})
	if not is_pc(user) or not roll.has("tier"):
		return
	var tier := str(roll["tier"])
	var ab: Dictionary = ctx["ability"]
	var main = ctx["combat"].main
	if tier != "bad" and ab.get("fitd_feed", false):
		_feed(user, main)
	if tier == "bad":
		var clock := str(r().get("combat_clock", ""))
		if clock != "":
			tick_clock(clock, 1, main)
	if tier in ["partial", "bad"] and is_instance_valid(target) and target.alive and target.faction not in ["neutral"]:
		var lvl: int = int(r().get("consequence", {}).get(str(roll.get("position", "risky")), {}).get(tier, 1))
		if lvl > 0:
			main.hud.post("  Consequence: %s strikes back" % target.display_name)
			main.hud.post(suffer_harm(user, lvl, "wounded by " + target.display_name, str(r().get("resist_attribute", "prowess")), main))


func _feed(u, main) -> void:
	var h := harm_of(u)
	for lv in ["1", "2", "3"]:
		if not h[lv].is_empty():
			h[lv].pop_back()
			break
	add_stress(u, -2, main)
	sync_hp(u)
	_post(main, "  %s feeds: harm eases, stress -2" % u.display_name)


func crit_extra(_dmg_expr: String) -> int:
	return 0


func effect_dc(_u) -> int:
	return 0


## Health is the harm boxes (PCs) or the clock (threats); defense does not exist (armor is a special).
func recalc(u, m: Dictionary) -> void:
	if is_pc(u):
		var rows: Dictionary = r().get("harm_rows", {"1": 2, "2": 2, "3": 1})
		var n := 0
		for k in rows:
			n += int(rows[k])
		u.max_hp = n
	else:
		u.max_hp = int(u.base.get("hp", 4)) + int(m.get("hp", 0))
	u.ac = 0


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

func attach(rules_node: Node) -> void:
	rules_node.hook("unit_abilities", _on_unit_abilities)
	rules_node.hook("round_start", _on_round_start)
	rules_node.hook("attack_resolved", _on_attack)


func _on_unit_abilities(ctx: Dictionary) -> void:
	var u = ctx["unit"]
	if not is_pc(u):
		return
	var pb: Dictionary = playbook_of(u)
	for sid in specials_of(u):
		var g := str(pb.get("specials", {}).get(sid, {}).get("grants", ""))
		if g != "" and g not in ctx["abilities"]:
			ctx["abilities"].append(g)


func _on_round_start(ctx: Dictionary) -> void:
	var combat = ctx["combat"]
	_combat = combat
	for u in combat.order:
		if u.alive and u.status_value("fitd_clear_stress") != null:
			add_stress(u, -int(u.status_value("fitd_clear_stress")), combat.main)
			u.remove_status("fitd_vitae")


## The events a dialogue node may fire: {"type": "ruleset", "do": <one of these>, ...}.
const EVENTS := ["clock", "xp", "stress", "downtime", "crew", "engagement", "bargain"]


func dialogue_event(ev: Dictionary, party: Array) -> Array:
	var pcs: Array = party.filter(func(u): return is_pc(u))
	var out: Array = []
	var gs = _gs()
	match str(ev.get("do", "")):
		"clock":   # {"do": "clock", "clock": "dawn", "ticks": 1}
			out.append(tick_clock(str(ev.get("clock", "")), int(ev.get("ticks", 1))))
		"xp":   # {"do": "xp", "trigger": "playbook"|"beliefs"|"vice", "amount": 1}: playbook XP for the crew
			for u in pcs:
				out.append_array(mark_xp(u, "playbook", int(ev.get("amount", 1))))
			out.append("XP: " + str(r().get("xp_triggers", {}).get(str(ev.get("trigger", "")), "")))
		"stress":   # {"do": "stress", "amount": 1}
			for u in pcs:
				add_stress(u, int(ev.get("amount", 1)))
			out.append("The crew feels the strain (stress %+d)." % int(ev.get("amount", 1)))
		"downtime":
			for u in pcs:
				on_long_rest(u)
			out.append("Downtime: vices indulged, harm eases.")
		"crew":   # {"do": "crew", "rep": 2, "heat": 1, "coin": 2, "xp": 1}
			if gs:
				for k in ["rep", "heat", "coin", "xp"]:
					if ev.has(k):
						gs.add_flag("fitd_crew_" + k if k in ["rep", "xp"] else "fitd_" + k, int(ev[k]))
			out.append("Crew: rep %d, heat %d, coin %d" % [int(_flag("fitd_crew_rep")), int(_flag("fitd_heat")), int(_flag("fitd_coin"))])
		"bargain":   # {"do": "bargain", "clock": "alarm", "ticks": 1, "stress": 0, "text": "..."}: the GM's devil's
			# bargain, accepted: +1d on the next action roll, paid now (a clock ticks and/or the crew takes stress)
			if gs:
				gs.set_flag("fitd_bargain", 1)
			if str(ev.get("clock", "")) != "":
				out.append(tick_clock(str(ev["clock"]), int(ev.get("ticks", 1))))
			for u in pcs:
				if int(ev.get("stress", 0)) > 0:
					add_stress(u, int(ev["stress"]))
			out.append("Devil's bargain: %s (+1d on the next roll)" % str(ev.get("text", "you take the deal")))
		"engagement":   # {"do": "engagement", "bonus": n, "bonus_if": "flag"}: 1d + bonuses -> the score's starting position
			var n: int = 1 + int(ev.get("bonus", 0))
			if gs and ev.has("bonus_if") and gs.check(str(ev["bonus_if"])):
				n += 1
			var p := roll_pool(n)
			var pos := "desperate" if p["tier"] == "bad" else ("risky" if p["tier"] == "partial" else "controlled")
			if gs:
				gs.set_flag("fitd_position", pos)
			out.append("Engagement roll %dd %s: %s, you start in a %s position" % [n, p["dice"], str(p["tier"]).to_upper(), pos])
	return out


func _post(main, line: String) -> void:
	if line == "":
		return
	if main != null:
		main.hud.post(line)
	elif _combat != null and is_instance_valid(_combat):
		_combat.main.hud.post(line)


# --- Dialogue check display ---------------------------------------------------------------

func check_label(what: String) -> String:
	return what.capitalize()


func die_faces() -> int:
	return 6


## The position a dialogue "dc" stands for (the number is the editor's, the table is rules.json dc_position).
func dc_text(dc: int) -> String:
	return position_for_dc(dc)


func dc_hint() -> String:
	var dp: Dictionary = r().get("dc_position", {})
	return "Position: %d or less controlled, %d or less risky, above that desperate" % [int(dp.get("controlled_max", 10)), int(dp.get("risky_max", 15))]


func bonus_text(bonus: int) -> String:
	return "%dd" % maxi(bonus, 0)


func roll_text(res: Dictionary) -> String:
	return "%dd %s -> %d" % [int(res["bonus"]), res["rolls"], int(res["roll"])]


func roll_text_short(res: Dictionary) -> String:
	return "%s -> %d" % [res["rolls"], int(res["roll"])]


func result_text(res: Dictionary) -> String:
	return {"critical": "CRITICAL", "full": "FULL SUCCESS", "partial": "PARTIAL (success with a cost)", "bad": "BAD OUTCOME"}.get(str(res.get("tier", "")), "")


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
			int(th.get("scale", 0)), int(th.get("armor", 0))]]
	var pb: Dictionary = playbook_of(u)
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
	var weight := 0
	for slot in u.equipment:
		weight += int(_item(str(u.equipment[slot])).get("load", 0))
	out.append("Specials: %s   Playbook xp %d   Vice: %s   Load %d" % [", ".join(sp), int(u.rs.get("xp", {}).get("playbook", 0)), str(u.base.get("vice", "")), weight])
	var crew: Dictionary = t("crews").get(str(_flag("fitd_crew", "")), {})
	var clocks: Array = []
	for cid in t("clocks"):
		if not str(cid).begins_with("_") and _gs().flags.has("clock_" + str(cid)):
			clocks.append("%s %d/%d" % [t("clocks")[cid].get("name", cid), int(_flag("clock_" + str(cid))), int(t("clocks")[cid].get("size", 4))])
	out.append("Crew: %s (rep %d, heat %d, coin %d)   Clocks: %s" % [str(crew.get("name", "-")), int(_flag("fitd_crew_rep")),
		int(_flag("fitd_heat")), int(_flag("fitd_coin")), ", ".join(clocks) if not clocks.is_empty() else "-"])
	return out




func ui_path(kind: String) -> String:
	return "res://scenes/fitd_creator.tscn" if kind == "creator" else ""


# --- Creator support (the form is scripts/rulesets/custom/fitd_creator.gd) --------------------------------

## The starting character for a playbook: its sample unit with the player's action dots, special, vice and crew.
func build_character(char_name: String, playbook: String, dots_set: Dictionary, special: String, vice: String) -> Dictionary:
	var sample: Dictionary = GameData.content("units").get(playbook, {}).duplicate(true)
	sample.erase("sprite")
	sample["name"] = char_name if char_name != "" else "Hero"
	sample["actions"] = dots_set.duplicate()
	sample["specials"] = [special] if special != "" else []
	sample["vice"] = vice
	return sample


## Action dots a character starts with: the playbook's own, which creation can raise (max per action, total).
func creation_dots_used(dots_set: Dictionary) -> int:
	var n := 0
	for k in dots_set:
		n += int(dots_set[k])
	return n


func vices() -> Array:
	return r().get("vices", ["hunger", "pleasure", "obligation", "stupor", "faith"])


# --- Validation ------------------------------------------------------------------------------

func validate(p: Array) -> void:
	var acts := actions()
	var w := "data/systems/%s/system.json" % id
	for sec in ["rules", "playbooks", "crews", "clocks"]:
		if not _system().get("fitd", {}).get(sec, null) is Dictionary:
			p.append("%s: fitd.%s must be an object" % [w, sec])
	var ab := GameData.content("abilities")
	var it := GameData.content("items")
	var un := GameData.content("units")
	if acts.is_empty():
		p.append("ruleset %s: system.json fitd.rules has no attributes/actions" % id)
	var pbs: Dictionary = class_table()
	for pid in pbs:
		if not un.has(pid):
			p.append("%s playbook %s: no sample character (unit '%s')" % [id, pid, pid])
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
		p.append("%s rules.json: combat_clock '%s' not in fitd.clocks" % [id, clock])
	for tb in ["units", "abilities", "items", "statuses"]:   # this system's own content files (prefixes: RulesetCustom.validate)
		var own := rule_table(tb)
		for k in own:
			if str(k).begins_with("_"):
				continue
			var d = own[k]
			if tb == "abilities" and d is Dictionary and d.has("action") and not str(d["action"]) in acts:
				p.append("%s ability %s: unknown action '%s'" % [id, k, d["action"]])
			if tb == "items" and d is Dictionary:
				for kk in ["bonus_die", "effect_up"]:
					for a in d.get("fitd", {}).get(kk, []):
						if not str(a) in acts:
							p.append("%s item %s: unknown action '%s'" % [id, k, a])
			if tb == "units" and d is Dictionary:
				if d.has("actions"):
					if not pbs.has(str(d.get("class", ""))):
						p.append("%s unit %s: unknown playbook '%s'" % [id, k, d.get("class", "")])
					for a in d["actions"]:
						if not str(a) in acts:
							p.append("%s unit %s: unknown action '%s'" % [id, k, a])
					for sp in d.get("specials", []):
						if not pbs.get(str(d.get("class", "")), {}).get("specials", {}).has(str(sp)):
							p.append("%s unit %s: special '%s' not in its playbook" % [id, k, sp])
					for slot in d.get("equipment", {}):
						if not it.has(str(d["equipment"][slot])):
							p.append("%s unit %s: unknown item '%s'" % [id, k, d["equipment"][slot]])
					for a in d.get("abilities", []):
						if not ab.has(str(a)):
							p.append("%s unit %s: unknown ability '%s'" % [id, k, a])
				elif not d.has("threat") and not d.get("npc", false):
					p.append("%s unit %s: neither a PC (actions), a threat nor an npc" % [id, k])
				else:
					for a in d.get("abilities", []):
						if not ab.has(str(a)):
							p.append("%s unit %s: unknown ability '%s'" % [id, k, a])
	# dialogue files written for this ruleset: their events and check ids
	for f in GameData.file_ids("res://data/dialogue", "json"):
		var dd := GameData.table("dialogue/" + f)
		if str(dd.get("system", "")) != id:   # dialogues of this system say "ruleset": "custom", "system": "<id>"
			continue
		for n in dd.get("nodes", {}):
			var node: Dictionary = dd["nodes"][n]
			var ev = node.get("event", {})
			if ev is Dictionary and str(ev.get("type", "")) == "ruleset":
				if not str(ev.get("do", "")) in EVENTS:
					p.append("dialogue %s/%s: %s event do '%s' unknown (%s)" % [f, n, id, ev.get("do", ""), EVENTS])
				if str(ev.get("do", "")) == "clock" and not t("clocks").has(str(ev.get("clock", ""))):
					p.append("dialogue %s/%s: clock '%s' not in fitd.clocks" % [f, n, ev.get("clock", "")])
			for ch in node.get("choices", []):
				if ch.has("check") and not is_check_id(str(ch["check"].get("skill", ""))):
					p.append("dialogue %s/%s: '%s' is not an action or attribute of %s" % [f, n, ch["check"].get("skill", ""), id])
	# adventures that run on this ruleset: a crew type that exists
	var advs := GameData.table("adventures")
	for aid in advs:
		if advs[aid] is Dictionary and str(advs[aid].get("system", "")) == id:
			var crew := str(advs[aid].get("flags", {}).get("fitd_crew", ""))
			if crew != "" and not t("crews").has(crew):
				p.append("adventures.json %s: crew '%s' not in fitd.crews" % [aid, crew])
