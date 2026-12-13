class_name PauseMenu
extends CanvasLayer
## Esc / C / I. Pauses the game. Tabs: Party (character sheet + equipment),
## Inventory (inspect + use), System (save/load/quit).
## In combat: equipment is locked, and using an item costs the current unit's action.

const TAB_PARTY := 0
const TAB_INVENTORY := 1
const TAB_SYSTEM := 3
const TAB_JOURNAL := 2

var main
var _tabs: TabContainer
var _sel_unit := 0
var _sel_item := ""

# party tab
var _party_list: VBoxContainer
var _sheet: RichTextLabel
var _hotbar_box: HFlowContainer
var _hotbar_note: Label
var _equip_grid: GridContainer
var _equip_note: Label
var _level_btn: Button
var _level_dialog: Node   # the ruleset's level-up dialog (Ruleset.ui_path)
var _spells_btn: Button
var _spell_dialog: Node   # the ruleset's spellbook dialog, or null
# inventory tab
var _items: ItemList
var _item_info: RichTextLabel
var _use_row: HBoxContainer
var _inv_note: Label
# system tab
var _sys_note: Label
var _slots: SaveLoadDialog
var _slots_mode := "save"
var _settings: SettingsDialog
var _journal: RichTextLabel
var _gold: Label


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_build()
	GameState.inventory_changed.connect(func(): if visible: refresh())


func is_open() -> bool:
	return visible


func open(tab := TAB_PARTY) -> void:
	Audio.sfx("ui_open")
	visible = true
	get_tree().paused = true
	_tabs.current_tab = tab
	refresh()


func close() -> void:
	Audio.sfx("ui_close")
	visible = false
	get_tree().paused = false


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("menu") or event.is_action_pressed("cancel"):
		close()
		get_viewport().set_input_as_handled()
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	match event.keycode:
		KEY_ESCAPE:
			close()
		KEY_C:
			_tabs.current_tab = TAB_PARTY
		KEY_I:
			_tabs.current_tab = TAB_INVENTORY
		KEY_J:
			_tabs.current_tab = TAB_JOURNAL
		_:
			return
	get_viewport().set_input_as_handled()


func refresh() -> void:
	if not visible:
		return
	_refresh_party()
	_refresh_inventory()
	_refresh_journal()
	_sys_note.text = "" if not main.in_combat() else "Saving is disabled during combat."
	_gold.text = "Gold: %d" % GameState.gold


# --- Party tab -----------------------------------------------------------------------

## Pick which 6 abilities go on the wheel. Locked in combat, so it's a choice made before the fight.
func _refresh_hotbar(u: Unit, locked: bool) -> void:
	for c in _hotbar_box.get_children():
		c.queue_free()
	var bar := u.hotbar()
	for ab_id in u.abilities:
		var cb := CheckBox.new()
		cb.text = ItemRules.ability_name(ab_id)
		cb.add_theme_font_size_override("font_size", 11)
		cb.button_pressed = ab_id in bar
		cb.disabled = locked or (ab_id not in bar and bar.size() >= Unit.HOTBAR)
		cb.toggled.connect(func(on):
			var lo: Array = u.hotbar()
			if on and ab_id not in lo:
				lo.append(ab_id)
			elif not on:
				lo.erase(ab_id)
			u.loadout = lo
			refresh())
		_hotbar_box.add_child(cb)
	_hotbar_note.text = "Hotbar %d/%d%s" % [bar.size(), Unit.HOTBAR, " (locked during combat)" if locked else " (keys 1-6, clockwise from the top)"]

func _refresh_party() -> void:
	for c in _party_list.get_children():
		c.queue_free()
	for i in main.party.size():
		var u: Unit = main.party[i]
		var b := Button.new()
		b.text = "%s  %d/%d%s" % [u.display_name, u.hp, u.max_hp, "  ▲" if u.can_level_up() else ""]
		b.toggle_mode = true
		b.button_pressed = i == _sel_unit
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(func(): _sel_unit = i; refresh())
		_party_list.add_child(b)
	var u: Unit = main.party[_sel_unit]
	_sheet.text = ItemRules.describe_unit(u)
	_level_btn.visible = _level_dialog != null and u.can_level_up() and not main.in_combat()
	_spells_btn.visible = _spell_dialog != null and not u.spell_list().is_empty()
	_spells_btn.disabled = main.in_combat()
	_spells_btn.tooltip_text = "Can't change spells in combat." if main.in_combat() else "Choose cantrips and prepared spells."

	for c in _equip_grid.get_children():
		c.queue_free()
	var locked: bool = main.in_combat()
	for slot in Unit.EQUIP_SLOTS:
		var l := Label.new()
		l.text = slot.capitalize()
		_equip_grid.add_child(l)
		var ob := OptionButton.new()
		ob.custom_minimum_size.x = 220
		var current: String = u.equipment.get(slot, "")
		var options: Array = [""]
		if current != "":
			options.append(current)
		for id in GameState.inventory:
			if GameState.item(id).get("slot", "") == slot and id not in options:
				options.append(id)
		for id in options:
			ob.add_item("(none)" if id == "" else str(GameState.item(id).get("name", id)))
			ob.set_item_metadata(ob.item_count - 1, id)
		ob.select(options.find(current))
		ob.disabled = locked
		ob.item_selected.connect(_on_equip_selected.bind(u, slot, ob))
		ob.tooltip_text = ItemRules.describe_item(current).replace("[b]", "").replace("[/b]", "")
		_equip_grid.add_child(ob)
	_equip_note.text = "Equipment is locked during combat." if locked else "Swapping returns the old item to the bag."
	_refresh_hotbar(u, locked)


func _on_equip_selected(index: int, u: Unit, slot: String, ob: OptionButton) -> void:
	var id: String = ob.get_item_metadata(index)
	if id == "":
		u.unequip(slot)
	elif id != u.equipment.get(slot, ""):
		u.equip(id)
	refresh.call_deferred()


# --- Inventory tab -------------------------------------------------------------------

func _refresh_inventory() -> void:
	_items.clear()
	var ids: Array = GameState.inventory.keys()
	ids.sort_custom(func(a, b): return str(GameState.item(a).get("slot", "")) + a < str(GameState.item(b).get("slot", "")) + b)
	for id in ids:
		var it := GameState.item(id)
		_items.add_item("%s x%d  ·  %s" % [it.get("name", id), GameState.count(id), it.get("slot", "")], GameState.item_icon(id))
		_items.set_item_metadata(_items.item_count - 1, id)
		if id == _sel_item:
			_items.select(_items.item_count - 1)
	if _sel_item not in ids:
		_sel_item = ""
	_item_info.text = ItemRules.describe_item(_sel_item) if _sel_item != "" else "Select an item."

	for c in _use_row.get_children():
		c.queue_free()
	_inv_note.text = ""
	if _sel_item == "":
		return
	var it := GameState.item(_sel_item)
	if not main.in_combat():
		var drop := Button.new()
		drop.text = "Drop one"
		drop.pressed.connect(func(): main.drop_item(_sel_item); refresh())
		_use_row.add_child(drop)
	if not it.has("use"):
		match str(it.get("slot", "")):
			"consumable": _inv_note.text = "Use it from the action bar in combat."
			"key": _inv_note.text = "Used automatically on its lock."
			_: _inv_note.text = "Equip from the Party tab."
		return
	var actor: Unit = _combat_actor()
	if main.in_combat() and actor == null:
		_inv_note.text = "Wait for a party member's turn (with an action left) to use items."
		return
	_inv_note.text = "Use on:" if actor == null else "%s uses it on (costs the action):" % actor.display_name
	for u in main.party:
		var b := Button.new()
		b.text = u.display_name
		b.disabled = not u.alive and not it.get("use", {}).has("heal")
		b.pressed.connect(_use_item.bind(_sel_item, u))
		_use_row.add_child(b)


func _combat_actor() -> Unit:
	if not main.in_combat():
		return null
	var u: Unit = main.combat.current
	if u and u.faction == "party" and u.has_action and not main.combat.is_ai_controlled(u):   # items cost the action
		return u
	return null


func _use_item(id: String, target: Unit) -> void:
	var line := ItemRules.use_consumable(id, target)
	if line == "":
		return
	main.hud.post(line)
	var actor := _combat_actor()
	if actor:
		actor.has_action = false
	refresh()


# --- Journal tab ----------------------------------------------------------------------

func _refresh_journal() -> void:
	var active: Array = []
	var done: Array = []
	for qid in GameState.quests_db:
		if qid.begins_with("_"):
			continue
		var q: Dictionary = GameState.quests_db[qid]
		var st := GameState.quest_stage(qid)
		if st == 0:
			continue
		var line := "[b]%s[/b]\n  %s" % [q.get("name", qid), q.get("stages", {}).get(str(st), "")]
		if st == 99 or st == -1:
			done.append(line + ("  [color=#7aff8a](done)[/color]" if st == 99 else "  [color=#ff7a7a](failed)[/color]"))
		else:
			active.append(line)
	var staged := QuestBook.journal(GameState)
	active.append_array(staged[0])
	done.append_array(staged[1])
	var t := NoirStory.journal() if GameState.adventure == "noir_case" else ""
	var watch = GameState.adventures().get(GameState.adventure, {}).get("watch_flags", {})
	if watch is Dictionary:
		for wf in watch:
			t += "[color=#e8d27a]%s[/color]: %d\n  %s\n\n" % [str(watch[wf].get("label", wf)), int(GameState.flags.get(wf, 0)), str(watch[wf].get("note", ""))]
	t += "[color=#e8d27a]Active[/color]\n" + ("\n".join(active) if active else "  none")
	t += "\n\n[color=#e8d27a]Completed[/color]\n" + ("\n".join(done) if done else "  none")
	t += "\n\n[color=#e8d27a]Approval[/color]\n"
	for u in main.party:
		if u.unit_id == "player":
			continue
		var a := int(GameState.flags.get("approval_" + u.unit_id, 0))
		var mood := GameState.approval_mood(u.unit_id)
		t += "  %s: %+d (%s)\n" % [u.display_name, a, mood]
	_journal.text = t


# --- Build UI ------------------------------------------------------------------------

func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 24
	panel.offset_top = 20
	panel.offset_right = -24
	panel.offset_bottom = -20
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#14141c")
	style.border_color = Color("#5a5a72")
	style.set_border_width_all(2)
	style.set_content_margin_all(10)
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)

	var col := VBoxContainer.new()
	panel.add_child(col)
	var title := Label.new()
	title.text = "PAUSED   (Esc to close · C party · I inventory)"
	title.add_theme_color_override("font_color", Color("#e8d27a"))
	var head := HBoxContainer.new()
	col.add_child(head)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_gold = Label.new()
	_gold.add_theme_color_override("font_color", Color("#ffd23f"))
	head.add_child(_gold)

	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(_tabs)

	# Party
	var party := HBoxContainer.new()
	party.name = "Party"
	party.add_theme_constant_override("separation", 10)
	_tabs.add_child(party)
	_party_list = VBoxContainer.new()
	_party_list.custom_minimum_size.x = 150
	party.add_child(_party_list)
	var rscroll := ScrollContainer.new()   # sheet + hotbar + equipment is taller than the screen: scroll it
	rscroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	party.add_child(rscroll)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rscroll.add_child(right)
	_sheet = _rich(right, 150)
	_level_btn = Button.new()
	_level_btn.text = "Level up!"
	_level_btn.add_theme_color_override("font_color", Color("#ffd23f"))
	_level_btn.pressed.connect(func(): _level_dialog.open(main.party[_sel_unit]))
	right.add_child(_level_btn)
	_spells_btn = Button.new()
	_spells_btn.text = "Spells..."
	_spells_btn.pressed.connect(func(): _spell_dialog.open(main.party[_sel_unit]))
	right.add_child(_spells_btn)
	_spell_dialog = _ruleset_dialog("spellbook")
	_level_dialog = _ruleset_dialog("level_up")
	_hotbar_note = Label.new()
	_hotbar_note.add_theme_color_override("font_color", Color("#e8d27a"))
	right.add_child(_hotbar_note)
	_hotbar_box = HFlowContainer.new()
	right.add_child(_hotbar_box)
	var eq_title := Label.new()
	eq_title.text = "Equipment"
	eq_title.add_theme_color_override("font_color", Color("#e8d27a"))
	right.add_child(eq_title)
	_equip_grid = GridContainer.new()
	_equip_grid.columns = 2
	right.add_child(_equip_grid)
	_equip_note = _note(right)

	# Inventory
	var inv := HBoxContainer.new()
	inv.name = "Inventory"
	inv.add_theme_constant_override("separation", 10)
	_tabs.add_child(inv)
	_items = ItemList.new()
	_items.custom_minimum_size.x = 270
	_items.add_theme_font_size_override("font_size", 12)
	_items.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_items.item_selected.connect(func(i): _sel_item = _items.get_item_metadata(i); _refresh_inventory())
	inv.add_child(_items)
	var inv_right := VBoxContainer.new()
	inv_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inv.add_child(inv_right)
	_item_info = _rich(inv_right, 160)
	_inv_note = _note(inv_right)
	_use_row = HBoxContainer.new()
	inv_right.add_child(_use_row)

	# Journal (quests + approval)
	var jr := VBoxContainer.new()
	jr.name = "Journal"
	_tabs.add_child(jr)
	_journal = _rich(jr, 300)

	# System
	var sys := VBoxContainer.new()
	sys.name = "System"
	_tabs.add_child(sys)
	for pair in [["Resume", close], ["Make camp (long rest)", _camp], ["Save...", _save], ["Load...", _load], ["Settings", func(): _settings.open()],
			["Quit to title", func(): get_tree().paused = false; get_tree().change_scene_to_file("res://scenes/title.tscn")], ["Quit to desktop", func(): get_tree().quit()]]:
		var b := Button.new()
		b.text = pair[0]
		b.custom_minimum_size = Vector2(200, 0)
		b.pressed.connect(pair[1])
		sys.add_child(b)
	_sys_note = _note(sys)
	_tabs.tab_changed.connect(func(_t): refresh())   # connect last: adding tabs fires it
	_slots = SaveLoadDialog.new()
	_slots.picked.connect(_on_slot)
	add_child(_slots)
	_settings = SettingsDialog.new()
	add_child(_settings)


func _camp() -> void:
	close()
	main.start_camp()


func _save() -> void:
	if main.in_combat():
		_sys_note.text = "Can't save during combat."
		return
	_slots_mode = "save"
	_slots.open("save")


func _load() -> void:
	if not GameState.has_save():
		_sys_note.text = "No save found."
		return
	_slots_mode = "load"
	_slots.open("load")


func _on_slot(slot: String) -> void:
	if _slots_mode == "save":
		GameState.save_game(main.party, slot)
		_sys_note.text = "Saved to %s." % slot
	else:
		close()
		main.load_saved_game(slot)


func _rich(parent: Control, min_h: float) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = false
	r.custom_minimum_size.y = min_h
	r.size_flags_vertical = Control.SIZE_EXPAND_FILL
	r.add_theme_font_size_override("normal_font_size", 12)
	r.add_theme_font_size_override("bold_font_size", 13)
	parent.add_child(r)
	return r


func _note(parent: Control) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", 11)
	l.modulate = Color(1, 1, 1, 0.7)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	return l


## Level-up and spellbook dialogs belong to the ruleset (5e: LevelUpDialog, SpellbookDialog).
func _ruleset_dialog(kind: String) -> Node:
	var path := Rules.ruleset.ui_path(kind)
	if path == "":
		return null
	var d: Node = load(path).new()
	d.done.connect(refresh)
	add_child(d)
	return d
