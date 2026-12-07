@tool
extends RefCounted
## Systems editor: difficulty, resources and harm sections.
## Split out of addons/psx_dialogue/system_editor.gd: static functions taking the PsxSystemEditor as `ed`;
## %s keeps a forward with the same signature for each.

static func _difficulty_section(ed: PsxSystemEditor) -> void:
	ed._heading(ed._form, "Difficulty (how a dialogue's dc number enters the roll)")
	var d := ed._sub(ed.data, "difficulty")
	ed._enum(ed._row(ed._form, "mode"), d, "mode", ["ladder", "target"], "ladder", true)
	if str(d.get("mode", "ladder")) == "ladder":
		ed._hint(ed._form, "Rungs ascend: the first rung with dc <= max_dc adds its mod.")
		if not d.get("ladder", []) is Array:
			d["ladder"] = []
		ed._records(ed._form, d["ladder"], [{"k": "max_dc", "t": "int"}, {"k": "mod", "t": "int"}, {"k": "label"}], {"max_dc": 99, "mod": 0, "label": ""})
	else:
		ed._hint(ed._form, "The dc is the target number (use band on: margin).")
	ed._text(ed._row(ed._form, "editor hint"), d, "hint")
	ed._text(ed._row(ed._form, "fixed check text"), d, "text", "e.g. 2d6: 10+ / 7-9 / 6- (bands fixed, dc unused)")
	ed._int(ed._row(ed._form, "opposed dc"), d, "opposed", 10)


static func _resources_section(ed: PsxSystemEditor) -> void:
	ed._heading(ed._form, "Resources (exactly one hp)")
	var res := ed._arr("resources")
	ed._records(ed._form, res, [{"k": "id"}, {"k": "name"}, {"k": "role", "t": "enum", "o": ["hp", "meter"], "d": "meter"},
		{"k": "min", "t": "int"}, {"k": "max", "t": "int"}, {"k": "start", "t": "int"},
		{"k": "refresh", "t": "enum", "o": ["long_rest", "never"], "d": "never"}, {"k": "who", "t": "enum", "o": ["party", "all"], "d": "party"},
		{"k": "hud", "t": "bool"}, {"k": "at_zero", "t": "enum", "o": ["", "down"], "h": "at 0"}, {"k": "flag", "ph": "flag, {unit}"}],
		{"id": "", "name": "", "role": "meter", "min": 0, "max": 3, "start": 1, "refresh": "long_rest", "who": "party", "hud": true, "at_zero": ""}, ["role"])
	ed._hint(ed._form, "at 0 \"down\": emptying this meter takes the unit out (Morale). Conditions can read the lead character's meters as meter_<id> and meter_<id>_pct (0 to 1).")
	for r in res:
		if not r is Dictionary or str(r.get("role", "meter")) == "hp":
			continue
		ed._label(ed._form, "Automatic spends of %s" % r.get("id", "?"))
		if not r.get("spend", []) is Array:
			r["spend"] = []
		if not r.has("spend"):
			r["spend"] = []
		ed._records(ed._form, r["spend"], [{"k": "on", "t": "enum", "o": ["fail"], "d": "fail"}, {"k": "effect", "t": "enum", "o": ["reroll", "bump"], "d": "reroll"},
			{"k": "cost", "t": "int", "d": 1}, {"k": "amount", "t": "optint"}], {"on": "fail", "effect": "reroll", "cost": 1})


static func _harm_section(ed: PsxSystemEditor) -> void:
	ed._heading(ed._form, "Harm")
	var h := ed._sub(ed.data, "harm")
	var r := ed._row(ed._form, "class hp field")
	ed._text(r, h, "hp_field", "hp")
	ed._label(r, "+ stat score")
	ed._enum(r, h, "hp_stat", [""] + ed._ids("stats"), "")
	ed._label(r, "unit armor field")
	ed._text(r, h, "armor_field", "armor")
	r = ed._row(ed._form, "armor mode")
	ed._enum(r, h, "armor_mode", ["steps", "reduce", "target"], "steps", true)
	ed._label(r, "max")
	ed._int(r, h, "armor_max", 2, 0, 99)
	if str(h.get("armor_mode", "steps")) == "target":
		ed._label(r, "defense base")
		ed._int(r, h, "defense_base", 10)
	r = ed._row(ed._form, "wounded at (hp fraction)")
	ed._float(r, h, "wounded_at", 0.5)
	ed._label(r, "wounded mod")
	ed._int(r, h, "wounded_mod", -1, -10, 10)
	r = ed._row(ed._form, "absorb meter")
	ed._enum(r, h, "absorb", [""] + ed._meters(), "")
	ed._label(r, "risk on partial")
	ed._float(r, h, "risk_partial", 0.5)
	ed._label(ed._form, "Thresholds: when hp falls to `at` or below, add a status")
	if not h.get("thresholds", []) is Array or not h.has("thresholds"):
		h["thresholds"] = []
	ed._records(ed._form, h["thresholds"], [{"k": "at", "t": "int"}, {"k": "status", "t": "enum", "o": ed._content_ids("statuses")}, {"k": "rounds", "t": "int", "d": 1}],
		{"at": 0, "status": "", "rounds": 1})
	ed._label(ed._form, "At 0 hp")
	r = ed._row(ed._form, "a unit at 0 hp")
	ed._enum(r, h, "zero_hp", ["down", "stand"], "down")
	ed._hint(r, "down: it drops (5e, 24XX). stand: it keeps going; only overflow or a table row takes it out (Cairn).")
	ed._hint(ed._form, "Overflow: harm past 0 hp comes off this stat, then a save on it; failing (or the stat reaching 0) adds the status and, if ticked, takes the unit out (Cairn: STR, critical damage).")
	var ov := ed._sub(h, "overflow")
	r = ed._row(ed._form, "overflow stat")
	ed._enum(r, ov, "stat", [""] + ed._ids("stats"), "")
	ed._label(r, "fail status")
	ed._enum(r, ov, "fail_status", [""] + ed._content_ids("statuses"), "")
	ed._label(r, "save dc")
	ed._int(r, ov, "save_dc", 0, 0, 100)
	ed._check(r, ov, "fail_down", "fail takes it out", true)
	ed._hint(ed._form, "Zero-hp table: when a hit lands hp on exactly 0 (or any 0), the row matching the hp that hit took runs (Cairn scars). Each row can add a status, raise max hp or a stat by a roll (raise = keep the roll if higher, add, set), gate those on a save, and take the unit out.")
	var zt := ed._sub(h, "zero_table")
	r = ed._row(ed._form, "table runs when hp is")
	ed._enum(r, zt, "when", ["exact", "any"], "exact")
	if not zt.get("rows", []) is Array or not zt.has("rows"):
		zt["rows"] = []
	var chk: Array = [""] + ed.check_ids()
	ed._records(ed._form, zt["rows"], [{"k": "min", "t": "int", "d": 1, "h": "hp lost from"}, {"k": "max", "t": "int", "d": 1, "h": "to"},
		{"k": "name"}, {"k": "text", "h": "what happens"},
		{"k": "status", "t": "enum", "o": [""] + ed._content_ids("statuses")}, {"k": "rounds", "t": "int", "d": 99},
		{"k": "save", "t": "enum", "o": chk, "h": "save first"},
		{"k": "max_hp_dice", "ph": "1d6", "h": "max hp roll"}, {"k": "max_hp_mode", "t": "enum", "o": ["raise", "add", "set"], "d": "raise", "h": "max hp"},
		{"k": "stat", "t": "enum", "o": [""] + ed._ids("stats")}, {"k": "stat_dice", "ph": "3d6", "h": "stat roll"},
		{"k": "stat_mode", "t": "enum", "o": ["raise", "add", "set"], "d": "raise", "h": "stat"},
		{"k": "down", "t": "bool", "h": "takes out"}],
		{"min": 1, "max": 1, "name": "", "text": "", "status": "", "rounds": 99, "save": "", "max_hp_dice": "", "max_hp_mode": "raise",
			"stat": "", "stat_dice": "", "stat_mode": "raise", "down": false})
