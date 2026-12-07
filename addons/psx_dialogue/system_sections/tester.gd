@tool
extends RefCounted
## Systems editor: the dice tester.
## Split out of addons/psx_dialogue/system_editor.gd: static functions taking the PsxSystemEditor as `ed`;
## %s keeps a forward with the same signature for each.

static func _tester_section(ed: PsxSystemEditor) -> void:
	ed._heading(ed._form, "Dice tester")
	var t := ed._tester
	var r := ed._row(ed._form, "check")
	ed._enum(r, t, "check", [""] + ed.check_ids())
	ed._check(r, t, "trained", "trained / has tag")
	ed._label(r, "rank")
	ed._int(r, t, "rank", 0, 0, 20)
	ed._label(r, "stat value")
	ed._int(r, t, "stat", 10, -20, 100)
	r = ed._row(ed._form, "difficulty")
	var lad: Array = ed.get_field("difficulty.ladder", [])
	if str(ed.get_field("difficulty.mode", "")) == "ladder" and lad is Array and not lad.is_empty():
		var idx: Array = range(lad.size())
		ed._option(r, idx, str(t["rung"]), func(v): t["rung"] = int(v), idx.map(func(i): return "%s (%+d)" % [lad[i].get("label", ""), int(lad[i].get("mod", 0))]))
	if ed._uses_target():
		ed._label(r, "target")
		ed._int(r, t, "target", 10, -50, 200)
	ed._label(r, "extra mod/steps")
	ed._int(r, t, "extra", 0, -10, 10)
	ed._option(r, [0, 1, -1], str(t["adv"]), func(v): t["adv"] = int(v), ["normal", "advantage", "disadvantage"])
	r = ed._row(ed._form, "")
	ed._btn(r, "Roll once", func(): roll_test(ed, 1))
	ed._label(r, "or")
	ed._int(r, t, "n", 1000, 10, 100000)
	ed._btn(r, "Roll N times", func(): roll_test(ed, int(t["n"])))
	ed._tester_out = RichTextLabel.new()
	ed._tester_out.bbcode_enabled = true
	ed._tester_out.fit_content = true
	ed._form.add_child(ed._tester_out)


## The tester's roll modifier, target and keep-advantage, from its settings (same rules as unit_mod).
static func tester_roll_args(ed: PsxSystemEditor) -> Dictionary:
	var t := ed._tester
	var mc: Dictionary = ed.get_field("resolution.modifiers", {})
	var what := str(t["check"])
	var mod := int(t["extra"])
	var tag := ed._record("tags", what)
	if not tag.is_empty():
		mod += int(tag.get("roll_mod", 0)) if bool(t["trained"]) else 0
	elif bool(t["trained"]) and not ed._record("skills", what).is_empty():
		mod += int(mc.get("trained", 0))
	if str(mc.get("rank", "none")) == "add":
		mod += int(t["rank"])
	var stat_id := what if not ed._record("stats", what).is_empty() else str(ed._record("skills", what).get("stat", ""))
	if stat_id != "":
		match str(mc.get("stat", "none")):
			"value": mod += int(t["stat"])
			"mod": mod += floori((int(t["stat"]) - 10) / 2.0)
	var lad: Array = ed.get_field("difficulty.ladder", [])
	if str(ed.get_field("difficulty.mode", "")) == "ladder" and lad is Array and int(t["rung"]) < lad.size():
		mod += int(lad[int(t["rung"])].get("mod", 0))
	var target := int(t["target"])
	if str(ed.get_field("resolution.direction", "over")) == "under":
		match str(ed.get_field("resolution.base_target", "none")):
			"stat": target = int(t["stat"])
			"skill": target = int(t["rank"])
			"stat_plus_skill": target = int(t["stat"]) + int(t["rank"])
	var keep := 0
	if str(ed.get_field("resolution.advantage", "modifier")) == "keep" and str(ed.get_field("resolution.family", "")) == "sum":
		keep = int(t["adv"])
	else:
		mod += int(t["adv"])
	return {"mod": mod, "target": target, "keep": keep}


## Rolls n times; returns {"counts": [per band + none], "expected": [...], "last": roll}. Also fills the tester's output.
static func roll_test(ed: PsxSystemEditor, n: int) -> Dictionary:
	ed._sync()
	var a := tester_roll_args(ed)
	var bands := ed._arr("bands")
	var counts: Array = []
	counts.resize(bands.size() + 1)
	counts.fill(0)
	var last := {}
	for i in n:
		last = ed._rs.roll_model(int(a["mod"]), int(a["target"]), int(a["keep"]))
		var bi := ed.band_index(int(last["value"]))
		counts[bi if bi >= 0 else bands.size()] += 1
	var expected := ed.band_odds(int(a["mod"]), int(a["target"]), int(a["keep"]))
	var lines: Array = []
	if n == 1:
		var bi := ed.band_index(int(last["value"]))
		var b: Dictionary = bands[bi] if bi >= 0 else {"result": "fail", "label": "(no band)"}
		lines.append("mod %+d  rolls %s  value %d  →  [b]%s[/b] (%s)" % [int(a["mod"]), str(last["rolls"]), int(last["value"]), b.get("label", ""), b.get("result", "")])
	else:
		lines.append("%d rolls at mod %+d%s:" % [n, int(a["mod"]), (" target %d" % int(a["target"])) if ed._uses_target() else ""])
		for i in bands.size() + 1:
			if i == bands.size() and counts[i] == 0 and float(expected[i]) == 0.0:
				continue
			var nm := "(no band)" if i == bands.size() else str(bands[i].get("label", bands[i].get("result", "")))
			var got: float = 100.0 * int(counts[i]) / n
			var off := absf(got - float(expected[i]) * 100.0) > 3.0 + 300.0 / sqrt(n)
			lines.append("%s%s: %.1f%%  (computed %.1f%%)%s" % ["[color=#ff7a7a]" if off else "", nm, got, float(expected[i]) * 100.0, "[/color]" if off else ""])
	if ed._tester_out and is_instance_valid(ed._tester_out):
		ed._tester_out.text = "\n".join(lines)
	return {"counts": counts, "expected": expected, "last": last}
