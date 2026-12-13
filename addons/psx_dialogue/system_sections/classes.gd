@tool
extends RefCounted
const _Effects := preload("res://addons/psx_dialogue/system_sections/effects.gd")
## Systems editor: classes, backgrounds, lists and advancement.
## Split out of addons/psx_dialogue/system_editor.gd: static functions taking the PsxSystemEditor as `ed`;
## %s keeps a forward with the same signature for each.

static func _advancement_section(ed: PsxSystemEditor) -> void:
	ed._heading(ed._form, "Advancement")
	var a := ed._sub(ed.data, "advancement")
	var r := ed._row(ed._form, "mode")
	ed._enum(r, a, "mode", ["none", "xp", "milestone"], "none", true)
	ed._label(r, "party XP per failed roll")
	ed._int(r, a, "xp_on_fail", 0, 0, 99)
	var pr := ed._row(ed._form, "XP purchases")
	var pc: Dictionary = a["purchase"] if a.get("purchase", null) is Dictionary else {}
	ed._label(pr, "list")
	ed._option(pr, [""] + ed._ids("lists"), str(pc.get("list", "")), func(v):
		if str(v) == "":
			a.erase("purchase")
		else:
			pc["list"] = str(v)
			a["purchase"] = pc
		ed._changed(true), ["(none)"] + ed._ids("lists"))
	if not pc.is_empty():
		ed._label(pr, "new pick XP")
		ed._int(pr, pc, "new", 3, 0, 99)
		ed._label(pr, "upgrade XP")
		ed._int(pr, pc, "upgrade", 2, 0, 99)
	ed._hint(ed._form, "XP purchases (Ironsworn's Advance): each unit spends its share of the party XP on a new entry of that list or one of an owned entry's upgrades (level-up screen).")
	if str(a.get("mode", "none")) == "none":
		return
	ed._label(r, "level cap")
	ed._int(r, a, "level_cap", 1, 1, 99)
	if str(a.get("mode", "")) == "xp":
		ed._ints(ed._row(ed._form, "xp for level 2, 3, ..."), a, "xp", "e.g. 300, 900, 2700")
	var pl := ed._sub(a, "per_level")
	r = ed._row(ed._form, "per level")
	for k in ["stat_points", "skill_ranks", "picks"]:
		ed._label(r, k)
		ed._int(r, pl, k, 0, 0, 99)
	r = ed._row(ed._form, "picks come from")
	ed._enum(r, a, "pick_list", [""] + ed._ids("lists"), "")
	ed._label(r, "max skill rank")
	ed._int(r, a, "max_rank", 99, 1, 99)
	ed._label(r, "skill cap")
	ed._enum(r, a, "rank_cap", ["fixed", "stat"], "fixed")
	ed._hint(ed._form, "Grants are spent on the level-up screen (party menu). A milestone dialogue event {\"type\": \"ruleset\", \"advance\": true} gives everyone a level.")


## G6: the class's sample unit (same id) written straight to the system's units.json, so the Problems entry
## "has no sample unit" can be fixed from here. Units › that system then edits it.
static func _create_sample_unit(ed: PsxSystemEditor, c: Dictionary) -> void:
	var cid := str(c.get("id", ""))
	var path := "res://data/systems/%s/units.json" % ed.sid
	var units: Dictionary = ed.read_json(path) if FileAccess.file_exists(path) else {}
	if units.has(cid):
		return
	var rec := {"name": str(c.get("name", cid)), "class": cid, "ruleset": "custom", "system": ed.sid, "kind": "character", "level": 1}
	units[cid] = rec
	ed.write_json(path, units)
	if not ed._content.has("units"):
		ed._content["units"] = {}
	ed._content["units"][cid] = rec
	ed._changed(true)


static func _classes_section(ed: PsxSystemEditor) -> void:
	ed._heading(ed._form, "Classes")
	var hpf := str(ed.get_field("harm.hp_field", "hp"))
	ed._hint(ed._form, "Each class needs a sample unit with the same id (units.json). Max hp is the class field '%s' (harm)." % hpf)
	var arr := ed._arr("classes")
	var skills: Array = ed.check_ids()
	var abilities := ed._content_ids("abilities")
	for i in arr.size():
		if not arr[i] is Dictionary:
			continue
		var c: Dictionary = arr[i]
		var box := VBoxContainer.new()
		ed._form.add_child(box)
		var r := ed._row(box, "id")
		ed._text(r, c, "id", ed.sid + "_", true)
		ed._label(r, "name")
		ed._text(r, c, "name", "", true)
		ed._label(r, hpf)
		ed._int(r, c, hpf, 6, 0, 999)
		ed._btn(r, "↑", func():
			if i > 0:
				arr.insert(i - 1, arr.pop_at(i))
				ed._changed(true))
		ed._btn(r, "Copy", func():
			var d: Dictionary = c.duplicate(true)
			d["id"] = str(c.get("id", "")) + "_copy"
			arr.insert(i + 1, d)
			ed._changed(true))
		ed._btn(r, "✕", func(): arr.remove_at(i); ed._changed(true))
		var cid := str(c.get("id", ""))
		if cid != "" and not ed._content.get("units", {}).has(cid):
			ed._btn(r, "Create sample unit", func(): _create_sample_unit(ed, c)).tooltip_text = \
				"Adds a starting unit '%s' to data/systems/%s/units.json (edit it in Story › Units)" % [cid, ed.sid]
		ed._text(ed._row(box, "desc"), c, "desc")
		ed._id_list(ed._row(box, "skills"), c, "skills", skills)
		var lv := ed._sub(ed._sub(c, "levels"), "1")
		ed._id_list(ed._row(box, "level 1 abilities"), lv, "abilities", abilities)
		var eq := ed._sub(c, "equipment")
		r = ed._row(box, "equipment")
		for slot in PsxSystemEditor.SLOTS:
			ed._label(r, slot)
			var items := ed._content_ids("items", func(it): return it is Dictionary and str(it.get("slot", "")) == slot)
			ed._option(r, [""] + items, str(eq.get(slot, "")), func(v):
				if str(v) == "":
					eq.erase(slot)
				else:
					eq[slot] = str(v)
				ed._changed(), ["(none)"] + items)
		_class_picks(ed, box, c)
		_class_features(ed, box, c)
		box.add_child(HSeparator.new())
	ed._btn(ed._form, "+ class", func():
		arr.append({"id": ed.sid + "_class_%d" % (arr.size() + 1), "name": "", "desc": "", hpf: 6, "skills": [], "equipment": {},
			"levels": {"1": {"abilities": []}}, "picks": []})
		ed._changed(true))


static func _backgrounds_section(ed: PsxSystemEditor) -> void:
	ed._heading(ed._form, "Backgrounds (optional; each grants one skill)")
	ed._records(ed._form, ed._arr("backgrounds"), [{"k": "id"}, {"k": "name"}, {"k": "skill", "t": "enum", "o": [""] + ed.check_ids()},
		{"k": "items", "t": "ids", "o": ed._content_ids("items"), "h": "starting gear"}, {"k": "desc"}],
		{"id": "", "name": "", "skill": "", "items": [], "desc": ""})


## A list of strings as "a, b".
static func _strs(ed: PsxSystemEditor, parent: Control, d: Dictionary, key: String, ph := "") -> LineEdit:
	var e := LineEdit.new()
	e.text = ", ".join(d.get(key, []).map(func(x): return str(x))) if d.get(key, []) is Array else ""
	e.placeholder_text = ph
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.text_changed.connect(func(t):
		var arr: Array = Array(t.split(",", false)).map(func(x): return str(x).strip_edges()).filter(func(x): return x != "")
		if arr.is_empty():
			d.erase(key)
		else:
			d[key] = arr
		ed._changed())
	parent.add_child(e)
	return e


## A class's picks (chosen in the class step): [{id, label, options: [{id, name, desc, skill, abilities, items}]}].
static func _class_picks(ed: PsxSystemEditor, box: VBoxContainer, c: Dictionary) -> void:
	if not c.get("picks", []) is Array or not c.has("picks"):
		c["picks"] = []
	var picks: Array = c["picks"]
	ed._label(box, "Picks (one option of each is chosen in the creator's class step):")
	for i in picks.size():
		if not picks[i] is Dictionary:
			continue
		var pk: Dictionary = picks[i]
		var r := ed._row(box, "  pick id")
		ed._text(r, pk, "id", "gear", true)
		ed._label(r, "label")
		ed._text(r, pk, "label", "Gear")
		ed._btn(r, "✕ pick", func(): picks.remove_at(i); ed._changed(true))
		if not pk.get("options", []) is Array:
			pk["options"] = []
		var opts: Array = pk["options"]
		for j in opts.size():
			var o: Dictionary = opts[j]
			var orow := ed._row(box, "    option")
			ed._text(orow, o, "id", "id", true)
			ed._text(orow, o, "name", "name", true)
			ed._text(orow, o, "desc", "desc")
			ed._label(orow, "skill")
			ed._enum(orow, o, "skill", [""] + ed.check_ids(), "")
			ed._btn(orow, "✕", func(): opts.remove_at(j); ed._changed(true))
			var orow2 := ed._row(box, "      grants")
			ed._label(orow2, "abilities")
			ed._id_list(orow2, o, "abilities", ed._content_ids("abilities"))
			ed._label(orow2, "items")
			ed._items_field(orow2, o, "items")
		ed._btn(box, "    + option", func(): opts.append({"id": "opt_%d" % (opts.size() + 1), "name": "", "desc": ""}); ed._changed(true))
	ed._btn(box, "+ pick", func(): picks.append({"id": "pick_%d" % (picks.size() + 1), "label": "", "options": []}); ed._changed(true))


## A class's features per level: classes[].levels.<n>.features[] = {id, name, desc, abilities, items, skill, effects}.
## Grants are added when the unit reaches that level (level 1: when the character is made); effects run from then on.
static func _class_features(ed: PsxSystemEditor, box: VBoxContainer, c: Dictionary) -> void:
	var lvs := ed._sub(c, "levels")
	var cap := maxi(1, int(ed.get_field("advancement.level_cap", 1)))
	for k in lvs.keys():
		if str(k).is_valid_int():
			cap = maxi(cap, int(k))
	ed._label(box, "Features (per level: what the class gains when it reaches that level):")
	for l in range(1, cap + 1):
		var lvd = lvs.get(str(l), {})
		var has := false
		if lvd is Dictionary and lvd.get("features", []) is Array:
			has = not lvd.get("features", []).is_empty()
		var lr := ed._row(box, "  level %d" % l)
		ed._btn(lr, "+ feature", func():
			var lv := ed._sub(lvs, str(l))
			var fs: Array = lv["features"] if lv.get("features", null) is Array else []
			fs.append({"id": "feature_%d_%d" % [l, fs.size() + 1], "name": "", "desc": ""})
			lv["features"] = fs
			ed._changed(true))
		if not has:
			continue
		var fs: Array = lvs[str(l)]["features"]
		for j in fs.size():
			if not fs[j] is Dictionary:
				continue
			var f: Dictionary = fs[j]
			var fr := ed._row(box, "    feature")
			ed._text(fr, f, "id", "id", true)
			ed._text(fr, f, "name", "name", true)
			ed._text(fr, f, "desc", "description")
			ed._btn(fr, "✕", func():
				fs.remove_at(j)
				if fs.is_empty():
					lvs[str(l)].erase("features")
				ed._changed(true))
			var gr := ed._row(box, "      grants")
			ed._label(gr, "abilities")
			ed._id_list(gr, f, "abilities", ed._content_ids("abilities"))
			ed._label(gr, "items")
			ed._items_field(gr, f, "items")
			ed._label(gr, "skill")
			ed._enum(gr, f, "skill", [""] + ed.check_ids(), "")
			if str(f.get("skill", "x")) == "":
				f.erase("skill")
			_Effects.effects_rows(ed, f, "      effects", box)


static func _lists_section(ed: PsxSystemEditor) -> void:
	ed._heading(ed._form, "Lists (what picks/gear steps and level-up picks choose from)")
	ed._hint(ed._form, "Each entry may grant abilities, items, a skill or a status (a lasting passive). kind is a hint for the creator: text = plain words kept on the sheet.")
	var arr := ed._arr("lists")
	for i in arr.size():
		if not arr[i] is Dictionary:
			continue
		var l: Dictionary = arr[i]
		var r := ed._row(ed._form, "list id")
		ed._text(r, l, "id", "", true)
		ed._label(r, "name")
		ed._text(r, l, "name")
		ed._label(r, "kind")
		ed._enum(r, l, "kind", ["abilities", "items", "statuses", "text"], "abilities")
		ed._btn(r, "✕", func(): arr.remove_at(i); ed._changed(true))
		if not l.get("entries", []) is Array:
			l["entries"] = []
		var ents: Array = l["entries"]
		for j in ents.size():
			var e: Dictionary = ents[j]
			var er := ed._row(ed._form, "  entry")
			ed._text(er, e, "id", "id", true)
			ed._text(er, e, "name", "name", true)
			ed._text(er, e, "desc", "desc")
			ed._btn(er, "↑", func():
				if j > 0:
					ents.insert(j - 1, ents.pop_at(j))
					ed._changed(true))
			ed._btn(er, "✕", func(): ents.remove_at(j); ed._changed(true))
			var er2 := ed._row(ed._form, "    grants")
			ed._label(er2, "abilities")
			ed._id_list(er2, e, "abilities", ed._content_ids("abilities"))
			ed._label(er2, "items")
			ed._items_field(er2, e, "items")
			ed._label(er2, "skill")
			ed._enum(er2, e, "skill", [""] + ed.check_ids(), "")
			ed._label(er2, "status")
			ed._enum(er2, e, "status", [""] + ed._content_ids("statuses"), "")
			if ed._family() == "challenge":
				ed._label(er2, "adds")
				_adds_field(ed, er2, e)
			_Effects.effects_rows(ed, e)
			_upgrades_rows(ed, e)
		ed._btn(ed._form, "  + entry", func(): ents.append({"id": "entry_%d" % (ents.size() + 1), "name": ""}); ed._changed(true))
	ed._btn(ed._form, "+ list", func(): arr.append({"id": "list_%d" % (arr.size() + 1), "name": "", "kind": "abilities", "entries": []}); ed._changed(true))


## A list entry's upgrades (bought with XP, advancement.purchase): [{desc, abilities?, skill?, effects?}].
static func _upgrades_rows(ed: PsxSystemEditor, e: Dictionary) -> void:
	var upl: Array = e["upgrades"] if e.get("upgrades", null) is Array else []
	for i in upl.size():
		if not upl[i] is Dictionary:
			continue
		var up: Dictionary = upl[i]
		var r := ed._row(ed._form, "    upgrade %d" % (i + 2))
		ed._text(r, up, "desc", "description")
		ed._btn(r, "✕", func():
			upl.remove_at(i)
			if upl.is_empty():
				e.erase("upgrades")
			ed._changed(true))
		_Effects.effects_rows(ed, up, "      effects")
	ed._btn(ed._row(ed._form, ""), "+ upgrade", func():
		upl.append({"desc": ""})
		e["upgrades"] = upl
		ed._changed(true))


## A list entry's "adds" {move or ability id: n} (challenge family) as "strike:1, clash:1".
static func _adds_field(ed: PsxSystemEditor, parent: Control, e: Dictionary) -> void:
	var le := LineEdit.new()
	var ad = e.get("adds", {})
	le.text = ", ".join(ad.keys().map(func(k): return "%s:%d" % [k, int(ad[k])])) if ad is Dictionary else ""
	le.placeholder_text = "move:+n, ..."
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	le.text_changed.connect(func(t):
		var out := {}
		for part in t.split(",", false):
			var kv: PackedStringArray = str(part).strip_edges().split(":")
			if kv.size() == 2 and kv[1].strip_edges().is_valid_int():
				out[kv[0].strip_edges()] = int(kv[1])
		if out.is_empty():
			e.erase("adds")
		else:
			e["adds"] = out
		ed._changed())
	parent.add_child(le)
