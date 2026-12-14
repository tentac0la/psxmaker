# Campaign generator: guide for authors

Story > **Generator** builds the skeleton of a larger 5e campaign **once**, from a seed and a few settings.
Everything it makes is ordinary data (`data/campaigns/<id>/world.json`, an `adventures.json` entry `gen_<id>`)
that you then edit in the normal forms. Code: `scripts/worldgen/campaign_gen.gd`.

## Principles

- **Not AI-driven.** Output = authored tables + seeded randomness + rules. Same settings + seed = same campaign.
  No language model, no invented prose: any text the tables cannot fill is a `[PLACEHOLDER]` slot, and every
  generated entry carries `"draft": true` until you touch it.
- **Cultures come from ecology and social structure**, never from real peoples. A culture is a sound palette
  (invented phonemes) plus picks for kinship (clan / household / guild / lineage), authority (council / lord /
  temple / merchant houses / elders) and attitude to outsiders; a region adds terrain, climate, resources and
  subsistence. Values, taboos and hospitality customs are yours to write.
- **No culture is "the evil one"**, and monsters are not stand-ins for peoples. Conflict comes from factions,
  scarcity and ambition, which every culture has.
- **No real names.** Don't add real ethnic, national or place names, or real-world census name lists, to the tables.
- **You write the flavour.** The repo ships neutral structure, CC-licensed tables (credited in `data/assets.json`)
  and empty tables. Anything without a table becomes `[PLACEHOLDER]` or `[PLACEHOLDER <kind> N]`
  (e.g. `[PLACEHOLDER region 2]`); fill the table and regenerate, or edit the generated entry.
- **Regions** come from terrain/ecology (climate, resources, subsistence); **cultures** from social structure
  (kinship, authority, attitude to outsiders), which you fill in.

## Sources and licences
| Table | Source | Licence |
|---|---|---|
| `names.json` `person_given` (Ironsworn "Ironlander Names" A+B and "Elf Names"), `town_prefix` / `town_suffix` (Ironsworn "Settlement Name: quick name") | Ironsworn oracle tables, Shawn Tomkin / Tomkin Press, <https://tomkinpress.com/pages/licensing>, data via npm `@datasworn/ironsworn-classic` 0.0.10 | CC BY 4.0 |

### Sidequest source library
`data/worldgen/sidequests/` holds openly licensed one-page adventures, stored verbatim as text, for the generator
to adapt into sidequests: the 2024 One Page Dungeon Contest entries (CC BY-SA) and the 1pagedungeons 2025
Anthology (CC BY-SA 4.0). `index.json` lists each entry's title, authors, source, licence, file, word count, whether
the text came from OCR, and a `status` (`raw`, `needs_review`, `structured`, `excluded`). Entries that mention
another publisher's IP are `excluded` and have no stored text. Anything the game builds from these stays CC BY-SA
and credits the entry's authors (the packs `opdc2024` and `1pagedungeons_2025` in `data/assets.json`). To add
another year: extract the text into a new folder, add its entries to `index.json` and a pack to `data/assets.json`.

## Empty tables awaiting the owner
| Table | Fill with | Effect when empty |
|---|---|---|
| `names.json` `region`, `culture` | list of names | `[PLACEHOLDER region N]`, `[PLACEHOLDER culture N]` |
| `tables.json` `kinship`, `authority`, `outsiders` | list of short labels | culture field = `[PLACEHOLDER]` |
| `cultures.json` `palettes` | `{"id": {"onsets": [], "vowels": [], "codas": [], "patterns": ["OVC"]}}` | names come from `names.json` |
| `terrains.*.desc`, culture `values` / `taboos` / `hospitality` | your prose | `[PLACEHOLDER]` |

## Tables

| File | What it holds |
|---|---|
| `data/worldgen/tables.json` | `defaults` (settings), `map_sizes`, `terrains` (climate, resources, subsistence, travel cost, map colour), `kinship`, `authority`, `outsiders`, `town_sizes` (weight, shop count, population), `town_roles` (role ← resources) |
| `data/worldgen/cultures.json` | `palettes` (empty; optional, yours): `onsets`, `vowels`, `codas`, `patterns` (O = onset, V = vowel, C = coda, space = word break) |
| `data/worldgen/names.json` | `person_given`, `town_prefix` + `town_suffix`, `region`, `culture` (CC BY 4.0 Ironsworn tables; empty lists give placeholders) |

### Add a culture sound
Add a palette to `cultures.json` `palettes`. Keep it internally consistent (a small set of onsets and vowels
gives a recognisable sound). The generator assigns palettes to cultures in id order, cycling. Ids are numbered (`c1`, `r1`, `t1`) so renaming never changes room ids.

### Add a terrain
Add an entry to `tables.json` `terrains` with `climate`, `resources`, `subsistence`, `travel` (1 easy .. 3 hard)
and a `color` for the preview map. Resources that appear in `town_roles` let towns take that role.

## Settings (Story > Generator)
seed, map size (small / medium / large, or an explicit region count), culture variety, towns per region,
faction count, intrigue level, plots, quests per town, sidequest density, economy volatility, danger, starting
level. **Preview (dry run)** shows counts and a map without writing; **Generate campaign…** asks, then writes;
**Regenerate with same seed** reruns the last written settings.

## Command line
`godot --headless --path . -- --worldgen <id> [--seed N] [--nations N] [--map small|medium|large] [--set key=value]`
does what **Generate campaign…** does (generate, write the data, build the rooms), then validates the world and
prints a summary ending in "[worldgen] N problem(s)". `--set` sets any other setting (`--set sidequest_density=2`).
Regenerating removes that campaign's rooms the new world no longer has.

## Output (`world.json`)
`settings`, `grid`, `cultures`, `regions` (culture, terrain, climate, resources, subsistence, grid `cell`,
danger), `routes` (from, to, travel `cost`, `open`), `towns` (region, size, role, population; a region with no settlement
gets a `kind: "site"` entry: a named spot with a small biome room, no townsfolk), `start`
(region and town). The data validator checks that every reference in `world.json` resolves and that every
town has its room.

## Rooms (world map and towns)
`tools/build_campaign_rooms.tscn -- <id>` (run automatically after **Generate campaign…**, or by hand:
`godot --headless --path . res://tools/build_campaign_rooms.tscn -- <id>`) builds:
- `rooms/gen_<id>_map.tscn`: the world map. One flat tile per region, textured with its biome's ground and
  tinted by its terrain colour, a WorldMapNode per town labelled "Town (Region)" that travels to the town's room,
  an `at_<town>` spawn by each node, and `start` by the start town. Replace the tiles with your own map image if
  you like.
- `rooms/gen_<id>_<town>.tscn`: one town square per town, dressed from its region's biome (see Biomes), with an
  exit back to the map.

The adventure `gen_<id>` uses the map as its `world_map`; it starts at the roadside camp (see "Playing a generated world").
These rooms are rebuilt (overwritten) when you regenerate; don't hand-edit them while the campaign is still
being regenerated. Once you're happy with the generated campaign, edit them in the PSX Room dock like any room.
Route travel costs are in `world.json` `routes` but are not yet charged when you travel.

## Playing a generated world
`scripts/worldgen/worldgen_play.gd` turns the generated world into a playable adventure (written with the rest by
**Generate campaign…** / `--worldgen`):
- **Start.** New game → pick "gen_<id>" → the character creator. You play that character (no demo party), starting at
  the roadside camp (`rooms/camp.tscn`, spawn `seat_1`). The adventure's `start_event` (`data/events/gen_<id>_start.json`)
  gives the hook line and starts quest `gen_<id>_hook` (reach the start settlement; done on arrival). The camp gets a
  road out to the world map through the adventure's `extra_exits` (`{room: [{pos, to_room, to_spawn, label}]}`), so the
  shared camp room is never edited.
- **Townsfolk** (`world.json` `people`, `scripts/worldgen/worldgen_people.gd`, `tables.json` `townsfolk`). Every town and
  village gets people by size (`per_size`: shopkeeper, innkeeper, guards, commoners; commoners scale with
  "Characters per town" / 4) plus a quest giver per sidequest (at most `quest_givers_max`). Each person has a persistent
  id (`p1`…), a name from the culture's tables + the Markov generator, a role, a faction (the first of the role's
  faction kinds the nation has; a quest giver takes the quest's faction), a stat block (an SRD unit by role weight; the
  SRD Commoner was added for this), an `attitude` (0 = neutral, for later) and a look rolled from the role's preset
  outfits (`outfits`: shirt/armor/legs/feet lists, cloth1/cloth2/armor_color colours) with seeded skin, hair and colours.
  Each person is a `data/units.json` entry `gen_<id>_<person>` (its `npc` field points back to the person). The room
  builder places them in their settlement; talking opens `data/dialogue/worldgen_npc.json`, built at runtime by
  `scripts/worldgen/worldgen_talk.gd` from the line banks (greeting, farewell, by role).
- **Companions.** "Recruitable companions per nation" people with role `companion` copy an existing class companion
  (fighter, wizard…) at the start level; they wait in their nation's settlements ([Ask to join] → recruit event).
  "Companions at the start" more from the start nation travel with you from the camp (the adventure's `companions`).
- **Sidequests you can play** (`tables.json` `quest_play`). Each generated sidequest becomes quest `gen_<id>_q<N>` in
  `data/quests.json` (named after its library source, credited to its authors; the giver's offer also shows the credit):
  its giver offers it ([Work] → [Accept] → stage 1), a site appears on the world map by the destination (a map node
  shown once the quest is taken) leading to room `gen_<id>_q<N>`, built from a template (`clearing`, `walled`, `pass`)
  in the destination region's biome with the entry's SRD monsters (at most `max_monsters`; any above the CR cap for the
  start level swapped for a weaker one of the biome). Clearing the site → stage 2 (`auto` on `<room>_cleared`);
  [Report] to the giver → 99 with XP and gold or an item (`reward`). Stage text: line banks `quest_stage_1/2/99`.
- **Shops** (`tables.json` `shops`). Every town and village has one shop, run by its shopkeeper ([Trade]):
  `data/shops.json` `gen_<id>_<town>`, named "<town> <kind>", stocked with `always` plus the settlement role's list
  (`by_role`: a smith in mining towns, a chandler in ports, a trader in markets, an outfitter in timber towns, an
  apothecary at shrines, a provisioner at waystations). Prices are the items' base prices through `Factions.price`
  (the buyer's CHA and the shopkeeper's faction standing). No economy yet.
- **Road encounters** (`data/worldgen/encounters.json`, `scripts/worldgen/worldgen_encounters.gd`, `worldgen_travel.gd`).
  Each trip along the world map from one settlement or site to another rolls once: `chance[tier]` of an encounter,
  `peaceful[tier]` of those are travellers. The tier is the destination region's danger + `tier.danger_offset` +
  (party level − 1) / `tier.levels_per_tier`. Hostile entries are SRD monster groups (`{"unit", "count": dice}`) whose
  CR fits the tier's band and that are tagged with the biome (tags come from the sidequest library, plus your own
  `biome_tags`); `tables` is generated from these settings by `godot --headless --path . -- --worldgen-encounters`.
  A hit loads the biome's road room (`gen_<id>_road_<biome>`, the `pass` template with `foe_1..8` and `traveller` spawns):
  hostile groups attack at once (cutout sprites); a traveller (pilgrim, merchant, courier, farmer, refugee, scholar,
  envoy: `travellers`) is a person of a culture at either end of the road, rolled like townsfolk, who only talks
  (line banks `encounter_peaceful`, `greeting/traveller`) and may have a [Rumour] pointing at a sidequest not yet
  taken. "Continue" goes on to where you were going.
- **Main storyline**: `world.json` `main_story` (placeholder beats from `quest_play.main_story_beats`) and quest
  `gen_<id>_main` with one stage per beat. Nothing starts it: that's yours to wire.
- **Line banks** (`data/worldgen/lines.json`, shipped empty): every generated line comes from a beat × role list with
  `{npc}`, `{town}`, `{region}`, `{nation}`, `{faction}`, `{item}`, `{quest}`, `{place}`, `{giver}`, `{player}` slots.
  An empty list gives `[PLACEHOLDER <beat>/<role>]` plus a bracketed pointer (where to go), so the world is playable
  before you write anything. Write lines, then regenerate (or edit the generated files).

## Biomes
`data/biomes.json` says how each kind of place looks. Keys match the terrain ids in `data/worldgen/tables.json`
(`highland`, `forest`, `plains`, `coast`, `marsh`, `desert`); the extra keys (`snow_mountain`, `tundra`, `crag`,
`cave`, `volcanic`, `temple`, `ruins`, `castle`) are ready for terrains or quest sites you add. Each entry:
- `ground`, `wall`, `path`: texture paths (any PNG under `art/textures/`, all listed in the dock's Paint tab).
- `ambient`: the room's ambient light colour.
- `props`: prop id (`data/props.json`) -> weight, scattered down the sides of a square (the lane from the
  start spawn to the exit stays clear).
- `buildings`: prop id -> weight, placed along the back wall of a town square (2 in a hamlet/village, 3 in
  larger towns).
- `music`, `ambience`: audio ids; empty uses the adventure's.
The layout is seeded from the campaign and town ids, so regenerating gives the same square. An unknown
terrain uses `plains`. The data check fails on a missing texture, prop or audio id.

Art behind the biomes (all CC0, credited in `data/assets.json`): ambientCG textures (gravel, rock, two snows,
ice, lava, bricks, two pavings, reduced to 64 px / 32 colours, under `art/textures/acg_*`), Kenney's Fantasy
Town, Castle and Pirate kits (`town_*`, `castle_*`, `pirate_*` props), Quaternius Ultimate Nature
(`qnature_*`: trees in plain/autumn/snow/dead variants, rocks, cacti, palms, willows) and Quaternius Ultimate
Fantasy RTS (`qrts_*`: houses, temples, markets, ports, docks, farms, windmills, towers, mountains). The
LPC terrain textures already in the project supply grass, sand, marsh and water.

## Nations, biomes and roads
- **Settings** (Story > Generator): `nations`, `nation_table` (one `{"towns": N, "villages": N}` row per nation; the form shows an editable grid and a *Randomise table* button), `biomes` (`{data/biomes.json key: weight}`, 0 = not allowed), `road_density` (0-3), `characters_per_town`, `recruitables` (stored for the character phase). Older settings without `nations`/`nation_table` still work: they become one nation whose row is 1 town + `town_density` villages.
- **Nations** are contiguous groups of regions: capitals are spread apart, then grown by a seeded flood fill. A nation's name comes from `names.json` `nation`; while that table is empty, `tables.json` `name_generator` makes one (a seeded Markov chain trained only on the CC BY Ironsworn names in names.json; the same fallback covers region, culture and faction names, factions getting their kind appended); `government` and `desc` are `[PLACEHOLDER]`. Colours are `tables.json` `nation_colors`.
- **Biomes**: each region picks a biome by weight; `tables.json` `biome_terrain` maps every biome key to a terrain rule (climate, resources, subsistence, travel). Rooms are dressed from the region's `biome` (data/biomes.json).
- **Settlements**: `towns` holds both kinds; `kind` is `town` or `village`, size comes from `settlement_kinds`, `pos` is a map position in grid cells. Villages get the smaller room.
- **Roads** (`world.json` `roads`): a minimum spanning tree by distance (every settlement reachable) plus edges to each settlement's `road.neighbours` nearest with chance `road.extra_edge_chance[road_density]`. `cost = distance × cost_per_cell × mean terrain travel (+ border_cost when border: true)`. Roads cross borders freely. The world map room draws them as strips (red when crossing a border); the region-level `routes` list is kept for older tools.

## Culture alignment and leaders
- A nation's political culture is a cell on a 3×3 grid (`tables.json` `governments`): **order** (lawful / neutral / chaotic) × **power** (monarchy = centralized, fiefdom = middle, democracy = decentralized). The cell names the government: lawful monarchy = Absolute monarchy, neutral monarchy = Monarchy, chaotic monarchy = Tyranny; lawful fiefdom = Feudal realm, neutral = Fiefdom, chaotic = Warring states; lawful democracy = Bureaucracy, neutral = Republic, chaotic = Mob rule (edit `grid` to rename).
- 9 nations (the default) take one cell each; fewer take distinct random cells. world.json stores `alignment` {order, power} and `government` on each nation.
- Each nation gets a `leader`: a name from the person tables, a class from `leader_classes[power]`, level `start_level + leader_level_bonus`, and ability scores from the ruleset's `npc_scores` (5e: standard array) dealt best-first to the cell's `stat_priority` (order axis, then power axis) and last to its `weak_stats`. `strengths` / `weaknesses` record the top two and the lowest stat for flavour.
- Esteem: `esteem.government_step` per grid step between two factions' nations (so a Bureaucracy and Warring states distrust each other more than neighbours on the grid).

## Factions and esteem
- One `government` per nation, then `factions` more (spread over nations, then a random region) by kind weight from `tables.json` `faction_kinds` (guild, temple, house, outlaws, merchant_league; `rivals` lists clashing kinds).
- Names: `names.json` `faction` (empty → `[PLACEHOLDER faction N]`). `goal` / `secret`: `tables.json` `faction_goals` / `faction_secrets` (ship EMPTY → `[PLACEHOLDER]`).
- Esteem (symmetric, -100..100), all constants in `tables.json` `esteem`: `base` + `same_nation` or `bordering_nations` + `rival_kinds` + `shared_road` per road joining the two home regions (capped) + noise ±`intrigue_noise[intrigue]`. Pairs at or below `hook_below` become `conflicts` in world.json: the sidequest hooks.
- *Generate campaign* writes each faction into `data/factions.json` as `gen_<campaign>_<fid>` with an `esteem` map, so prices (`Factions.price`), dialogue conditions (`faction_gen_<campaign>_f1 >= 10`) and combat hostility use it. `rules.json` `factions.esteem_ripple`: changing affinity with one faction shifts every faction that holds esteem for it by `amount × esteem/100 × ripple` (one level).

## Sidequests
- Per settlement: `round(sidequest_density × tables.json sidequests.per_size[size])`.
- Each draws an unused entry from the CC BY-SA library `data/worldgen/sidequests/index.json` (One Page Dungeon Contest 2024, 1pagedungeons 2025; authors credited in `data/assets.json`) with a status in `use_status`, a quest shape from `quest_shapes` (fetch, escort, investigate, rescue, clear, deliver, defend, negotiate: structure only), a giver faction (with chance `conflict_chance`, the two sides of a low-esteem conflict in the town's region become giver and target) and a destination one road away.
- *Generate campaign* writes them to `data/quests.json` as `gen_<campaign>_qN` (flag `quest_gen_<campaign>_qN`), with `source`, `license`, `authors`, `shape`, `giver_faction`, `target_faction`. Name and stage text are `[PLACEHOLDER]` (the name shows the source title to adapt). **Anything you adapt from a source entry stays CC BY-SA and keeps its credit.**
- The validator checks every `source` exists in the index.
- **Structured entries.** An index entry with status `structured` carries a `structured` object extracted once from its text so every campaign reuses it: `shape` (quest shapes), `biomes` (data/biomes.json keys; empty = fits no biome, e.g. sci-fi or planar entries), `level` [min, max], `tone`, and verbatim `hooks`, `npcs` [{name, role, want, secret}], `monsters` [{name_in_text, srd_id}], `items`, `rewards`, `outcomes`, `sites` (area/room lines for room templates). Text is copied exactly (whitespace collapsed); empty where the entry doesn't cover it. `srd_id` is a units.json id that has an `srd` stat source, or "" when none fits (unique creatures with no SRD equivalent). The SRD 5.1 monsters the library names were imported with `tools/srd_monsters.py`. Creatures with no SRD equivalent use the nearest SRD stat block as a **stand-in** (`standin: true`) plus an optional flavour `ability` (abilities.json) and/or `item` (items.json, e.g. dropped as loot) that echoes the text; quests carry these as `monsters: [{unit, name, standin, ability, item}]`. Garbled OCR is `needs_review`.
- The generator draws structured entries first (biome matches the town's region, level range covers `start_level`..`+level_slack`, unused before reused), then the rest of the pool, then reuses. Each quest in quests.json carries `credit` naming the entry's title, authors and licence, plus its `monsters`.
- Validator: `srd_id`s are SRD units, `biomes` are biome keys, `shape`s are quest shapes.
- Library state: 102 entries structured (78 placeable: they have a shape and at least one biome), 21 excluded (2 for other publishers' IP; 036 and 055 for a real culture and a real place; 17 garbled OCR/handwriting, all dropped by the owner). 105y's brand name was replaced with generic ale. Entries tagged `real-world-inspired` or `real-place` in `tone` (082, 084, 112t) were reviewed and kept.

## Testing a generated world
`godot --headless --path . --quit-after 90000 -- --worldgen-test` (`scripts/tests/worldgen_test.gd`, also in CI)
regenerates the `example` campaign (seed 42, 3 nations, small map) through the `--worldgen` path, checks
`[data] 0 problem(s)`, then plays: camp → hook → world map → first settlement → talk → shop (buy) → recruit →
take a sidequest → a forced hostile road encounter → the site fight → a forced peaceful meeting → report back, and
prints `[worldgen] RESULT checks=n/m`. Checks marked "(dice)" depend on fights. With a display, add
`--wg-shots <dir>` for a screenshot at each stop.

## Not yet built
Done: settings, form, preview, regions/routes/towns/cultures as data; world map and town rooms; nations, biomes,
settlement table, road graph; factions; sidequest records; the playable loop (start at the camp, townsfolk and
companions, playable sidequests, shops, road encounters, `--worldgen` and `--worldgen-test`). Still to build (a later
batch, hooks already in place where noted):
1. **First impressions / attitude**: every person has `attitude` (0 = neutral) that nothing reads or changes yet.
2. **Deeds and recurring characters**: people remember what the party did; travellers and givers come back.
3. **Economy**: per-town supply/demand from resources and routes; price = base × supply × route distance, then the
   existing `Factions.price`; a route-blocking event hook. Shops now sell at base prices.
4. **Travel cost**: charging time / rations / gold per road leg (`roads[].cost` is in world.json, not charged).
5. **Story depth**: plots from plot-skeleton tables filling `main_story`; shape-specific quest steps (escort, rescue,
   negotiate with a person at the site); the library's verbatim random tables as non-combat road events.
6. **Editor extras**: an "Author pass" view listing generated text by status; editing people and line banks in a form.
