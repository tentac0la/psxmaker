@tool
extends RefCounted
const _Effects := preload("res://addons/psx_dialogue/system_sections/effects.gd")
## Systems editor: resolution, opposed rolls, family sections, bands and their odds.
## Split out of addons/psx_dialogue/system_editor.gd: static functions taking the PsxSystemEditor as `ed`;
## %s keeps a forward with the same signature for each.

static func _resolution_section(ed: PsxSystemEditor) -> void:
	ed._heading(ed._form, "Resolution (the dice)")
	var r := ed._sub(ed.data, "resolution")
	var fam := str(r.get("family", "pool_keep"))
	var row := ed._row(ed._form, "family")
	ed._enum(row, r, "family", ["pool_keep", "sum", "count", "fate", "opposed_pool", "challenge", "percentile", "fate_core", "fitd", "lancer"], "pool_keep", true)
	ed._hint(row, {"pool_keep": "roll dice, keep the highest (or lowest with penalty steps)", "sum": "NdX + modifier",
		"count": "count dice at or above a number", "fate": "4dF + modifier",
		"opposed_pool": "both sides roll d6 pools (skill level = dice), higher total wins; skills are learned in play",
		"challenge": "action die + stat against challenge dice (Ironsworn): beat all = strong hit, some = weak hit, none = miss",
		"percentile": "d100 roll-under skills (BRP): critical, special, success, failure, fumble; skills improve by use",
		"fate_core": "4dF + approach on the ladder (Fate Core): aspects and fate points, stunts, stress and consequences",
		"fitd": "d6 action pools keep the highest (Forged in the Dark): position/effect, stress/trauma, clocks, downtime",
		"lancer": "mechs (Lancer): d20 vs 10 / Evasion / E-Defense, accuracy and difficulty d6s, heat, structure and stress"}.get(fam, ""))
	if fam == "lancer":
		_lancer_section(ed)
		return
	if fam == "fitd":
		_fitd_section(ed)
		return
	if fam == "fate_core":
		_fate_core_section(ed)
		return
	if fam == "percentile":
		_percentile_section(ed)
		return
	if fam == "opposed_pool":
		_opposed_section(ed, r)
		return
	if fam == "challenge":
		_challenge_section(ed)
		return
	row = ed._row(ed._form, "dice")
	ed._int(row, r, "dice", 1, 0, 20)
	if fam != "fate":
		ed._label(row, "die faces")
		ed._int(row, r, "die", 6, 2, 100)
	if fam in ["sum", "fate"]:
		row = ed._row(ed._form, "direction")
		ed._enum(row, r, "direction", ["over", "under"], "over", true)
		if str(r.get("direction", "over")) == "under":
			ed._label(row, "base target")
			ed._enum(row, r, "base_target", ["none", "stat", "skill", "stat_plus_skill"], "none")
	if fam == "pool_keep":
		ed._int(ed._row(ed._form, "max_steps (+-)"), r, "max_steps", 2, 0, 10)
	if fam == "count":
		row = ed._row(ed._form, "success_on")
		ed._int(row, r, "success_on", 5, 1, 100)
		ed._label(row, "min dice")
		ed._int(row, r, "min_dice", 1, 0, 20)
	ed._enum(ed._row(ed._form, "advantage"), r, "advantage", ["modifier", "keep"] if fam == "sum" else ["modifier"], "modifier")
	if fam == "sum":
		ed._label(ed._form, "Natural results: this raw roll (one die's face, or the dice total) gives this result whatever the modifiers (Cairn d20: 1 passes, 20 fails; 2d6: 2 fails, 12 succeeds)")
		if not r.get("natural", []) is Array or not r.has("natural"):
			r["natural"] = []
		ed._records(ed._form, r["natural"], [{"k": "face", "t": "int", "d": 1}, {"k": "result", "t": "enum", "o": ["critical", "success", "partial", "fail", "fumble"]}],
			{"face": 1, "result": "success"})
	ed._hint(ed._form, "Modifiers: where a roll's modifier comes from (steps for pool_keep, extra dice for count, a flat add otherwise).")
	var mc := ed._sub(r, "modifiers")
	row = ed._row(ed._form, "trained adds")
	ed._int(row, mc, "trained", 0, -10, 10)
	ed._label(row, "rank")
	ed._enum(row, mc, "rank", ["none", "add"], "none")
	ed._label(row, "stat")
	ed._enum(row, mc, "stat", ["none", "value", "mod", "table"], "none", true)
	if str(mc.get("stat", "none")) == "table":
		_stat_table(ed, ed._row(ed._form, "stat table (score:mod)"), r)
	row = ed._row(ed._form, "gear field")
	ed._text(row, mc, "gear_field", "item field, e.g. steps")
	ed._check(row, mc, "statuses", "status mods.hit", true)
	ed._enum(ed._row(ed._form, "band on"), ed.data, "band_on", ["value", "margin"], "value")


## family opposed_pool: the "opposed" numbers and the "learning" rules (docs/system_format.md).
static func _opposed_section(ed: PsxSystemEditor, r: Dictionary) -> void:
	ed._int(ed._row(ed._form, "die faces"), r, "die", 6, 2, 100)
	ed._heading(ed._form, "Opposed pools")
	var o := ed._sub(ed.data, "opposed")
	var row := ed._row(ed._form, "DC per die")
	ed._int(row, o, "dc_per_die", 5, 1, 50)
	ed._label(row, "damage cap")
	ed._int(row, o, "damage_cap", 6, 1, 99)
	ed._label(row, "character HP")
	ed._int(row, o, "hp_character", 10, 1, 999)
	row = ed._row(ed._form, "max threat")
	ed._int(row, o, "max_threat", 6, 1, 20)
	ed._label(row, "HP per threat")
	ed._int(row, o, "hp_per_threat", 3, 1, 99)
	row = ed._row(ed._form, "5e blocks: threat per HP")
	ed._int(row, o, "threat_per_hp", 20, 1, 999)
	ed._label(row, "HP divisor")
	ed._int(row, o, "threat_hp_divisor", 10, 1, 999)
	ed._hint(ed._form, "A DC becomes round(DC / DC per die) opposing dice. Damage = the margin, 1..cap. Monsters roll their units.json \"threat\".")
	ed._heading(ed._form, "Learning (skills from play)")
	var l := ed._sub(ed.data, "learning")
	row = ed._row(ed._form, "base skill")
	ed._text(row, l, "base_skill", "Do Anything", true)
	ed._label(row, "max level")
	ed._int(row, l, "max_level", 6, 1, 20)
	row = ed._row(ed._form, "XP per failed roll")
	ed._int(row, l, "xp_per_fail", 1, 0, 99)
	ed._check(row, l, "spend_xp", "spend XP to learn (1 per non-six die)", true)
	row = ed._row(ed._form, "combat tag")
	ed._text(row, l, "combat_tag", "combat")
	ed._label(row, "default check")
	ed._text(row, l, "default_check", "do_anything")
	ed._hint(ed._form, "Aliases: extra tags per check id, used to find a matching learned skill and to tag a new one (e.g. persuasion: social).")
	var al := ed._sub(l, "aliases")
	for sid in ed._ids("skills") + al.keys().filter(func(k): return not str(k) in ed._ids("skills")):
		ed._strs(ed._row(ed._form, str(sid)), al, str(sid), "tags, e.g. social, talk")


## family lancer: the "lancer" section (docs/system_format.md, "Lancer"). The main numbers are a form; frames, NPC
## classes and the structure/stress tables are nested objects, listed here and edited in system.json.
static func _lancer_section(ed: PsxSystemEditor) -> void:
	ed._heading(ed._form, "Lancer (pilot classes come from the frames)")
	var c := ed._sub(ed.data, "lancer")
	var row := ed._row(ed._form, "start LL")
	ed._int(row, c, "start_ll", 2, 0, 12)
	ed._label(row, "LL cap")
	ed._int(row, c, "ll_cap", 6, 1, 12)
	for k in ["frames", "npc_classes", "talents", "structure_effects", "stress_effects"]:
		row = ed._row(ed._form, k)
		ed._label(row, ", ".join(ed._sub(c, k).keys().filter(func(x): return not str(x).begins_with("_"))) + "  (edit in system.json)")


## family fitd: the "fitd" section (docs/system_format.md, "Forged in the Dark"). Its four tables are nested objects
## (rules numbers, playbooks with specials, crews, clocks); the form edits the main numbers and the clocks and shows
## the rest as JSON (edit those in system.json).
static func _fitd_section(ed: PsxSystemEditor) -> void:
	ed._heading(ed._form, "Forged in the Dark (playbooks are the classes)")
	var c := ed._sub(ed.data, "fitd")
	var rl := ed._sub(c, "rules")
	var row := ed._row(ed._form, "stress max")
	ed._int(row, rl, "stress_max", 9, 1, 20)
	ed._label(row, "creation dots")
	ed._int(row, rl, "creation_dots", 7, 0, 20)
	ed._label(row, "max dots")
	ed._int(row, rl, "max_dots", 4, 1, 6)
	row = ed._row(ed._form, "push stress")
	ed._int(row, rl, "push_stress", 2, 0, 9)
	ed._label(row, "assist stress")
	ed._int(row, rl, "assist_stress", 1, 0, 9)
	var clocks := ed._sub(c, "clocks")
	for cid in clocks.keys():
		if str(cid).begins_with("_") or not clocks[cid] is Dictionary:
			continue
		row = ed._row(ed._form, "clock " + str(cid))
		ed._int(row, clocks[cid], "size", 4, 4, 12)
	for k in ["playbooks", "crews"]:
		row = ed._row(ed._form, k)
		ed._label(row, ", ".join(ed._sub(c, k).keys().filter(func(x): return not str(x).begins_with("_"))) + "  (edit in system.json)")
	_Effects.fitd_specials(ed, c)


## family fate_core: the "fate_core" section (docs/system_format.md, "Fate Core"). The approaches are the stats.
static func _fate_core_section(ed: PsxSystemEditor) -> void:
	ed._heading(ed._form, "Fate Core (approaches are the stats above)")
	var c := ed._sub(ed.data, "fate_core")
	var row := ed._row(ed._form, "approach array")
	ed._ints(row, c, "approach_array", "e.g. 3, 2, 2, 1, 1, 0")
	ed._label(row, "defend with")
	ed._id_list(row, c, "defend_with", ed._ids("stats"))
	row = ed._row(ed._form, "refresh")
	ed._int(row, c, "refresh", 3, 0, 20)
	ed._label(row, "threat default")
	ed._int(row, c, "default_refresh", 3, 0, 20)
	ed._label(row, "approach cap")
	ed._int(row, c, "approach_cap", 4, 0, 10)
	row = ed._row(ed._form, "invoke bonus")
	ed._int(row, c, "invoke_bonus", 2, 0, 10)
	ed._label(row, "style shifts")
	ed._int(row, c, "style_shifts", 3, 1, 10)
	ed._label(row, "XP per growth")
	ed._int(row, c, "growth_xp", 100, 1, 9999)
	for key in ["consequences", "ladder", "stunts", "archetypes", "stat_map"]:
		if not c.get(key, []) is Array or not c.has(key):
			c[key] = []
	ed._hint(ed._form, "Consequences: a slot absorbs this much harm when stress can't take a hit (threats list theirs in units.json fate.consequences).")
	ed._records(ed._form, c["consequences"], [{"k": "id"}, {"k": "absorb", "t": "int", "d": 2}], {"id": "", "absorb": 2})
	ed._hint(ed._form, "The ladder: a number's name.")
	ed._records(ed._form, c["ladder"], [{"k": "value", "t": "int"}, {"k": "label"}], {"value": 0, "label": ""})
	ed._hint(ed._form, "Stunts: +bonus to an ability naming the stunt, or (checks) to any roll of these approaches.")
	ed._records(ed._form, c["stunts"], [{"k": "id"}, {"k": "name"}, {"k": "approaches", "t": "ids", "o": ed._ids("stats")}, {"k": "bonus", "t": "int", "d": 2},
		{"k": "checks", "t": "bool"}, {"k": "desc"}], {"id": "", "name": "", "approaches": [], "bonus": 2, "checks": false})
	_Effects.fate_stunts(ed, c["stunts"])
	ed._hint(ed._form, "Archetypes (the creator): sample unit, stress, stunts, aspects, abilities, and the order the approach array fills.")
	var st_ids: Array = c["stunts"].map(func(x): return str(x.get("id", "")) if x is Dictionary else "")
	ed._records(ed._form, c["archetypes"], [{"k": "id"}, {"k": "name"}, {"k": "unit", "t": "enum", "o": [""] + ed._content_ids("units")},
		{"k": "stress", "t": "int", "d": 6}, {"k": "stunts", "t": "ids", "o": st_ids}, {"k": "aspects", "t": "ids", "o": []},
		{"k": "abilities", "t": "ids", "o": ed._content_ids("abilities")}, {"k": "approach_order", "t": "ids", "o": ed._ids("stats")}, {"k": "desc"}],
		{"id": "", "name": "", "unit": "", "stress": 6})
	ed._hint(ed._form, "5e stat ids (trap saves, effects) -> approach.")
	ed._records(ed._form, c["stat_map"], [{"k": "from"}, {"k": "to", "t": "enum", "o": ed._ids("stats")}], {"from": "", "to": ""})


## family percentile: the "percentile" section (docs/system_format.md, "Percentile skills").
static func _percentile_section(ed: PsxSystemEditor) -> void:
	ed._heading(ed._form, "Percentile skills (d100 roll-under)")
	var c := ed._sub(ed.data, "percentile")
	var row := ed._row(ed._form, "critical: chance /")
	ed._int(row, c, "critical_div", 20, 1, 100)
	ed._label(row, "special: chance /")
	ed._int(row, c, "special_div", 5, 1, 100)
	ed._label(row, "fumble: top 1/")
	ed._int(row, c, "fumble_div", 20, 1, 100)
	row = ed._row(ed._form, "always succeeds <=")
	ed._int(row, c, "auto_success", 5, 0, 100)
	ed._label(row, "always fails >=")
	ed._int(row, c, "auto_fail", 96, 1, 101)
	ed._label(row, "skill max")
	ed._int(row, c, "skill_max", 100, 1, 999)
	row = ed._row(ed._form, "DC easy <=")
	ed._int(row, c, "easy_max", 9, 0, 99)
	ed._label(row, "difficult >=")
	ed._int(row, c, "difficult_min", 15, 0, 99)
	ed._label(row, "stat roll x")
	ed._int(row, c, "characteristic_roll_mult", 5, 1, 20)
	row = ed._row(ed._form, "resistance base")
	ed._int(row, c, "resistance_base", 50, 0, 100)
	ed._label(row, "per point")
	ed._int(row, c, "resistance_step", 5, 0, 50)
	ed._label(row, "extra defence -%")
	ed._int(row, c, "defense_penalty", 30, 0, 100)
	row = ed._row(ed._form, "improvement dice")
	ed._text(row, c, "improvement_dice", "1d6")
	ed._label(row, "5e trained +")
	ed._int(row, c, "trained_bonus", 25, 0, 100)
	ed._label(row, "SIZ default")
	ed._int(row, c, "siz_default", 12, 1, 30)
	row = ed._row(ed._form, "sanity meter")
	ed._enum(row, c, "sanity_resource", [""] + ed._ids("resources"), "")
	ed._label(row, "x POW")
	ed._int(row, c, "sanity_mult", 5, 1, 20)
	row = ed._row(ed._form, "5e attack base %")
	ed._int(row, c, "five_e_attack_base", 30, 0, 100)
	ed._label(row, "per +1")
	ed._int(row, c, "five_e_attack_step", 5, 0, 20)
	ed._label(row, "starting party")
	ed._id_list(row, c, "party", ed._content_ids("units"))
	for key in ["damage_bonus", "skill_map", "stat_map", "characteristic_from_5e", "creation_rolls"]:
		if not c.get(key, []) is Array or not c.has(key):
			c[key] = []
	ed._hint(ed._form, "Damage bonus: STR+SIZ up to max -> dice (\"\" none, \"-1d4\" a penalty); above the last row +1d6 per step.")
	ed._int(ed._row(ed._form, "step per +1d6"), c, "damage_bonus_step", 16, 1, 99)
	ed._records(ed._form, c["damage_bonus"], [{"k": "max", "t": "int"}, {"k": "dice"}], {"max": 0, "dice": ""})
	ed._hint(ed._form, "5e content: check ids -> skills, stat ids -> stats, and the 5e score each stat borrows for 5e stat blocks.")
	ed._records(ed._form, c["skill_map"], [{"k": "from"}, {"k": "to", "t": "enum", "o": ed._ids("skills")}], {"from": "", "to": ""})
	ed._records(ed._form, c["stat_map"], [{"k": "from"}, {"k": "to", "t": "enum", "o": ed._ids("stats")}], {"from": "", "to": ""})
	ed._records(ed._form, c["characteristic_from_5e"], [{"k": "stat", "t": "enum", "o": ed._ids("stats")}, {"k": "from"}], {"stat": "", "from": ""})
	ed._heading(ed._form, "Character creation (rolled stats, profession and personal skill points)")
	ed._records(ed._form, c["creation_rolls"], [{"k": "stat", "t": "enum", "o": ed._ids("stats")}, {"k": "dice"}], {"stat": "", "dice": "3d6"})
	row = ed._row(ed._form, "profession points")
	ed._int(row, c, "creation_profession_points", 250, 0, 999)
	ed._label(row, "personal = INT x")
	ed._int(row, c, "creation_personal_mult", 10, 0, 50)
	ed._label(row, "step")
	ed._int(row, c, "creation_step", 5, 1, 50)
	ed._label(row, "cap")
	ed._int(row, c, "creation_skill_cap", 75, 1, 100)


## family challenge: the "challenge" section and the oracles (docs/system_format.md, "Action and challenge dice").
static func _challenge_section(ed: PsxSystemEditor) -> void:
	ed._heading(ed._form, "Action and challenge dice")
	var c := ed._sub(ed.data, "challenge")
	var row := ed._row(ed._form, "action die")
	ed._int(row, c, "action_die", 6, 2, 100)
	ed._label(row, "challenge die")
	ed._int(row, c, "challenge_die", 10, 2, 100)
	ed._label(row, "challenge dice")
	ed._int(row, c, "challenge_dice", 2, 1, 5)
	ed._label(row, "score cap")
	ed._int(row, c, "score_cap", 10, 1, 100)
	row = ed._row(ed._form, "momentum meter")
	ed._enum(row, c, "momentum", [""] + ed._ids("resources"), "")
	ed._label(row, "reset")
	ed._int(row, c, "momentum_reset", 2, -10, 20)
	ed._label(row, "strong hit")
	ed._int(row, c, "momentum_on_strong", 1, -5, 5)
	ed._label(row, "miss")
	ed._int(row, c, "momentum_on_miss", -1, -5, 5)
	row = ed._row(ed._form, "progress boxes")
	ed._int(row, c, "track_boxes", 10, 1, 40)
	ed._label(row, "ticks per box")
	ed._int(row, c, "ticks_per_box", 4, 1, 10)
	ed._label(row, "default rank")
	ed._text(row, c, "default_rank", "dangerous", true)
	row = ed._row(ed._form, "prepared status")
	ed._enum(row, c, "prepared_status", [""] + ed._content_ids("statuses"), "")
	ed._label(row, "asset list")
	ed._enum(row, c, "asset_list", [""] + ed._ids("lists"), "")
	row = ed._row(ed._form, "clash check")
	ed._text(row, c, "clash_check", "clash")
	ed._label(row, "stats")
	ed._id_list(row, c, "clash_stats", ed._ids("stats"))
	row = ed._row(ed._form, "initiative stat")
	ed._enum(row, c, "initiative_stat", [""] + ed._ids("stats"), "")
	ed._label(row, "+")
	ed._int(row, c, "initiative_add", 4, -10, 20)
	ed._label(row, "threats roll")
	ed._text(row, c, "threat_initiative", "1d10")
	row = ed._row(ed._form, "end-the-fight move")
	ed._text(row, c, "end_fight_move", "end_the_fight")
	ed._label(row, "momentum cost (weak/miss)")
	ed._int(row, c, "end_fight_cost", 2, 0, 10)
	ed._hint(ed._form, "Ranks: progress ticks a hit marks on a threat of this rank (its hp is the track) and the harm it deals. Units pick one with \"rank\".")
	if not c.get("ranks", []) is Array or not c.has("ranks"):
		c["ranks"] = []
	ed._records(ed._form, c["ranks"], [{"k": "id"}, {"k": "ticks", "t": "int", "d": 8}, {"k": "harm", "t": "int", "d": 2}], {"id": "", "ticks": 8, "harm": 2})
	ed._hint(ed._form, "Other moves (progress moves, names for labels): not rolled with a stat.")
	if not c.get("moves", []) is Array or not c.has("moves"):
		c["moves"] = []
	ed._records(ed._form, c["moves"], [{"k": "id"}, {"k": "name"}, {"k": "text"}], {"id": "", "name": ""})
	ed._heading(ed._form, "Oracles (dialogue event {\"do\": \"oracle\", \"tables\": [ids]})")
	var orc := ed._arr("oracles")
	for i in orc.size():
		if not orc[i] is Dictionary:
			continue
		var o: Dictionary = orc[i]
		row = ed._row(ed._form, "oracle id")
		ed._text(row, o, "id", "", true)
		ed._label(row, "name")
		ed._text(row, o, "name")
		ed._label(row, "dice")
		ed._text(row, o, "dice", "1d100")
		ed._btn(row, "✕", func(): orc.remove_at(i); ed._changed(true))
		var te := TextEdit.new()
		te.text = "\n".join(o.get("rows", []).map(func(x): return "%d-%d %s" % [int(x.get("min", 0)), int(x.get("max", 0)), str(x.get("text", ""))]))
		te.custom_minimum_size = Vector2(360, 80)
		te.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		te.tooltip_text = "One row per line: min-max text"
		te.text_changed.connect(func():
			var rows: Array = []
			for line in te.text.split("\n", false):
				var sp := line.strip_edges().split(" ", true, 1)
				var mm := sp[0].split("-")
				if mm.size() == 2 and mm[0].is_valid_int() and mm[1].is_valid_int():
					rows.append({"min": int(mm[0]), "max": int(mm[1]), "text": sp[1] if sp.size() > 1 else ""})
			o["rows"] = rows
			ed._changed())
		ed._form.add_child(te)
	ed._btn(ed._form, "+ oracle", func(): orc.append({"id": "oracle_%d" % (orc.size() + 1), "name": "", "dice": "1d100", "rows": []}); ed._changed(true))


## resolution.stat_table as "3:-3, 5:-2, 8:-1, ..." (ascending max score : modifier).
static func _stat_table(ed: PsxSystemEditor, parent: Control, r: Dictionary) -> void:
	var e := LineEdit.new()
	var rows = r.get("stat_table", [])
	e.text = ", ".join(rows.map(func(x): return "%d:%d" % [int(x[0]), int(x[1])])) if rows is Array else ""
	e.placeholder_text = "e.g. 3:-3, 5:-2, 8:-1, 12:0, 15:1, 17:2, 18:3"
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.text_changed.connect(func(t):
		var out: Array = []
		for part in t.split(",", false):
			var kv: PackedStringArray = str(part).strip_edges().split(":")
			if kv.size() == 2 and kv[0].strip_edges().is_valid_int() and kv[1].strip_edges().is_valid_int():
				out.append([int(kv[0]), int(kv[1])])
		r["stat_table"] = out
		ed._changed())
	parent.add_child(e)


static func _bands_section(ed: PsxSystemEditor) -> void:
	ed._heading(ed._form, "Result bands (first match wins)")
	ed._hint(ed._form, "A band matches the band value when it is within min..max (either may be blank) or listed in values.")
	ed._records(ed._form, ed._arr("bands"), [{"k": "result", "t": "enum", "o": PsxSystemEditor.RESULTS, "d": "success"}, {"k": "label"},
		{"k": "min", "t": "optint"}, {"k": "max", "t": "optint"}, {"k": "values", "t": "ints", "ph": "e.g. 6, 4"}],
		{"result": "success", "label": "", "min": 1})
	ed._odds = VBoxContainer.new()
	ed._form.add_child(ed._odds)
	_refresh_odds(ed)


## Exact distribution of the band value for pool_keep on values; else Monte Carlo through the ruleset.
static func value_dist(ed: PsxSystemEditor, mod: int, target := 0, keep_adv := 0, n := 3000) -> Dictionary:
	ed._sync()
	var out := {}
	if ed._rs.family() == "pool_keep" and str(ed.data.get("band_on", "value")) == "value":
		var f := ed._rs._faces()
		var m := ed._rs._cap(mod)
		var k := maxi(int(ed.get_field("resolution.dice", 1)), 1) + absi(m)
		for v in range(1, f + 1):
			if m >= 0:
				out[v] = pow(float(v) / f, k) - pow(float(v - 1) / f, k)
			else:
				out[v] = pow(float(f - v + 1) / f, k) - pow(float(f - v) / f, k)
		return out
	for i in n:
		var v := int(ed._rs.roll_model(mod, target, keep_adv)["value"])
		out[v] = float(out.get(v, 0.0)) + 1.0 / n
	return out


## Index of the first band that matches v (-1 = none: the ruleset counts it as a fail).
static func band_index(ed: PsxSystemEditor, v: int) -> int:
	var bands := ed._arr("bands")
	for i in bands.size():
		var b = bands[i]
		if not b is Dictionary:
			continue
		if b.has("values"):
			if b["values"] is Array and b["values"].any(func(x): return int(x) == v):
				return i
			continue
		if b.has("min") and v < int(b["min"]):
			continue
		if b.has("max") and v > int(b["max"]):
			continue
		return i
	return -1


static func band_odds(ed: PsxSystemEditor, mod: int, target := 0, keep_adv := 0) -> Array:
	var out: Array = []
	out.resize(ed._arr("bands").size() + 1)
	out.fill(0.0)
	var dist := value_dist(ed, mod, target, keep_adv)
	for v in dist:
		var i := band_index(ed, int(v))
		out[i if i >= 0 else out.size() - 1] += float(dist[v])
	return out


static func _mods(ed: PsxSystemEditor) -> Array:
	if str(ed.get_field("resolution.family", "")) == "pool_keep":
		var m := mini(int(ed.get_field("resolution.max_steps", 2)), 3)
		return range(-m, m + 1)
	return range(-2, 3)


static func _uses_target(ed: PsxSystemEditor) -> bool:
	return str(ed.get_field("difficulty.mode", "")) == "target" or str(ed.data.get("band_on", "value")) == "margin" \
		or str(ed.get_field("resolution.direction", "over")) == "under"


static func _refresh_odds(ed: PsxSystemEditor) -> void:
	if ed._odds == null or not is_instance_valid(ed._odds):
		return
	for c in ed._odds.get_children():
		c.queue_free()
	ed._heading(ed._odds, "Odds per band, by roll modifier")
	if _uses_target(ed):
		var r := ed._row(ed._odds, "target number")
		ed._spin(r, ed._odds_target, -50, 200, 1, func(v): ed._odds_target = int(v); _refresh_odds(ed))
	var mods := _mods(ed)
	var g := GridContainer.new()
	g.columns = mods.size() + 1
	ed._odds.add_child(g)
	ed._label(g, "band \\ mod")
	for m in mods:
		ed._label(g, "%+d" % m)
	var cols: Array = mods.map(func(m): return band_odds(ed, m, ed._odds_target))
	var bands := ed._arr("bands")
	for i in bands.size() + 1:
		var nm := "(no band: fail)" if i == bands.size() else "%s %s" % [str(bands[i].get("result", "")), str(bands[i].get("label", ""))]
		if i == bands.size() and cols.all(func(c): return float(c[i]) == 0.0):
			continue
		ed._label(g, nm)
		for c in cols:
			ed._label(g, "%d%%" % roundi(float(c[i]) * 100))
	ed._label(g, "any success")
	for m in mods:
		ed._sync()
		ed._label(g, "%d%%" % roundi(ed._rs.p_result(m, ["critical", "success", "partial"], ed._odds_target) * 100))
