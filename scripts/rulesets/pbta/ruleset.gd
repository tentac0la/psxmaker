@tool
class_name RulesetPbta
extends Ruleset
## A general Powered-by-the-Apocalypse engine on the Dungeon World SRD (CC-BY 3.0, see
## data/rulesets/pbta/LICENSE.md). No genre lives here: stats' names, moves, playbooks, GM moves,
## threats and trackers come from a PACK, data/rulesets/pbta/packs/<pack>/pack.json. An adventure picks
## its pack ("ruleset": "pbta", "pack": "hunters"); a new genre is a new folder, no code.
##
## Resolution: 2d6 + stat. total >= strong (10) = strong hit, >= weak (7) = weak hit (dialogue "partial"),
## else miss: the hunter marks XP and the GM makes a move.
## Tactical layer (no turn order in PbtA, so):
##  - Turn order is the spotlight: the party acts first (by stat), then the GM's threats.
##  - A party action is its move: Strike (hack_and_slash) 10+ damage; 7-9 damage and the target hits
##    back; 6- miss and the target hits back. Shoot (volley) 7-9 = damage -1d6. Spell-like moves 7-9 = -1 ongoing.
##  - A threat's turn is a GM move (its ability's "gm_move"): the target acts under pressure with the
##    pack's defy_stat: 10+ avoids it, 7-9 takes half, 6- takes it all. A GM move may move a tracker.
##  - Armor soaks damage (piercing ignores some). HP = playbook base_hp + CON score; threats use "hp".

const DIR := "res://data/rulesets/pbta/"
const STATS := ["str", "dex", "con", "int", "wis", "cha"]

var _pack_cache: Dictionary = {}   # pack id -> pack.json
var _rules: Dictionary = {}


func display_name() -> String:
	return "PbtA (Dungeon World SRD engine)"


func rules() -> Dictionary:
	if _rules.is_empty():
		_rules = GameData.table("rulesets/pbta/rules")
	return _rules


# --- Packs ---------------------------------------------------------------------------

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
		_pack_cache[pid] = GameData.table("rulesets/pbta/packs/%s/pack" % pid)
	return _pack_cache[pid]


## The pack in play: --pbta-pack <id>, else the adventure's "pack", else rules.json default_pack.
var pack_override := ""   # tests: force a pack


func pack_id() -> String:
	if pack_override != "":
		return pack_override
	var args := OS.get_cmdline_user_args()
	var at := args.find("--pbta-pack")
	if at >= 0 and at + 1 < args.size():
		return args[at + 1]
	var gs = _gs()
	if gs:
		var adv := str(gs.adventure) if str(gs.adventure) != "" else str(gs.next_adventure)
		if adv != "":
			var a = GameData.table("adventures").get(adv, {})
			if a is Dictionary and a.has("pack"):
				return str(a["pack"])
	return str(rules().get("default_pack", "hunters"))


func pack() -> Dictionary:
	return load_pack(pack_id())


func _gs():
	var ml = Engine.get_main_loop()
	return ml.root.get_node_or_null("GameState") if ml is SceneTree else null


# --- Classes (playbooks) -------------------------------------------------------------------

## Every pack's playbooks (ids are unique: pbta_<pack>_<name>), so any pack's unit resolves its class.
func class_table() -> Dictionary:
	var out := {}
	for pid in pack_ids():
		out.merge(load_pack(pid).get("playbooks", {}))
	return out


## The creator offers only the pack in play.
func creator_classes() -> Dictionary:
	return pack().get("playbooks", {})


func default_class() -> String:
	var ids: Array = creator_classes().keys()
	return str(ids[0]) if not ids.is_empty() else ""


func supports_module(_module_id: String) -> bool:
	return false   # the 5e modules (shove, terrain...) assume d20 math


# --- Stats and checks ---------------------------------------------------------------------

func stats() -> PackedStringArray:
	return PackedStringArray(STATS)


func stat_mod(score: int) -> int:
	for row in rules().get("stat_mod", []):
		if score <= int(row[0]):
			return int(row[1])
	return 3


func moves() -> Dictionary:
	return pack().get("moves", {})


## Moves that can be rolled as checks: id -> stat (the pack in play).
func skills() -> Dictionary:
	var out := {}
	var m := moves()
	for k in m:
		out[k] = str(m[k].get("stat", "dex"))
	return out


func check_ids() -> PackedStringArray:
	var out := PackedStringArray(skills().keys())
	out.sort()
	out.append_array(STATS)
	return out


## Any pack's move or a stat (a dialogue is checked against every pack: they ship together).
func is_check_id(what: String) -> bool:
	if what in STATS:
		return true
	for pid in pack_ids():
		if load_pack(pid).get("moves", {}).has(what):
			return true
	return false


func stat_name(st: String) -> String:
	return str(pack().get("stat_names", {}).get(st, st.to_upper()))


func check_label(what: String) -> String:
	if what in STATS:
		return "%s (+%s)" % [str(moves().get("defy_danger", {}).get("name", "Act")), stat_name(what)]
	return str(moves().get(what, {}).get("name", what.replace("_", " ").capitalize()))


func check_bonus(u, what: String) -> int:
	var st := what if what in STATS else str(skills().get(what, "dex"))
	return int(u.mod(st)) + int(u.hit_bonus)   # +1 forward / -1 ongoing statuses ride on "hit"


## 2d6; advantage = 3d6 keep the best two, disadvantage = the worst two.
func roll_die(advantage := false, disadvantage := false) -> Dictionary:
	var dice := [Dice.roll("1d6"), Dice.roll("1d6")]
	if advantage != disadvantage:
		dice.append(Dice.roll("1d6"))
		dice.sort()
		dice = dice.slice(1, 3) if advantage else dice.slice(0, 2)
	return {"roll": int(dice[0]) + int(dice[1]), "rolls": dice}


func tier(total: int) -> String:
	if total >= int(rules().get("strong", 10)):
		return "strong"
	if total >= int(rules().get("weak", 7)):
		return "weak"
	return "miss"


## dc is not used: PbtA has fixed outcome bands. A weak hit succeeds with "branch": "partial".
func check(u, what: String, _dc: int, advantage := false, disadvantage := false) -> Dictionary:
	var r := roll_die(advantage, disadvantage)
	var bonus := check_bonus(u, what) if u else 0
	var total: int = int(r["roll"]) + bonus
	var t := tier(total)
	if t == "miss":
		_mark_xp(u)
	return {"total": total, "roll": r["roll"], "rolls": r["rolls"], "bonus": bonus, "dc": int(rules().get("weak", 7)),
		"success": t != "miss", "tier": t, "branch": "partial" if t == "weak" else ""}


func _mark_xp(u) -> void:
	var gs = _gs()
	if gs and u and u.party_side():
		gs.party_xp += 1   # Dungeon World: mark XP when you miss


func has_partial_results() -> bool:
	return true


func stat_save(u, stat: String, _dc: int) -> bool:
	return check(u, stat, 0)["tier"] == "strong"   # a trap: only a 10+ gets clear


func saving_throw(u, stat: String, dc: int, advantage := false) -> Dictionary:
	return check(u, stat, dc, advantage)


func opposed_roll(_stat_block: Dictionary, _stat: String) -> int:
	return int(rules().get("weak", 7))


func save_fail_chance(u, stat: String, _dc: int) -> float:
	return 1.0 - _p_at_least(int(rules().get("weak", 7)) - check_bonus(u, stat))


func die_faces() -> int:
	return 12


func dc_text(_dc: int) -> String:
	return "2d6: 10+ / 7-9 / 6-"


func dc_hint() -> String:
	return "Not used by PbtA: 10+ strong hit, 7-9 weak hit (Partial), 6- miss."


func roll_text(r: Dictionary) -> String:
	var rolls: Array = r.get("rolls", [r["roll"]])
	return "[ %s ] %+d = %d" % ["+".join(rolls.map(func(x): return str(x))), int(r["bonus"]), int(r["total"])]


func roll_text_short(r: Dictionary) -> String:
	return "[%d]%+d = %d" % [int(r["roll"]), int(r["bonus"]), int(r["total"])]


func result_text(r: Dictionary) -> String:
	match str(r.get("tier", "")):
		"strong": return "STRONG HIT"
		"weak": return "WEAK HIT"
	return "MISS"


## P(2d6 >= n)
static func _p_at_least(n: int) -> float:
	var hits := 0
	for a in range(1, 7):
		for b in range(1, 7):
			if a + b >= n:
				hits += 1
	return hits / 36.0


# --- Combat ---------------------------------------------------------------------------

func initiative(u) -> int:
	return (100 if u.party_side() else 0) + int(u.mod("dex")) * 2 + randi() % 2   # spotlight: hunters, then the GM


func attack_bonus(user, ability: Dictionary) -> int:
	if not user.party_side():
		return 0
	var mv := str(ability.get("move", ""))
	var st := str(moves().get(mv, {}).get("stat", ability.get("stat", "str")))
	return int(user.mod(st)) + int(user.hit_bonus)


func defense(u) -> int:
	return int(u.ac)   # armor


## Party: the move's band (7). Threats: the target's act-under-pressure (exact for 2d6, which is symmetric).
func defense_against(attacker, target) -> int:
	if attacker.party_side():
		return int(rules().get("weak", 7))
	return 14 - int(rules().get("strong", 10)) + 1 + int(target.mod(defy_stat()))


func defy_stat() -> String:
	return str(pack().get("defy_stat", "dex"))


func attack_roll(user, ability: Dictionary, target, adv: bool, dis: bool, bonus: int, _target_defense: int) -> Dictionary:
	if user.party_side():
		var r := roll_die(adv, dis)
		var total := int(r["roll"]) + bonus
		var t := tier(total)
		var mv := str(ability.get("move", "hack_and_slash"))
		var out := {"roll": int(r["roll"]), "total": total, "hit": t != "miss", "crit": false, "tier": t, "move": mv,
			"note": "%s %s" % [str(moves().get(mv, {}).get("name", mv)), {"strong": "10+", "weak": "7-9", "miss": "6-"}[t]]}
		if mv == "hack_and_slash" and t != "strong":
			out["counter"] = true   # 7-9: trade blows; 6-: the GM's move is the same blow
		if mv == "volley" and t == "weak":
			out["damage_mod"] = -Dice.roll("1d6")
		if mv in ["cast_a_spell"] and t == "weak":
			out["strain"] = true
		if t == "miss":
			_mark_xp(user)
		return out
	# a threat's turn: a GM move the target acts under pressure against
	var d := roll_die()
	var st := defy_stat()
	var dt := int(d["roll"]) + int(target.mod(st)) + int(target.hit_bonus)
	var t2 := tier(dt)
	var gm := str(ability.get("gm_move", "harm"))
	var gm_name := str(pack().get("gm_moves", {}).get(gm, {}).get("name", ability.get("name", "GM move")))
	return {"roll": int(d["roll"]), "total": dt, "hit": t2 != "strong", "crit": false, "tier": t2, "gm_move": gm,
		"damage_scale": 0.5 if t2 == "weak" else 1.0,
		"note": "GM move: %s; %s acts under pressure (%s) %d: %s" % [gm_name, target.display_name, stat_name(st), dt,
			{"strong": "avoided", "weak": "half", "miss": "full"}[t2]]}


func hit_chance(bonus: int, target_defense: int, adv: bool, dis: bool) -> float:
	var p := _p_at_least(target_defense - bonus)
	if adv and not dis:
		p = minf(1.0, p + 0.1)
	elif dis and not adv:
		p = maxf(0.0, p - 0.1)
	return p


func crit_extra(_dmg_expr: String) -> int:
	return 0


func damage_mod(_u, _stat: String) -> int:
	return 0   # PbtA damage is the playbook die, never stat-modified


## CLASS = the playbook's damage die.
func damage_expr(user, _ability: Dictionary, expr: String) -> String:
	if expr.contains("CLASS"):
		expr = expr.replace("CLASS", str(user.class_def().get("damage", "1d6")))
	return expr


## Weak-hit scaling, volley -1d6, then armor soaks (piercing ignores some).
func final_damage(_user, ability: Dictionary, target, dmg: int, _dmg_expr: String, roll: Dictionary) -> int:
	dmg = int(dmg * float(roll.get("damage_scale", 1.0))) + int(roll.get("damage_mod", 0))
	var armor := maxi(int(target.ac) - int(ability.get("piercing", 0)), 0)
	return maxi(dmg - armor, 0)


func effect_dc(_u) -> int:
	return int(rules().get("weak", 7))


# --- Units ------------------------------------------------------------------------------

func recalc(u, m: Dictionary) -> void:
	var cd: Dictionary = u.class_def()
	if not cd.is_empty():
		u.max_hp = int(cd.get("base_hp", 6)) + int(u.scores.get("con", 10)) + int(m.get("hp", 0))
	else:
		u.max_hp = int(u.base.get("hp", 6)) + int(m.get("hp", 0))
	u.ac = int(u.base.get("armor", 0)) + int(m.get("ac", 0))


## Rules hooks: counter-blows, strain, GM moves that move trackers.
func attach(rules_node: Node) -> void:
	rules_node.hook("attack_resolved", _on_attack)


func _on_attack(ctx: Dictionary) -> void:
	var roll: Dictionary = ctx.get("roll", {})
	var user = ctx["user"]
	var target = ctx["target"]
	var combat = ctx["combat"]
	if roll.get("strain", false):
		user.add_status("pbta_drained", 3)
	var gm := str(roll.get("gm_move", ""))
	if gm != "" and ctx.get("hit", false):
		var g: Dictionary = pack().get("gm_moves", {}).get(gm, {})
		if g.has("track"):
			for line in track(str(g["track"]), int(g.get("add", 1))):
				combat.main.hud.post("  " + str(line))
	if roll.get("counter", false) and is_instance_valid(target) and target.alive and user.alive:
		_counter(target, user, combat)


func _counter(t, u, combat) -> void:
	for aid in t.abilities:
		var a: Dictionary = t.ability(aid)
		if str(a.get("type", "attack")) != "attack" or a.has("save"):
			continue
		if MoveRules.flat_dist(t.global_position, u.global_position) > float(a.get("range", 1.6)) + 0.4:
			return
		var dmg := Dice.roll(combat.damage_expr(t, a))
		dmg = maxi(dmg - maxi(int(u.ac) - int(a.get("piercing", 0)), 0), 0)
		var taken: int = u.take_damage(dmg, str(a.get("element", ""))) if dmg > 0 else 0
		combat.main.hud.post("  %s hits back (%s): %d" % [t.display_name, a.get("name", aid), taken])
		return


# --- Trackers (clocks, resources) ------------------------------------------------------

func track_value(id: String) -> int:
	var gs = _gs()
	var def: Dictionary = pack().get("trackers", {}).get(id, {})
	return int(gs.flags.get("track_" + id, int(def.get("start", 0)))) if gs else 0


func track(id: String, add: int) -> Array:
	var gs = _gs()
	var def: Dictionary = pack().get("trackers", {}).get(id, {})
	if gs == null or def.is_empty():
		return []
	var mx := int(def.get("max", 4))
	var v := clampi(track_value(id) + add, 0, mx)
	gs.set_flag("track_" + id, v)
	if v >= mx:
		gs.set_flag("track_%s_full" % id, true)
	return ["%s: %d / %d%s" % [def.get("name", id), v, mx, " (full!)" if v >= mx else ""]]


## {"type": "ruleset", "track": "heat", "add": 1}
func dialogue_event(ev: Dictionary, _party: Array) -> Array:
	if ev.has("track"):
		return track(str(ev["track"]), int(ev.get("add", 1)))
	return []


# --- Advancement (stubbed: XP is marked, no level-up screen yet) -----------------------

func level_cap() -> int:
	return int(rules().get("level_cap", 1))


func xp_for_level(level: int) -> int:
	var t := 0
	for l in range(1, level):
		t += l + 7   # Dungeon World: level + 7 XP to advance
	return t


func proficiency(_level: int) -> int:
	return 0


# --- Presentation ------------------------------------------------------------------------

func defense_label() -> String:
	return "Armor"


func sheet_lines(u) -> Array:
	var st: Array = []
	for s in STATS:
		st.append("%s %+d" % [stat_name(s), u.mod(s)])
	var cd: Dictionary = u.class_def()
	var lines := ["HP %d / %d   Armor %d   Damage %s   Move %.0f m" % [u.hp, u.max_hp, u.ac, str(cd.get("damage", "-")), u.speed], "  ".join(st)]
	var gs = _gs()
	for tid in pack().get("trackers", {}):
		lines.append("%s %d / %d" % [pack()["trackers"][tid].get("name", tid), track_value(tid), int(pack()["trackers"][tid].get("max", 4))])
	if gs:
		lines.append("XP %d" % int(gs.party_xp))
	return lines


func ui_path(kind: String) -> String:
	return "res://scenes/character_creator.tscn" if kind == "creator" else ""


# --- Creator ---------------------------------------------------------------------------

func creator_scores() -> Dictionary:
	return {"mode": "array", "array": pack().get("score_array", [16, 15, 13, 12, 9, 8]),
		"note": "Assign each number once. Modifiers: 16-17 +2, 13-15 +1, 9-12 0, 6-8 -1."}


func creator_tabs() -> PackedStringArray:
	return PackedStringArray(["Identity", "Picks", "Abilities", "Look"])


func creator_picks_title() -> String:
	return "Playbook"


func creator_picks(cls: String) -> Array:
	return class_table().get(cls, {}).get("picks", [])


func creator_finish(def: Dictionary, picks: Dictionary) -> void:
	def["ruleset"] = "pbta"
	def["kind"] = "character"
	def["pack"] = pack_id()
	def["picks"] = picks.duplicate()
	def.erase("ac")
	for pk in creator_picks(str(def.get("class", ""))):
		for o in pk.get("options", []):
			if str(o.get("id", "")) != str(picks.get(pk.get("id", ""), "")):
				continue
			for slot in o.get("equipment", {}):
				def["equipment"][slot] = o["equipment"][slot]
			if o.has("abilities"):
				def["abilities"] = def.get("abilities", []) + o["abilities"]
			if o.has("passives"):
				def["passives"] = def.get("passives", []) + o["passives"]
			if o.has("items"):
				def["start_items"] = o["items"].duplicate()


func starting_hp(c: Dictionary, scores: Dictionary) -> int:
	return int(c.get("base_hp", 6)) + int(scores.get("con", 10))


func class_summary(c: Dictionary) -> String:
	var ab: Array = c.get("levels", {}).get("1", {}).get("abilities", [])
	return "%s   Damage %s   HP %d + %s\nMoves: %s\n%s" % [pack().get("name", ""), c.get("damage", "?"), int(c.get("base_hp", 6)),
		stat_name("con"), ", ".join(ab.map(func(a): return str(GameData.content("abilities").get(a, {}).get("name", a)))), c.get("desc", "")]


# --- Validation -----------------------------------------------------------------------

func validate(p: Array) -> void:
	var ab := GameData.content("abilities")
	var it := GameData.content("items")
	var st := GameData.content("statuses")
	var un := GameData.content("units")
	if pack_ids().is_empty():
		p.append("pbta: no packs in data/rulesets/pbta/packs/")
	for pid in pack_ids():
		var pk := load_pack(pid)
		var w := "pbta pack " + pid
		for k in ["name", "moves", "playbooks", "gm_moves", "threats"]:
			if not pk.has(k):
				p.append("%s: missing '%s'" % [w, k])
		for s in pk.get("stat_names", {}):
			if not s in STATS:
				p.append("%s: stat_names '%s' is not one of %s" % [w, s, STATS])
		if not str(pk.get("defy_stat", "dex")) in STATS:
			p.append("%s: defy_stat '%s' is not a stat" % [w, pk.get("defy_stat")])
		var arr: Array = pk.get("score_array", [])
		if arr.size() != 6:
			p.append("%s: score_array needs 6 numbers" % w)
		for mid in pk.get("moves", {}):
			var m: Dictionary = pk["moves"][mid]
			if not str(m.get("stat", "")) in STATS:
				p.append("%s move %s: stat '%s' is not a stat" % [w, mid, m.get("stat", "")])
			if str(m.get("combat", "")) != "" and not ab.has(str(m["combat"])):
				p.append("%s move %s: combat ability '%s' unknown" % [w, mid, m["combat"]])
		for cid in pk.get("playbooks", {}):
			var c: Dictionary = pk["playbooks"][cid]
			if not str(cid).begins_with("pbta_%s_" % pid):
				p.append("%s: playbook id '%s' must start with pbta_%s_" % [w, cid, pid])
			if Dice.average(str(c.get("damage", ""))) <= 0:
				p.append("%s playbook %s: bad damage die '%s'" % [w, cid, c.get("damage", "")])
			for a in c.get("levels", {}).get("1", {}).get("abilities", []):
				if not ab.has(str(a)):
					p.append("%s playbook %s: unknown ability '%s'" % [w, cid, a])
			for o in c.get("levels", {}).get("1", {}).get("choose", []):
				for s in o.get("passives", []):
					if not st.has(str(s)):
						p.append("%s playbook %s: unknown status '%s'" % [w, cid, s])
			for slot in c.get("equipment", {}):
				var iid := str(c["equipment"][slot])
				if not it.has(iid) or str(it[iid].get("slot", "")) != str(slot):
					p.append("%s playbook %s: '%s' is not a %s item" % [w, cid, iid, slot])
			for sk in c.get("skills", []):
				if not pk.get("moves", {}).has(str(sk)):
					p.append("%s playbook %s: skill '%s' is not a pack move" % [w, cid, sk])
			for pick in c.get("picks", []):
				for o in pick.get("options", []):
					for iid in o.get("items", {}):
						if not it.has(str(iid)):
							p.append("%s playbook %s pick: unknown item '%s'" % [w, cid, iid])
					for a in o.get("abilities", []):
						if not ab.has(str(a)):
							p.append("%s playbook %s pick: unknown ability '%s'" % [w, cid, a])
			if not un.has(cid):
				p.append("%s: playbook %s has no sample character (unit '%s')" % [w, cid, cid])
		for tid in pk.get("threats", []):
			if not un.has(str(tid)):
				p.append("%s: threat '%s' not a unit" % [w, tid])
			else:
				for a in un[str(tid)].get("abilities", []):
					var g := str(ab.get(str(a), {}).get("gm_move", ""))
					if g != "" and not pk.get("gm_moves", {}).has(g):
						p.append("%s threat %s: gm_move '%s' not in the pack's gm_moves" % [w, tid, g])
		for g in pk.get("gm_moves", {}):
			var gd: Dictionary = pk["gm_moves"][g]
			if gd.has("track") and not pk.get("trackers", {}).has(str(gd["track"])):
				p.append("%s gm_move %s: tracker '%s' unknown" % [w, g, gd["track"]])
	# content-pack ids carry the ruleset prefix
	for t in ["units", "abilities", "items", "statuses"]:
		for path in GameData.pack_files(t):
			if not path.begins_with(DIR):
				continue
			var d := GameData.table(path.trim_prefix("res://data/").trim_suffix(".json"))
			for k in d:
				if not str(k).begins_with("_") and not str(k).begins_with("pbta_"):
					p.append("%s: id '%s' must start with pbta_" % [path, k])
	# adventures that run on pbta name a real pack; dialogue tracker events name a real tracker
	var advs := GameData.table("adventures")
	for aid in advs:
		if advs[aid] is Dictionary and str(advs[aid].get("ruleset", "")) == "pbta" and not str(advs[aid].get("pack", "")) in pack_ids():
			p.append("adventures.json %s: pbta pack '%s' doesn't exist" % [aid, advs[aid].get("pack", "")])
	var all_tracks := {}
	for pid in pack_ids():
		all_tracks.merge(load_pack(pid).get("trackers", {}))
	for f in GameData.file_ids("res://data/dialogue", "json"):
		var dd := GameData.table("dialogue/" + f)
		for n in dd.get("nodes", {}):
			var ev = dd["nodes"][n].get("event", {})
			if ev is Dictionary and str(ev.get("type", "")) == "ruleset" and ev.has("track") and not all_tracks.has(str(ev["track"])):
				p.append("dialogue %s/%s: tracker '%s' isn't in any pbta pack" % [f, n, ev["track"]])
