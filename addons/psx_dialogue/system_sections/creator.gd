@tool
extends RefCounted
## Systems editor: creator steps and preview.
## Split out of addons/psx_dialogue/system_editor.gd: static functions taking the PsxSystemEditor as `ed`;
## %s keeps a forward with the same signature for each.

static func _steps_section(ed: PsxSystemEditor) -> void:
	ed._heading(ed._form, "Character creator (steps, in order)")
	var cr := ed._sub(ed.data, "creator")
	if not cr.get("steps") is Array:
		cr["steps"] = _legacy_steps(ed)
	var steps: Array = cr["steps"]
	var pr := HBoxContainer.new()
	ed._form.add_child(pr)
	ed._hint(pr, "One tab per step; steps with the same tab share it. Begin stays off until every required step is done.")
	ed._btn(pr, "▶ Preview creator", ed.preview_creator)
	for i in steps.size():
		if not steps[i] is Dictionary:
			continue
		var st: Dictionary = steps[i]
		var box := VBoxContainer.new()
		ed._form.add_child(box)
		var r := ed._row(box, "%d." % (i + 1))
		ed._text(r, st, "id", "id", true)
		ed._option(r, RulesetCustom.STEP_TYPES, str(st.get("type", "")), func(v):
			var keep := {}
			for k in ["id", "title", "tab", "help", "required"]:
				if st.has(k):
					keep[k] = st[k]
			st.clear()
			st.merge(keep)
			st["type"] = str(v)
			st.merge(PsxSystemEditor.STEP_DEFAULTS.get(str(v), {}).duplicate(true))
			ed._changed(true))
		ed._text(r, st, "title", "title", true)
		ed._text(r, st, "tab", "tab (= title)")
		ed._check(r, st, "required", "required")
		ed._btn(r, "↑", func():
			if i > 0:
				steps.insert(i - 1, steps.pop_at(i))
				ed._changed(true))
		ed._btn(r, "↓", func():
			if i < steps.size() - 1:
				steps.insert(i + 1, steps.pop_at(i))
				ed._changed(true))
		ed._btn(r, "✕", func(): steps.remove_at(i); ed._changed(true))
		ed._text(ed._row(box, "help"), st, "help", "shown under the title")
		_step_fields(ed, box, st)
		box.add_child(HSeparator.new())
	ed._btn(ed._form, "+ step", func():
		steps.append({"id": "step_%d" % (steps.size() + 1), "type": "text", "title": "Notes", "help": "", "required": false,
			"fields": [{"id": "notes", "label": "Notes"}]})
		ed._changed(true))


## What a file without steps gets (the ruleset's defaults), as a starting point to edit.
static func _legacy_steps(ed: PsxSystemEditor) -> Array:
	ed._rs.set_system_data(ed.sid, ed.data)
	ed._rs.use_system(ed.sid)
	var out: Array = ed._rs.creator_steps().duplicate(true)
	ed._rs.use_system("")
	return out


## The fields of one step's type, and only those.
static func _step_fields(ed: PsxSystemEditor, box: VBoxContainer, st: Dictionary) -> void:
	match str(st.get("type", "")):
		"name_look":
			var r := ed._row(box, "name max length")
			ed._int(r, st, "max_length", 20, 1, 60)
		"stats":
			var r := ed._row(box, "mode")
			ed._enum(r, st, "mode", RulesetCustom.STAT_MODES, "fixed", true)
			match str(st.get("mode", "fixed")):
				"array":
					ed._label(r, "values (one per stat, in stat order)")
					ed._ints(r, st, "array", "e.g. 3, 2, 1")
				"point_buy":
					ed._label(r, "points")
					ed._int(r, st, "points", 10, 0, 999)
					ed._label(r, "min")
					ed._int(r, st, "min", 1, -99, 99)
					ed._label(r, "max")
					ed._int(r, st, "max", 5, -99, 99)
					ed._check(r, st, "spend_all", "must spend all")
					ed._hint(box, "Cost table (empty = 1 point per step above min):")
					if not st.get("cost", []) is Array:
						st["cost"] = []
					ed._records(box, st["cost"], [{"k": "value", "t": "int"}, {"k": "cost", "t": "int"}], {"value": 0, "cost": 0})
				"roll":
					ed._label(r, "dice per stat")
					ed._text(r, st, "dice", "3d6")
					ed._label(r, "rerolls")
					ed._int(r, st, "rerolls", 0, 0, 9)
				_:
					ed._label(r, "(each stat's default)")
		"skills":
			var r := ed._row(box, "mode")
			ed._enum(r, st, "mode", ["pick", "ranks"], "pick", true)
			if str(st.get("mode", "pick")) == "ranks":
				ed._label(r, "budget")
				ed._int(r, st, "budget", 4, 0, 99)
				ed._label(r, "max per skill")
				ed._int(r, st, "max_rank", 2, 1, 99)
			else:
				ed._label(r, "pick")
				ed._int(r, st, "count", 2, 0, 99)
			ed._id_list(ed._row(box, "from (empty = all)"), st, "from", ed._ids("skills"))
		"tags":
			var r := ed._row(box, "max length")
			ed._int(r, st, "max_length", 24, 0, 200)
			if not st.get("slots", []) is Array:
				st["slots"] = []
			var slots: Array = st["slots"]
			for j in slots.size():
				var sl: Dictionary = slots[j]
				var sr := ed._row(box, "  slot")
				ed._enum(sr, sl, "tag", ed._ids("tags"), "")
				ed._text(sr, sl, "placeholder", "placeholder")
				ed._strs(sr, sl, "suggestions", "suggestions, comma separated")
				ed._check(sr, sl, "optional", "optional")
				ed._btn(sr, "✕", func(): slots.remove_at(j); ed._changed(true))
			ed._btn(box, "  + slot", func(): slots.append({"tag": "", "suggestions": []}); ed._changed(true))
		"gear":
			var r := ed._row(box, "mode")
			ed._enum(r, st, "mode", ["list", "text"], "text", true)
			ed._label(r, "how many")
			ed._int(r, st, "count", 2, 1, 20)
			if str(st.get("mode", "text")) == "list":
				ed._label(r, "list")
				ed._enum(r, st, "list", ed._ids("lists"), "")
			else:
				ed._label(r, "max length")
				ed._int(r, st, "max_length", 24, 0, 200)
				var r2 := ed._row(box, "placeholder")
				ed._text(r2, st, "placeholder", "adjective + noun")
				ed._label(r2, "label")
				ed._text(r2, st, "label", "Item")
				ed._strs(ed._row(box, "suggestions"), st, "suggestions", "Rusty Sword, Lucky Coin")
		"picks":
			var r := ed._row(box, "list")
			ed._enum(r, st, "list", ed._ids("lists"), "")
			ed._label(r, "how many")
			ed._int(r, st, "count", 1, 1, 20)
		"resources":
			var r := ed._row(box, "meters (empty = all)")
			ed._id_list(r, st, "resources", ed._meters())
			ed._label(r, "total at most (0 = no limit)")
			ed._int(r, st, "budget", 0, 0, 99)
		"text":
			var r := ed._row(box, "max length")
			ed._int(r, st, "max_length", 0, 0, 500)
			if not st.get("fields", []) is Array:
				st["fields"] = []
			ed._records(box, st["fields"], [{"k": "id"}, {"k": "label"}, {"k": "placeholder"}, {"k": "multiline", "t": "bool"}, {"k": "optional", "t": "bool"}],
				{"id": "", "label": "", "placeholder": ""})


## Run the creator scene with this system (saved first).
static func preview_creator(ed: PsxSystemEditor) -> void:
	ed.save()
	var key := "editor/run/main_run_args"
	var old := str(ProjectSettings.get_setting(key, ""))
	ProjectSettings.set_setting(key, "-- --creator-preview --system %s" % ed.sid)
	EditorInterface.play_custom_scene("res://scenes/custom_creator.tscn")
	await ed.get_tree().create_timer(3.0).timeout
	ProjectSettings.set_setting(key, old)
