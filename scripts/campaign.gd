@tool
class_name Campaign
## Campaigns (data/campaigns.json): adventures chained into chapters. This file is the editor-safe half:
## pure functions over dictionaries (no autoloads), used by GameState/main at runtime, by Story > Campaigns,
## by the data validator and by scripts/tests/campaign_test.gd. Format and rules: README "Campaigns".
##
## A campaign: {name, desc, credit, start (adventure id), ending: {title, text}, carry: {...},
##   chapters: [{adventure, title, intro, carry?: {...}, next: [{to: adventure id | "end", if, label, choice?}]}]}
## A chapter is named by its adventure (each adventure appears once per campaign; "to" names it).

const PATH := "res://data/campaigns.json"
const END := "end"
## What carries from one chapter to the next unless the campaign (or the chapter being entered) says otherwise.
## party: the protagonist (true = only when the next chapter runs on the same ruleset+system/pack; "always" = even
## across systems; false = never). companions: the recruited roster, same rule. level: true keeps the units' levels
## and progress, "reset" starts at the next adventure's own level, a number starts the party at that level.
## xp: keep party XP. gold: add the carried gold to the next adventure's starting gold. items: "all" | "none" |
## [item ids] (added to the starting kit; ids the next system doesn't know are dropped). flags: "all" | "none" |
## [names, or prefixes ending in "*"]. adventure_complete_* and campaign_* flags always carry.
const CARRY_DEFAULT := {"party": true, "companions": true, "level": true, "xp": true, "gold": true, "items": "all", "flags": "all"}
const CARRY_KEYS := ["party", "companions", "level", "xp", "gold", "items", "flags"]
const ALWAYS_FLAGS := ["adventure_complete_", "campaign_"]
const _KEYWORDS := ["and", "or", "not", "true", "false"]
const BUILTIN_NAMES := ["gold", "party_xp", "party_level", "party_passive_perception"]


static func table() -> Dictionary:
	var out := {}
	var t := GameData.table("campaigns")
	for k in t:
		if not str(k).begins_with("_") and t[k] is Dictionary:
			out[str(k)] = t[k]
	return out


static func get_campaign(id: String) -> Dictionary:
	return table().get(id, {})


static func chapters(c: Dictionary) -> Array:
	var out: Array = []
	for ch in c.get("chapters", []):
		if ch is Dictionary:
			out.append(ch)
	return out


static func chapter(c: Dictionary, adv: String) -> Dictionary:
	for ch in chapters(c):
		if str(ch.get("adventure", "")) == adv:
			return ch
	return {}


static func chapter_index(c: Dictionary, adv: String) -> int:
	var chs := chapters(c)
	for i in chs.size():
		if str(chs[i].get("adventure", "")) == adv:
			return i
	return -1


static func start_of(c: Dictionary) -> String:
	var s := str(c.get("start", ""))
	if s == "" and not chapters(c).is_empty():
		s = str(chapters(c)[0].get("adventure", ""))
	return s


## The carry rules for entering chapter `adv`: defaults, then the campaign's "carry", then that chapter's "carry".
static func carry_for(c: Dictionary, adv: String) -> Dictionary:
	var out: Dictionary = CARRY_DEFAULT.duplicate(true)
	var base = c.get("carry", {})
	if base is Dictionary:
		out.merge(base, true)
	var own = chapter(c, adv).get("carry", {})
	if own is Dictionary:
		out.merge(own, true)
	return out


static func next_options(c: Dictionary, adv: String) -> Array:
	var out: Array = []
	for o in chapter(c, adv).get("next", []):
		if o is Dictionary:
			out.append(o)
	return out


## Picks where the campaign goes after `adv`. eval: Callable(condition: String) -> bool.
## The first option whose "if" holds wins, unless it is a player choice ("choice": true) and at least one more
## choice option holds too: then {"choices": [those options]} for a chapter-select card. No option true = the end.
static func choose(options: Array, eval: Callable) -> Dictionary:
	var ok: Array = options.filter(func(o): return eval.call(str(o.get("if", ""))))
	if ok.is_empty():
		return {"picked": {"to": END, "label": ""}, "choices": []}
	if bool(ok[0].get("choice", false)):
		var ch: Array = ok.filter(func(o): return bool(o.get("choice", false)))
		if ch.size() >= 2:
			return {"picked": {}, "choices": ch}
	return {"picked": ok[0], "choices": []}


## Does flag `name` carry under rule ("all" | "none" | [names / "prefix*"])?
static func flag_kept(name: String, rule: Variant) -> bool:
	for p in ALWAYS_FLAGS:
		if name.begins_with(p):
			return true
	if rule is String:
		return rule == "all"
	if rule is bool:
		return rule
	if rule is Array:
		for r in rule:
			var s := str(r)
			if s.ends_with("*") and name.begins_with(s.trim_suffix("*")):
				return true
			if s == name:
				return true
	return false


## The state the next chapter starts with. snap: the state when the last chapter ended; fresh: the next adventure's
## own start (after GameState.reset). Both hold gold, inventory, flags, party_xp, start_level, player, roster,
## active, bench, party (save entries of the units that were travelling), key (ruleset/system id).
## items_known: the item table (unknown carried items are dropped). Returns fresh with the carried parts laid over,
## plus "carry_party" (save entries to re-apply to rebuilt units) and "notes" (what happened, for logs/tests).
static func carry_state(snap: Dictionary, fresh: Dictionary, carry: Dictionary, items_known: Dictionary) -> Dictionary:
	var out: Dictionary = fresh.duplicate(true)
	var notes: Array = []
	var same := str(snap.get("key", "")) == str(fresh.get("key", ""))
	if bool(carry.get("gold", true)) and not (carry.get("gold") is String):
		out["gold"] = int(fresh.get("gold", 0)) + int(snap.get("gold", 0))
	var inv: Dictionary = out.get("inventory", {})
	var rule = carry.get("items", "all")
	var sinv: Dictionary = snap.get("inventory", {})
	for k in sinv:
		var keep: bool = (rule is String and rule == "all") or (rule is Array and str(k) in rule.map(func(x): return str(x)))
		if not keep:
			continue
		if not items_known.has(str(k)):
			notes.append("item %s dropped (unknown to this chapter)" % k)
			continue
		inv[str(k)] = int(inv.get(str(k), 0)) + int(sinv[k])
	out["inventory"] = inv
	var fl: Dictionary = out.get("flags", {})
	var sflags: Dictionary = snap.get("flags", {})
	for k in sflags:
		if flag_kept(str(k), carry.get("flags", "all")):
			fl[str(k)] = sflags[k]
	out["flags"] = fl
	if bool(carry.get("xp", true)):
		out["party_xp"] = maxi(int(fresh.get("party_xp", 0)), int(snap.get("party_xp", 0)))
	var lv = carry.get("level", true)
	var keep_progress := false
	if lv is bool and lv:
		keep_progress = true
		out["start_level"] = maxi(int(fresh.get("start_level", 1)), int(snap.get("level", 1)))
	elif lv is String and lv == "reset":
		out["party_xp"] = int(fresh.get("party_xp", 0))
		out["start_level"] = int(fresh.get("start_level", 1))
	elif lv is float or lv is int:
		out["start_level"] = int(lv)
		out["level_set"] = int(lv)
	var pr = carry.get("party", true)
	var keep_player: bool = (pr is String and pr == "always") or (pr is bool and pr and same)
	var cr = carry.get("companions", true)
	var keep_comp: bool = (cr is String and cr == "always") or (cr is bool and cr and same)
	var carry_party: Array = []
	if keep_player and not (snap.get("player", {}) as Dictionary).is_empty():
		out["player"] = snap["player"]
		notes.append("protagonist carried")
	elif not same:
		notes.append("ruleset/system changed (%s -> %s): party rebuilt from the adventure's own defaults" % [snap.get("key", ""), fresh.get("key", "")])
	if keep_comp:
		var roster: Array = (fresh.get("roster", []) as Array).duplicate()
		for r in snap.get("roster", []):
			if r not in roster:
				roster.append(r)
		out["roster"] = roster
		out["active"] = (snap.get("active", []) as Array).duplicate()
		out["bench"] = (snap.get("bench", {}) as Dictionary).duplicate(true)
		notes.append("companions carried")
	for e in snap.get("party", []):
		var uid := str(e.get("id", ""))
		if (uid == "player" and keep_player) or (uid != "player" and keep_comp):
			if keep_progress:
				carry_party.append(e)
	out["carry_party"] = carry_party
	out["notes"] = notes
	return out


# --- checking ---------------------------------------------------------------------------------------

## "" if the condition parses in the condition language (Rules.eval), else the parser's error.
static func condition_error(cond: String) -> String:
	var src := cond.strip_edges()
	if src == "":
		return ""
	src = src.replace("&&", " and ").replace("||", " or ")
	src = RegEx.create_from_string("!(?!=)").sub(src, " not ", true)
	var e := Expression.new()
	if e.parse(src, PackedStringArray(condition_names(cond))) != OK:
		return e.get_error_text()
	return ""


## Identifiers a condition reads (flags and built-ins).
static func condition_names(cond: String) -> Array:
	var out: Array = []
	for m in RegEx.create_from_string("[A-Za-z_][A-Za-z0-9_]*").search_all(cond):
		var n := m.get_string()
		if n not in _KEYWORDS and n not in out:
			out.append(n)
	return out


## A name the condition language answers without a flag (gold, has_x, with_x, party_class_x...).
static func builtin_name(n: String) -> bool:
	return n in BUILTIN_NAMES or n.begins_with("has_") or n.begins_with("with_") or n.begins_with("party_class_") \
		or n.begins_with("adventure_complete_") or n.begins_with("campaign_")


## Adventure ids reachable from the start (following every option).
static func reachable(c: Dictionary) -> Array:
	var seen: Array = []
	var todo: Array = [start_of(c)]
	while not todo.is_empty():
		var a := str(todo.pop_back())
		if a == END or a in seen or chapter(c, a).is_empty():
			continue
		seen.append(a)
		for o in next_options(c, a):
			todo.append(str(o.get("to", END)))
	return seen


## Chapters from which "end" can be reached.
static func can_end(c: Dictionary) -> Array:
	var good: Array = []
	var changed := true
	while changed:
		changed = false
		for ch in chapters(c):
			var a := str(ch.get("adventure", ""))
			if a in good:
				continue
			var opts := next_options(c, a)
			if opts.is_empty() or opts.any(func(o): return str(o.get("to", END)) == END or str(o.get("to", "")) in good):
				good.append(a)
				changed = true
	return good


## Problems with one campaign. advs: adventures.json; items: the item table; known_flags: flags something sets
## (editor only: [] skips the unknown-flag check, which the validator can't judge).
static func problems(cid: String, c: Dictionary, advs: Dictionary, items: Dictionary, known_flags: Array = []) -> Array:
	var p: Array = []
	var w := "campaigns.json " + cid
	if str(c.get("name", "")) == "":
		p.append("%s: no name" % w)
	var chs := chapters(c)
	if chs.is_empty():
		p.append("%s: no chapters" % w)
		return p
	var st := start_of(c)
	if chapter(c, st).is_empty():
		p.append("%s: start '%s' is not one of its chapters" % [w, st])
	var seen := {}
	for i in chs.size():
		var ch: Dictionary = chs[i]
		var a := str(ch.get("adventure", ""))
		var cw := "%s chapter %d (%s)" % [w, i + 1, a]
		if a == "" or not advs.has(a) or str(a).begins_with("_"):
			p.append("%s: adventure '%s' isn't in adventures.json" % [cw, a])
		if seen.has(a):
			p.append("%s: adventure '%s' is used by two chapters (\"to\" names a chapter by its adventure)" % [cw, a])
		seen[a] = true
		for o in ch.get("next", []):
			if not o is Dictionary:
				p.append("%s: a next option isn't an object" % cw)
				continue
			var to := str(o.get("to", ""))
			if to == "":
				p.append("%s: a next option has no \"to\"" % cw)
			elif to != END and chapter(c, to).is_empty():
				p.append("%s: next '%s' is not a chapter of this campaign" % [cw, to])
			var err := condition_error(str(o.get("if", "")))
			if err != "":
				p.append("%s: condition '%s' doesn't parse: %s" % [cw, o.get("if", ""), err])
			elif not known_flags.is_empty():
				for n in condition_names(str(o.get("if", ""))):
					if not builtin_name(str(n)) and not str(n) in known_flags:
						p.append("%s: condition names flag '%s' that nothing sets" % [cw, n])
		_carry_problems(cw, ch.get("carry", {}), items, p)
	_carry_problems(w, c.get("carry", {}), items, p)
	var reach := reachable(c)
	for ch in chs:
		var a := str(ch.get("adventure", ""))
		if a not in reach:
			p.append("%s: chapter '%s' can't be reached from the start" % [w, a])
	var ends := can_end(c)
	for a in reach:
		if a not in ends:
			p.append("%s: from chapter '%s' the campaign can never reach \"end\" (a loop without an exit)" % [w, a])
	return p


static func _carry_problems(w: String, carry: Variant, items: Dictionary, p: Array) -> void:
	if not carry is Dictionary:
		p.append("%s: carry isn't an object" % w)
		return
	for k in carry:
		if str(k).begins_with("_"):
			continue
		if not str(k) in CARRY_KEYS:
			p.append("%s: carry has unknown key '%s' (%s)" % [w, k, ", ".join(CARRY_KEYS)])
	for k in ["party", "companions"]:
		if carry.has(k) and not (carry[k] is bool or str(carry[k]) == "always"):
			p.append("%s: carry.%s must be true, false or \"always\"" % [w, k])
	for k in ["xp", "gold"]:
		if carry.has(k) and not carry[k] is bool:
			p.append("%s: carry.%s must be true or false" % [w, k])
	if carry.has("level") and not (carry["level"] is bool or str(carry["level"]) == "reset" or carry["level"] is float or carry["level"] is int):
		p.append("%s: carry.level must be true, false, \"reset\" or a level number" % w)
	for k in ["items", "flags"]:
		if carry.has(k) and not (carry[k] is Array or str(carry[k]) in ["all", "none"]):
			p.append("%s: carry.%s must be \"all\", \"none\" or a list" % [w, k])
	if carry.get("items", "all") is Array:
		for it in carry["items"]:
			if str(it) != "gold" and not items.has(str(it)):
				p.append("%s: carry.items names unknown item '%s'" % [w, it])


## Every campaign's problems (data validator).
static func validate_all(advs: Dictionary, items: Dictionary) -> Array:
	var p: Array = []
	var t := table()
	for cid in t:
		p.append_array(problems(cid, t[cid], advs, items))
	return p


# --- presentation -------------------------------------------------------------------------------------

## An indented outline of the chapter flow from the start (each chapter expanded once).
static func outline(c: Dictionary) -> String:
	var lines: Array = []
	_outline(c, start_of(c), 0, [], lines, "")
	return "\n".join(lines)


static func _outline(c: Dictionary, a: String, depth: int, path: Array, lines: Array, how: String) -> void:
	var pad := "    ".repeat(depth)
	var pre := ("[%s] " % how) if how != "" else ""
	if a == END:
		lines.append(pad + pre + "THE END")
		return
	var ch := chapter(c, a)
	if ch.is_empty():
		lines.append(pad + pre + "?? %s (not a chapter)" % a)
		return
	var label := "%d. %s  (%s)" % [chapter_index(c, a) + 1, str(ch.get("title", a)), a]
	if a in path:
		lines.append(pad + pre + "↺ back to " + label)
		return
	lines.append(pad + pre + label)
	var opts := next_options(c, a)
	if opts.is_empty():
		lines.append(pad + "    THE END")
	for o in opts:
		var cond := str(o.get("if", ""))
		var tag := ("choice: " if bool(o.get("choice", false)) else "") + (("if " + cond) if cond != "" else "always")
		_outline(c, str(o.get("to", END)), depth + 1, path + [a], lines, tag)


## The campaign's credit, then each chapter adventure's credit (end card and Credits screen).
static func credits_text(c: Dictionary, advs: Dictionary) -> String:
	var t := "[b]%s[/b]\n" % str(c.get("name", "Campaign"))
	if str(c.get("credit", "")) != "":
		t += str(c["credit"]) + "\n"
	for ch in chapters(c):
		var a := str(ch.get("adventure", ""))
		var ad: Dictionary = advs.get(a, {})
		t += "%s (%s): %s\n" % [str(ch.get("title", a)), str(ad.get("name", a)), str(ad.get("credit", ""))]
	return t
