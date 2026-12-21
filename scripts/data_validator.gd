class_name DataValidator
## Cross-checks every data file. Returns a list of human-readable problems ([] = all good).
## Runs at startup in debug builds (printed to Output), from F1 -> Validate data,
## and in the smoke test. Add a check here whenever you add a new kind of reference.

const DIALOGUE_EVENTS := ["start_combat", "open_shop", "camp", "clash", "open_door", "disarm_trap", "spring_trap", "cutscene", "recruit", "party_select", "allies", "dismiss_allies", "heal_party", "chapter", "travel", "end_adventure", "ruleset", "leave", "noir", "cellar", "city_surrender", "city_resist", "city_escape", "city_recover"]
const SLOTS := ["weapon", "ranged", "shield", "armor", "accessory", "consumable", "key"]
## Condition names the game provides itself (autoload/rules.gd _value) and prefixes it resolves.
const BUILTIN_NAMES := ["gold", "party_xp", "party_level", "party_passive_perception"]
const BUILTIN_PREFIXES := ["party_class_", "has_", "with_", "quest_", "faction_"]
const NON_TRACKS := ["dungeon"]   # room music values that mean "use the adventure's track"

## Soft findings from the last validate(): printed, but not counted as problems.
static var warnings: Array = []


static func validate() -> Array:
	var p: Array = []
	var ab: Dictionary = GameState.abilities_db
	var st: Dictionary = GameState.statuses_db
	var it: Dictionary = GameState.items_db
	var un: Dictionary = GameState.units_db
	var sp: Dictionary = GameState.sprites_db
	var surf: Dictionary = GameState.surfaces_db.get("types", {})
	var inter: Dictionary = GameState.interactables_db

	var all_classes := {}
	for rid in Ruleset.ids():
		all_classes.merge(Ruleset.create(Rules.data, rid).class_table())
	var need_ability := func(id, where):
		if not ab.has(str(id)):
			p.append("%s: unknown ability '%s'" % [where, id])
	var need_status := func(id, where):
		if not st.has(str(id)):
			p.append("%s: unknown status '%s'" % [where, id])
	var need_item := func(id, where):
		if str(id) != "gold" and not it.has(str(id)):
			p.append("%s: unknown item '%s'" % [where, id])

	# abilities
	for a in ab:
		if a.begins_with("_"):
			continue
		var d: Dictionary = ab[a]
		if d.has("apply_status"):
			need_status.call(d["apply_status"], "ability " + a)
		if d.get("effects", {}).has("status"):
			need_status.call(d["effects"]["status"], "ability " + a)
		if d.has("surface") and not surf.has(str(d["surface"])):
			p.append("ability %s: unknown surface '%s'" % [a, d["surface"]])
		if d.has("consumes"):
			need_item.call(d["consumes"], "ability " + a)
		_check_ability_presentation(a, d, sp, p)
	if str(Rules.data.get("ability_menu", "")) not in Ruleset.ABILITY_MENUS:
		p.append("rules.json: ability_menu '%s' is not one of radial, command" % Rules.data["ability_menu"])
	for sys_id in RulesetCustom.system_ids():
		var ui = GameState.load_json("res://data/systems/%s/system.json" % sys_id).get("ui", {})
		if ui is Dictionary and str(ui.get("ability_menu", "")) not in Ruleset.ABILITY_MENUS:
			p.append("data/systems/%s/system.json: ui.ability_menu '%s' is not one of radial, command" % [sys_id, ui["ability_menu"]])
	if not ResourceLoader.exists(Ruleset.path_for(str(Rules.data.get("ruleset", "dnd5e")))):
		p.append("rules.json: ruleset '%s' has no %s" % [Rules.data.get("ruleset", ""), Ruleset.path_for(str(Rules.data.get("ruleset", "")))])
	for reg_id in Ruleset.ids():   # registry: data/rulesets/<id>/ruleset.json -> script
		if not ResourceLoader.exists(Ruleset.path_for(reg_id)):
			p.append("data/rulesets/%s/ruleset.json: script '%s' doesn't exist" % [reg_id, Ruleset.path_for(reg_id)])
	# the ruleset's own tables (classes, feats, backgrounds... for 5e)
	Rules.ruleset.validate(p)
	for other_id in Ruleset.ids():   # other rulesets' own tables
		if other_id != Rules.ruleset.id and Ruleset.exists(other_id):
			Ruleset.create(Rules.data, other_id).validate(p)
	for aid in GameState.abilities_db:
		var abd = GameState.abilities_db[aid]
		if abd is Dictionary:
			if abd.has("requires_status"):
				need_status.call(str(abd["requires_status"]), "ability %s requires_status" % aid)
	for sid in GameState.statuses_db:
		var sd = GameState.statuses_db[sid]
		if sd is Dictionary:
			for g in sd.get("grants", []):
				need_ability.call(g, "status %s grants" % sid)
	for uid in GameState.units_db:
		var ud = GameState.units_db[uid]
		if ud is Dictionary:
			for ps in ud.get("passives", []):
				if not GameState.statuses_db.has(str(ps)):
					p.append("unit %s: passive '%s' not in statuses.json" % [uid, ps])
			for spu in ud.get("spell_uses", {}):
				need_ability.call(spu, "unit %s spell_uses" % uid)
	# items
	for i in it:
		if i.begins_with("_"):
			continue
		var d: Dictionary = it[i]
		if str(d.get("slot", "")) not in SLOTS:
			p.append("item %s: bad slot '%s'" % [i, d.get("slot", "")])
		for a in d.get("grants", []):
			need_ability.call(a, "item " + i)
		if d.has("ability"):
			need_ability.call(d["ability"], "item " + i)
		for s in d.get("passives", []):
			need_status.call(s, "item " + i)
		if d.get("use", {}).has("status"):
			need_status.call(d["use"]["status"], "item " + i)
	# units
	for u in un:
		if u.begins_with("_"):
			continue
		var d: Dictionary = un[u]
		for a in d.get("abilities", []):
			need_ability.call(a, "unit " + u)
		for k in d.get("loot", {}):
			need_item.call(k, "unit %s loot" % u)
		for k in d.get("items", {}):
			need_item.call(k, "unit %s items" % u)
		for slot in d.get("equipment", {}):
			need_item.call(d["equipment"][slot], "unit %s equipment" % u)
			if GameState.items_db.has(str(d["equipment"][slot])) and str(GameState.items_db[str(d["equipment"][slot])].get("slot", "")) != str(slot):
				p.append("unit %s: '%s' isn't a %s item" % [u, d["equipment"][slot], slot])
		if d.has("class") and not all_classes.has(str(d["class"])):   # any registered ruleset's classes
			p.append("unit %s: unknown class '%s'" % [u, d["class"]])
		var sprite := str(d.get("sprite", u))
		if sp.has(sprite):
			var tex_path := str(sp[sprite].get("texture", ""))
			if not ResourceLoader.exists(tex_path) or load(tex_path) == null:
				p.append("sprite %s: texture missing or unreadable (%s). If this is a fresh clone, install Git LFS and run 'git lfs pull'." % [sprite, tex_path])
	# shops / start / interactables
	for s in GameState.shops_db:
		if not s.begins_with("_"):
			for k in GameState.shops_db[s].get("stock", {}):
				need_item.call(k, "shop " + s)
	for s in GameState.shops_db:
		if s.begins_with("_"):
			continue
		for k in GameState.shops_db[s].get("prices", {}):
			need_item.call(k, "shop %s prices" % s)
		var sf := str(GameState.shops_db[s].get("faction", ""))
		if sf != "" and not GameState.factions_db.get(sf, null) is Dictionary:
			p.append("shop %s: faction '%s' not in data/factions.json" % [s, sf])
	# factions: numbers, members
	for fid in GameState.factions_db:
		var fd = GameState.factions_db[fid]
		if str(fid).begins_with("_"):
			continue
		if not fd is Dictionary:
			p.append("factions.json %s: must be an object" % fid)
			continue
		if fd.has("hostile_below") and fd.has("friendly_above") and int(fd["hostile_below"]) > int(fd["friendly_above"]):
			p.append("factions.json %s: hostile_below is above friendly_above" % fid)
		if not fd.get("price_mod", {}) is Dictionary:
			p.append("factions.json %s: price_mod must be {hostile, neutral, friendly}" % fid)
		for o in fd.get("esteem", {}):
			if not GameState.factions_db.get(o, null) is Dictionary:
				p.append("factions.json %s: esteem names unknown faction '%s'" % [fid, o])
	for uid in GameState.units_db:
		var al := str(GameState.units_db[uid].get("allegiance", "")) if GameState.units_db[uid] is Dictionary else ""
		if al != "" and not GameState.factions_db.get(al, null) is Dictionary:
			p.append("unit %s: allegiance '%s' not in data/factions.json" % [uid, al])
	var al_rx := RegEx.create_from_string("allegiance = \"([^\"]+)\"")
	for rid in GameData.file_ids("res://rooms", "tscn"):
		for m in al_rx.search_all(FileAccess.get_file_as_string("res://rooms/%s.tscn" % rid)):
			if not GameState.factions_db.get(m.get_string(1), null) is Dictionary:
				p.append("room %s: a unit's allegiance '%s' not in data/factions.json" % [rid, m.get_string(1)])
	for k in GameState.load_json("res://data/start.json").get("inventory", {}):
		need_item.call(k, "start inventory")
	for k in inter:
		if k.begins_with("_"):
			continue
		var d: Dictionary = inter[k]
		if d.has("key"):
			need_item.call(d["key"], "interactable " + k)
		if d.has("status"):
			need_status.call(d["status"], "interactable " + k)
		if d.has("surface") and not surf.has(str(d["surface"])):
			p.append("interactable %s: unknown surface '%s'" % [k, d["surface"]])
		if d.has("dialogue") and not FileAccess.file_exists("res://data/dialogue/%s.json" % str(d["dialogue"])):
			p.append("interactable %s: dialogue '%s' missing" % [k, d["dialogue"]])
	# surface reactions
	for a in GameState.surfaces_db.get("reactions", {}):
		for b in GameState.surfaces_db["reactions"][a]:
			for x in [a, b, GameState.surfaces_db["reactions"][a][b]]:
				if not surf.has(str(x)):
					p.append("surface reaction %s+%s: unknown surface '%s'" % [a, b, x])
	# dialogue files. A dialogue doesn't say which adventure (ruleset) plays it, so a check id must be
	# known to the active ruleset or to the ruleset of some adventure in adventures.json.
	var check_rulesets: Array = [Rules.ruleset]
	var adv_tab := GameState.adventures()
	for aid in adv_tab:
		var arid := str(adv_tab[aid].get("ruleset", "")) if adv_tab[aid] is Dictionary else ""
		if arid != "" and arid != Rules.ruleset.id and Ruleset.exists(arid):
			check_rulesets.append(Ruleset.create(Rules.data, arid))
	for f in GameData.file_ids("res://data/dialogue", "json"):
		var dd := GameState.load_json("res://data/dialogue/%s.json" % f)
		var nodes: Dictionary = dd.get("nodes", {})
		var dlg_rs: Ruleset = null   # a dialogue written for one system names it: "ruleset": "custom" (else: any adventure's ruleset)
		if dd.has("ruleset"):
			if not Ruleset.exists(str(dd["ruleset"])):
				p.append("dialogue %s: ruleset '%s' isn't registered" % [f, dd["ruleset"]])
			else:
				dlg_rs = Ruleset.create(Rules.data, str(dd["ruleset"]))
		if not nodes.has(str(dd.get("start", ""))):
			p.append("dialogue %s: start node '%s' missing" % [f, dd.get("start", "")])
		for n in nodes:
			var node: Dictionary = nodes[n]
			var targets: Array = [node.get("next", ""), node.get("else", "")]
			for ch in node.get("choices", []):
				targets.append_array([ch.get("next", ""), ch.get("success", ""), ch.get("failure", ""), ch.get("partial", ""), ch.get("critical", "")])
				var ck_id := str(ch["check"].get("skill", "")) if ch.has("check") else ""
				if ch.has("check") and not (dlg_rs.is_check_id(ck_id) if dlg_rs else check_rulesets.any(func(r): return r.is_check_id(ck_id))):
					p.append("dialogue %s/%s: unknown skill '%s'" % [f, n, ch["check"].get("skill", "")])
			for t in targets:
				if str(t) != "" and not nodes.has(str(t)):
					p.append("dialogue %s/%s: goes to missing node '%s'" % [f, n, t])
			if node.has("event") and str(node["event"].get("type", "")) not in DIALOGUE_EVENTS:
				p.append("dialogue %s/%s: unknown event type '%s'" % [f, n, node["event"].get("type", "")])
			var appr: Array = node.get("approve", {}).keys()
			for ch in node.get("choices", []):
				appr.append_array(ch.get("approve", {}).keys())
			for aid in appr:
				if not GameState.units_db.has(str(aid).trim_prefix("approval_")):
					p.append("dialogue %s/%s: approve '%s' not in units.json" % [f, n, aid])
			for fid in node.get("from", []):
				if not GameState.units_db.has(str(fid)):
					p.append("dialogue %s/%s: from '%s' not in units.json" % [f, n, fid])
			if node.has("event") and str(node["event"].get("type", "")) == "recruit" and not GameState.units_db.has(str(node["event"].get("unit", ""))):
				p.append("dialogue %s/%s: recruit unit '%s' not in units.json" % [f, n, node["event"].get("unit", "")])
			for k in node.get("give", {}):
				need_item.call(k, "dialogue %s/%s give" % [f, n])
			for k in node.get("take", {}):
				need_item.call(k, "dialogue %s/%s take" % [f, n])
			if node.has("event") and str(node["event"].get("type", "")) == "allies" and not GameState.units_db.has(str(node["event"].get("unit", ""))):
				p.append("dialogue %s/%s: allies unit '%s' not in units.json" % [f, n, node["event"].get("unit", "")])
	# clashes
	var clashes := GameState.load_json("res://data/clashes.json")
	for c in clashes:
		if c.begins_with("_"):
			continue
		var d: Dictionary = clashes[c]
		for side in ["a", "b"]:
			var who := str(d.get(side, ""))
			if who not in ["party", "player"] and not un.has(who) and not who.begins_with("room_"):
				p.append("clash %s: side %s '%s' is not a unit id" % [c, side, who])
		for o in ["win", "lose"]:
			if d.get(o, {}).has("status"):
				need_status.call(d[o]["status"], "clash %s %s" % [c, o])
			if str(d.get(o, {}).get("end", "none")) not in ["none", "surrender", "defeat", "flee", "retreat"]:
				p.append("clash %s %s: bad end '%s'" % [c, o, d[o].get("end", "")])
	# character creator layers: every option must have its sheet for every body type
	var cat: Dictionary = GameState.appearance_db
	for slot in cat.get("options", {}):
		for o in cat["options"][slot]:
			for bt in cat.get("body_types", {}):
				var look := {"body_type": bt, slot: o["id"]}
				var path := Appearance.layer_path(slot, look)
				if path != "" and not ResourceLoader.exists(path):
					p.append("appearance %s/%s (body %s): missing layer %s (run tools/lpc_layers.py)" % [slot, o["id"], bt, path])
	for sid in cat.get("species", {}):
		if sid.begins_with("_"):
			continue
		for k in cat["species"][sid].get("set", {}):
			if Appearance.option(str(k), str(cat["species"][sid]["set"][k])).is_empty():
				p.append("species %s: %s '%s' is not an option in appearance.json" % [sid, k, cat["species"][sid]["set"][k]])
	for bt in cat.get("body_types", {}):
		for slot in ["body", "head"]:
			if not ResourceLoader.exists(Appearance.layer_path(slot, {"body_type": bt})):
				p.append("appearance: missing %s layer for body type %s" % [slot, bt])
	# imported assets: every pack credited, every listed file present, nothing unlisted in the import folders
	var listed := {}
	for pn in GameState.assets_db.get("packs", {}):
		var pk: Dictionary = GameState.assets_db["packs"][pn]
		if pk.get("authors", []).is_empty() or str(pk.get("license", "")) == "":
			p.append("assets pack '%s': needs authors and license" % pn)
		for f in pk.get("files", {}):
			listed[f] = true
			if not ResourceLoader.exists(f) and not FileAccess.file_exists(f):
				p.append("assets pack '%s': missing file %s (re-run the importer (PSX Room panel → Import))" % [pn, f])
	for dir in ["res://art/icons", "res://art/textures", "res://art/props", "res://art/models", "res://audio/sfx", "res://audio/music"]:
		for f in _files_under(dir):
			if not listed.has(f) and not _local_only(f):
				p.append("%s: not in data/assets.json (import it with the importer (PSX Room panel → Import) so it is credited)" % f)
	# props (scenery and object art)
	var props := GameData.table("props")
	for pid in props:
		if pid.begins_with("_"):
			continue
		var art := str(props[pid].get("model", props[pid].get("texture", "")))
		if not ResourceLoader.exists(art):
			p.append("props '%s': missing art %s" % [pid, art])
		if not str(props[pid].get("style", "billboard")) in ["box", "billboard", "floor", "model"]:
			p.append("props '%s': style must be box, billboard, floor or model" % pid)
	for kid in GameState.interactables_db:
		var ik = GameState.interactables_db[kid]
		if ik is Dictionary and ik.has("prop") and not props.has(str(ik["prop"])):
			p.append("interactable %s: prop '%s' not in data/props.json" % [kid, ik["prop"]])
	# kit buildings (data/buildings.json, PSXBuilding nodes in rooms)
	var bspecs := GameData.table("buildings")
	for bid in bspecs:
		if str(bid).begins_with("_") or not bspecs[bid] is Dictionary:
			continue
		var bs: Dictionary = bspecs[bid]
		if not str(bs.get("walls", "plaster")) in PSXBuilding.WALL_SETS:
			p.append("buildings '%s': walls must be one of %s" % [bid, ", ".join(PSXBuilding.WALL_SETS.keys())])
		if not str(bs.get("roof", "tile")) in ["thatch", "tile", "flat", "crown", "none"]:
			p.append("buildings '%s': roof must be thatch, tile, flat, crown or none" % bid)
		if str(bs.get("band", "")) != "" and not ResourceLoader.exists(str(bs["band"])):
			p.append("buildings '%s': band texture %s missing" % [bid, bs["band"]])
		for gname in bs.get("ground", []):
			if not props.has("town_" + str(gname).replace("-", "_")):
				p.append("buildings '%s': ground piece '%s' not in data/props.json" % [bid, gname])
	var spec_rx := RegEx.create_from_string("\\nspec = \"([^\"]+)\"")
	for rid in GameData.file_ids("res://rooms", "tscn"):
		for m in spec_rx.search_all(FileAccess.get_file_as_string("res://rooms/%s.tscn" % rid)):
			if not bspecs.get(m.get_string(1), null) is Dictionary:
				p.append("room %s: building spec '%s' not in data/buildings.json" % [rid, m.get_string(1)])
	# ambient crowds (CrowdSpawn): armour pieces must be appearance.json options
	var armor_ids: Array = GameState.appearance_db.get("options", {}).get("armor", []).map(func(o): return str(o.get("id", "")))
	var crowd_rx := RegEx.create_from_string("\narmor = PackedStringArray\\(([^)]*)\\)")
	for rid in GameData.file_ids("res://rooms", "tscn"):
		for m in crowd_rx.search_all(FileAccess.get_file_as_string("res://rooms/%s.tscn" % rid)):
			for a in m.get_string(1).split(",", false):
				var aid := a.strip_edges().trim_prefix("\"").trim_suffix("\"")
				if aid != "" and not aid in armor_ids:
					p.append("room %s: crowd armor '%s' not in data/appearance.json options" % [rid, aid])
	# icons
	for sh in GameState.icons_db:
		if not sh.begins_with("_") and not ResourceLoader.exists(str(GameState.icons_db[sh].get("texture", ""))):
			p.append("icons '%s': missing texture" % sh)
	for iid in GameState.items_db:
		var itm: Dictionary = GameState.items_db[iid] if GameState.items_db[iid] is Dictionary else {}
		if itm.has("icon") and GameState.icon(str(itm["icon"])) == null:
			p.append("item %s: icon '%s' not found in data/icons.json" % [iid, itm["icon"]])
		for k in itm.get("visual", {}):
			if k == "colors":
				continue
			if Appearance.option(str(k), str(itm["visual"][k])).is_empty():
				p.append("item %s: visual %s '%s' is not in data/appearance.json options" % [iid, k, itm["visual"][k]])
	# start room + travel events + portraits
	var start: Dictionary = GameState.load_json("res://data/start.json")
	# campaigns.json: chapters name real adventures, options name chapters, conditions parse, carry rules are sane,
	# every chapter is reachable and every reachable chapter can reach the end
	p.append_array(Campaign.validate_all(GameState.adventures(), it))
	var advs: Dictionary = GameState.adventures()
	for aid in advs:
		if str(aid).begins_with("_") or not advs[aid] is Dictionary:
			continue
		var ad: Dictionary = advs[aid]
		if ad.has("ruleset") and not Ruleset.exists(str(ad["ruleset"])):
			p.append("adventures.json %s: ruleset '%s' has no %s" % [aid, ad["ruleset"], Ruleset.path_for(str(ad["ruleset"]))])
		if ad.has("xray"):
			var xr = ad["xray"]
			if not xr is Dictionary:
				p.append("adventures.json %s: xray must be {enabled, radius, who}" % aid)
			else:
				for xk in xr:
					if not XRay.DEFAULTS.has(xk):
						p.append("adventures.json %s: xray has unknown key '%s'" % [aid, xk])
				if xr.has("enabled") and not xr["enabled"] is bool:
					p.append("adventures.json %s: xray.enabled must be true/false" % aid)
				if xr.has("radius") and not (xr["radius"] is float or xr["radius"] is int) or float(xr.get("radius", 1.6)) <= 0.0:
					p.append("adventures.json %s: xray.radius must be a positive number (metres)" % aid)
				if xr.has("who") and not str(xr["who"]) in XRay.WHO:
					p.append("adventures.json %s: xray.who must be one of %s" % [aid, XRay.WHO])
		if not ResourceLoader.exists("res://rooms/%s.tscn" % str(ad.get("room", ""))):
			p.append("adventures.json %s: start room '%s' doesn't exist" % [aid, ad.get("room", "")])
		for adv_room in ad.get("rooms", []):
			if not ResourceLoader.exists("res://rooms/%s.tscn" % str(adv_room)):
				p.append("adventures.json %s: room '%s' doesn't exist" % [aid, adv_room])
		for cid in ad.get("companions", []) + ad.get("roster", []):
			if not GameState.units_db.has(str(cid)):
				p.append("adventures.json %s: companion '%s' not in units.json" % [aid, cid])
		if ad.has("player") and not GameState.units_db.has(str(ad["player"])):
			p.append("adventures.json %s: player '%s' not in units.json" % [aid, ad["player"]])
		for adv_item in ad.get("inventory", {}):
			if not GameState.items_db.has(str(adv_item)):
				p.append("adventures.json %s: unknown item '%s'" % [aid, adv_item])
		var se := str(ad.get("start_event", ""))
		if se != "" and not FileAccess.file_exists("res://data/events/%s.json" % se):
			p.append("adventures.json %s: start_event '%s' not in data/events" % [aid, se])
		var xx = ad.get("extra_exits", {})
		if not xx is Dictionary:
			p.append("adventures.json %s: extra_exits must be {room: [exits]}" % aid)
		else:
			for xr in xx:
				if not ResourceLoader.exists("res://rooms/%s.tscn" % str(xr)):
					p.append("adventures.json %s: extra_exits room '%s' doesn't exist" % [aid, xr])
				for xe in xx[xr]:
					var to := str(xe.get("to_room", "")) if xe is Dictionary else ""
					if not xe is Dictionary or not xe.get("pos", null) is Array or (to != "@world_map" and not ResourceLoader.exists("res://rooms/%s.tscn" % to)):
						p.append("adventures.json %s: extra_exits in '%s' needs pos [x, z] and a real to_room" % [aid, xr])
		if ad.has("generated"):   # campaign generator output (scripts/worldgen/campaign_gen.gd)
			p.append_array(CampaignGen.validate(str(ad["generated"]), "adventures.json %s" % aid))
	for cid in start.get("companions", []) + start.get("roster", []):
		if not GameState.units_db.has(str(cid)):
			p.append("start.json: companion '%s' not in units.json" % cid)
	if not FileAccess.file_exists("res://rooms/%s.tscn" % start.get("room", "room_a")):
		p.append("start.json: room '%s' has no rooms/%s.tscn" % [start.get("room", ""), start.get("room", "")])
	var pids := Portraits.known_ids()
	# Any unit of any ruleset or system is a valid portrait (its sprite face; no picture = text only).
	var unit_files: Array = ["res://data/units.json"]
	for dir in ["res://data/rulesets/", "res://data/systems/"]:
		for sub in DirAccess.get_directories_at(dir):
			unit_files.append(dir + sub + "/units.json")
			if DirAccess.dir_exists_absolute(dir + sub + "/packs"):
				for pk in DirAccess.get_directories_at(dir + sub + "/packs"):
					unit_files.append(dir + sub + "/packs/" + pk + "/units.json")
	for uf in unit_files:
		if FileAccess.file_exists(uf):
			pids += GameState.load_json(uf).keys()
	var room_ids: Array = Array(GameData.file_ids("res://rooms", "tscn"))
	var verse_slots: Array = GameState.load_json("res://data/cellar_rhyme.json").get("verses", {}).keys()
	for f in GameData.file_ids("res://data/dialogue/", "json"):
		var dd: Dictionary = GameState.load_json("res://data/dialogue/%s.json" % f)
		for rd in dd.get("redirect", []):   # [{"if", "to"}]: the other conversation exists
			if not FileAccess.file_exists("res://data/dialogue/%s.json" % str(rd.get("to", ""))):
				p.append("dialogue %s: redirect to unknown dialogue '%s'" % [f, rd.get("to", "")])
		for nid in dd.get("nodes", {}):
			var nd: Dictionary = dd["nodes"][nid]
			for tagged in [nd] + Array(nd.get("choices", [])):   # the cellar's "rhyme" tags name a verse slot or a word
				var rt := str(tagged.get("rhyme", "")) if tagged is Dictionary else ""
				if rt != "" and not (rt in verse_slots or rt in ["word", "all"] or (rt.begins_with("word_") and rt.substr(5).is_valid_int())):
					p.append("dialogue %s/%s: rhyme '%s' is not a verse slot in data/cellar_rhyme.json, word, word_N or all" % [f, nid, rt])
				var cop := str(tagged.get("cellar", "")) if tagged is Dictionary else ""
				if cop != "" and not cop in ["satiate", "slip", "strain"]:
					p.append("dialogue %s/%s: unknown cellar op '%s'" % [f, nid, cop])
			var ev: Dictionary = nd.get("event", {})
			if ev.get("type", "") in ["open_door", "disarm_trap", "spring_trap"] and ev.has("uid"):   # uid = "<room id>_<node name>"
				if not room_ids.any(func(rid): return str(ev["uid"]).begins_with(str(rid) + "_")):
					p.append("dialogue %s/%s: %s uid '%s' doesn't start with a room id" % [f, nid, ev["type"], ev["uid"]])
			if ev.get("type", "") == "travel" and str(ev.get("room", "")) != "@world_map" and not FileAccess.file_exists("res://rooms/%s.tscn" % ev.get("room", "")):
				p.append("dialogue %s/%s: travel to unknown room '%s'" % [f, nid, ev.get("room", "")])
			var specs: Array = [str(nd.get("portrait", ""))]
			if nd.get("stage", {}) is Dictionary:
				specs += nd.get("stage", {}).values().map(func(v): return str(v))
			for psp in specs:
				if psp != "" and not psp.begins_with("#") and not psp.split(":")[0] in pids:
					p.append("dialogue %s/%s: portrait '%s' unknown (add art/portraits/%s/ or an entry in data/portraits.json)" % [f, nid, psp, psp.split(":")[0]])
				elif ":" in psp and not Portraits.expressions(psp.split(":")[0]).has(psp.split(":")[1]) and DirAccess.dir_exists_absolute(Portraits.DIR + psp.split(":")[0]):
					p.append("dialogue %s/%s: no %s.png in art/portraits/%s/" % [f, nid, psp.split(":")[1], psp.split(":")[0]])
	# the cellar module's conversations and cutscenes (data/rules.json modules.cellar)
	var cm: Dictionary = GameState.load_json("res://data/rules.json").get("modules", {}).get("cellar", {})
	if cm.get("enabled", false):
		for key in ["reset_dialogue"]:
			if not FileAccess.file_exists("res://data/dialogue/%s.json" % str(cm.get(key, ""))):
				p.append("rules.json modules.cellar.%s: no dialogue '%s'" % [key, cm.get(key, "")])
		for key in ["bad_end", "doomed"]:
			if not FileAccess.file_exists("res://data/cutscenes/%s.json" % str(cm.get(key, ""))):
				p.append("rules.json modules.cellar.%s: no cutscene '%s'" % [key, cm.get(key, "")])
		if not FileAccess.file_exists("res://data/dialogue/cellar_shemshime.json"):
			p.append("modules.cellar: data/dialogue/cellar_shemshime.json is missing")
		if not FileAccess.file_exists("res://rooms/%s.tscn" % str(cm.get("room", ""))):
			p.append("rules.json modules.cellar.room: no room '%s'" % cm.get("room", ""))
		for tu in cm.get("travellers", {}):
			if not GameState.units_db.has(str(tu)):
				p.append("rules.json modules.cellar.travellers: '%s' not in units.json" % tu)
		var cr := GameState.load_json("res://data/cellar_rhyme.json")
		if not cr.get("trigger_words", []) is Array or not cr.get("verses", {}).has("verse_final"):
			p.append("data/cellar_rhyme.json: needs a trigger_words list and a verse_final slot")
	# world maps: adventures.json "world_map" names a room; WorldMapNode targets exist
	for a in advs:
		var wm := str(advs[a].get("world_map", "")) if advs[a] is Dictionary else ""
		if wm != "" and not FileAccess.file_exists("res://rooms/%s.tscn" % wm):
			p.append("adventure %s: world_map room '%s' not in rooms/" % [a, wm])
	var wm_adv := RegEx.create_from_string("\\nadventure = \"([^\"]+)\"")
	for rid in GameData.file_ids("res://rooms", "tscn"):
		for m in wm_adv.search_all(FileAccess.get_file_as_string("res://rooms/%s.tscn" % rid)):
			if not advs.has(m.get_string(1)):
				p.append("room %s: world map node adventure '%s' not in adventures.json" % [rid, m.get_string(1)])
	# quests
	for q in GameState.quests_db:
		if not q.begins_with("_") and str(GameState.quests_db[q].get("flag", "")) == "":
			p.append("quest %s: no flag" % q)
	for qid in GameState.quest_files:   # staged quests (data/quests/<id>.json)
		for m in QuestBook.problems(qid, GameState.quest_files[qid], GameState.items_db):
			p.append("quests/" + str(m))
		if GameState.quests_db.values().any(func(lq): return lq is Dictionary and str(lq.get("flag", "")) == QuestBook.flag(qid)):
			p.append("quests/%s: flag %s is also a quests.json quest's flag" % [qid, QuestBook.flag(qid)])
	# cutscenes
	for f in GameData.file_ids("res://data/cutscenes", "json"):
		var cs := GameState.load_json("res://data/cutscenes/%s.json" % f)
		for step in cs.get("steps", []):
			if step.has("say") and not FileAccess.file_exists("res://data/dialogue/%s.json" % step["say"]):
				p.append("cutscene %s: dialogue '%s' missing" % [f, step["say"]])
	warnings = []
	# data formats (scripts/data_formats.gd): newer than this toolkit = problem; older = upgraded on load (warning)
	for fst in DataFormats.stale():
		if int(fst[1]) > int(fst[2]):
			p.append("%s: data format %d is newer than this toolkit's %d" % fst)
		else:
			warnings.append("%s: data format %d (current %d): upgraded on load; Story › Adventures › Upgrade data files saves it" % fst)
	var man := GameState.load_json("res://toolkit_manifest.json") if FileAccess.file_exists("res://toolkit_manifest.json") else {}
	for ex in man.get("examples", []):   # toolkit_manifest.json examples (deleting them is fine: a warning)
		if not FileAccess.file_exists("res://" + str(ex).split(" ")[0]):
			warnings.append("toolkit_manifest.json: example '%s' is gone; remove it from the list" % ex)
	_check_adventure_music(advs, p)
	_check_companion_classes(advs)
	_check_cutscene_cameras(room_ids)
	_check_condition_flags(room_ids)
	_check_events(room_ids, p)
	_check_animations(p)
	_check_biomes(p)
	_check_sidequest_sources(p)
	_check_monster_sprites(p)
	_check_barks(p)
	_check_city_life(p)
	p.append_array(WorldgenLines.validate())
	p.append_array(WorldgenPeople.validate_tables())
	p.append_array(WorldgenPlay.validate_tables())
	p.append_array(WorldgenEncounters.validate())
	return p


## data/animations.json (scripts/battle_anim.gd): a sheet file or a sprites.json id, numbers, sfx id.
## data/biomes.json: textures must exist, props/buildings must be data/props.json ids, music/ambience audio ids.
## data/barks.json: speakers and roles name units; pools are {situation: [lines]} with known situations; every
## CrowdSpawn `bark` names a pool.
static func _check_barks(p: Array) -> void:
	var b: Dictionary = GameState.load_json("res://data/barks.json")
	if b.is_empty():
		return
	var sits: Array = b.get("situations", []).map(func(s): return str(s.get("id", "")))
	var pools: Dictionary = b.get("pools", {})
	for key in ["speakers", "roles"]:
		for uid in b.get(key, {}):
			if not GameState.units_db.has(str(uid)):
				p.append("barks.json %s: unknown unit '%s'" % [key, uid])
	for uid in b.get("roles", {}):
		if not pools.has(str(b["roles"][uid])):
			p.append("barks.json roles %s: no pool '%s'" % [uid, b["roles"][uid]])
	for k in pools:
		if not pools[k] is Dictionary:
			p.append("barks.json pool %s: must be {situation: [lines]}" % k)
			continue
		for sid in pools[k]:
			if not str(sid) in sits:
				p.append("barks.json pool %s: unknown situation '%s'" % [k, sid])
			elif not pools[k][sid] is Array:
				p.append("barks.json pool %s/%s: must be a list of lines" % [k, sid])
	var rx := RegEx.create_from_string("\nbark = \"([^\"]*)\"")
	for rid in GameData.file_ids("res://rooms", "tscn"):
		for m in rx.search_all(FileAccess.get_file_as_string("res://rooms/%s.tscn" % rid)):
			if m.get_string(1) != "" and not pools.has(m.get_string(1)):
				p.append("room %s: crowd bark pool '%s' not in data/barks.json" % [rid, m.get_string(1)])


## data/city_life.json: cats live in existing rooms with a known sprite; job boards are dialogues with a choice
## per listed quest.
static func _check_city_life(p: Array) -> void:
	var c: Dictionary = GameState.load_json("res://data/city_life.json")
	var cats: Dictionary = c.get("cats", {})
	for id in cats:
		var d: Dictionary = cats[id]
		if not ResourceLoader.exists("res://rooms/%s.tscn" % str(d.get("room", ""))):
			p.append("city_life.json cat %s: no room '%s'" % [id, d.get("room", "")])
		var spr := str(d.get("sprite", c.get("cat", {}).get("sprite", "")))
		if not GameState.sprites_db.has(spr):
			p.append("city_life.json cat %s: sprite '%s' not in data/sprites.json" % [id, spr])
		var ld = d.get("lead", {})
		if ld is Dictionary and not ld.is_empty() and not (ld.get("to", null) is Array and ld["to"].size() == 2):
			p.append("city_life.json cat %s: lead needs \"to\": [x, z]" % id)
	var crime: Dictionary = c.get("crime", {})
	for cid in crime:
		if str(cid).begins_with("_"):
			continue
		var cc: Dictionary = crime[cid]
		var where := "city_life.json crime %s" % cid
		for r in cc.get("outside", []) + [cc.get("jail_room", "")]:
			if not ResourceLoader.exists("res://rooms/%s.tscn" % str(r)):
				p.append("%s: no room '%s'" % [where, r])
		for uid in cc.get("guard_units", []) + [cc.get("guard_unit", "")]:
			if not GameState.units_db.has(str(uid)):
				p.append("%s: unknown unit '%s'" % [where, uid])
		for fid in cc.get("standing", {}):
			if not GameState.factions_db.has(str(fid)):
				p.append("%s: standing faction '%s' not in data/factions.json" % [where, fid])
		if str(cc.get("arrest_dialogue", "")) != "" and not FileAccess.file_exists("res://data/dialogue/%s.json" % cc["arrest_dialogue"]):
			p.append("%s: no dialogue '%s'" % [where, cc["arrest_dialogue"]])
		var jail_txt := FileAccess.get_file_as_string("res://rooms/%s.tscn" % str(cc.get("jail_room", "")))
		for sp in [cc.get("cell_spawn", "cell"), cc.get("yard_spawn", "yard")]:
			if jail_txt != "" and not jail_txt.contains('spawn_name = "%s"' % sp):
				p.append("%s: jail room has no spawn '%s'" % [where, sp])
	for h in c.get("main_hooks", {}).get("hooks", []):
		var hw := "city_life.json main hook %s" % h.get("id", "?")
		if not FileAccess.file_exists("res://data/dialogue/%s.json" % str(h.get("dialogue", ""))):
			p.append("%s: no dialogue '%s'" % [hw, h.get("dialogue", "")])
		if str(h.get("room", "")).begins_with("(") == false and not ResourceLoader.exists("res://rooms/%s.tscn" % str(h.get("room", ""))):
			p.append("%s: no room '%s'" % [hw, h.get("room", "")])
		if h.has("unit") and not GameState.units_db.has(str(h["unit"])):
			p.append("%s: unknown unit '%s'" % [hw, h["unit"]])
	for board in c.get("job_board", {}):
		if str(board).begins_with("_"):
			continue
		var dlg := GameState.load_json("res://data/dialogue/%s.json" % board)
		if dlg.is_empty():
			p.append("city_life.json job_board: no dialogue '%s'" % board)
			continue
		var txt := JSON.stringify(dlg)
		for q in c["job_board"][board]:
			if not FileAccess.file_exists("res://data/quests/%s.json" % q):
				p.append("city_life.json job_board %s: no quest '%s'" % [board, q])
			if not txt.contains("sc_job_%s" % q):
				p.append("job board %s: no choice sets sc_job_%s" % [board, q])


static func _check_biomes(p: Array) -> void:
	var biomes := GameState.load_json("res://data/biomes.json")
	var props := GameState.load_json("res://data/props.json")
	for id in biomes:
		if str(id).begins_with("_"):
			continue
		var b = biomes[id]
		if not b is Dictionary:
			p.append("biomes.json %s: must be an object" % id)
			continue
		for k in ["ground", "wall", "path"]:
			if str(b.get(k, "")) != "" and not ResourceLoader.exists(str(b[k])):
				p.append("biomes.json %s: %s '%s' doesn't exist" % [id, k, b[k]])
		for k in ["props", "buildings"]:
			for pid in b.get(k, {}):
				if not props.has(str(pid)):
					p.append("biomes.json %s: %s '%s' not in data/props.json" % [id, k, pid])
		for k in ["music", "ambience"]:
			var a := str(b.get(k, ""))
			if a != "" and not Audio.table.get("music", {}).has(a) and not Audio.table.get("sfx", {}).has(a):
				p.append("biomes.json %s: %s '%s' not in data/audio.json" % [id, k, a])


## data/worldgen/sidequests/index.json: every stored entry's text file exists and carries a licence.
static func _check_sidequest_sources(p: Array) -> void:
	var idx: Dictionary = GameState.load_json("res://data/worldgen/sidequests/index.json").get("entries", {})
	var qall: Dictionary = GameState.load_json("res://data/quests.json")
	for qid in qall:
		var qd = qall[qid]
		if qd is Dictionary and qd.has("source") and not idx.has(str(qd["source"])):
			p.append("quests.json %s: source '%s' is not in data/worldgen/sidequests/index.json" % [qid, qd["source"]])
	var ix := GameState.load_json("res://data/worldgen/sidequests/index.json")
	var entries: Dictionary = ix.get("entries", {})
	var biomes: Dictionary = GameState.load_json("res://data/biomes.json")
	var shapes: Dictionary = GameState.load_json("res://data/worldgen/tables.json").get("quest_shapes", {})
	for id in entries:
		var e: Dictionary = entries[id]
		var f := str(e.get("file", ""))
		if f != "" and not FileAccess.file_exists(f):
			p.append("worldgen/sidequests %s: file '%s' doesn't exist" % [id, f])
		if str(e.get("license", "")) == "":
			p.append("worldgen/sidequests %s: no license" % id)
		var st: Dictionary = e.get("structured", {}) if e.get("structured", {}) is Dictionary else {}
		for m in st.get("monsters", []):
			var sid := str(m.get("srd_id", ""))
			if sid != "" and not (GameState.units_db.get(sid, null) is Dictionary and GameState.units_db[sid].has("srd")):
				p.append("worldgen/sidequests %s: srd_id '%s' is not an SRD unit in units.json" % [id, sid])
			if str(m.get("ability", "")) != "" and not GameState.abilities_db.has(str(m["ability"])):
				p.append("worldgen/sidequests %s: stand-in ability '%s' is not in abilities.json" % [id, m["ability"]])
			if str(m.get("item", "")) != "" and not GameState.items_db.has(str(m["item"])):
				p.append("worldgen/sidequests %s: stand-in item '%s' is not in items.json" % [id, m["item"]])
		for b in st.get("biomes", []):
			if not biomes.has(str(b)) or str(b).begins_with("_"):
				p.append("worldgen/sidequests %s: unknown biome '%s' (data/biomes.json)" % [id, b])
		for sh in st.get("shape", []):
			if not shapes.has(str(sh)):
				p.append("worldgen/sidequests %s: unknown quest shape '%s' (worldgen/tables.json quest_shapes)" % [id, sh])


## data/monster_sprites.json points at sprites that exist; sprite styles and adventure sprite_style are known values.
static func _check_monster_sprites(p: Array) -> void:
	var sprites := GameState.load_json("res://data/sprites.json")
	var ms := GameState.load_json("res://data/monster_sprites.json")
	var map: Dictionary = ms.get("map", {})
	for id in map:
		if not sprites.has(str(map[id])):
			p.append("monster_sprites.json %s: sprite '%s' not in data/sprites.json" % [id, map[id]])
	if str(ms.get("fallback", "")) != "" and not sprites.has(str(ms["fallback"])):
		p.append("monster_sprites.json: fallback '%s' not in data/sprites.json" % ms["fallback"])
	for sid in sprites:
		var d = sprites[sid]
		if d is Dictionary and str(d.get("style", "billboard")) not in ["billboard", "cutout"]:
			p.append("sprites.json %s: style must be billboard or cutout" % sid)
	var advs := GameState.load_json("res://data/adventures.json")
	for aid in advs:
		var a = advs[aid]
		if a is Dictionary and str(a.get("sprite_style", "")) not in ["", "billboard", "cutout"]:
			p.append("adventures.json %s: sprite_style must be billboard or cutout" % aid)


## data/assets.json "local_only": glob patterns for files kept on the owner's machine and never committed
## (e.g. personal music that can't be redistributed). They are not required to be credited.
static func _local_only(path: String) -> bool:
	for pat in GameState.assets_db.get("local_only", []):
		if path.matchn(str(pat)):
			return true
	return false


static func _check_animations(p: Array) -> void:
	var anims := GameState.load_json("res://data/animations.json")
	var sprites := GameState.load_json("res://data/sprites.json")
	for id in anims:
		if str(id).begins_with("_"):
			continue
		var e = anims[id]
		if not e is Dictionary:
			p.append("animations.json %s: must be an object" % id)
			continue
		if e.has("sheet") and not ResourceLoader.exists(str(e["sheet"])):
			p.append("animations.json %s: sheet '%s' doesn't exist" % [id, e["sheet"]])
		if e.has("sprite") and not sprites.has(str(e["sprite"])):
			p.append("animations.json %s: sprite '%s' not in data/sprites.json" % [id, e["sprite"]])
		if not e.has("sheet") and not e.has("sprite"):
			p.append("animations.json %s: needs a sheet or a sprite" % id)
		if e.has("sfx") and not Audio.table.get("sfx", {}).has(str(e["sfx"])):
			p.append("animations.json %s: sfx '%s' not in data/audio.json sfx" % [id, e["sfx"]])
		for k in ["frames", "fps", "scale", "shake", "sfx_frame"]:
			if e.has(k) and not (e[k] is float or e[k] is int):
				p.append("animations.json %s: %s must be a number" % [id, k])


## adventures.json music / combat_music / credits_music / room_music name data/audio.json "music" tracks;
## room_music keys are rooms of that adventure.
## An ability's optional "icon", "sfx", "hit_sfx" and "projectile" (scripts/ability_fx.gd) must resolve.
static func _check_ability_presentation(a: String, d: Dictionary, sprites: Dictionary, p: Array) -> void:
	var sfx: Dictionary = Audio.table.get("sfx", {})
	for k in ["sfx", "hit_sfx"]:
		if d.has(k) and not sfx.has(str(d[k])):
			p.append("ability %s: %s '%s' not in data/audio.json sfx" % [a, k, d[k]])
	if d.has("animation") and not GameState.load_json("res://data/animations.json").has(str(d["animation"])):
		p.append("ability %s: animation '%s' not in data/animations.json" % [a, d["animation"]])
	if d.has("icon"):
		var ic := str(d["icon"])
		if ic.begins_with("res://"):
			if not ResourceLoader.exists(ic):
				p.append("ability %s: icon file '%s' doesn't exist" % [a, ic])
		elif GameState.icon(ic) == null:
			p.append("ability %s: icon '%s' is neither a res:// file nor an icon in data/icons.json" % [a, ic])
	if d.has("projectile"):
		var pj = d["projectile"]
		if not pj is Dictionary:
			p.append("ability %s: projectile must be an object {sprite, speed, arc, scale}" % a)
			return
		var spr := str(pj.get("sprite", ""))
		if spr.begins_with("res://"):
			if not ResourceLoader.exists(spr):
				p.append("ability %s: projectile sprite file '%s' doesn't exist" % [a, spr])
		elif not sprites.has(spr):
			p.append("ability %s: projectile sprite '%s' is neither a res:// file nor a data/sprites.json id" % [a, spr])
		for k in ["speed", "arc", "scale"]:
			if pj.has(k) and not (pj[k] is float or pj[k] is int):
				p.append("ability %s: projectile %s must be a number" % [a, k])
		if pj.has("speed") and float(pj["speed"]) <= 0.0:
			p.append("ability %s: projectile speed must be above 0" % a)


static func _check_adventure_music(advs: Dictionary, p: Array) -> void:
	var tracks: Dictionary = GameState.load_json("res://data/audio.json").get("music", {})
	for aid in advs:
		if str(aid).begins_with("_") or not advs[aid] is Dictionary:
			continue
		var ad: Dictionary = advs[aid]
		for key in ["music", "combat_music", "credits_music"]:
			if ad.has(key) and not tracks.has(str(ad[key])) and not str(ad[key]) in NON_TRACKS:
				p.append("adventures.json %s: %s '%s' is not a track in data/audio.json music" % [aid, key, ad[key]])
		var sl = ad.get("sfx", {})
		var sfx_ids: Dictionary = Audio.table.get("sfx", {})
		if not sl is Dictionary:
			p.append("adventures.json %s: sfx must be an object {slot: sfx id}" % aid)
		else:
			for slot in sl:
				if not GameState.SFX_SLOTS.has(str(slot)):
					p.append("adventures.json %s: sfx slot '%s' unknown (%s)" % [aid, slot, ", ".join(GameState.SFX_SLOTS.keys())])
				elif str(sl[slot]) != "" and not sfx_ids.has(str(sl[slot])):
					p.append("adventures.json %s: sfx %s '%s' not in data/audio.json sfx" % [aid, slot, sl[slot]])
		var rings: Dictionary = ad.get("ring_music", {}) if ad.get("ring_music", {}) is Dictionary else {}
		for ring in rings:
			if not tracks.has(str(rings[ring])) and not str(rings[ring]) in NON_TRACKS:
				p.append("adventures.json %s: ring_music %s '%s' is not a track in data/audio.json music" % [aid, ring, rings[ring]])
		var rr = ad.get("room_rings", {})
		if rr is Dictionary:
			for room in rr:
				if not str(room) in ad.get("rooms", []) and str(room) != str(ad.get("room", "")):
					p.append("adventures.json %s: room_rings key '%s' is not one of the adventure's rooms" % [aid, room])
				if not rings.has(str(rr[room])):
					p.append("adventures.json %s: room_rings %s -> ring '%s' has no ring_music" % [aid, room, rr[room]])
		var rm = ad.get("room_music", {})
		if not rm is Dictionary:
			continue
		var adv_rooms: Array = ad.get("rooms", []).map(func(r): return str(r))
		adv_rooms.append(str(ad.get("room", "")))
		for room in rm:
			if not tracks.has(str(rm[room])) and not str(rm[room]) in NON_TRACKS:
				p.append("adventures.json %s: room_music %s '%s' is not a track in data/audio.json music" % [aid, room, rm[room]])
			if not str(room) in adv_rooms:
				p.append("adventures.json %s: room_music key '%s' is not one of the adventure's rooms" % [aid, room])


## A companion with a class the player can pick travels as the player's twin if they pick it (warn).
static func _check_companion_classes(advs: Dictionary) -> void:
	var by_rules := {}
	for aid in advs:
		if str(aid).begins_with("_") or not advs[aid] is Dictionary:
			continue
		var ad: Dictionary = advs[aid]
		var rid := str(ad.get("ruleset", Rules.data.get("ruleset", "dnd5e")))
		if not Ruleset.exists(rid):
			continue
		var key := "%s|%s|%s" % [rid, ad.get("system", ""), ad.get("pack", "")]
		if not by_rules.has(key):
			var r := Ruleset.create(Rules.data, rid)
			if "system_override" in r and ad.has("system"):
				r.set("system_override", str(ad["system"]))
			if "pack_override" in r and ad.has("pack"):
				r.set("pack_override", str(ad["pack"]))
			by_rules[key] = r.creator_classes()
		var pickable: Dictionary = by_rules[key]
		var twins: Array = []
		for cid in ad.get("companions", []):
			var cls := str(GameState.units_db.get(str(cid), {}).get("class", ""))
			if cls != "" and pickable.has(cls):
				twins.append("%s (%s)" % [cid, cls] if cls != str(cid) else str(cid))
		if not twins.is_empty():
			warnings.append("adventures.json %s: companions with a class the player can pick: %s" % [aid, ", ".join(twins)])


## Cutscene "camera" names a unit/node in a room that plays it (or "leader"); warn otherwise.
static func _check_cutscene_cameras(room_ids: Array) -> void:
	var room_text := {}
	for rid in room_ids:
		room_text[rid] = FileAccess.get_file_as_string("res://rooms/%s.tscn" % rid)
	var party_ids := {}
	var advs: Dictionary = GameState.load_json("res://data/adventures.json")
	for aid in advs:
		if advs[aid] is Dictionary:
			for cid in advs[aid].get("companions", []) + advs[aid].get("roster", []):
				party_ids[str(cid)] = true
	for f in GameData.file_ids("res://data/cutscenes", "json"):
		var rooms: Array = room_ids.filter(func(rid): return ('cutscene = "%s"' % f) in str(room_text[rid]))
		if rooms.is_empty():
			rooms = room_ids   # started from dialogue: any room may play it
		var cs := GameState.load_json("res://data/cutscenes/%s.json" % f)
		for step in cs.get("steps", []):
			if not step is Dictionary or not step.has("camera") or step["camera"] is Array:
				continue
			var who := str(step["camera"])
			if who == "leader" or party_ids.has(who):
				continue
			var found := rooms.any(func(rid):
				var t := str(room_text[rid])
				return ('[node name="%s"' % who) in t or ('"%s"' % who) in t or ('_%s"' % who) in t)
			if not found:
				warnings.append("cutscene %s: camera '%s' is not 'leader' or a unit/node in %s" % [f, who, "a room that plays it" if rooms.size() < room_ids.size() else "any room"])


## data/events/<id>.json (scripts/event_runner.gd): trigger, commands and every id they name; rooms' and
## markers' event ids (Room "events", UnitSpawn / InteractableSpawn / EventTrigger "event") must exist.
static func _check_events(room_ids: Array, p: Array) -> void:
	var ids := GameData.file_ids("res://data/events", "json")
	var room_text := {}
	for rid in room_ids:
		room_text[rid] = FileAccess.get_file_as_string("res://rooms/%s.tscn" % rid)
		var t: String = room_text[rid]
		for m in RegEx.create_from_string("(?m)^event = \"([^\"]*)\"").search_all(t):
			if m.get_string(1) != "" and not m.get_string(1) in ids:
				p.append("rooms/%s.tscn: event '%s' not in data/events" % [rid, m.get_string(1)])
		for m in RegEx.create_from_string("(?m)^events = PackedStringArray\\(([^)]*)\\)").search_all(t):
			for e in m.get_string(1).split(",", false):
				var eid := e.strip_edges().trim_prefix("\"").trim_suffix("\"")
				if eid != "" and not eid in ids:
					p.append("rooms/%s.tscn: events lists '%s', not in data/events" % [rid, eid])
	for id in ids:
		var ev := GameState.load_json("res://data/events/%s.json" % id)
		if not str(ev.get("trigger", "interact")) in ["interact", "enter", "condition"]:
			p.append("events/%s: trigger must be interact, enter or condition" % id)
		if str(ev.get("trigger", "")) == "condition" and str(ev.get("if", "")) == "":
			p.append("events/%s: a condition event needs an \"if\"" % id)
		var cmds = ev.get("commands", [])
		if not cmds is Array:
			p.append("events/%s: commands must be a list" % id)
			continue
		_check_event_commands(id, cmds, room_text, p)


static func _check_event_commands(id: String, cmds: Array, room_text: Dictionary, p: Array) -> void:
	var sfx: Dictionary = Audio.table.get("sfx", {})
	var music: Dictionary = Audio.table.get("music", {})
	for c in cmds:
		if not c is Dictionary:
			p.append("events/%s: a command is not an object" % id)
			continue
		var cmd := str(c.get("cmd", ""))
		var where := "events/%s: %s" % [id, cmd]
		match cmd:
			"dialogue":
				if not FileAccess.file_exists("res://data/dialogue/%s.json" % c.get("id", "")):
					p.append("%s '%s' not in data/dialogue" % [where, c.get("id", "")])
			"cutscene":
				if not FileAccess.file_exists("res://data/cutscenes/%s.json" % c.get("id", "")):
					p.append("%s '%s' not in data/cutscenes" % [where, c.get("id", "")])
			"give_item", "take_item":
				if str(c.get("item", "")) != "gold" and GameState.item(str(c.get("item", ""))).is_empty():
					p.append("%s: item '%s' unknown" % [where, c.get("item", "")])
			"sfx":
				if not sfx.has(str(c.get("id", ""))):
					p.append("%s '%s' not in data/audio.json sfx" % [where, c.get("id", "")])
			"music":
				if not music.has(str(c.get("id", ""))):
					p.append("%s '%s' not in data/audio.json music" % [where, c.get("id", "")])
			"travel":
				var r := str(c.get("room", ""))
				if r == "@world_map":
					pass
				elif not room_text.has(r):
					p.append("%s: room '%s' not in rooms/" % [where, r])
				elif str(c.get("spawn", "start")) != "start" and not ('spawn_name = "%s"' % c.get("spawn", "")) in str(room_text[r]):
					p.append("%s: room %s has no spawn '%s'" % [where, r, c.get("spawn", "")])
			"combat":
				var g := str(c.get("group", ""))
				if g == "" or not room_text.values().any(func(t): return ('group = "%s"' % g) in str(t)):
					p.append("%s: group '%s' is on no unit in any room" % [where, g])
			"choice":
				for o in c.get("options", []):
					_check_event_commands(id, o.get("commands", []) if o is Dictionary else [], room_text, p)
			"if":
				_check_event_commands(id, c.get("then", []), room_text, p)
				_check_event_commands(id, c.get("else", []), room_text, p)
			"quest_start", "quest_advance", "quest_complete", "quest_fail":
				var qd: Dictionary = GameState.quest_files.get(str(c.get("quest", "")), {})
				if qd.is_empty():
					p.append("%s: quest '%s' not in data/quests" % [where, c.get("quest", "")])
				elif str(c.get("stage", "")) != "" and QuestBook.stage_index(qd, str(c["stage"])) < 0:
					p.append("%s: quest %s has no stage '%s'" % [where, c.get("quest", ""), c["stage"]])
			"text", "set_flag", "add_flag", "give_gold", "heal_party", "wait", "fade_out", "fade_in", "end_adventure":
				pass
			_:
				p.append("events/%s: unknown command '%s'" % [id, cmd])


## Conditions (dialogue "if"/"advantage_if", cutscene "when", unit "confront") that read a flag nothing sets (warn).
static func _check_condition_flags(room_ids: Array) -> void:
	var set_names := {}
	var prefixes: Array = BUILTIN_PREFIXES.duplicate()
	for rid in room_ids:
		set_names["%s_cleared" % rid] = true
	var conds: Array = []   # [where, condition]
	for path in _files_under("res://data"):
		if path.ends_with(".json"):
			_collect_flags(GameState.load_json(path), path.trim_prefix("res://data/"), set_names, conds)
	var setter := RegEx.create_from_string("(?:set|add)_flag\\(\\s*\"([A-Za-z0-9_]+)\"(\\s*\\+)?")
	var flag_key := RegEx.create_from_string("flags\\[\"([A-Za-z0-9_]+)\"\\]\\s*=[^=]")
	for dir in ["res://scripts", "res://autoload"]:
		for path in _files_under(dir):
			if not path.ends_with(".gd"):
				continue
			var src := FileAccess.get_file_as_string(path)
			for m in setter.search_all(src):
				if m.get_string(2) != "":
					prefixes.append(m.get_string(1))
				else:
					set_names[m.get_string(1)] = true
			for m in flag_key.search_all(src):
				set_names[m.get_string(1)] = true
	var ident := RegEx.create_from_string("[A-Za-z_][A-Za-z0-9_]*")
	var seen := {}
	for c in conds:
		var cond := str(c[1])
		if cond.begins_with("\"") or cond.is_valid_float():
			continue
		for m in ident.search_all(cond):
			var n := m.get_string()
			if n in ["and", "or", "not", "true", "false"] or n in BUILTIN_NAMES or set_names.has(n):
				continue
			if prefixes.any(func(pre): return n.begins_with(str(pre))):
				continue
			var key := "%s|%s" % [c[0], n]
			if not seen.has(key):
				seen[key] = true
				warnings.append("%s: condition reads flag '%s', which nothing sets" % [c[0], n])


static func _collect_flags(v, where: String, set_names: Dictionary, conds: Array) -> void:
	if v is Array:
		for x in v:
			_collect_flags(x, where, set_names, conds)
	elif v is Dictionary:
		for k in v:
			var x = v[k]
			match str(k):
				"set", "add", "flags":
					if x is Dictionary:
						for fk in x:
							set_names[str(fk)] = true
				"flag", "once_flag", "set_flag":
					if x is String:
						set_names[x] = true
				"watch_flags":
					if x is Array:
						for fk in x:
							set_names[str(fk)] = true
				"cond":
					if x is String and where.begins_with("events"):
						conds.append([where.trim_suffix(".json"), x])
				"done_if", "start_if", "fail_if":
					if x is String and x != "":
						conds.append([where.trim_suffix(".json"), x])
				"if", "advantage_if", "when", "confront":
					if x is String and where.begins_with("dialogue") or x is String and where.begins_with("cutscenes") or x is String and where.begins_with("events") or x is String and str(k) == "confront":
						conds.append([where.trim_suffix(".json"), x])
			_collect_flags(x, where, set_names, conds)


static func _files_under(dir: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		if not f.ends_with(".import") and not f.ends_with(".uid") and not f.begins_with("."):
			out.append(dir + "/" + f)
	for sub in d.get_directories():
		out.append_array(_files_under(dir + "/" + sub))
	return out
