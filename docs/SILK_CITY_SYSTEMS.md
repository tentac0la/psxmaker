# Silk city systems

What was built for the silk city (`data/adventures.json` "silk_city") so the owner's worksheet text drops in.
Every line slot ships as `[PLACEHOLDER SC-0xx ...]`, keyed by the worksheet ID
(`drafts/silk_city/worksheet_template.xlsx`). Claude wrote no dialogue, barks or flavour text.

| Part | PR |
|---|---|
| Barks, worksheet importer | #178 |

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

## Placeholder slots by ID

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
