#!/usr/bin/env python3
"""Merge the silk city sample (drafts/silk_city) into data/. Dev helper, no Godot needed.

  python3 tools/merge_silk_city_draft.py              # units, factions, items, shops, dialogue, quests
  python3 tools/merge_silk_city_draft.py --adventure  # also the adventures.json entry (build its rooms first)

Everything Claude wrote is tagged CLAUDE-DRAFT ("draft" field or _doc): grep -rl CLAUDE-DRAFT data/ finds it.
Existing ids are overwritten, so re-running after edits to the draft is safe.
"""
import json, shutil, sys
from pathlib import Path

SRC = Path("drafts/silk_city")


def merge(table: str, src: str) -> None:
    dst = Path("data") / table
    data = json.loads(dst.read_text())
    add = {k: v for k, v in json.loads((SRC / src).read_text()).items() if not k.startswith("_")}
    data.update(add)
    dst.write_text(json.dumps(data, indent="\t", ensure_ascii=False) + "\n")
    print(f"{table}: {len(add)} entries")


for table, src in [("units.json", "units.json"), ("factions.json", "factions.json"), ("items.json", "items.json"), ("shops.json", "shops.json")]:
    merge(table, src)
if "--adventure" in sys.argv:
    merge("adventures.json", "adventure.json")
for sub in ["dialogue", "quests"]:
    for f in sorted((SRC / sub).glob("*.json")):
        shutil.copy(f, Path("data") / sub / f.name)
    print(f"{sub}: {len(list((SRC / sub).glob('*.json')))} files")
