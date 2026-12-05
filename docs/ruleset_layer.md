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
