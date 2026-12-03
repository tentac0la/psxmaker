@tool
class_name AssetImporter
extends RefCounted
## Asset intake: a downloaded pack in import/<pack>/ -> converted files, registered in data/*.json,
## credited in data/assets.json. Pure GDScript (no Python). Used by the PSX Room panel's Import tab
## and from a terminal:
##     godot --headless --path . --script res://tools/import_assets.gd [-- --pack NAME] [--dry-run]
##
## Every pack needs import/<pack>/pack.json:
##   {"source": "https://...", "authors": ["Name"], "license": "CC-BY-SA 3.0",
##    optional: "prefix": "forest", "kinds": {"ui/*.png": "icons", "junk/*": "skip"},
##    "tile_size": 32, "icon_size": 32, "names": {"weapons.png": ["sword", "axe"]},
##    "sfx": {"impact_03.ogg": "hit"}, "music": {"battle.ogg": "combat"}, "psx_audio": true,
##    "psx_colors": true, "prop_grid": {"chests.png": 32}, "prop_gap": 1, "prop_min_pixels": 40}
## Missing pack.json -> a template is written (pre-filled from credits/readme files) and the pack waits.
##
## What files become (auto-sorted by folder/file name, then by size/length; "kinds" overrides):
##   character (LPC sheet, 832 px wide)  -> art/sprites/<id>.png + data/sprites.json
##   icons     (icon/item)               -> art/icons/<id>.png + data/icons.json
##   tiles     (tile/terrain/wall/floor) -> art/textures/<id>/<n>.png (Paint tab)
##   props     (object/prop/furniture)   -> art/props/<id>/<n>.png + data/props.json (Props tab)
##   music / sfx                         -> audio/music|sfx/ + data/audio.json
##   models    (.glb / .gltf / .obj)     -> art/models/<id>/ + data/props.json (style "model")
## ffmpeg (optional) converts FLAC, long WAV music, and psx_audio sound effects.

const FRAME := 64
const AUDIO := ["ogg", "wav", "mp3", "flac"]
const MUSIC_SECONDS := 15.0
## Universal LPC sheet rows: name -> [first row, rows, frames]
const LPC_ROWS := {"spellcast": [0, 4, 7], "thrust": [4, 4, 8], "walk": [8, 4, 9], "slash": [12, 4, 6],
	"shoot": [16, 4, 13], "hurt": [20, 1, 6], "idle": [22, 4, 2]}
const ANIM_META := {"idle": [2, true, 0], "walk": [10, true, 1], "slash": [12, false, 0], "spellcast": [10, false, 0],
	"shoot": [16, false, 0], "thrust": [12, false, 0], "hurt": [10, false, 0]}
const ORDER := ["idle", "walk", "slash", "spellcast", "shoot", "thrust", "hurt"]
const LICENSE_GUESSES := ["CC-BY-SA 4.0", "CC-BY-SA 3.0", "CC-BY 4.0", "CC-BY 3.0", "OGA-BY 3.0", "GPL 3.0", "GPL 2.0", "CC0"]

var project := ""   # absolute project folder
var dry := false
var lines: PackedStringArray = []
var manifest: Dictionary
var sprites: Dictionary
var audio: Dictionary
var props: Dictionary
var icons: Dictionary
var _prev_props: Dictionary = {}
var _pack := ""   # folder name of the pack being imported
var _ffmpeg := -1   # -1 unknown, 0 no, 1 yes


func _init(project_dir := "", dry_run := false) -> void:
	project = project_dir if project_dir != "" else ProjectSettings.globalize_path("res://")
	dry = dry_run
	manifest = _load("data/assets.json", {})
	if not manifest.has("_doc"):
		manifest["_doc"] = "Imported asset packs (tools/asset_importer.gd): who made them and under what license. files maps each project file to its source file in the pack. Shown on the Credits screen; the data check fails on an imported file with no pack entry."
	if not manifest.has("packs"):
		manifest["packs"] = {}
	sprites = _load("data/sprites.json", {})
	audio = _load("data/audio.json", {"sfx": {}, "music": {}})
	props = _load("data/props.json", {"_doc": "Props (tools/asset_importer.gd): upright pixel objects you place in rooms from the PSX Room panel. solid: blocks movement and line of sight. Edit names/solid freely; re-import keeps your edits."})
	icons = _load("data/icons.json", {"_doc": "Icon sheets (tools/asset_importer.gd). Items use \"icon\": \"<sheet>:<name or index>\"."})


## Import every pack folder in import/ (or just `only`). Returns the log text.
func run(only := "") -> String:
	var root := project.path_join("import")
	var packs: Array = []
	if only != "":
		packs.append(root.path_join(only))
	else:
		var d := DirAccess.open(root)
		if d:
			for sub in d.get_directories():
				packs.append(root.path_join(sub))
		packs.sort()
	if packs.is_empty():
		_say("Nothing in import/. Make import/<pack name>/, put the downloaded files in it, and run again.")
		return "\n".join(lines)
	var done := 0
	for p in packs:
		if run_pack(p):
			done += 1
	save()
	if done > 0 and not Engine.is_editor_hint():
		_say("Next: godot --headless --import --path .   (or just focus the editor)")
	return "\n".join(lines)


func run_pack(pack_dir: String) -> bool:
	var name := pack_dir.get_file()
	var meta_path := pack_dir.path_join("pack.json")
	if not FileAccess.file_exists(meta_path):
		var g := guess_credits(pack_dir)
		var tmpl := {"source": g["url"], "authors": [], "license": g["license"],
			"_found": g["files"] if not g["files"].is_empty() else "no credits file found: check the download page"}
		if not dry:
			_write_json(meta_path, tmpl)
		_say("[%s] wrote %s: fill in authors (and check license/source), then run again." % [name, meta_path])
		return false
	var meta: Dictionary = _read_json(meta_path, {})
	if meta.get("authors", []).is_empty() or str(meta.get("license", "")) == "":
		_say("[%s] pack.json needs \"authors\" and \"license\" before import." % name)
		return false
	var prefix := slug(str(meta.get("prefix", name)))
	var files := {}
	var counts := {}
	_pack = AssetImporter.slug(name)
	var rels := _walk(pack_dir, "")
	rels.sort()
	var model_files := {}   # textures/buffers that models load: copied with the model, not imported on their own
	for rel in rels:
		if rel.get_extension().to_lower() in ["glb", "gltf", "obj"]:
			for dep in model_dependencies(pack_dir.path_join(rel)):
				model_files[(rel.get_base_dir().path_join(dep) if rel.get_base_dir() != "" else dep).simplify_path()] = true
	for rel in rels:
		var base: String = rel.get_file()
		if base in ["pack.json", ".gdignore"] or base.ends_with(".import") or base.ends_with(".uid") or model_files.has(rel.simplify_path()):
			continue
		var path := pack_dir.path_join(rel)
		var kind := classify(rel, path, meta)
		counts[kind] = int(counts.get(kind, 0)) + 1
		var stem := slug(base.get_basename())
		var fid := stem if stem.begins_with(prefix) else prefix + "_" + stem
		var made: Array = []
		match kind:
			"character": made = do_character(path, rel, fid, meta)
			"icons": made = do_icons(path, rel, fid, meta)
			"tiles": made = do_tiles(path, rel, fid, meta)
			"props":
				_prev_props = {}
				for k in props.keys():
					if props[k] is Dictionary and str(k).begins_with(fid + "_"):
						_prev_props[k] = props[k]
						props.erase(k)
				made = do_props(path, rel, fid, meta)
			"music", "sfx": made = do_audio(path, rel, fid, meta, kind)
			"models": made = do_model(path, rel, fid, meta)
			"unknown": _say("[%s] ? %s: can't tell what this is; set what's in it, or add it to \"kinds\" in pack.json" % [name, rel])
		for res in made:
			files[res] = rel
	var old: Dictionary = manifest["packs"].get(name, {}).get("files", {})
	for res in old:   # files this pack no longer produces
		if not files.has(res) and not dry:
			var stale := project.path_join(str(res).trim_prefix("res://"))
			if FileAccess.file_exists(stale):
				DirAccess.remove_absolute(stale)
	manifest["packs"][name] = {"source": str(meta.get("source", "")), "authors": meta["authors"], "license": meta["license"],
		"imported": Time.get_date_string_from_system(), "files": files}
	var parts: Array = []
	var ks: Array = counts.keys()
	ks.sort()
	for k in ks:
		parts.append("%s: %d" % [k, counts[k]])
	_say("[%s] %s -> %d project files" % [name, ", ".join(parts), files.size()])
	return true


func save() -> void:
	if dry:
		_say("(dry run: nothing written)")
		return
	_write_json(project.path_join("data/assets.json"), manifest)
	_write_json(project.path_join("data/sprites.json"), sprites)
	_write_json(project.path_join("data/audio.json"), audio)
	_write_json(project.path_join("data/icons.json"), icons)
	_write_json(project.path_join("data/props.json"), props)


# --- Sorting ----------------------------------------------------------------------------

func classify(rel: String, path: String, meta: Dictionary) -> String:
	var low := rel.to_lower()
	var ext := low.get_extension()
	var kinds: Dictionary = meta.get("kinds", {})
	for pattern in kinds:
		var kind := str(kinds[pattern])
		if rel.match(pattern) or rel.get_file().match(pattern):
			if kind == "skip" or (kind == "models" and ext in ["glb", "gltf", "obj"]) \
					or ((kind in ["music", "sfx"]) == (ext in AUDIO) and (ext in AUDIO or ext == "png")):
				return kind   # a forced kind only applies to files it can use (not readmes)
	if ext in AUDIO:
		var rx := RegEx.create_from_string("(^|/)(music|bgm|songs?|tracks?|loops?)(/|$)")
		if rx.search(low):
			return "music"
		rx = RegEx.create_from_string("(^|/)(sfx|sounds?|effects?)(/|$)")
		if rx.search(low):
			return "sfx"
		return "music" if audio_seconds(path) >= MUSIC_SECONDS else "sfx"
	if ext in ["glb", "gltf", "obj"]:
		return "models"
	if ext != "png":
		return "skip"
	var img := Image.load_from_file(path)
	if img and img.get_width() == 13 * FRAME and img.get_height() % FRAME == 0 and img.get_height() >= 21 * FRAME:
		return "character"
	for pair in [["object|prop|furniture|interior|decor|clutter", "props"], ["icon|item", "icons"],
			["tile|terrain|texture|ground|wall|floor", "tiles"]]:
		if RegEx.create_from_string(pair[0]).search(low):
			return pair[1]
	return "unknown"


func audio_seconds(path: String) -> float:
	var s: AudioStream = null
	match path.get_extension().to_lower():
		"ogg": s = AudioStreamOggVorbis.load_from_file(path)
		"mp3": s = AudioStreamMP3.load_from_file(path)
		"wav": s = AudioStreamWAV.load_from_file(path)
	if s:
		return s.get_length()
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_length() / 24000.0 if f else 0.0   # rough guess (FLAC)


func guess_credits(pack_dir: String) -> Dictionary:
	var found: Array = []
	var text := ""
	for rel in _walk(pack_dir, ""):
		var low: String = rel.get_file().to_lower()
		for pre in ["credit", "licen", "readme", "attribution", "copying", "authors"]:
			if low.begins_with(pre):
				found.append(rel)
				text += FileAccess.get_file_as_string(pack_dir.path_join(rel)).left(4000) + "\n"
				break
	var flat := text.to_lower().replace("-", "").replace(" ", "")
	var lic := ""
	for m in LICENSE_GUESSES:
		if m.to_lower().replace("-", "").replace(" ", "") in flat:
			lic = m
			break
	var url := ""
	var hit := RegEx.create_from_string("https?://opengameart\\.org/\\S+").search(text)
	if hit:
		url = hit.get_string().rstrip(").,")
	return {"files": found, "license": lic, "url": url, "text": text}


# --- Kinds --------------------------------------------------------------------------------

func do_character(path: String, _rel: String, fid: String, _meta: Dictionary) -> Array:
	var src := Image.load_from_file(path)
	src.convert(Image.FORMAT_RGBA8)
	var rows_avail := src.get_height() / FRAME
	var parts: Array = []   # [anim, Image, rows, frames]
	for anim in ORDER:
		var r: Array = LPC_ROWS[anim]
		if r[0] + r[1] > rows_avail:
			continue
		var block := src.get_region(Rect2i(0, r[0] * FRAME, r[2] * FRAME, r[1] * FRAME))
		if block.is_invisible():
			continue
		parts.append([anim, block, r[1], r[2]])
	if not parts.any(func(p): return p[0] == "idle"):   # classic sheets: stand = first walk frame
		for p in parts:
			if p[0] == "walk":
				parts.push_front(["idle", p[1].get_region(Rect2i(0, 0, FRAME, 4 * FRAME)), 4, 1])
				break
	var total := 0
	for p in parts:
		total += int(p[2])
	var atlas := Image.create_empty(13 * FRAME, max(total, 1) * FRAME, false, Image.FORMAT_RGBA8)
	var entry := {"texture": "res://art/sprites/%s.png" % fid, "frame": [FRAME, FRAME], "anims": {}}
	var row := 0
	for p in parts:
		var b: Image = p[1]
		atlas.blit_rect(b, Rect2i(Vector2i.ZERO, b.get_size()), Vector2i(0, row * FRAME))
		var m: Array = ANIM_META[p[0]]
		entry["anims"][p[0]] = {"row": row, "dirs": p[2], "frames": p[3], "fps": m[0], "loop": m[1], "first": m[2]}
		row += int(p[2])
	var res := _save_png(atlas, "art/sprites/%s.png" % fid)
	sprites[fid] = entry
	_say("  sprite  %s  (%s)" % [fid, ", ".join(entry["anims"].keys())])
	return [res]


func do_icons(path: String, rel: String, fid: String, meta: Dictionary) -> Array:
	var size := int(meta.get("icon_size", 32))
	var img := Image.load_from_file(path)
	img.convert(Image.FORMAT_RGBA8)
	var names: Array = meta.get("names", {}).get(rel.get_file(), [])
	var cols := img.get_width() / size
	var index := {}
	for i in cols * (img.get_height() / size):
		var cell := img.get_region(Rect2i((i % cols) * size, (i / cols) * size, size, size))
		if cell.is_invisible():
			continue
		var key := slug(str(names[i])) if i < names.size() and str(names[i]) != "" else str(i)
		index[key] = i
	var res := "res://art/icons/%s.png" % fid
	if not dry:
		DirAccess.make_dir_recursive_absolute(project.path_join("art/icons"))
		DirAccess.copy_absolute(path, project.path_join("art/icons/%s.png" % fid))
	icons[fid] = {"texture": res, "size": [size, size], "columns": cols, "names": index}
	_say("  icons   %s  (%d icons, e.g. \"%s:%s\")" % [fid, index.size(), fid, index.keys()[0] if not index.is_empty() else "0"])
	return [res]


func do_tiles(path: String, rel: String, fid: String, meta: Dictionary) -> Array:
	var size := int(meta.get("tile_size", 32))
	var img := Image.load_from_file(path)
	img.convert(Image.FORMAT_RGBA8)
	var names: Array = meta.get("names", {}).get(rel.get_file(), [])
	var cols := img.get_width() / size
	var seen := {}
	var out: Array = []
	var partial := 0
	for i in cols * (img.get_height() / size):
		var cell := img.get_region(Rect2i((i % cols) * size, (i / cols) * size, size, size))
		if cell.is_invisible():
			continue
		if cell.detect_alpha() != Image.ALPHA_NONE:
			partial += 1   # see-through tiles (edges, decals) can't wrap a block
			continue
		if meta.get("psx_colors", false):
			for y in size:
				for x in size:
					var c := cell.get_pixel(x, y)
					cell.set_pixel(x, y, Color8((c.r8 >> 3) << 3, (c.g8 >> 3) << 3, (c.b8 >> 3) << 3, 255))
		var h := _hash(cell.get_data())
		if seen.has(h):
			continue
		seen[h] = true
		var nm := slug(str(names[i])) if i < names.size() and str(names[i]) != "" else "%03d" % i
		out.append(_save_png(cell, "art/textures/%s/%s.png" % [fid, nm]))
	_say("  tiles   %s  (%d textures, %d see-through skipped)" % [fid, out.size(), partial])
	return out


## Split a sheet into objects: groups of touching opaque pixels (gaps up to prop_gap bridged),
## or one per grid cell when "prop_grid" names this file.
func do_props(path: String, rel: String, fid: String, meta: Dictionary) -> Array:
	var img := Image.load_from_file(path)
	img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	var boxes: Array = []   # Rect2i
	var grid := int(meta.get("prop_grid", {}).get(rel.get_file(), 0))
	if grid > 0:
		var cols := w / grid
		for i in cols * (h / grid):
			var origin := Vector2i((i % cols) * grid, (i / cols) * grid)
			var used := img.get_region(Rect2i(origin, Vector2i(grid, grid))).get_used_rect()
			if used.size != Vector2i.ZERO:
				boxes.append(Rect2i(origin + used.position, used.size))
	else:
		var gap := int(meta.get("prop_gap", 1))
		var min_px := int(meta.get("prop_min_pixels", 40))
		var data := img.get_data()   # RGBA8: alpha at 4*i+3
		var seen := PackedByteArray()
		seen.resize(w * h)
		for start in w * h:
			if seen[start] or data[start * 4 + 3] <= 16:
				continue
			var stack := PackedInt32Array([start])
			seen[start] = 1
			var x1 := w
			var y1 := h
			var x2 := 0
			var y2 := 0
			var n := 0
			while not stack.is_empty():
				var idx: int = stack[stack.size() - 1]
				stack.remove_at(stack.size() - 1)
				n += 1
				var x := idx % w
				var y := idx / w
				x1 = mini(x1, x)
				y1 = mini(y1, y)
				x2 = maxi(x2, x)
				y2 = maxi(y2, y)
				for dy in range(-gap, gap + 1):
					for dx in range(-gap, gap + 1):
						var nx := x + dx
						var ny := y + dy
						if nx >= 0 and nx < w and ny >= 0 and ny < h:
							var ni := ny * w + nx
							if not seen[ni] and data[ni * 4 + 3] > 16:
								seen[ni] = 1
								stack.append(ni)
			if n >= min_px:
				boxes.append(Rect2i(x1, y1, x2 - x1 + 1, y2 - y1 + 1))
	boxes.sort_custom(func(a: Rect2i, b: Rect2i):
		var ra := a.position.y / 16
		var rb := b.position.y / 16
		if ra != rb:
			return ra < rb
		if a.position.x != b.position.x:
			return a.position.x < b.position.x
		return a.position.y < b.position.y)
	var names: Array = meta.get("names", {}).get(rel.get_file(), [])
	var sheet := slug(rel.get_file().get_basename())
	var out: Array = []
	for i in boxes.size():
		var named: bool = i < names.size() and str(names[i]) != ""
		var nm := slug(str(names[i])) if named else "%02d" % i
		var pid := fid + "_" + nm
		var crop := img.get_region(boxes[i])
		out.append(_save_png(crop, "art/props/%s/%s.png" % [fid, nm]))
		var old: Dictionary = _prev_props.get(pid, {})
		var guessed := guess_style(sheet + " " + nm, crop)
		props[pid] = {"texture": "res://art/props/%s/%s.png" % [fid, nm], "size": [crop.get_width(), crop.get_height()],
			"name": old.get("name", (nm if named else "%s %d" % [sheet, i + 1]).replace("_", " ")),
			"style": old.get("style", guessed),
			"top_px": old.get("top_px", (crop.get_height() - 12 if RegEx.create_from_string("bed|rug|table").search(sheet + nm) and false
				else guess_top(crop)) if guessed == "box" else 0),
			"solid": old.get("solid", crop.get_width() >= 20 and crop.get_height() >= 20 and guessed != "floor")}
	_say("  props   %s  (%d objects)" % [fid, out.size()])
	return out


## A 3D model becomes a prop with style "model". .gltf/.obj bring their neighbours (.bin, textures,
## .mtl) along. "model_scale" in pack.json resizes them (1 unit = 1 m; characters are 1.6 m).
func do_model(path: String, rel: String, fid: String, meta: Dictionary) -> Array:
	var out: Array = []
	var dir := path.get_base_dir()
	var files: Array = [path.get_file()] + model_dependencies(path)
	for f in files:   # one folder per pack, relative paths kept (Textures/colormap.png is shared)
		var rel_out := "art/models/%s/%s" % [_pack, f]
		if not dry:
			DirAccess.make_dir_recursive_absolute(project.path_join(rel_out).get_base_dir())
			DirAccess.copy_absolute(dir.path_join(f), project.path_join(rel_out))
		out.append("res://" + rel_out)
	var old: Dictionary = props.get(fid, {})
	props[fid] = {"model": "res://art/models/%s/%s" % [_pack, path.get_file()], "style": "model",
		"name": old.get("name", rel.get_file().get_basename().replace("_", " ").replace("-", " ")),
		"scale": old.get("scale", float(meta.get("model_scale", 1.0))), "solid": old.get("solid", true)}
	_say("  model   %s" % fid)
	return out


## Files a model loads from beside it (relative paths): .gltf/.glb buffers and textures, .obj's .mtl
## and the textures the .mtl names. Without these the model imports white.
static func model_dependencies(path: String) -> Array:
	var out: Array = []
	var ext := path.get_extension().to_lower()
	var j = null
	if ext == "gltf":
		j = JSON.parse_string(FileAccess.get_file_as_string(path))
	elif ext == "glb":
		var f := FileAccess.open(path, FileAccess.READ)
		if f and f.get_length() > 20:
			f.seek(12)
			var n := f.get_32()
			f.get_32()   # chunk type "JSON"
			j = JSON.parse_string(f.get_buffer(n).get_string_from_utf8())
	elif ext == "obj":
		for line in FileAccess.get_file_as_string(path).split("\n"):
			if line.begins_with("mtllib "):
				var mtl := line.substr(7).strip_edges()
				out.append(mtl)
				for ml in FileAccess.get_file_as_string(path.get_base_dir().path_join(mtl)).split("\n"):
					var t := ml.strip_edges()
					if t.begins_with("map_"):
						out.append(t.split(" ")[-1])
	if j is Dictionary:
		for key in ["images", "buffers"]:
			for item in j.get(key, []):
				var uri := str(item.get("uri", ""))
				if uri != "" and not uri.begins_with("data:"):
					out.append(uri.uri_decode())
	return out.filter(func(r): return FileAccess.file_exists(path.get_base_dir().path_join(r)))


## How a prop should turn with the camera (PSXProp): round/thin things face the camera,
## flat things lie down, everything else becomes a box.
static func guess_style(words: String, img: Image) -> String:
	var low := words.to_lower()
	if RegEx.create_from_string("rug|carpet|mat\\b|puddle|shadow|stain|blood").search(low):
		return "floor"
	if RegEx.create_from_string("barrel|bucket|cup|light|torch|candle|lamp|plant|pot\\b|bottle|tree|bush|flower|crystal|statue").search(low):
		return "billboard"
	if RegEx.create_from_string("table|chest|crate|shelf|shelves|cabinet|bed\\b|counter|desk|drawer|dresser|wardrobe|bookcase|box").search(low):
		return "box"   # only plainly boxy furniture folds well; chairs, signs etc. stay flat
	return "billboard"


## LPC 3/4 view: find the row where the lid ends and the front begins (the biggest brightness
## step between two mostly-filled rows in the top 70%). Adjust per prop with top_px.
static func guess_top(img: Image) -> int:
	var w := img.get_width()
	var h := img.get_height()
	var lum: Array = []
	var cover: Array = []
	for y in h:
		var sum := 0.0
		var n := 0
		for x in w:
			var c := img.get_pixel(x, y)
			if c.a > 0.06:
				sum += c.r * 0.3 + c.g * 0.59 + c.b * 0.11
				n += 1
		lum.append(sum / n if n > 0 else -1.0)
		cover.append(float(n) / w)
	var best := 0.0
	var at := 0
	for y in range(2, int(h * 0.7)):
		if lum[y - 1] < 0.0 or lum[y] < 0.0 or cover[y] < 0.6:
			continue
		var d: float = absf(lum[y] - lum[y - 1])
		if d > best:
			best = d
			at = y
	return at


func do_audio(path: String, rel: String, fid: String, meta: Dictionary, kind: String) -> Array:
	var ext := path.get_extension().to_lower()
	var target := str(meta.get(kind, {}).get(rel.get_file(), fid))
	var args: Array = []
	if ext == "flac" or (kind == "music" and ext == "wav"):
		args = ["-c:a", "libvorbis", "-q:a", "4"]
		ext = "ogg"
	elif kind == "sfx" and meta.get("psx_audio", false):
		args = ["-ac", "1", "-ar", "22050", "-c:a", "pcm_s16le"]
		ext = "wav"
	if not args.is_empty() and not _has_ffmpeg():
		if path.get_extension().to_lower() == "flac":
			_say("  ! %s: FLAC needs ffmpeg to convert (install it from ffmpeg.org). Skipped." % rel)
			return []
		args = []   # copy as-is
		ext = path.get_extension().to_lower()
	var rel_out := "audio/%s/%s.%s" % [kind, fid, ext]
	var dest := project.path_join(rel_out)
	if not dry:
		DirAccess.make_dir_recursive_absolute(dest.get_base_dir())
		if args.is_empty():
			DirAccess.copy_absolute(path, dest)
		elif not (FileAccess.file_exists(dest) and FileAccess.get_modified_time(dest) >= FileAccess.get_modified_time(path)):
			OS.execute("ffmpeg", ["-loglevel", "error", "-y", "-i", path] + args + [dest])
	var table: Dictionary = audio.get(kind, {})
	audio[kind] = table
	var entry := {}
	var prev: Dictionary = table.get(target, {})
	for k in prev:
		if k != "synth" and k != "file":
			entry[k] = prev[k]
	entry["file"] = "res://" + rel_out
	if kind == "music" and not entry.has("loop"):
		entry["loop"] = true
	table[target] = entry
	_say("  %-6s  %s%s" % [kind, target, "  (replaces placeholder)" if target != fid else ""])
	return ["res://" + rel_out]


# --- Helpers ------------------------------------------------------------------------------

static func slug(s: String) -> String:
	var out := RegEx.create_from_string("[^a-z0-9]+").sub(s.to_lower(), "_", true).strip_edges()
	while out.begins_with("_"):
		out = out.substr(1)
	while out.ends_with("_"):
		out = out.left(-1)
	return out if out != "" else "x"


func _has_ffmpeg() -> bool:
	if _ffmpeg == -1:
		_ffmpeg = 1 if OS.execute("ffmpeg", ["-version"]) == 0 else 0
	return _ffmpeg == 1


func _save_png(img: Image, rel_out: String) -> String:
	if not dry:
		var dest := project.path_join(rel_out)
		DirAccess.make_dir_recursive_absolute(dest.get_base_dir())
		var old := Image.load_from_file(dest) if FileAccess.file_exists(dest) else null
		if old:
			old.convert(Image.FORMAT_RGBA8)
		if old == null or old.get_size() != img.get_size() or old.get_data() != img.get_data():
			img.save_png(dest)   # unchanged pixels: leave the file alone (no git churn)
	return "res://" + rel_out


func _hash(data: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	ctx.update(data)
	return ctx.finish().hex_encode()


func _walk(root: String, sub: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(root.path_join(sub))
	if d == null:
		return out
	for f in d.get_files():
		out.append(sub.path_join(f) if sub != "" else f)
	for s in d.get_directories():
		out.append_array(_walk(root, sub.path_join(s) if sub != "" else s))
	return out


func _load(rel: String, default: Dictionary) -> Dictionary:
	return _read_json(project.path_join(rel), default)


static func _read_json(path: String, default: Dictionary) -> Dictionary:
	if not FileAccess.file_exists(path):
		return default
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else default


static func _write_json(path: String, data: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(_intify(data), "\t", false) + "\n")
	f.close()


## JSON numbers come back as floats; write whole ones as ints so files don't churn ("64", not "64.0").
static func _intify(v: Variant) -> Variant:
	if v is float and v == floorf(v) and absf(v) < 1e15:
		return int(v)
	if v is Dictionary:
		var d := {}
		for k in v:
			d[k] = _intify(v[k])
		return d
	if v is Array:
		return v.map(func(x): return _intify(x))
	return v


func _say(line: String) -> void:
	lines.append(line)
	print(line)
