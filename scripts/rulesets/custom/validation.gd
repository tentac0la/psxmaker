@tool
extends RefCounted
## Validation of every data/systems/*/system.json (RulesetCustom.validate and helpers).
## Split out of scripts/rulesets/custom/ruleset.gd: static functions taking the RulesetCustom as `rs`;
## %s keeps a forward with the same signature for each.

static func validate(rs: RulesetCustom, p: Array) -> void:
	var ab := GameData.content("abilities")
	var it := GameData.content("items")
	var st := GameData.content("statuses")
	var un := GameData.content("units")
	for sid in RulesetCustom.system_ids():
		validate_system(rs, sid, p, ab, it, st, un)
	for t in ["units", "abilities", "items", "statuses"]:
		for path in GameData.pack_files(t):
			if not path.begins_with(RulesetCustom.SYS_DIR):
				continue
			var sid := path.trim_prefix(RulesetCustom.SYS_DIR).get_slice("/", 0)
			var d := GameData.table(path.trim_prefix("res://data/").trim_suffix(".json"))
			for k in d:
				if not str(k).begins_with("_") and not str(k).begins_with(sid + "_"):
					p.append("%s: id '%s' must start with %s_" % [path, k, sid])
	var advs := GameData.table("adventures")
	for aid in advs:
		if advs[aid] is Dictionary and str(advs[aid].get("ruleset", "")) == "custom" and not str(advs[aid].get("system", "")) in RulesetCustom.system_ids():
			p.append("adventures.json %s: system '%s' isn't a folder in data/systems/ with a system.json" % [aid, advs[aid].get("system", "")])
	# shared content of a retired coded ruleset (data/rulesets/<id>/ with no ruleset.json, e.g. pbta): ids "<id>_"
	for t in ["units", "abilities", "items", "statuses"]:
		for path in GameData.pack_files(t):
			if not path.begins_with("res://data/rulesets/"):
				continue
			var rid := path.trim_prefix("res://data/rulesets/").get_slice("/", 0)
			if FileAccess.file_exists("res://data/rulesets/%s/ruleset.json" % rid):
				continue
			var d2 := GameData.table(path.trim_prefix("res://data/").trim_suffix(".json"))
			for k in d2:
				if not str(k).begins_with("_") and not str(k).begins_with(rid + "_"):
					p.append("%s: id '%s' must start with %s_" % [path, k, rid])
	# dialogue tracker events ({"type": "ruleset", "track"|"clock": id}) name a tracker of some system
	var all_tracks := {}
	for sid in RulesetCustom.system_ids():
		var raw = JSON.parse_string(FileAccess.get_file_as_string(RulesetCustom.SYS_DIR + sid + "/system.json"))
		if raw is Dictionary and raw.get("trackers", {}) is Dictionary:
			all_tracks.merge(raw.get("trackers", {}))
	for f in GameData.file_ids("res://data/dialogue", "json"):
		var dd := GameData.table("dialogue/" + f)
		for n in dd.get("nodes", {}):
			var ev = dd["nodes"][n].get("event", {}) if dd["nodes"][n] is Dictionary else {}
			if ev is Dictionary and str(ev.get("type", "")) == "ruleset" and ev.has("track") and not all_tracks.has(str(ev["track"])):
				p.append("dialogue %s/%s: tracker '%s' isn't in any system's trackers" % [f, n, ev["track"]])


static func validate_system(rs: RulesetCustom, sid: String, p: Array, ab: Dictionary, it: Dictionary, st: Dictionary, un: Dictionary) -> void:
	validate_data(rs, sid, GameData.table("systems/%s/system" % sid), p, ab, it, st, un)


## Checks one system dict (as written in the file). The editor calls it on unsaved data; messages are
## "data/systems/<sid>/system.json: <field path> ...".
static func validate_data(rs: RulesetCustom, sid: String, raw: Dictionary, p: Array, ab: Dictionary, it: Dictionary, st: Dictionary, un: Dictionary) -> void:
	var w := "data/systems/%s/system.json" % sid
	if raw.is_empty():
		p.append("%s: empty or not valid JSON" % w)
		return
	var fmt := int(raw.get("format", 0))
	if not fmt in [1, 2, 3]:
		p.append("%s: format must be 1, 2 or 3" % w)
	for key in RulesetCustom.KEYED_LISTS:
		var v = raw.get(key, [] if fmt >= 2 else {})
		if fmt >= 2 and not v is Array:
			p.append("%s: %s must be a list of records with an id (format 2)" % [w, key])
		elif fmt == 1 and not v is Dictionary:
			p.append("%s: %s must be an object keyed by id (format 1)" % [w, key])
		if v is Array:
			var seen_ids := {}
			for i in v.size():
				var rid := str(v[i].get("id", "")) if v[i] is Dictionary else ""
				if rid == "":
					p.append("%s: %s[%d].id is required" % [w, key, i])
				elif seen_ids.has(rid):
					p.append("%s: %s[%d].id '%s' is used twice" % [w, key, i, rid])
				seen_ids[rid] = true
	rs.set_system_data(sid, raw)
	var s := rs.load_system(sid)
	var meta = s.get("meta", {})
	for k in ["name", "version", "author", "licence", "credit", "source_url"]:
		if not meta is Dictionary or str(meta.get(k, "")) == "":
			p.append("%s: meta.%s is required" % [w, k])
	var stat_ids := {}
	for key in ["stats", "skills", "tags", "resources", "bands"]:
		if s.has(key) and not s[key] is Array:
			p.append("%s: %s must be a list" % [w, key])
	for x in rs._list("stats", sid):
		stat_ids[str(x.get("id", ""))] = true
		if str(x.get("id", "")) == "" or str(x.get("name", "")) == "":
			p.append("%s: stats entry needs id and name" % w)
		elif int(x.get("min", 0)) > int(x.get("max", 99)) or int(x.get("default", x.get("min", 0))) < int(x.get("min", 0)):
			p.append("%s: stats.%s: min <= default <= max" % [w, x["id"]])
	var ids := rs.check_ids_for(sid)
	var seen := {}
	for key in ["stats", "skills", "tags"]:
		for x in rs._list(key, sid):
			var i := str(x.get("id", ""))
			if seen.has(i):
				p.append("%s: check id '%s' defined twice (stats, skills and tags share one namespace)" % [w, i])
			seen[i] = true
	for x in rs._list("skills", sid):
		if str(x.get("id", "")) == "" or str(x.get("name", "")) == "":
			p.append("%s: skills entry needs id and name" % w)
		if str(x.get("stat", "")) != "" and not stat_ids.has(str(x["stat"])):
			p.append("%s: skills.%s.stat '%s' is not a stat" % [w, x.get("id", ""), x["stat"]])
	var res = s.get("resolution", {})
	if not res is Dictionary or res.is_empty():
		p.append("%s: resolution is required" % w)
		res = {}
	var fam := str(res.get("family", ""))
	RulesetCustom._enum(p, w, "resolution.family", fam, ["pool_keep", "sum", "count", "fate", "opposed_pool", "challenge", "percentile", "fate_core", "fitd", "lancer"])
	if fam == "lancer":   # the lancer section; checked by CustomLancer.validate
		CustomLancer.new(null, sid).validate(p)
		return
	if fam == "fitd":   # the hack is the fitd section; checked by CustomFitdCore.validate (no generic resolution)
		CustomFitdCore.new(null, sid).validate(p)
		return
	if fam == "percentile":
		CustomPercentile.new(rs).validate(sid, s, p, ab, un)
	if fam == "fate_core":
		CustomFateCore.new(rs).validate(sid, s, p, ab, un)
	if fam == "opposed_pool":
		CustomLearnedPool.new(rs).validate(sid, s, p, ab, un)
	if fam == "challenge":
		CustomChallengeDice.new(rs).validate(sid, s, p, ab, st, un)
	if fam != "fate" and int(res.get("die", 0)) < 2:
		p.append("%s: resolution.die must be >= 2" % w)
	RulesetCustom._enum(p, w, "resolution.direction", res.get("direction", "over"), ["over", "under"])
	RulesetCustom._enum(p, w, "resolution.advantage", res.get("advantage", "modifier"), ["modifier", "keep"])
	RulesetCustom._enum(p, w, "resolution.base_target", res.get("base_target", "none"), ["none", "stat", "skill", "stat_plus_skill"])
	if fam == "count" and int(res.get("success_on", 0)) < 1:
		p.append("%s: resolution.success_on is required for family count" % w)
	var mc = res.get("modifiers", {})
	if mc is Dictionary:
		RulesetCustom._enum(p, w, "resolution.modifiers.rank", mc.get("rank", "none"), ["none", "add"])
		RulesetCustom._enum(p, w, "resolution.modifiers.stat", mc.get("stat", "none"), ["none", "value", "mod", "table"])
		if str(mc.get("stat", "")) == "table" and (not res.get("stat_table", []) is Array or res.get("stat_table", []).is_empty()):
			p.append("%s: resolution.stat_table must list [max score, modifier] rows for modifiers.stat table" % w)
	for gmv in rs._list("gm_moves", sid):
		if not gmv is Dictionary or str(gmv.get("id", "")) == "":
			p.append("%s: gm_moves entries need an id" % w)
		elif str(gmv.get("track", "")) != "" and not s.get("trackers", {}).has(str(gmv["track"])):
			p.append("%s: gm_moves.%s.track '%s' is not a tracker" % [w, gmv["id"], gmv["track"]])
	for x in rs._list("skills", sid):
		for res_k in RulesetCustom.RESULTS:
			var eff = x.get("on_" + res_k, {}) if x is Dictionary else {}
			if eff is Dictionary and str(eff.get("status", "")) != "" and not st.has(str(eff["status"])):
				p.append("%s: skills.%s.on_%s.status '%s' is not a status" % [w, x.get("id", ""), res_k, eff["status"]])
	RulesetCustom._enum(p, w, "band_on", s.get("band_on", "value"), ["value", "margin"])
	var bands := rs._list("bands", sid)
	if bands.is_empty():
		p.append("%s: bands must list at least one band" % w)
	for i in bands.size():
		var b = bands[i]
		if not b is Dictionary:
			p.append("%s: bands[%d] must be an object" % [w, i])
			continue
		RulesetCustom._enum(p, w, "bands[%d].result" % i, b.get("result", ""), RulesetCustom.RESULTS)
		if not (b.has("min") or b.has("max") or b.has("values")):
			p.append("%s: bands[%d] needs min, max or values" % [w, i])
		if b.has("values") and not b["values"] is Array:
			p.append("%s: bands[%d].values must be a list of numbers" % [w, i])
	if fam == "pool_keep" and str(s.get("band_on", "value")) == "value":
		var old := rs.system_override
		rs.system_override = sid
		for v in range(1, maxi(int(res.get("die", 6)), 2) + 1):
			var hit := false
			for b in bands:
				if b is Dictionary and rs.band_for(v) == b:
					hit = true
			if not hit:
				p.append("%s: die face %d matches no band" % [w, v])
		rs.system_override = old
	var dif = s.get("difficulty", {})
	if not dif is Dictionary:
		dif = {}
	RulesetCustom._enum(p, w, "difficulty.mode", dif.get("mode", ""), ["ladder", "target"])
	if str(dif.get("mode", "")) == "ladder":
		var lad = dif.get("ladder", [])
		if not lad is Array or lad.is_empty():
			p.append("%s: difficulty.ladder must list rungs for mode ladder" % w)
		else:
			var last := -999999
			for r in lad:
				if int(r.get("max_dc", 0)) <= last:
					p.append("%s: difficulty.ladder max_dc must ascend" % w)
				last = int(r.get("max_dc", 0))
	var hp_count := 0
	for r in rs._list("resources", sid):
		var rid := str(r.get("id", ""))
		RulesetCustom._enum(p, w, "resources.%s.role" % rid, r.get("role", "meter"), ["hp", "meter"])
		if str(r.get("role", "meter")) == "hp":
			hp_count += 1
			continue
		RulesetCustom._enum(p, w, "resources.%s.refresh" % rid, r.get("refresh", "never"), ["long_rest", "never"])
		RulesetCustom._enum(p, w, "resources.%s.who" % rid, r.get("who", "party"), ["party", "all"])
		RulesetCustom._enum(p, w, "resources.%s.at_zero" % rid, r.get("at_zero", ""), ["", "down"])
		if not (int(r.get("min", 0)) <= int(r.get("start", 0)) and int(r.get("start", 0)) <= int(r.get("max", 0))):
			p.append("%s: resources.%s: min <= start <= max" % [w, rid])
		for sp in r.get("spend", []):
			RulesetCustom._enum(p, w, "resources.%s.spend.on" % rid, sp.get("on", ""), ["fail"])
			RulesetCustom._enum(p, w, "resources.%s.spend.effect" % rid, sp.get("effect", ""), ["reroll", "bump"])
	if hp_count != 1:
		p.append("%s: resources must have exactly one entry with role hp (has %d)" % [w, hp_count])
	var h = s.get("harm", {})
	if not h is Dictionary:
		h = {}
	RulesetCustom._enum(p, w, "harm.armor_mode", h.get("armor_mode", "steps"), ["steps", "reduce", "target"])
	if str(h.get("absorb", "")) != "" and rs._find("resources", str(h["absorb"]), sid).is_empty():
		p.append("%s: harm.absorb '%s' is not a resource" % [w, h["absorb"]])
	for th in h.get("thresholds", []):
		if not st.has(str(th.get("status", ""))):
			p.append("%s: harm.thresholds status '%s' is not a status" % [w, th.get("status", "")])
	RulesetCustom._enum(p, w, "harm.zero_hp", h.get("zero_hp", "down"), ["down", "stand"])
	var zt = h.get("zero_table", {})
	if zt is Dictionary:
		RulesetCustom._enum(p, w, "harm.zero_table.when", zt.get("when", "exact"), ["exact", "any"])
		var zi := 0
		for row in zt.get("rows", []):
			var zw := "harm.zero_table.rows[%d]" % zi
			zi += 1
			if not row is Dictionary:
				p.append("%s: %s must be a record" % [w, zw])
				continue
			if str(row.get("status", "")) != "" and not st.has(str(row["status"])):
				p.append("%s: %s.status '%s' is not a status" % [w, zw, row["status"]])
			for k in ["stat", "save"]:
				if str(row.get(k, "")) != "" and not str(row[k]) in ids:
					p.append("%s: %s.%s '%s' is not a stat or skill" % [w, zw, k, row[k]])
			RulesetCustom._enum(p, w, zw + ".max_hp_mode", row.get("max_hp_mode", "raise"), ["raise", "add", "set"])
			RulesetCustom._enum(p, w, zw + ".stat_mode", row.get("stat_mode", "raise"), ["raise", "add", "set"])
			for k in ["max_hp_dice", "stat_dice"]:
				if str(row.get(k, "")) != "" and RulesetCustom.parse_dice(str(row[k])).is_empty():
					p.append("%s: %s.%s '%s' is not a dice expression" % [w, zw, k, row[k]])
	var ov = h.get("overflow", {})
	if ov is Dictionary and str(ov.get("stat", "")) != "":
		if rs._find("stats", str(ov["stat"]), sid).is_empty():
			p.append("%s: harm.overflow.stat '%s' is not a stat" % [w, ov["stat"]])
		if str(ov.get("fail_status", "")) != "" and not st.has(str(ov["fail_status"])):
			p.append("%s: harm.overflow.fail_status '%s' is not a status" % [w, ov["fail_status"]])
	var rz = s.get("resolution", {})
	if rz is Dictionary:
		for nat in rz.get("natural", []):
			if not nat is Dictionary:
				p.append("%s: resolution.natural entries must be {face, result}" % w)
				continue
			RulesetCustom._enum(p, w, "resolution.natural.result", nat.get("result", ""), ["critical", "success", "partial", "fail", "fumble"])
	var c = s.get("combat", {})
	if not c is Dictionary:
		c = {}
	RulesetCustom._enum(p, w, "combat.partial_damage_rounding", c.get("partial_damage_rounding", "up"), ["up", "down"])
	RulesetCustom._enum(p, w, "combat.turn_order", c.get("turn_order", "party_first"), ["party_first", "roll"])
	RulesetCustom._enum(p, w, "combat.party_attack", c.get("party_attack", "roll"), ["roll", "auto"])
	RulesetCustom._enum(p, w, "combat.enemy_attack", c.get("enemy_attack", "target_defends"), ["target_defends", "roll", "auto"])
	RulesetCustom._enum(p, w, "combat.damage", c.get("damage", "weapon"), ["weapon", "by_band"])
	RulesetCustom._enum(p, w, "combat.critical_damage", c.get("critical_damage", "none"), ["none", "double", "max"])
	for k in ["default_skill", "defend_skill", "initiative_skill"]:
		if str(c.get(k, "")) != "" and not str(c[k]) in ids:
			p.append("%s: combat.%s '%s' is not a skill, tag or stat" % [w, k, c[k]])
	var op = c.get("on_partial_attack", {})
	if op is Dictionary and str(op.get("status", "")) != "" and not st.has(str(op["status"])):
		p.append("%s: combat.on_partial_attack.status '%s' is not a status" % [w, op["status"]])
	var adv = s.get("advancement", {})
	if adv is Dictionary:
		RulesetCustom._enum(p, w, "advancement.mode", adv.get("mode", "none"), ["none", "xp", "milestone"])
	for tid in s.get("trackers", {}):
		if int(s["trackers"][tid].get("max", 0)) <= 0:
			p.append("%s: trackers.%s.max must be > 0" % [w, tid])
	var cr = s.get("creator", {})
	if cr is Dictionary and not cr.has("steps"):
		RulesetCustom._enum(p, w, "creator.mode", cr.get("mode", "array"), ["array", "point_buy"])
	_validate_lists(rs, w, s, p, ab, it, st, ids)
	_validate_effects(rs, sid, w, s, p, ab, it, st, ids)
	_validate_steps(rs, w, s, p, ids)
	if adv is Dictionary and str(adv.get("pick_list", "")) != "" and RulesetCustom._find_in(s, "lists", str(adv["pick_list"])).is_empty():
		p.append("%s: advancement.pick_list '%s' is not a list" % [w, adv["pick_list"]])
	if adv is Dictionary:
		RulesetCustom._enum(p, w, "advancement.rank_cap", adv.get("rank_cap", "fixed"), ["fixed", "stat"])
	if adv is Dictionary and adv.get("per_level", {}) is Dictionary and int(adv.get("per_level", {}).get("picks", 0)) > 0 \
			and str(adv.get("pick_list", "")) == "":
		p.append("%s: advancement.per_level.picks needs advancement.pick_list" % w)
	var hpf := str(h.get("hp_field", "hp"))
	for bid in s.get("backgrounds", {}):
		var bsk := str(s["backgrounds"][bid].get("skill", ""))
		if bsk != "" and not bsk in ids:
			p.append("%s: backgrounds.%s.skill '%s' unknown" % [w, bid, bsk])
		var bit = s["backgrounds"][bid].get("items", [])
		if not bit is Array:
			p.append("%s: backgrounds.%s.items must be a list of item ids" % [w, bid])
		else:
			for iid in bit:
				if not it.has(str(iid)):
					p.append("%s: backgrounds.%s.items: '%s' is not an item" % [w, bid, iid])
	var classes = s.get("classes", {})
	if not classes is Dictionary or classes.is_empty():
		p.append("%s: classes must define at least one class" % w)
		classes = {}
	for cid in classes:
		var cd: Dictionary = classes[cid]
		if int(cd.get(hpf, 0)) <= 0:
			p.append("%s: classes.%s.%s (harm.hp_field) must be > 0" % [w, cid, hpf])
		for sk in cd.get("skills", []):
			if not str(sk) in ids:
				p.append("%s: classes.%s skill '%s' unknown" % [w, cid, sk])
		for a in cd.get("levels", {}).get("1", {}).get("abilities", []):
			if not ab.has(str(a)):
				p.append("%s: classes.%s: unknown ability '%s'" % [w, cid, a])
		for slot in cd.get("equipment", {}):
			var iid := str(cd["equipment"][slot])
			if not it.has(iid) or str(it[iid].get("slot", "")) != str(slot):
				p.append("%s: classes.%s: '%s' is not a %s item" % [w, cid, iid, slot])
		for pick in cd.get("picks", []):
			for o in pick.get("options", []):
				for iid in o.get("items", {}):
					if not it.has(str(iid)):
						p.append("%s: classes.%s pick: unknown item '%s'" % [w, cid, iid])
				for a in o.get("abilities", []):
					if not ab.has(str(a)):
						p.append("%s: classes.%s pick: unknown ability '%s'" % [w, cid, a])
		if not un.has(cid):
			p.append("%s: class %s has no sample unit with the same id" % [w, cid])


static func _validate_lists(rs: RulesetCustom, w: String, s: Dictionary, p: Array, ab: Dictionary, it: Dictionary, st: Dictionary, ids: PackedStringArray) -> void:
	var v = s.get("lists", [])
	if not v is Array:
		p.append("%s: lists must be a list" % w)
		return
	var seen := {}
	for i in v.size():
		var l = v[i]
		var where := "lists[%d]" % i
		if not l is Dictionary or str(l.get("id", "")) == "":
			p.append("%s: %s.id is required" % [w, where])
			continue
		if seen.has(str(l["id"])):
			p.append("%s: %s.id '%s' is used twice" % [w, where, l["id"]])
		seen[str(l["id"])] = true
		var eseen := {}
		var entries = l.get("entries", [])
		if not entries is Array or entries.is_empty():
			p.append("%s: %s.entries must be a non-empty list" % [w, where])
			continue
		for j in entries.size():
			var e = entries[j]
			var ew := "%s.entries[%d]" % [where, j]
			if not e is Dictionary or str(e.get("id", "")) == "":
				p.append("%s: %s.id is required" % [w, ew])
				continue
			if eseen.has(str(e["id"])):
				p.append("%s: %s.id '%s' is used twice" % [w, ew, e["id"]])
			eseen[str(e["id"])] = true
			for a in e.get("abilities", []):
				if not ab.has(str(a)):
					p.append("%s: %s: unknown ability '%s'" % [w, ew, a])
			for iid in e.get("items", {}):
				if not it.has(str(iid)):
					p.append("%s: %s: unknown item '%s'" % [w, ew, iid])
			if str(e.get("status", "")) != "" and not st.has(str(e["status"])):
				p.append("%s: %s: unknown status '%s'" % [w, ew, e["status"]])
			if str(e.get("skill", "")) != "" and not str(e["skill"]) in ids:
				p.append("%s: %s: unknown skill '%s'" % [w, ew, e["skill"]])


## creator.steps (format 3): types, the fields each type needs, references to stats/skills/tags/lists/resources.
static func _validate_steps(rs: RulesetCustom, w: String, s: Dictionary, p: Array, ids: PackedStringArray) -> void:
	var cr = s.get("creator", {})
	if not cr is Dictionary or not cr.has("steps"):
		return
	if not cr["steps"] is Array:
		p.append("%s: creator.steps must be a list" % w)
		return
	var stat_ids: Array = s.get("stats", []).map(func(x): return str(x.get("id", "")) if x is Dictionary else "")
	var skill_ids: Array = s.get("skills", []).map(func(x): return str(x.get("id", "")) if x is Dictionary else "")
	var tag_ids: Array = s.get("tags", []).map(func(x): return str(x.get("id", "")) if x is Dictionary else "")
	var meter_ids: Array = s.get("resources", []).filter(func(x): return x is Dictionary and str(x.get("role", "meter")) == "meter").map(func(x): return str(x.get("id", "")))
	var seen := {}
	for i in cr["steps"].size():
		var stp = cr["steps"][i]
		var sw := "%s: creator.steps[%d]" % [w, i]
		if not stp is Dictionary:
			p.append("%s must be a record" % sw)
			continue
		var sid := str(stp.get("id", ""))
		if sid == "":
			p.append("%s.id is required" % sw)
		elif seen.has(sid):
			p.append("%s.id '%s' is used twice" % [sw, sid])
		seen[sid] = true
		var t := str(stp.get("type", ""))
		if not t in RulesetCustom.STEP_TYPES:
			p.append("%s.type '%s' must be one of %s" % [sw, t, ", ".join(RulesetCustom.STEP_TYPES)])
			continue
		match t:
			"class":
				if s.get("classes", {}).is_empty():
					p.append("%s: a class step needs classes" % sw)
			"background":
				if s.get("backgrounds", {}).is_empty():
					p.append("%s: a background step needs backgrounds" % sw)
			"stats":
				if stat_ids.is_empty():
					p.append("%s: a stats step needs stats" % sw)
				var mode := str(stp.get("mode", "fixed"))
				if not mode in RulesetCustom.STAT_MODES:
					p.append("%s.mode '%s' must be one of %s" % [sw, mode, ", ".join(RulesetCustom.STAT_MODES)])
				match mode:
					"array":
						if stp.get("array", []).size() != stat_ids.size():
							p.append("%s.array must have one value per stat (%d)" % [sw, stat_ids.size()])
					"point_buy":
						if int(stp.get("points", 0)) <= 0:
							p.append("%s.points must be > 0" % sw)
						if int(stp.get("min", 0)) > int(stp.get("max", 0)):
							p.append("%s: min must be <= max" % sw)
						var cost = stp.get("cost", [])
						if cost is Array and not cost.is_empty():
							for v in range(int(stp.get("min", 0)), int(stp.get("max", 0)) + 1):
								if not cost.any(func(c): return c is Dictionary and int(c.get("value", -999)) == v):
									p.append("%s.cost has no entry for value %d" % [sw, v])
					"roll":
						if RulesetCustom.parse_dice(str(stp.get("dice", ""))).is_empty():
							p.append("%s.dice '%s' is not dice (NdX or NdX+M)" % [sw, stp.get("dice", "")])
			"skills":
				RulesetCustom._enum(p, w, "creator.steps[%d].mode" % i, stp.get("mode", "pick"), ["pick", "ranks"])
				for k in stp.get("from", []):
					if not str(k) in skill_ids:
						p.append("%s.from: unknown skill '%s'" % [sw, k])
				if str(stp.get("mode", "pick")) == "pick" and int(stp.get("count", 0)) <= 0:
					p.append("%s.count must be > 0" % sw)
				if str(stp.get("mode", "pick")) == "ranks" and int(stp.get("budget", 0)) <= 0:
					p.append("%s.budget must be > 0" % sw)
			"tags":
				var slots = stp.get("slots", [])
				if not slots is Array or slots.is_empty():
					p.append("%s.slots must list at least one tag slot" % sw)
				else:
					for sl in slots:
						if not sl is Dictionary or not str(sl.get("tag", "")) in tag_ids:
							p.append("%s.slots: '%s' is not a tag" % [sw, sl.get("tag", "") if sl is Dictionary else sl])
			"gear", "picks":
				var mode := str(stp.get("mode", "list")) if t == "gear" else "list"
				if t == "gear":
					RulesetCustom._enum(p, w, "creator.steps[%d].mode" % i, mode, ["list", "text"])
				if mode == "list" and RulesetCustom._find_in(s, "lists", str(stp.get("list", ""))).is_empty():
					p.append("%s.list '%s' is not a list" % [sw, stp.get("list", "")])
				if int(stp.get("count", 0)) <= 0:
					p.append("%s.count must be > 0" % sw)
			"resources":
				for r in stp.get("resources", []):
					if not str(r) in meter_ids:
						p.append("%s.resources: '%s' is not a meter" % [sw, r])
			"text":
				var fields = stp.get("fields", [])
				if not fields is Array or fields.is_empty():
					p.append("%s.fields must list at least one field" % sw)
				else:
					for f in fields:
						if not f is Dictionary or str(f.get("id", "")) == "":
							p.append("%s.fields: each field needs an id" % sw)


## The effects language (scripts/rulesets/custom/effects.gd) on every pick this system defines: list entries,
## class features, FitD specials, Fate stunts, its statuses (Lancer talents), abilities' "pick_effects",
## items' "effects" (when an array).
static func _validate_effects(rs: RulesetCustom, sid: String, w: String, s: Dictionary, p: Array, ab: Dictionary, it: Dictionary, st: Dictionary, ids: PackedStringArray) -> void:
	var known := {"resources": ["hp", "xp"], "statuses": st.keys(), "checks": [], "stats": []}
	for x in s.get("stats", []):
		if x is Dictionary:
			known["stats"].append(str(x.get("id", "")))
	for r in s.get("resources", []):
		if r is Dictionary:
			known["resources"].append(str(r.get("id", "")))
	if s.has("fitd"):
		known["resources"].append_array(["stress", "xp"])
	if s.has("fate_core"):
		known["resources"].append("fp")
	if s.has("lancer"):
		known["resources"].append_array(["heat", "stress", "structure"])
	if not ids.is_empty():
		var ck: Array = Array(ids) + ["attack"]
		for aid in ab:
			ck.append(str(aid))
			ck.append(str(aid).trim_prefix(sid + "_"))
		known["checks"] = ck
	var L = s.get("lists", [])
	for l in (L if L is Array else []):
		if l is Dictionary:
			for e in l.get("entries", []):
				if e is Dictionary:
					p.append_array(CustomEffects.validate("%s: lists.%s.%s" % [w, l.get("id", ""), e.get("id", "")], e.get("effects", null), known))
					var upl = e.get("upgrades", [])
					if not upl is Array:
						p.append("%s: lists.%s.%s.upgrades must be an array" % [w, l.get("id", ""), e.get("id", "")])
						continue
					for ui in upl.size():
						if upl[ui] is Dictionary:
							p.append_array(CustomEffects.validate("%s: lists.%s.%s.upgrades[%d]" % [w, l.get("id", ""), e.get("id", ""), ui], upl[ui].get("effects", null), known))
	var pc = s.get("advancement", {}).get("purchase", null) if s.get("advancement", {}) is Dictionary else null
	if pc != null:
		var lids: Array = (L if L is Array else []).map(func(x): return str(x.get("id", "")) if x is Dictionary else "")
		if not pc is Dictionary or not str(pc.get("list", "")) in lids:
			p.append("%s: advancement.purchase.list must name a lists id" % w)
	var C = s.get("classes", [])
	for c in (C.values() if C is Dictionary else C if C is Array else []):
		var lvs = c.get("levels", {}) if c is Dictionary else {}
		if lvs is Dictionary:
			for lv in lvs:
				var L2 = lvs[lv]
				for ft in (L2.get("features", []) if L2 is Dictionary else []):
					if ft is Dictionary:
						p.append_array(CustomEffects.validate("%s: classes.%s.levels.%s.%s" % [w, c.get("id", ""), lv, ft.get("name", "")], ft.get("effects", null), known))
	var pbs = s.get("fitd", {}).get("playbooks", {}) if s.get("fitd", {}) is Dictionary else {}
	for pid in (pbs if pbs is Dictionary else {}):
		var sps = pbs[pid].get("specials", {}) if pbs[pid] is Dictionary else {}
		for spid in (sps if sps is Dictionary else {}):
			p.append_array(CustomEffects.validate("%s: fitd.playbooks.%s.specials.%s" % [w, pid, spid], sps[spid].get("effects", null) if sps[spid] is Dictionary else null, known))
	var fc = s.get("fate_core", {})
	for stt in (fc.get("stunts", []) if fc is Dictionary else []):
		if stt is Dictionary:
			p.append_array(CustomEffects.validate("%s: fate_core.stunts.%s" % [w, stt.get("id", "")], stt.get("effects", null), known))
	var pe = s.get("pick_effects", {})
	if not pe is Dictionary:
		p.append("%s: pick_effects must be an object {id: [effects]}" % w)
		pe = {}
	var lt = s.get("lancer", {}).get("talents", {}) if s.get("lancer", {}) is Dictionary else {}
	for k in pe:
		if str(k).begins_with("_"):
			continue
		if not (st.has(k) or ab.has(k) or it.has(k) or (lt is Dictionary and lt.has(k))):
			p.append("%s: pick_effects.%s is not a status, ability, item or talent" % [w, k])
		p.append_array(CustomEffects.validate("%s: pick_effects.%s" % [w, k], pe[k], known))

