@tool
extends RefCounted
## Systems editor: content tables (the system's abilities, items, statuses), GM moves and trackers.
## Split out of addons/psx_dialogue/system_editor.gd: static functions taking the PsxSystemEditor as `ed`;
## %s keeps a forward with the same signature for each.

static func _content_path(ed: PsxSystemEditor, kind: String) -> String:
	return PsxSystemEditor.DIR + ed.sid + "/" + kind + ".json"


static func load_content(ed: PsxSystemEditor) -> void:
	ed.pack_content = {}
	ed._content_snap = {}
	for kind in PsxSystemEditor.CONTENT_KINDS:
		var arr: Array = []
		var d := StoryBase.read_json(_content_path(ed, kind)) if FileAccess.file_exists(_content_path(ed, kind)) else {}
		for k in d:
			if str(k).begins_with("_") or not d[k] is Dictionary:
				continue
			var rec: Dictionary = (d[k] as Dictionary).duplicate(true)
			rec["id"] = str(k)
			for fk in PsxSystemEditor.FLAT[kind]:
				var p: Array = PsxSystemEditor.FLAT[kind][fk]
				var sub = rec.get(p[0], {})
				if sub is Dictionary and sub.has(p[1]):
					rec[fk] = sub[p[1]]
			arr.append(rec)
		ed.pack_content[kind] = arr
		ed._content_snap[kind] = JSON.stringify(arr)


## Write each changed kind back as {id: record}; nested fields rebuilt, empty ones dropped.
static func save_content(ed: PsxSystemEditor) -> void:
	for kind in PsxSystemEditor.CONTENT_KINDS:
		if JSON.stringify(ed.pack_content.get(kind, [])) == str(ed._content_snap.get(kind, "")):
			continue
		var out := {}
		var path := _content_path(ed, kind)
		var old := StoryBase.read_json(path) if FileAccess.file_exists(path) else {}
		for k in old:   # _format, _doc...: keep the file's own header keys
			if str(k).begins_with("_"):
				out[k] = old[k]
		for rec in ed.pack_content.get(kind, []):
			var id := str(rec.get("id", "")).strip_edges()
			if id == "":
				continue
			var r: Dictionary = (rec as Dictionary).duplicate(true)
			r.erase("id")
			for fk in PsxSystemEditor.FLAT[kind]:
				var p: Array = PsxSystemEditor.FLAT[kind][fk]
				var v = r.get(fk, null)
				r.erase(fk)
				var sub: Dictionary = r.get(p[0], {}) if r.get(p[0], {}) is Dictionary else {}
				if v == null or (v is String and v == "") or (v is bool and not v) or ((v is int or v is float) and v == 0):
					sub.erase(p[1])
				else:
					sub[p[1]] = v
				if sub.is_empty():
					r.erase(p[0])
				else:
					r[p[0]] = sub
			for k in r.keys():
				if r[k] is String and r[k] == "" and k != "name":
					r.erase(k)
			out[id] = r
			ed._content[kind][id] = r
		if out.is_empty() and not FileAccess.file_exists(path):
			continue
		StoryBase.write_json(path, out)
		ed._content_snap[kind] = JSON.stringify(ed.pack_content[kind])


static func add_content(ed: PsxSystemEditor, kind: String, rec: Dictionary) -> void:
	ed.pack_content[kind].append(rec)
	ed._changed(true)


static func _statuses_section(ed: PsxSystemEditor) -> void:
	ed._heading(ed._form, "Abilities, items, statuses")
	ed._hint(ed._form, "This system's own content (data/systems/%s/). Ids must start with \"%s_\". Abilities appear on the hotbar when a class lists them; items in class equipment and creator gear; statuses in harm and combat." % [ed.sid, ed.sid])
	if ed.pack_content.is_empty():
		load_content(ed)
	var checks: Array = [""] + ed.check_ids()
	var statuses: Array = [""] + ed._content_ids("statuses")
	ed._label(ed._form, "Abilities (type attack = a hotbar attack; weapon = uses the equipped weapon's damage)")
	ed._records(ed._form, ed.pack_content["abilities"], [{"k": "id", "ph": ed.sid + "_attack"}, {"k": "name"},
		{"k": "type", "t": "enum", "o": ["attack", "heal", "buff", "self"], "d": "attack"},
		{"k": "skill", "t": "enum", "o": checks, "h": "check"}, {"k": "weapon", "t": "bool", "h": "weapon dmg"},
		{"k": "damage", "ph": "1d6", "h": "damage/heal"}, {"k": "range", "t": "float", "h": "range m"},
		{"k": "anim", "t": "enum", "o": ["slash", "shoot", "cast"], "d": "slash"},
		{"k": "apply_status", "t": "enum", "o": statuses, "h": "status"}, {"k": "status_rounds", "t": "int", "h": "rounds"}],
		{"id": ed.sid + "_", "name": "", "type": "attack", "anim": "slash", "range": 1.6, "weapon": true, "damage": ""})
	var link := HBoxContainer.new()
	ed._form.add_child(link)
	ed._label(link, "Icon, sounds, projectile, description:")
	var mb := MenuButton.new()
	mb.text = "Edit in Story > Abilities ▾"
	mb.tooltip_text = "Opens the ability in the Abilities tab (saves straight to data/systems/%s/abilities.json)" % ed.sid
	for rec in ed.pack_content["abilities"]:
		if str(rec.get("id", "")) != "":
			mb.get_popup().add_item(str(rec.get("name", "")) + "  (" + str(rec["id"]) + ")")
			mb.get_popup().set_item_metadata(mb.get_popup().item_count - 1, str(rec["id"]))
	mb.get_popup().index_pressed.connect(func(i):
		if ed.dirty:
			ed.save()   # the Abilities tab reads the file: write this form's edits first
		if ed.plugin and ed.plugin.has_method("show_ability"):
			ed.plugin.show_ability(ed.sid, str(mb.get_popup().get_item_metadata(i))))
	link.add_child(mb)
	ed._label(ed._form, "Items (weapon damage and armor are what combat reads; armor is subtracted or used as steps per Harm)")
	ed._records(ed._form, ed.pack_content["items"], [{"k": "id", "ph": ed.sid + "_sword"}, {"k": "name"},
		{"k": "slot", "t": "enum", "o": ["weapon", "ranged", "armor", "shield", "accessory", "consumable"], "d": "weapon"},
		{"k": "weapon_damage", "ph": "1d8", "h": "weapon dmg"}, {"k": "ranged", "t": "bool"}, {"k": "weapon_range", "t": "float", "h": "range m"},
		{"k": "armor", "t": "int"}, {"k": "price", "t": "int"}, {"k": "desc", "h": "description"}],
		{"id": ed.sid + "_", "name": "", "slot": "weapon", "price": 0, "desc": ""})
	ed._label(ed._form, "Statuses (hit = roll modifier or steps, ac = armor/defense; skip turn = taken out)")
	ed._records(ed._form, ed.pack_content["statuses"], [{"k": "id", "ph": ed.sid + "_deprived"}, {"k": "name"},
		{"k": "hit", "t": "int"}, {"k": "ac", "t": "int"}, {"k": "skip_turn", "t": "bool", "h": "skip turn"}, {"k": "desc", "h": "description"}],
		{"id": ed.sid + "_", "name": "", "desc": ""})


## gm_moves: what a threat ability's "gm_move" means; a hit may move a tracker. Then per-skill outcomes (PbtA moves).
static func _gm_moves_section(ed: PsxSystemEditor) -> void:
	ed._heading(ed._form, "GM moves (threat abilities' gm_move)")
	ed._records(ed._form, ed._arr("gm_moves"), [{"k": "id"}, {"k": "name"}, {"k": "text"}, {"k": "track", "t": "enum", "o": [""] + ed._sub(ed.data, "trackers").keys()},
		{"k": "add", "t": "int", "d": 1}], {"id": "", "name": ""})
	ed._heading(ed._form, "Skill outcomes in combat (PbtA moves)")
	ed._hint(ed._form, "When a party attack rolls this skill and gets the result: counter = the target hits back; minus = damage dice taken off; status = on the attacker.")
	for sk in ed._arr("skills"):
		if not sk is Dictionary or str(sk.get("id", "")) == "":
			continue
		for res in ["partial", "fail"]:
			var eff := ed._sub(sk, "on_" + res)
			var row := ed._row(ed._form, "%s %s" % [sk["id"], res])
			ed._check(row, eff, "counter", "counter")
			ed._label(row, "minus")
			ed._text(row, eff, "damage_minus", "e.g. 1d6")
			ed._label(row, "status")
			ed._text(row, eff, "status")


static func _trackers_section(ed: PsxSystemEditor) -> void:
	ed._heading(ed._form, "Trackers (clocks)")
	var tr := ed._sub(ed.data, "trackers")
	ed._text(ed._row(ed._form, "flag prefix"), ed.data, "tracker_flag_prefix", ed.sid + "_track_")
	for tid in tr.keys():
		var t: Dictionary = tr[tid]
		var r := ed._row(ed._form, "")
		var holder := [str(tid)]
		var e := LineEdit.new()
		e.text = str(tid)
		e.custom_minimum_size.x = 120
		e.text_changed.connect(func(nt):
			nt = AssetImporter.slug(nt)
			if nt == "" or tr.has(nt):
				return
			var copy := tr.duplicate()
			tr.clear()
			for k in copy:
				tr[nt if k == holder[0] else k] = copy[k]
			holder[0] = nt
			ed._changed())
		r.add_child(e)
		ed._text(r, t, "name", "name", true)
		ed._label(r, "max")
		ed._int(r, t, "max", 4, 1, 99)
		ed._label(r, "start")
		ed._int(r, t, "start", 0, 0, 99)
		ed._btn(r, "✕", func(): tr.erase(holder[0]); ed._changed(true))
	ed._btn(ed._form, "+ tracker", func():
		var n := 1
		while tr.has("clock_%d" % n):
			n += 1
		tr["clock_%d" % n] = {"name": "Clock", "max": 4, "start": 0}
		ed._changed(true))


## Story > Abilities saved an ability of this system: take its fields into the open form so a later Save here
## doesn't write the old copy back. A form that had no unsaved content edits stays clean.
static func ability_saved_outside(ed: PsxSystemEditor, system_id: String, id: String, rec: Dictionary) -> void:
	if system_id != ed.sid or not ed.pack_content.has("abilities"):
		return
	var clean := JSON.stringify(ed.pack_content["abilities"]) == str(ed._content_snap.get("abilities", ""))
	if not ed.pack_content["abilities"].any(func(r): return str(r.get("id", "")) == id):
		ed.pack_content["abilities"].append({"id": id})   # made in Story › Abilities (New / Copy)
	for r in ed.pack_content["abilities"]:
		if str(r.get("id", "")) == id:
			for k in r.keys():
				if k != "id" and not rec.has(k) and not PsxSystemEditor.FLAT["abilities"].has(k):
					r.erase(k)
			for k in rec:
				r[k] = rec[k].duplicate(true) if rec[k] is Dictionary or rec[k] is Array else rec[k]
	if clean:
		ed._content_snap["abilities"] = JSON.stringify(ed.pack_content["abilities"])
