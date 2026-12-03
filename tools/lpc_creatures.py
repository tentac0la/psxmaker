#!/usr/bin/env python3
"""Repack LPC creature sheets (wolf, spider, bat, ghost) into the game's sprite atlas layout.

Usage (from the project root):
    git clone https://github.com/OpenGameArt/liberatedpixelcup oga
    python3 tools/lpc_creatures.py --oga path/to/oga

These sheets don't use the universal LPC character layout, so each one is cut by hand here into
64x64 frames, rows up/left/down/right, animations idle/walk/slash/hurt (like tools/lpc_compose.py).
Writes art/sprites/<id>.png, adds them to data/sprites.json, and writes art/sprites/CREDITS_creatures.md.
"""
import argparse, json, os
from PIL import Image

F = 64
META = {"idle": (2, True, 0), "walk": (8, True, 0), "slash": (10, False, 0), "hurt": (8, False, 0)}


def place(cell, box=(F, F), anchor="bottom"):
    out = Image.new("RGBA", box, (0, 0, 0, 0))
    x = (box[0] - cell.width) // 2
    y = box[1] - cell.height - 2 if anchor == "bottom" else (box[1] - cell.height) // 2
    out.paste(cell, (x, y), cell)
    return out


def build(sid, anims, project):
    """anims: {name: [rows]} where each row is a list of frame Images (64x64)."""
    order = ["idle", "walk", "slash", "hurt"]
    cols = max(len(r) for a in anims.values() for r in a)
    rows = sum(len(anims[a]) for a in order if a in anims)
    atlas = Image.new("RGBA", (cols * F, rows * F), (0, 0, 0, 0))
    entry = {"texture": f"res://art/sprites/{sid}.png", "frame": [F, F], "anims": {}}
    r0 = 0
    for a in order:
        if a not in anims:
            continue
        for i, row in enumerate(anims[a]):
            for j, fr in enumerate(row):
                atlas.paste(fr, (j * F, (r0 + i) * F), fr)
        fps, loop, first = META[a]
        entry["anims"][a] = {"row": r0, "dirs": len(anims[a]), "frames": len(anims[a][0]), "fps": fps, "loop": loop, "first": first}
        r0 += len(anims[a])
    atlas.save(os.path.join(project, "art/sprites", sid + ".png"), optimize=True)
    return entry


def wolf(path):
    im = Image.open(path).convert("RGBA")
    tall = lambda r, c: place(im.crop((c * 32, r * 64, c * 32 + 32, r * 64 + 64)))            # front/back, 32x64
    wide = lambda rr, c: place(im.crop((320 + c * 64, rr * 32, 384 + c * 64, rr * 32 + 32)))  # sides, 64x32
    walk = {"up": [tall(3, c) for c in range(5, 10)], "down": [tall(3, c) for c in range(5)],
            "left": [wide(3, c) for c in range(5)], "right": [wide(9, c) for c in range(5)]}
    bite = {"up": [tall(1, c) for c in range(5, 9)], "down": [tall(1, c) for c in range(4)],
            "left": [wide(2, c) for c in range(4)], "right": [wide(8, c) for c in range(4)]}
    d = ["up", "left", "down", "right"]
    return {"idle": [[walk[k][0], walk[k][0]] for k in d], "walk": [walk[k] for k in d],
            "slash": [bite[k] for k in d], "hurt": [[wide(0, c) for c in range(4)]]}


def spider(path):
    im = Image.open(path).convert("RGBA")
    cell = lambda r, c: im.crop((c * F, r * F, c * F + F, r * F + F))
    rows = range(4)   # up, left, down, right
    return {"idle": [[cell(r, 4), cell(r, 4)] for r in rows], "walk": [[cell(r, c) for c in range(4, 10)] for r in rows],
            "slash": [[cell(r, c) for c in range(4)] for r in rows], "hurt": [[cell(4, c) for c in range(4)]]}


def small(path, w, h, anchor):
    """CharlesGabriel creatures: 3 frames x 4 rows, already up, left, down, right."""
    im = Image.open(path).convert("RGBA")
    cell = lambda r, c: place(im.crop((c * w, r * h, c * w + w, r * h + h)), anchor=anchor)
    rows = [0, 1, 2, 3]
    walk = [[cell(r, c) for c in range(3)] for r in rows]
    return {"idle": [[row[0], row[1]] for row in walk], "walk": walk, "slash": walk, "hurt": [walk[2]]}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--oga", required=True, help="clone of github.com/OpenGameArt/liberatedpixelcup")
    ap.add_argument("--project", default=".")
    a = ap.parse_args()
    src = os.path.join(a.oga, "sprite/original")
    os.makedirs(os.path.join(a.project, "art/sprites"), exist_ok=True)
    jobs = {
        "lpc_wolf": wolf(os.path.join(src, "Redshrike/wolf/wolfsheet1.png")),
        "lpc_wolf_dark": wolf(os.path.join(src, "Redshrike/wolf/wolfsheet4.png")),
        "lpc_spider": spider(os.path.join(src, "Redshrike/spider/PNG/spider01.png")),
        "lpc_spider_red": spider(os.path.join(src, "Redshrike/spider/PNG/spider05.png")),
        "lpc_bat": small(os.path.join(src, "CharlesGabriel/PNG/bat.png"), 32, 32, "middle"),
        "lpc_ghost": small(os.path.join(src, "CharlesGabriel/PNG/ghost.png"), 40, 46, "bottom"),
    }
    sp_path = os.path.join(a.project, "data/sprites.json")
    defs = json.load(open(sp_path))
    for sid, anims in jobs.items():
        defs[sid] = build(sid, anims, a.project)
        print(sid, "ok")
    json.dump(defs, open(sp_path, "w"), indent="\t")
    open(os.path.join(a.project, "art/sprites/CREDITS_creatures.md"), "w").write("""# Creature sprite credits

From the Liberated Pixel Cup art set (https://github.com/OpenGameArt/liberatedpixelcup, http://lpc.opengameart.org/), repacked.

- Wolf, Spider (lpc_wolf, lpc_wolf_dark, lpc_spider, lpc_spider_red): Stephen Challener (Redshrike), commissioned by William Thompson (William.Thompsonj).
  OGA-BY 3.0 / CC-BY 3.0 / GPL 3.0 / GPL 2.0. https://opengameart.org/node/20830 https://opengameart.org/node/21036
- Bat, Ghost (lpc_bat, lpc_ghost): Charles Sanchez (CharlesGabriel). CC-BY-SA 3.0 / GPL 3.0 (LPC).
""")


if __name__ == "__main__":
    main()
