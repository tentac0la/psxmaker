class_name CustomCreator
extends RefCounted
## The state and rules of a form-defined character creator (system.json "creator.steps", format 3;
## docs/system_format.md). No UI here: scripts/rulesets/custom/creator.gd draws it, the tests drive it directly.
## values: step id -> the step's value (shape per type, see default_value()).

var rs: RulesetCustom
var name := ""
var look: Dictionary = {}
var cls := ""
var background := ""
var class_picks: Dictionary = {}   # a class's own picks (classes[].picks): pick id -> option id
var values: Dictionary = {}
var rerolls_left: Dictionary = {}  # roll steps: step id -> rerolls left


func _init(ruleset: RulesetCustom) -> void:
	rs = ruleset
	reset()


func reset() -> void:
	name = ""
	cls = rs.default_class()
	background = ""
	var bgs: Array = rs.backgrounds().keys()
	if not bgs.is_empty():
		background = str(bgs[0])
	class_picks = {}
	values = {}
	rerolls_left = {}
	for st in steps():
		values[str(st.get("id", ""))] = default_value(st)
		if str(st.get("type", "")) == "stats" and str(st.get("mode", "")) == "roll":
			rerolls_left[str(st["id"])] = int(st.get("rerolls", 0))
	_fill_class_picks()


func steps() -> Array:
	return rs.creator_steps()


func step(id: String) -> Dictionary:
	for st in steps():
		if str(st.get("id", "")) == id:
			return st
	return {}


func stat_ids(st: Dictionary) -> Array:
	return rs._list("stats").map(func(x): return str(x.get("id", "")))


func _stat_def(sid: String) -> Dictionary:
	return rs._find("stats", sid)


## The starting value of a step.
## stats: {stat: n}   skills pick: [ids]   skills ranks: {skill: n}   tags: {tag: text}   gear list / picks: [entry ids]
## gear text: [strings]   resources: {meter: n}   text: {field: text}   name_look/class/background: null (fields above).
func default_value(st: Dictionary) -> Variant:
	match str(st.get("type", "")):
		"stats":
			var out := {}
			var ids := stat_ids(st)
			match str(st.get("mode", "fixed")):
				"array":
					var arr: Array = st.get("array", [])
					for i in ids.size():
						out[ids[i]] = int(arr[i]) if i < arr.size() else 0
				"point_buy":
					for sid in ids:
						out[sid] = int(st.get("min", 0))
				"roll":
					return {}   # not rolled yet
				_:
					for sid in ids:
						out[sid] = int(_stat_def(sid).get("default", 0))
			return out
		"skills":
			return {} if str(st.get("mode", "pick")) == "ranks" else []
		"tags":
			var t := {}
			for sl in st.get("slots", []):
				t[str(sl.get("tag", ""))] = ""
			return t
		"gear":
			if str(st.get("mode", "list")) == "text":
				var g: Array = []
				g.resize(int(st.get("count", 1)))
				g.fill("")
				return g
			return []
		"picks":
			return []
		"resources":
			var r := {}
			for rid in resource_ids(st):
				r[rid] = int(rs._find("resources", rid).get("start", 0))
			return r
		"text":
			var tx := {}
			for f in st.get("fields", []):
				tx[str(f.get("id", ""))] = ""
			return tx
	return null


func resource_ids(st: Dictionary) -> Array:
	var ids: Array = st.get("resources", [])
	if ids.is_empty():
		ids = rs.meters().map(func(r): return str(r.get("id", "")))
	return ids.map(func(x): return str(x))


func skill_choices(st: Dictionary) -> Array:
	var ids: Array = st.get("from", [])
	if ids.is_empty():
		ids = rs._list("skills").map(func(x): return str(x.get("id", "")))
	return ids.map(func(x): return str(x))


func list_entries(st: Dictionary) -> Array:
	return rs.pick_list(str(st.get("list", ""))).get("entries", [])


func set_value(id: String, v: Variant) -> void:
	values[id] = v


func set_class(c: String) -> void:
	cls = c
	class_picks = {}
	_fill_class_picks()


func _fill_class_picks() -> void:
	for pk in rs.class_table().get(cls, {}).get("picks", []):
		var opts: Array = pk.get("options", [])
		if not opts.is_empty() and not class_picks.has(str(pk.get("id", ""))):
			class_picks[str(pk.get("id", ""))] = str(opts[0].get("id", ""))


# --- Stats ---------------------------------------------------------------------------------------------

func points_spent(st: Dictionary, vals: Dictionary) -> int:
	var n := 0
	for sid in vals:
		n += RulesetCustom.point_cost(st, int(vals[sid]))
	return n


## Point buy: change one stat by d if it stays in min..max and the budget. Returns whether it changed.
func buy(step_id: String, sid: String, d: int) -> bool:
	var st := step(step_id)
	var vals: Dictionary = values.get(step_id, {}).duplicate()
	var v := int(vals.get(sid, int(st.get("min", 0)))) + d
	if v < int(st.get("min", 0)) or v > int(st.get("max", 99)):
		return false
	vals[sid] = v
	if points_spent(st, vals) > int(st.get("points", 0)):
		return false
	values[step_id] = vals
	return true


## Array: swap a stat's value with the next (d=+1) or previous array value; the array stays a permutation.
func cycle_array(step_id: String, sid: String, d: int) -> void:
	var st := step(step_id)
	var vals: Dictionary = values.get(step_id, {}).duplicate()
	var arr: Array = st.get("array", []).map(func(x): return int(x))
	arr.sort()
	var uniq: Array = []
	for x in arr:
		if not x in uniq:
			uniq.append(x)
	if uniq.is_empty():
		return
	var want: int = uniq[wrapi(uniq.find(int(vals.get(sid, uniq[0]))) + d, 0, uniq.size())]
	for other in vals:   # give the other stat holding `want` this stat's old value
		if other != sid and int(vals[other]) == want:
			vals[other] = int(vals[sid])
			break
	vals[sid] = want
	values[step_id] = vals


## Roll every stat with the step's dice. seed >= 0 makes it repeatable (tests); a reroll spends one of `rerolls`.
func roll(step_id: String, seed := -1) -> bool:
	var st := step(step_id)
	var dice := RulesetCustom.parse_dice(str(st.get("dice", "")))
	if dice.is_empty():
		return false
	var first: bool = (values.get(step_id, {}) as Dictionary).is_empty()
	if not first:
		if int(rerolls_left.get(step_id, 0)) <= 0:
			return false
		rerolls_left[step_id] = int(rerolls_left[step_id]) - 1
	var rng := RandomNumberGenerator.new()
	if seed >= 0:
		rng.seed = seed
	else:
		rng.randomize()
	var vals := {}
	for sid in stat_ids(st):
		var t: int = int(dice[2])
		for i in int(dice[0]):
			t += rng.randi_range(1, int(dice[1]))
		var sd := _stat_def(sid)
		vals[sid] = clampi(t, int(sd.get("min", -999)), int(sd.get("max", 999)))
	values[step_id] = vals
	return true


func final_stats() -> Dictionary:
	var out := {}
	for s in rs._list("stats"):
		out[str(s["id"])] = int(s.get("default", 0))
	for st in steps():
		if str(st.get("type", "")) == "stats":
			out.merge(values.get(str(st["id"]), {}), true)
	return out


# --- Validation -----------------------------------------------------------------------------------------

## Why a step is not done yet ("" = fine). Budgets and limits apply even to optional steps.
func step_problem(st: Dictionary) -> String:
	var id := str(st.get("id", ""))
	var req := bool(st.get("required", false))
	var v = values.get(id)
	var title := str(st.get("title", id))
	match str(st.get("type", "")):
		"name_look":
			if req and name.strip_edges() == "":
				return "%s: give a name" % title
		"class":
			if not rs.creator_classes().has(cls):
				return "%s: pick a class" % title
		"background":
			if req and not rs.backgrounds().has(background):
				return "%s: pick a background" % title
		"stats":
			var vals: Dictionary = v if v is Dictionary else {}
			match str(st.get("mode", "fixed")):
				"array":
					var want: Array = st.get("array", []).map(func(x): return int(x))
					var have: Array = vals.values().map(func(x): return int(x))
					want.sort()
					have.sort()
					if want != have:
						return "%s: use each value once" % title
				"point_buy":
					var left := int(st.get("points", 0)) - points_spent(st, vals)
					if left < 0:
						return "%s: %d point(s) over budget" % [title, -left]
					for sid in vals:
						if int(vals[sid]) < int(st.get("min", 0)) or int(vals[sid]) > int(st.get("max", 99)):
							return "%s: %s must be %d-%d" % [title, sid, int(st.get("min", 0)), int(st.get("max", 99))]
					if req and bool(st.get("spend_all", false)) and left > 0:
						return "%s: %d point(s) left to spend" % [title, left]
				"roll":
					if vals.is_empty():
						return "%s: roll your stats" % title
		"skills":
			if str(st.get("mode", "pick")) == "ranks":
				var ranks: Dictionary = v if v is Dictionary else {}
				var used := 0
				for k in ranks:
					used += int(ranks[k])
					if int(ranks[k]) > int(st.get("max_rank", 99)):
						return "%s: at most %d rank(s) in a skill" % [title, int(st.get("max_rank", 99))]
				if used > int(st.get("budget", 0)):
					return "%s: %d rank(s) over budget" % [title, used - int(st.get("budget", 0))]
				if req and used < int(st.get("budget", 0)):
					return "%s: %d rank(s) left" % [title, int(st.get("budget", 0)) - used]
			else:
				var n: int = (v as Array).size() if v is Array else 0
				if n > int(st.get("count", 0)):
					return "%s: pick at most %d" % [title, int(st.get("count", 0))]
				if req and n < int(st.get("count", 0)):
					return "%s: pick %d (%d chosen)" % [title, int(st.get("count", 0)), n]
		"tags":
			var tags: Dictionary = v if v is Dictionary else {}
			var ml := int(st.get("max_length", 0))
			for sl in st.get("slots", []):
				var txt := str(tags.get(str(sl.get("tag", "")), "")).strip_edges()
				var nm := str(rs._find("tags", str(sl.get("tag", ""))).get("name", sl.get("tag", "")))
				if ml > 0 and txt.length() > ml:
					return "%s: %s is longer than %d" % [title, nm, ml]
				if req and txt == "" and not bool(sl.get("optional", false)):
					return "%s: write a %s" % [title, nm]
		"gear", "picks":
			var arr: Array = v if v is Array else []
			var filled := arr.filter(func(x): return str(x).strip_edges() != "")
			if filled.size() > int(st.get("count", 0)):
				return "%s: at most %d" % [title, int(st.get("count", 0))]
			var ml := int(st.get("max_length", 0))
			if ml > 0 and filled.any(func(x): return str(x).length() > ml):
				return "%s: an entry is longer than %d" % [title, ml]
			if req and filled.size() < int(st.get("count", 0)):
				return "%s: choose %d (%d so far)" % [title, int(st.get("count", 0)), filled.size()]
		"resources":
			var res: Dictionary = v if v is Dictionary else {}
			var total := 0
			for rid in res:
				var r := rs._find("resources", str(rid))
				if int(res[rid]) < int(r.get("min", 0)) or int(res[rid]) > int(r.get("max", 99)):
					return "%s: %s must be %d-%d" % [title, r.get("name", rid), int(r.get("min", 0)), int(r.get("max", 99))]
				total += int(res[rid])
			if int(st.get("budget", 0)) > 0 and total > int(st.get("budget", 0)):
				return "%s: %d over the total of %d" % [title, total - int(st.get("budget", 0)), int(st.get("budget", 0))]
		"text":
			var tx: Dictionary = v if v is Dictionary else {}
			var ml := int(st.get("max_length", 0))
			for f in st.get("fields", []):
				var txt := str(tx.get(str(f.get("id", "")), "")).strip_edges()
				if ml > 0 and txt.length() > ml:
					return "%s: %s is longer than %d" % [title, f.get("label", f.get("id", "")), ml]
				if req and txt == "" and not bool(f.get("optional", false)):
					return "%s: fill in %s" % [title, f.get("label", f.get("id", ""))]
	return ""


func problems() -> Array:
	var out: Array = []
	for st in steps():
		var pr := step_problem(st)
		if pr != "":
			out.append(pr)
	return out


func can_begin() -> bool:
	return problems().is_empty()


# --- Result ----------------------------------------------------------------------------------------------

## The finished character as a units.json entry: rules state (stats, tags, text, gear, ranks, meters, abilities)
## under "rs" (the unit copies it into Unit.rs), items to start with under "start_items".
func build_def() -> Dictionary:
	var r := {}
	var stats := final_stats()
	if not stats.is_empty():
		r["stats"] = stats
	var skills: Array = []
	var items: Dictionary = {}
	var passives: Array = []
	for st in steps():
		var id := str(st.get("id", ""))
		var v = values.get(id)
		match str(st.get("type", "")):
			"skills":
				if v is Dictionary:
					var ranks: Dictionary = r.get("skill_ranks", {})
					for k in v:
						if int(v[k]) > 0:
							ranks[str(k)] = int(ranks.get(str(k), 0)) + int(v[k])
					r["skill_ranks"] = ranks
				elif v is Array:
					for k in v:
						if not str(k) in skills:
							skills.append(str(k))
			"tags":
				var tags: Dictionary = r.get("tags", {})
				for k in v:
					if str(v[k]).strip_edges() != "":
						tags[str(k)] = str(v[k]).strip_edges()
				r["tags"] = tags
			"text":
				var tx: Dictionary = r.get("text", {})
				for k in v:
					tx[str(k)] = str(v[k]).strip_edges()
				r["text"] = tx
			"resources":
				for k in v:
					r[str(k)] = int(v[k])
			"gear", "picks":
				if str(st.get("type", "")) == "gear" and str(st.get("mode", "list")) == "text":
					var g: Array = r.get("gear", [])
					for x in v:
						if str(x).strip_edges() != "":
							g.append(str(x).strip_edges())
					r["gear"] = g
					continue
				var lid := str(st.get("list", ""))
				var taken: Array = r.get("picks", [])
				for eid in v:
					var e := rs.list_entry(lid, str(eid))
					if e.is_empty():
						continue
					taken.append(str(eid))
					RulesetCustom.grant_entry(r, e)
					for iid in e.get("items", {}):
						items[str(iid)] = int(items.get(str(iid), 0)) + int(e["items"][iid])
					if str(e.get("status", "")) != "":
						passives.append(str(e["status"]))
					if str(rs.pick_list(lid).get("kind", "")) == "text":   # plain words: kept like free-text gear
						var g2: Array = r.get("gear", [])
						g2.append(str(e.get("name", eid)))
						r["gear"] = g2
				r["picks"] = taken
	var has_name_look := steps().any(func(s): return str(s.get("type", "")) == "name_look")
	var nm := name.strip_edges()
	var def := {
		"name": nm if nm != "" else "Hero", "class": cls, "level": 1, "color": "#e8d27a",
		"skills": skills, "stats": stats.duplicate(),
		"equipment": rs.class_table().get(cls, {}).get("equipment", {}).duplicate(),
		"rs": r,
		"_creator": {"values": values.duplicate(true), "background": background, "class_picks": class_picks.duplicate(), "look": has_name_look},
	}
	if has_name_look and not look.is_empty():
		def["appearance"] = look.duplicate(true)
		def["species"] = str(look.get("species", "human"))
	if not passives.is_empty():
		def["passives"] = passives
	var picks := class_picks.duplicate()
	if rs.backgrounds().has(background) and steps().any(func(s): return str(s.get("type", "")) == "background"):
		picks["background"] = background
		def["background"] = background
		for iid in rs.backgrounds()[background].get("items", []):   # starting gear the background brings
			items[str(iid)] = int(items.get(str(iid), 0)) + 1
	rs.creator_finish(def, picks)
	var start: Dictionary = def.get("start_items", {})
	for iid in items:
		start[iid] = int(start.get(iid, 0)) + int(items[iid])
	if not start.is_empty():
		def["start_items"] = start
	return def


## Bring back a character this creator made (its "_creator" record).
func load_def(def: Dictionary) -> void:
	reset()
	name = str(def.get("name", ""))
	if rs.creator_classes().has(str(def.get("class", ""))):
		cls = str(def["class"])
	var cr: Dictionary = def.get("_creator", {})
	background = str(cr.get("background", def.get("background", background)))
	class_picks = cr.get("class_picks", {}).duplicate()
	_fill_class_picks()
	var vals: Dictionary = cr.get("values", {})
	for k in vals:
		if values.has(k):
			values[k] = vals[k].duplicate(true) if (vals[k] is Dictionary or vals[k] is Array) else vals[k]
	if def.has("appearance"):
		look = def["appearance"].duplicate(true)
