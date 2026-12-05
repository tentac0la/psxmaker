@tool
class_name SystemPack
## System packs (docs/system_format.md "Packs"): a custom-ruleset system plus, optionally, the adventures that
## use it and their rooms, dialogue, quests, cutscenes and pack-specific assets, as a folder and a .zip with a
## pack.json manifest (licence, credit, versions, dependencies, file hashes).
## Editor-safe: only GameData/FileAccess, no autoloads (Story > Systems and the --pack-* CLI flags both use it).

const PACK_FORMAT := 1
const SYSTEM_FORMAT := 3        # the newest system.json format this build reads (docs/system_format.md)
const MANIFEST := "pack.json"
## Shared tables a pack adds entries to (the pack carries a fragment with only its own keys).
const MERGE_TABLES := ["data/adventures.json", "data/quests.json", "data/campaigns.json"]
const ASSET_EXT := ["png", "jpg", "jpeg", "webp", "svg", "ogg", "wav", "mp3", "glb", "gltf", "bin", "obj", "ttf", "otf"]
const TEXT_EXT := ["json", "tscn", "tres", "md", "txt"]
const REQUIRED := ["id", "name", "version", "format_min", "engine_min", "author", "licence", "credit"]
const POLICIES := ["skip", "overwrite", "rename"]


# --- small helpers ------------------------------------------------------------------------------------

static func _abs(p: String) -> String:
	return ProjectSettings.globalize_path(p) if p.begins_with("res://") or p.begins_with("user://") else p


static func _join(root: String, rel: String) -> String:
	return root + rel if root.ends_with("/") else root + "/" + rel


## Every file under dir (recursively), as full paths. Skips Godot's .import/.uid sidecars.
static func walk(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	var da := DirAccess.open(dir)
	if da == null:
		return out
	for f in da.get_files():
		if f.get_extension() in ["import", "uid"]:
			continue
		out.append(_join(dir, f))
	for d in da.get_directories():
		out.append_array(walk(_join(dir, d)))
	return out


static func remove_tree(dir: String) -> void:
	var da := DirAccess.open(dir)
	if da == null:
		return
	for d in da.get_directories():
		remove_tree(_join(dir, d))
	for f in da.get_files():
		DirAccess.remove_absolute(_abs(_join(dir, f)))
	DirAccess.remove_absolute(_abs(dir))


static func sha256(bytes: PackedByteArray) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(bytes)
	return h.finish().hex_encode()


static func write_bytes(path: String, bytes: PackedByteArray) -> bool:
	DirAccess.make_dir_recursive_absolute(_abs(path.get_base_dir()))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(bytes)
	f.close()
	return true


static func json_bytes(d: Dictionary) -> PackedByteArray:
	return (JSON.stringify(AssetImporter._intify(d), "\t", false) + "\n").to_utf8_buffer()


## "1.10.2" vs "1.9": -1, 0, 1 by numeric parts.
static func version_cmp(a: String, b: String) -> int:
	var pa := a.split(".")
	var pb := b.split(".")
	for i in maxi(pa.size(), pb.size()):
		var x := int(pa[i]) if i < pa.size() else 0
		var y := int(pb[i]) if i < pb.size() else 0
		if x != y:
			return -1 if x < y else 1
	return 0


static func engine_version() -> String:
	var v := Engine.get_version_info()
	return "%d.%d.%d" % [int(v["major"]), int(v["minor"]), int(v["patch"])]


## A pack path is relative, uses "/", and has no "..", "." or empty segments and no drive letters.
static func unsafe_path(rel: String) -> String:
	if rel == "" or rel.begins_with("/") or rel.contains("\\") or rel.contains(":"):
		return "absolute or malformed path '%s'" % rel
	for seg in rel.split("/"):
		if seg == ".." or seg == "." or seg == "":
			return "path '%s' leaves the pack (zip-slip)" % rel
	return ""


## Where a pack file may go: its own system folder, dialogue/cutscene files, the merge tables, rooms, assets.
static func disallowed(rel: String, id: String) -> String:
	var ext := rel.get_extension().to_lower()
	var depth := rel.split("/").size()
	if rel.begins_with("data/systems/"):
		return "" if rel.begins_with("data/systems/%s/" % id) and ext == "json" else "'%s': a pack may only bring its own system folder data/systems/%s/ (json)" % [rel, id]
	if rel.begins_with("data/dialogue/") or rel.begins_with("data/cutscenes/"):
		return "" if depth == 3 and ext == "json" else "'%s': dialogue/cutscenes are single .json files" % rel
	if rel in MERGE_TABLES:
		return ""
	if rel.begins_with("rooms/"):
		return "" if depth == 2 and ext == "tscn" else "'%s': rooms are single .tscn files" % rel
	if rel.begins_with("art/") or rel.begins_with("audio/"):
		return "" if ext in ASSET_EXT else "'%s': not an asset type (%s)" % [rel, ", ".join(ASSET_EXT)]
	return "'%s': outside data/systems, data/dialogue, data/cutscenes, rooms, art and audio" % rel


# --- id rewriting -----------------------------------------------------------------------------------------

## map: {old: new}. A "prefix" rename (the system id) rewrites the id itself and every "<old>_..." token;
## "exact" renames (other pack items that clashed) rewrite only the whole token. Tokens are bounded by
## non-word characters, so "24xx_data" does not touch "24xx_derelict_data".
static func rewrite_text(text: String, prefix: Dictionary, exact: Dictionary = {}) -> String:
	for old in prefix:
		text = RegEx.create_from_string("(?<![A-Za-z0-9_])%s(?![A-Za-z0-9])" % str(old)).sub(text, str(prefix[old]), true)
	for old in exact:
		text = RegEx.create_from_string("(?<![A-Za-z0-9_])%s(?![A-Za-z0-9_])" % str(old)).sub(text, str(exact[old]), true)
	return text


static func rewrite_bytes(rel: String, bytes: PackedByteArray, prefix: Dictionary, exact: Dictionary) -> PackedByteArray:
	if prefix.is_empty() and exact.is_empty() or not rel.get_extension().to_lower() in TEXT_EXT:
		return bytes
	return rewrite_text(bytes.get_string_from_utf8(), prefix, exact).to_utf8_buffer()


## Duplicate data/systems/<from> as <to>, renaming "<from>_" prefixes across its files (Story > Systems > Copy).
static func copy_system(from: String, to: String) -> String:
	var src := "res://data/systems/" + from
	var dst := "res://data/systems/" + to
	if not FileAccess.file_exists(src + "/system.json"):
		return "no system '%s'" % from
	if DirAccess.dir_exists_absolute(_abs(dst)):
		return "'%s' already exists" % to
	for p in walk(src):
		var rel := p.trim_prefix(src + "/")
		var out_rel := rewrite_text(rel, {from: to})
		write_bytes(dst + "/" + out_rel, rewrite_bytes(rel, FileAccess.get_file_as_bytes(p), {from: to}, {}))
	return ""


# --- export -----------------------------------------------------------------------------------------------

## What a pack of system `sid` would hold. opts: adventures, rooms, dialogue, story (quests + cutscenes), assets (bools).
## Returns {files: {rel: res path}, merge: {table rel: {key: value}}, adventures, warnings, depends}.
static func collect(sid: String, opts: Dictionary) -> Dictionary:
	var files := {}
	var merge := {}
	var warnings: Array = []
	for p in walk("res://data/systems/" + sid):
		if p.get_extension() == "json":
			files[p.trim_prefix("res://")] = p
	var advs := GameData.table("adventures")
	var mine: Array = []
	if opts.get("adventures", false):
		for aid in advs:
			var ad = advs[aid]
			if ad is Dictionary and str(ad.get("ruleset", "")) == "custom" and str(ad.get("system", "")) == sid:
				mine.append(str(aid))
				if not merge.has("data/adventures.json"):
					merge["data/adventures.json"] = {}
				merge["data/adventures.json"][str(aid)] = ad
	# campaigns whose every chapter is one of the pack's adventures travel with them
	var camps := campaigns_for(mine, GameData.table("campaigns"))
	if not camps.is_empty():
		merge["data/campaigns.json"] = camps
	# rooms the adventures list
	var room_ids: Array = []
	for aid in mine:
		var ad: Dictionary = advs[aid]
		var rl: Array = [str(ad.get("room", ""))]
		rl.append_array(ad.get("rooms", []))
		for r in rl:
			if str(r) != "" and not str(r) in room_ids:
				room_ids.append(str(r))
	var texts: Array = []   # scanned for dialogue/cutscene/quest references
	for aid in mine:
		texts.append(JSON.stringify(advs[aid]))
	for r in room_ids:
		var rp := "res://rooms/%s.tscn" % r
		if not FileAccess.file_exists(rp):
			warnings.append("adventure room '%s' has no rooms/%s.tscn" % [r, r])
			continue
		texts.append(FileAccess.get_file_as_string(rp))
		if opts.get("rooms", false):
			files["rooms/%s.tscn" % r] = rp
	# dialogue and cutscenes: every quoted token naming one, to a fixed point (they name each other)
	var dlg_ids := GameData.file_ids("res://data/dialogue", "json")
	var cut_ids := GameData.file_ids("res://data/cutscenes", "json")
	var tok := RegEx.create_from_string("\"([A-Za-z0-9_]+)\"")
	var seen := {}
	var i := 0
	while i < texts.size():
		for m in tok.search_all(str(texts[i])):
			var t := m.get_string(1)
			if seen.has(t):
				continue
			if t in dlg_ids and opts.get("dialogue", false):
				seen[t] = true
				files["data/dialogue/%s.json" % t] = "res://data/dialogue/%s.json" % t
				texts.append(FileAccess.get_file_as_string("res://data/dialogue/%s.json" % t))
			elif t in cut_ids and opts.get("story", false):
				seen[t] = true
				files["data/cutscenes/%s.json" % t] = "res://data/cutscenes/%s.json" % t
				texts.append(FileAccess.get_file_as_string("res://data/cutscenes/%s.json" % t))
		i += 1
	if opts.get("story", false):
		var all := "\n".join(texts)
		var quests := GameData.table("quests")
		for q in quests:
			if str(q).begins_with("_") or not quests[q] is Dictionary:
				continue
			var flag := str(quests[q].get("flag", ""))
			if _has_token(all, str(q)) or (flag != "" and _has_token(all, flag)):
				if not merge.has("data/quests.json"):
					merge["data/quests.json"] = {}
				merge["data/quests.json"][str(q)] = quests[q]
	# assets the rooms load: pack-specific ones (named after the system, an adventure or a room) are exported,
	# the rest are taken as core and listed in a warning rather than guessed at
	var core: Array = []
	var own_words: Array = [sid]
	own_words.append_array(mine)
	own_words.append_array(room_ids)
	var res_re := RegEx.create_from_string("res://((?:art|audio)/[^\"\\s]+)")
	for r in room_ids:
		var rp := "res://rooms/%s.tscn" % r
		if not FileAccess.file_exists(rp):
			continue
		for m in res_re.search_all(FileAccess.get_file_as_string(rp)):
			var rel := m.get_string(1)
			if files.has(rel) or rel in core:
				continue
			if opts.get("assets", false) and own_words.any(func(w): return _has_token(rel, str(w))) and FileAccess.file_exists("res://" + rel):
				files[rel] = "res://" + rel
			else:
				core.append(rel)
	if not core.is_empty() and opts.get("rooms", false):
		warnings.append("%d asset(s) the rooms load are taken as core and not exported (the importer must have them): %s"
			% [core.size(), ", ".join(core.slice(0, 12)) + (" ..." if core.size() > 12 else "")])
	var owned: Array = mine.duplicate()
	for rel in files:
		owned.append(str(rel).get_file().get_basename())
	for t in merge.get("data/quests.json", {}):
		owned.append(str(t))
	return {"files": files, "merge": merge, "adventures": mine, "campaigns": camps.keys(), "warnings": warnings,
		"depends": find_depends(sid, files, merge, owned)}


## The campaigns (from table `camps`) whose chapters all play adventures in `advs`: a pack can carry them whole.
static func campaigns_for(advs: Array, camps: Dictionary) -> Dictionary:
	var out := {}
	for cid in camps:
		var c = camps[cid]
		if str(cid).begins_with("_") or not c is Dictionary:
			continue
		var chs: Array = Campaign.chapters(c)
		if not chs.is_empty() and chs.all(func(ch): return str(ch.get("adventure", "")) in advs):
			out[str(cid)] = c
	return out


static func _has_token(text: String, t: String) -> bool:
	return RegEx.create_from_string("(?<![A-Za-z0-9_])%s(?![A-Za-z0-9_])" % t).search(text) != null


## Other systems/rulesets whose ids the pack names ("<other>_..." tokens or a "ruleset"/"system" value).
static func find_depends(sid: String, files: Dictionary, merge: Dictionary, owned: Array) -> Array:
	var known := {}
	for s in RulesetCustom.system_ids():
		if s != sid:
			known[s] = "system"
	var rd := DirAccess.open("res://data/rulesets")
	if rd:
		for r in rd.get_directories():
			if not r in ["custom", "dnd5e"]:   # always present (core)
				known[r] = "ruleset"
	var blob := ""
	for rel in files:
		if str(rel).get_extension() == "json":
			blob += FileAccess.get_file_as_string(str(files[rel])) + "\n"
	for t in merge:
		blob += JSON.stringify(merge[t]) + "\n"
	var hit := {}
	for m in RegEx.create_from_string("\"([A-Za-z0-9_]+)\"").search_all(blob):
		var t := m.get_string(1)
		if t == sid or t.begins_with(sid + "_") or t in owned:
			continue
		var best := ""
		for k in known:
			if (t == k or t.begins_with(str(k) + "_")) and str(k).length() > best.length():
				best = str(k)
		if best != "":
			hit[best] = true
	var out: Array = []
	var keys := hit.keys()
	keys.sort()
	for k in keys:
		var dep := {"id": str(k)}
		if known[k] == "system":
			dep["version"] = str(GameData.table("systems/%s/system" % k).get("meta", {}).get("version", ""))
		out.append(dep)
	return out


## Writes <out_dir>/<sid>/ (a folder) and <out_dir>/<sid>.zip. meta overrides the system's meta fields
## (version, licence, credit, author, source_url, name). Returns {ok, error, folder, zip, manifest, warnings}.
static func export_pack(sid: String, out_dir: String, opts: Dictionary, meta: Dictionary = {}) -> Dictionary:
	var sys_path := "res://data/systems/%s/system.json" % sid
	if not FileAccess.file_exists(sys_path):
		return {"ok": false, "error": "no system '%s'" % sid}
	var sys := GameData.table("systems/%s/system" % sid)
	var m: Dictionary = sys.get("meta", {}).duplicate()
	m.merge(meta, true)
	for k in ["licence", "credit"]:
		if str(m.get(k, "")).strip_edges() == "":
			return {"ok": false, "error": "refusing to export: the %s is empty (set meta.%s)" % [k, k]}
	var c := collect(sid, opts)
	var manifest := {"pack_format": PACK_FORMAT, "id": sid, "name": str(m.get("name", sid)), "version": str(m.get("version", "1.0")),
		"format_min": int(sys.get("format", 1)), "engine_min": "%d.%d" % [int(Engine.get_version_info()["major"]), int(Engine.get_version_info()["minor"])],
		"author": str(m.get("author", "")), "licence": str(m["licence"]), "credit": str(m["credit"]),
		"source_url": str(m.get("source_url", "")), "depends": c["depends"], "adventures": c["adventures"], "campaigns": c.get("campaigns", []), "files": []}
	var blobs := {}
	for rel in c["files"]:
		blobs[str(rel)] = FileAccess.get_file_as_bytes(str(c["files"][rel]))
	for t in c["merge"]:
		blobs[str(t)] = json_bytes(c["merge"][t])
	var rels := blobs.keys()
	rels.sort()
	for rel in rels:
		manifest["files"].append({"path": rel, "sha256": sha256(blobs[rel]), "size": (blobs[rel] as PackedByteArray).size()})
	var folder := _join(out_dir, sid)
	if FileAccess.file_exists(_join(folder, MANIFEST)):
		remove_tree(folder)   # only a previous export of this pack (it has a manifest) is replaced
	elif DirAccess.dir_exists_absolute(_abs(folder)) and not DirAccess.get_files_at(_abs(folder)).is_empty():
		return {"ok": false, "error": "%s exists and is not a pack folder" % folder}
	blobs[MANIFEST] = json_bytes(manifest)
	var zip_path := _join(out_dir, sid + ".zip")
	DirAccess.make_dir_recursive_absolute(_abs(out_dir))
	var zp := ZIPPacker.new()
	if zp.open(_abs(zip_path)) != OK:
		return {"ok": false, "error": "cannot write " + zip_path}
	for rel in blobs:
		if not write_bytes(_join(folder, rel), blobs[rel]):
			zp.close()
			return {"ok": false, "error": "cannot write " + _join(folder, rel)}
		zp.start_file(rel)
		zp.write_file(blobs[rel])
		zp.close_file()
	zp.close()
	return {"ok": true, "folder": folder, "zip": zip_path, "manifest": manifest, "warnings": c["warnings"]}


# --- import -----------------------------------------------------------------------------------------------

## Reads a pack folder or .zip: {ok, errors, manifest, files: {rel: bytes}}. Any unsafe entry rejects it.
static func read_pack(path: String) -> Dictionary:
	var raw := {}
	var errors: Array = []
	if path.get_extension().to_lower() == "zip":
		var zr := ZIPReader.new()
		if zr.open(_abs(path)) != OK:
			return {"ok": false, "errors": ["cannot open " + path]}
		for e in zr.get_files():
			if e.ends_with("/"):
				continue
			raw[e] = zr.read_file(e)
		zr.close()
	else:
		var root := path.trim_suffix("/" + MANIFEST) if path.ends_with(MANIFEST) else path
		if not DirAccess.dir_exists_absolute(_abs(root)):
			return {"ok": false, "errors": ["no such folder or zip: " + path]}
		for p in walk(root):
			raw[p.trim_prefix(root + "/")] = FileAccess.get_file_as_bytes(p)
	# the manifest may sit in one top folder (a zipped folder)
	var top := ""
	if not raw.has(MANIFEST):
		for e in raw:
			if str(e).ends_with("/" + MANIFEST) and str(e).count("/") == 1:
				top = str(e).get_slice("/", 0) + "/"
	var files := {}
	for e in raw:
		var why := unsafe_path(str(e))
		if why != "":
			errors.append(why)
			continue
		if top == "" or str(e).begins_with(top):
			files[str(e).trim_prefix(top)] = raw[e]
	if not files.has(MANIFEST):
		errors.append("no %s in the pack" % MANIFEST)
	if not errors.is_empty():
		return {"ok": false, "errors": errors}
	var m = JSON.parse_string((files[MANIFEST] as PackedByteArray).get_string_from_utf8())
	if not m is Dictionary:
		return {"ok": false, "errors": ["pack.json is not a JSON object"]}
	files.erase(MANIFEST)
	return {"ok": true, "errors": [], "manifest": m, "files": files}


## Is dependency `dep` ({id, version?}) present: a system (data/systems, meta.version >= version) or a ruleset.
static func dep_problem(dep: Dictionary, dest_root := "res://") -> String:
	var id := str(dep.get("id", ""))
	var want := str(dep.get("version", ""))
	var sp := _join(dest_root, "data/systems/%s/system.json" % id)
	if FileAccess.file_exists(sp):
		var d = JSON.parse_string(FileAccess.get_file_as_string(sp))
		var have := str(d.get("meta", {}).get("version", "")) if d is Dictionary else ""
		if want != "" and version_cmp(have, want) < 0:
			return "needs %s %s, have %s" % [id, want, have]
		return ""
	if FileAccess.file_exists("res://data/rulesets/%s/ruleset.json" % id) or id in ["custom", "dnd5e"]:
		return ""
	return "needs '%s'%s, which is not installed" % [id, " " + want if want != "" else ""]


## Manifest checks: required fields (licence and credit too), versions, dependencies, file list and hashes.
static func check_pack(pack: Dictionary, dest_root := "res://") -> Array:
	var errs: Array = []
	var m: Dictionary = pack.get("manifest", {})
	var files: Dictionary = pack.get("files", {})
	if int(m.get("pack_format", 0)) < 1 or int(m.get("pack_format", 0)) > PACK_FORMAT:
		errs.append("pack_format %s is not supported (this build reads 1..%d)" % [m.get("pack_format", "?"), PACK_FORMAT])
	for k in REQUIRED:
		if str(m.get(k, "")).strip_edges() == "":
			errs.append("pack.json: '%s' is required" % k)
	var id := str(m.get("id", ""))
	if id != "" and AssetImporter.slug(id) != id:
		errs.append("pack.json: id '%s' must be lower-case letters, digits and _" % id)
	if int(m.get("format_min", 0)) > SYSTEM_FORMAT:
		errs.append("needs system format %s; this build reads up to %d" % [m.get("format_min"), SYSTEM_FORMAT])
	if str(m.get("engine_min", "")) != "" and version_cmp(engine_version(), str(m.get("engine_min"))) < 0:
		errs.append("needs engine %s; this is %s" % [m.get("engine_min"), engine_version()])
	for dep in m.get("depends", []):
		var dd: Dictionary = dep if dep is Dictionary else {"id": str(dep)}
		var why := dep_problem(dd, dest_root)
		if why != "":
			errs.append("dependency: " + why)
	var listed := {}
	for fe in m.get("files", []):
		if not fe is Dictionary:
			errs.append("pack.json: files entries must be objects")
			continue
		var rel := str(fe.get("path", ""))
		listed[rel] = true
		var why := unsafe_path(rel)
		if why == "":
			why = disallowed(rel, id)
		if why != "":
			errs.append(why)
		elif not files.has(rel):
			errs.append("'%s' is listed but missing" % rel)
		elif sha256(files[rel]) != str(fe.get("sha256", "")):
			errs.append("'%s': hash does not match the manifest" % rel)
		elif rel.ends_with(".tscn") and (files[rel] as PackedByteArray).get_string_from_utf8().contains("type=\"GDScript\""):
			errs.append("'%s': rooms may not embed scripts" % rel)
	for rel in files:
		if not listed.has(rel):
			errs.append("'%s' is in the pack but not in pack.json" % rel)
	if id != "" and not files.has("data/systems/%s/system.json" % id):
		errs.append("the pack has no data/systems/%s/system.json" % id)
	return errs


## The write plan: every file (and merge-table key) with its action. policy: skip | overwrite | rename.
## rename: the pack's id becomes new_id if the system exists (all "<id>_" prefixes and references follow), and
## any other item that still clashes gets "<new_id>_" put in front of its id. Identical files are "same" (no write).
## Returns {ok, errors, id, prefix, exact, entries: [{path, action, conflict, key?}], conflicts}.
static func plan(pack: Dictionary, policy: String, new_id := "", dest_root := "res://") -> Dictionary:
	var m: Dictionary = pack["manifest"]
	var id := str(m["id"])
	var prefix := {}
	var exact := {}
	if policy == "rename" and DirAccess.dir_exists_absolute(_abs(_join(dest_root, "data/systems/" + id))):
		var nid := new_id if new_id != "" else id + "_2"
		if AssetImporter.slug(nid) != nid:
			return {"ok": false, "errors": ["new id '%s' must be lower-case letters, digits and _" % nid]}
		if DirAccess.dir_exists_absolute(_abs(_join(dest_root, "data/systems/" + nid))):
			return {"ok": false, "errors": ["new id '%s' is taken too" % nid]}
		prefix[id] = nid
	var final_id := str(prefix.get(id, id))
	var out := {}
	for _pass in 4:
		out = _entries(pack, prefix, exact, dest_root)
		if policy != "rename":
			break
		var more := false
		for e in out["entries"]:
			if e["conflict"]:
				var old := str(e["src"]) if e.has("key") else str(e["src"]).get_file().get_basename()
				if not exact.has(old) and not prefix.has(old):
					exact[old] = final_id + "_" + old
					more = true
		if not more:
			break
	var conflicts := 0
	for e in out["entries"]:
		if e["conflict"]:
			conflicts += 1
			e["action"] = "overwrite" if policy == "overwrite" else "skip"
	return {"ok": true, "errors": [], "id": final_id, "prefix": prefix, "exact": exact, "entries": out["entries"],
		"conflicts": conflicts, "data": out["data"]}


static func _entries(pack: Dictionary, prefix: Dictionary, exact: Dictionary, dest_root: String) -> Dictionary:
	var entries: Array = []
	var data := {}   # dest rel -> bytes (files) or {key: value} (merge tables)
	var rels: Array = pack["files"].keys()
	rels.sort()
	for rel in rels:
		var src := str(rel)
		var bytes: PackedByteArray = rewrite_bytes(src, pack["files"][rel], prefix, exact)
		if src in MERGE_TABLES:
			var frag = JSON.parse_string(bytes.get_string_from_utf8())
			var have := GameData_table_at(dest_root, src)
			data[src] = {}
			if frag is Dictionary:
				for k in frag:
					var nk := rewrite_text(str(k), prefix, exact)
					data[src][nk] = frag[k]
					var st := "new"
					if have.has(nk):
						st = "same" if JSON.stringify(have[nk]) == JSON.stringify(frag[k]) else "conflict"
					entries.append({"path": src, "key": nk, "src": str(k), "action": "write" if st == "new" else st, "conflict": st == "conflict"})
			continue
		var dest := rewrite_text(src, prefix, exact)
		if dest.ends_with(".tscn") and dest != src:   # a renamed copy of a room: let Godot give it a new uid
			bytes = RegEx.create_from_string("(\\[gd_scene[^\\]]*?) uid=\"[^\"]*\"").sub(bytes.get_string_from_utf8(), "$1").to_utf8_buffer()
		data[dest] = bytes
		var dp := _join(dest_root, dest)
		var st2 := "new"
		if FileAccess.file_exists(dp):
			st2 = "same" if FileAccess.get_file_as_bytes(dp) == bytes else "conflict"
		entries.append({"path": dest, "src": src, "action": "write" if st2 == "new" else st2, "conflict": st2 == "conflict"})
	return {"entries": entries, "data": data}


static func GameData_table_at(dest_root: String, rel: String) -> Dictionary:
	var p := _join(dest_root, rel)
	if not FileAccess.file_exists(p):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(p))
	return d if d is Dictionary else {}


## Writes a plan. Returns {written: [dest rel], tables: {rel: text before (or "" if new)}} for undo/cleanup.
static func apply(pl: Dictionary, dest_root := "res://") -> Dictionary:
	var written: Array = []
	var tables := {}
	var add := {}
	for e in pl["entries"]:
		if not e["action"] in ["write", "overwrite"]:
			continue
		var rel := str(e["path"])
		if unsafe_path(rel) != "" or disallowed(rel, str(pl["id"])) != "":
			continue   # checked already; never write outside the allowed folders
		if e.has("key"):
			if not add.has(rel):
				add[rel] = {}
			add[rel][e["key"]] = pl["data"][rel][e["key"]]
		elif write_bytes(_join(dest_root, rel), pl["data"][rel]):
			written.append(rel)
	for rel in add:
		var p := _join(dest_root, str(rel))
		tables[rel] = FileAccess.get_file_as_string(p) if FileAccess.file_exists(p) else ""
		var t := GameData_table_at(dest_root, str(rel))
		for k in add[rel]:
			t[k] = add[rel][k]
		write_bytes(p, json_bytes(t))
		written.append(rel)
	return {"written": written, "tables": tables}


## Undo an apply(): delete written files (empty system folder too), restore merge tables.
static func undo(res: Dictionary, dest_root := "res://") -> void:
	for rel in res.get("written", []):
		if not res["tables"].has(rel):
			DirAccess.remove_absolute(_abs(_join(dest_root, str(rel))))
			var dir := _join(dest_root, str(rel).get_base_dir())
			if str(rel).begins_with("data/systems/") and DirAccess.get_files_at(_abs(dir)).is_empty():
				DirAccess.remove_absolute(_abs(dir))
	for rel in res.get("tables", {}):
		var before := str(res["tables"][rel])
		if before == "":
			DirAccess.remove_absolute(_abs(_join(dest_root, str(rel))))
		else:
			write_bytes(_join(dest_root, str(rel)), before.to_utf8_buffer())


## One-line-per-entry summary for dialogs and the CLI.
static func describe(pl: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for e in pl["entries"]:
		var what := str(e["path"]) + ((" [%s]" % e["key"]) if e.has("key") else "")
		var from := str(e.get("src", ""))
		var renamed := from != "" and from != str(e.get("key", e["path"]))
		out.append("%-9s %s%s%s" % [str(e["action"]), what, "  (conflict)" if e["conflict"] else "", ("  <- " + from) if renamed else ""])
	return out
