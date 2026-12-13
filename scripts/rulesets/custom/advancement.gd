@tool
extends RefCounted
## Advancement, creator steps and level up (RulesetCustom).
## Split out of scripts/rulesets/custom/ruleset.gd: static functions taking the RulesetCustom as `rs`;
## %s keeps a forward with the same signature for each.

static func level_cap(rs: RulesetCustom) -> int:
	if rs._eng:
		return rs._eng.level_cap()
	if rs._fc:
		return 30
	var a := rs._sec("advancement")
	return 1 if str(a.get("mode", "none")) == "none" else int(a.get("level_cap", 1))


static func xp_for_level(rs: RulesetCustom, level: int) -> int:
	if rs._eng:
		return rs._eng.xp_for_level(level)
	if rs._fc:
		return maxi(0, level - 1) * rs._fc.growth_xp()
	var xp: Array = rs._sec("advancement").get("xp", [])
	if level <= 1 or xp.is_empty():
		return 0
	return int(xp[mini(level - 2, xp.size() - 1)])


static func can_level_up(rs: RulesetCustom, u) -> bool:
	if rs._eng:
		return rs._eng.can_level_up(u)
	if rs._fc:
		return rs._fc.can_level_up(u)
	if has_unspent(rs, u):
		return true   # grants left to spend (the level-up dialog)
	if str(rs._sec("advancement").get("mode", "none")) != "xp":
		return false
	return xp_reached(rs, u)


## The shared party XP reached the next level (and the cap allows it).
static func xp_reached(rs: RulesetCustom, u) -> bool:
	var gs = rs._gs()
	return str(rs._sec("advancement").get("mode", "none")) == "xp" and gs != null and u.level < level_cap(rs) \
		and int(gs.party_xp) >= xp_for_level(rs, u.level + 1)


static func proficiency(rs: RulesetCustom, _level: int) -> int:
	if rs._eng:
		return rs._eng.proficiency(_level)
	return 0


## The creator's ordered steps. Files without creator.steps (format 1/2) get the steps the old stub meant:
## name and look, class (with its picks), background if any, stats if any.
static func creator_steps(rs: RulesetCustom) -> Array:
	var cr := _creator(rs)
	var st = cr.get("steps", null)
	if st is Array:
		return st.filter(func(x): return x is Dictionary)
	var out: Array = [{"id": "identity", "type": "name_look", "title": "Identity", "required": true}]
	out.append({"id": "class", "type": "class", "title": str(cr.get("picks_title", "Class")), "required": true})
	if not rs.backgrounds().is_empty():
		out.append({"id": "background", "type": "background", "title": "Background", "required": true})
	if not rs._list("stats").is_empty():
		var arr: Array = cr.get("array", [])
		out.append({"id": "stats", "type": "stats", "title": "Stats", "mode": "array" if arr.size() == rs._list("stats").size() else "fixed",
			"array": arr, "required": true})
	return out


## A named list (top-level "lists") of things picks/gear steps and advancement picks choose from.
static func pick_list(rs: RulesetCustom, lid: String) -> Dictionary:
	return rs._find("lists", lid)


static func list_entry(rs: RulesetCustom, lid: String, eid: String) -> Dictionary:
	for e in pick_list(rs, lid).get("entries", []):
		if e is Dictionary and str(e.get("id", "")) == eid:
			return e
	return {}


static func _adv(rs: RulesetCustom) -> Dictionary:
	return rs._sec("advancement")


static func unspent(rs: RulesetCustom, u) -> Dictionary:
	var g = u.rs.get("unspent", {})
	return g if g is Dictionary else {}


static func has_unspent(rs: RulesetCustom, u) -> bool:
	for k in unspent(rs, u):
		if int(unspent(rs, u)[k]) > 0:
			return true
	return false


## Gain a level (xp reached, or a milestone event): add per_level's grants to rs.unspent.
static func advance(rs: RulesetCustom, u) -> bool:
	if u.level >= level_cap(rs):
		return false
	u.level += 1
	grant_features(rs, u, u.level)
	var g := unspent(rs, u).duplicate()
	var pl = _adv(rs).get("per_level", {})
	if pl is Dictionary:
		for k in ["stat_points", "skill_ranks", "picks"]:
			if int(pl.get(k, 0)) > 0:
				g[k] = int(g.get(k, 0)) + int(pl[k])
	u.rs["unspent"] = g
	var old_max: int = u.max_hp
	u.recalc_stats()
	u.heal(u.max_hp - old_max)
	return true


## Grants of the unit's class features at `level` (classes[].levels.<n>.features[]: abilities, skill, items).
static func grant_features(rs: RulesetCustom, u, level: int) -> void:
	var lv = u.class_def().get("levels", {}).get(str(level), {}) if u.has_method("class_def") else {}
	var fs = lv.get("features", []) if lv is Dictionary else []
	if not fs is Array:
		return
	var gs = rs._gs()
	for f in fs:
		if not f is Dictionary:
			continue
		RulesetCustom.grant_entry(u.rs, f)
		if gs and f.get("items", {}) is Dictionary:
			for iid in f["items"]:
				gs.add_item(str(iid), int(f["items"][iid]))


## The most ranks a skill may have: advancement.max_rank, or (rank_cap "stat") the value of the skill's stat
## (Disco Elysium: a skill's learning cap is its attribute).
static func rank_cap(rs: RulesetCustom, u, skill_id: String) -> int:
	var cap := int(_adv(rs).get("max_rank", 99))
	if str(_adv(rs).get("rank_cap", "fixed")) == "stat":
		var st := str(rs._find("skills", skill_id).get("stat", ""))
		if st != "":
			cap = mini(cap, rs.stat_value(u, st))
	return cap


## Spend one grant: kind stat_points (what = stat id), skill_ranks (skill id), picks (entry id of advancement.pick_list).
static func spend_grant(rs: RulesetCustom, u, kind: String, what: String) -> bool:
	var g := unspent(rs, u)
	if int(g.get(kind, 0)) <= 0 or what == "":
		return false
	match kind:
		"stat_points":
			var st := rs._find("stats", what)
			if st.is_empty() or rs.stat_value(u, what) >= int(st.get("max", 99)):
				return false
			var own: Dictionary = u.rs.get("stats", {})
			own[what] = rs.stat_value(u, what) + 1
			u.rs["stats"] = own
		"skill_ranks":
			if rs._find("skills", what).is_empty():
				return false
			var ranks: Dictionary = u.rs.get("skill_ranks", {})
			var br = u.base.get("skill_ranks", {})
			var cur := int(ranks.get(what, br.get(what, 0) if br is Dictionary else 0))
			if cur >= rank_cap(rs, u, what):
				return false
			ranks[what] = cur + 1
			u.rs["skill_ranks"] = ranks
		"picks":
			var lid := str(_adv(rs).get("pick_list", ""))
			var e := list_entry(rs, lid, what)
			var taken: Array = u.rs.get("picks", [])
			if e.is_empty() or what in taken:
				return false
			taken.append(what)
			u.rs["picks"] = taken
			RulesetCustom.grant_entry(u.rs, e)
			var gs = rs._gs()
			if gs:
				for iid in e.get("items", {}):
					gs.add_item(str(iid), int(e["items"][iid]))
		_:
			return false
	g[kind] = int(g[kind]) - 1
	u.rs["unspent"] = g
	u.recalc_stats()
	return true


static func _creator(rs: RulesetCustom) -> Dictionary:
	return rs._sec("creator")


static func creator_scores(rs: RulesetCustom) -> Dictionary:
	if rs._eng:
		return rs._eng.creator_scores()
	if rs._lp:
		return rs._lp.creator_scores()
	var c := _creator(rs)
	if str(c.get("mode", "array")) == "point_buy":
		return {"mode": "point_buy", "note": str(c.get("note", ""))}
	var arr: Array = []
	for x in c.get("array", [10, 10, 10, 10, 10, 10]):
		arr.append(int(x))   # JSON numbers are floats
	return {"mode": "array", "array": arr, "note": str(c.get("note", ""))}


static func creator_tabs(rs: RulesetCustom) -> PackedStringArray:
	if rs._eng:
		return rs._eng.creator_tabs()
	if rs._lp:
		return rs._lp.creator_tabs()
	return PackedStringArray(_creator(rs).get("tabs", ["Identity", "Picks", "Look"]))


static func creator_picks_title(rs: RulesetCustom) -> String:
	if rs._eng:
		return rs._eng.creator_picks_title()
	for st in creator_steps(rs):
		if str(st.get("type", "")) == "class":
			return str(st.get("title", "Picks"))
	return str(_creator(rs).get("picks_title", "Picks"))


static func creator_picks(rs: RulesetCustom, cls: String) -> Array:
	if rs._eng:
		return rs._eng.creator_picks(cls)
	var out: Array = []
	var bg := rs.backgrounds()
	if not bg.is_empty():
		var opts: Array = []
		for bid in bg:
			var gear: Array = bg[bid].get("items", []).map(func(i): return str(GameData.content("items").get(str(i), {}).get("name", i)))
			var bits: Array = []
			if str(bg[bid].get("skill", "")) != "":
				bits.append("skill: " + rs.check_label(str(bg[bid]["skill"])))
			if not gear.is_empty():
				bits.append("gear: " + ", ".join(gear))
			opts.append({"id": bid, "name": bg[bid].get("name", bid), "skill": bg[bid].get("skill", ""),
				"desc": "%s%s" % [bg[bid].get("desc", ""), (" (%s)" % "; ".join(bits)) if not bits.is_empty() else ""]})
		out.append({"id": "background", "label": "Background", "options": opts})
	out.append_array(rs.class_table().get(cls, {}).get("picks", []))
	return out


static func creator_finish(rs: RulesetCustom, def: Dictionary, picks: Dictionary) -> void:
	if rs._eng:
		rs._eng.creator_finish(def, picks)
		return
	if rs._lp:
		rs._lp.creator_finish(def, picks)
		return
	def["ruleset"] = "custom"
	def["system"] = rs.system_id()
	def["kind"] = "character"
	def["picks"] = picks.duplicate()
	def.erase("ac")
	var skills_now: Array = def.get("skills", []).duplicate()
	for pk in creator_picks(rs, str(def.get("class", ""))):
		for o in pk.get("options", []):
			if str(o.get("id", "")) != str(picks.get(pk.get("id", ""), "")):
				continue
			if str(o.get("skill", "")) != "" and not str(o["skill"]) in skills_now:
				skills_now.append(str(o["skill"]))
			for slot in o.get("equipment", {}):
				if not def.has("equipment"):
					def["equipment"] = {}
				def["equipment"][slot] = o["equipment"][slot]
			if o.has("abilities"):
				def["abilities"] = def.get("abilities", []) + o["abilities"]
			if o.has("items"):
				def["start_items"] = o["items"].duplicate()
	var lv1 = rs.class_table().get(str(def.get("class", "")), {}).get("levels", {}).get("1", {})
	for f in (lv1.get("features", []) if lv1 is Dictionary and lv1.get("features", []) is Array else []):
		if f is Dictionary:
			if str(f.get("skill", "")) != "" and not str(f["skill"]) in skills_now:
				skills_now.append(str(f["skill"]))
			if f.get("abilities", []) is Array and not f.get("abilities", []).is_empty():
				def["abilities"] = def.get("abilities", []) + f["abilities"]
			if f.get("items", {}) is Dictionary and not f.get("items", {}).is_empty():
				var si: Dictionary = def.get("start_items", {})
				for iid in f["items"]:
					si[iid] = int(si.get(iid, 0)) + int(f["items"][iid])
				def["start_items"] = si
	def["skills"] = skills_now
	if not def.has("stats") and not rs._list("stats").is_empty():
		var st := {}
		for s in rs._list("stats"):
			st[str(s["id"])] = int(s.get("default", 0))
		def["stats"] = st


static func starting_hp(rs: RulesetCustom, c: Dictionary, _scores: Dictionary) -> int:
	if rs._eng:
		return rs._eng.starting_hp(c, _scores)
	if rs._lp:
		return rs._lp.starting_hp()
	return int(c.get(str(rs._sec("harm").get("hp_field", "hp")), 6))


static func class_summary(rs: RulesetCustom, c: Dictionary) -> String:
	if rs._eng:
		return rs._eng.class_summary(c)
	if rs._lp:
		return rs._lp.class_summary(c)
	var ab: Array = c.get("levels", {}).get("1", {}).get("abilities", [])
	return "%s   %s %d\nSkills: %s   Actions: %s\n%s" % [rs.sys().get("meta", {}).get("name", ""), rs.health_label(), starting_hp(rs, c, {}),
		", ".join(c.get("skills", []).map(func(k): return rs.check_label(str(k)))),
		", ".join(ab.map(func(a): return str(GameData.content("abilities").get(a, {}).get("name", a)))), c.get("desc", "")]
