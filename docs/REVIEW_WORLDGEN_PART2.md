# Owner review: worldgen part 2, "the smallest playable loop"

A generated world used to validate but not play: empty settlements, no shops, quests you couldn't start, silent
roads, and you played the demo party on the map. This batch makes one generated world playable for about twenty
minutes. Seven PRs, one per step (#151–#157), plus this document. Everything below is ordinary data you can edit,
and every line of text people say is an **empty line bank** waiting for you (section 8).

Contents: [Steps](#steps) · [Try it](#try-it) · [Choices to answer](#choices-i-made-numbered-for-your-answers) ·
[Line banks](#8-empty-line-banks-awaiting-you) · [Sources](#9-sources-and-licences) · [Trial](#10-the-trial-repeated)

## Steps

### 0. Quick fixes — #151
- **Room titles**: `Room.title`; "Entered Blackhill." instead of "Entered gen_example_t1.".
- **Sidequest sources rotate**: every library entry is used once before any repeats (draw among the least-used,
  weighted by fit); a repeat gets a different destination and different SRD monsters of similar CR.
- **World map framing**: the map room sets `camera_size` / `camera_fixed`; labels shrink to their text and are clamped on screen.
- **Every region has a place**: regions with no settlement get a named `site` (a biome clearing, no people).
- **CLI**: `godot --headless --path . -- --worldgen <id> [--seed N --nations N --map small|medium|large] [--set k=v]`.

![World map](review/wg2_world_map.png)

### 1. Start — #152
New game → `gen_<id>` → the character creator → **your** character (no demo party) at the roadside camp
(`rooms/camp.tscn`, untouched). A start event gives the hook (`gen_<id>_hook`: reach the start settlement); the camp
gets a road out to the map through the adventure's new `extra_exits` field. Line banks file created (empty).

![Camp start](review/wg2_camp_start.png)

### 2. Townsfolk — #153
Every town and village has named people (CC BY tables + Markov names, per culture): shopkeeper, innkeeper (towns),
guards, commoners, one quest giver per sidequest; each with a persistent id, a role, a faction, an SRD stat block
(the SRD Commoner was added), `attitude: 0` (hook for first impressions) and a look rolled from 1–3 preset outfits
per role with seeded skin, hair and colours. They stand in their settlement's room; talking opens a conversation
built from the line banks. 3 companions per nation (existing classes, start level) wait to be recruited; 2 more from
the start nation travel with you from the camp.

![A settlement](review/wg2_town.png) ![Talking](review/wg2_dialogue.png)

### 3. Sidequests you can play — #154
Each generated sidequest is a `data/quests.json` quest, offered by its giver ([Work] → [Accept], with the source's
credit shown). Its site appears on the world map by the destination once taken, leading to a room built from one
of three templates (clearing, walled, pass) in that region's biome, holding the library entry's SRD monsters (CR-capped
for the start level). Clearing it → stage 2; [Report] to the giver → done, with XP and gold or an item. The main
storyline is a data slot (`world.json` `main_story`, quest `gen_<id>_main`) with placeholder beats.

![A quest site](review/wg2_quest_site.png)

### 4. Shops — #155
One shop per town and village (`data/shops.json` `gen_<id>_<town>`), run by its shopkeeper ([Trade]), stocked by
settlement role (smith, chandler, trader, outfitter, apothecary, provisioner), base prices through `Factions.price`.

![A shop](review/wg2_shop.png)

### 5. Road encounters — #156
`data/worldgen/encounters.json`: per biome and danger tier, SRD monster groups (by biome tags and CR) and traveller
roles, generated from settings at the top of the file (`--worldgen-encounters`). Every trip between two places on the
world map rolls once. A hostile group attacks in the biome's road room; a traveller (pilgrim, merchant, courier,
farmer, refugee, scholar, envoy) of a culture along the road only talks, and may have a [Rumour] about a sidequest.

![A road fight](review/wg2_road_fight.png) ![A peaceful meeting](review/wg2_peaceful_meeting.png)

### 6. Test and docs — #157
`--worldgen-test` (runs in CI) generates the example world with a fixed seed and plays it end to end. COOKBOOK
"Generated worlds" recipes; WORLDGEN_GUIDE updated ("Playing a generated world", "Testing", "Not yet built").

## Try it

**In the game**
1. Generate: `godot --headless --path . -- --worldgen my_world --seed 7 --nations 3 --map small`
   (expect "[worldgen] 0 problem(s)"). Or use the committed `example` world (seed 42, 3 nations, small).
2. `godot --path .` → New game → pick "[PLACEHOLDER] Generated campaign my_world" → make a character → Begin.
3. At the camp: read the hook, walk onto the "→ <town>" circle → world map → walk onto that town's node.
4. In the town: talk to people; the shopkeeper has [Trade]; someone has [Work] <quest>; a companion has [Ask to join].
5. Accept a quest → back to the map (exit "World map") → the quest's node is now shown by its destination → walk
   there. A road encounter may happen on the way ("Continue" goes on). Clear the site, go back, [Report].
6. Rest any time from the pause menu (Camp) when no enemies are near.

Straight into a place: `godot --path . -- --adventure gen_example --room gen_example_t1` (a town),
`--room gen_example_q1` (a quest site), `--room gen_example_road_highland` (an empty road room).

**In the editor**
- Story › **Generator**: the form (new field "Companions at the start"; "Recruitable companions" is now per nation) →
  Preview → **Generate campaign…** (same path as the CLI). The summary now lists sites and people.
- PSX Room dock: open `rooms/gen_example_t1.tscn` to see the placed people (UnitSpawns using `worldgen_npc`),
  `gen_example_q1.tscn` for a site, `gen_example_map.tscn` for the map with its hidden quest nodes.
- Story › Dialogue: `worldgen_npc` is the runtime-built stub (like the noir residents).

**Tests**: `godot --headless --path . --quit-after 90000 -- --worldgen-test` ("[worldgen] RESULT checks=27/27";
`--wg-shots <dir>` with a display; `--wg-id/--wg-seed/--wg-nations/--wg-map` to play another world).

## Known limits
- **All text is placeholder** until you fill the line banks: "[PLACEHOLDER greeting/guard]", with a bracketed pointer
  where the game needs one ("(go to X by Y; defeat Z)"). Playable, but there is no voice or story yet.
- **Every quest plays the same**: take it, go to the site, beat the foes, report back. Escort / rescue / negotiate have no
  steps of their own; the library entry's people, items and sites are not used in play, only its title, credit and monsters.
- Quest names are the library entries' titles, which don't always fit the world ("Large IOUN Collider").
- On a crowded map (medium, settlements close together) labels can overlap each other (they no longer leave the screen).
- Level-1 fights are swingy: before the rebalance in #156 two of four test runs lost the road fight; now 5 of 5 won.
  Fights the AI party loses count as "(dice)" in CI.
- Road encounters: single-kind groups only, one road room per biome, no non-combat events from the library's tables.
- A road encounter saved mid-way and reloaded loses its foes or traveller (they exist for that visit only).
- Generated people's `attitude`, the road `cost`, and the `main_story` slot are hooks only; nothing reads them yet.
- Regenerating rewrites `data/units.json` (formatting normalised once: `1.0` → `1`), `shops.json`, `quests.json`,
  `factions.json`, `adventures.json` entries prefixed `gen_<id>_`, and rebuilds that campaign's rooms.
- Everyone generated is human (species per culture is yours to decide).

## Choices I made (numbered for your answers)

**Step 0 — quick fixes (#151)**
1. Fit weights for drawing sidequest sources: structured 2, biome match +6, level band +3, raw entries 1.
2. "Similar CR" for repeats: within ×2 (at least +0.25), biome-tagged first.
3. Repeated sources drop the original creature's in-text name and flavour ability/item.
4. A site is a `towns` entry with kind/size/role "site", named from the town tables; no sidequests or people there.
5. World map camera size = grid × 8 × 1.12 + 2, fixed on the map's centre.
6. The committed example campaign is now 3 nations on a small map (seed 42).

**Step 1 — start (#152)**
7. "Nearest settlement" = the generated start settlement (the camp is in the start region).
8. Start spawn `seat_1`; the road out of the camp at (0, 5.4), labelled with the settlement's name.
9. Start inventory: 2 healing potions (start.json's 50 gold stays).
10. Generated quest names are place names or source titles (data, not prose).
11. `visited_<room id>` is set the first time the party enters any room.
12. Line-bank beats and roles as listed in section 8.

**Step 2 — townsfolk (#153)**
13. Roles per size: hamlet shop + guard + 1 commoner; village shop + guard + 2; town shop + inn + 2 guards + 2; city shop + inn + 2 guards + 3.
14. Stat blocks: shopkeeper / innkeeper / commoner → SRD Commoner; guard → Guard; quest giver → Commoner 3 : Acolyte 1 : Scout 1.
15. Faction kinds per role: shopkeeper merchant league → guild → government; innkeeper guild → government; others government.
16. 1–3 outfit presets per role; everyone generated is human.
17. Companions copy the class companion of a random class (12), at the start level; 3 per nation.
18. 2 starting companions, from the start nation, with no settlement.
19. At most 3 quest givers per settlement; quests shared round-robin.
20. Commoners wander 2 m; the others stand still.

**Step 3 — sidequests (#154)**
21. All quest shapes play as go → fight → report back.
22. Quest name = the source entry's title (credited), not a placeholder.
23. Foe CR cap max(0.25, level × 0.5), at most 3 foes; (since #156) total CR within 0.75 × level after the first.
24. Rewards: 100 XP per level; gold 15–40 × level, or 35 % an item (healing potion 4, antidote 2, greater healing 1, shield / studded leather / longbow 1).
25. Site node 0.22 cells from the destination, shown once the quest is taken, kept afterwards.
26. Three site templates (clearing, walled, pass), picked by seed.
27. The offer line ends with "(Adapted from "<title>" by <authors>, CC BY-SA.)".
28. Main story beats: hook, complication, reveal, confrontation, resolution.

**Step 4 — shops (#155)**
29. Villages get a shop too.
30. Shop name "<town> <kind>", kinds smith / chandler / trader / outfitter / apothecary / provisioner.
31. Stock per role as in `tables.json` `shops.by_role`; healing potions unlimited; sell ratio 0.5.
32. The shop's faction is its shopkeeper's.

**Step 5 — road encounters (#156)**
33. Tiers: CR 1/8–1/4 × 1d2; 1/4–1/2 × 1; 1/2–1 × 1; 1–2 × 1d2. Tier = region danger − 2 + (level − 1) / 3.
34. Encounter chance per tier 25 / 35 / 45 / 55 %; peaceful share 60 / 50 / 40 / 30 %.
35. Biome-tagged monsters weigh 3; biomes with < 3 tagged monsters in a tier also get untagged ones (weight 1).
36. Single-kind groups only.
37. Travellers: pilgrim 2, merchant 3, courier 2, farmer 2, refugee 1, scholar 1, envoy 1; rumour chance 60 %.
38. No roll on the first trip from the camp, or to where you already are.
39. One road room per biome (pass template); hostile groups attack on arrival.
40. The library's verbatim random tables are not used as events yet.

**Step 6 — test and docs (#157)**
41. Fight outcomes are reported but don't fail CI ("(dice)").
42. The test regenerates the committed `example` world in place.

## 8. Empty line banks awaiting you
`data/worldgen/lines.json`. Each beat is `{role: [lines]}`; `*` = any role (used when the role's own list is empty).
Slots: `{npc}` `{town}` `{region}` `{nation}` `{faction}` `{item}` `{quest}` `{place}` `{giver}` `{player}`.
Example: `"greeting": {"guard": ["Keep the peace in {town}, {player}."]}`.

| Beat | Roles | Where it shows |
|---|---|---|
| `hook` | * | the opening line at the camp (written at generation) |
| `greeting`, `farewell` | *, shopkeeper, guard, quest_giver, innkeeper, commoner, companion, traveller | every conversation |
| `shop_open` | *, shopkeeper | before the shop opens |
| `quest_offer`, `quest_accept`, `quest_reminder`, `quest_return`, `quest_done` | as greeting | the giver's quest talk (`quest_return` is unused so far) |
| `quest_stage_1`, `quest_stage_2`, `quest_stage_99` | * | journal stage text (written at generation) |
| `quest_site` | * | reserved for site arrival text (unused so far) |
| `recruit_offer`, `recruit_join` | *, companion | asking a companion to join |
| `rumour` | *, traveller | a traveller's [Rumour] |
| `encounter_hostile`, `encounter_peaceful` | *, traveller | the line posted when a road encounter starts |
| `main_story` | * | reserved for the main storyline |

Also still yours: `tables.json` `kinship`, `authority`, `outsiders`, `faction_goals`, `faction_secrets`;
`cultures.json` `palettes`; every `[PLACEHOLDER]` field in `world.json` (desc, values, taboos, hospitality) and the
`main_story` beats; adventure name/desc `[PLACEHOLDER] Generated campaign <id>`.

## 9. Sources and licences
| What | Source | Licence | Where credited |
|---|---|---|---|
| SRD Commoner stat block (new, #153) | SRD 5.2.1, Wizards of the Coast, via 5e-database (MIT) | CC BY 4.0 | as the SRD monsters (`units.json` `srd`, README) |
| SRD monsters used as foes and encounters | SRD 5.2.1 / 5.1 (#147) | CC BY 4.0 | as above |
| Sidequest titles, authors, monsters and biome tags | 2024 One Page Dungeon Contest; 1pagedungeons 2025 Anthology (`data/worldgen/sidequests/index.json`) | CC BY-SA (4.0) | quests.json `credit`; the in-game offer line; packs `opdc2024`, `1pagedungeons_2025` in `data/assets.json`. Quests built from them stay CC BY-SA. |
| Person, town and region names | Ironsworn oracle tables (Shawn Tomkin) + the Markov generator over them | CC BY 4.0 | `data/assets.json`, WORLDGEN_GUIDE |
| Monster cutouts | Dungeon Crawl Stone Soup tiles (#149) | CC0 | `data/assets.json` |
| People's looks | the existing LPC layers of the character creator | as credited in `data/assets.json` / `art/` credits | unchanged |

No text from The Big List of RPG Plots, Dungeon magazine or WotC/Paizo modules. No new prose was written: every
line people say is an empty bank or a placeholder.

## 10. The trial, repeated
`godot --headless --path . -- --worldgen trial --seed 2026 --nations 3` (medium map) → "0 problem(s)": 3 nations,
7 regions, 3 towns (2 cities) + 6 villages + 2 sites, 14 roads, 7 factions, 14 sidequests, 65 people (16 commoners,
14 quest givers, 12 guards, 11 companions, 9 shopkeepers, 3 innkeepers), 9 shops. I then played it with the test
harness (`--worldgen-test --wg-id trial --wg-seed 2026 --wg-nations 3 --wg-map medium --wg-shots`, 27/27): camp →
Wolfridge → talk → buy → recruit → "The Marbled Wizards Four Books" → a black bear on the road → the walled site
(giant rat, goblin warrior, skeleton) → a merchant on the way back → report → 100 XP. The screenshots above are from
that run.

**Could someone play it for 20 minutes now? Mechanically, yes.** There is a start, a party, a first destination, nine
places with people, a shop in each, fourteen quests you can take, finish and be paid for, recruits, fights on the
road and meetings that point at more quests, and resting from the menu. One quest loop (talk, travel, a road
encounter, the site fight, travel back, report) took the AI about two minutes at 4× speed, so roughly six to eight
minutes for a person; three quests plus shopping and recruiting fill twenty minutes, and the party reaches level 2
along the way.

**But it plays like a test level, not a story.** Every line is a `[PLACEHOLDER …]` with a pointer; every quest is
"go there, fight, come back"; the quest names come from unrelated one-page dungeons; and the people have nothing to
say. What would most improve it, in order:
1. **Fill the line banks** (greeting/farewell per role, quest offer/done, rumour, hook): the biggest change for the
   least work; nothing needs regenerating for runtime lines.
2. **Shape-specific quest steps** using the library entry's own people, items and sites (rescue someone at the site,
   bring an item back, talk instead of fight), so quests differ.
3. **First impressions / attitude** (the hook is in place) so people react to the party.
4. **Travel cost and the economy** so the map and shops matter between quests.
5. Spread or stack map labels when settlements cluster.
