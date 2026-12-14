#!/usr/bin/env python3
"""Dev-only: SRD monsters (5e-database: SRD 5.2.1 = 2024, SRD 5.1 = 2014; both CC-BY-4.0) -> units.json,
abilities.json, statuses.json. Run from the project root."""
import json, re

import sys
DB = (sys.argv[1] if len(sys.argv) > 1 else "../5e-database") + "/src"   # clone of github.com/5e-bits/5e-database (MIT)
M24 = {m["index"]: m for m in json.load(open(f"{DB}/2024/en/5e-SRD-Monsters.json"))}
M14 = {m["index"]: m for m in json.load(open(f"{DB}/2014/en/5e-SRD-Monsters.json"))}

# id: (source index, version, sprite, scale, role)
PICK = {
    "goblin": ("goblin-warrior", 24, "m_goblin", 0.75, "trickster"),
    "goblin_boss": ("goblin-boss", 24, "m_goblin", 0.85, "aggressive"),
    "hobgoblin": ("hobgoblin-warrior", 24, "m_hobgoblin", 1.0, "aggressive"),
    "orc": ("orc", 14, "m_orc", 1.05, "aggressive"),
    "bugbear": ("bugbear-warrior", 24, "m_bugbear", 1.1, "aggressive"),
    "gnoll": ("gnoll-warrior", 24, "m_gnoll", 1.05, "aggressive"),
    "kobold": ("kobold", 14, "m_kobold", 0.7, "trickster"),
    "lizardfolk": ("lizardfolk", 14, "m_lizardfolk", 1.0, "aggressive"),
    "skeleton": ("skeleton", 24, "m_skeleton", 1.0, "ranged"),
    "zombie": ("zombie", 24, "m_zombie", 1.0, "aggressive"),
    "ghoul": ("ghoul", 24, "m_ghoul", 1.0, "aggressive"),
    "ghast": ("ghast", 24, "m_ghoul", 1.05, "aggressive"),
    "wight": ("wight", 24, "m_skeleton", 1.05, "aggressive"),
    "vampire_spawn": ("vampire-spawn", 24, "m_vampire", 1.0, "aggressive"),
    "specter": ("specter", 24, "lpc_ghost", 1.0, "aggressive"),
    "ghost": ("ghost", 24, "lpc_ghost", 1.1, "cautious"),
    "minotaur": ("minotaur", 14, "m_minotaur", 1.25, "aggressive"),
    "troll": ("troll", 24, "m_troll", 1.35, "aggressive"),
    "ogre": ("ogre", 24, "m_ogre", 1.45, "aggressive"),
    "werewolf": ("werewolf-hybrid", 24, "m_werewolf", 1.1, "aggressive"),
    "cultist": ("cultist", 24, "m_cultist", 1.0, "aggressive"),
    "cult_fanatic": ("cultist-fanatic", 24, "m_fanatic", 1.0, "ranged"),
    "guard": ("guard", 24, "m_guard", 1.0, "hold"),
    "guard_captain": ("guard-captain", 24, "m_knight", 1.0, "aggressive"),
    "knight": ("knight", 24, "m_knight", 1.0, "aggressive"),
    "thug": ("tough", 24, "m_thug", 1.05, "aggressive"),
    "thug_boss": ("tough-boss", 24, "m_thug", 1.1, "aggressive"),
    "scout": ("scout", 24, "m_scout", 1.0, "ranged"),
    "commoner": ("commoner", 24, "m_scout", 1.0, "cautious"),
    "spy": ("spy", 24, "m_spy", 1.0, "trickster"),
    "veteran": ("warrior-veteran", 24, "m_veteran", 1.0, "aggressive"),
    "berserker": ("berserker", 24, "m_berserker", 1.05, "aggressive"),
    "priest": ("priest", 24, "m_priest", 1.0, "cautious"),
    "acolyte": ("priest-acolyte", 24, "m_priest", 1.0, "cautious"),
    "wolf": ("wolf", 24, "lpc_wolf", 0.8, "aggressive"),
    "dire_wolf": ("dire-wolf", 24, "lpc_wolf_dark", 1.0, "aggressive"),
    "giant_spider": ("giant-spider", 24, "lpc_spider", 1.0, "aggressive"),
    "giant_wolf_spider": ("giant-wolf-spider", 24, "lpc_spider_red", 0.8, "aggressive"),
    "giant_bat": ("giant-bat", 24, "lpc_bat", 1.2, "aggressive"),
    # Island of Trials (SRD 5.1 stat blocks, as the module uses)
    "awakened_tree": ("awakened-tree", 14, "", 1.0, "aggressive"),
    "dryad": ("dryad", 14, "", 1.0, "cautious"),
    "stone_giant": ("stone-giant", 14, "m_stone_giant", 1.9, "aggressive"),
    "treant": ("treant", 14, "", 1.0, "aggressive"),
    # Sidequest library monsters (SRD 5.1); no sprite yet: "" uses the default
    "mimic": ("mimic", 14, "", 1.0, "hold"),
    "manticore": ("manticore", 14, "", 1.4, "ranged"),
    "harpy": ("harpy", 14, "", 1.0, "trickster"),
    "owlbear": ("owlbear", 14, "", 1.4, "aggressive"),
    "wyvern": ("wyvern", 14, "", 1.8, "aggressive"),
    "gelatinous_cube": ("gelatinous-cube", 14, "", 1.6, "aggressive"),
    "ape": ("ape", 14, "", 1.0, "aggressive"),
    "elephant": ("elephant", 14, "", 2.0, "aggressive"),
    "griffon": ("griffon", 14, "", 1.4, "aggressive"),
    "tyrannosaurus_rex": ("tyrannosaurus-rex", 14, "", 2.4, "aggressive"),
    "young_white_dragon": ("young-white-dragon", 14, "", 1.8, "aggressive"),
    "vampire": ("vampire-vampire", 14, "", 1.0, "aggressive"),
    "mummy": ("mummy", 14, "", 1.0, "aggressive"),
    "srd_bandit": ("bandit", 14, "", 1.0, "aggressive"),   # "bandit" is the demo's hand-made unit
    "bandit_captain": ("bandit-captain", 14, "", 1.0, "aggressive"),
    "giant_rat": ("giant-rat", 14, "", 0.6, "aggressive"),
    "giant_centipede": ("giant-centipede", 14, "", 0.6, "aggressive"),
    "stirge": ("stirge", 14, "", 0.5, "aggressive"),
    "giant_constrictor_snake": ("giant-constrictor-snake", 14, "", 1.6, "aggressive"),
    "wraith": ("wraith", 14, "", 1.0, "aggressive"),
    "hell_hound": ("hell-hound", 14, "", 1.0, "aggressive"),
    "gargoyle": ("gargoyle", 14, "", 1.0, "aggressive"),
    "swarm_of_poisonous_snakes": ("swarm-of-poisonous-snakes", 14, "", 1.0, "aggressive"),
    "shambling_mound": ("shambling-mound", 14, "", 1.4, "aggressive"),
    "death_dog": ("death-dog", 14, "", 1.0, "aggressive"),
    "animated_armor": ("animated-armor", 14, "", 1.0, "aggressive"),
    "air_elemental": ("air-elemental", 14, "", 1.6, "aggressive"),
    "fire_elemental": ("fire-elemental", 14, "", 1.6, "aggressive"),
    "water_elemental": ("water-elemental", 14, "", 1.6, "aggressive"),
    "earth_elemental": ("earth-elemental", 14, "", 1.6, "aggressive"),
    "unicorn": ("unicorn", 14, "", 1.4, "cautious"),
    "crocodile": ("crocodile", 14, "", 1.2, "aggressive"),
    "giant_crab": ("giant-crab", 14, "", 1.0, "aggressive"),
    "shrieker": ("shrieker", 14, "", 0.8, "hold"),
    "boar": ("boar", 14, "", 0.9, "aggressive"),
    "giant_boar": ("giant-boar", 14, "", 1.4, "aggressive"),
    "hyena": ("hyena", 14, "", 0.8, "aggressive"),
    "black_bear": ("black-bear", 14, "", 1.0, "aggressive"),
    "giant_scorpion": ("giant-scorpion", 14, "", 1.4, "aggressive"),
    "poisonous_snake": ("poisonous-snake", 14, "", 0.4, "aggressive"),
    "hawk": ("hawk", 14, "", 0.4, "aggressive"),
    "flesh_golem": ("flesh-golem", 14, "", 1.3, "aggressive"),
    "sprite": ("sprite", 14, "", 0.4, "trickster"),
    "swarm_of_rats": ("swarm-of-rats", 14, "", 1.0, "aggressive"),
    "swarm_of_bats": ("swarm-of-bats", 14, "", 1.0, "aggressive"),
    "swarm_of_insects": ("swarm-of-insects", 14, "", 1.0, "aggressive"),
    "imp": ("imp", 14, "", 0.5, "trickster"),
    "saber_toothed_tiger": ("saber-toothed-tiger", 14, "", 1.3, "aggressive"),
    "hezrou": ("hezrou", 14, "", 1.6, "aggressive"),
    "wererat": ("wererat-hybrid", 14, "", 1.0, "trickster"),
    "giant_eagle": ("giant-eagle", 14, "", 1.4, "aggressive"),
    "deep_gnome": ("deep-gnome-svirfneblin", 14, "", 0.8, "trickster"),
    "ochre_jelly": ("ochre-jelly", 14, "", 1.2, "aggressive"),
    "black_pudding": ("black-pudding", 14, "", 1.4, "aggressive"),
    "gray_ooze": ("gray-ooze", 14, "", 0.8, "aggressive"),
    "ice_mephit": ("ice-mephit", 14, "", 0.6, "trickster"),
    "magma_mephit": ("magma-mephit", 14, "", 0.6, "trickster"),
    "dust_mephit": ("dust-mephit", 14, "", 0.6, "trickster"),
    "steam_mephit": ("steam-mephit", 14, "", 0.6, "trickster"),
    "lemure": ("lemure", 14, "", 1.0, "aggressive"),
}
SPELLS = {"sacred-flame": "sacred_flame", "fire-bolt": "fire_bolt", "magic-missile": "magic_missile", "guiding-bolt": "guiding_bolt",
          "hold-person": "hold_person", "spiritual-weapon": "spiritual_weapon", "cure-wounds": "heal", "healing-word": "healing_word",
          "bless": "bless", "shield-of-faith": "shield_of_faith", "fireball": "fireball", "thunderwave": "thunderwave",
          "burning-hands": "burning_hands", "scorching-ray": "scorching_ray", "shatter": "shatter", "ray-of-frost": "ray_of_frost",
          "shocking-grasp": "shocking_grasp", "cone-of-cold": "cone_of_cold", "sleep": "sleep", "entangle": "entangle",
          "spirit-guardians": "radiant_burst", "mass-cure-wounds": "mass_cure_wounds", "eldritch-blast": "eldritch_blast", "hex": "hex"}
TRAITS = {"Pack Tactics": ("passive", "pack_tactics"), "Nimble Escape": ("ability", "cunning_disengage"),
          "Regeneration": ("passive", "regen_10"), "Martial Advantage": ("passive", "martial_advantage"),
          "Magic Resistance": ("passive", "magic_resistance"), "Aggressive": ("ability", "cunning_dash"),
          "Undead Fortitude": ("note", ""), "Sunlight Sensitivity": ("note", "")}
COND = {"Restrained": "restrained", "Poisoned": "poisoned", "Prone": "prone", "Frightened": "frightened",
        "Paralyzed": "paralyzed", "Stunned": "stunned", "Blinded": "blinded"}
PHYS = {"bludgeoning", "piercing", "slashing"}


def slug(s): return re.sub(r"[^a-z0-9]+", "_", s.lower()).strip("_")
def mod(v): return (int(v) - 10) // 2
def ft(s, default):
    m = re.search(r"(\d+)\s*ft", s or "")
    return round(int(m.group(1)) * 0.3, 1) if m else default


def dmg_types(lst):
    """'physical' when all three weapon types are listed (nonmagical B/P/S), else the specific ones."""
    out, phys, kinds = [], False, set()
    for x in lst:
        t = x if isinstance(x, str) else str(x)
        low = t.lower()
        for p in PHYS:
            if p in low:
                kinds.add(p)
        phys = kinds == PHYS
        for e in ["acid", "cold", "fire", "force", "lightning", "necrotic", "poison", "psychic", "radiant", "thunder"]:
            if e in low:
                out.append(e)
    return (["physical"] if phys else sorted(kinds)) + sorted(set(out))


A = json.load(open("data/abilities.json"))
S = json.load(open("data/statuses.json"))
U = json.load(open("data/units.json"))

S["pack_tactics"] = {"name": "Pack Tactics", "pack_tactics": True, "desc": "Advantage when an ally is next to the target."}
S["regen_10"] = {"name": "Regeneration", "on_turn_start": {"heal": "10"}, "desc": "Heals 10 HP at the start of each turn."}
S["martial_advantage"] = {"name": "Martial Advantage", "sneak_attack": "2d6", "desc": "Once per turn, +2d6 when an ally is next to the target."}
S["magic_resistance"] = {"name": "Magic Resistance", "save_advantage": "str,dex,con,int,wis,cha", "desc": "Advantage on saving throws."}
S["poisoned"] = {"name": "Poisoned", "attack_disadvantage": True, "desc": "Own attacks at disadvantage."}
for n in (2, 3, 4):
    S["multiattack_%d" % n] = {"name": "Multiattack (%d)" % n, "mods": {"attacks": n - 1}, "desc": "Makes %d weapon attacks per action." % n}

report = []
ONLY = sys.argv[2:]   # optional: only (re)convert these ids, keeping hand edits to the others
for uid, (idx, ver, sprite, scale, role) in PICK.items():
    if ONLY and uid not in ONLY:
        continue
    m = (M24 if ver == 24 else M14)[idx]
    ac_val = int(m["armor_class"][0]["value"])
    stats = {k[:3]: int(m[full]) for k, full in [("str", "strength"), ("dex", "dexterity"), ("con", "constitution"),
                                                ("int", "intelligence"), ("wis", "wisdom"), ("cha", "charisma")]}
    speed = ft(m["speed"].get("walk", "30 ft.") or m["speed"].get("fly", "30 ft."), 9.0)
    if "fly" in m["speed"] and ft(m["speed"]["fly"], 0) > speed:
        speed = ft(m["speed"]["fly"], speed)
    abil, passives, spell_uses, notes = [], [], {}, []
    attacks = 1
    for act in m.get("actions", []):
        name = act["name"]
        if name == "Multiattack":
            for a in act.get("actions", []):
                attacks = max(attacks, int(str(a.get("count", 1)).split()[0]) if str(a.get("count", 1)).split()[0].isdigit() else 1)
            if attacks == 1:
                mm = re.search(r"makes (two|three|four)", act.get("desc", ""))
                attacks = {"two": 2, "three": 3, "four": 4}.get(mm.group(1), 1) if mm else 1
            continue
        if "spellcasting" in act:
            sc = act["spellcasting"]
            for sp in sc.get("spells", []):
                our = SPELLS.get(sp["index"])
                if our:
                    usage = sp.get("usage", {})
                    spell_uses[our] = 0 if usage.get("type") == "at will" else int(usage.get("times", 1))
                    if our not in abil:
                        abil.append(our)
            continue
        desc = act.get("desc", "")
        aid = "%s_%s" % (uid, slug(name))
        dice = [d.get("damage_dice") for d in act.get("damage", []) if isinstance(d, dict) and d.get("damage_dice")]
        etypes = [d.get("damage_type", {}).get("index", "") for d in act.get("damage", []) if isinstance(d, dict)]
        el = etypes[0] if etypes and etypes[0] else ""   # physical types too: resist bludgeoning/piercing
        ab = {"name": name, "anim": "shoot" if "Ranged" in desc or "range " in desc and "reach" not in desc else "slash",
              "type": "attack", "range": ft(re.search(r"range (\d+)", desc).group(1) + " ft", 1.6) if "or Ranged" in desc and re.search(r"range \d+", desc) else ft((re.search(r"(?:reach|range) (\d+(?:/\d+)? ft)", desc) or re.search(r"(\d+) ft", desc) or type("x",(),{"group":lambda *_: ""})()).group(1).split("/")[0] + " ft" if re.search(r"\d+ ft", desc) else "", 1.6),
              "damage": "+".join(dice) if dice else "0", "_srd": "SRD 5.2.1" if ver == 24 else "SRD 5.1"}
        if ab["range"] < 1.6:
            ab["range"] = 1.6
        if "reach" in desc and ab["range"] <= 3.0:
            ab["range"] = max(1.6, ab["range"] + 0.1)
        ab["range"] = min(ab["range"], 24.0)
        if el:
            ab["element"] = el
        if "attack_bonus" in act:
            ab["attack_bonus"] = int(act["attack_bonus"])
            ab["weapon"] = True   # Multiattack swings apply
        elif "dc" in act:
            dc = act["dc"]
            ab["save"] = {"stat": dc["dc_type"]["index"], "half": dc.get("success_type") == "half"}
            ab["dc"] = int(dc["dc_value"])
            ab["stat"] = "spell"
            m2 = re.search(r"(\d+)-foot", desc)
            if m2:
                ab["aoe_radius"] = round(int(m2.group(1)) * 0.3 / 2, 1) + 0.5
                ab["can_target_ground"] = True
            if "usage" in act:
                ab["uses"] = 1
        else:
            continue
        for word, st in COND.items():
            if word in desc:
                ab["apply_status"] = st
                ab["status_rounds"] = 2
                if "dc" in act and "attack_bonus" in act:
                    ab["status_save"] = act["dc"]["dc_type"]["index"]
                    ab["dc"] = int(act["dc"]["dc_value"])
                break
        A[aid] = ab
        abil.append(aid)
    for sa in m.get("special_abilities", []):
        kind, val = TRAITS.get(sa["name"], ("note", ""))
        if kind == "passive":
            passives.append(val)
        elif kind == "ability":
            abil.append(val)
        else:
            notes.append(sa["name"])
    if attacks > 1:
        passives.append("multiattack_%d" % min(attacks, 4))
    cr = m.get("challenge_rating", 0)
    U[uid] = {"name": m["name"], "hp": int(m["hit_points"]), "ac": ac_val - mod(stats["dex"]), "speed": speed,
              "stats": stats, "level": max(1, int(cr) if cr >= 1 else 1), "xp": int(m.get("xp", 0)),
              "abilities": abil, "sprite": sprite, "scale": scale, "role": role, "sight": 7}
    res = dmg_types(m.get("damage_resistances", []))
    imm = dmg_types(m.get("damage_immunities", []))
    vul = dmg_types(m.get("damage_vulnerabilities", []))
    if res: U[uid]["resists"] = res
    if imm: U[uid]["immune"] = imm
    if vul: U[uid]["vulnerable"] = vul
    if passives: U[uid]["passives"] = passives
    if spell_uses: U[uid]["spell_uses"] = spell_uses
    U[uid]["srd"] = "%s (%s), CR %s%s" % ("SRD 5.2.1" if ver == 24 else "SRD 5.1", m["name"], cr,
                                          ("; not simulated: " + ", ".join(notes)) if notes else "")
    report.append("%-18s CR %-5s HP %3d AC %2d  %s" % (uid, cr, m["hit_points"], ac_val, ", ".join(abil)))

if "Monsters (from the SRD" not in U["_doc"]:
    U["_doc"] = U["_doc"] + " Monsters (from the SRD, CC-BY-4.0): passives (always-on statuses), immune / vulnerable (damage types; 'physical' = weapon damage), spell_uses (spell -> uses per day, 0 = at will), scale (sprite height x), role (suggested AI role), srd (source and stat-block notes)."
json.dump(A, open("data/abilities.json", "w"), indent="\t", ensure_ascii=False)
json.dump(S, open("data/statuses.json", "w"), indent="\t", ensure_ascii=False)
json.dump(U, open("data/units.json", "w"), indent="\t", ensure_ascii=False)
print("\n".join(report))
