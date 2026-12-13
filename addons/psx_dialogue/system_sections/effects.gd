@tool
extends RefCounted
## Systems editor: the Effects sub-editor (scripts/rulesets/custom/effects.gd, docs/system_format.md "effects").
## One row per effect: when, skill/move, do, n, then the result's id pickers, "if" and to.

const _FX := preload("res://scripts/rulesets/custom/effects.gd")


## Effects of one pick `d` (its "effects" array), indented under the pick's row.
static func effects_rows(ed: PsxSystemEditor, d: Dictionary, label := "    effects", parent: Control = null) -> void:
	var at: Control = parent if parent != null else ed._form
	var arr: Array = d["effects"] if d.get("effects", null) is Array else []
	for i in arr.size():
		if not arr[i] is Dictionary:
			continue
		var fx: Dictionary = arr[i]
		var r := ed._row(at, label if i == 0 else "")
		if fx.get("when", "") is Array:
			ed._label(r, "when " + ", ".join(fx["when"]))
		else:
			ed._enum(r, fx, "when", _FX.TRIGGERS, "check")
		ed._label(r, "skill")
		ed._enum(r, fx, "skill", [""] + ed.check_ids() + ["attack"], "")
		if str(fx.get("skill", "x")) == "":
			fx.erase("skill")
		ed._enum(r, fx, "do", _FX.RESULTS, "bonus", true)
		ed._int(r, fx, "n", 1, -20, 100)
		match str(fx.get("do", "")):
			"resource":
				ed._enum(r, fx, "resource", ["hp", "xp"] + ed._ids("resources") + _extra_resources(ed), "")
			"status":
				ed._enum(r, fx, "status", ed._content_ids("statuses"), "")
				ed._label(r, "rounds")
				ed._int(r, fx, "rounds", 1, -1, 99)
			"set_flag":
				ed._text(r, fx, "flag", "flag", true)
			"damage":
				ed._text(r, fx, "dice", "dice (1d6)")
			"stat":
				ed._enum(r, fx, "stat", ed._ids("stats"), "")
		if str(fx.get("do", "")) in ["status", "damage", "resource"]:
			ed._enum(r, fx, "to", ["self", "target"], "self")
		if "burn" in (fx["when"] if fx.get("when", "") is Array else [fx.get("when", "")]):
			ed._label(r, "spent")
			ed._enum(r, fx, "spent", [""] + ed._ids("resources") + _extra_resources(ed), "")
			if str(fx.get("spent", "x")) == "":
				fx.erase("spent")
		ed._text(r, fx, "if", "if (condition)")
		ed._btn(r, "✕", func():
			arr.remove_at(i)
			if arr.is_empty():
				d.erase("effects")
			ed._changed(true))
	var add := ed._row(at, label if arr.is_empty() else "")
	ed._btn(add, "+ effect", func():
		arr.append({"when": "check", "do": "bonus", "n": 1})
		d["effects"] = arr
		ed._changed(true))


static func _extra_resources(ed: PsxSystemEditor) -> Array:
	match ed._family():
		"fitd": return ["stress"]
		"fate_core": return ["fp"]
		"lancer": return ["heat", "stress", "structure"]
	return []


## pick_effects: effects for picks defined outside system.json (Lancer talents and systems, statuses, items,
## abilities), keyed by their id.
static func pick_effects_section(ed: PsxSystemEditor) -> void:
	ed._heading(ed._form, "Pick effects (talents, systems, statuses, items, abilities)")
	ed._hint(ed._form, "Structured effects for picks whose record lives outside system.json, keyed by id. List entries, specials, stunts and class features carry their own \"effects\".")
	var pe: Dictionary = ed.data["pick_effects"] if ed.data.get("pick_effects", null) is Dictionary else {}
	for k in pe.keys():
		if str(k).begins_with("_") or not pe[k] is Array:
			continue
		var r := ed._row(ed._form, str(k))
		ed._btn(r, "✕ " + str(k), func():
			pe.erase(k)
			if pe.is_empty():
				ed.data.erase("pick_effects")
			ed._changed(true))
		var holder := {"effects": pe[k]}
		effects_rows(ed, holder)
	var opts: Array = ed._content_ids("statuses") + ed._content_ids("abilities") + ed._content_ids("items")
	var lan = ed.data.get("lancer", {})
	if lan is Dictionary and lan.get("talents", {}) is Dictionary:
		opts = lan.get("talents", {}).keys() + opts
	var pick := {"id": ""}
	var add := ed._row(ed._form, "add pick")
	ed._enum(add, pick, "id", [""] + opts.filter(func(x): return not pe.has(x)), "")
	ed._btn(add, "+ pick effects", func():
		if str(pick["id"]) != "":
			pe[str(pick["id"])] = []
			ed.data["pick_effects"] = pe
			ed._changed(true))


## FitD specials (fitd.playbooks.<id>.specials.<id>): name and effects per special.
static func fitd_specials(ed: PsxSystemEditor, c: Dictionary) -> void:
	var pbs = c.get("playbooks", {})
	if not pbs is Dictionary:
		return
	ed._hint(ed._form, "Special abilities: their structured effects.")
	for pid in pbs:
		if str(pid).begins_with("_") or not pbs[pid] is Dictionary or not pbs[pid].get("specials", {}) is Dictionary:
			continue
		for sid in pbs[pid]["specials"]:
			var sp = pbs[pid]["specials"][sid]
			if sp is Dictionary:
				ed._row(ed._form, "%s: %s" % [pid, sp.get("name", sid)])
				effects_rows(ed, sp)


## Fate stunts: effects per stunt.
static func fate_stunts(ed: PsxSystemEditor, stunts: Array) -> void:
	ed._hint(ed._form, "Stunt effects (besides the +bonus above).")
	for s in stunts:
		if s is Dictionary:
			ed._row(ed._form, "stunt " + str(s.get("name", s.get("id", ""))))
			effects_rows(ed, s)
