#!/usr/bin/env python3
"""Dev-only: SRD 5.2.1 weapons and armor (5e-database, CC-BY-4.0 content) -> data/items.json.
Run from the project root: python3 tools/srd_equipment.py [path to 5e-database]. Existing items are kept;
SRD entries are (re)written. Ranges: feet x 0.3 = metres, capped at 24 m (the combat map)."""
import json, sys

DB = (sys.argv[1] if len(sys.argv) > 1 else "../5e-database") + "/src/2024/en/5e-SRD-Equipment.json"
E = json.load(open(DB))
items = json.load(open("data/items.json"))


def gp(c):
    q = c["quantity"]
    return max(1, {"gp": q, "sp": q // 10, "cp": q // 100}.get(c["unit"], q))


for e in E:
    iid = e["index"].replace("-", "_")
    if "damage" in e:
        cats = [c["index"] for c in e["equipment_categories"]]
        props = [p["index"].replace("-", "_") for p in e.get("properties", [])]
        ranged = "ranged-weapons" in cats
        w = {"damage": e["damage"]["damage_dice"], "type": e["damage"]["damage_type"]["index"],
             "props": props, "martial": "martial-weapons" in cats}
        if "two_handed_damage" in e:
            w["versatile"] = e["two_handed_damage"]["damage_dice"]
        if ranged:
            w["ranged"] = True
            w["range"] = min(24.0, round(e.get("range", {}).get("normal", 80) * 0.3, 1))
        if e.get("mastery"):
            w["mastery"] = e["mastery"]["index"]
        desc = "%s %s%s. %s" % (w["damage"], w["type"], (" (%s two-handed)" % w["versatile"]) if "versatile" in w else "",
                                ", ".join(p.replace("_", " ") for p in props).capitalize() or "Simple.")
        items[iid] = {"name": e["name"], "price": gp(e["cost"]), "slot": "ranged" if ranged else "weapon",
                      "weapon": w, "desc": desc.strip(), "srd": True}
    elif "armor_class" in e:
        ac = e["armor_class"]
        if e["index"] == "shield":
            items[iid] = {"name": "Shield", "price": gp(e["cost"]), "slot": "shield", "mods": {"ac": int(ac["base"])},
                          "desc": "+2 AC. Needs a free hand.", "srd": True}
            continue
        cap = 99 if ac.get("dex_bonus") and ac.get("max_bonus") is None else (int(ac["max_bonus"]) if ac.get("dex_bonus") else 0)
        kind = [c["index"] for c in e["equipment_categories"] if c["index"].endswith("-armor")][0].replace("-armor", "")
        a = {"base": int(ac["base"]), "dex_cap": cap, "type": kind}
        if e.get("stealth_disadvantage"):
            a["stealth_disadvantage"] = True
        if e.get("str_minimum"):
            a["str_min"] = int(e["str_minimum"])
        dex = "" if cap == 0 else (" + DEX" if cap == 99 else " + DEX (max %d)" % cap)
        items[iid] = {"name": e["name"], "price": gp(e["cost"]), "slot": "armor", "armor": a,
                      "desc": "AC %d%s. %s armor.%s" % (a["base"], dex, kind.capitalize(), " Disadvantage on Stealth." if a.get("stealth_disadvantage") else ""),
                      "srd": True}
json.dump(items, open("data/items.json", "w"), indent="\t", ensure_ascii=False)
print(sum(1 for v in items.values() if isinstance(v, dict) and v.get("srd")), "SRD items")
