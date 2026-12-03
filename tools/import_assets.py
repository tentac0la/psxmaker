#!/usr/bin/env python3
"""Asset intake: drop a downloaded pack in import/<pack>/ and run this. It sorts the files,
converts them to the project's formats, registers them in data/*.json, and records credits.

Usage (from the project root):
    python3 tools/import_assets.py                 # every pack in import/
    python3 tools/import_assets.py --pack forest   # one pack
    python3 tools/import_assets.py --dry-run       # show what would happen

Every pack needs import/<pack>/pack.json with who made it and under what license:
    {
      "source":  "https://opengameart.org/content/...",
      "authors": ["Name", "Name"],
      "license": "CC-BY-SA 3.0",
      // optional:
      "prefix": "forest",                      // id prefix (default: pack folder name)
      "kinds": {"ui/*.png": "icons", "loops/*": "music", "junk/*": "skip"},   // override auto-sorting
      "tile_size": 32, "icon_size": 32,        // grid sizes (default 32)
      "names": {"weapons.png": ["sword", "axe", "bow"]},   // icon / tile names in grid order
      "sfx": {"impact_03.ogg": "hit"},         // register a sound under an existing id (replaces the synth)
      "music": {"battle_loop.ogg": "combat"},  // same for music ids (explore, combat, camp, victory)
      "psx_audio": true,                       // sfx -> 22 kHz mono (smaller, crunchier)
      "psx_colors": true,                      // reduce tile textures to 15-bit colour
      "prop_grid": {"chests.png": 32}          // props packed edge to edge: cut on a grid instead
    }
If pack.json is missing, a template is written (pre-filled from any CREDITS/LICENSE file found)
and the pack is skipped until you fill it in. The game's data check fails on any imported file
without an author and license, so nothing ships uncredited.

What each file becomes (auto-sorted by folder name, then by size/length):
    LPC character sheet (832 px wide, 64 px frames) -> art/sprites/<id>.png + data/sprites.json   (use as "sprite": "<id>")
    icon grid  (path mentions icon/item)            -> art/icons/<id>.png    + data/icons.json     (use as "icon": "<id>:<name>")
    tileset    (path mentions tile/terrain/texture) -> art/textures/<id>/<n>.png  (PSXBlock "texture" in the room editor)
    props      (path mentions object/prop/furniture/interior) -> art/props/<id>/<n>.png + data/props.json
               (each separate object on the sheet becomes one prop; place them from the PSX Room panel)
    music      (folder music/bgm/song, or >= 15 s)  -> audio/music/<id>.<ext> + data/audio.json "music"
    sfx        (anything shorter)                   -> audio/sfx/<id>.<ext>   + data/audio.json "sfx"
Credits: data/assets.json (shown on the Credits screen). Run `godot --headless --import --path .` after.
"""
import argparse, datetime, fnmatch, glob, hashlib, json, os, re, shutil, subprocess, sys

try:
    from PIL import Image
except ImportError:
    sys.exit("needs Pillow: pip install pillow")

FRAME = 64
AUDIO = (".ogg", ".wav", ".mp3", ".flac")
CREDIT_FILES = ("credits", "license", "licence", "readme", "attribution", "copying")
MUSIC_SECONDS = 15.0
# Universal LPC sheet rows (13 x 64 px wide): name -> (first row, rows, frames)
LPC_ROWS = {"spellcast": (0, 4, 7), "thrust": (4, 4, 8), "walk": (8, 4, 9), "slash": (12, 4, 6),
            "shoot": (16, 4, 13), "hurt": (20, 1, 6), "idle": (22, 4, 2)}   # idle only on extended sheets
ANIM_META = {"idle": (2, True, 0), "walk": (10, True, 1), "slash": (12, False, 0), "spellcast": (10, False, 0),
             "shoot": (16, False, 0), "thrust": (12, False, 0), "hurt": (10, False, 0)}
ORDER = ["idle", "walk", "slash", "spellcast", "shoot", "thrust", "hurt"]


def slug(s):
    return re.sub(r"[^a-z0-9]+", "_", s.lower()).strip("_") or "x"


def load_json(path, default):
    if os.path.exists(path):
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    return default


def save_json(path, data):
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, indent="\t", ensure_ascii=False)
        f.write("\n")


def audio_seconds(path):
    try:
        out = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", path],
                             capture_output=True, text=True, timeout=20).stdout.strip()
        return float(out)
    except Exception:
        return os.path.getsize(path) / 24000.0   # rough guess for compressed audio


def guess_credits(pack_dir):
    """Collect text from credit-ish files so the template is mostly filled in."""
    found = []
    for root, _, files in os.walk(pack_dir):
        for fn in files:
            if fn.lower().startswith(CREDIT_FILES) and fn.lower().endswith((".txt", ".md", ".csv", "")):
                try:
                    found.append((os.path.relpath(os.path.join(root, fn), pack_dir),
                                  open(os.path.join(root, fn), encoding="utf-8", errors="replace").read(4000)))
                except OSError:
                    pass
    text = "\n".join(t for _, t in found)
    lic = next((m for m in ["CC-BY-SA 4.0", "CC-BY-SA 3.0", "CC-BY 4.0", "CC-BY 3.0", "OGA-BY 3.0", "GPL 3.0", "GPL 2.0", "CC0"]
                if m.replace("-", "").replace(" ", "").lower() in text.replace("-", "").replace(" ", "").lower()), "")
    urls = re.findall(r"https?://opengameart\.org/\S+", text)
    return found, lic, (urls[0].rstrip(").,") if urls else "")


def classify(rel, path, rules):
    low = rel.lower()
    ext = os.path.splitext(low)[1]
    for pattern, kind in rules.get("kinds", {}).items():
        if fnmatch.fnmatch(rel, pattern) or fnmatch.fnmatch(os.path.basename(rel), pattern):
            if kind == "skip" or (kind in ("music", "sfx")) == (ext in AUDIO) and (ext in AUDIO or ext == ".png"):
                return kind   # a forced kind only applies to files it can use (not readmes)
    if ext in AUDIO:
        if re.search(r"(^|/)(music|bgm|songs?|tracks?|loops?)(/|$)", low):
            return "music"
        if re.search(r"(^|/)(sfx|sounds?|effects?)(/|$)", low):
            return "sfx"
        return "music" if audio_seconds(path) >= MUSIC_SECONDS else "sfx"
    if ext != ".png":
        return "skip"
    w, h = Image.open(path).size
    if w == 13 * FRAME and h % FRAME == 0 and h >= 21 * FRAME:
        return "character"
    if re.search(r"object|prop|furniture|interior|decor|clutter", low):
        return "props"
    if re.search(r"icon|item", low):
        return "icons"
    if re.search(r"tile|terrain|texture|ground|wall|floor", low):
        return "tiles"
    return "unknown"


def grid_cells(img, size):
    cols, rows = img.width // size, img.height // size
    for r in range(rows):
        for c in range(cols):
            yield r * cols + c, img.crop((c * size, r * size, (c + 1) * size, (r + 1) * size))


def empty(cell):
    return cell.getchannel("A").getextrema()[1] == 0


class Importer:
    def __init__(self, project, dry):
        self.p = project
        self.dry = dry
        self.manifest = load_json(f"{project}/data/assets.json", {})
        self.manifest.setdefault("_doc", "Imported asset packs (tools/import_assets.py): who made them and under what license. "
                                 "files maps each project file to its source file in the pack. Shown on the Credits screen; "
                                 "the data check fails on an imported file with no pack entry.")
        self.manifest.setdefault("packs", {})
        self.sprites = load_json(f"{project}/data/sprites.json", {})
        self.audio = load_json(f"{project}/data/audio.json", {"sfx": {}, "music": {}})
        self.props = load_json(f"{project}/data/props.json", {"_doc": "Props (tools/import_assets.py): upright pixel objects you place in rooms "
                                "from the PSX Room panel. solid: blocks movement and line of sight. Edit names/solid freely; re-import keeps your edits."})
        self.icons = load_json(f"{project}/data/icons.json", {"_doc": "Icon sheets (tools/import_assets.py). Items use \"icon\": \"<sheet>:<name or index>\"."})

    def out(self, rel_res, write):
        """rel_res like 'art/icons/x.png'; write(path) does the work. Returns res:// path."""
        path = os.path.join(self.p, rel_res)
        if not self.dry:
            os.makedirs(os.path.dirname(path), exist_ok=True)
            write(path)
        return "res://" + rel_res

    def run_pack(self, pack_dir):
        name = os.path.basename(os.path.normpath(pack_dir))
        meta_path = os.path.join(pack_dir, "pack.json")
        if not os.path.exists(meta_path):
            found, lic, url = guess_credits(pack_dir)
            tmpl = {"source": url, "authors": [], "license": lic,
                    "_found": [f for f, _ in found] or "no credits file found: check the download page"}
            if not self.dry:
                save_json(meta_path, tmpl)
            print(f"[{name}] wrote {meta_path}: fill in authors (and check license/source), then re-run.")
            return False
        meta = load_json(meta_path, {})
        if not meta.get("authors") or not meta.get("license"):
            print(f"[{name}] pack.json needs \"authors\" and \"license\" before import.")
            return False
        prefix = slug(meta.get("prefix", name))
        files = {}
        counts = {}
        for path in sorted(glob.glob(os.path.join(pack_dir, "**", "*"), recursive=True)):
            if not os.path.isfile(path) or os.path.basename(path) in ("pack.json", ".gdignore") or path.endswith((".import", ".uid")):
                continue
            rel = os.path.relpath(path, pack_dir).replace(os.sep, "/")
            kind = classify(rel, path, meta)
            counts[kind] = counts.get(kind, 0) + 1
            stem = slug(os.path.splitext(rel)[0].split("/")[-1])
            fid = f"{prefix}_{stem}" if not stem.startswith(prefix) else stem
            fn = getattr(self, "do_" + kind, None)
            if fn is None:
                if kind == "unknown":
                    print(f"[{name}] ? {rel}: can't tell what this is; add it to \"kinds\" in pack.json")
                continue
            if kind == "props":
                self._prev_props = {k: self.props.pop(k) for k in [k for k, v in self.props.items()
                                    if isinstance(v, dict) and k.startswith(fid + "_")]}   # re-slice; edits kept by id
            for res in fn(path, rel, fid, meta):
                files[res] = rel
        old = self.manifest["packs"].get(name, {}).get("files", {})
        for res in set(old) - set(files):   # files this pack no longer produces
            stale = os.path.join(self.p, res.replace("res://", ""))
            if os.path.exists(stale) and not self.dry:
                os.remove(stale)
        self.manifest["packs"][name] = {
            "source": meta.get("source", ""), "authors": meta["authors"], "license": meta["license"],
            "imported": datetime.date.today().isoformat(), "files": files}
        print(f"[{name}] " + ", ".join(f"{k}: {v}" for k, v in sorted(counts.items())) + f" -> {len(files)} project files")
        return True

    # --- kinds ---------------------------------------------------------------------

    def do_character(self, path, rel, fid, meta):
        src = Image.open(path).convert("RGBA")
        rows_avail = src.height // FRAME
        parts = []
        for anim in ORDER:
            r0, nrows, frames = LPC_ROWS[anim]
            if r0 + nrows > rows_avail:
                continue
            block = src.crop((0, r0 * FRAME, frames * FRAME, (r0 + nrows) * FRAME))
            if empty(block):
                continue
            parts.append((anim, block, nrows, frames))
        if not any(a == "idle" for a, *_ in parts):   # classic sheets: stand = first walk frame
            walk = next((b for a, b, *_ in parts if a == "walk"), None)
            if walk is not None:
                parts.insert(0, ("idle", walk.crop((0, 0, FRAME, 4 * FRAME)), 4, 1))
        atlas = Image.new("RGBA", (13 * FRAME, sum(p[2] for p in parts) * FRAME), (0, 0, 0, 0))
        entry = {"texture": f"res://art/sprites/{fid}.png", "frame": [FRAME, FRAME], "anims": {}}
        row = 0
        for anim, block, nrows, frames in parts:
            atlas.paste(block, (0, row * FRAME))
            fps, loop, first = ANIM_META[anim]
            entry["anims"][anim] = {"row": row, "dirs": nrows, "frames": frames, "fps": fps, "loop": loop, "first": first}
            row += nrows
        res = self.out(f"art/sprites/{fid}.png", lambda p: atlas.save(p))
        self.sprites[fid] = entry
        print(f"  sprite  {fid}  ({', '.join(entry['anims'])})")
        return [res]

    def do_icons(self, path, rel, fid, meta):
        size = int(meta.get("icon_size", 32))
        img = Image.open(path).convert("RGBA")
        names = meta.get("names", {}).get(os.path.basename(rel), [])
        cols = img.width // size
        index = {}
        for i, cell in grid_cells(img, size):
            if empty(cell):
                continue
            key = slug(names[i]) if i < len(names) and names[i] else str(i)
            index[key] = i
        res = self.out(f"art/icons/{fid}.png", lambda p: shutil.copyfile(path, p))
        self.icons[fid] = {"texture": res, "size": [size, size], "columns": cols, "names": index}
        print(f"  icons   {fid}  ({len(index)} icons, e.g. \"{fid}:{next(iter(index), '0')}\")")
        return [res]

    def do_tiles(self, path, rel, fid, meta):
        size = int(meta.get("tile_size", 32))
        img = Image.open(path).convert("RGBA")
        names = meta.get("names", {}).get(os.path.basename(rel), [])
        seen, out, partial = set(), [], 0
        for i, cell in grid_cells(img, size):
            if empty(cell):
                continue
            if cell.getchannel("A").getextrema()[0] < 255:
                partial += 1   # see-through tiles (edges, decals) can't wrap a block
                continue
            if meta.get("psx_colors"):
                cell = cell.point(lambda v: (v >> 3) << 3)
            h = hashlib.md5(cell.tobytes()).hexdigest()
            if h in seen:
                continue
            seen.add(h)
            nm = slug(names[i]) if i < len(names) and names[i] else f"{i:03d}"
            out.append(self.out(f"art/textures/{fid}/{nm}.png", lambda p, c=cell: c.save(p)))
        print(f"  tiles   {fid}  ({len(out)} textures, {partial} see-through skipped)")
        return out

    def do_props(self, path, rel, fid, meta):
        """Split a sheet into objects: groups of touching opaque pixels (gaps up to 'prop_gap' px are bridged)."""
        img = Image.open(path).convert("RGBA")
        w, h = img.size
        alpha = img.getchannel("A").load()
        gap = int(meta.get("prop_gap", 1))
        solid_pix = [[alpha[x, y] > 16 for x in range(w)] for y in range(h)]
        seen = [[False] * w for _ in range(h)]
        boxes = []
        for y0 in range(h):
            for x0 in range(w):
                if not solid_pix[y0][x0] or seen[y0][x0]:
                    continue
                stack, x1, y1, x2, y2, n = [(x0, y0)], x0, y0, x0, y0, 0
                seen[y0][x0] = True
                while stack:
                    x, y = stack.pop()
                    n += 1
                    x1, y1, x2, y2 = min(x1, x), min(y1, y), max(x2, x), max(y2, y)
                    for dy in range(-gap, gap + 1):
                        for dx in range(-gap, gap + 1):
                            nx, ny = x + dx, y + dy
                            if 0 <= nx < w and 0 <= ny < h and solid_pix[ny][nx] and not seen[ny][nx]:
                                seen[ny][nx] = True
                                stack.append((nx, ny))
                if n >= int(meta.get("prop_min_pixels", 40)):
                    boxes.append((x1, y1, x2 + 1, y2 + 1))
        grid = int(meta.get("prop_grid", {}).get(os.path.basename(rel), 0))
        if grid:   # objects packed edge to edge: one per grid cell, trimmed
            boxes = []
            cols = w // grid
            for i, cell in grid_cells(img, grid):
                bb = cell.getchannel("A").point(lambda v: 255 if v > 16 else 0).getbbox()
                if bb:
                    cx, cy = (i % cols) * grid, (i // cols) * grid
                    boxes.append((cx + bb[0], cy + bb[1], cx + bb[2], cy + bb[3]))
        boxes.sort(key=lambda b: (b[1] // 16, b[0]))   # reading order
        names = meta.get("names", {}).get(os.path.basename(rel), [])
        out = []
        for i, b in enumerate(boxes):
            nm = slug(names[i]) if i < len(names) and names[i] else f"{i:02d}"
            pid = f"{fid}_{nm}"
            crop = img.crop(b)
            res = self.out(f"art/props/{fid}/{nm}.png", lambda p, c=crop: c.save(p))
            old = getattr(self, "_prev_props", {}).get(pid, {})
            pw, ph = crop.size
            self.props[pid] = {"texture": res, "size": [pw, ph],
                               "name": old.get("name", (slug(names[i]) if i < len(names) and names[i] else
                                                        f"{slug(os.path.splitext(os.path.basename(rel))[0])} {i + 1}").replace("_", " ")),
                               "solid": old.get("solid", pw >= 20 and ph >= 20)}
            out.append(res)
        print(f"  props   {fid}  ({len(out)} objects)")
        return out

    def _audio(self, path, rel, fid, meta, kind):
        ext = os.path.splitext(path)[1].lower()
        target = meta.get(kind, {}).get(os.path.basename(rel), fid)
        # Godot can't import FLAC, and long WAV music is huge: convert those to OGG.
        # psx_audio: sound effects become 22 kHz mono WAV.
        args = None
        if ext == ".flac" or (kind == "music" and ext == ".wav"):
            ext, args = ".ogg", ["-c:a", "libvorbis", "-q:a", "4"]
        elif kind == "sfx" and meta.get("psx_audio"):
            ext, args = ".wav", ["-ac", "1", "-ar", "22050", "-c:a", "pcm_s16le"]
        def write(p):
            if args is not None and os.path.exists(p) and os.path.getmtime(p) >= os.path.getmtime(path):
                return   # already converted; re-encoding would only churn the file in git
            if args is None:
                shutil.copyfile(path, p)
            else:
                subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", path] + args + [p], check=True)
        res = self.out(f"audio/{kind}/{fid}{ext}", write)
        table = self.audio.setdefault(kind, {})
        entry = {k: v for k, v in table.get(target, {}).items() if k not in ("synth", "file")}
        entry["file"] = res
        if kind == "music":
            entry.setdefault("loop", True)
        table[target] = entry
        print(f"  {kind:6}  {target}" + ("  (replaces placeholder)" if target != fid else ""))
        return [res]

    def do_music(self, path, rel, fid, meta):
        return self._audio(path, rel, fid, meta, "music")

    def do_sfx(self, path, rel, fid, meta):
        return self._audio(path, rel, fid, meta, "sfx")

    def save(self):
        if self.dry:
            print("(dry run: nothing written)")
            return
        save_json(f"{self.p}/data/assets.json", self.manifest)
        save_json(f"{self.p}/data/sprites.json", self.sprites)
        save_json(f"{self.p}/data/audio.json", self.audio)
        save_json(f"{self.p}/data/icons.json", self.icons)
        save_json(f"{self.p}/data/props.json", self.props)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--project", default=".")
    ap.add_argument("--pack", help="only this folder under import/")
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args()
    root = os.path.join(a.project, "import")
    packs = [os.path.join(root, a.pack)] if a.pack else sorted(
        d for d in glob.glob(os.path.join(root, "*")) if os.path.isdir(d))
    if not packs:
        print("Nothing in import/. Make import/<pack name>/, put the downloaded files in it, and re-run.")
        return
    imp = Importer(a.project, a.dry_run)
    done = sum(1 for d in packs if imp.run_pack(d))
    imp.save()
    if done:
        print("Next: godot --headless --import --path .   (or just focus the editor)")


if __name__ == "__main__":
    main()
