@tool
extends RefCounted
## Builds the Story database tabs (db_editor.gd): Units, Items, Statuses, Shops, Classes (5e), Animations.
## Field lists only: the editor itself is generic.

const Db := preload("res://addons/psx_dialogue/db_editor.gd")
const ROLES := "enum:aggressive|ranged|trickster|cautious|hold"
const STATS := "enum:str|dex|con|int|wis|cha"


static func make_all(plugin) -> Array:
	var out: Array = []
	var units := Db.new()
	units.name = "Units"
	units.setup("units", "Units / Enemies", [
		["name", "text"], ["hp", "int", "hit points"], ["ac", "int", "armour class / defence"], ["speed", "float", "metres per turn"],
		["level", "int"], ["xp", "int", "XP for beating it"], ["sight", "float", "how far it spots you (m)"],
		["role", ROLES, "default AI role (a room's Unit marker can override)"], ["stats", "json", "{\"str\": 10, ...}"],
		["abilities", "refs:abilities", "ability ids"], ["passives", "refs:statuses", "always-on statuses"],
		["resists", "json", "[\"fire\"]"], ["immune", "json"], ["vulnerable", "json"],
		["loot", "map:items", "dropped when beaten"], ["sprite", "ref:sprites", "data/sprites.json sheet (or use appearance)"],
		["appearance", "json", "LPC layers and colours"], ["color", "color", "placeholder colour"], ["scale", "float"],
		["allegiance", "ref:factions", "story faction (Story › Factions); a placed unit's Allegiance overrides it"],
	], "5e: data/units.json; a system's in data/systems/<id>/units.json. Side (enemy/neutral), group, AI role override and dialogue are set where a unit is placed (PSX Room › Unit, Inspector).")
	units.make_extra = func(form: VBoxContainer, e: Dictionary): _unit_extra(units, plugin, form, e)
	out.append(units)

	var items := Db.new()
	items.name = "Items"
	items.setup("items", "Items / Weapons / Armour", [
		["name", "text"], ["desc", "long"], ["slot", "enum:weapon|ranged|armor|shield|accessory|consumable|key"],
		["price", "int", "gold"], ["rarity", "enum:uncommon|rare|very_rare|legendary"], ["weapon", "json", "weapon stats"],
		["armor", "json", "armour stats"], ["mods", "json", "stat changes while equipped"], ["use", "json", "what using it does"],
		["ability", "ref:abilities", "ability it grants"], ["passives", "refs:statuses"], ["icon", "text", "res://...png or sheet:name"],
	], "5e: data/items.json; a system's in data/systems/<id>/items.json.")
	items.make_extra = func(form: VBoxContainer, e: Dictionary): _item_extra(items, form, e)
	out.append(items)

	var statuses := Db.new()
	statuses.name = "Statuses"
	statuses.setup("statuses", "Statuses", [["name", "text"], ["desc", "long"], ["mods", "json", "stat changes while it lasts"],
		["skip_turn", "bool", "the unit loses its turns"], ["attack_disadvantage", "bool", "its attacks roll with disadvantage"],
		["attackers_advantage", "enum:all|melee", "attacks against it roll with advantage"],
		["ranged_attackers_disadvantage", "bool", "ranged attacks against it roll with disadvantage"],
		["break_on_damage", "bool", "ends when the unit takes damage"], ["resist", "json", "damage types it resists, e.g. [\"fire\"]"]],
		"5e: data/statuses.json; a system's in data/systems/<id>/statuses.json. Rarer rule flags are under Other fields.")
	out.append(statuses)

	var shops := Db.new()
	shops.name = "Shops"
	shops.setup("shops", "Shops", [["name", "text"], ["sell_ratio", "float", "what the shop pays, as a fraction of price"],
		["stock", "map:items", "quantity, -1 = unlimited (prices come from the item)"],
		["prices", "map:items", "optional base price per item (else the item's price)"],
		["faction", "ref:factions", "shopkeeper's faction: its standing changes prices (rules.json prices)"]],
		"data/shops.json. Open a shop from dialogue: event open_shop. Final price = base × (buyer's bargaining stat + faction standing), capped; hover an item in the shop for the breakdown.")
	out.append(shops)

	var factions := Db.new()
	factions.name = "Factions"
	factions.setup("factions", "Factions", [["name", "text"], ["default_affinity", "int", "affinity before anything changes it"],
		["hostile_below", "int", "members turn hostile below this"], ["friendly_above", "int", "friendly above this"],
		["price_mod", "json", "{\"hostile\": 0.25, \"neutral\": 0, \"friendly\": -0.1} shop price change by standing"]],
		"data/factions.json. Affinity is the flag faction_<id>: test it in conditions (faction_<id> >= 10), change it with dialogue \"add\" or the event command Add to flag. Members: a unit's Allegiance (Units tab or a placed unit's Inspector). Attacking a member costs rules.json factions.attack_penalty.", true)
	out.append(factions)

	var classes := Db.new()
	classes.name = "Classes"
	classes.setup("classes", "5e Classes", [["name", "text"], ["hit_die", "int"], ["saves", "json"], ["skills", "json"],
		["spell_stat", STATS], ["subclass", "json"], ["levels", "json", "per-level features"], ["equipment", "json"],
		["preset", "json"], ["slots", "json"], ["spellcasting", "json"], ["pools", "json"], ["weapon_mastery", "json"]],
		"data/classes.json (5e). A data system's classes are in Story › Systems.", true)
	out.append(classes)

	var anims := Db.new()
	anims.name = "Animations"
	anims.setup("animations", "Battle animations", [
		["sheet", "text", "res://...png flipbook (frames left to right)"], ["frames", "int", "frames in the sheet"],
		["frame", "json", "[w, h] for a grid sheet (optional)"], ["sprite", "ref:sprites", "or a data/sprites.json id (its first row)"],
		["fps", "float"], ["scale", "float", "1 = 0.02 m per pixel"], ["flash", "color", "screen flash colour"],
		["shake", "float", "camera shake strength (m)"], ["sfx", "ref:sfx"], ["sfx_frame", "int", "frame the sound plays on"],
	], "data/animations.json. An ability's \"animation\" plays it on the target when it hits (Story › Abilities › Animation).", true)
	anims.make_extra = func(form: VBoxContainer, e: Dictionary): _anim_preview(anims, form, e)
	out.append(anims)
	return out


## Items: an icon preview and the bundled icon Library (G7; the Abilities tab already had one).
static func _item_extra(ed, form: VBoxContainer, e: Dictionary) -> void:
	var r := HBoxContainer.new()
	form.add_child(r)
	var l := Label.new()
	l.text = "Icon library"
	l.custom_minimum_size.x = 130
	r.add_child(l)
	var thumb := TextureRect.new()
	thumb.custom_minimum_size = Vector2(40, 40)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	thumb.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	thumb.texture = AbilityFx.icon({"icon": str(e.get("icon", ""))})
	r.add_child(thumb)
	var b := Button.new()
	b.text = "Library"
	b.tooltip_text = "Pick a symbol from the bundled icon library (game-icons.net); fills Icon"
	b.pressed.connect(func():
		var dlg := IconPicker.new()
		ed.add_child(dlg)
		dlg.picked.connect(func(ref):
			e["icon"] = str(ref)
			ed._changed()
			ed._show())
		dlg.close_requested.connect(dlg.queue_free)
		dlg.open())
	r.add_child(b)


static func _unit_extra(ed, plugin, form: VBoxContainer, e: Dictionary) -> void:
	var r := HBoxContainer.new()
	form.add_child(r)
	var sp := str(e.get("sprite", ""))
	var tex := sprite_frame(sp)
	if tex:
		var tr := TextureRect.new()
		tr.texture = tex
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.custom_minimum_size = Vector2(64, 64)
		r.add_child(tr)
	var abil: Array = e.get("abilities", []) if e.get("abilities") is Array else []
	if not abil.is_empty() and plugin.has_method("show_ability"):
		var m := MenuButton.new()
		m.text = "Edit ability in Story › Abilities ▾"
		m.flat = false
		for a in abil:
			m.get_popup().add_item(str(a))
		m.get_popup().index_pressed.connect(func(i): plugin.show_ability(ed.source, m.get_popup().get_item_text(i)))
		r.add_child(m)
	if ed.source != "" and plugin.has_method("show_system"):
		var b := Button.new()
		b.text = "Open %s in Story › Systems" % ed.source
		b.pressed.connect(func(): plugin.show_system(ed.source))
		r.add_child(b)


## First frame of a data/sprites.json sheet.
static func sprite_frame(id: String) -> Texture2D:
	var s: Dictionary = GameData.table("sprites").get(id, {})
	var path := str(s.get("texture", ""))
	if path == "" or not ResourceLoader.exists(path):
		return null
	var t: Texture2D = load(path)
	var fr: Array = s.get("frame", [t.get_width(), t.get_height()])
	var at := AtlasTexture.new()
	at.atlas = t
	at.region = Rect2(0, 0, float(fr[0]), float(fr[1]))
	return at


## The frames an animation entry plays, in order (scripts/battle_anim.gd reads them the same way).
static func anim_frames(e: Dictionary) -> Array:
	return BattleAnim.frames(e, GameData.table("sprites"))


static func _anim_preview(ed, form: VBoxContainer, e: Dictionary) -> void:
	var r := HBoxContainer.new()
	form.add_child(r)
	var box := ColorRect.new()
	box.color = Color(str(e.get("flash", "#202028"))).darkened(0.6)
	box.custom_minimum_size = Vector2(128, 128)
	r.add_child(box)
	var tr := TextureRect.new()
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.add_child(tr)
	var frames := anim_frames(e)
	var info := Label.new()
	info.text = "%d frame(s) at %s fps" % [frames.size(), str(e.get("fps", 12))]
	r.add_child(info)
	var play := Button.new()
	play.text = "▶ Preview"
	r.add_child(play)
	if frames.is_empty():
		return
	tr.texture = frames[0]
	play.pressed.connect(func():
		var fps := maxf(1.0, float(e.get("fps", 12)))
		for i in frames.size():
			if not is_instance_valid(tr):
				return
			tr.texture = frames[i]
			if i == int(e.get("sfx_frame", 0)) and str(e.get("sfx", "")) != "":
				ed.preview_audio("sfx", str(e["sfx"]))
			await ed.get_tree().create_timer(1.0 / fps).timeout)
