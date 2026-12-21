# Silk city systems

What was built for the silk city (`data/adventures.json` "silk_city") so the owner's worksheet text drops in.
Every line slot ships as `[PLACEHOLDER SC-0xx ...]`, keyed by the worksheet ID
(`drafts/silk_city/worksheet_template.xlsx`). Claude wrote no dialogue, barks or flavour text.

| Part | PR |
|---|---|
| Barks, worksheet importer | #179 |
| Road blink fix | #180 |
| Regional music | #181 |
| Guild, new NPCs, cats | #182 |
| Crime and jail | #183 |

## Filling the worksheet and running the importer

1. Fill the owner's Sheet (same headers as the template). In "Places and people", "Barks (one per line)" takes
   one bark per line. Start a line with a situation id and a colon to file it under that situation
   (`idle_night: ...`, `wanted: ...`; ids below); other lines play when the party passes. "Dialogue / notes" is
   free text. In "Guard barks", "Your line" takes one line per row line. In "Main quest beats", "Your text".
2. Export it as .xlsx and run:
   ```
   python3 tools/import_silk_worksheet.py path/to/worksheet.xlsx          # writes data
   python3 tools/import_silk_worksheet.py --check path/to/worksheet.xlsx  # report only
   ```
   It writes `data/barks.json` pools (keeping the settings, speakers and roles), one stub conversation per
   person row (`data/dialogue/sc_sheet_<NNN>.json`) and `data/silk_main_text.json` (beat text by Path+Step).
   An empty cell or "To write" keeps the placeholder.
3. Boot once (`godot --headless --path . --quit-after 300`) and expect `[data] 0 problem(s)`.

## Barks

`scripts/city/barks.gd`, data in `data/barks.json`. A short floating line over a person or a crowd sprite when
the party leader is within `range` metres. `cooldown` (per speaker), `room_cooldown` (between any two),
`seconds` on screen and `height` are data.

- **Pools** are keyed by worksheet ID (`SC-005`), unit id, or role (`guard`, `townsfolk`, `cat`); each is
  `{situation: [lines]}`.
- **Speakers** map unit ids to worksheet IDs; **roles** map unit ids to a role pool tried after the unit's own.
- **Crowds**: each `CrowdSpawn` has a `bark` field (the silk city builder sets it: worksheet wanderer rows for
  the matching crowds, `guard` for armoured crowds, `townsfolk` otherwise).
- **Situations**, tried in order (first that holds and has a line wins): `escape` (sc_escaped and sc_wanted),
  `wanted` (sc_wanted), `after_a` (sc_path_a_done), `after_b` (sc_path_b_done), `quest_vermin`
  (sc_vermin_active), `cat_nearby` (a cat in range), `idle_night` (flag `night`), `idle_day`, `party_passes`,
  `arrest` (played by the arrest sequence). The conditions are data.
- The guard pool `guard` has one slot per row of the "Guard barks" sheet.

## Road blink fix

**Cause.** World map roads (`tools/build_campaign_rooms.gd`) were 0.18 m strips. The PSX shader snaps vertices
to a 120-step grid in screen space (`shaders/psx.gdshader` `snap_resolution`); at the map's camera size one step
is about 0.25 m on the ground, so a strip thinner than a step collapsed to nothing or jumped to a full step as
the camera moved: roads blinked in and out in segments. Roads meeting at a town also shared one plane.

**Fix.** Road width is now at least 1.5 snap steps at the map's camera size (`road_width()`: camera_size / 80,
min 0.18), and each road sits `ROAD_STEP` (2 mm) above the previous one, border roads on top, so overlapping
ends never share a plane. The example campaign's map (`rooms/gen_example_map.tscn`) was rebuilt with the
builder. Generated campaigns pick it up when their rooms are rebuilt.

**Check.** `--flicker-test` (scripts/tests/flicker_test.gd, needs a display) renders a view, steps the camera away
and back to count order-dependent pixel flips, and saves a 4-frame slow pan:

```
xvfb-run -a godot --path . --rendering-driver opengl3 -- --adventure gen_example --flicker-test "gen_example_map@0,0,0@0" --out /tmp/shots
```

Before (four frames of a slow pan; roads drop out in different places each frame) and after:

![before](screens/silk/road_before.png) ![after](screens/silk/road_after.png)

Silk city rooms: the cobbled road at the gate and the groves track (1-2 cm above the ground) showed no flips and
no speckling in the same test, so they were left alone. Generated town rooms have no road strips.

## Regional music

The adventure maps each room to a ring (`room_rings`) and each ring to a track (`ring_music`); `room_music`
still wins for a single room. `music_fade` (2 s here) is the crossfade on room change (Audio.music already
crossfades between its two players). `GameState.explore_music` does the lookup; the validator checks tracks and
rooms.

No openly licensed Spanish or Mediterranean tracks could be downloaded from this environment (OpenGameArt and
Freesound are blocked), so every ring uses the closest existing track. **Slots that want regional music**
(add the file under `audio/music/`, an entry in `data/audio.json`, credit in `data/assets.json`, then point
`ring_music` at it):

| Ring | Rooms | Stand-in now |
|---|---|---|
| outskirts | sc_outskirts_east, sc_outskirts_west, sc_mulberry_groves | wander |
| gate | sc_merchant_gate | arrival |
| market | sc_market_square | explore |
| weavers | sc_weavers_streets | remembrance |
| waterfront | sc_waterfront | fathom |
| palace | sc_palace, sc_palace_hall | logical_consequence |
| interiors | the other interiors | camp |
| tavern | sc_tavern | camp |
| guild | sc_guild (part 3) | camp |

## Adventurers' Guild and new NPCs

The market's empty shop ShopWN2 (beside the tavern) is now the door to `sc_guild` (builder
`_sc_guild` in `tools/build_silk_city_rooms.gd`): the hall, a counter with the guild master, tables and the
**job board** (an interactable that plays `data/dialogue/sc_guild_board.json`). The board shows one choice per
city sidequest listed in `data/city_life.json` "job_board" while that quest is unknown; taking it sets
`sc_job_<quest>`, which the quest's `start_if` reads (`sc_q_debts`, `sc_q_heresy`). Add a sidequest to the board:
list it in job_board, add a choice that sets `sc_job_<id>`, and give the quest `start_if: "sc_job_<id>"` (the
validator checks the first two).

![guild](screens/silk/guild.png)

New people (names from `CampaignGen.markov_name` through `--name-gen`, seeds recorded in each unit's
`_name_source`):

| Unit | Name (seed, draw) | Where | Worksheet ID | Talks through |
|---|---|---|---|---|
| sc_guild_master | Stahemount (5150, 0) | sc_guild | SC-033 | sc_sheet_033 |
| sc_barkeep | Stor (5150, 2) | sc_tavern | SC-032 | sc_sheet_032 |
| sc_regular_a | Stridge (5150, 3) | sc_tavern | SC-032 | sc_sheet_032 |
| sc_regular_b | Belackrock (5150, 4) | sc_tavern | SC-032 | sc_sheet_032 |
| sc_consul_nordheim | Otanna (5151, 2) | sc_consul_chambers | SC-035 | sc_sheet_035 |
| sc_harbour_master | Rhome (5151, 3) | sc_harbour_office | SC-063 | sc_sheet_063 |

Stat blocks copy the gate clerk. New factions: `sc_city` (city standing) and `sc_guild` (guild standing).

## Cats

`scripts/city/cats.gd`, data in `data/city_life.json` "cats" (one per worksheet cat row: SC-081 market,
SC-082 waterfront, SC-083 weavers' streets) and "cat" (speed, ranges, timings).

- A cat wanders round its start point, and every 12-25 s walks to the nearest `CatHole`, vanishes for 2-5 s and
  comes out of another one in the same room. The builder's `_catdoor()` adds a small dark opening at the foot
  of a wall plus a CatHole; three per city room (guild/ShopEN2/Exchange, two workshops and the dye house, two
  warehouses and the harbour office). A CatHole can also go on any gap by hand (PSX Room dock or a builder).
- **Petting**: click a cat; the leader walks up and pets it. Its `pet` bark plays (pool = its ID, optional) and
  the flag `<flag>_petted` counts pets (`sc_cat_market_petted`...).
- **Lead hook**: give a cat `"lead": {"if": "<condition>", "to": [x, z], "flag": "<flag>"}`. When petted while
  the condition holds, it walks to the spot, waiting if the party falls 6 m behind, and sets the flag when the
  leader arrives. All three ship with an empty lead.
- Cats bark too (`cat` and their own pool), and guards nearby use the `cat_nearby` situation.

**Sprite.** No cat sprite is in the repo and OpenGameArt is blocked here, so the cats are the LPC wolf
(`lpc_wolf`, Stephen Challener/Redshrike, credited in `art/sprites/CREDITS_creatures.md`) scaled to 0.6 and
tinted per cat. Swap in a CC0/CC BY cat sheet by adding it to `data/sprites.json` and setting `cat.sprite`.

![cat](screens/silk/cat.png) ![bark](screens/silk/bark.png)

## Crime and jail

`scripts/city/crime.gd`, data in `data/city_life.json` "crime" (per city, keyed by adventure id).

1. **Incident.** Attacking a non-hostile person in a city room (`rooms_prefix` "sc_") calls
   `CityCrime.on_provoked` from `main.explore_ability_on` before anyone turns hostile. Standing drops
   (`standing`: sc_city -25, sc_palace -10), the `sc_wanted` flag goes up, `guards` (3) guards converge round the
   party (existing guards plus spawned `guard_unit`s), the guard pool's `arrest` bark plays and the arrest
   dialogue (`sc_arrest`) opens: **surrender** or **resist**.
2. **City quests fail.** City quests carry `"fail_if": "sc_wanted"` (sc_q_debts, sc_q_heresy; the main quest
   files in part 7 too), so every active one fails on the incident through the normal quest book.
3. **Surrender** moves the bag and gold into the saved confiscation record and loads `sc_jail` at the cell.
   **Resist** turns the guards hostile and starts the fight.
4. **Jail** (`_sc_jail`, under the town hall): a walled cell; three ways out, each a ruleset check in
   dialogue: pick the cell door (Sleight of Hand DC 15, `sc_jail_door`), squeeze through the cats' gap
   (Acrobatics DC 12, whole party, `sc_jail_gap`), or bribe the jail guard (Persuasion DC 14,
   `sc_jail_guard`). Each fires `city_escape`: the party is put in the guardroom (`yard`), where the evidence
   chest (`sc_jail_evidence`, `city_recover`) gives the gear back. The stairs lead up to the square.
5. **After an escape** guards (`guard_units`) in the walled rooms are hostile on sight (the `escape` and
   `wanted` barks fit here). The rooms in `outside` (the outskirts and groves) are safe ground. The silk city has
   no world map yet, so "flee" means getting outside the walls; re-entering the city finds the guards hostile.
6. **Saved state**: `GameState.crime` {city: {wanted, jailed, escaped, confiscated {items, gold}}}, in
   save/load, `SAVE_VERSION` 7 with a migrate step; standing is the faction flag `faction_sc_city`.
   Condition flags `sc_wanted`, `sc_jailed`, `sc_escaped` are kept in step on every room load.
7. **Hooks** for the worldgen reputation work: `CityCrime.incident(city, victims)`, `is_wanted(city)`,
   `standing(city)`, `clear(city)`, and the `crime` table (any city: prefix, guards, jail, standing table).

![jail](screens/silk/jail.png)

## Placeholder slots by ID

Guild board: `[PLACEHOLDER SC-033 job board]`, `[PLACEHOLDER SC-033 job <quest>]`, `[PLACEHOLDER SC-033 job taken]`,
`[PLACEHOLDER SC-033 back to the board]`, `[PLACEHOLDER SC-033 leave board]`. Cat petting:
`[PLACEHOLDER SC-081|082|083 pet]` (barks.json, situation `pet`). Guild master and tavern people: SC-033 and
SC-032 bark pools and `sc_sheet_033.json` / `sc_sheet_032.json`.

Crime and jail: `[PLACEHOLDER SC-006 arrest]` and the arrest choices; `[PLACEHOLDER jail ...]` slots in
`sc_jail_door`, `sc_jail_gap`, `sc_jail_guard`, `sc_jail_evidence`.

Barks: every NPC, Guard, Wanderer and Cat row (SC-005..008, 013..015, 018, 019, 026, 030, 035, 039..045,
047, 050, 052, 060, 061, 063, 068, 069, 071, 072, 076, 079, 081..083) has
`[PLACEHOLDER SC-0xx bark]` in `data/barks.json` and `[PLACEHOLDER SC-0xx dialogue]` in
`data/dialogue/sc_sheet_0xx.json`. Guard situations: `[PLACEHOLDER guard <situation> bark]`.

## Limits

- Night is the flag `night`; the city has no clock yet, so `idle_night` plays only when something sets it.
- Existing silk city NPCs keep their earlier CLAUDE-DRAFT conversations; the `sc_sheet_*` stubs are used where
  data points at them.

## Choices I made

1. Barks run in every room (not only the city): a room with no pooled speakers is silent.
2. Crowd wanderer rows map to the crowd nearest their worksheet place (Queue: SC-008, MarketW: SC-043,
   MarketE: SC-044, Fountain: SC-045, LaneW: SC-060, LaneE: SC-061, Quay: SC-068, Dockers: SC-069).
3. Bark lines with no situation prefix go under `party_passes`.
4. Placeholders are shown in game (so missing lines are visible while testing).
5. Road width rule camera_size / 80 (about 1.5 snap steps), rather than turning snapping off for roads, to keep
   the PS1 wobble.
6. Ring stand-ins as in the music table; the palace hall shares the palace ring, the tavern and guild get their
   own rings (same stand-in) so a regional tavern tune can drop in alone.
7. New NPC names: seeds 5150 and 5151; "Narrow" (5150 draw 1) was skipped as an English word.
8. The barkeep and both regulars share SC-032 (the tavern row); the guild master uses SC-033 (the guild row).
9. Cats: LPC wolf cut-down stand-in (no cat art reachable); scale 0.6; tints per cat.
10. Cat doors are dark 0.45 x 0.4 m openings drawn on the wall face (the kit walls stay solid; cats vanish at
    the hole rather than walking through).
11. Taking a board job sets `sc_job_<quest>`; the two existing city quests now start on it (they had no start).
12. Crime: standing -25 city / -10 palace; 3 guards; DCs 15 (lock), 12 (gap, whole party), 14 (bribe); the
    bribe is a promise (the purse is confiscated), so it is a Persuasion check.
13. Only the bag and gold are confiscated; equipped weapons and armour stay on the characters.
14. Failing the escape checks can be retried (no time pressure in the cell yet).
15. Escaping puts the party in the guardroom; the outskirts and groves count as outside the walls.
16. Wanted is set at the incident (so quests fail at once), and guards turn hostile on sight only after an
    escape; surrendering keeps them neutral.
