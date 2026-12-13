# PSX Tactics Skeleton (Godot 4.6)

A rough, runnable base for a PS1-style tactical RPG: BG3/DOS2-style free movement and rules,
billboard sprites, rotating isometric camera, and a visual-novel dialogue layer.
System architecture, TTRPG mechanics, demo adventures, and Creative Commons asset curation by tentac0la. GDScript implementation was written in collaboration with Claude and reviewed for modularity and clean data separation. PRs and idiomatic GDScript improvements from Godot veterans are very welcome!"

**Start here:** `docs/QUICKSTART.md` (zero to a first room, NPC, fight, playtest and export).

**Module overview.** The toolkit is the engine (`autoload/`, `scripts/`, `ui/`, `scenes/`, `shaders/`), the
editors (`addons/psx_room_tools` = PSX Room dock, `addons/psx_dialogue` = Story screen: Dialogue, Cutscenes,
Quests, Flag quests, Adventures, Campaigns, Systems, Abilities, Events and the Units / Items / Statuses / Shops /
Factions / Classes / Animations database tabs), tools (`tools/`: room builders, asset importer, new project,
demo content, data upgrade) and a content library (5e SRD tables, data-driven rule systems in
`data/systems/`, art, audio). The adventures that ship with it are demos: `toolkit_manifest.json` lists what is
engine, library, demo and example, and `tools/demo_content.gd` removes the demos. Data files are versioned
(`scripts/data_formats.gd`, `CHANGELOG.md`). Story systems: staged quests (`data/quests/`), factions with
affinity and shop prices (`data/factions.json`), a world map room template, RPG Maker-style events.

**Docs:** `docs/QUICKSTART.md`, `docs/COOKBOOK.md` (how do I…?), `docs/DEVELOPER.md` (working in GDScript / JSON directly), `docs/system_format.md` (data-driven systems).
The form-based walkthrough is the "Tutorial: building Cairn in the Systems form" doc.

## Getting the code

Clone and open in Godot 4.6.x. Art is stored directly in git while it's small. When large audio, music or models arrive, switch those file types to **Git LFS**: add rules to `.gitattributes` and run `git lfs migrate import --include="*.ogg,*.glb"`. Anyone cloning will then need `git lfs install`. The data validator reports textures it can't read, which catches a clone made without LFS.

CI (`.github/workflows/smoke.yml`) runs the headless smoke test and the Phase 1 gate on every push and pull request.

Open the folder in Godot 4.6.x and press Play (F5): you start at the title screen. To play the room you're editing, press F6.

## Controls

| Explore | Combat |
|---|---|
| Click ground: move leader (party follows) | Click ground: move (green = affordable, red = too far, orange = crosses a hazard) |
| Click NPC: walk over and talk | 1-4 or action bar: pick ability, then click a target |
| Click enemy: start a fight | Abilities can target units, objects (chandelier, barrel) or the ground (Fire Bolt) |
| 1-4: use an ability out of combat. Hitting someone starts the fight, and whoever you hit is surprised (loses their first turn). Dropping the chandelier or igniting oil works too. | |
| Tab: switch leader | Space: end turn · Right-click/Esc: cancel ability |
| F5 save · F9 load · F12 screenshot | Q/E rotate camera · Wheel zoom (both modes) |
| Hold Left Alt (pad: left-stick click; touch: eye button toggles): highlight every usable door, chest, detected trap, sign and talkable character on screen, with names | Same in combat |
| Esc: pause menu · C: party · I: inventory | Esc (no ability selected): menu. Using an item there costs the current unit's action |

## What's in the slice

- **Room A:** two hostile bandits start a fight when they see you. A mud patch costs 2x movement. A pillar blocks line of sight.
- **Room B:** neutral bandits. Talking to the lieutenant gives two choices: pay (sets a flag) or refuse (the dialogue event turns the group hostile and starts combat).
  There's a chandelier above the spot where you stand to talk, an oil barrel, and an oil puddle that Fire Bolt can ignite.
- Leave a room through the blue marker. The whole party has to be gathered first.
- Dead enemies and used objects stay that way when you come back, and they're included in saves.

## Phase 1 systems

| System | Where | Notes |
| --- | --- | --- |
| High ground + cover | module `terrain` | +2/-2 to hit for 1 m+ height difference; half (+2 AC) / three-quarter (+5) cover from obstacles near the target, ranged only. Units walk on platforms and ramps (PSX Room: Platform, Ramp). Shoving someone off a ledge = 1d6 per 3 m + prone |
| Reactions | module `reactions` | One reaction per round. Leaving an enemy's melee reach provokes an opportunity attack; Disengage prevents it. Path preview warns "provokes N"; AI weighs it |
| Spell slots | `classes.json` `slots`, abilities `slot` | Full casters (wizard, cleric), half caster (ranger). Spells use the lowest free slot of their level or higher; camp restores. Class features keep per-rest `uses` |
| Stealth | module `stealth` | Z = sneak (slower). Enemies see in a 110 degree cone + 1.5 m around them; sneaking = Stealth vs passive Perception. Attacking unseen surprises every enemy. Cones shown while sneaking |
| Doors, locks, keys, traps | `interactables.json` | Doors block movement + sight until opened. Locked: key item opens; otherwise pick (Sleight of Hand) / force (Athletics) menu with the visible roll. Traps hidden until passive Perception spots them; trigger on anyone; disarm when spotted |
| Quests | `quests.json` | Number flag per quest; stage text; `auto` rules advance stages from conditions. Journal tab (J) |
| Approval | `approval_<unit_id>` flags | Dialogue `add` changes it; log line "Cleric approves (+2)"; shown in the Journal |
| Cutscenes | `data/cutscenes/*.json` | Steps: camera, move, face, anim, line, say, wait, fade, set, sfx, music, cinematic. Trigger with a Cutscene node in a room or a dialogue event `{"type": "cutscene", "id": ...}` |
| Data validator | `scripts/data_validator.gd` | Cross-checks every JSON reference. Debug builds print problems at startup; F1 -> Validate |
| Audio | `autoload/audio.gd`, `data/audio.json` | Buses Master/Music/SFX/UI. Placeholder SFX are synthesized; give an id a `file` to replace it. Music crossfades per room (`music` on the room root), combat, camp |
| Input + gamepad | `autoload/controls.gd` | Everything is a named action; rebind in Settings -> Controls. Pad: stick = cursor, A select, B cancel, X sneak, Y end turn, LB/RB rotate, D-pad cycles abilities, Start menu, Back next leader, left-stick click reveal |
| Title, saves, settings, credits | `scenes/title.tscn`, `autoload/settings.gd`, `scripts/ui/` | 6 slots + autosave (room entry) + quicksave (F5/F9), versioned with migration and .bak backups. Settings persist (volumes, fullscreen, text speed, wobble/dither comfort toggles, shove rule, keys). Credits include sprite authors, SRD notice placeholder, Godot license |

Rooms also carry their mood: select a room's root node to set music, ambient color/energy, sun color/energy and background.

The **Watchpost** (`rooms/room_c.tscn`, south of the toll room) shows all of it together.

## Rules (5e-style core)

`autoload/rules.gd` + `data/rules.json` + the 5e ruleset (`scripts/rulesets/dnd5e/`, see Rulesets). SRD-style math with BG3-scale content:
- **Six ability scores** (`stats` in units.json), modifiers, **proficiency by level**, **skills** (rules.json maps skill to stat), **saving throws**.
- **Advantage/disadvantage** from conditions (prone, asleep, stunned...). **Crits** double the dice; weapon crit range can improve.
- **Action economy:** action, **bonus action** (`"cost": "bonus"`), free abilities, movement. Abilities can have **uses per long rest** (camp restores them).
- **Abilities:** attack rolls or **saving throws** (half on success), **area effects** (with or without friendly fire), heals, buffs, self effects, damage that **scales with level**.

### Classes and levelling (1-10)
- `data/classes.json`: hit die, saves, skills, spell stat, and per-level **abilities**, **passives**, **choices** (pick one option) and **ASIs** (+2 to a stat).
- XP is shared by the party (BG3-style), from defeated enemies (`xp` in units.json), dialogue (`"xp"`), successful checks and clashes. The 5e thresholds are in rules.json.
- When XP allows, the HUD says so. In the menu (C), the character sheet shows **Level up!**, and the dialog previews HP, new abilities and passives, then takes the choice and ASI.
- Mechanics are placeholders with SRD-like names. Rename and rebalance freely in the data files.

### Conditions (flags) language
Used by dialogue `if`, clash `when`, and anything else that takes a condition:
`bandits_paid`, `!bandits_paid`, `not a and (b or c)`, `gold >= 50`, `approval_wizard > 3`, `party_level >= 5`.
Unknown flags are false/0. Dialogue can `set` flags, `add` to numeric ones (approval), give `xp`, and `give` items/gold.

### Skill checks in dialogue
A line (node) can carry its own check, with no choice: `"check": {"skill", "dc", "passive": 6}` is a passive check
(no roll: check bonus + passive against dc; Disco-style skill interjections and 5e passive Perception), and without
`passive` the check rolls as soon as the line shows. Either way it goes to `success` / `failure` (or `next`). A
passive line with no text is a silent gate. Cutscenes take the same: `{"check": {...}, "success": {"say": id, "set": {}},
"failure": {...}}`.

```json
{"text": "Talk your way past.", "check": {"skill": "persuasion", "dc": 14, "who": "best"},
 "success": "node_a", "failure": "node_b", "xp": 50}
```
The choice shows `[Persuasion DC 14] ... (Fighter +3)`. The d20 spins in the dialogue box, then shows the total and SUCCESS or FAILURE.
`who`: `best` (default), `leader`, or a unit id. `skill` can also be a stat (`str`) or a save (`save_wis`).

## Rulesets

The game system sits behind one interface so other systems (Shadowdark, Mothership, Call of Cthulhu,
Vampire, Lancer...) can be added as separate rulesets. **D&D 5e (SRD 5.2.1) is the only ruleset today.**

- `data/rules.json -> "ruleset": "dnd5e"` picks it. Game code reaches it as `Rules.ruleset`; editor tools
  (no autoloads) use `Ruleset.active()`, which reads rules.json through `GameData`.
- `scripts/rulesets/ruleset.gd` (`class_name Ruleset`) is the interface, with neutral defaults.
  `scripts/rulesets/dnd5e/ruleset.gd` (`RulesetDnd5e`) is 5e.
- **Data stays in `data/`.** A ruleset names the tables it owns in `tables()` (5e: classes, spell_lists,
  backgrounds, feats, deities, abilities, statuses, units, items) and reads its rule tables (skills, XP,
  proficiency, ASI) from rules.json. A new ruleset would add its own files next to them (e.g. `data/sd_classes.json`).

What a ruleset answers:

| Area | Methods |
|---|---|
| Identity, data | `display_name`, `tables`, `supports_module`, `validate(p)` |
| Stats and checks | `stats`, `skills`, `check_ids`, `is_check_id`, `check_label`, `check_bonus(u, what)`, `roll_die(adv, dis)`, `check(u, what, dc, adv, dis)`, `opposed_roll(stat_block, stat)`, `saving_throw(u, stat, dc, adv)`, `save_fail_chance` |
| Combat | `initiative(u)`, `attack_bonus(u, ability)`, `defense(u)`, `attack_roll(...)` -> roll/total/hit/crit, `hit_chance(bonus, defense, adv, dis)`, `crit_extra(expr)`, `effect_dc(u)` |
| Advancement | `level_cap`, `xp_for_level`, `proficiency`, (5e: `asi_amount`) |
| Presentation, UI | `health_label`, `defense_label`, `sheet_lines(u)`, `ui_path("creator" / "level_up" / "spellbook")` |

The `Rules` autoload keeps `check()`, `d20()`, `proficiency()`, `xp_for_level()`, `level_cap()` and `pretty()` as
forwarders, so modules and UI code read the same as before. The data validator calls `ruleset.validate(p)` for
the ruleset's tables and checks that the named ruleset exists; the dialogue editor's skill list is `check_ids()`.

**Generic engine** (no ruleset knowledge): rooms, movement and path costs, sight and cover geometry, surfaces,
turn order loop, AI turn structure, dialogue/cutscene/quest flow, the condition language, inventory, shops,
saves, editors and art.

**Still 5e-only** (see `docs/ruleset_next.md`): `Unit` fields (six scores, proficient saves/skills, spell slots,
class levels, `recalc_stats`, `catch_up`, save format), damage riders in `combat.gd` (Sneak Attack, Savage
Attacker, Divine Smite...), the status vocabulary, the creator/level-up/spellbook screens (reached through
`ui_path`), and every rule module: they load only if `supports_module(id)` is true, and all six are 5e modules.

### Basic Roleplaying (BRP), custom system `brp`
The custom system `data/systems/brp` (ORC License, see `docs/licenses_brp.md`) on the custom ruleset's `percentile` family
(`scripts/rulesets/custom/percentile.gd`, docs/system_format.md "Percentile skills"): characteristics are `stats`, skills carry
a base chance, professions are `classes`, the tables are the `percentile` section; `units`/`abilities`/`items`/`statuses.json`
(ids `brp_*`) and `encounters.json` sit beside it. Run it with `-- --ruleset custom --system brp` or the `brp_horror` adventure.
- d100 roll-under: critical (1/20 of skill), special (1/5), success, failure, fumble; 01-05 always succeed, 96-00 fail.
- STR CON SIZ INT POW DEX APP; HP = (CON+SIZ)/2; damage bonus from STR+SIZ; armour points subtract from damage
  (criticals ignore it); specials roll the weapon dice again.
- Attacks roll the ability's `"skill"`; the target parries (melee, `"parry"` skill) or dodges; it works if its success
  level is at least the attack's; each extra defence before the defender's next turn is at -30%.
- 5e content runs too: dialogue skills map through `percentile.skill_map` (persuasion -> Persuade), a DC becomes
  Easy / Normal / Difficult, saves are resistance rolls (50 + 5 x (stat - DC)), 5e stat blocks borrow their scores.
- Experience: successful rolls tick skills; at a long rest each ticked skill improves by 1d6 if d100 beats it.
- Sanity (POW x 5): dialogue event `{"type": "ruleset", "sanity": ["0", "1d4"]}`, items `"use": {"ruleset": {"sanity": "1d3"}}`.
- Creator: `scenes/brp_creator.tscn` (`scripts/rulesets/custom/percentile_creator.gd`; roll characteristics, profession, 250 profession + INT x 10 personal points).
- No levels, no spellbook (the menu hides them); spells are per-rest abilities (Heal, Protection). Only the `terrain` module runs (system.json `"modules"`).
- New shared hooks (5e keeps its behaviour): `recalc`, `on_long_rest`, `start_party`, `damage_mod`, `final_damage`,
  `stat_save`, `item_use`, `dialogue_event`, `die_faces`/`dc_text`/`dc_hint`/`bonus_text`/`roll_text*`. `Unit.rs` is
  ruleset-owned saved state (`to_save()["rs"]`, `{}` in older saves).
- Tests: `-- --smoke --ruleset custom --system brp` (rule checks + an encounter, ends "[brp] DONE");
  `-- --adventure brp_horror --brp-test` (creator, three rooms, ends "[brp-adv] RESULT").
  Rooms: `tools/build_brp_rooms.tscn` builds only `rooms/brp_*.tscn`.

### PbtA (custom systems `pbta_<pack>`, Dungeon World SRD, CC-BY 3.0)
Powered-by-the-Apocalypse runs on the data-driven custom ruleset: every genre is a system in `data/systems/pbta_<pack>/`
(hunters, capes, neon, ashlands, hearth; see docs/system_format.md "PbtA as data"). 2d6 + stat, 10+ / 7-9 (dialogue
`"partial"`) / 6-; moves are skills, GM moves are enemy turns, armor soaks damage (less `piercing`), trackers are
clocks/resources. Shared `pbta_*` abilities, items and statuses stay in `data/rulesets/pbta/`. Saves with ruleset `pbta`
migrate to custom/pbta_<pack>. Tests: `-- --adventure pbta_hunters --pbta-pack-smoke` ("DONE 5/5"),
`-- --adventure pbta_hunters --hunt-test`. Attribution: `data/rulesets/pbta/LICENSE.md`.

### 24XX (custom system `24xx`, Jason Tocci, CC BY 4.0)
24XX runs on the data-driven custom ruleset: `data/systems/24xx/` holds the rules (`system.json`, editable in Story >
Systems) and its content (items, abilities, statuses, units) with the Derelict careers, threats and alarm tracker. One d6,
steps up/down keep the best/worst of extra dice (capped at +-2); 5-6 full, 3-4 partial, 1-2 fail; Edge rerolls a failure.
Adventure `24xx_derelict` ("Dead Air": dock, hold, engine room, bridge; `tools/build_24xx_rooms.tscn` writes only
`rooms/24xx_derelict_*.tscn`). Test: `-- --adventure 24xx_derelict --custom-test`. 24XX rules are CC BY Jason Tocci
(`data/systems/24xx/LICENSE.md`). The old coded ruleset (`scripts/rulesets/24xx`) was retired.

### Custom systems (`custom`): bring your own rules as data
`scripts/rulesets/custom/ruleset.gd` implements the whole interface from a **system file**,
`data/systems/<system>/system.json` (format: `docs/system_format.md`), plus optional `units/abilities/items/statuses.json`
in the same folder (merged like packs; ids start `<system>_`). An adventure picks one: `"ruleset": "custom", "system": "<id>"`
(or `--system <id>`). The file covers meta/licence, stats, skills, descriptor tags, a dice model (`pool_keep`, `sum`, `count`,
`fate`), ordered result bands (critical/success/partial/fail/fumble), a difficulty ladder or target, resources (hp + meters with
automatic spends), harm, combat style, trackers, advancement with a level-up screen for its grants, named pick lists, and a character creator built from
ordered steps (name/look, class, background, stats by array/point buy/fixed/roll, skills, descriptor tags, gear, picks,
starting resources, free text). The validator checks every system file by
field. Shipped: `24xx_data` (24XX re-expressed; adventure `24xx_derelict` reuses the 24XX rooms and dialogue) and
`fu_classic` (FU: The Freeform, Universal Roleplaying Game by Nathan Russell, CC BY 4.0; dice, descriptors and its creator).
Test: `-- --adventure 24xx_derelict --custom-test` ("[custom] RESULT ... done=true").

### Ironsworn (custom system `ironsworn`, Shawn Tomkin, CC BY 4.0)
Runs on the custom ruleset as `data/systems/ironsworn` (`resolution.family: "challenge"`, docs/system_format.md "Action and
challenge dice"). Action roll: d6 + stat + adds vs two d10 (strong / weak / miss; a weak hit goes to a dialogue choice's
`"partial"`). Momentum is burned automatically when it improves the result. Moves are `skills`, assets a `lists` entry set,
oracles `oracles` (from Datasworn, CC-BY-4.0 entries only). Dialogue checks name a move (`face_danger`, `compel`...); events
are `{"type": "ruleset", "do": "swear_vow" | "mark_progress" | "progress_roll" | "oracle" | "meter", "vow": ...}`.
Combat: Strike marks progress on the threat's track (its HP = 40 ticks; harm x rank ticks, +1 harm on a strong hit), End
the Fight is a progress roll that ends it; a threat's turn is the target's Clash. Health is the hp resource; spirit, supply
and momentum are flag meters. Creator: the custom one (archetype, 3/2/2/1/1, three assets). Adventure `ironsworn` (hollow,
trail, ford, barrow; `tools/build_ironsworn_rooms.tscn` writes only `rooms/ironsworn_*.tscn`). Test:
`-- --adventure ironsworn --ironsworn-test` ("[ironsworn] rules: ... PASS", "[ironsworn] RESULT").
Attribution: `data/systems/ironsworn/LICENSE.md`.

### Lancer (`lancer`, unofficial)
A small tactical mech ruleset: d20 + bonus vs Evasion (E-Defense for tech), accuracy and difficulty as the highest of N d6,
HP with structure and stress tables, heat, armor, Overcharge, Barrage and Stabilize. Pilot and mech are one unit (frame +
HASE + grit; the four HASE values ride on STR/DEX/INT/CON). Dialogue checks name pilot triggers (+2 per rank) or HASE stats and
every check targets 10 (DC 13/16/19 = 1/2/3 difficulty dice). It is the custom ruleset's `lancer` family
(`scripts/rulesets/custom/lancer.gd`, docs/system_format.md "Lancer") with the system `data/systems/ln/` (ids `ln_*`;
system.json's `lancer` section: frames, NPC classes, HASE presets, talents, structure/stress tables). It added the shared hooks `order_turns`, `can_use_ability`, `on_zero_hp`, `can_level_up`,
`hud_line`, `unit_label`, the `"full"` action cost and the `ability_used` / `combat_end` / `ai_turn` events (see
`docs/ruleset_layer.md`). Adventure `lancer` ("Relay Station": dock, yard, relay, core; `tools/build_lancer_rooms.tscn` writes only
`rooms/ln_*.tscn`). Test: `-- --adventure lancer --lancer-test` ("[lancer] RESULT"). All rule text is our own wording and the
numbers are our reading of the game (see `docs/wip_lancer.md` for what is uncertain).
This is unofficial work published via the Lancer Third Party License. Lancer is copyright Massif Press. No Massif Press text, art or logos are used.

### Do Anything (system `shoes`, inspired by "I roll to see if I have shoes on!")
A data system: `data/systems/shoes/system.json` (`"ruleset": "custom", "system": "shoes"`), run by the custom ruleset's
`opposed_pool` family (`scripts/rulesets/custom/learned_pool.gd`; format in `docs/system_format.md`).
Skills from play. A check rolls d6s equal to the matching skill level; the higher total beats an opposing roll
(a DC becomes opposing dice: DC 10 = 2d6; ties lose). Everyone starts with "Do Anything 1". A dialogue check or an
interactable (door/trap data) may carry `"learn": "<Skill Name>"` (default: the check id, prettified): if every die
shows 6 the character learns it one level higher than the skill rolled; a failed roll gives 1 XP, and XP is spent
automatically (1 per non-six die) to turn dice into sixes, only to earn that skill. Never in combat.
**Matching:** a skill stores tags `[slug(name), check id, aliases of the id]`; a check looks for `[slug(learn), check id,
aliases]`; the highest-level skill sharing a tag is rolled (ties: learned later), else Do Anything. 
`learning.aliases` maps 5e ids (persuasion -> social, athletics -> brawn + combat...). Combat: opposed rolls with the best `combat`
skill (else Do Anything) vs the target's; enemies roll `threat` dice; damage = margin, 1..6. State: `Unit.rs`
(`skills`, `xp`; `threat` for monsters). 5e adventures run (stat blocks get threat from HP). Sheet shows skills in the
PartyMenu. Demo: adventure `shoes_demo` (`tools/build_shoes_rooms.tscn` writes only `rooms/shoes_*.tscn`).
Test: `-- --adventure shoes_demo --shoes-test` ("[shoes] RESULT"). Attribution: `data/systems/shoes/LICENSE.md`.

**Mouse heist** (adventure `mouse_heist`, "The Cheese Caper"): a longer shoes adventure. A mouse crew steals the prize cheese from a
village spring festival across four rooms: `shoes_heist_burrow` (briefing, practice objects), `shoes_heist_festival` (distract the
crowd, stalls, a guard dog, the cellar grate), `shoes_heist_pantry` (cat, mousetrap, vault, the Grand Wheel) and `shoes_heist_escape`
(owl, obstacles, the getaway hole). Almost every object is a `talk` interactable (`heist_*` kinds in `data/interactables.json`, each
naming its `data/dialogue/heist_*.json`) whose checks carry `"learn"` names, so failing and fluking teach silly skills. Results end the
talk, so objects can be retried; no gate depends on a lucky roll (every door/talk has a fallback that costs `heist_alarm`, a counter the
ending reads). Crew and townsfolk: `data/systems/shoes/units.json` (mouse look = appearance head `mouse`; in the creator pick
the Mouse head in the Look tab). All story text is `[PLACEHOLDER] (beat: ...)`. Rooms: `tools/build_heist_rooms.tscn` writes only
`rooms/shoes_heist_*.tscn` (`-- shoes_heist_pantry` rebuilds one; it overwrites hand edits). Test: `-- --adventure mouse_heist --heist-test`
("[heist] RESULT ... done=true"). The validator also checks interactable `dialogue` files and dialogue `open_door`/`disarm_trap`/`spring_trap` uids.

### Forged in the Dark (`fitd`, Blades in the Dark SRD, CC-BY 3.0)
The custom ruleset's `fitd` family (`scripts/rulesets/custom/fitd_core.gd`, docs/system_format.md "Forged in the Dark")
with a vampire hack as the system `data/systems/fitd/` (system.json's `fitd` section: rules, playbooks, crews, clocks; a
crime or heist hack is another system folder, no code). Action rolls are d6 pools: highest die 6 full, two 6s critical, 4-5 partial (dialogue `"partial"`), 1-3 bad
(zero dots: roll two, keep the lowest). Position (controlled / risky / desperate; a dialogue `"dc"` of 10 / 15 / above) and
effect set the cost and the result. **Tactical layer:** a PC turn is one action roll, effect ticks the threat's clock (its HP),
a partial or bad result lets the target hit back (harm by position, resisted for stress; armor once per fight); a threat's turn
is a GM move that inflicts harm. Stress past the max is trauma; rest clears stress and eases harm; desperate rolls and
dialogue events mark XP. Dialogue events: `{"type": "ruleset", "do": "clock" | "xp" | "stress" | "downtime" | "crew" |
"engagement" | "bargain"}` (a devil's bargain: +1d on the next roll, paid with a clock tick or stress). Creator: `scenes/fitd_creator.tscn` (playbook, special, vice, crew, action dots). Adventure `fitd_vampires`
(haven, streets, chapel, vault; `tools/build_fitd_rooms.tscn` writes only `rooms/fitd_*.tscn`). Test:
`-- --adventure fitd_vampires --fitd-test` ("[fitd] RESULT"). Rules are in our own words; the SRD attribution is in
`data/systems/fitd/LICENSE.md` and the Credits screen. Details: `docs/ruleset_fitd.md`.

### Fate (Fate Core System SRD, CC BY 3.0): custom system `msr`, Majestic (superheroes)
The Fate engine runs on the custom ruleset's `fate_core` family (`scripts/rulesets/custom/fate_core.gd`, docs/system_format.md
"Fate Core"); a genre is a system folder: `data/systems/msr/` (`system.json`: approaches as `stats`, the `fate_core` section with
the approach array, stunts, archetypes, consequence sizes and the ladder; plus units/abilities/items/statuses, ids `msr_`).
An adventure names it: `"ruleset": "custom", "system": "msr"`.
- **Rolls:** 4dF + approach rating (+ stunt) against a ladder difficulty (dialogue `"dc": 2` = Fair, 3 = Good...). Shifts >= 0
  succeeds, 3+ is style, a tie is success at a cost (the choice's `"partial"` node). Dialogue checks open a roll screen:
  invoke an aspect for +2 or a reroll (1 fate point each). Elsewhere fate points are spent automatically, only to turn a miss into a hit.
- **Four actions:** Overcome (dialogue/interactable checks), Create an Advantage (a check's `advantage_if` = +2), Attack and Defend
  (every attack is an opposed roll against the defender's better of the `defend_with` approaches; harm = shifts + the
  ability's `harm`, +1 on style).
- **Aspects, compels, fate points:** heroes carry aspects (high concept, trouble, powers...); a dialogue event
  `{"type": "ruleset", "do": "compel", "aspect": 1}` gives a fate point; a long rest refreshes them. **Stunts:** `+2` to an
  ability naming `"stunt": id`, or (`"checks": true`) to checks of its approaches.
- **Stress and consequences:** stress is the unit's hp; at zero a mild / moderate / severe consequence absorbs 2 / 4 / 6 first; with none
  left the unit is taken out. Rest clears stress, steps consequences down, each one recovered is a growth point. **Milestones:**
  the party menu's level-up button spends growth (growth = recovered consequences + one per `fate_core.growth_xp` of party XP) to raise an
  approach or learn a stunt. State is `Unit.rs` (`fp`, `cons`, `growth`, `spent`, `up`, `stunts`).
- Units carry a `"fate"` block (hero: approaches, aspects, stunts; threat: `rating`). Creator: its own scene
  (`scenes/fate_creator.tscn`, `scripts/rulesets/custom/fate_creator.gd`): archetype, approach array, three aspects.
- Majestic adventure `majestic` (street, warehouse, lab, rooftop; `tools/build_msr_rooms.tscn` writes only `rooms/msr_*.tscn`;
  content ids start `msr_`). Test: `-- --adventure majestic --majestic-test` ("[majestic] RESULT").
- **Attribution:** `data/systems/msr/LICENSE.md`. The Majestic Superheroic Roleplaying SRD itself was not available, so its
  attribution is still pending and no text from it is used.

**Adding a ruleset:** make `scripts/rulesets/<id>/ruleset.gd` extending `Ruleset`, override what differs,
list its tables, add its validation, then set `"ruleset": "<id>"` in rules.json.

## Rule modules (optional rules)

Base engine vs add-ons: modules live in `scripts/modules/<id>/module.gd` (extend `RuleModule`) and are switched on in `rules.json -> modules`.
A module only loads when the active ruleset supports it (`Ruleset.supports_module`); all modules below are 5e modules.
They hook into events the base fires: `unit_abilities`, `perform_special`, `after_move`, `round_start`, `ai_special`, `dialogue_event`
(documented at the top of `autoload/rules.gd`). To add a house rule, make a folder, write `register()`, and turn it on.

### Shove (`modules.shove`)
Everyone can shove an adjacent creature: an Athletics check against the target's better of Athletics or Acrobatics.
- `"mode": "bg3"`: **bonus action**, push 1.5 m + 0.5 m per STR modifier.
- `"mode": "5e"`: costs the **action**, flat 1.5 m.
Slamming into a wall knocks the target prone with 1d4 damage. Landing in fire burns them. The AI shoves when there's a hazard or wall behind you.
The mode can also be toggled live in the F1 dev overlay.

### Clash (`modules.clash`, data in `data/clashes.json`)
Off in the 5e demo since Dec 2026 (no clashes ship); the module stays for other content.
Big forced roll-offs between two champions:
- A clash is **armed** while its `when` condition is true and hasn't happened yet.
- It **fires** on `adjacent`, `round_start`, `hp_below`, or a dialogue event `{"type": "clash", "id": ...}`.
- The fight freezes for the full-screen sequence: letterbox, anime speed lines, portraits slam in, **CLASH!**, best-of-N opposed rolls, then the winner's **ult** (name, color, attack frames, flash and shake).
- **Outcomes usually end the conflict:** `surrender`, `defeat`, `flee`, `retreat`, or `none`. They can also do damage, apply statuses, set flags, give XP, and play a dialogue afterwards.


## Dev overlay (F1)
View and set flags, evaluate conditions, add XP or gold, heal, toggle shove mode, fire any clash, jump rooms.
Gate or remove it before release.

## Character sprites

Units use 2D sprite sheets from **LPC (Liberated Pixel Cup)**, a large free library of compatible character layers.
They're animated billboards: idle, walk, slash, spellcast, shoot, and hurt (fall down).
Each unit picks the frame row facing the camera, so rotating the camera turns the sprites too.

- `data/sprites.json`: the frame map (atlas path, frame size, each animation's row, frame count, fps, loop).
  Any sheet laid out the same way works (frames in columns; 4 rows for up/left/down/right, or 1 row): write an entry by hand.
- A unit uses the sheet whose id matches its `units.json` key, or set `"sprite": "<id>"` to share one. Units without a sheet fall back to the placeholder art.
- Abilities choose the animation with `"anim"` in `abilities.json`.
- **Make or change characters:** edit `data/lpc_characters.json` (layers + `tint`/`hue` recolors), then:
  ```
  git clone --depth 1 https://github.com/LiberatedPixelCup/Universal-LPC-Spritesheet-Character-Generator lpc
  python3 tools/lpc_compose.py --lpc lpc        # needs Python with Pillow + numpy
  ```
  The repo has thousands of layers (hair styles, armor, robes, hats, weapons, non-human heads). Browse them in its web generator
  and copy layer paths into a recipe.
- **License:** LPC art is **CC-BY-SA 3.0 / GPL 3.0 / OGA-BY 3.0**. You must credit the artists: `art/sprites/CREDITS.md`
  is generated with the authors and sources for every layer used, so ship it or put it in your credits screen. Share-alike applies to
  the sprite art (and edits of it), not to your game code. Read the licenses before a commercial release.

## Items, equipment and statuses

Everything is data, like RPG Maker's database:

- `data/items.json`: `slot` is weapon / armor / accessory / consumable.
  - `mods`: stat changes (`hp ac speed str dex hit dmg`)
  - `grants`: abilities while equipped (e.g. the Fire Wand gives Fire Bolt)
  - `passives`: statuses while equipped (e.g. the ring gives Regeneration)
  - `resist`: elements that do half damage
  - `use`: consumable effect: `heal`, `status` + `rounds`, `cure`. Healing a downed ally revives them.
  - `ability`: a consumable thrown from the action bar (Firebomb). It shows on every party member's bar while you have one, and each throw uses one up.
- `data/statuses.json`: `mods`, `resist`, `on_turn_start` (`heal` / `damage` + `element`). Timed statuses count down at the start of the bearer's turn, and every 6 s while exploring.
- `data/abilities.json` gained `auto_hit`, `apply_status` + `status_rounds`, and `consumes`.
- `data/units.json`: `equipment` sets starting gear, and `loot` is what an enemy drops (once, since the dead list remembers).
- `data/start.json`: the new-game inventory.
- The inventory is shared by the party. Equipment is per character and can't be changed during combat.
  Inventory, equipment and timed statuses are all saved.

## Loot, chests, shops, camp

- **Gold:** `"gold"` works as an item id in loot, chest contents and shops. The starting amount is in `data/start.json`.
- **Chests:** place an **Object** with kind `chest`, and type its contents in the Inspector as `healing_potion:2, gold:30`.
  While exploring, click it and the leader walks over and loots it. Opened chests stay opened.
- **Ground drops:** when an enemy dies, its `loot` plus any carried `items` it didn't use drop as a bag you click to pick up.
  **Drop one** in the Inventory tab puts an item on the floor. Bags are saved with the room.
- **Shops:** `data/shops.json` sets the stock (`-1` = unlimited) and `sell_ratio`. Prices are each item's `price` in `items.json`, and items without a price can't be sold.
  A dialogue choice opens a shop with the event `{"type": "open_shop", "shop": "<id>"}` (see `data/dialogue/merchant.json`). Stock changes are saved.
- **Enemy items:** add `"items": {...}` to a unit in `units.json`. Enemies drink healing items when badly hurt, and throw bag items that have an `ability` (firebombs).
  The AI avoids splashing its allies with fire, and is happy to catch extra enemies.
- **Camp / long rest:** System tab, **Make camp**, or the dialogue event `{"type": "camp"}`. You can't camp mid-fight or with enemies in the room.
  It's a short cutscene: fade out, the party sits around a fire on a small set with an orbiting camera, `data/dialogue/camp.json` plays (it can branch on story flags), then a full heal and timed statuses cleared.
  Restyle it in `scripts/camp_scene.gd`: `_build_set()` and the constants at the top.

## Game over screen

`scripts/game_over.gd`: change the constants at the top (title, subtitle, colors, fade), or replace `_build()` with your own scene.
It offers Load last save, Restart (new game) and Quit.

## Building rooms in the editor

Rooms are ordinary scenes in `rooms/`. The room id is the file name. Use the **PSX Room** panel (under the Inspector):

1. Type an id in the box (e.g. `room_c`) and click **New room**. You get a floor, a navmesh region and a `start` spawn point.
2. **Floor / Wall / Pillar / Crate** add blockout geometry where the 3D view is looking, snapped to 0.5 m.
   Resize it with the orange handles and move it with W. Turn on grid snap (Y) in the 3D toolbar.
3. **Unit / Surface / Object / Spawn point / Exit** add content. Set it up in the Inspector. The dropdowns are filled
   from `data/*.json`, `data/dialogue/` and the room files, so new data shows up automatically.
   - Units show their sprite, role and sight radius (red disc). Objects show their area of effect.
   - Exits pick a target room and the spawn point to arrive at.
4. **Validate** checks for a `start` spawn, unknown ids, missing dialogue files, and exits pointing at rooms or spawns that don't exist.
5. **Save** (Ctrl+S). The navmesh re-bakes automatically when you save.
6. **F6** plays the room straight away with the full party.

Each node's name is its save id (`room_b_Chandelier`), so rename units and objects before people have save files, not after.
Everything is a normal node, so Ctrl+D duplicate, undo and copy-paste between rooms all work.

## File map

```
autoload/game_state.gd       flags, data tables, per-room persistence, save/load
autoload/dialogue_manager.gd JSON dialogue box (swap for Dialogic/Ink later, see below)
scripts/main.gd              viewport, party, room loading, modes, player input, picking
scripts/rulesets/            Ruleset interface (ruleset.gd) + dnd5e/: checks, attacks, saves, advancement, 5e validation
scripts/combat.gd            initiative, turns, plan/execute move, abilities, end conditions
scripts/move_rules.gd        0.5 m step path costing over the navmesh (surfaces, occupancy)
scripts/ai_controller.gd     strategy role -> utility scoring -> fallback chain
scripts/interactable.gd      smart objects: advertise() for AI, trigger() for everyone
scripts/surface.gd           mud/oil/fire discs; reactions come from data
scripts/room.gd              room base: reads placed nodes, navmesh, spawning, F6 hand-off
scripts/room_nodes/          PSXBlock + UnitSpawn/SurfaceSpawn/InteractableSpawn/SpawnPoint/RoomExit
scripts/game_data.gd         JSON access that also works in the editor (dropdowns, previews)
addons/psx_room_tools/       the PSX Room editor panel
rooms/*.tscn                 the rooms (edit these in Godot)
tools/build_demo_rooms.*     generated the two demo rooms; not needed for new ones
scripts/unit.gd              stats, equipment, statuses, path following
scripts/sprite_animator.gd   directional sprite-sheet animation on a billboard
art/sprites/                 composed LPC character sheets + CREDITS.md
tools/lpc_compose.py         builds art/sprites from LPC layers + data/lpc_characters.json
tools/lpc_creatures.py       repacks LPC creature sheets (wolf, spider, bat, ghost) into the sprite layout
tools/srd_monsters.py        dev-only: SRD 5.2.1/5.1 stat blocks (5e-database) -> units/abilities/statuses.json
scripts/camera_rig.gd        orthographic iso camera, 90° rotation
scripts/hud.gd               status, initiative, log, action bar, unit name tags
scripts/pause_menu.gd        Party (sheet + equipment) / Inventory / System tabs
scripts/item_rules.gd        using consumables, item and character descriptions
scripts/game_over.gd         game over overlay
scripts/shop_menu.gd         buy/sell screen
scripts/camp_scene.gd        campfire long-rest cutscene
scripts/level_up_dialog.gd   level-up screen
scripts/dev_overlay.gd       F1 developer tools
autoload/rules.gd            rules core, condition language, module loader
scripts/modules/             rule modules (shove, clash)
scripts/path_preview.gd      path line and range rings
shaders/psx.gdshader         vertex snap, affine UVs, vertex lighting, color depth
shaders/psx_post.gdshader    Bayer dither + quantize on the 320x240 image
data/*.json                  units, abilities, surfaces (+ reactions), interactables
data/dialogue/*.json         conversations
```

## Adding content (no code needed)

- **New unit:** add an entry to `data/units.json`. It then appears in the UnitSpawn dropdown.
- **New ability:** add it to `data/abilities.json` (`type` attack/heal, `range`, `damage`, optional `surface`), then list it on a unit.
- **New surface or reaction:** add to `data/surfaces.json`. `"reactions": {"fire": {"oil": "fire"}}` means fire placed on oil turns the oil into fire, and it chains.
- **New trick object:** add to `data/interactables.json` and place it with **Object**. The AI picks it up through `advertise()` automatically.
  (New *visuals* go in `Interactable._build_visual()`.)
- **New dialogue:** add a JSON file in `data/dialogue/` (the format is documented at the top of `dialogue_manager.gd`), then set `"dialogue": "<id>"` on a unit.
- **New room:** PSX Room panel, then **New room** (see above). No registration needed.

## AI roles (set per unit in room defs)

Idle wandering: give a unit `"wander": <metres>` in units.json, or set **Wander** on its UnitSpawn in the room (-1 = use the unit's value, 0 = stand still). While the party explores, it strolls to random reachable spots within that radius of where it was placed, pausing 3–8 s between walks, and holds still (facing you) when the party comes within talking distance, during dialogue and in fights.

`aggressive` (default) · `ranged` (keeps distance) · `trickster` (big bonus for hitting 2+ foes with environment objects) · `cautious` (flees under 25% HP) · `hold` (stays put).
Every enemy shares a 2-round cooldown on environment tricks, so they stay rare. Tune it in `ai_controller.gd`.

## Swapping in Dialogic 2 later

Gameplay only uses `Dialogue.start(id)`, `Dialogue.finished`, and `Dialogue.event_triggered(dict)`.
To switch, change `dialogue_manager.gd` to call `Dialogic.start(id)`, forward `Dialogic.timeline_ended` to `finished`,
and forward `Dialogic.signal_event` to `event_triggered`. Point Dialogic's variables at `GameState.flags`, or sync the two.

## Testing

- `godot --headless --path . -- --smoke` ends with the **Phase 1 gate**: 29 `[P1]` checks (validator, audio, controls, settings, save slots, cutscene, quests, door/key, traps, stealth, high ground, cover, reactions, spell slots, quest completion, journal) that must all PASS.
- The same command also runs both fights with the AI controlling both sides, including the dialogue-triggered fight and a save/load, then quits. Use it to check nothing broke after a change.
- `godot --path . -- --shot` renders a frame to `screenshot.png` and quits. Add `party`, `inventory`, `gameover`, `shop`, `camp`, `rotate`, `levelup`, `check`, `clash`, `ult`, `journal` or `settings`, or `room=<id>` (plus `sneak`, `lock`, `tower`) to capture those screens.
- Adventure tests: `-- --adventure <id> --<name>-test` (see `scripts/tests/`), and `--reach-test room,room` to check every interactable is reachable.
- `godot --editor --path . -- --psx-plugin-selftest` runs the panel's buttons, then saves `rooms/selftest_room.tscn` (delete it afterwards).

## Known gaps / next steps

- Surprise only comes from attacking out of combat. Being spotted gives nobody surprise, and units can't join a fight mid-combat yet. Downed party members get back up at 1 HP after a win.
- Balance is untested. The chandelier (3d6) can wipe a level-1 party, so treat the numbers as placeholders.
- No locked chests or keys yet, and merchants don't restock over time.
- Not yet: multiclassing, upcasting spells, patrol routes for guards, portraits/expressions in dialogue, floating damage numbers, positional (3D) audio.
- Room B is often a loss for the AI-controlled party in the smoke test (the chandelier plus firebombs). Treat the numbers as placeholders.
- Turn order isn't shown as portraits, and there are no floating damage numbers (`Unit.update_label()` is the hook for those).
- Units don't block each other's paths. You just can't end a move on top of another unit.
- Party splitting is "option 1" (always together), but positions are stored per unit so splitting can be added later.
- Geometry is CSG blockout. For final art, model rooms in Blender and import them, keeping them under `Geometry` with collision so they still bake into the navmesh.

## Character creator
New game opens `scenes/character_creator.tscn`, where you set the name, body type, class, 27-point buy, 2 extra skills and look. The look is built from stacked LPC layers tinted on the GPU (`shaders/layered_sprite*.gdshader`). The player is unit id `"player"` and takes the place of the companion who shares their class. The player is saved in the save file (save v3).
- Add looks in `data/appearance.json`, then run `python3 tools/lpc_layers.py --lpc <lpc checkout>` to export `art/layers/`. The validator flags any missing sheet.
- Species (15, in `data/appearance.json` under `species`) set the head, ears, horns, tail, skin swatches, sprite height, speed and resistances. Trait text is `[PLACEHOLDER]` for you to write.
- To refer to the protagonist in data, use `"player"`, e.g. a clash `"a"` or a dialogue check `"who"`.
- Downed party members outside combat: control passes to the next standing member. Click the downed member to walk over and help them up at 1 HP.

## Importing assets (LPC / OpenGameArt packs)
**In the editor (no terminal):** PSX Room panel → **Import** tab → *Choose downloaded folder…* → fill in who made it and the license → *Import*. New props show up in the **Props** tab (click to place), textures in the **Paint** tab (select blocks, click to paint). Nothing else to install. ffmpeg is optional (converts FLAC music, shrinks sound effects with `psx_audio`).

Already imported: LPC castle floors/walls, dungeon/sewer/lava/grass/dirt/water textures (349), LPC furniture and objects as props (82: barrels, chests, beds, chairs, shelves, stoves, signs, torches), CC0 combat/UI sounds and music.

**From the terminal:**
1. Make `import/<pack name>/` and put the downloaded files in it (this folder is git-ignored).
2. Run `godot --headless --path . --script res://tools/import_assets.gd` (add `-- --pack <name>` for one pack). The first time, it writes `import/<pack>/pack.json`, pre-filled from any credits file it finds. Fill in `authors` and `license`, then run it again.
3. Run `godot --headless --import --path .`, or just switch to the editor.

| You drop in | It becomes | Use it as |
|---|---|---|
| LPC character sheet (832 px wide) | `art/sprites/<id>.png` + `data/sprites.json` | `"sprite": "<id>"` in units.json |
| Icon grid (path mentions icon/item) | `art/icons/<id>.png` + `data/icons.json` | `"icon": "<id>:<name>"` in items.json |
| Tileset (path mentions tile/terrain/wall/floor) | one texture per solid tile in `art/textures/<id>/` | PSX Room panel → Paint tab |
| Object sheet (path mentions object/prop/furniture/interior) | one prop per object in `art/props/<id>/` + `data/props.json` | PSX Room panel → Props tab; or an Object marker's `prop` field for chest/barrel art |
| 3D model (`.glb`, `.gltf`, `.obj`) | `art/models/<pack>/` (textures come along) + `data/props.json` | Props tab, style `model`; `model_scale` in pack.json resizes |
| Music (music/bgm folder, or 15 s or longer) | `audio/music/` + `data/audio.json` (loops) | `"music": "<id>"` |
| Sound effect | `audio/sfx/` + `data/audio.json` | `Audio.sfx("<id>")`. Map a file to an existing id in pack.json `"sfx"` to replace that placeholder sound |

Notes:
- If auto-sorting guesses wrong, set `"kinds"` in pack.json, e.g. `{"ui/*.png": "icons", "junk/*": "skip"}`.
- Other pack.json options: `"names"` for icon and tile names, `"tile_size"`, `"icon_size"`, `"prefix"` and `"psx_colors"`.
- Credits are recorded in `data/assets.json` and shown on the Credits screen. The data check fails if a pack has no author or licence, or if a file sits in `art/icons`, `art/textures` or `audio/` without coming through the importer.
- Equipment can change how the creator-made character looks: add `"visual": {"armor": "plate", "colors": {"armor": "#9aa0b0"}}` to an item in items.json.

## Writing dialogue, cutscenes and quests (Story screen)
Click **Story** at the top of the Godot editor (next to 2D / 3D / Script). Its tabs include Dialogue, Cutscenes, Quests, Flag quests, Adventures, Events and the database tabs.

**Cutscenes:** a list of steps played top to bottom: lines of dialogue, a whole conversation, camera moves (look at a character, zoom, turn), walks, turns, animations, pauses, fades, cinematic mode, flags, sounds, music. Add steps from the dropdown, reorder with the arrows, and click Test in game. Plays-once flag and an optional condition at the top. Characters are picked from the units placed in your rooms.

**Quests:** staged quests in `data/quests/<id>.json`: stages with journal text, objectives that tick from conditions, rewards on each stage and on completion, start / fail conditions; events start, advance, complete or fail them (COOKBOOK › Quests).

**Flag quests:** the older format (`data/quests.json`): name, stage flag, journal text per stage (1, 2, 3..., done, failed), and optional automatic moves ("when room_c_cleared, go to done"). A quest moves when its flag is set from anywhere.

**Factions:** `data/factions.json` (Story › Factions): affinity flags `faction_<id>`, members by allegiance, hostility and shop prices (COOKBOOK › Factions and prices).

**Dialogue:**
- **Left:** your conversations. Type a name and click **New** to start one.
- **Middle:** the lines in the open conversation. ★ marks the first line. Lines with a problem show in red.
- **Right:** the selected line. Who says it, what they say, and then either "Go to" another line or a list of choices. Each choice can roll a skill check with pass/fail lines.
  - Every "go to" dropdown has **+ new line...**, which creates the next line and takes you to it, so you can write a conversation top to bottom.
  - Effects: set flags, add to numbers (approval), give XP, give items or gold.
  - When the conversation ends you can start a fight, open a shop, make camp, play a cutscene or start a clash.
- It saves as you type. **Problems** lists broken links, empty choices, unknown skills and lines nothing leads to.
- **Test in game** plays the game straight into this conversation.
- To make a character use it, select their Unit in a room and type the conversation's name in `dialogue`.

The files are ordinary `data/dialogue/*.json`, so hand-editing still works.

## Props and the rotating camera
Every prop has a **style** (`data/props.json`, or per placed copy in the Inspector):
- **box**: furniture. The LPC sprite is folded into a low-poly box: the top `top_px` rows become the lid, the rest the front/back, the edge columns the sides. Turns correctly with the camera. If a box looks too tall or too flat, drag **Top Px** in the Inspector.
- **billboard**: round or thin things (barrels, buckets, torches, plants) that look the same from every side; always face the camera.
- **floor**: rugs, puddles, flat clutter; lies on the ground.
- **model**: an imported 3D model, drawn with the PS1 shader (`shaders/psx_prop.gdshader`).

The importer guesses the style (by name, then shape) and the lid line (the biggest brightness step near the top). Your edits in props.json survive re-imports.

## Classes, backgrounds, feats, deities (SRD 5.2.1)
All 12 SRD classes, levels 1-10, each with its SRD subclass from level 3: Barbarian (Berserker), Bard (Lore), Cleric (Life), Druid (Land), Fighter (Champion), Monk (Open Hand), Paladin (Devotion), Ranger (Hunter), Rogue (Thief), Sorcerer (Draconic), Warlock (Fiend), Wizard (Evoker). Content from the System Reference Document 5.2.1 by Wizards of the Coast, CC-BY-4.0; descriptions are our own short summaries.
- `data/classes.json`: per level `abilities`, `passives`, `choose`, `asi`, and `features` (what the character sheet lists; some say "Sheet only for now", meaning not simulated yet). `pools` are shared resources (rage, focus, inspiration, sorcery, channel, wild_shape, lay_on_hands). `equipment` and `preset` are starting gear and recommended scores.
- Signature mechanics that work in combat: Rage, Reckless Attack, Frenzy, Unarmored Defense, Bardic Inspiration, Cutting Words, Channel Divinity, Wild Shape (temporary HP, beast attack), Martial Arts, Flurry of Blows, Stunning Strike, Lay on Hands, Divine Smite, Sacred Weapon, Hunter's Mark, Colossus Slayer, Sneak Attack, Cunning Action, Steady Aim, Evasion, Innate Sorcery, Quickened Spell, Eldritch Blast beams, Hex, Dark One's Blessing, Sculpt Spells, Extra Attack, and about 30 spells.
- Simplified to fit this game: Bardic Inspiration and Sacred Weapon are flat to-hit bonuses; Aura of Protection covers only the paladin; Warlock pact slots are 3 per long rest (no short rests here); short-rest features recharge on a long rest.
- `data/backgrounds.json`: Acolyte, Criminal, Sage, Soldier: +2/+1 (or +1/+1/+1) to their three stats, 2 skills, an origin feat. Add your own in the same shape.
- `data/feats.json`: the SRD feats that fit (Alert, Magic Initiate, Savage Attacker, Skilled, Grappler, fighting style feats). At levels 4 and 8 the level-up screen offers a feat instead of +2 to a stat.
- `data/deities.json`: your gods (the SRD names none). Clerics and paladins must pick one; the pick becomes the flag `deity_<id>` for dialogue.
- Test any class through the whole demo: `godot --headless --path . --quit-after 90000 -- --smoke --player-class monk`.

## Ability wheel and hotbars
Each character has a 6-slot hotbar, shown in combat and exploration as the wheel in the bottom-left. Keys 1-6 go clockwise from the top; click a slot to select it. Blue rim = bonus action; the number at the rim = slot level, uses or pool left; dim = can't use now. Pick which 6 abilities go on it in the Party tab ("Hotbar"); it's locked during combat, so the choice is made before the fight. The AI is not limited to the hotbar. The log sits top center, newest line brightest. A system can swap the wheel for a big popup `radial` wheel or a `command` menu (`ability_menu`, see docs/COOKBOOK.md); both list all of the character's abilities, and keys 1-6 still use the hotbar.

Props: only plainly boxy furniture (cabinets, shelves, chests, tables, beds) folds into boxes by default; everything else from LPC is a billboard. For real 3D props, Kenney's CC0 mini-dungeon (×1.9) and survival (×2.8) kits are imported: tables, chairs, barrels, chests, pots, banners, columns, tents, campfires, bedrolls, workbenches, crates, signposts, rocks, trees.

## Portraits, the VN stage, start and travel
- **Portraits:** put art in `art/portraits/<id>/<expression>.png` (e.g. `guard/neutral.png`, `guard/angry.png`; any size, drawn pixel-sharp). In dialogue, `"portrait": "guard:angry"`. Leave it blank to use the speaker's name (`"Bandit Lieutenant"` -> `bandit_lieutenant`). Characters with a sprite (every unit, and `player`, the creator character) get an automatic face close-up until you draw one. Optional `data/portraits.json`: name, fallback colour, which sprite to crop. `"#hex"` still works for a plain block.
- **VN stage:** `"stage": {"left": "player", "right": "guard:angry"}` stands figures above the box (drawn art as-is; sprites give the full body). The speaker is lit, the other is dimmed; a later line can change one side or `"stage": "clear"`. The stage clears when the conversation ends. All of this is in the Dialogue tab (portrait picker with thumbnail, stage fields).
- **Start:** `data/start.json` sets the first `room`, `spawn` and starting `flags` (`"chapter": 1`).
- **Travel / chapters (dialogue events):** `{"type": "travel", "room": "room_b", "spawn": "from_a", "text": "Next morning..."}` fades to a card and moves the party; `{"type": "chapter", "title": "Chapter 2", "text": "...", "set": {"chapter": 2}}` shows a title card and sets flags. Both are in the Dialogue tab's "When the conversation ends" list.

## Monsters
`data/units.json` has 38 SRD monsters (goblin, orc, skeleton, zombie, ghoul, wight, troll, ogre, wolf,
giant spider, cultist, guard, knight, priest...). Place one in a room like any unit (`id` = the units.json
key). Fields: `passives` (always-on statuses such as pack_tactics, regen_10, multiattack_N),
`immune` / `vulnerable` / `resists` (damage types; "physical" = weapon damage), `spell_uses`
(spell -> uses per day, 0 = at will), `scale` (sprite height), `role` (default AI role), `srd`
(source, CR, and any traits not simulated). Their attacks are `<monster>_<attack>` abilities with
the stat block's `attack_bonus` or save `dc`.

## Camp
The long-rest scene uses `rooms/camp.tscn`, a normal room: open it and decorate it with the PSX Room
panel (Props, Paint) like any other. The camera circles the scene's origin, so keep the fire there.
Spawn points named `seat_1`, `seat_2`... are where the party sits (in that order); omni lights whose
name starts with `Fire` flicker; the room's music, ambient, sun and background settings set the mood.
The talk is `data/dialogue/camp.json`. Delete the file to fall back to the plain built-in set.

## Party portraits
The HUD shows a portrait per party member down the left edge, with an HP bar; the gold frame is the
leader (or whose turn it is in combat), grey means downed, and clicking one makes them leader.
Faces come from the same place as dialogue portraits: `art/portraits/<unit id>/neutral.png` if you've
drawn one (the creator character's id is `player`), otherwise a close-up of the character's sprite.
In dialogue, leave a line's portrait blank and the speaker's name finds it (the player's chosen name
finds `player`).

## Companions and recruitment
`data/start.json`: `companions` travel with the player at the start (up to 3); `roster` are already
recruited and wait at camp. Every class has a companion in `units.json` (sprite = its id). At camp,
"[Change the party]" opens the party screen; whoever stays behind keeps their HP, gear and progress
(saved as `bench`). The unit the player was made from is never offered (no twins); companions of the same class are.
Recruit in dialogue with `"event": {"type": "recruit", "unit": "warlock"}`: they join if there's room,
otherwise they wait at camp; the room's copy of them leaves (add `"remove": false` to keep it).
Any placed unit can have a `when` condition (Inspector) so it only appears once the story allows:
the warlock in room_b has `when = quest_watch == 99` and talks via `data/dialogue/warlock.json`
(Persuasion DC 13 or Intimidation DC 15: success recruits, failure starts a fight).

## Lines for whoever's in the party
- Condition `with_<id>` is true while that companion travels with the player (`with_ranger`, `not with_wizard`).
- A dialogue node or cutscene line with `"from": ["ranger", "rogue", "monk"]` is spoken by the first of them
  in the party (the player if none), with their name and portrait. The watchpost's "we could sneak in" line
  and the camp reactions use this.
- Camp talk (`data/dialogue/camp.json`) has one talk per companion, offered while they're in the party and
  until you've had it (`talked_<id>_at_camp`).

## Weapons, armor and magic items
`data/items.json` has the SRD 5.2.1 weapons and armor (regenerate with `tools/srd_equipment.py`, dev-only).
Slots: weapon (melee), ranged, shield, armor, accessory. The Attack and Bow abilities ("uses": "melee" /
"ranged") take their dice, stat (finesse = best of STR/DEX), range and name from the equipped weapon; a
versatile weapon uses its bigger die with no shield; two-handed weapons and shields can't be held together.
Armor sets AC (base + DEX up to its cap); no armor = 10 + DEX (or Unarmored Defense). Magic items: `<item>_plus1`
(and +2 longsword/longbow), cloak and ring of protection, greater/superior healing potions. Weapon mastery
and armor strength/stealth penalties are recorded but not simulated yet.

## Companion approval
Dialogue nodes and choices take `"approve": {"wizard": 2, "paladin": -1}` (Story editor: "Companion
approval" rows). Only companions in the party react, with an "X approves (+2)" note. Values live in flags
`approval_<id>` and are clamped by `rules.json` "approval" (min/max, mood tiers, leave_at). Moods show in
the journal and on the party screen. At `leave_at` (default -10) the companion leaves for good: plays
`data/dialogue/leave_<id>.json` if it exists, sets `left_<id>`. Camp has a second "private word" talk per
companion once they're friendly (approval 4+) and you've had their first talk.

## Prepared spells
Casters pick their spells (Party tab -> "Spells...", outside combat) from `data/spell_lists.json`, the SRD
class lists limited to spells implemented in `abilities.json`. Counts follow the SRD tables in classes.json
`"spellcasting"` (`cantrips`, `prepared` by level); the highest preparable level comes from the class's slots.
A class's old fixed spell grants are now its suggested picks: companions and older saves auto-fill with them,
and new room after a level up is filled the same way. Class-feature spells (Hunter's Mark, smites, Volley,
Divine Smite...) stay always prepared. To add a spell: define it in abilities.json, add its id to the lists.

## Companion looks
Companions can use the creator's layered look instead of a fixed sprite: give their units.json entry an
`"appearance"` (same format as the creator's; copy one from a save's player_def) plus `species`, `speed`,
`resists`. Their portrait is built from it automatically. All twelve class companions use this now, across
dwarf, elf, gnome, human, goliath, tiefling, harengon, dragonborn, halfling, orc and wolfkin, both body types.

## Adventures (Island of Trials test one-shot)
`data/adventures.json` adds starting points beside the main story: the title screen shows "New: <name>",
and `godot --path . -- --adventure island` jumps straight in. An entry overrides start.json fields and can set
`level` (the party starts at that level; companions who join later catch up to the party).
"Island of Trials" (adapted from Kreig Durham's one-shot, structure only, placeholder text) uses six rooms
`rooms/isle_*.tscn` generated by `tools/build_isle_rooms.tscn` (edit them in the editor afterwards; don't re-run
over your changes), dialogues `data/dialogue/isle_*.json`, cutscenes `isle_wake/giant/treant_wakes`, quest
`island_trials`, and SRD 5.1 monsters (awakened tree, dryad, stone giant, treant). Scripted playthrough:
`godot --headless --path . --quit-after 400000 -- --adventure island --isle-test clan|dryad|peace` (AI plays).

New tools it needed (usable anywhere):
- Units drawn as 3D props (`"model": "<props.json id>"`): awakened trees and treants look like trees.
- `hover` on model units (metres): lifts the body off the floor; only for real flyers (the Lancer grunt drone). Other model bodies are centred on the unit and stand on the floor.
- `ambush_dc` on units: party members below that passive Perception start the fight Surprised.
- `confront` on units (a condition, e.g. `"!drones_passed"`): a neutral unit with a dialogue that opens that dialogue as soon as it sees the party while the condition holds (threats you can talk past or fight, like the Dead Air drones).
- Summons: ability `"type": "summon", "summon": {"unit": id, "count": 2, "radius": 3}` (the treant's Animate Trees, once per day; AI casts it in the first rounds).
- Allies: dialogue event `{"type": "allies", "unit": "lizardfolk", "count": 3}` adds AI-run helpers who follow,
  travel between rooms and fight on your side (faction "ally"); `dismiss_allies` sends them off.
- Signposts: an exit's `label` (Inspector) shows over it in game ("→ Overgrown grove").
- Checks with `"advantage_if": "<condition>"`; condition `party_class_<id>` (anyone in the party has that class).
- Talk objects: interactables of type "talk" (sign, altar, pool) open a dialogue when clicked.
- Dialogue: contested checks (`"vs": {"unit": id, "stat": "cha"}`), group checks (`"who": "all"`), `"take"`,
  event `heal_party` (with a once-per-character flag), `start_combat` with `"surprise": true`.
- Conditions: `has_<item>`, `party_passive_perception`, kill counters `killed_<unit id>`.
- Weapon attacks carry their damage type, so "resists bludgeoning, piercing" works.
- SRD monsters: thrown weapons get their range; a Multiattack that repeats one attack repeats only that one
  (`tools/srd_multiattack.py`).

## Weapon mastery (rules module)
`scripts/modules/weapon_mastery` (on in `data/rules.json`; switch off with "enabled": false). Barbarian,
fighter, paladin, ranger and rogue master the weapons they carry (weapon + ranged slots, up to the class's
`weapon_mastery` count per level in classes.json) and get each weapon's SRD property: Cleave, Graze, Nick
(stand-in: one extra no-modifier swing per turn, since there are no off-hand attacks), Push, Sap, Slow,
Topple, Vex. New rule hooks it uses: `attack_advantage` and `attack_resolved` (see autoload/rules.gd).

## Story > Adventures
An adventure can list `"watch_flags": {"heist_alarm": {"label": "Alarm", "note": "..."}}`: each change is posted on the HUD
("Alarm rises: 3") and the value and note are shown in the journal. `"species": "mouse"` preselects the creator's species.

Edit `data/adventures.json` without typing JSON: name, start room and spawn, party level, who travels and who
waits at camp, starting gold/items/flags, the adventure's rooms (F6 on one of them plays it with this party
and level), description and credit. "▶ Play it" runs the adventure. End an adventure from dialogue with the
"End the adventure" event: ending card, autosave (its flags, e.g. `island_boon`, stay in the save), credits,
title screen.

## Campaigns (adventures chained into chapters)
`data/campaigns.json` (code: `scripts/campaign.gd`, runtime in `GameState.advance_campaign` and `main.campaign_next`)
chains adventures of any length, across rulesets and systems. One entry:
```
"sampler": {"name", "desc" (context blurb, on the title screen), "credit", "start": "mouse_heist",
  "ending": {"title", "text"},
  "carry": {"party": true, "companions": true, "level": "reset", "xp": false, "gold": true, "items": "none", "flags": ["heist_*"]},
  "chapters": [{"adventure": "mouse_heist", "title": "Chapter 1: ...", "intro": "one or two sentences of context",
                "carry": {...overrides when entering this chapter...},
                "next": [{"to": "24xx_derelict", "if": "heist_cheese", "label": "..."}, {"to": "brp_horror"}]}, ...]}
```
- A chapter is named by its adventure (each adventure once per campaign). `next` options are tried in order with the
  normal condition language; the first true one wins. If the first true one has `"choice": true` and other true
  options are choices too, the player picks on a chapter-select card. No true option, or `"to": "end"`, ends the campaign.
- When a chapter's adventure ends (the "End the adventure" event) the adventure's own card shows, then: next chapter
  chosen, carry rules applied, chapter card (title + intro), the next adventure starts, autosave. At `end`: the
  campaign's ending card, flag `campaign_complete_<id>`, autosave, then Credits with the campaign and every
  chapter's adventure credit first. Without a campaign, "End the adventure" works as before.
- **Carry** (defaults: everything carries): `gold` adds the carried gold to the next start; `items` `all`/`none`/list
  (ids the next chapter's tables don't know are dropped); `flags` `all`/`none`/names or `prefix*`
  (`adventure_complete_*` and `campaign_*` always carry); `xp`; `level` true (units keep level and progress) /
  `"reset"` (the adventure's own level, XP reset) / a number (start at that level).
- **System switches.** Whether the party carries depends on the *system key* (`GameState.system_key()`: ruleset id
  plus the custom system or the 24XX/PbtA/Fate pack). `party` (the protagonist) and `companions` (recruits) carry
  when `true` **and the key is the same**; if the next chapter's ruleset/system differs, the party is rebuilt from
  that adventure's own defaults (its companions, the ruleset's fixed start party, or a default protagonist of the
  ruleset's default class, as `--adventure` does). `"always"` carries them anyway (only sensible when the unit ids
  and protagonist exist in both systems); `false` never. Gold, items and flags carry across systems by their rules.
- Saves (SAVE_VERSION 5) hold `campaign: {id, path, done}` and `system` (the key); v4 saves load as lone adventures.
- Title screen: **Campaigns** picker (name, chapter count, blurb), **New campaign**, **Continue** (newest unfinished
  save of that campaign). Run one: `godot --path . -- --campaign <id> [--chapter <adventure id>]`.
- **Story > Campaigns**: list (New / Copy / Delete), name, blurb, credit, start, ending, carry form, chapters
  (adventure dropdown, title, intro, next options with a condition field that is checked as you type, choice box,
  per-chapter carry overrides), a read-only outline of the flow, Problems (missing adventures, bad conditions,
  flags nothing sets, unreachable chapters, loops that can never reach the end), ▶ Play campaign / ▶ Play from here.
- Packs (docs/system_format.md) carry the campaigns whose chapters are all adventures in the pack.
- Tests: `godot --headless --path . --quit-after 400000 -- --campaign-test` (`[campaign] RESULT checks=n/n`) and
  `godot --headless --editor --path . -- --psx-campaign-selftest` (`[campaign-selftest] OK`).

## Making companions in the creator
Run the character creator from the editor (open `scenes/character_creator.tscn`, F6) and a "Companion"
box appears under Begin: give an id and Save, and the character goes into `data/units.json` as a
recruitable companion (party lists, Story > Adventures, camp, the "Companion joins" event). "At camp
(main story)" also adds them to start.json's roster. "Load companion..." brings any companion back to
edit; ones saved this way come back exactly, older ones keep class, origin, name and look.
