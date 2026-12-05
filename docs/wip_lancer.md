# Lancer ruleset: work in progress

Branch `ruleset-lancer` (rebased on origin/main with the PR #2 registry). Not yet runnable as an adventure;
nothing has been tested since the shared-code edits, so run the import and boot checks first.

## Done
- Assets: Kenney Space, Factory and Tower Defense models (CC0, through the github.com/shorepine/kenney mirror),
  imported with tools/import_assets.gd and listed in data/assets.json. Prop scales are set in data/props.json.
- Additive Ruleset hooks in scripts/rulesets/ruleset.gd: register_hooks, recalc, damage_taken, on_zero_hp,
  defense_against, crit_damage, order_turns, can_use_ability, rest, can_level_up, hud_line, unit_label,
  creator_tabs/creator_def, content/validate_content. The base versions keep 5e behaviour.
- These are wired into the shared code:
  - unit.gd: `rs`/`rs_stats` (rs is saved in to_save as "rs" with a default), "full" action cost, the recalc,
    damage and zero-HP hooks, and the label.
  - combat.gd: order_turns, defense_against, crit_damage, and the new `ability_used` hook event.
  - ai_controller.gd: the AI considers "full"-cost abilities. hud.gd shows hud_line.
  - rules.gd: calls register_hooks. game_state.gd: merges each registered ruleset's content() into the
    shared tables, and adds an adventure "player" field (start_player / default_player("")).
  - main.gd: with no --player-class, falls back to the adventure's player.
  - data_validator.gd: calls validate_content for every ruleset, and a dialogue "ruleset" field picks
    which system's check ids are valid.
  - character_creator.gd: split into _build_5e / _build_look; a ruleset can supply its own tabs.
- Data in data/rulesets/lancer/: ruleset.json (registry), rules.json (frames Everest/Nelson/Swallowtail/Goblin,
  NPC classes, triggers, talents, structure/stress tables, LL XP), abilities.json (weapons, systems, cores,
  Barrage/Overcharge/Stabilize/Lock On), statuses.json. All text is our own wording.

## Left
1. scripts/rulesets/lancer/ruleset.gd. The design:
   - recalc: derive frame + HASE + grit values into max_hp, ac (Evasion), speed and abilities. Talents go in
     base "passives". Heat cap, armor, E-Defense and save target go in rs_stats.
   - Checks: d20 + trigger (+2 per rank) or HASE against 10. A dialogue DC becomes difficulty dice through
     difficulty_by_dc.
   - Attacks: d20 + grit, with accuracy/difficulty as the highest of N d6. Locked On is used up on the next
     attack. A total of 20 or more is a crit, and crit_damage keeps the higher of two damage rolls.
   - damage_taken: armor, Exposed doubles damage, heat damage adds heat, and overheating rolls on the
     stress table.
   - on_zero_hp: lose a structure point and roll on the structure table.
   - order_turns alternates the sides. Hooks: ability_used (heat, Overcharge escalation), perform_special
     (Barrage, Stabilize), ai_special.
   - content() returns the paths of units/abilities/items/statuses.json. validate_content checks them.
   - creator_tabs: a Pilot tab (HASE, triggers, talents) and a Mech tab (frame, weapons, systems).
     ui_path("level_up") opens a small LL dialog.
2. data/rulesets/lancer/units.json: 4 sample pilots (ln_pilot_everest/nelson/swallowtail/goblin with
   "lancer" blocks and model + scale ~1.4), and the enemy pool, one unit per NPC class with Kenney models.
3. tools/build_lancer_rooms.gd/.tscn (only rooms/ln_*.tscn), 3-5 rooms, [PLACEHOLDER] dialogue
   (with "ruleset": "lancer"), and an adventures.json entry "lancer" with "ruleset", "player" and a credit
   that carries the LTPL disclaimer.
4. scripts/tests/lancer_test.gd (`-- --adventure lancer --lancer-test`, ending in "[lancer] RESULT").
5. Docs: README Rulesets section, credits/licence: "unofficial work published via the Lancer Third Party
   License" + "Lancer is copyright Massif Press.". The form audit goes in docs/ruleset_layer.md.
6. Verify: import, boot "[data] 0 problem(s)", the 5e smoke test x3, isle peace, and the lancer test x3.

## Next step
Run `godot --headless --import --path .` and the boot check to catch parse errors in the edited shared files,
then write scripts/rulesets/lancer/ruleset.gd.
