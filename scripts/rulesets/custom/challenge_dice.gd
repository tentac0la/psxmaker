@tool
class_name CustomChallengeDice
extends RefCounted
## The custom ruleset's `resolution.family: "challenge"` (docs/system_format.md, "Action and challenge dice"):
## Ironsworn-style action rolls. RulesetCustom hands the roll, combat and progress-track rules to this object
## while the active system uses that family; stats, skills (moves), classes, lists, resources and the creator
## stay the custom ruleset's own.
##
## Action roll: one action die (challenge.action_die) + the move's best stat + adds (asset `adds`, +1 while the
## challenge.prepared_status is on), capped at score_cap, against challenge_dice dice of challenge_die faces.
## Beat both = strong hit (result "success"), one = weak hit ("partial"), neither = miss ("fail").
## Momentum (the resource named by challenge.momentum): burned automatically when it would beat more challenge
## dice than the score, then reset to momentum_reset; +momentum_on_strong on a strong hit, +momentum_on_miss on a miss.
## Progress tracks: track_boxes boxes of ticks_per_box ticks in flags "<tracker_flag_prefix><id>" (default "track_");
## a progress roll is the filled boxes against the challenge dice, no momentum.
## Combat: party moves roll the ability's "move"/"stat"; a hit marks harm x rank ticks on the threat (its hp is its
## progress track; +1 harm on a strong hit). The end_fight_move is a progress roll on that track (a hit ends the
## fight, a weak hit or miss costs end_fight_cost momentum). Threats: the target Clashes with its best clash_stats
## (strong = no harm, weak = harm - 1, miss = full harm; harm from the threat's rank).

const TIER := {"success": 2, "partial": 1, "fail": 0}
const TIER_WORD := {"success": "strong", "partial": "weak", "fail": "miss"}

var r   # the RulesetCustom that owns this


func _init(owner) -> void:
	r = owner


func cfg() -> Dictionary:
	var v = r.sys().get("challenge", {})
	return v if v is Dictionary else {}


func _i(key: String, d: int) -> int:
	return int(cfg().get(key, d))


func action_die() -> int:
	return maxi(_i("action_die", 6), 2)


func challenge_die() -> int:
	return maxi(_i("challenge_die", 10), 2)


func score_cap() -> int:
	return _i("score_cap", 10)


func _gs():
	return r._gs()


# --- Ranks, adds, stats ------------------------------------------------------------------------------

func rank(id: String) -> Dictionary:
	for x in cfg().get("ranks", []):
		if x is Dictionary and str(x.get("id", "")) == id:
			return x
	return {"id": id, "ticks": 8, "harm": 2}


func rank_of(u) -> Dictionary:
	return rank(str(u.base.get("rank", cfg().get("default_rank", "dangerous"))))


## The unit's assets: its units.json "assets" plus creator/level-up picks (Unit.rs["picks"]).
func assets_of(u) -> Array:
	var out: Array = []
	for a in u.base.get("assets", []):
		out.append(str(a))
	var rp = u.rs.get("picks", [])
	if not rp is Array:
		rp = u.base.get("rs", {}).get("picks", []) if u.base.get("rs", {}) is Dictionary else []
	for a in rp:
		if not str(a) in out:
			out.append(str(a))
	return out


## +adds from the unit's assets (list entries' "adds": {move or ability id: n}).
## An "adds" key may name the move ("strike") or the ability ("ironsworn_strike"); either counts once.
func adds(u, what: String, ability_id := "") -> int:
	if u == null or (what == "" and ability_id == ""):
		return 0
	var lid := str(cfg().get("asset_list", "assets"))
	var keys: Array = [what, r.system_id() + "_" + what, ability_id]
	var n := 0
	for a in assets_of(u):
		var ad = r.list_entry(lid, a).get("adds", {})
		if ad is Dictionary:
			for k in keys:
				if k != "" and k != r.system_id() + "_" and ad.has(k):
					n += int(ad[k])
					break
	return n


func _skill(what: String) -> Dictionary:
	return r._find("skills", what)


## The stat a move rolls: the best of the skill's "stats" (else its "stat"); a stat id rolls itself.
func move_stat(u, what: String) -> String:
	if what in r.stats():
		return what
	if what == str(cfg().get("clash_check", "clash")):
		var best := ""
		for s in cfg().get("clash_stats", ["iron", "edge"]):
			if best == "" or r.stat_value(u, str(s)) > r.stat_value(u, best):
				best = str(s)
		return best
	var sk := _skill(what)
	var st: Array = sk.get("stats", [])
	if st.is_empty() and str(sk.get("stat", "")) != "":
		st = [sk["stat"]]
	var best2 := ""
	for s in st:
		if best2 == "" or _value(u, str(s)) > _value(u, best2):
			best2 = str(s)
	return best2


## A stat's value, or a meter's (Make Camp rolls +supply).
func _value(u, id: String) -> int:
	if id == "":
		return 0
	if not r._find("resources", id).is_empty():
		return int(u.hp) if str(r._find("resources", id).get("role", "")) == "hp" else r.meter(u, id)
	return r.stat_value(u, id)


func _prepared(u) -> int:
	var ps := str(cfg().get("prepared_status", ""))
	return 1 if ps != "" and u.all_status_ids().has(ps) else 0


## "move|stat|ability id" (combat) or a move / stat id.
func check_bonus(u, what: String) -> int:
	if u == null:
		return 0
	if "|" in what:
		var parts := what.split("|")
		return _value(u, parts[1]) + adds(u, parts[0]) + adds(u, parts[2]) + _prepared(u) + CustomEffects.bonus(r, u, what)
	var st := move_stat(u, what)
	return _value(u, st) + adds(u, what) + _prepared(u) + CustomEffects.bonus(r, u, what)


# --- Rolls --------------------------------------------------------------------------------------------

func tier_of(score: int, ch: Array) -> String:
	var beats := 0
	for c in ch:
		beats += int(score > int(c))
	return "success" if beats >= ch.size() else ("partial" if beats > 0 else "fail")


func challenge_roll() -> Array:
	var ch: Array = []
	for i in maxi(_i("challenge_dice", 2), 1):
		ch.append(Dice.roll("1d%d" % challenge_die()))
	return ch


func momentum_id() -> String:
	return str(cfg().get("momentum", ""))


func check(u, what: String, dc: int, advantage := false, disadvantage := false) -> Dictionary:
	var d := Dice.roll("1d%d" % action_die())
	var ch := challenge_roll()
	var bonus := check_bonus(u, what) + (1 if advantage else 0) - (1 if disadvantage else 0)
	var score := mini(d + bonus, score_cap())
	var res := tier_of(score, ch)
	var burned := false
	if u != null and u.party_side():
		var ps := str(cfg().get("prepared_status", ""))
		if ps != "" and u.all_status_ids().has(ps):
			u.remove_status(ps)
		var mid := momentum_id()
		if mid != "":
			var mom: int = r.meter(u, mid)
			if mom > 0 and TIER[tier_of(mom, ch)] > TIER[res]:
				res = tier_of(mom, ch)
				score = mom
				burned = true
				r.set_meter(u, mid, _i("momentum_reset", 2))
			if res == "success":
				r.set_meter(u, mid, r.meter(u, mid) + _i("momentum_on_strong", 1))
			elif res == "fail":
				r.set_meter(u, mid, r.meter(u, mid) + _i("momentum_on_miss", -1))
		r._xp_on_fail(u, res)
	var out := _dict(d, bonus, score, ch, res, dc, burned)
	if burned:
		out["spent_id"] = momentum_id()
	return out


func _dict(d: int, bonus: int, score: int, ch: Array, res: String, dc: int, burned: bool) -> Dictionary:
	var b: Dictionary = r.band_for(TIER[res])
	return {"total": score, "roll": d, "rolls": [d] + ch, "bonus": bonus, "dc": dc, "success": res != "fail",
		"tier": res, "result": res, "label": str(b.get("label", TIER_WORD[res].to_upper() + (" HIT" if res != "fail" else ""))),
		"branch": "partial" if res == "partial" else "", "challenge": ch, "match": ch.size() >= 2 and int(ch[0]) == int(ch[1]),
		"burned": burned, "edge": false, "spent": ""}


## Boxes filled (ticks / ticks_per_box) against the challenge dice.
func progress_roll(ticks: int) -> Dictionary:
	var ch := challenge_roll()
	var score := clampi(ticks / maxi(_i("ticks_per_box", 4), 1), 0, _i("track_boxes", 10))
	return {"total": score, "challenge": ch, "tier": tier_of(score, ch)}


## P(at least a weak hit) for action die + bonus against the challenge dice.
func hit_chance(bonus: int) -> float:
	var n := maxi(_i("challenge_dice", 2), 1)
	var p := 0.0
	for d in range(1, action_die() + 1):
		var s := mini(d + bonus, score_cap())
		var below := clampf((s - 1) / float(challenge_die()), 0.0, 1.0)
		p += 1.0 - pow(1.0 - below, n)
	return p / action_die()


func save_fail_chance(u, stat: String) -> float:
	return 1.0 - hit_chance(check_bonus(u, save_stat(stat)))


func save_stat(stat: String) -> String:
	var m = cfg().get("save_map", {})
	return str(m.get(stat, stat)) if m is Dictionary else stat


func roll_text(rr: Dictionary) -> String:
	var ch: Array = rr["challenge"]
	return "Action %d %+d = %d%s vs %s%s" % [int(rr.get("roll", 0)), int(rr.get("bonus", 0)), int(rr["total"]),
		" (momentum burned)" if rr.get("burned", false) else "", " / ".join(ch.map(func(c): return str(c))), " (match)" if rr.get("match", false) else ""]


func roll_text_short(rr: Dictionary) -> String:
	var ch: Array = rr["challenge"]
	return "[%d]%+d=%d vs %s" % [int(rr.get("roll", 0)), int(rr.get("bonus", 0)), int(rr["total"]), "/".join(ch.map(func(c): return str(c)))]


# --- Combat ------------------------------------------------------------------------------------------

func initiative(u) -> int:
	if u.party_side():
		return Dice.roll("1d%d" % action_die()) + r.stat_value(u, str(cfg().get("initiative_stat", "wits"))) + _i("initiative_add", 4)
	return Dice.roll(str(cfg().get("threat_initiative", "1d10")))


func attack_bonus(user, ab: Dictionary) -> int:
	if not user.party_side():
		return 0
	return r.stat_value(user, str(ab.get("stat", "iron"))) + adds(user, str(ab.get("move", "")), str(ab.get("id", "")))


func attack_roll(user, ab: Dictionary, target) -> Dictionary:
	var mv := str(ab.get("move", ""))
	if user.party_side() and not target.party_side():
		if mv != "" and mv == str(cfg().get("end_fight_move", "end_the_fight")):
			var pr := progress_roll(int(target.max_hp) - int(target.hp))
			var t := str(pr["tier"])
			return {"roll": int(pr["total"]), "total": int(pr["total"]), "hit": t != "fail", "crit": false, "tier": t, "result": t,
				"end_fight": true, "note": "%s, progress vs %s %s" % [r.check_label(mv), "/".join(pr["challenge"].map(func(c): return str(c))), TIER_WORD[t].to_upper()]}
		var rr := check(user, "%s|%s|%s" % [mv, str(ab.get("stat", "iron")), str(ab.get("id", ""))], 0)
		var tier := str(rr["tier"])
		return {"roll": int(rr["roll"]), "total": int(rr["total"]), "hit": tier != "fail", "crit": false, "tier": tier, "result": tier,
			"harm": int(ab.get("harm", 1)) + (1 if tier == "success" else 0), "burned": rr.get("burned", false), "spent_id": rr.get("spent_id", ""),
			"note": "%s vs %s %s%s" % [ab.get("name", "Strike"), "/".join(rr["challenge"].map(func(c): return str(c))), TIER_WORD[tier].to_upper(),
				" (%+d momentum)" % _i("momentum_on_miss", -1) if tier == "fail" and momentum_id() != "" else ""]}
	var harm := int(rank_of(user).get("harm", 2))
	var r2 := check(target, str(cfg().get("clash_check", "clash")), 0)
	var t2 := str(r2["tier"])
	var dmg := harm if t2 == "fail" else (maxi(harm - 1, 0) if t2 == "partial" else 0)
	return {"roll": int(r2["roll"]), "total": int(r2["total"]), "hit": dmg > 0, "crit": false, "tier": t2, "dmg": dmg,
		"note": "Clash %d vs %s %s" % [int(r2["total"]), "/".join(r2["challenge"].map(func(c): return str(c))), TIER_WORD[t2].to_upper()]}


func final_damage(user, target, dmg: int, roll: Dictionary) -> int:
	if not roll.has("tier"):
		return dmg   # Heal and other plain effects
	if roll.get("end_fight", false):
		return int(target.hp)
	if user.party_side() and not target.party_side():
		return int(roll.get("harm", 1)) * int(rank_of(target).get("ticks", 8))
	return int(roll.get("dmg", 0))


## A weak or missed End the Fight costs momentum.
func on_attack(ctx: Dictionary) -> void:
	var roll: Dictionary = ctx.get("roll", {})
	if roll.get("end_fight", false) and str(roll.get("tier", "")) != "success" and momentum_id() != "":
		var u = ctx["user"]
		r.set_meter(u, momentum_id(), r.meter(u, momentum_id()) - _i("end_fight_cost", 2))
		r._post("  ...at a cost: -%d momentum" % _i("end_fight_cost", 2))


func recalc(u, m: Dictionary) -> void:
	if u.base.has("rank") and u.class_def().is_empty():
		u.max_hp = int(u.base.get("hp", _i("track_boxes", 10) * _i("ticks_per_box", 4))) + int(m.get("hp", 0))
	u.ac = 0


func sheet_lines(u) -> Array:
	if u.base.has("rank"):
		var rk := rank_of(u)
		return ["Rank %s   Progress %d/%d   Harm %d" % [str(u.base["rank"]).capitalize(), (u.max_hp - u.hp) / maxi(_i("ticks_per_box", 4), 1),
			_i("track_boxes", 10), int(rk.get("harm", 2))]]
	var lines: Array = ["%s %d/%d   %s   Move %.0f m" % [r.health_label(), u.hp, u.max_hp, r.hud_line(u), u.speed]]
	lines.append("  ".join(Array(r.stats()).map(func(s): return "%s %d" % [r.check_label(s), r.stat_value(u, s)])))
	var lid := str(cfg().get("asset_list", "assets"))
	lines.append("Assets: " + ", ".join(assets_of(u).map(func(a): return str(r.list_entry(lid, a).get("name", a)))))
	return lines


# --- Progress tracks and oracles (dialogue events with "do") ----------------------------------------------

func track_ticks(track: String) -> int:
	var gs = _gs()
	return int(gs.flags.get(r._flag_prefix() + track, 0)) if gs else 0


func roll_oracle(table_id: String) -> String:
	var o: Dictionary = r._find("oracles", table_id)
	var n := Dice.roll(str(o.get("dice", "1d100")))
	for row in o.get("rows", []):
		if n >= int(row.get("min", 0)) and n <= int(row.get("max", 0)):
			return "%s: %s" % [o.get("name", table_id), row.get("text", "")]
	return "%s: -" % o.get("name", table_id)


## {"do": "swear_vow" | "mark_progress" | "progress_roll" | "oracle" | "meter", ...}
func dialogue_event(ev: Dictionary, party: Array) -> Array:
	var gs = _gs()
	var out: Array = []
	if gs == null:
		return out
	var pre: String = r._flag_prefix()
	var full := _i("track_boxes", 10) * _i("ticks_per_box", 4)
	match str(ev.get("do", "")):
		"swear_vow":   # {"vow": id, "rank": rank id, "name": text}
			gs.set_flag(pre + str(ev["vow"]), 0)
			gs.set_flag("%s%s_rank" % [pre, ev["vow"]], str(ev.get("rank", cfg().get("default_rank", "dangerous"))))
			out.append("Iron vow sworn: %s (%s)" % [ev.get("name", ev["vow"]), ev.get("rank", "dangerous")])
		"mark_progress":   # {"vow": id, "times": n}
			var rk := str(gs.flags.get("%s%s_rank" % [pre, ev["vow"]], cfg().get("default_rank", "dangerous")))
			var nt := mini(track_ticks(str(ev["vow"])) + int(rank(rk).get("ticks", 8)) * int(ev.get("times", 1)), full)
			gs.set_flag(pre + str(ev["vow"]), nt)
			out.append("Progress on %s: %d/%d" % [ev["vow"], nt / maxi(_i("ticks_per_box", 4), 1), _i("track_boxes", 10)])
		"progress_roll":   # {"vow": id, "move": id}: sets flag <vow>_result to strong / weak / miss
			var pr := progress_roll(track_ticks(str(ev["vow"])))
			var t: String = TIER_WORD[str(pr["tier"])]
			gs.set_flag(str(ev["vow"]) + "_result", t)
			var rk2 := rank(str(gs.flags.get("%s%s_rank" % [pre, ev["vow"]], cfg().get("default_rank", "dangerous"))))
			var xp := int(rk2.get("xp", 0)) if t == "strong" else (int(rk2.get("xp_weak", 0)) if t == "weak" else 0)
			if xp > 0:   # ranks[].xp / xp_weak: Fulfill Your Vow marks experience
				gs.party_xp += xp
				out.append("Experience +%d" % xp)
			out.append("%s: progress %d vs %s: %s" % [check_label_any(str(ev.get("move", "fulfill_your_vow"))), int(pr["total"]),
				"/".join(pr["challenge"].map(func(c): return str(c))), t.to_upper()])
		"oracle":   # {"tables": [ids], "flag": name}
			var parts: Array = []
			for tid in ev.get("tables", []):
				parts.append(roll_oracle(str(tid)))
			var txt := " / ".join(parts)
			if ev.has("flag"):
				gs.set_flag(str(ev["flag"]), txt)
			out.append("Oracle: " + txt)
		"meter":   # {"meter": id, "amount": n, "who": "party" | "leader"}
			if party.is_empty():
				return out
			var m := str(ev.get("meter", "supply"))
			var who: Array = party if str(ev.get("who", "party")) == "party" else [party[0]]
			if r.meter_shared(m):
				who = [who[0]]
			if m == "health":
				for u in who:
					var v := clampi(int(u.hp) + int(ev.get("amount", 1)), 0, int(u.max_hp))
					if v > u.hp:
						u.heal(v - u.hp)
					elif v < u.hp:
						u.take_damage(u.hp - v)
			else:
				for u in who:
					r.set_meter(u, m, r.meter(u, m) + int(ev.get("amount", 1)))
			out.append("%s %+d" % [m.capitalize(), int(ev.get("amount", 1))])
	return out


## A move's name: skills, then challenge.moves (progress and other moves).
func check_label_any(what: String) -> String:
	if not _skill(what).is_empty():
		return r.check_label(what)
	for m in cfg().get("moves", []):
		if m is Dictionary and str(m.get("id", "")) == what:
			return str(m.get("name", what))
	return what.replace("_", " ").capitalize()


# --- Validation ----------------------------------------------------------------------------------------

func validate(sid: String, s: Dictionary, p: Array, ab: Dictionary, st: Dictionary, un: Dictionary) -> void:
	var w := "system " + sid
	var c = s.get("challenge", {})
	if not c is Dictionary or c.is_empty():
		p.append("%s: family challenge needs a 'challenge' section" % w)
		return
	var ranks := {}
	for x in c.get("ranks", []):
		if not x is Dictionary or str(x.get("id", "")) == "" or int(x.get("ticks", 0)) < 1:
			p.append("%s: challenge.ranks entries need an id and ticks >= 1" % w)
		else:
			ranks[str(x["id"])] = true
	if not ranks.has(str(c.get("default_rank", "dangerous"))):
		p.append("%s: challenge.default_rank '%s' is not a rank" % [w, c.get("default_rank", "dangerous")])
	var res_ids: Array = RulesetCustom._list_of(s, "resources").map(func(x): return str(x.get("id", "")))
	if str(c.get("momentum", "")) != "" and not str(c["momentum"]) in res_ids:
		p.append("%s: challenge.momentum '%s' is not a resource" % [w, c["momentum"]])
	if str(c.get("prepared_status", "")) != "" and not st.has(str(c["prepared_status"])):
		p.append("%s: challenge.prepared_status '%s' is not a status" % [w, c["prepared_status"]])
	var stat_ids: Array = RulesetCustom._list_of(s, "stats").map(func(x): return str(x.get("id", "")))
	for x in c.get("clash_stats", []):
		if not str(x) in stat_ids:
			p.append("%s: challenge.clash_stats '%s' is not a stat" % [w, x])
	var skill_ids: Array = RulesetCustom._list_of(s, "skills").map(func(x): return str(x.get("id", "")))
	var move_ids: Array = skill_ids.duplicate()
	for m in c.get("moves", []):
		move_ids.append(str(m.get("id", "")) if m is Dictionary else "")
	for x in RulesetCustom._list_of(s, "skills"):
		for sv in x.get("stats", []):
			if not str(sv) in stat_ids and not str(sv) in res_ids:
				p.append("%s: skills.%s.stats '%s' is neither a stat nor a resource" % [w, x.get("id", ""), sv])
	var lid := str(c.get("asset_list", "assets"))
	var lst: Dictionary = RulesetCustom._find_in(s, "lists", lid)
	if lst.is_empty():
		p.append("%s: challenge.asset_list '%s' is not a list" % [w, lid])
	var asset_ids := {}
	for e in lst.get("entries", []):
		asset_ids[str(e.get("id", ""))] = true
		var ad = e.get("adds", {})
		if not ad is Dictionary:
			p.append("%s: lists.%s.%s.adds must be an object {move or ability id: n}" % [w, lid, e.get("id", "")])
			continue
		for k in ad:
			if not str(k) in move_ids and not ab.has(str(k)) and str(k) != str(c.get("clash_check", "clash")):
				p.append("%s: lists.%s.%s.adds: '%s' is neither a move nor an ability" % [w, lid, e.get("id", ""), k])
	for o in RulesetCustom._list_of(s, "oracles"):
		if str(o.get("id", "")) == "" or not o.get("rows", []) is Array or o.get("rows", []).is_empty():
			p.append("%s: oracles entries need an id and rows" % w)
	var prefix := sid + "_"
	for uid in un:
		if not str(uid).begins_with(prefix) or not un[uid] is Dictionary:
			continue
		var u: Dictionary = un[uid]
		if u.has("rank") and not ranks.has(str(u["rank"])):
			p.append("%s: unit %s: unknown rank '%s'" % [w, uid, u["rank"]])
		for a in u.get("assets", []):
			if not asset_ids.has(str(a)):
				p.append("%s: unit %s: asset '%s' is not in list %s" % [w, uid, a, lid])
	for aid in ab:
		if not str(aid).begins_with(prefix) or not ab[aid] is Dictionary:
			continue
		var mv := str(ab[aid].get("move", ""))
		if mv != "" and mv != "threat" and not mv in move_ids:
			p.append("%s: ability %s: move '%s' is not a skill or challenge.moves entry" % [w, aid, mv])
