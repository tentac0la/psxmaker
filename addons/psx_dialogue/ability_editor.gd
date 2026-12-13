@tool
extends StoryBase
## Story > Abilities: browse the abilities of 5e (data/abilities.json) and of each data system
## (data/systems/<id>/abilities.json) and edit their name, description, range, damage and presentation:
## icon, use / hit sound (▶ preview), projectile, animation and command-menu group (scripts/ability_fx.gd).
## Saves back to the file the ability came from; other fields are kept as they are.

const CORE := "res://data/abilities.json"
const ANIMS := ["slash", "thrust", "shoot", "spellcast"]

var source := ""        # "" = 5e, else a system id
var sel := ""
var data: Dictionary = {}
var _src: OptionButton
var _filter: LineEdit
var _list: ItemList
var _form: VBoxContainer
var _new_name: LineEdit
var _file_dlg: EditorFileDialog
var _file_cb: Callable
var _player: AudioStreamPlayer


func _ready() -> void:
	split_offset = 240
	_make_saver(save)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 230
	add_child(left)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_form = VBoxContainer.new()
	_form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_form)
	_heading(left, "Abilities")
	_src = OptionButton.new()
	_src.item_selected.connect(func(i): open_source(str(_src.get_item_metadata(i))))
	left.add_child(_src)
	_filter = LineEdit.new()
	_filter.placeholder_text = "filter"
	_filter.text_changed.connect(func(_t): _relist())
	left.add_child(_filter)
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(func(i): sel = str(_list.get_item_metadata(i)); _show())
	left.add_child(_list)
	var nr := HBoxContainer.new()
	left.add_child(nr)
	_new_name = LineEdit.new()
	_new_name.placeholder_text = "new_ability"
	_new_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nr.add_child(_new_name)
	_btn(nr, "New", func(): new_ability(_new_name.text, false))
	_btn(nr, "Copy", func(): new_ability(_new_name.text, true)).tooltip_text = "New ability copied from the selected one"
	_hint(left, "5e abilities live in data/abilities.json; a data system's in data/systems/<id>/abilities.json. A system's type, check and status are here too; other fields (save, effects...) stay as they are (JSON, or Story > Systems).")
	_status = _hint(left, "")
	_file_dlg = EditorFileDialog.new()
	_file_dlg.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
	_file_dlg.access = EditorFileDialog.ACCESS_RESOURCES
	_file_dlg.add_filter("*.png", "PNG image")
	_file_dlg.file_selected.connect(func(p): if _file_cb.is_valid(): _file_cb.call(p))
	add_child(_file_dlg)
	refresh_files()


static func path_for(src: String) -> String:
	return CORE if src == "" else "res://data/systems/%s/abilities.json" % src


## "" (5e) plus every system folder that has an abilities.json.
static func sources() -> Array:
	var out: Array = [""]
	for id in RulesetCustom.system_ids():
		if FileAccess.file_exists(path_for(str(id))):
			out.append(str(id))
	return out


func refresh_files() -> void:
	if _src == null:
		return
	_src.clear()
	for s in sources():
		_src.add_item("5e (data/abilities.json)" if s == "" else str(s))
		_src.set_item_metadata(_src.item_count - 1, s)
		if s == source:
			_src.select(_src.item_count - 1)
	open_source(source if sources().has(source) else "", sel)


func open_source(src: String, keep := "") -> void:
	if _save_timer and not _save_timer.is_stopped():
		save()
	source = src
	data = read_json(path_for(src))
	sel = keep if data.has(keep) else ""
	for i in _src.item_count:
		if str(_src.get_item_metadata(i)) == src:
			_src.select(i)
	_relist()
	_show()


## New (or copied) ability in the open source; a system's ids get its "<system>_" prefix.
func new_ability(name: String, copy: bool) -> String:
	var id := AssetImporter.slug(name if name.strip_edges() != "" else "new_ability")
	if source != "" and not id.begins_with(source + "_"):
		id = source + "_" + id
	while data.has(id):
		id += "_2"
	var ab: Dictionary = data[sel].duplicate(true) if copy and data.has(sel) else \
		{"type": "attack", "anim": "slash", "range": 1.6, "weapon": true}
	ab["name"] = str(ab.get("name", "")) + " (copy)" if copy else id.trim_prefix(source + "_").replace("_", " ").capitalize()
	data[id] = ab
	sel = id
	if _new_name:
		_new_name.text = ""
	save()
	_relist()
	_show()
	return id


## Open an ability from elsewhere (the Systems form's link).
func open_ability(src: String, id: String) -> void:
	open_source(src, id)


func _relist() -> void:
	_list.clear()
	var f := _filter.text.strip_edges().to_lower()
	var ids: Array = data.keys().filter(func(k): return not str(k).begins_with("_") and data[k] is Dictionary)
	ids.sort()
	for id in ids:
		var nm := str(data[id].get("name", id))
		if f != "" and not (f in str(id).to_lower() or f in nm.to_lower()):
			continue
		var i := _list.add_item("%s  (%s)" % [nm, id])
		_list.set_item_metadata(i, id)
		var ic := AbilityFx.icon(data[id])
		if ic:
			_list.set_item_icon(i, ic)
		if id == sel:
			_list.select(i)


func save() -> void:
	_save_timer.stop()
	if data.is_empty():
		return
	write_json(path_for(source), data)
	_status.text = "Saved %s." % path_for(source)
	if plugin and plugin.get("systems") and source != "" and sel != "" and data.has(sel):
		plugin.systems.ability_saved_outside(source, sel, data[sel])


## Set a field (blank / null removes it) and save soon.
func _put(ab: Dictionary, key: String, value) -> void:
	if value == null or (value is String and value == "") or (value is Dictionary and value.is_empty()):
		ab.erase(key)
	else:
		ab[key] = value
	_changed_soon()
	if key in ["name", "icon"]:
		_relist()


func _show() -> void:
	for c in _form.get_children():
		c.queue_free()
	if sel == "" or not data.has(sel):
		_hint(_form, "Pick an ability on the left.")
		return
	var ab: Dictionary = data[sel]
	_heading(_form, "%s  ·  %s" % [sel, path_for(source)])
	var r := _row("Name")
	var nm := LineEdit.new()
	nm.text = str(ab.get("name", ""))
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nm.text_changed.connect(func(t): _put(ab, "name", t))
	r.add_child(nm)
	_label(_form, "Description")
	var de := TextEdit.new()
	de.text = str(ab.get("desc", ""))
	de.custom_minimum_size.y = 70
	de.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	de.text_changed.connect(func(): _put(ab, "desc", de.text))
	_form.add_child(de)
	if source != "":   # a system's rules fields (also in Story › Systems › Abilities)
		var rs := RulesetCustom.new()
		rs.use_system(source)
		r = _row("Type")
		_option(r, ["attack", "heal", "buff", "self"], str(ab.get("type", "attack")), func(v): _put(ab, "type", str(v)))
		_label(r, "Check")
		var checks: Array = [""] + Array(rs.check_ids())
		_option(r, checks, str(ab.get("skill", "")), func(v): _put(ab, "skill", str(v)), ["(none)"] + checks.slice(1))
		var wc := CheckBox.new()
		wc.text = "Uses the weapon's damage"
		wc.button_pressed = bool(ab.get("weapon", false))
		wc.toggled.connect(func(on): _put(ab, "weapon", on))
		r.add_child(wc)
		r = _row("Applies status")
		var sts: Array = [""] + read_json("res://data/systems/%s/statuses.json" % source).keys().filter(func(k): return not str(k).begins_with("_"))
		_option(r, sts, str(ab.get("apply_status", "")), func(v): _put(ab, "apply_status", str(v)), ["(none)"] + sts.slice(1))
		_label(r, "rounds")
		_spin(r, int(ab.get("status_rounds", 0)), 0, 99, 1, func(v): _put(ab, "status_rounds", int(v) if v > 0 else null))
	r = _row("Range (m, 0 = self)")
	_spin(r, float(ab.get("range", 1.5)), 0.0, 100.0, 0.1, func(v): _put(ab, "range", v))
	r = _row("Damage / heal dice")
	var key := "amount" if str(ab.get("type", "")) == "heal" and ab.has("amount") else "damage"
	var dm := LineEdit.new()
	dm.text = str(ab.get(key, ""))
	dm.placeholder_text = "1d8"
	dm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dm.text_changed.connect(func(t): _put(ab, key, t))
	r.add_child(dm)
	r = _row("Animation")
	var anims: Array = ANIMS.duplicate()
	if ab.has("anim") and not anims.has(str(ab["anim"])):
		anims.append(str(ab["anim"]))
	_option(r, anims, str(ab.get("anim", "slash")), func(v): _put(ab, "anim", str(v)))
	r = _row("Hit animation")
	var fx: Array = GameData.table("animations").keys().filter(func(k): return not str(k).begins_with("_"))
	fx.sort()
	_option(r, [""] + fx, str(ab.get("animation", "")), func(v): _put(ab, "animation", str(v)), ["(none)"] + fx)
	_hint(r, "data/animations.json, played on the target when it hits (Story › Animations)")

	r = _row("Menu group")
	_suggest_field(r, str(ab.get("group", "")), _groups(), "blank = Attack / Magic / Abilities by kind", func(t): _put(ab, "group", t.strip_edges()))
	_hint(_form, "The command menu lists abilities under their group. Blank: weapon attacks under Attack, spells under Magic, the rest under Abilities.")

	_heading(_form, "Icon")
	_hint(_form, "A PNG in the project. The ability menus show it; without one they draw a disc with the initials.")
	_picture_field(ab, "icon", ab.get("icon", ""), func(p): _put(ab, "icon", p))

	_heading(_form, "Sounds")
	_hint(_form, "Ids from data/audio.json \"sfx\". On use replaces the animation's swing / cast / shoot sound; on hit replaces \"hit\" (a critical still plays \"crit\").")
	_sfx_row(ab, "On use", "sfx")
	_sfx_row(ab, "On hit", "hit_sfx")

	_heading(_form, "Projectile")
	_hint(_form, "Flies from the user to the target before the hit is rolled. Sprite: a PNG or a data/sprites.json id (its first frame).")
	var pj: Dictionary = (ab.get("projectile", {}) as Dictionary).duplicate() if ab.get("projectile", {}) is Dictionary else {}
	var set_pj := func(k: String, v):
		var cur: Dictionary = (ab.get("projectile", {}) as Dictionary).duplicate() if ab.get("projectile", {}) is Dictionary else {}
		if v == null or (v is String and v == ""):
			cur.erase(k)
		else:
			cur[k] = v
		_put(ab, "projectile", cur if cur.has("sprite") else {})
	var sprite_ids: Array = GameData.keys("sprites")
	_picture_field(ab, "projectile sprite", pj.get("sprite", ""), func(p): set_pj.call("sprite", p), sprite_ids)
	r = _row("Speed m/s")
	_spin(r, float(pj.get("speed", AbilityFx.PROJ_SPEED)), 0.5, 100.0, 0.5, func(v): set_pj.call("speed", v))
	_label(r, "Arc m")
	_spin(r, float(pj.get("arc", 0.0)), 0.0, 20.0, 0.1, func(v): set_pj.call("arc", v))
	_label(r, "Scale")
	_spin(r, float(pj.get("scale", 1.0)), 0.1, 10.0, 0.1, func(v): set_pj.call("scale", v))
	_btn(_form, "Remove projectile", func(): _put(ab, "projectile", {}); _show())


## Groups already used in this file, for the ▾ menu.
func _groups() -> Array:
	var seen := {}
	for k in data:
		if data[k] is Dictionary and str(data[k].get("group", "")) != "":
			seen[str(data[k]["group"])] = true
	var out := seen.keys()
	out.sort()
	return out


func _row(text: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	_form.add_child(h)
	var l := _label(h, text)
	l.custom_minimum_size.x = 150
	return h


## A path field with a thumbnail, a file picker and (for sprites) a ▾ of data/sprites.json ids.
func _picture_field(_ab: Dictionary, what: String, current, on_pick: Callable, ids: Array = []) -> void:
	var h := _row(what.capitalize())
	var thumb := TextureRect.new()
	thumb.custom_minimum_size = Vector2(40, 40)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	thumb.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var show_thumb := func(p: String):
		thumb.texture = AbilityFx.projectile_texture(p, GameData.table("sprites")) if what != "icon" else AbilityFx.icon({"icon": p})
	show_thumb.call(str(current))
	var e := _suggest_field(h, str(current), ids, "res://...png" + (" or a sprite id" if not ids.is_empty() else ""), func(t):
		show_thumb.call(t)
		on_pick.call(t))
	_btn(h, "…", func():
		_file_cb = func(p): e.text = p; show_thumb.call(p); on_pick.call(p)
		_file_dlg.popup_file_dialog()).tooltip_text = "Pick a PNG"
	if what == "icon":
		_btn(h, "Library", func():
			var dlg := IconPicker.new()
			add_child(dlg)
			dlg.picked.connect(func(ref): e.text = ref; show_thumb.call(ref); on_pick.call(ref))
			dlg.close_requested.connect(dlg.queue_free)
			dlg.open()).tooltip_text = "Pick a symbol from the bundled icon library (game-icons.net)"
	h.add_child(thumb)


func _sfx_row(ab: Dictionary, label: String, key: String) -> void:
	var h := _row(label)
	var sfx: Dictionary = GameData.table("audio").get("sfx", {})
	var ids: Array = sfx.keys().filter(func(k): return not str(k).begins_with("_"))
	ids.sort()
	var ob := _option(h, [""] + ids, str(ab.get(key, "")), func(v): _put(ab, key, str(v)), ["(default)"] + ids)
	_btn(h, "▶", func(): preview_sfx(str(ob.get_item_metadata(ob.selected)))).tooltip_text = "Play it (sounds made by data/audio.json \"synth\" play in game only)"


func preview_sfx(id: String) -> void:
	if _player == null:
		_player = AudioStreamPlayer.new()
		add_child(_player)
	_player.stop()
	var path := str(GameData.table("audio").get("sfx", {}).get(id, {}).get("file", ""))
	if path != "" and ResourceLoader.exists(path):
		_player.stream = load(path)
		_player.play()


## --psx-system-selftest: edit a 5e ability's sound and projectile, save, read back, restore the file.
func selftest() -> Array:
	var fails: Array = []
	var before := FileAccess.get_file_as_string(CORE)
	open_source("", "fire_bolt")
	if sel != "fire_bolt":
		return ["abilities: fire_bolt not found in 5e"]
	var ab: Dictionary = data["fire_bolt"]
	_put(ab, "sfx", "cast")
	_put(ab, "projectile", {"sprite": "wizard", "speed": 10.0})
	save()
	var back := read_json(CORE)
	if str(back.get("fire_bolt", {}).get("sfx", "")) != "cast" or not back.get("fire_bolt", {}).get("projectile", {}) is Dictionary:
		fails.append("abilities: fields not saved: %s" % str(back.get("fire_bolt", {})))
	var old: Dictionary = JSON.parse_string(before)
	back["fire_bolt"].erase("sfx")
	back["fire_bolt"].erase("projectile")
	if JSON.stringify(back, "", true) != JSON.stringify(old, "", true):
		fails.append("abilities: saving changed other abilities")
	if not sources().size() > 1:
		fails.append("abilities: no data systems listed")
	var f := FileAccess.open(CORE, FileAccess.WRITE)
	f.store_string(before)
	f.close()
	# a data system's ability: saved to its own file, and an open Systems form picks it up without going dirty
	var sys_id := str(sources()[1]) if sources().size() > 1 else ""
	if sys_id != "":
		var spath := path_for(sys_id)
		var sbefore := FileAccess.get_file_as_string(spath)
		var ed = plugin.systems if plugin else null
		if ed:
			ed.open_system(sys_id)
		open_source(sys_id)
		var aid := ""
		for k in data:
			if data[k] is Dictionary:
				aid = str(k)
				break
		open_source(sys_id, aid)
		_put(data[aid], "hit_sfx", "coin")
		save()
		if str(read_json(spath).get(aid, {}).get("hit_sfx", "")) != "coin":
			fails.append("abilities: %s not saved to %s" % [aid, spath])
		if ed:
			var rec: Array = ed.pack_content.get("abilities", []).filter(func(r): return str(r.get("id", "")) == aid)
			if rec.is_empty() or str(rec[0].get("hit_sfx", "")) != "coin":
				fails.append("abilities: Systems form didn't take the saved field")
			if JSON.stringify(ed.pack_content["abilities"]) != str(ed._content_snap.get("abilities", "")):
				fails.append("abilities: Systems form went dirty")
			ed.open_system("")
		var sf := FileAccess.open(spath, FileAccess.WRITE)
		sf.store_string(sbefore)
		sf.close()
	return fails
