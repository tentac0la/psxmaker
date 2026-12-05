class_name DataValidator
## Cross-checks every data file. Returns a list of human-readable problems ([] = all good).
## Runs at startup in debug builds (printed to Output), from F1 -> Validate data,
## and in the smoke test. Add a check here whenever you add a new kind of reference.

const DIALOGUE_EVENTS := ["start_combat", "open_shop", "camp", "clash", "open_door", "disarm_trap", "spring_trap", "cutscene", "recruit", "party_select", "allies", "dismiss_allies", "heal_party", "chapter", "travel", "end_adventure"]
const SLOTS := ["weapon", "ranged", "shield", "armor", "accessory", "consumable", "key"]


static func validate() -> Array:
	var p: Array = []
	var ab: Dictionary = GameState.abilities_db
	var st: Dictionary = GameState.statuses_db
	var it: Dictionary = GameState.items_db
	var un: Dictionary = GameState.units_db
	var sp: Dictionary = GameState.sprites_db
	var surf: Dictionary = GameState.surfaces_db.get("types", {})
	var inter: Dictionary = GameState.interactables_db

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
	# classes
	for c in GameState.classes_db:
		if c.begins_with("_"):
			continue
		for lvl in GameState.classes_db[c].get("levels", {}):
			var f: Dictionary = GameState.classes_db[c]["levels"][lvl]
			var feats: Array = [f] + f.get("choose", [])
			for x in feats:
				for a in x.get("abilities", []):
					need_ability.call(a, "class %s level %s" % [c, lvl])
				for s in x.get("passives", []):
					need_status.call(s, "class %s level %s" % [c, lvl])
		for slot in GameState.classes_db[c].get("equipment", {}):
			var iid := str(GameState.classes_db[c]["equipment"][slot])
			if not GameState.items_db.has(iid):
				p.append("class %s: starting %s '%s' is not an item" % [c, slot, iid])
			elif str(GameState.items_db[iid].get("slot", "")) != str(slot):
				p.append("class %s: '%s' goes in the %s slot, not %s" % [c, iid, GameState.items_db[iid].get("slot", ""), slot])
	for c in GameState.spell_lists_db:
		if str(c).begins_with("_"):
			continue
		if not GameState.classes_db.has(c):
			p.append("spell_lists.json: '%s' is not a class" % c)
		for spl in GameState.spell_lists_db[c]:
			need_ability.call(spl, "spell_lists %s" % c)
	# pools: every ability's pool must be granted by some class
	var pools := {}
	for c in GameState.classes_db:
		if not c.begins_with("_"):
			for pl in GameState.classes_db[c].get("pools", {}):
				pools[pl] = true
	for aid in GameState.abilities_db:
		var abd = GameState.abilities_db[aid]
		if abd is Dictionary:
			if abd.has("pool") and not pools.has(str(abd["pool"])):
				p.append("ability %s: pool '%s' isn't given by any class (classes.json pools)" % [aid, abd["pool"]])
			if abd.has("requires_status"):
				need_status.call(str(abd["requires_status"]), "ability %s requires_status" % aid)
	for sid in GameState.statuses_db:
		var sd = GameState.statuses_db[sid]
		if sd is Dictionary:
			for g in sd.get("grants", []):
				need_ability.call(g, "status %s grants" % sid)
	# feats, backgrounds, deities
	for fid in GameState.feats_db:
		if fid.begins_with("_"):
			continue
		for a in GameState.feats_db[fid].get("abilities", []):
			need_ability.call(a, "feat " + fid)
		for s in GameState.feats_db[fid].get("passives", []):
			need_status.call(s, "feat " + fid)
	for bid in GameState.backgrounds_db:
		if bid.begins_with("_"):
			continue
		var b: Dictionary = GameState.backgrounds_db[bid]
		if not GameState.feats_db.has(str(b.get("feat", ""))):
			p.append("background %s: feat '%s' not in feats.json" % [bid, b.get("feat", "")])
		for bst in b.get("abilities", []):
			if not bst in Unit.STATS:
				p.append("background %s: '%s' is not a stat" % [bid, bst])
		for sk in b.get("skills", []):
			if not Rules.data.get("skills", {}).has(sk):
				p.append("background %s: unknown skill '%s'" % [bid, sk])
	for uid in GameState.units_db:
		var ud = GameState.units_db[uid]
		if ud is Dictionary:
			for f in ud.get("feats", []):
				if not GameState.feats_db.has(str(f)):
					p.append("unit %s: feat '%s' not in feats.json" % [uid, f])
			if ud.has("deity") and not GameState.deities_db.has(str(ud["deity"])):
				p.append("unit %s: deity '%s' not in deities.json" % [uid, ud["deity"]])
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
		if d.has("class") and not GameState.classes_db.has(str(d["class"])):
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
	# surface reactions
	for a in GameState.surfaces_db.get("reactions", {}):
		for b in GameState.surfaces_db["reactions"][a]:
			for x in [a, b, GameState.surfaces_db["reactions"][a][b]]:
				if not surf.has(str(x)):
					p.append("surface reaction %s+%s: unknown surface '%s'" % [a, b, x])
	# dialogue files
	for f in GameData.file_ids("res://data/dialogue", "json"):
		var dd := GameState.load_json("res://data/dialogue/%s.json" % f)
		var nodes: Dictionary = dd.get("nodes", {})
		if not nodes.has(str(dd.get("start", ""))):
			p.append("dialogue %s: start node '%s' missing" % [f, dd.get("start", "")])
		for n in nodes:
			var node: Dictionary = nodes[n]
			var targets: Array = [node.get("next", ""), node.get("else", "")]
			for ch in node.get("choices", []):
				targets.append_array([ch.get("next", ""), ch.get("success", ""), ch.get("failure", "")])
				if ch.has("check") and str(ch["check"].get("skill", "")) not in Rules.data.get("skills", {}) \
						and str(ch["check"].get("skill", "")) not in Unit.STATS and not str(ch["check"].get("skill", "")).begins_with("save_"):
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
				if not GameState.units_db.has(str(aid)):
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
			if not listed.has(f):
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
	var advs: Dictionary = GameState.load_json("res://data/adventures.json")
	for aid in advs:
		if str(aid).begins_with("_") or not advs[aid] is Dictionary:
			continue
		var ad: Dictionary = advs[aid]
		if not ResourceLoader.exists("res://rooms/%s.tscn" % str(ad.get("room", ""))):
			p.append("adventures.json %s: start room '%s' doesn't exist" % [aid, ad.get("room", "")])
		for adv_room in ad.get("rooms", []):
			if not ResourceLoader.exists("res://rooms/%s.tscn" % str(adv_room)):
				p.append("adventures.json %s: room '%s' doesn't exist" % [aid, adv_room])
		for cid in ad.get("companions", []) + ad.get("roster", []):
			if not GameState.units_db.has(str(cid)):
				p.append("adventures.json %s: companion '%s' not in units.json" % [aid, cid])
		for adv_item in ad.get("inventory", {}):
			if not GameState.items_db.has(str(adv_item)):
				p.append("adventures.json %s: unknown item '%s'" % [aid, adv_item])
	for cid in start.get("companions", []) + start.get("roster", []):
		if not GameState.units_db.has(str(cid)):
			p.append("start.json: companion '%s' not in units.json" % cid)
	if not FileAccess.file_exists("res://rooms/%s.tscn" % start.get("room", "room_a")):
		p.append("start.json: room '%s' has no rooms/%s.tscn" % [start.get("room", ""), start.get("room", "")])
	var pids := Portraits.known_ids()
	for f in GameData.file_ids("res://data/dialogue/", "json"):
		var dd: Dictionary = GameState.load_json("res://data/dialogue/%s.json" % f)
		for nid in dd.get("nodes", {}):
			var nd: Dictionary = dd["nodes"][nid]
			var ev: Dictionary = nd.get("event", {})
			if ev.get("type", "") == "travel" and not FileAccess.file_exists("res://rooms/%s.tscn" % ev.get("room", "")):
				p.append("dialogue %s/%s: travel to unknown room '%s'" % [f, nid, ev.get("room", "")])
			var specs: Array = [str(nd.get("portrait", ""))]
			if nd.get("stage", {}) is Dictionary:
				specs += nd.get("stage", {}).values().map(func(v): return str(v))
			for psp in specs:
				if psp != "" and not psp.begins_with("#") and not psp.split(":")[0] in pids:
					p.append("dialogue %s/%s: portrait '%s' unknown (add art/portraits/%s/ or an entry in data/portraits.json)" % [f, nid, psp, psp.split(":")[0]])
				elif ":" in psp and not Portraits.expressions(psp.split(":")[0]).has(psp.split(":")[1]) and DirAccess.dir_exists_absolute(Portraits.DIR + psp.split(":")[0]):
					p.append("dialogue %s/%s: no %s.png in art/portraits/%s/" % [f, nid, psp.split(":")[1], psp.split(":")[0]])
	# quests
	for q in GameState.quests_db:
		if not q.begins_with("_") and str(GameState.quests_db[q].get("flag", "")) == "":
			p.append("quest %s: no flag" % q)
	# cutscenes
	for f in GameData.file_ids("res://data/cutscenes", "json"):
		var cs := GameState.load_json("res://data/cutscenes/%s.json" % f)
		for step in cs.get("steps", []):
			if step.has("say") and not FileAccess.file_exists("res://data/dialogue/%s.json" % step["say"]):
				p.append("cutscene %s: dialogue '%s' missing" % [f, step["say"]])
	return p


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
