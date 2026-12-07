# fitd ruleset (Forged in the Dark, vampire hack): status

Branch `ruleset-fitd`, rebased (merged) onto main after the consolidation (5e, BRP, PbtA, Do Anything, Ironsworn).
Design and mapping: `docs/ruleset_fitd.md`; interface notes: `docs/ruleset_layer.md` (Forged in the Dark section).

## Done
- Core (`scripts/rulesets/custom/fitd_core.gd (was scripts/rulesets/fitd_core)`) ported to the consolidated interface (`attach`, `attack_roll`, `final_damage`,
  `attack_resolved`, `check()` branches, `dialogue_event`, `recalc`, `class_table`, own creator scene). Parses and runs.
- Shared additions: `Ruleset.group_success`, `Ruleset.after_check` (5e defaults), dialogue manager calls them; the data validator
  also checks a choice's `"critical"` target.
- Vampire hack data: 4 playbooks, 3 crews, 3 clocks, 4 sample PCs, 6 threats and an NPC, abilities, items, statuses.
- Adventure `fitd_vampires`: haven, streets, chapel, vault (`tools/build_fitd_rooms.tscn`, writes only `rooms/fitd_*.tscn`),
  four `[PLACEHOLDER]` dialogues with `"ruleset": "custom", "system": "fitd"`.
- Test `-- --adventure fitd_vampires --fitd-test` (rule checks, creator, the full run), skip lists in main.gd and the title screen.
- Credits: CC-BY 3.0 notice in `data/systems/fitd/LICENSE.md`, the Credits screen and the adventure's credit line.

- Ported to data (custom ruleset family `fitd`, system `data/systems/fitd`); devil's bargains added (`bargain` event).

## Left / ideas
- Check the attribution wording word for word against https://bladesinthedark.com/licensing (the page could only be read in summary).
- Balance: threats are tuned lightly; only the AI plays the party in the test.
- Missing: claims, turf, heat consequences, downtime projects, flashbacks, a level-up screen (see docs/ruleset_fitd.md, Not done).
- Editors: the adventure editor lists units with `"kind": "character"` and the ruleset; the dialogue editor reads check ids from the
  ruleset (`Ruleset.active()` is rules.json, so editing fitd dialogue needs `--ruleset fitd` or a rules.json switch; known limit).
