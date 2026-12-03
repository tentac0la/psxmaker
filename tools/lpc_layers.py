#!/usr/bin/env python3
"""Export LPC layer sheets for the character creator (data/appearance.json).

Usage (from the project root, with the LPC generator repo cloned):
    python3 tools/lpc_layers.py --lpc path/to/lpc

Writes art/layers/<slot>/<file>.png: each a single layer stacked in the same animation
layout as tools/lpc_compose.py (so one frame map works for every layer), untinted.
The game tints and stacks them on the GPU (shaders/layered_sprite*.gdshader).
Also writes art/layers/CREDITS.md from the repo's CREDITS.csv.
"""
import argparse, csv, json, os, re, sys
from PIL import Image

ANIMS = ["idle", "walk", "slash", "spellcast", "shoot", "hurt"]


REF = {}   # anim -> sheet size, from the base body (fills gaps in fg/bg halves)


def stack(sheets, rel_dir, allow_missing=False, color=""):
    """color: for layers stored as <anim>/<color>.png (tails), the light base to tint."""
    parts = []
    found = 0
    for a in ANIMS:
        p = os.path.join(sheets, rel_dir, a, color + ".png") if color else os.path.join(sheets, rel_dir, a + ".png")
        if not os.path.exists(p):
            if not allow_missing or a not in REF:
                return None, a
            parts.append(Image.new("RGBA", REF[a], (0, 0, 0, 0)))
            continue
        found += 1
        parts.append(Image.open(p).convert("RGBA"))
    if found == 0:
        return None, ANIMS[0]
    w = max(i.width for i in parts)
    out = Image.new("RGBA", (w, sum(i.height for i in parts)), (0, 0, 0, 0))
    y = 0
    for i in parts:
        out.paste(i, (0, y))
        y += i.height
    return out, None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--lpc", required=True)
    ap.add_argument("--project", default=".")
    a = ap.parse_args()
    sheets = os.path.join(a.lpc, "spritesheets")
    cat = json.load(open(os.path.join(a.project, "data/appearance.json")))
    out_root = os.path.join(a.project, "art/layers")
    credits = {}
    with open(os.path.join(a.lpc, "CREDITS.csv"), newline="", encoding="utf-8") as f:
        for row in csv.DictReader(f, skipinitialspace=True):
            credits[row["filename"].strip()] = row
    for an in ANIMS:
        REF[an] = Image.open(os.path.join(sheets, "body/bodies/male", an + ".png")).size
    jobs = []   # (slot, file_id, rel_dir)
    for bt_id, bt in cat["body_types"].items():
        jobs.append(("body", bt_id, bt["body"], ""))
        jobs.append(("head", bt_id, bt["head"], ""))
    for slot, opts in cat["options"].items():
        for o in opts:
            if "path" not in o:
                continue
            sides = ["fg", "bg"] if "{side}" in o["path"] else [None]
            per_body = any(t in o["path"] for t in ("{v}", "{l}", "{s}"))
            for side in sides:
                path = o["path"].replace("{side}", side or "")
                names = [(bt_id, path.replace("{v}", bt["v"]).replace("{l}", bt["l"]).replace("{s}", bt.get("s", bt["v"])))
                         for bt_id, bt in cat["body_types"].items()] if per_body else [(None, path)]
                for bt_id, rel in names:
                    fid = o["id"] + ("_" + bt_id if bt_id else "") + ("_" + side if side else "")
                    jobs.append((slot, fid, rel, o.get("color", "")))
    used, failed = [], 0
    for slot, fid, rel, color in jobs:
        img, missing = stack(sheets, rel, allow_missing=fid.endswith(("_fg", "_bg")), color=color)
        if img is None:
            print("  ! %s/%s: missing %s/%s.png" % (slot, fid, rel, missing), file=sys.stderr)
            failed += 1
            continue
        os.makedirs(os.path.join(out_root, slot), exist_ok=True)
        img.save(os.path.join(out_root, slot, fid + ".png"), optimize=True)
        used += [rel + "/" + an + ("/" + color if color else "") + ".png" for an in ANIMS]
    lines = ["# Character creator layer credits", "",
             "Layers from the Universal LPC Spritesheet Character Generator. CC-BY-SA 3.0 / GPL 3.0 / OGA-BY 3.0 (per file below).", ""]
    for rel in sorted(set(used)):
        row = credits.get(rel) or credits.get(re.sub(r"/([^/]+)/[^/]+\.png$", r"/\1.png", rel))   # <anim>/<color>.png
        if row:
            lines += ["- `%s`" % rel, "  - Authors: " + row["authors"].strip(), "  - Licenses: " + row["licenses"].strip(),
                      "  - Sources: " + row["urls"].strip()]
        else:
            lines.append("- `%s`: (no CREDITS.csv entry)" % rel)
    open(os.path.join(out_root, "CREDITS.md"), "w", encoding="utf-8").write("\n".join(lines) + "\n")
    print("%d layers written, %d failed, %d source files credited" % (len(jobs) - failed, failed, len(set(used))))


if __name__ == "__main__":
    main()
