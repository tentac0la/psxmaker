#!/usr/bin/env python3
"""Compose LPC (Liberated Pixel Cup) layer sheets into one atlas per character.

Usage:
    git clone https://github.com/LiberatedPixelCup/Universal-LPC-Spritesheet-Character-Generator lpc
    python3 tools/lpc_compose.py --lpc path/to/lpc        (run from the project root)

Reads   data/lpc_characters.json   (recipes: layers + recolors)
Writes  art/sprites/<id>.png        (atlas: each animation's rows stacked vertically)
        data/sprites.json           (frame map the game reads)
        art/sprites/CREDITS.md      (authors + licenses for every source file used, from the repo's CREDITS.csv)

LPC sheets are 64x64 frames. Directional animations have 4 rows: up, left, down, right.
"hurt" has a single row (the fall-down animation).
LICENSE: the source art is CC-BY-SA 3.0 / GPL 3.0 / OGA-BY 3.0 (see CREDITS.md). The composed
sheets are derivatives and must keep that attribution; share-alike applies to the art.
"""
import argparse, colorsys, csv, json, os, sys
import numpy as np
from PIL import Image

FRAME = 64
# fps / loop per animation; "frames" is read from the sheet width.
ANIM_META = {
    "idle":      {"fps": 2,  "loop": True},
    "walk":      {"fps": 10, "loop": True, "skip_first": True},   # frame 0 is the standing pose
    "slash":     {"fps": 12, "loop": False},
    "spellcast": {"fps": 10, "loop": False},
    "shoot":     {"fps": 16, "loop": False},
    "hurt":      {"fps": 10, "loop": False},
}


def tint(img, hex_color):
    """Multiply by a color: good for near-white/grey base layers (shirts, pants)."""
    c = np.array([int(hex_color.lstrip("#")[i:i + 2], 16) / 255.0 for i in (0, 2, 4)], dtype=np.float32)
    a = np.asarray(img.convert("RGBA")).astype(np.float32) / 255.0
    a[..., :3] = np.clip(a[..., :3] * c, 0, 1)
    return Image.fromarray((a * 255).astype(np.uint8), "RGBA")


def recolor(img, hue=0.0, sat=1.0, val=1.0):
    if hue == 0 and sat == 1.0 and val == 1.0:
        return img
    a = np.asarray(img.convert("RGBA")).astype(np.float32) / 255.0
    rgb, alpha = a[..., :3], a[..., 3:]
    hsv = np.vectorize(colorsys.rgb_to_hsv, otypes=[np.float32] * 3)(rgb[..., 0], rgb[..., 1], rgb[..., 2])
    h = (hsv[0] + hue / 360.0) % 1.0
    s = np.clip(hsv[1] * sat, 0, 1)
    v = np.clip(hsv[2] * val, 0, 1)
    r, g, b = np.vectorize(colorsys.hsv_to_rgb, otypes=[np.float32] * 3)(h, s, v)
    out = np.dstack([r, g, b, alpha[..., 0]])
    return Image.fromarray((out * 255).astype(np.uint8), "RGBA")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--lpc", required=True, help="path to the LPC generator repo clone")
    ap.add_argument("--project", default=".")
    args = ap.parse_args()
    sheets = os.path.join(args.lpc, "spritesheets")
    recipes = json.load(open(os.path.join(args.project, "data/lpc_characters.json")))
    anims = recipes.get("_animations", list(ANIM_META))
    out_dir = os.path.join(args.project, "art/sprites")
    os.makedirs(out_dir, exist_ok=True)

    credits = {}
    with open(os.path.join(args.lpc, "CREDITS.csv"), newline="", encoding="utf-8") as f:
        for row in csv.DictReader(f, skipinitialspace=True):
            credits[row["filename"].strip()] = row
    used = set()
    # keep entries made by other tools (creatures, the asset importer); recipes overwrite their own ids
    sp_path = os.path.join(args.project, "data/sprites.json")
    sprite_defs = json.load(open(sp_path)) if os.path.exists(sp_path) else {}
    sprite_defs["_doc"] = "Frame maps for sprite atlases. Made by tools/lpc_compose.py (recipes), tools/lpc_creatures.py and the asset importer. dirs=4 rows are up,left,down,right."

    for cid, layers in recipes.items():
        if cid.startswith("_"):
            continue
        sections, total_h, max_w = [], 0, 0
        for anim in anims:
            canvas = None
            for layer in layers:
                # "color": layers stored as <anim>/<color>.png; idle missing: walk's standing frame, twice
                color = layer.get("color", "")
                def find(a):
                    r = f"{layer['path']}/{a}/{color}.png" if color else f"{layer['path']}/{a}.png"
                    return r, os.path.join(sheets, r)
                rel, path = find(anim)
                src = None
                if os.path.exists(path):
                    src = Image.open(path).convert("RGBA")
                elif anim == "idle":
                    wrel, wpath = find("walk")
                    if os.path.exists(wpath):
                        w = Image.open(wpath).convert("RGBA")
                        src = Image.new("RGBA", (FRAME * 2, w.height), (0, 0, 0, 0))
                        for k in range(2):
                            src.paste(w.crop((0, 0, FRAME, w.height)), (k * FRAME, 0))
                        rel = wrel
                if src is None:
                    print(f"  ! {cid}: missing {rel} (skipped)", file=sys.stderr)
                    continue
                used.add(rel)
                img = recolor(src,
                              layer.get("hue", 0), layer.get("sat", 1.0), layer.get("val", 1.0))
                if "tint" in layer:
                    img = tint(img, layer["tint"])
                if canvas is None:
                    canvas = Image.new("RGBA", img.size, (0, 0, 0, 0))
                canvas.alpha_composite(img)
            if canvas is None:
                continue
            sections.append((anim, canvas))
            total_h += canvas.height
            max_w = max(max_w, canvas.width)

        atlas = Image.new("RGBA", (max_w, total_h), (0, 0, 0, 0))
        y, entry = 0, {"texture": f"res://art/sprites/{cid}.png", "frame": [FRAME, FRAME], "anims": {}}
        for anim, img in sections:
            atlas.paste(img, (0, y))
            meta = ANIM_META.get(anim, {"fps": 8, "loop": True})
            entry["anims"][anim] = {
                "row": y // FRAME, "dirs": img.height // FRAME, "frames": img.width // FRAME,
                "fps": meta["fps"], "loop": meta["loop"], "first": 1 if meta.get("skip_first") else 0,
            }
            y += img.height
        atlas.save(os.path.join(out_dir, f"{cid}.png"))
        sprite_defs[cid] = entry
        print(f"{cid}: {atlas.size[0]}x{atlas.size[1]}")

    with open(os.path.join(args.project, "data/sprites.json"), "w") as f:
        json.dump(sprite_defs, f, indent="\t")

    old_credits = os.path.join(out_dir, "CREDITS.md")
    lines = ["# Sprite credits", "",
             "Character sprites are composed from the Universal LPC Spritesheet Character Generator",
             "(https://github.com/LiberatedPixelCup/Universal-LPC-Spritesheet-Character-Generator).",
             "The composed sheets in this folder are derivative works under the same licenses.", ""]
    for rel in sorted(used):
        row = credits.get(rel)
        if row is None:
            lines.append(f"- `{rel}`: (no CREDITS.csv entry found; check the repo)")
            continue
        lines.append(f"- `{rel}`")
        lines.append(f"  - Authors: {row['authors'].strip()}")
        lines.append(f"  - Licenses: {row['licenses'].strip()}")
        lines.append(f"  - Sources: {row['urls'].strip()}")
    open(os.path.join(out_dir, "CREDITS.md"), "w", encoding="utf-8").write("\n".join(lines) + "\n")
    print(f"credits: {len(used)} source files")


if __name__ == "__main__":
    main()
