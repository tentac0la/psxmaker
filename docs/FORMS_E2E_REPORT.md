# Forms end-to-end test: an occult-noir boilerplate

Run on 2026-12-13 (Godot 4.6.2, headless editor plus Xvfb with `--rendering-driver opengl3` for the screenshots).
Goal: customise the **noir** system with the human-readable forms around a small occult-detective adventure, then
play it, and list everything that got in the way.

## Source and licence

I searched for a short urban-fantasy or occult investigation one-shot under CC BY, CC BY-SA or CC0 and found none
whose licence I could confirm on its page. The adventure is therefore an **original boilerplate skeleton**:

- neutral roles only (Client, Informant, Cop, Demon, Thrall);
- `[PLACEHOLDER]` for every line of story text, so the owner writes the words;
- genre themes only: a hard-bitten occult investigator, a city with a hidden underworld, a bargain with a demon, a
  cursed object, a faction of the hidden court.

It uses no names, characters, places, spells or text from Hellblazer/Constantine, the Dresden Files or any other
work. The credit line (Adventures › Description and credit) says: original boilerplate, CC BY 4.0.

## What was built, form by form

Everything was entered through the editor's own Controls by a throwaway driver (`--forms-e2e`, not committed: see
"Choices"). The driver set LineEdit text and emitted `text_changed`/`text_submitted`/`focus_exited`, selected
OptionButton items and emitted `item_selected`, pressed Buttons, toggled CheckBoxes, picked from ▾ / `+ Add command ▾`
popups, and used the icon Library dialog. Where no control exists, it's marked **GAP** below.

| Step | Form | What I did | Result |
|---|---|---|---|
| 1 | Story › Systems (noir) | Picked `ability menu` = command; `+ add` rows in Skills (`occult`, Head), Tags (`marked`), Resources (`favours` 0–3, start 1), Statuses (`noir_hexed`, hit −1), Abilities (`noir_hex_bolt`: attack, Occult check, 1d6, 8 m, applies Hexed 2 rounds); `+ class` **Occult Investigator** (`noir_occultist`: skills occult + read, level-1 abilities punch + hex bolt); Backgrounds `+ add` **Hedge practitioner** (trains Occult); Pick effects: `add pick` hex bolt → `+ pick effects` → `+ effect` (when check, skill occult, bonus +1). Save. | `data/systems/noir/*` ([01_systems](e2e/01_systems.png)) |
| 2 | Story › Factions | New `hidden_court`: default affinity 0, hostile below −5, friendly above 5, price mod `{hostile +50%, neutral +10%, friendly −20%}`. | `data/factions.json` ([02](e2e/02_factions.png)) |
| 3a | Story › Statuses (noir) | New `noir_warded` (Mods `{"ac": 1}`). | ([03](e2e/03_statuses.png)) |
| 3b | Story › Items (noir) | New `noir_cursed_locket`: accessory, price 40, passive Warded, icon `gi:delapouite/heart-necklace`. | ([04](e2e/04_items.png)) |
| 3c | Story › Animations | Copy of `fx_hit_spark_32_a` → `noir_hex_burst` (16 fps, sfx hit), ▶ Preview. | ([05](e2e/05_animations.png)) |
| 3d | Story › Units (noir) | Copy of the Detective → `noir_occultist` (the class's sample unit); copies of the Resident → `noir_client`, `noir_informant`, `noir_cop`, `noir_demon` (9 HP, hex bolt, allegiance Hidden Court, aggressive), `noir_thrall` (4 HP). | ([06](e2e/06_units.png)) |
| 3e | Story › Abilities | Hex Bolt: description, menu group *Occult*, **Library** → search "curse" → `gi:lorc/cursed-star`, hit animation `noir_hex_burst`, projectile `kenney_particles/magic_01.png` (14 m/s, arc 0.5), on-use sound `cast`. | ([07](e2e/07_abilities.png)) |
| 4 | PSX Room dock | **New room** ×3, then Wall/Pillar/Crate, Props tab (desk, barrel), Unit, Spawn point, Exit, Object, Cutscene buttons; Validate; Ctrl+S. `noir_occ_office` (Client + intro cutscene marker), `noir_occ_street` (Informant, Cop), `noir_occ_den` (Demon + 2 Thralls in group `den`, altar object). | `rooms/noir_occ_*.tscn` ([office](e2e/room_noir_occ_office.png), [street](e2e/room_noir_occ_street.png), [den](e2e/room_noir_occ_den.png)) |
| 5a | Story › Quests | New `occ_case`: 3 stages (hired → den → locket), objectives with `done if` conditions (`occ_tip`; `occ_bargained or noir_occ_den_cleared`), Then go to, rewards 25 gold / 100 XP. | ([08](e2e/08_quests.png)) |
| 5b | Story › Dialogue | `occ_informant`: a choice with **Roll a skill check** (Occult, difficulty 8), Pass/Fail → `+ new line...`, the pass line sets `occ_tip`; Leave. `occ_cop`: one line. | ([09](e2e/09_dialogue.png)) |
| 5c | Story › Events | `occ_hire` (If quest not started → text + Start quest, else text); `occ_bargain` (text, **Choice**: bargain → Add to flag `faction_hidden_court` +5, Set flag, text / refuse → text + **Start combat** group `den`); `occ_locket` (If bargained or den cleared → Give item, Complete quest, End adventure). | ([10](e2e/10_events.png)) |
| 5d | Story › Cutscenes | New `occ_intro`: plays once (`seen_occ_intro`), a narration line and the entry speech. | ([11](e2e/11_cutscenes.png)) |
| 6 | Story › Adventures | New `occ_noir`: Ruleset custom, start room/spawn, Detective travels, gold/items/flags, the 3 rooms ticked, music (explore *depths*, battle *battle_spookmix*, credits *remembrance*, den *reckoning*, ▶ preview), sounds (combat_start, spotted), reveal highlight (colour, opacity, name above, pulse), description, credit. Then **Upgrade data files** (see B4). | ([12](e2e/12_adventures.png)) |
| 7 | ▶ buttons | See the table below. | all land in the right adventure and room |

### ▶ / Test buttons

Each button was pressed, then the launch command it set (`editor/run/main_run_args`) was captured, the run was stopped, and the
same command was then run headless:

| Button | Command it sets | Headless run |
|---|---|---|
| Adventures › ▶ Play it | `--adventure occ_noir` | custom ruleset, `Entered noir_occ_office.` |
| Systems › ▶ Test in game | `--adventure occ_noir --system noir` | `Entered noir_occ_office.` |
| Events › ▶ Run event | `--adventure occ_noir --room noir_occ_den --spawn start --event occ_bargain --event-from 0` | `Entered noir_occ_den.` |
| Dialogue › Test in game | `--adventure occ_noir --room noir_occ_street --spawn start --talk occ_informant` | `Entered noir_occ_street.` |
| Cutscenes › Test in game | `--adventure occ_noir --room noir_occ_office --spawn start --cutscene occ_intro` | `Entered noir_occ_office.` |
| PSX Room › ▶ Playtest this room (street) | dialog: adventure + spawn → `--adventure occ_noir --room noir_occ_street --spawn from_office` | `Entered noir_occ_street.` |

### Played to the end

`scripts/tests/occ_test.gd` (new, registered as `--occ-test`) plays the whole adventure: intro → hire → Occult check
(retried until it passes) → den → bargain *or* fight → locket → end.

```
godot --headless --path . --quit-after 200000 -- --adventure occ_noir --player-class noir_occultist --occ-test bargain|fight
```

- bargain: `RESULT bargain: locket=1 quest_occ_case=99 ended=true`
- fight (4 runs): won 3 of 4 (`quest_occ_case=99 ended=true`); in the loss the party was downed. Party: Occult Investigator + Detective, 4 HP each, against a 9 HP Demon and two 4 HP Thralls. The numbers are placeholders for the owner to balance.
- Validator: `[data] 0 problem(s)`. Smoke: 29 `[P1] ... PASS`, `[smoke] DONE`. The existing `--noir-test` still passes (`fails=0 solved=true`).

## Issues

Size: S = under an hour, M = a few hours, L = a day or more.

### Bugs

| # | Issue | Suggested fix | Size |
|---|---|---|---|
| B1 | **Fixed in passing (it blocked the test).** The Systems form crashed while drawing noir's character-creator step (`creator.gd:87`): a point-buy step with no `cost` table. `st.get("cost", [])` returns `[]`, so the key is never created, and `st["cost"]` then fails. The form stopped rendering past that point. | Done: `st.get("cost")`. | S |
| B2 | Systems › Meta › **ability menu**: values and labels are out of step. The values are `["", "command", "wheel"]` and the labels are `small wheel / radial / command`. Picking "radial (big popup wheel)" saves `command`, and picking "command (command menu)" saves `wheel`, which the validator rejects. `radial` can't be chosen at all. | `meta.gd`: values `["", "radial", "command"]`. | S |
| B3 | Saving the Systems form drops `"_format": 1` from the system's content files (`abilities/items/statuses/units.json`). | Keep the top-level `_`-keys in `save_content`. | S |
| B4 | New files from Dialogue, Events and Cutscenes are written with no `format`. The validator then warns "data format 0 … upgraded on load" for each one, until **Adventures › Upgrade data files** is pressed. | Write the current format in each `_new_*`. | S |
| B5 | Dialogue › **Roll a skill check** lists the skills of `rules.json`'s ruleset (5e: Acrobatics…). A conversation for a custom-system adventure can't pick `occult`. After adding `"ruleset": "custom", "system": "noir"` to the file by hand, the dropdown shows *Endure* for a stored `occult`: `_ruleset()` ignores `system`. Touching the dropdown then silently changes the skill. | Resolve the ruleset and system from the owning adventure (PlaytestLaunch already finds it), and call `use_system`. See G2. | M |
| B6 | **New adventure** copies `start.json`'s 5e companions (fighter, ranger, wizard, cleric) even for a custom-ruleset adventure. Nothing warns about it; I removed them through the party grid. | Start with no companions, or clear the ones that don't match when the Ruleset changes. | S |
| B7 | The Adventures **Problems** pane lists about 20 false "unknown item" errors (system items such as `brp_tonic` and `noir_coffee`), while the validator says 0 problems. It checks inventories against the 5e items only. ([12](e2e/12_adventures.png)) | Use `GameData.content("items")`. | S |
| B8 | PSX Room › **Validate**: says "Unit1: neutral with no dialogue or group" for a unit that has an `event`. It also doesn't check `event` ids: the den reported "Room looks good" while both of its events were still missing. | Count `event` as talkable, and check it against `data/events`. | S |
| B9 | Units › **Copy** from the noir Resident carries its hidden `"generated": "noir_resident"` (only visible in *Other fields* JSON). Rooms leave such spots empty for the noir case generator, so the copied Client, Informant, Cop and Demon **silently never spawned**. I found this from the playthrough, not from any form or the validator. | Drop `generated` on Copy, or have the validator warn when a room outside the noir case places a generated unit. | S |
| B10 | Saving any database tab rewrites every float in the file (`2.0` → `2`, `0.0` → `0`). That gives large unrelated diffs in `animations.json` and `factions.json`. | Write with `_intify` consistently on load and save, or keep the original text for untouched entries. | S |
| B11 | The Units heading stays "Detective (noir_occultist)" after the Name is changed (a stale heading on copies). ([06](e2e/06_units.png)) | Redraw the heading on Name change. | S |
| B12 | (pre-existing, also on `main`) `--psx-system-selftest` fails: "abilities: saving changed other abilities". | Investigate the ability editor's save normalisation. | S |

### Gaps (no control for something a person needs)

| # | Gap | How I did it instead | Suggested fix | Size |
|---|---|---|---|---|
| G1 | **Adventures: no System picker.** A `custom` adventure needs `"system": "noir"`. | Set the key in the form's data, then redrew the form. | A System dropdown under Ruleset (shown for custom); filter the party list by it. | S |
| G2 | **Dialogue: no ruleset/system setting** (see B5). | Set `ruleset` and `system` in the file's data, then `check.skill = occult`. | Infer it from the adventure, with an override dropdown next to Folder. | M |
| G3 | **Abilities tab can't create an ability** (no New/Copy). Its fields are split: type, check, damage-from-weapon, status and rounds live in the Systems › Abilities grid; icon, animation, projectile, sounds, description and group live in the Abilities tab. | Added the row in Systems, saved, then edited it in Abilities. | New/Copy in Abilities, plus the type, check and status fields there. | M |
| G4 | **PSX Room dock edits nothing it places.** Unit id, side, role, group, dialogue, event and allegiance, exit target, spawn name and cutscene id are all Inspector-only. Every block, marker and prop lands at the camera centre (the drop point), so a person drags each one. | Set the Inspector properties and positions on the selected node. | A small "Selected" panel in the dock with the 3–5 key fields per marker type (with dropdowns for ids), and "place at clicked point". | M |
| G5 | The PSX Room dock has **no Save**; you save with Ctrl+S. New room always adds a `Start` spawn at the origin, even where it isn't used (den). | `EditorInterface.save_scene()`. | A Save button next to Validate (validate and save); a "first spawn name" field on New room. | S |
| G6 | A class's **sample unit**: Systems Problems says it is missing, but you can't create it from there. In Units, `class`/`kind`/`ruleset`/`system` exist only in *Other fields* JSON. | Copied the Detective, then edited the `class` in Other fields JSON. | A "Create sample unit" button on the class row. | S |
| G7 | Statuses tab shows only name, desc and mods (hit/ac/skip turn are in the Systems grid; rule flags only in JSON). The Items tab's Icon is a plain text box with no **Library** picker (Abilities has one). | Typed the `gi:` id. | Reuse `_picture_field` with Library for items; add the rule-flag checkboxes. | S |
| G8 | Quests › **Then go to** lists the stage ids as they were when the form was drawn; renamed or new stage ids appear only after a redraw. | Redrew the form. | Redraw the dropdowns when an Id field loses focus. | S |

### Inefficiencies

| # | Issue | Suggested fix | Size |
|---|---|---|---|
| I1 | Content just added in the Systems form (a status, an ability) isn't offered in that form's own dropdowns (ability → status, Pick effects → add pick) until **Save + switch away and back**. | Refresh `_content` from `pack_content` on `_changed(true)`. | S |
| I2 | Dropdowns list **every system's** ids: the status dropdown has 122 entries and Pick effects about 600. The Adventures party grid shows about 70 companions from all systems, and *Its rooms* about 60 rooms. ([12](e2e/12_adventures.png)) | Filter by the open system (prefix or `system` field); for adventures, filter by ruleset/system and a room search box. | S |
| I3 | Abilities, items and statuses are each editable in **three places** (the Systems content grids, the database tabs and the Abilities tab), each with a different subset of fields. | One editor per kind, with the others linking to it ("Edit in…" already exists one way). | M |
| I4 | Units: the only practical way to get `ruleset`/`system`/`kind` onto a system unit is to **Copy** an existing one, which also copies hidden fields (B9). | Set those keys on New when the source is a system. | S |
| I5 | Dialogue check: about 12 actions. Pass → `+ new line...` jumps to the new line, so you navigate back to set Fail. | Stay on the choice, and offer "write it now" as a link. | S |
| I6 | Room Validate is a modal popup; each save needs Validate → close → Ctrl+S. | Show problems in the dock and validate on save. | S |
| I7 | Pressing any ▶ rewrites `project.godot` (the `[gui]` section is moved when `main_run_args` is set and restored), which leaves a stray diff. | Pass args with `EditorInterface.play_custom_scene` plus a temp file, or restore the original text. | S |

### Layout problems

| # | Issue | Screenshot | Suggested fix | Size |
|---|---|---|---|---|
| L1 | The Story tab strip has 16 tabs in one row. At 1600 px with the PSX Room dock open, Dialogue…Adventures scroll off to the left. | [07](e2e/07_abilities.png), [10](e2e/10_events.png) | Group into two rows or sections (Rules / Content / Story), or use a left-hand list. | M |
| L2 | The Systems form is wider than its panel: the Stats/Skills `desc`/`text` columns are cut off with no horizontal scroll, and the help text overflows. | [01](e2e/01_systems.png) | Wrap long text columns (expand fill + `custom_minimum_size`), and let the form scroll horizontally. | S |
| L3 | The Adventures left pane is filled by the false Problems list (B7), and the party grid is a wall of dropdowns (I2). | [12](e2e/12_adventures.png) | Fix B7/I2; collapse Problems to a count. | S |
| L4 | In the 3D view, room marker labels overlap: long `[PLACEHOLDER]` unit names at one height make a pile of text, and units without sprites draw as magenta capsules. | [den](e2e/room_noir_occ_den.png) | Shorten labels to the id, offset them per marker, and show the sprite or a neutral capsule. | S |
| L5 | The Events **Choice** row shows an unlabeled empty "text" box (the prompt) next to the options. | [10](e2e/10_events.png) | Label it "Prompt (optional)". | S |

## Top 10 fixes (ranked)

**Status: all ten fixed in the follow-up PR** (see "Follow-up fixes" below).

1. **B2** Ability menu dropdown saves the wrong value or an invalid `wheel`. (S)
2. **G1** System picker on Adventures. Without it, a custom-system adventure can't be made in the forms. (S)
3. **B5 + G2** Dialogue skill checks use the adventure's system skills. (M)
4. **B9** Copy no longer carries `generated`, and the validator flags generated units in other rooms. NPCs silently vanished otherwise. (S)
5. **G4** PSX Room "Selected" panel (unit/exit/spawn/cutscene fields, place at click). (M)
6. **G3 + I3** One ability editor with New/Copy and all its fields. (M)
7. **B6** New adventures don't inherit 5e companions. (S)
8. **B7** Adventures Problems: stop the false unknown-item errors. (S)
9. **B3 + B4** Keep `_format`/`format` on save and new files. (S)
10. **I1 + I2** Fresh, system-filtered dropdowns. (S)

## Follow-up fixes

1. B2: the ability menu values are now `""`, `radial` and `command`, matching their labels.
2. G1: Adventures has a **System** dropdown when Ruleset is custom. Problems flags a custom adventure with no system.
3. B5/G2: Dialogue gets a **Rules** dropdown next to Folder. *Auto* uses the ruleset and system of the adventure that plays the conversation, so check skills are that system's. A file can override it.
4. B9: Units › Copy drops `generated`. The validator flags a generator stub placed outside the noir case's rooms.
5. G4: PSX Room › Build has a **Selected** panel with the key fields of a unit, exit, spawn point, cutscene or object (id dropdowns), plus x/z position, all undoable. A **Place where I click** option puts the next Floor/Unit/Exit… at the clicked floor point.
6. G3/I3: Story › Abilities has **New/Copy**, and for a system it also shows Type, Check, weapon damage, Applies status and rounds. A new ability also appears in Systems › Abilities.
7. B6: changing an adventure's Ruleset or System drops companions that don't fit it, so the 5e party goes.
8. B7: Adventures Problems checks items against every system's items.
9. B3/B4: the Systems content save keeps `_format`/`_doc`. New Story files get their `format` stamped on write.
10. I1/I2: Systems dropdowns include rows added but not saved yet (a new id redraws the form when you leave it). They list this system's ids first plus the shared 5e ones, never another system's. Adventures › The party shows only companions of the adventure's rules, and Its rooms is filtered (default: the system's prefix; ticked rooms always show).

## Fixed in passing

- B1: `addons/psx_dialogue/system_sections/creator.gd`: the Systems form no longer crashes on a point-buy step without a cost table.

## Files

- Content: `data/systems/noir/{system,abilities,items,statuses,units}.json`, `data/factions.json`, `data/animations.json`,
  `data/adventures.json` (`occ_noir`), `data/dialogue/occ_*.json`, `data/events/occ_*.json`, `data/quests/occ_case.json`,
  `data/cutscenes/occ_intro.json`, `rooms/noir_occ_{office,street,den}.tscn`.
- Test: `scripts/tests/occ_test.gd`, registered in `scripts/tests/runner.gd` as `--occ-test`.
- Screenshots: `docs/e2e/*.png` (editor at 1600×1000, halved).
