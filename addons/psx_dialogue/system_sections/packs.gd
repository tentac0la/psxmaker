@tool
extends RefCounted
## Systems editor: pack export and import.
## Split out of addons/psx_dialogue/system_editor.gd: static functions taking the PsxSystemEditor as `ed`;
## %s keeps a forward with the same signature for each.

## Save only pending edits (a save rewrites the file in tidy key order).
static func _flush(ed: PsxSystemEditor) -> void:
	if ed.dirty:
		ed.save()


static func open_export(ed: PsxSystemEditor) -> void:
	if ed.sid == "":
		ed._status.text = "Pick a system to export."
		return
	_flush(ed)
	var dlg := ConfirmationDialog.new()
	dlg.title = "Export pack: " + ed.sid
	dlg.ok_button_text = "Choose folder…"
	var box := VBoxContainer.new()
	dlg.add_child(box)
	var meta: Dictionary = ed.data.get("meta", {})
	var fields := {}
	for k in ["version", "licence", "credit", "author", "source_url"]:
		var r := ed._row(box, k)
		var le := LineEdit.new()
		le.text = str(meta.get(k, ""))
		le.custom_minimum_size.x = 360
		r.add_child(le)
		fields[k] = le
	var opts := {}
	for o in PsxSystemEditor.PACK_OPTS:
		var cb := CheckBox.new()
		cb.text = o[1]
		cb.button_pressed = true
		box.add_child(cb)
		opts[o[0]] = cb
	var adv := ed.adventures_for(ed.sid).filter(func(a): return str(GameData.table("adventures")[a].get("system", "")) == ed.sid)
	ed._hint(box, "Adventures: " + (", ".join(adv) if not adv.is_empty() else "(none use this system)"))
	ed.add_child(dlg)
	dlg.confirmed.connect(func():
		var m := {}
		for k in fields:
			m[k] = (fields[k] as LineEdit).text.strip_edges()
		if m["licence"] == "" or m["credit"] == "":
			ed._status.text = "Export refused: licence and credit are required."
			dlg.queue_free()
			return
		var o2 := {}
		for k in opts:
			o2[k] = (opts[k] as CheckBox).button_pressed
		var fd := FileDialog.new()
		fd.access = FileDialog.ACCESS_FILESYSTEM
		fd.file_mode = FileDialog.FILE_MODE_OPEN_DIR
		fd.title = "Export %s to folder" % ed.sid
		ed.add_child(fd)
		fd.dir_selected.connect(func(dir): _do_export(ed, dir, o2, m); fd.queue_free())
		fd.canceled.connect(fd.queue_free)
		fd.popup_centered_ratio(0.6)
		dlg.queue_free())
	dlg.canceled.connect(dlg.queue_free)
	dlg.popup_centered()


static func _do_export(ed: PsxSystemEditor, dir: String, opts: Dictionary, meta: Dictionary) -> void:
	var r := SystemPack.export_pack(ed.sid, dir, opts, meta)
	var msg := ("Exported %d file(s):\n%s\n%s" % [r["manifest"]["files"].size(), r["folder"], r["zip"]]) if r["ok"] else "Export failed: " + str(r["error"])
	if r["ok"] and not r["warnings"].is_empty():
		msg += "\n\nWarnings:\n• " + "\n• ".join(r["warnings"])
	ed._status.text = "Exported." if r["ok"] else "Export failed."
	_info(ed, "Export pack", msg)


static func open_import(ed: PsxSystemEditor) -> void:
	var fd := FileDialog.new()
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.file_mode = FileDialog.FILE_MODE_OPEN_ANY
	fd.filters = PackedStringArray(["*.zip ; Pack zip", "pack.json ; Pack folder manifest"])
	fd.title = "Import pack (a .zip, a pack folder or its pack.json)"
	ed.add_child(fd)
	fd.file_selected.connect(func(p): _review_import(ed, p); fd.queue_free())
	fd.dir_selected.connect(func(p): _review_import(ed, p); fd.queue_free())
	fd.canceled.connect(fd.queue_free)
	fd.popup_centered_ratio(0.6)


## The summary: manifest, every file that would be written, conflicts and the policy for them.
static func _review_import(ed: PsxSystemEditor, path: String, policy := "skip", new_id := "") -> void:
	var pack := SystemPack.read_pack(path)
	var errs: Array = pack["errors"] if not pack["ok"] else SystemPack.check_pack(pack)
	if not errs.is_empty():
		_info(ed, "Import rejected", "• " + "\n• ".join(errs))
		return
	var pl := SystemPack.plan(pack, policy, new_id)
	if not pl["ok"]:
		_info(ed, "Import rejected", "• " + "\n• ".join(pl["errors"]))
		return
	var m: Dictionary = pack["manifest"]
	var dlg := ConfirmationDialog.new()
	dlg.title = "Import pack: " + str(m["id"])
	dlg.ok_button_text = "Import"
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(640, 420)
	dlg.add_child(box)
	ed._label(box, "%s %s by %s\nLicence: %s\nCredit: %s\nNeeds: format %s, engine %s%s" % [m["name"], m["version"], m["author"], m["licence"],
		m["credit"], m["format_min"], m["engine_min"], (", " + ", ".join(m.get("depends", []).map(func(d): return str(d.get("id", d)) if d is Dictionary else str(d)))) if not m.get("depends", []).is_empty() else ""])
	var r := ed._row(box, "On conflict")
	var pick := [policy]
	var idle := LineEdit.new()
	idle.placeholder_text = "%s_2" % m["id"]
	idle.text = new_id
	ed._option(r, SystemPack.POLICIES, policy, func(v): pick[0] = str(v))
	r.add_child(idle)
	ed._btn(r, "Re-check", func(): dlg.queue_free(); _review_import(ed, path, pick[0], idle.text.strip_edges()))
	ed._hint(box, "%d conflict(s). skip: keep yours; overwrite: take the pack's; rename: import the system as a new id (its \"<id>_\" prefixes and references are rewritten) and give clashing items that id as a prefix. Press Re-check after changing." % pl["conflicts"])
	var list := RichTextLabel.new()
	list.bbcode_enabled = true
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.text = "\n".join(Array(SystemPack.describe(pl)).map(func(l): return ("[color=#ff9a6a]%s[/color]" % l) if l.contains("(conflict)") else l))
	box.add_child(list)
	ed.add_child(dlg)
	dlg.confirmed.connect(func():
		var applied := SystemPack.apply(pl)
		dlg.queue_free()
		var probs := PsxSystemEditor.run_validator()
		ed.refresh_files()
		_info(ed, "Import pack", "%s: %d file(s) written.\n\nValidator: %s" % [pl["id"], applied["written"].size(),
			"0 problems." if probs.is_empty() else "%d problem(s):\n• %s" % [probs.size(), "\n• ".join(probs)]]))
	dlg.canceled.connect(dlg.queue_free)
	dlg.popup_centered()


static func _info(ed: PsxSystemEditor, title: String, text: String) -> void:
	var a := AcceptDialog.new()
	a.title = title
	a.dialog_text = text
	ed.add_child(a)
	a.confirmed.connect(a.queue_free)
	a.popup_centered()
