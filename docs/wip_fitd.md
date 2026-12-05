# WIP: fitd ruleset (Forged in the Dark, vampire hack)

Branch `ruleset-fitd`, rebased on main after PR #2 (adventure-select). Not yet imported or tested.

## Done
- Shared plumbing (additive): `GameData.table()` merges `data/rulesets/*/{units,abilities,items,statuses}.json`
  (`raw_table()` for writers); GameState loads these tables through it; `GameState._role()` (twin check by class or playbook).
- `Ruleset` additions with 5e-preserving defaults: `register`, `content_dir`, `table`, `resolve_hit`, `on_long_rest`,
  `dialogue_events`, `check_choice_label`, `check_spin_text`, `check_result_text`, `check_member_text`, `check_branch`
  (adds "partial"/"critical" dialogue branches), `group_success`, `after_check`, `creator_build/def/summary/begin`.
- Hooked in: combat `_resolve_hit`, dialogue_manager check display/branching, `Unit.rs` (saved in to_save, default {}),
  `Unit.long_rest` -> `on_long_rest`, `Rules.use_ruleset` calls `ruleset.register(self)`, creator `rs_mode`.
- `scripts/rulesets/fitd_core/fitd_core.gd`: reusable FitD core (dice pools, position/effect, harm, stress/trauma,
  resistance, armor, assist, push, clocks, XP tracks, crew, engagement roll, dialogue events, sheet, creator tabs, validate).
- `scripts/rulesets/fitd/ruleset.gd` (thin hack) and data in `data/rulesets/fitd/` (ruleset.json registry, rules, playbooks x4,
  crews x3, clocks x3, units: 4 sample PCs + 6 threats, abilities, items, statuses, LICENSE.md with the CC-BY 3.0 credit).

## Left
1. Run `godot --headless --import` and boot; fix parse/type errors (core untested).
2. data_validator: run each adventure's ruleset `validate()` (not just the active one); check dialogue checks/events against the
   dialogue file's `"ruleset"` field (`Ruleset.dialogue_events()`).
3. Adventure: 4 rooms (fitd_haven, fitd_streets, fitd_chapel, fitd_vault) via a new `tools/build_fitd_rooms.gd`
   (copy helpers from build_isle_rooms; never run the other builders), dialogue with `[PLACEHOLDER]` text and
   `"ruleset": "fitd"`, adventures.json entry `"ruleset": "fitd"`, companions = the 4 fitd_* PCs, flags `fitd_crew`.
4. `scripts/tests/fitd_test.gd` + `--fitd-test` in main.gd, ending `[fitd] RESULT`.
5. Form audit fixes (adventure editor companions: include units with "playbook"; dialogue editor check list from the
   adventure's ruleset), docs/ruleset_fitd.md (turn/GM-move mapping), README credits.
6. Verify: data 0 problems, 5e smoke x3, isle peace, fitd test x3; then PR.
