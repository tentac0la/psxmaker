@tool
extends RefCounted
## Trackers and dialogue events (RulesetCustom).
## Split out of scripts/rulesets/custom/ruleset.gd: static functions taking the RulesetCustom as `rs`;
## %s keeps a forward with the same signature for each.

static func _flag_prefix(rs: RulesetCustom) -> String:
	return str(rs.sys().get("tracker_flag_prefix", "track_"))


static func track_value(rs: RulesetCustom, tid: String) -> int:
	var gs = rs._gs()
	var def: Dictionary = rs._sec("trackers").get(tid, {})
	return int(gs.flags.get(_flag_prefix(rs) + tid, int(def.get("start", 0)))) if gs else 0


static func track(rs: RulesetCustom, tid: String, add: int) -> Array:
	var gs = rs._gs()
	var def: Dictionary = rs._sec("trackers").get(tid, {})
	if gs == null or def.is_empty():
		return []
	var mx := int(def.get("max", 4))
	var v := clampi(track_value(rs, tid) + add, 0, mx)
	gs.set_flag(_flag_prefix(rs) + tid, v)
	if v >= mx:
		gs.set_flag("%s%s_full" % [_flag_prefix(rs), tid], true)
	return ["%s: %d / %d%s" % [def.get("name", tid), v, mx, " (full!)" if v >= mx else ""]]


## {"clock": id, "add": n} | {"harm": n, "who": "leader"|"all"} | {"resource": id, "add": n} | {<meter id>: n}
static func dialogue_event(rs: RulesetCustom, ev: Dictionary, party: Array) -> Array:
	if rs._eng:
		return rs._eng.dialogue_event(ev, party)
	var out: Array = []
	if rs._fc and ev.has("do"):   # compel / fate points
		return rs._fc.dialogue_event(ev, party)
	if rs._pc and ev.has("sanity"):
		out.append_array(rs._pc.dialogue_event(ev, party))
	if rs._ch and ev.has("do"):   # progress tracks, oracles, meters (challenge family)
		return rs._ch.dialogue_event(ev, party)
	if ev.has("clock") or ev.has("track"):   # "track" = the coded PbtA spelling
		out.append_array(track(rs, str(ev.get("clock", ev.get("track", ""))), int(ev.get("add", 1))))
	if ev.has("harm"):
		var who: Array = party.filter(func(u): return u.alive)
		if str(ev.get("who", "leader")) != "all" and not who.is_empty():
			who = [who[0]]
		for u in who:
			out.append("%s takes %d harm." % [u.display_name, u.take_damage(int(ev["harm"]))])
	if bool(ev.get("advance", false)):   # a milestone: every party member gains a level
		for u in party:
			if rs.advance(u):
				out.append("%s reaches level %d." % [u.display_name, u.level])
	for r in rs.meters():
		var rid := str(r["id"])
		var amount := 0
		if str(ev.get("resource", "")) == rid:
			amount = int(ev.get("add", 1))
		elif ev.has(rid):
			amount = int(ev[rid])
		else:
			continue
		for u in party:
			if rs._holds(u, r):
				rs.set_meter(u, rid, rs.meter(u, rid) + amount)
		out.append("%s %+d for the party." % [r.get("name", rid), amount])
	return out
