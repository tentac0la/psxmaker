# Ruleset layer: brief

## Goal
Make the game system swappable. Today D&D 5e (SRD 5.2.1) is assumed throughout the code. Pull those
assumptions behind one **ruleset interface**, with **5e as the only ruleset**, and **nothing changing in play**.
Later, other systems (Shadowdark, Mothership, Call of Cthulhu, Vampire: The Masquerade, Lancer...) plug in as
further rulesets, each its own task. This task is the architecture only.

## What "done" means
- A `Ruleset` base (e.g. `scripts/rulesets/ruleset.gd`) and `scripts/rulesets/dnd5e/` implementing it.
  The active ruleset is chosen in data (e.g. `data/rules.json` "ruleset": "dnd5e", or per adventure in
  `data/adventures.json`) and is reachable from game code and, where needed, editor tools.
- Ruleset-specific data can live with the ruleset (e.g. `data/rulesets/dnd5e/` for classes, spell lists,
  backgrounds, feats...), or stay where it is with the ruleset naming its tables. Pick one and document it.
- Combat, AI, dialogue checks, interactables, the character sheet/pause menu, level-up, the creator and the
  data validator ask the ruleset instead of assuming 5e. Shared engine pieces (rooms, movement, sight,
  dialogue/cutscene/quest flow, inventory, saves, editors, art) stay ruleset-agnostic.
- **No behaviour change.** Every check below passes before and after, and saves made before load after
  (bump `SAVE_VERSION` + `GameState.migrate` only if the save format changes).
- `README.md` gets a "Rulesets" section: the interface, how to add a ruleset, what's 5e-only. Update
  `CLAUDE.md` if the ground rules change.
- A short `docs/ruleset_next.md`: what a second ruleset would have to provide, the parts of the interface you're
  least sure about, and a rough plan for one simple ruleset (Shadowdark is closest to 5e) to validate it.

## Where 5e is assumed now (starting points, not exhaustive)
- `scripts/unit.gd` (~960 lines): six ability scores and modifiers, proficiency bonus, AC/HP, saves,
  class levels/features/choices/ASIs, spell slots and prepared spells, resource pools, `ability()`
  (weapon-driven attacks), `recalc_stats`, `catch_up`, `to_save`/`from_save`.
- `scripts/combat.gd`: initiative (d20 + DEX), attack rolls vs AC, crits, advantage/disadvantage, saving throws,
  damage riders (Sneak Attack etc.), resistances, conditions, surprise, summons.
- `autoload/rules.gd`: `check()`, `d20()`, skills/saves, the condition language, the module system and its hooks.
- `scripts/ai_controller.gd`: scoring uses hit chance vs AC, spell DCs, slots.
- `autoload/dialogue_manager.gd`: skill checks (DC, contested `vs`, group `who: all`), the check display.
- `scripts/interactable.gd`: trap/lock checks.
- `scripts/item_rules.gd`, `scripts/level_up_dialog.gd`, `scripts/pause_menu.gd`, `scripts/hud.gd`,
  `scripts/character_creator.gd`, `scripts/ui/spellbook_dialog.gd`: 5e sheet, level-up, spells, creator.
- `scripts/modules/*`: optional 5e rules (shove, clash, terrain, reactions, stealth, weapon_mastery).
  They should become modules **of the 5e ruleset** (or declare which rulesets they support).
- `scripts/data_validator.gd`: validates 5e tables.
- Data: `classes.json`, `spell_lists.json`, `backgrounds.json`, `feats.json`, `deities.json`, `abilities.json`,
  `statuses.json`, `units.json` (stat blocks), `items.json` (weapon/armor blocks), `rules.json`.
- Editor tools read data via `GameData.table()` (no autoloads in the editor). The dialogue editor offers
  5e skills for checks; that list should come from the ruleset.

## Suggested shape (adjust if you find better)
- Interface questions a ruleset answers: roll a check (actor, skill/stat, difficulty or opposed) -> result;
  resolve an attack (attacker, ability, target) -> hit/crit/damage; initiative; what "health" and "defense"
  are; conditions; advancement (XP/levels or other); character sheet fields and creator steps; which data
  tables it uses and how to validate them; the list of skills/stats the editors offer.
- Move code, don't rewrite it: the 5e implementation should mostly be today's code relocated behind the
  interface. Keep diffs reviewable; several commits on the branch are better than one.
- Keep the core loop (turns, movement, AI turn structure, surfaces, sight) generic; let rulesets plug in
  numbers and resolution.

## Rules of engagement
- Work on branch `ruleset-layer`; open a PR to `main` when done. Don't push to `main`.
- Another session keeps working on content (rooms, dialogue, data, tools) on `main` meanwhile. Rebase on
  `main` before the PR and resolve conflicts.
- Follow `CLAUDE.md` (explicit types from Dictionaries, saves, validator for new references, editor tools
  without autoloads).

## Checks (all must pass, run several times since dice vary)
```
godot --headless --import --path .
godot --headless --path . --quit-after 300                 # "[data] 0 problem(s)"
godot --headless --path . --quit-after 90000 -- --smoke    # all "[P1] ... PASS", then "[smoke] DONE"
godot --headless --path . --quit-after 90000 -- --smoke --player-class <id>    # each of the 12 classes
godot --headless --path . --quit-after 400000 -- --adventure island --isle-test clan   # also dryad, peace
godot --headless --editor --path . -- --psx-plugin-selftest     # then delete rooms/selftest_room.tscn
godot --headless --editor --path . -- --psx-dialogue-selftest   # then git checkout data/dialogue/camp.json
```

## Registry and per-adventure rulesets (adventure-select)
- **Registry**: one manifest per system, `data/rulesets/<id>/ruleset.json`:
  `{"name": "D&D 5e (SRD 5.2.1)", "script": "res://scripts/rulesets/dnd5e/ruleset.gd"}`.
  The folder name is the id. `Ruleset.ids()` lists them, `Ruleset.path_for(id)` / `Ruleset.name_for(id)` read
  them (no script load), `Ruleset.exists(id)` checks the script. With no manifest, `path_for` falls back to
  `scripts/rulesets/<id>/ruleset.gd`. Registering a system touches no shared code. Ruleset-owned data tables
  can sit next to the manifest in `data/rulesets/<id>/`.
- **Which ruleset runs**: `--ruleset <id>` (CLI) > the adventure's `"ruleset"` in `data/adventures.json` >
  `data/rules.json` `"ruleset"`. `Rules.use_ruleset(adventure_ruleset)` swaps `Rules.ruleset` and reloads the
  modules it supports (hooks are rebuilt; only modules hook). `GameState.reset()` and the title screen's New
  game call it; `GameState.ruleset` holds the resolved id and is saved (`"ruleset"`; older saves default to
  rules.json, no version bump). `load_game` switches to the saved ruleset.
- **Title screen**: an OptionButton lists "Main story" (start.json) and each adventures.json entry with its
  ruleset name; New game starts the selected one (default = Main story, as before).
  Screenshot: `godot --path . -- --shot title`.
- **Validator**: each manifest's script exists; each adventure's `"ruleset"` exists.

### Adding a system: checklist
1. `scripts/rulesets/<id>/ruleset.gd` extending `Ruleset`; implement the interface (checks, attacks,
   defense/health labels, advancement, `tables()`, `validate()`, `supports_module()`, `ui_path()`).
2. `data/rulesets/<id>/ruleset.json` with `name` and `script` (optional `"help_action": true` turns on the BG3-style
   Help action, clicking a downed ally in a fight to get them up; only 5e has it. Custom systems: `combat.help_action`).
3. An adventure with `"ruleset": "<id>"` (Story > Adventures has no field for it yet: edit the JSON).
4. Test: `-- --ruleset <id> --smoke`, `-- --adventure <id>`; boot shows `[data] 0 problem(s)`.
5. Provide or hide each form below (via `ui_path` returning your own screen, or "" to hide it).

### Forms and editors that read ruleset data (where they assume 5e)
| Form | Reads ruleset via | 5e assumptions left |
|---|---|---|
| Character creator (`scripts/character_creator.gd`, `ui_path("creator")`) | `Rules.pretty`, `Rules.mod` | Wholly 5e: classes.json/backgrounds.json/feats, point-buy costs, six stats, `Rules.data["skills"]` read directly (not `ruleset.skills()`), background +2/+1, extra skill count. A new system should supply its own creator via `ui_path`. |
| Dialogue editor check fields (`addons/psx_dialogue/dialogue_editor.gd`) | `Ruleset.active().check_ids()/stats()/is_check_id()` | Uses `Ruleset.active()` = rules.json, not the adventure being edited; default new check is `persuasion` DC 12 (5e skill, d20 DC). |
| Story > Adventures (`addons/psx_dialogue/adventure_editor.gd`) | none | No `ruleset` field yet; "Party level" spin is 1..10 (5e level cap); companions = units with `"class"` (5e classes). |
| PartyMenu (`scripts/pause_menu.gd`) | `ui_path("level_up"/"spellbook")` | HP shown as `hp/max_hp`; equipment slots from `Unit.EQUIP_SLOTS` (weapon/ranged/shield/armor/accessory); level-up button keyed on `can_level_up()` (XP levels); spells button on `spell_list()`. Dialogs are built once in `_ready`, so the ruleset must be set before the main scene loads (it is). |
| Spellbook (`scripts/ui/spellbook_dialog.gd`, `ui_path("spellbook")`) | ruleset-owned | Wholly 5e: spell_lists.json, cantrips + prepared counts from classes.json "spellcasting". Return "" from `ui_path` to hide. |

## Consolidated interface (after BRP + PbtA)
One name per concept. Base defaults reproduce 5e, so 5e and BRP play unchanged. All in `scripts/rulesets/ruleset.gd`.

| Method | Purpose | Base / 5e default |
|---|---|---|
| `attach(rules)` | Hook `Rules` events when the ruleset becomes active (`Rules.use_ruleset`; hooks rebuilt on switch) | no-op |
| `data_dir()`, `rule_table(name)` | The ruleset's folder `data/rulesets/<id>/` and its rule tables | — |
| `GameData.content(table)` / `GameData.pack_files(table)` | **The** content-pack loader: `data/rulesets/<id>/{units,abilities,items,statuses}.json` and `.../packs/<pack>/*.json` merged into the shared tables (GameState at boot, editors read-only). Ids must start with `<id>_` | shared ids win |
| `class_table()` | Classes / playbooks / professions (`Unit.class_def`, party menu, validator) | 5e: classes.json |
| `creator_classes()` | Classes the creator offers | `class_table()` |
| `default_class()` | Test runs / F6 without a creator | first class (5e: fighter) |
| `start_party()` | Fixed party instead of a creator (BRP) | `[]` |
| `stat_mod(score)` | Score -> modifier (`Unit.mod`) | 5e table |
| `recalc(u, mods)` | Finish `Unit.recalc_stats`: health, defense, own stats | no-op |
| `on_long_rest(u)` | After `Unit.long_rest` | no-op |
| `u.rs` (Unit field) | **The** per-unit ruleset state dict, saved as-is | `{}` |
| `check(u, what, dc, adv, dis)` | A check. Result may add `"tier"` and `"branch"` | d20 + bonus >= dc |
| `has_partial_results()` | `check()` can return `"branch": "partial"`; dialogue goes to the choice's `"partial"` node (else success). Editor shows a Partial target | false |
| `stat_save(u, stat, dc)` | Trap rolls | d20 + mod |
| `die_faces`, `dc_text`, `dc_hint`, `bonus_text`, `roll_text`, `roll_text_short`, `result_text` | Dialogue / editor check display | d20, "DC n", "SUCCESS"/"FAILURE" |
| `defense_against(attacker, target)` | The number an attack must beat (combat + AI hit chance) | `defense(target)` |
| `attack_roll(...)` | Result may add `"note"` (log text) and any keys `final_damage` / hooks read | d20 vs defense |
| `damage_mod(u, stat)` | What `MOD` in damage means | ability mod |
| `damage_expr(user, ab, expr)` | Rewrite damage dice (PbtA `CLASS` = playbook die) | unchanged |
| `final_damage(user, ab, target, dmg, expr, roll)` | **The** damage hook: bonuses, partial-hit scaling, armor soak | unchanged |
| `attack_resolved` hook ctx `"roll"` | The `attack_roll` result, for after-hit rules (PbtA counter-blows, strain, trackers) | — |
| `group_success(results)` | Dialogue group check (`"who": "all"`): every living member's `check()` result in, overall success out. FitD: the best roll carries the group | everyone must pass |
| `after_check(u, what, r)` | After a dialogue check resolved for the rolling unit (stress, XP marks...) | no-op |
| `check_def(u, c, dc, adv)` | A dialogue/interactable check dict `{"skill","dc","learn"?}` (dialogue manager calls this). Result may add `"note"`, shown under the result. Shoes uses it to learn skills | `check(u, c.skill, dc, adv)` |
| `order_turns(order, rolls)` | The turn order for a fight (`Combat.start`) | highest roll first (Lancer alternates sides) |
| `can_use_ability(u, id, ab)` | Extra limits on an ability, called from `Unit.can_use` (heat interlock, systems offline, once-per-turn) | true |
| `on_zero_hp(u, overflow)` | HP just hit 0 (`Unit.take_damage`): return true if the ruleset keeps the unit up (it sets `u.hp`; Lancer structure damage) | false |
| `can_level_up(u)` | The party menu / HUD level-up test | XP reached the next level, below `level_cap()` |
| `hud_line(u)` | Extra line under the turn status in the HUD | "" |
| `unit_label(u)` | Text over a unit in the world | `name hp/max` |
| `"cost": "full"` (ability field) | Needs and spends both the action and the bonus action (`Unit.can_use`/`spend`; the AI considers it) | unused in 5e |
| Rules events `ability_used`, `combat_end`, `ai_turn` | After an ability's cost is spent / a fight ends / an AI unit's turn starts (async ok); see `autoload/rules.gd` | no handlers |
| `item_use(spec, target)`, `dialogue_event(ev, party)` | `{"type": "ruleset", ...}` items / dialogue events | none |
| `creator_scores`, `creator_tabs`, `creator_picks_title`, `creator_picks`, `creator_finish`, `starting_hp`, `class_summary` | **The** creator hook set for the shared `character_creator.gd` (point buy or array; tabs Identity/Origin/Abilities/Skills/Picks/Look). A ruleset may instead return its own scene from `ui_path("creator")` (BRP) | 5e point buy |
| Dialogue `"ruleset"` (per file) | Checks validated / edited against that ruleset; without it, any adventure's ruleset is accepted | — |

### Old names on the paused branches -> consolidated names
| Branch | Old name | Use instead |
|---|---|---|
| fitd | `register(rules)` | `attach(rules)` |
| fitd | `content_dir()`, `table(name)` | `data_dir()`, `rule_table(name)` |
| fitd, ironsworn | `resolve_hit(combat, user, ab, name, target) -> bool` | `attack_roll` (+ `note`), `final_damage`, `attack_resolved` hook |
| fitd, majestic, lancer | `on_long_rest` / `on_rest` / `rest` | `on_long_rest(u)` |
| fitd, ironsworn | `dialogue_events()` | `{"type": "ruleset", ...}` + `dialogue_event(ev, party)` |
| fitd, ironsworn | `check_choice_label`, `check_tag`, `check_spin_text`, `check_result_text`, `check_member_text` | `dc_text`, `bonus_text`, `roll_text`, `roll_text_short`, `result_text` |
| fitd | `check_branch(r)` | `check()` result `"branch"` + `has_partial_results()` |
| fitd | `group_success`, `after_check` | now on `Ruleset` (see the table above); defaults keep 5e |
| fitd, ironsworn, majestic, lancer | `creator_build`, `creator_def`, `creator_summary`, `creator_begin`, `creator_spec`, `creator_defaults`, `creator_valid`, `creator_tabs(creator, tabs)` | `creator_*` set above, or an own scene via `ui_path("creator")` |
| ironsworn | `validate_files`, `overlays` | `validate(p)`, `GameData.content` packs |
| ironsworn | `activate(rules)` | `attach(rules)` |
| ironsworn, majestic | `default_player_class()` | `default_class()` |
| lancer | `register_hooks(rules)` | `attach(rules)` |
| lancer | `recalc(u)` | `recalc(u, mods)` |
| lancer, majestic | `damage_taken`, `absorb_harm` | `final_damage(...)` |
| lancer | `defense_against(u, ability)` | `defense_against(attacker, target)` |
| lancer | `crit_damage(expr, roll)` | `crit_extra(expr)` |
| lancer | `content()`, `validate_content(p)` | `GameData.content(table)`, `validate(p)` |
| lancer | `on_zero_hp`, `order_turns`, `can_use_ability`, `can_level_up`, `hud_line`, `unit_label` | same names, now in the shared interface (table above) |
| majestic | `opposed_roll_unit`, `can_advance`, `check_picker_path` | `opposed_roll`; `level_cap`/`xp_for_level`; dialogue editor reads `check_ids()` |

## PbtA (data/rulesets/pbta)
A general Powered-by-the-Apocalypse engine on the Dungeon World SRD (CC-BY 3.0, `data/rulesets/pbta/LICENSE.md`).
Genres are **packs**: `data/rulesets/pbta/packs/<pack>/pack.json` (stat names, score array, defy stat, moves, playbooks,
GM moves, threats, trackers) plus that pack's units/abilities. An adventure names its pack (`"ruleset": "pbta", "pack": "neon"`);
the creator offers that pack's playbooks. A new genre is a folder, no code.
- Moves as actions: Strike (hack and slash) 10+ damage, 7-9 damage + counter-blow, 6- miss + counter-blow (and mark XP);
  Shoot 7-9 = -1d6; spell-like 7-9 = -1 ongoing. Party acts first (spotlight), then the GM.
- GM moves as enemy turns: a threat's ability carries `gm_move`; the target acts under pressure (pack `defy_stat`):
  10+ avoids, 7-9 half, 6- full. A GM move may move a tracker (clock / resource).
- Dialogue: moves are check ids; 7-9 goes to `"partial"`. Trackers: event `{"type": "ruleset", "track": "heat", "add": 1}`
  (flags `track_<id>`, `track_<id>_full`). Relationship moves use the approval system (`"approve"`).
- Packs: hunters (full 4-room adventure `pbta_hunters`), capes, neon, ashlands, hearth (one-room demos `pbta_<pack>`).
- Tests: `-- --adventure pbta_hunters --hunt-test` ("[hunt] RESULT"); `-- --adventure pbta_hearth --pbta-pack-smoke` ("[pbta-pack] DONE 5/5").
- Rooms: `tools/build_pbta_rooms.tscn` writes only `rooms/pbta_*.tscn`.
- Stubbed: advancement (XP marked, level cap 1), Defend's hold, bonds, debilities, load.

## Forged in the Dark (data/rulesets/fitd)
Blades in the Dark SRD (CC-BY 3.0, `data/rulesets/fitd/LICENSE.md`). `RulesetFitdCore` (scripts/rulesets/fitd_core) is the
generic engine; `RulesetFitd` (scripts/rulesets/fitd) is the vampire hack (a name; content is data). A later crime/heist pack
extends the core with its own `data/rulesets/<id>/` (rules.json, playbooks.json, crews.json, clocks.json + units/abilities/items/statuses).
Full mapping: `docs/ruleset_fitd.md`.
- Shared hooks it added: `group_success`, `after_check` (above). Everything else uses the consolidated interface:
  `attack_roll` is the action roll (position, assist, push), `final_damage` the clock ticks (or a threat's harm on a PC),
  the `attack_resolved` hook (`roll`) the consequence; `check()` returns `tier` and `"branch": "partial" | "critical"`
  (`has_partial_results()` is true); `dialogue_event` handles `{"type": "ruleset", "do": ...}`; `recalc` sets harm boxes as health.
- Classes are playbooks (`class_table()`); a unit's `"class"` is its playbook id, which is also the id of its sample character.
- The creator is its own scene (`ui_path("creator")`, `scenes/fitd_creator.tscn`).
- Test: `-- --adventure fitd_vampires --fitd-test` ("[fitd] RESULT ... done=true").

## 24XX (data/rulesets/24xx)
A generic 24XX core (Jason Tocci's 24XX SRD, CC BY 4.0, `data/rulesets/24xx/LICENSE.md`: credit line "24XX rules are CC BY Jason Tocci")
with genres as **packs**; no new shared hooks. The id starts with a digit: that is fine for folders, ids and the class name
`Ruleset24xx`, but flags used in conditions (`if`) can't start with a digit (the condition language's identifiers), so flags
are named without the prefix (`power_on`, `x24_track_alarm`). Content ids are prefixed `24xx_` (the validator checks it).
- Rolls: `check()` = a d6 pool at `steps` (`steps_for`: career/background skill in `Unit.proficient_skills` +1, equipped gear
  `steps`, status `hit` mods, Bloodied -1, capped at `max_steps`) + the dialogue `dc` word (`dc_step`); keep best/worst; the
  kept die falls in the `band_partial`/`band_full` bands of `rules.json`. Result: `tier` full|mixed|fail, `"branch": "partial"`
  on mixed. `check_def` also applies a choice's `"risk"` harm. Edge (`Unit.rs["edge"]`) rerolls a failed party roll.
- Tactical: `defense_against` encodes the situation for `hit_chance`: 20 + armor (a party attack; armor = steps against it) or
  10 + the target's defend steps (a threat's attack; the target rolls in `attack_roll`). `final_damage` halves a partial defense.
  The `attack_resolved` hook leaves a party partial Exposed (`24xx_exposed`).
- Events: `{"type": "ruleset", "clock": "alarm", "add": 1}` (pack tracker, flag `x24_track_<id>`, `x24_track_<id>_full`),
  `{"harm": 1, "who": "leader"|"all"}`, `{"edge": 1}`.

### Pack format: `data/rulesets/24xx/packs/<pack>/`
| File | Contents |
|---|---|
| `pack.json` | `name`, `desc`, `skills` (extra or renamed over the core list in `rules.json`: id -> `{name, text}`), `careers` (class table: `base_hp`, `skills`, `equipment`, `preset` all 10s (the creator's score array), `levels.1.abilities`, `picks`), `backgrounds` (id -> `{name, desc, skill}`; the creator's first pick), `threats` (unit ids), `trackers` (id -> `{name, max, start}`) |
| `units.json` | one sample character per career (id = the career id) and the threats (`hp`, `armor`, `abilities`, `sprite`) |
| `abilities.json`, `items.json`, `statuses.json` | optional pack content, merged by `GameData.content`; ids start `24xx_` |
An adventure names its pack: `"ruleset": "24xx", "pack": "derelict"`. Dialogue files carry `"ruleset": "24xx"`; checks name skill ids.
Core gear/abilities/statuses live in `data/rulesets/24xx/{items,abilities,statuses}.json` (`24xx_scrap`, `24xx_shoot`, ...).
Shipped: pack `derelict`, adventure `24xx_derelict` (rooms `24xx_derelict_{dock,hold,engine,bridge}`, `tools/build_24xx_rooms.tscn`).
Test: `-- --adventure 24xx_derelict --24xx-test` ("[24xx] CHECK ..." lines, then "[24xx] RESULT ... done=true").
Stubbed: advancement (`level_cap` 1). The shared creator still shows its Abilities tab (all 10s; leave it).

## Ironsworn (data/rulesets/ironsworn)
Ironsworn (Shawn Tomkin, CC BY 4.0; `data/rulesets/ironsworn/LICENSE.md`) on the consolidated interface, no new hooks.
- `check()` returns `tier` strong/weak/miss and `"branch": "partial"` for a weak hit; `has_partial_results()` is true.
- Combat: `attack_roll` is the Strike action roll (or End the Fight progress roll; for a threat, the target's Clash);
  `final_damage` turns a hit into progress ticks (party) or harm (threat); `defense_against` is 0; the `attack_resolved`
  hook (`roll`) charges momentum for a weak/missed End the Fight. `recalc` sets health 0-5.
- `GameData.content` ids are `ironsworn_*`; dialogue files carry `"ruleset": "ironsworn"`; events are
  `{"type": "ruleset", "do": ...}` through `dialogue_event`. The creator uses the shared hooks (`creator_scores` array with
  a spare CON slot, `creator_picks` = three assets, `creator_finish`).
- Test: `-- --adventure ironsworn --ironsworn-test` ("[ironsworn] RESULT").

## Fate (data/rulesets/fate)
A generic Fate engine on the Fate Core System SRD (CC-BY 3.0, Evil Hat Productions; `data/rulesets/fate/LICENSE.md`).
Core rules live in `scripts/rulesets/fate/ruleset.gd` and know no genre: 4dF + ladder, the four actions, aspects with
invoke/compel and fate points, stunts, stress and consequences, milestones. Genres are **packs**, like PbtA.
- `data/rulesets/fate/rules.json`: engine settings (`default_pack`, `ladder` names, `invoke_bonus` 2, `default_refresh`, `style_shifts` 3).
- `data/rulesets/fate/packs/<pack>/pack.json`: `name`, `approaches` (the skill list; dialogue check ids), `approach_array` (ratings dealt
  in creation, one per approach), `refresh` (starting fate points), `approach_cap`, `defend_with` (approaches a defender rolls, best wins),
  `consequences` {name: absorbed stress}, `growth_xp` (party XP per milestone), `stunts` {id: {name, desc, approaches, bonus, checks?}},
  `archetypes` {id: {name, unit (sample hero id = the hero's "class"), stress, stunts, aspects, abilities, approach_order, desc}}.
  Beside it, `units.json`, `abilities.json`, `items.json`, `statuses.json` are merged by `GameData.content` like any pack.
- Units: `"fate": {"archetype", "approaches": {name: rating}, "aspects": [..], "stunts": [ids], "refresh"}` for heroes, `{"rating", "consequences", "fp"}`
  for threats; `"stats"` repeats the ratings (`{"rating": n}` for threats) so a dialogue `"vs"` can roll them; heroes also set `"class": <own id>`.
  Abilities: `"approach"` (rolled), optional `"stunt"`, `"harm"`.
- An adventure picks the pack: `"ruleset": "fate", "pack": "majestic"` (also `--fate-pack <id>`; else `default_pack`). Dialogue files carry `"ruleset": "fate"`
  and may name any pack's approaches. The creator offers the pack's archetypes.
- Interface use: `check_def` is a coroutine (the dialogue manager awaits it; the roll screen is `fate/roll_picker.gd`); `attack_roll` returns `damage` in shifts
  and `final_damage` applies it, after consequences absorb; `has_partial_results()` is true (a tie); `dialogue_event` handles `compel` and `fate`;
  advancement uses `can_level_up(u)` (growth to spend: XP milestones and recovered consequences), `Unit.level` = 1 + milestones spent, `ui_path("level_up")` = `advance_dialog.gd`.
- A new genre = a new `packs/<pack>/` folder, no code. Validator: each pack's approaches, stunts, archetypes, units and abilities.
- Ids: pack content here uses `msr_` (the rooms already reference those ids); the id prefix is not enforced.
- Not done: Create an Advantage as a combat action, zones, teamwork, concede, boosts, aspect-based stress boxes (stress = hp).
- Test: `-- --adventure majestic --majestic-test` ("[majestic] RESULT ... done=true").

## Lancer (data/rulesets/lancer)
Unofficial work published via the Lancer Third Party License. Lancer is copyright Massif Press. Own wording only; every rule
detail was written without the source book (see docs/wip_lancer.md for the uncertain ones).
- Pilot and mech are one `Unit`: class = pilot class (`ln_pilot_<frame>`, from `class_table()`), HASE on STR/DEX/INT/CON,
  `Unit.level` = license level (1..6, `level_cap`/`xp_for_level` from `ll_xp`, level-up raises one HASE through `Unit.asi`, own dialog
  `ui_path("level_up")`). Enemies: `{"lancer": {"npc": "<npc class>"}}`. `recalc` derives HP, Evasion, speed, hit bonus and caches the rest
  as unit meta `ln`; saved state (heat, structure/stress lost, offline systems, Overcharge count) lives in `Unit.rs`.
- Attacks: `attack_roll` (d20 + bonus + accuracy dice; Locked On used up), `final_damage` (crit keeps the higher of two rolls, Exposed, armor, heat
  damage onto the meter), reliable damage on a miss via the `attack_resolved` hook. Heat costs via `ability_used`; Barrage/Stabilize via
  `perform_special`; AI via `ai_special` / `ai_turn`.
- Content: `GameData.content` packs (`ln_*` ids; the validator checks the prefix). Creator: the shared one in array mode with picks (weapons,
  systems, triggers, talents) through `creator_*`. Dialogue files carry `"ruleset": "lancer"`; the `{"type": "ruleset", "do": "repair"}` event is a field repair.
- Test: `-- --adventure lancer --lancer-test`.

## Custom (data/systems)
The data-driven ruleset: `scripts/rulesets/custom/ruleset.gd` reads `data/systems/<system>/system.json`; the format and what it
can't express are in `docs/system_format.md`. Shared change: `GameData.pack_files` also returns `data/systems/<system>/<table>.json`.
No new hooks. Test: `-- --adventure 24xx_derelict_data --custom-test`.
