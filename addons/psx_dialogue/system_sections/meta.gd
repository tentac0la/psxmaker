@tool
extends RefCounted
## Systems editor: meta, checks (stats/skills) and misc sections.
## Split out of addons/psx_dialogue/system_editor.gd: static functions taking the PsxSystemEditor as `ed`;
## %s keeps a forward with the same signature for each.

static func _meta_section(ed: PsxSystemEditor) -> void:
	ed._heading(ed._form, "Meta (who made these rules; all required but desc)")
	var m := ed._sub(ed.data, "meta")
	for k in ["name", "version", "author", "licence", "credit", "source_url"]:
		ed._text(ed._row(ed._form, k), m, k, {"licence": "e.g. CC BY 4.0", "credit": "the attribution line the licence asks for"}.get(k, ""), true)
	ed._text(ed._row(ed._form, "desc"), m, "desc")
	# the character creator's "?" panel: plain-language guide (core roll, what the stats mean, what to pick)
	var hr := ed._row(ed._form, "help text")
	var te := TextEdit.new()
	te.text = str(ed.data.get("help", ""))
	te.custom_minimum_size = Vector2(360, 90)
	te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	te.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	te.text_changed.connect(func(): ed.data["help"] = te.text; ed._changed())
	hr.add_child(te)
	# the combat ability menu: "" = the small hotbar wheel, radial = big popup wheel, command = stacked command menu
	var ur := ed._row(ed._form, "ability menu")
	var ui: Dictionary = ed.data.get("ui", {}) if ed.data.get("ui", {}) is Dictionary else {}
	ed._option(ur, ["", "radial", "command"], str(ui.get("ability_menu", "")), func(v):
		var u2: Dictionary = ed.data.get("ui", {}) if ed.data.get("ui", {}) is Dictionary else {}
		if str(v) == "":
			u2.erase("ability_menu")
		else:
			u2["ability_menu"] = str(v)
		if u2.is_empty():
			ed.data.erase("ui")
		else:
			ed.data["ui"] = u2
		ed._changed(), ["(small wheel)", "radial (big popup wheel)", "command (command menu)"])


static func _checks_section(ed: PsxSystemEditor) -> void:
	ed._heading(ed._form, "Stats")
	ed._hint(ed._form, "Numbers a character has (stored per unit in its rules state, not the engine's six scores). May be empty.")
	ed._records(ed._form, ed._arr("stats"), [{"k": "id"}, {"k": "name"}, {"k": "min", "t": "int"}, {"k": "max", "t": "int", "d": 10},
		{"k": "default", "t": "int"}, {"k": "desc"}], {"id": "", "name": "", "min": 0, "max": 10, "default": 0})
	ed._heading(ed._form, "Skills (the check ids dialogues name)")
	ed._records(ed._form, ed._arr("skills"), [{"k": "id"}, {"k": "name"}, {"k": "stat", "t": "enum", "o": [""] + ed._ids("stats")}, {"k": "text"}]
		+ ([{"k": "stats", "t": "ids", "o": ed._ids("stats") + ed._ids("resources"), "h": "stats (best rolled)"}] if ed._family() == "challenge" else [])
		+ ([{"k": "base", "t": "int", "h": "base %"}, {"k": "base_stat", "t": "enum", "o": [""] + ed._ids("stats"), "h": "or stat"},
			{"k": "base_x", "t": "int", "d": 1, "h": "x"}, {"k": "group"}] if ed._family() == "percentile" else []),
		{"id": "", "name": ""})
	ed._heading(ed._form, "Tags (free-text descriptors, FU style)")
	ed._records(ed._form, ed._arr("tags"), [{"k": "id"}, {"k": "name"}, {"k": "roll_mod", "t": "int"}, {"k": "auto", "t": "bool"}],
		{"id": "", "name": "", "roll_mod": 1})


static func _misc_section(ed: PsxSystemEditor) -> void:
	ed._lists_section()
	preload("res://addons/psx_dialogue/system_sections/effects.gd").pick_effects_section(ed)
	ed._steps_section()
	ed._heading(ed._form, "Text")
	var tx := ed._sub(ed.data, "text")
	var r := ed._row(ed._form, "bonus word")
	ed._text(r, tx, "bonus_word", "step")
	ed._check(r, tx, "keep_text", "show kept die", true)
