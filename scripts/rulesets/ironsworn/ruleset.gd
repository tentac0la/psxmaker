@tool
class_name RulesetIronsworn
extends Ruleset
## Ironsworn (Shawn Tomkin, CC BY 4.0), moves/assets/oracles from Datasworn (data/rulesets/ironsworn/datasworn.json).
##
## Resolution: action die (d6) + stat + adds (max 10) against two challenge dice (d10). Beat both = strong hit,
## one = weak hit, neither = miss. Momentum (per character, flags "ironsworn_momentum_<unit>") is burned automatically
## when it would improve the result, then resets. Strong hit +1 momentum, miss -1 (Pay the Price).
## Progress tracks (vows, journeys, threats) are 10 boxes = 40 ticks; progress rolls are boxes vs the challenge dice.
## Meters: health = Unit.hp (0-5), spirit (flag "ironsworn_spirit_<unit>"), supply (shared flag "ironsworn_supply").
##
## TACTICAL LAYER (Ironsworn has no turn order):
## - Combat starts with Enter the Fray: party d6+wits+4, threats d10 (initiative()).
## - A party turn is one move through the shared attack path: attack_roll() makes the Strike action roll
##   (tier strong/weak/miss, momentum burn), final_damage() turns a hit into progress on the threat's track
##   (its hp is ticks; harm x rank ticks, +1 harm on a strong hit). End the Fight is a progress roll on that
##   track (a hit ends the fight; weak or miss costs 2 momentum via the attack_resolved hook).
##   Secure an Advantage gives +1 on the next roll. Heal restores health.
## - A threat turn is a GM move: attack_roll() has the target Clash (best of iron/edge): strong = no harm
##   (a "miss" for the threat), weak = harm - 1, miss = full harm (rank sets the harm). Health 0 = down.
## - Threats can be talked down or avoided in dialogue (Compel, Face Danger) before any of this.

const STATS := ["edge", "heart", "iron", "shadow", "wits"]
const METERS := ["health", "spirit", "supply"]
const DIR := "res://data/rulesets/ironsworn/"

var _ds: Dictionary = {}
var _rules: Dictionary = {}


static func _json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


func ds() -> Dictionary:
	if _ds.is_empty():
		_ds = _json(DIR + "datasworn.json")
	return _ds


func irules() -> Dictionary:
	if _rules.is_empty():
		_rules = _json(DIR + "rules.json")
	return _rules


func display_name() -> String:
	return "Ironsworn"


func class_table() -> Dictionary:   # the three archetypes are the creator's "classes"
	var out := {}
	var units := GameData.content("units")
	for aid in irules().get("archetypes", []):
		var ud: Dictionary = units.get(str(aid), {})
		out[str(aid)] = {"name": ud.get("name", aid), "desc": ud.get("_doc", ""), "stats": ud.get("stats", {}),
			"assets": ud.get("assets", []), "preset": _preset(ud.get("stats", {}))}
	return out


func default_class() -> String:
	return "ironsworn_wayfarer"


func supports_module(_module_id: String) -> bool:
	return false


## Combat bookkeeping that is not part of one roll: a missed or weak End the Fight costs momentum.
func attach(rules_node: Node) -> void:
	rules_node.hook("attack_resolved", _on_attack)


func recalc(u, m: Dictionary) -> void:
	u.max_hp = int(u.base.get("hp", 5)) + int(m.get("hp", 0))
	u.ac = 0


# --- Stats, meters, checks ---------------------------------------------------------------

func stats() -> PackedStringArray:
	return PackedStringArray(STATS + METERS)


## Action-roll moves -> their first stat (the editors list them as checks).
func skills() -> Dictionary:
	var out := {}
	var moves: Dictionary = ds().get("moves", {})
	for mid in moves:
		var m: Dictionary = moves[mid]
		var st: Array = m.get("stats", [])
		if str(m.get("roll_type", "")) == "action_roll" and not st.is_empty():
			out[mid] = str(st[0])
	return out


func check_label(what: String) -> String:
	var m: Dictionary = ds().get("moves", {}).get(what, {})
	return str(m.get("name", what.replace("_", " ").capitalize()))


static func _flag_key(u, meter_id: String) -> String:
	if meter_id == "supply":
		return "ironsworn_supply"
	return "ironsworn_%s_%s" % [meter_id, u.unit_id if u else "none"]


func meter_default(meter_id: String) -> int:
	if meter_id == "momentum":
		return int(irules().get("momentum", {}).get("start", 2))
	return int(irules().get("meters", {}).get(meter_id, 5))


## health / spirit / supply / momentum for a unit (supply is shared).
func meter(u, meter_id: String) -> int:
	if meter_id == "health":
		return int(u.hp) if u else 0
	var gs = _gs()
	if gs == null:
		return meter_default(meter_id)
	return int(gs.flags.get(_flag_key(u, meter_id), meter_default(meter_id)))


func set_meter(u, meter_id: String, value: int) -> void:
	var gs = _gs()
	if meter_id == "health":
		if u and u.alive:
			if value > u.hp:
				u.heal(value - u.hp)
			elif value < u.hp:
				u.take_damage(u.hp - value)
		elif u and value > 0:
			u.revive(value)
		return
	if gs == null:
		return
	var lo := 0
	var hi := 5
	if meter_id == "momentum":
		lo = int(irules().get("momentum", {}).get("min", -6))
		hi = int(irules().get("momentum", {}).get("max", 10))
	gs.set_flag(_flag_key(u, meter_id), clampi(value, lo, hi))


func _gs():
	var ml = Engine.get_main_loop()
	return ml.root.get_node_or_null("GameState") if ml is SceneTree else null


func stat_value(u, st: String) -> int:
	if u == null:
		return 0
	if st in METERS:
		return meter(u, st)
	var s: Dictionary = u.base.get("stats", {})
	return int(s.get(st, 0)) if st in STATS else 0


## +adds from the unit's assets (rules.json asset_adds) for a move or ability id.
func asset_adds(u, what: String) -> int:
	if u == null:
		return 0
	var adds: Dictionary = irules().get("asset_adds", {})
	var n := 0
	for a in u.base.get("assets", []):
		n += int(adds.get(str(a), {}).get(what, 0))
	return n


## The stat a move rolls for this unit: the best of the move's stats (the player picks the approach).
func move_stat(u, what: String) -> String:
	if what in STATS or what in METERS:
		return what
	if what == "clash":
		return "iron" if stat_value(u, "iron") >= stat_value(u, "edge") else "edge"
	var st: Array = ds().get("moves", {}).get(what, {}).get("stats", [])
	var best := ""
	for s in st:
		if best == "" or stat_value(u, str(s)) > stat_value(u, best):
			best = str(s)
	return best


func check_bonus(u, what: String) -> int:
	if u == null:
		return 0
	if "|" in what:   # "move|stat|ability id" from a combat ability
		var parts := what.split("|")
		var prep := 1 if u.all_status_ids().has("ironsworn_prepared") else 0
		return stat_value(u, parts[1]) + asset_adds(u, parts[0]) + asset_adds(u, parts[2]) + prep
	var st := move_stat(u, what)
	var prepared := 1 if u.all_status_ids().has("ironsworn_prepared") else 0
	return (stat_value(u, st) if st != "" else 0) + asset_adds(u, what) + prepared


static func tier_of(score: int, c1: int, c2: int) -> String:
	var beats := int(score > c1) + int(score > c2)
	return "strong" if beats == 2 else ("weak" if beats == 1 else "miss")


const _TIER_RANK := {"miss": 0, "weak": 1, "strong": 2}


## Action roll. `dc` is not used (the challenge dice are the difficulty); advantage/disadvantage = +1/-1 add.
func check(u, what: String, dc: int, advantage := false, disadvantage := false) -> Dictionary:
	var d6 := Dice.roll("1d6")
	var c1 := Dice.roll("1d10")
	var c2 := Dice.roll("1d10")
	var adds := check_bonus(u, what) + (1 if advantage else 0) - (1 if disadvantage else 0)
	var score := mini(d6 + adds, 10)
	var tier := tier_of(score, c1, c2)
	var burned := false
	var party: bool = u != null and u.party_side()
	if party:
		if u.all_status_ids().has("ironsworn_prepared"):
			u.remove_status("ironsworn_prepared")
		var mom := meter(u, "momentum")
		if mom > 0 and _TIER_RANK[tier_of(mom, c1, c2)] > _TIER_RANK[tier]:
			tier = tier_of(mom, c1, c2)
			score = mom
			burned = true
			set_meter(u, "momentum", int(irules().get("momentum", {}).get("reset", 2)))
		if tier == "strong":
			set_meter(u, "momentum", meter(u, "momentum") + 1)
		elif tier == "miss":
			set_meter(u, "momentum", meter(u, "momentum") - 1)
	return {"total": score, "roll": d6, "rolls": [d6, c1, c2], "bonus": adds, "dc": dc, "success": tier != "miss",
		"tier": tier, "branch": "partial" if tier == "weak" else "", "challenge": [c1, c2], "match": c1 == c2, "burned": burned}


## Progress roll: boxes filled (ticks / 4) against the challenge dice. No momentum.
func progress_roll(ticks: int) -> Dictionary:
	var c1 := Dice.roll("1d10")
	var c2 := Dice.roll("1d10")
	var score := clampi(ticks / 4, 0, 10)
	return {"total": score, "challenge": [c1, c2], "tier": tier_of(score, c1, c2)}


func roll_die(_advantage := false, _disadvantage := false) -> Dictionary:
	var d := Dice.roll("1d6")
	return {"roll": d, "rolls": [d]}


## Contested dialogue checks: the other side is one challenge die.
func opposed_roll(_stat_block: Dictionary, _stat: String) -> int:
	return Dice.roll("1d10")


const SAVE_MAP := {"str": "iron", "con": "iron", "dex": "edge", "int": "wits", "wis": "wits", "cha": "heart"}


## Traps and other "saves" become Face Danger with the matching stat.
func saving_throw(u, stat: String, dc: int, advantage := false) -> Dictionary:
	return check(u, str(SAVE_MAP.get(stat, stat)), dc, advantage)


func save_fail_chance(u, stat: String, _dc: int) -> float:
	return 1.0 - hit_chance(check_bonus(u, str(SAVE_MAP.get(stat, stat))), 0, false, false)


func has_partial_results() -> bool:
	return true   # a weak hit goes to the choice's "partial" node


func die_faces() -> int:
	return 6


func dc_text(_dc: int) -> String:
	return "vs 2d10"


func dc_hint() -> String:
	return "Ironsworn checks have no number: the action die + stat + adds beats two d10 (the challenge dice). The dc field is unused."


func roll_text(r: Dictionary) -> String:
	if not r.has("challenge"):
		return super.roll_text(r)
	var ch: Array = r["challenge"]
	return "Action %d %+d = %d%s vs %d / %d%s" % [int(r["roll"]), int(r["bonus"]), int(r["total"]),
		" (momentum burned)" if r.get("burned", false) else "", int(ch[0]), int(ch[1]), " (match)" if r.get("match", false) else ""]


func roll_text_short(r: Dictionary) -> String:
	if not r.has("challenge"):
		return super.roll_text_short(r)
	var ch: Array = r["challenge"]
	return "[%d]%+d=%d vs %d/%d" % [int(r["roll"]), int(r["bonus"]), int(r["total"]), int(ch[0]), int(ch[1])]


func result_text(r: Dictionary) -> String:
	return {"strong": "STRONG HIT", "weak": "WEAK HIT", "miss": "MISS"}.get(str(r.get("tier", "")), super.result_text(r))


# --- Combat ------------------------------------------------------------------------

func rank_of(u) -> Dictionary:
	var ranks: Dictionary = irules().get("ranks", {})
	return ranks.get(str(u.base.get("rank", "dangerous")), {"ticks": 8, "harm": 2})


## Enter the Fray: the party acts first unless a threat out-rolls them.
func initiative(u) -> int:
	if u.party_side():
		return Dice.roll("1d6") + stat_value(u, "wits") + 4
	return Dice.roll("1d10")


func attack_bonus(user, ability: Dictionary) -> int:
	if not user.party_side():
		return 0
	return stat_value(user, str(ability.get("stat", "iron"))) + asset_adds(user, str(ability.get("move", "")))


func defense(_u) -> int:
	return 0


## Chance of at least a weak hit with action die + bonus against two d10s.
func hit_chance(bonus: int, _target_defense: int, adv: bool, dis: bool) -> float:
	var b := bonus + (1 if adv else 0) - (1 if dis else 0)
	var p := 0.0
	for d in range(1, 7):
		var s := mini(d + b, 10)
		var below := clampf((s - 1) / 10.0, 0.0, 1.0)
		p += 1.0 - (1.0 - below) * (1.0 - below)
	return p / 6.0


func crit_extra(_dmg_expr: String) -> int:
	return 0


func effect_dc(_u) -> int:
	return 0


func defense_against(_attacker, _target) -> int:
	return 0


## Party: the move's action roll (Strike: stat + adds vs two d10) or End the Fight (a progress roll on the
## threat's track). Threat: the target Clashes. "hit" = harm gets through; "harm"/"ticks" feed final_damage().
func attack_roll(user, ab: Dictionary, target, _adv: bool, _dis: bool, _bonus: int, _target_defense: int) -> Dictionary:
	var mv := str(ab.get("move", ""))
	if user.party_side() and not target.party_side():
		if mv == "end_the_fight":
			var pr := progress_roll(int(target.max_hp) - int(target.hp))
			var ch: Array = pr["challenge"]
			return {"roll": int(pr["total"]), "total": int(pr["total"]), "hit": pr["tier"] != "miss", "crit": false, "tier": pr["tier"],
				"end_fight": true, "note": "End the Fight, progress vs %d/%d %s" % [int(ch[0]), int(ch[1]), str(pr["tier"]).to_upper()]}
		var r := check(user, "%s|%s|%s" % [mv, str(ab.get("stat", "iron")), str(ab.get("id", ""))], 0)
		var ch2: Array = r["challenge"]
		var tier := str(r["tier"])
		return {"roll": int(r["roll"]), "total": int(r["total"]), "hit": tier != "miss", "crit": false, "tier": tier,
			"harm": int(ab.get("harm", 1)) + (1 if tier == "strong" else 0),
			"note": "%s vs %d/%d %s%s" % [ab.get("name", "Strike"), int(ch2[0]), int(ch2[1]), tier.to_upper(), "" if tier != "miss" else " (-1 momentum)"]}
	var harm := int(rank_of(user).get("harm", 2))
	var r2 := check(target, "clash", 0)
	var t2 := str(r2["tier"])
	var dmg := harm if t2 == "miss" else (maxi(harm - 1, 0) if t2 == "weak" else 0)
	var ch3: Array = r2["challenge"]
	return {"roll": int(r2["roll"]), "total": int(r2["total"]), "hit": dmg > 0, "crit": false, "tier": t2, "dmg": dmg,
		"note": "Clash %d vs %d/%d %s" % [int(r2["total"]), int(ch3[0]), int(ch3[1]), t2.to_upper()]}


## Party hits are progress ticks on the threat (harm x rank ticks; End the Fight finishes it); threat hits are harm.
func final_damage(user, _ability: Dictionary, target, dmg: int, _expr: String, roll: Dictionary) -> int:
	if not roll.has("tier"):
		return dmg   # Heal and other plain effects
	if roll.get("end_fight", false):
		return int(target.hp)
	if user.party_side() and not target.party_side():
		return int(roll.get("harm", 1)) * int(rank_of(target)["ticks"])
	return int(roll.get("dmg", 0))


func _on_attack(ctx: Dictionary) -> void:
	var roll: Dictionary = ctx.get("roll", {})
	if roll.get("end_fight", false) and str(roll.get("tier", "")) != "strong":
		var u = ctx["user"]
		set_meter(u, "momentum", meter(u, "momentum") - 2)
		ctx["combat"].main.hud.post("  ...at a cost: -2 momentum")


# --- Advancement / presentation -------------------------------------------------------

func level_cap() -> int:
	return 1


func xp_for_level(_level: int) -> int:
	return 0


func proficiency(_level: int) -> int:
	return 0


func health_label() -> String:
	return "Health"


func defense_label() -> String:
	return "Rank"


func sheet_lines(u) -> Array:
	if u.base.has("rank"):
		return ["Rank %s   Progress %d/10   Harm %d" % [str(u.base["rank"]).capitalize(), (u.max_hp - u.hp) / 4, int(rank_of(u)["harm"])]]
	var st: Array = []
	for s in STATS:
		st.append("%s %d" % [s.capitalize(), stat_value(u, s)])
	var assets: Array = u.base.get("assets", []).map(func(a): return str(ds().get("assets", {}).get(str(a), {}).get("name", a)))
	return [
		"Health %d/%d   Spirit %d   Supply %d   Momentum %d   Move %.0f m" % [u.hp, u.max_hp, meter(u, "spirit"), meter(u, "supply"), meter(u, "momentum"), u.speed],
		"  ".join(st),
		"Assets: " + ", ".join(assets),
	]


func ui_path(kind: String) -> String:
	if kind == "creator":
		return "res://scenes/character_creator.tscn"
	return ""   # no level-up dialog, no spellbook (the menu hides them)


# --- Character creator (shared creator, array mode) -------------------------------------------
## The shared creator has six slots (STR..CHA); Ironsworn's five stats ride on them (see CREATOR_MAP).
## CON is unused and fixed at 0 by the array.

const CREATOR_MAP := {"iron": "str", "edge": "dex", "wits": "int", "shadow": "wis", "heart": "cha"}


static func _preset(stats: Dictionary) -> Dictionary:
	var out := {"con": 0}
	for k in CREATOR_MAP:
		out[CREATOR_MAP[k]] = int(stats.get(k, 1))
	return out


func creator_scores() -> Dictionary:
	var arr: Array = irules().get("stat_array", [3, 2, 2, 1, 1]).duplicate()
	arr.append(0)
	return {"mode": "array", "array": arr,
		"note": "STR = Iron, DEX = Edge, INT = Wits, WIS = Shadow, CHA = Heart; CON is unused (0). Assign 3, 2, 2, 1, 1. Health, spirit and supply start at 5, momentum at 2."}


func creator_tabs() -> PackedStringArray:
	return PackedStringArray(["Identity", "Picks", "Abilities", "Look"])


func creator_picks_title() -> String:
	return "Assets"


func creator_picks(_cls: String) -> Array:
	var opts: Array = []
	for a in irules().get("creator_assets", []):
		var ad: Dictionary = ds().get("assets", {}).get(str(a), {})
		var abil: Array = ad.get("abilities", [])
		opts.append({"id": str(a), "name": "%s (%s)" % [ad.get("name", a), ad.get("category", "")], "desc": str(abil[0]) if not abil.is_empty() else ""})
	var out: Array = []
	for i in int(irules().get("asset_count", 3)):
		out.append({"id": "asset%d" % (i + 1), "label": "Asset %d" % (i + 1), "options": opts})
	return out


func creator_finish(def: Dictionary, picks: Dictionary) -> void:
	var sc: Dictionary = def.get("stats", {})
	var st := {}
	for k in CREATOR_MAP:
		st[k] = int(sc.get(CREATOR_MAP[k], 1))
	def["stats"] = st
	var assets: Array = []
	for i in int(irules().get("asset_count", 3)):
		var a := str(picks.get("asset%d" % (i + 1), ""))
		if a != "" and a not in assets:
			assets.append(a)
	for a in irules().get("creator_assets", []):   # duplicates or blanks: fill from the list
		if assets.size() >= int(irules().get("asset_count", 3)):
			break
		if str(a) not in assets:
			assets.append(str(a))
	def["assets"] = assets
	var ab: Array = irules().get("core_abilities", []).duplicate()
	for a in assets:
		for x in irules().get("asset_abilities", {}).get(str(a), []):
			if x not in ab:
				ab.append(x)
	def["abilities"] = ab
	def["archetype"] = str(def.get("class", default_class()))
	def["hp"] = 5
	def["ruleset"] = "ironsworn"
	def.erase("ac")


func starting_hp(_c: Dictionary, _scores: Dictionary) -> int:
	return 5


func class_summary(c: Dictionary) -> String:
	return "%s\nDefault stats: %s" % [c.get("name", ""), c.get("stats", {})]


# --- Dialogue events (progress tracks, oracles, meters) ------------------------------------

func track_ticks(track: String) -> int:
	var gs = _gs()
	return int(gs.flags.get("track_" + track, 0)) if gs else 0


## {"type": "ruleset", "do": "swear_vow" | "mark_progress" | "progress_roll" | "oracle" | "meter", ...}
func dialogue_event(ev: Dictionary, party: Array) -> Array:
	var gs = _gs()
	var out: Array = []
	if gs == null:
		return out
	match str(ev.get("do", "")):
		"swear_vow":   # {"vow": "vow_relic", "rank": "dangerous", "name": "..."}
			gs.set_flag("track_" + str(ev["vow"]), 0)
			gs.set_flag("track_%s_rank" % ev["vow"], str(ev.get("rank", "dangerous")))
			out.append("Iron vow sworn: %s (%s)" % [ev.get("name", ev["vow"]), ev.get("rank", "dangerous")])
		"mark_progress":   # {"vow": "...", "times": 1}
			var rank := str(gs.flags.get("track_%s_rank" % ev["vow"], "dangerous"))
			var per := int(irules().get("ranks", {}).get(rank, {}).get("ticks", 8))
			var nt := mini(track_ticks(str(ev["vow"])) + per * int(ev.get("times", 1)), 40)
			gs.set_flag("track_" + str(ev["vow"]), nt)
			out.append("Progress on %s: %d/10" % [ev["vow"], nt / 4])
		"progress_roll":   # {"vow": "...", "move": "fulfill_your_vow"}: sets flag <track>_result
			var pr := progress_roll(track_ticks(str(ev["vow"])))
			var ch: Array = pr["challenge"]
			gs.set_flag(str(ev["vow"]) + "_result", str(pr["tier"]))
			out.append("%s: progress %d vs %d/%d: %s" % [check_label(str(ev.get("move", "fulfill_your_vow"))), int(pr["total"]),
				int(ch[0]), int(ch[1]), str(pr["tier"]).to_upper()])
		"oracle":   # {"tables": ["action_and_theme_action", ...], "flag": "oracle_hint"}
			var parts: Array = []
			for tid in ev.get("tables", []):
				parts.append(roll_oracle(str(tid)))
			var txt := " / ".join(parts)
			if ev.has("flag"):
				gs.set_flag(str(ev["flag"]), txt)
			out.append("Oracle: " + txt)
		"meter":   # {"meter": "supply", "amount": -1, "who": "party" | "leader"}
			if party.is_empty():
				return out
			var who: Array = party if str(ev.get("who", "party")) == "party" else [party[0]]
			var m := str(ev.get("meter", "supply"))
			if m == "supply":
				who = [who[0]]
			for u in who:
				set_meter(u, m, meter(u, m) + int(ev.get("amount", 1)))
			out.append("%s %+d" % [m.capitalize(), int(ev.get("amount", 1))])
	return out


func roll_oracle(table_id: String) -> String:
	var o: Dictionary = ds().get("oracles", {}).get(table_id, {})
	var n := Dice.roll("1d100")
	for row in o.get("rows", []):
		if n >= int(row[0]) and n <= int(row[1]):
			return "%s: %s" % [o.get("name", table_id), row[2]]
	return "%s: -" % o.get("name", table_id)


# --- Validation ------------------------------------------------------------------------

func validate(p: Array) -> void:
	var dsd := ds()
	var r := irules()
	var units := _json(DIR + "units.json")
	var abil := _json(DIR + "abilities.json")
	var stat := _json(DIR + "statuses.json")
	if dsd.get("moves", {}).is_empty() or dsd.get("assets", {}).is_empty():
		p.append("ironsworn: datasworn.json missing or empty (run tools/datasworn_import.py)")
	for k in ["units.json", "abilities.json", "items.json", "statuses.json", "rules.json"]:
		if not FileAccess.file_exists(DIR + k):
			p.append("ironsworn: %s%s is missing" % [DIR, k])
	var assets: Dictionary = dsd.get("assets", {})
	var moves: Dictionary = dsd.get("moves", {})
	for a in r.get("asset_adds", {}):
		if not assets.has(str(a)):
			p.append("ironsworn rules.json asset_adds: '%s' is not a Datasworn asset" % a)
		for m in r["asset_adds"][a]:
			if not moves.has(str(m)) and not abil.has(str(m)) and str(m) != "clash":
				p.append("ironsworn rules.json asset_adds %s: '%s' is neither a move nor an ability" % [a, m])
	for a in r.get("asset_abilities", {}):
		if not assets.has(str(a)):
			p.append("ironsworn rules.json asset_abilities: '%s' is not a Datasworn asset" % a)
		for x in r["asset_abilities"][a]:
			if not abil.has(str(x)):
				p.append("ironsworn rules.json asset_abilities %s: unknown ability '%s'" % [a, x])
	for a in r.get("creator_assets", []):
		if not assets.has(str(a)):
			p.append("ironsworn rules.json creator_assets: '%s' is not a Datasworn asset" % a)
	for x in r.get("core_abilities", []):
		if not abil.has(str(x)):
			p.append("ironsworn rules.json core_abilities: unknown ability '%s'" % x)
	var want: Array = r.get("stat_array", []).map(func(v): return int(v))
	want.sort()
	for aid in r.get("archetypes", []):
		if not units.has(str(aid)):
			p.append("ironsworn rules.json archetypes: '%s' not in units.json overlay" % aid)
	for uid in units:
		if str(uid).begins_with("_"):
			continue
		var u: Dictionary = units[uid]
		for x in u.get("abilities", []):
			if not abil.has(str(x)):
				p.append("ironsworn unit %s: unknown ability '%s'" % [uid, x])
		if u.has("rank") and not r.get("ranks", {}).has(str(u["rank"])):
			p.append("ironsworn unit %s: unknown rank '%s'" % [uid, u["rank"]])
		if u.has("archetype"):
			var vals: Array = []
			for s in STATS:
				vals.append(int(u.get("stats", {}).get(s, -99)))
			vals.sort()
			if vals != want:
				p.append("ironsworn unit %s: stats are not the %s spread" % [uid, want])
			for a in u.get("assets", []):
				if not assets.has(str(a)):
					p.append("ironsworn unit %s: asset '%s' not in datasworn.json" % [uid, a])
	for aid in abil:
		if str(aid).begins_with("_"):
			continue
		var ad: Dictionary = abil[aid]
		var mv := str(ad.get("move", ""))
		if mv != "" and mv not in ["end_the_fight", "threat"] and not moves.has(mv):
			p.append("ironsworn ability %s: move '%s' not in datasworn.json" % [aid, mv])
		if ad.get("effects", {}).has("status") and not stat.has(str(ad["effects"]["status"])):
			p.append("ironsworn ability %s: unknown status '%s'" % [aid, ad["effects"]["status"]])
