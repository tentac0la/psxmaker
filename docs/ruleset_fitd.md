# Forged in the Dark ruleset (fitd)

Rules based on the Blades in the Dark SRD (One Seven Design, John Harper), CC-BY 3.0; see
`data/systems/fitd/LICENSE.md`. Everything below is our own wording of how the rules are cut for a tactical map.
The engine is the custom ruleset's `fitd` family, `CustomFitdCore` (`scripts/rulesets/custom/fitd_core.gd`); the vampire
game is the system `data/systems/fitd/` (format: docs/system_format.md, "Forged in the Dark").

## Reusing the core (a crime / heist pack)
1. A new `data/systems/<id>/system.json` with `"resolution": {"family": "fitd", "die": 6}` and a `fitd` section: `rules`
   (attributes and actions, harm rows, stress and trauma numbers, `consequence`, `dialogue_stress`, `dc_position`,
   `combat_clock`), `playbooks`, `crews`, `clocks`; plus `units/abilities/items/statuses.json` in the folder.
   Content ids start with `<id>_`; a unit's `"class"` is its playbook id (which is also a sample character's id).
2. Adventures: `"ruleset": "custom", "system": "<id>"`; dialogues the same.
3. The validator (`CustomFitdCore.validate`) checks actions, specials, crews, clocks and the dialogue files of the system.

## What a roll means
| Piece | Rule here |
|---|---|
| Action roll | d6 pool = the action's dots + bonus dice (specials, gear, crew, assist, push) - 1d with moderate/severe harm. Highest die: 6 full, two or more 6s critical, 4-5 partial, 1-3 bad. No dice: roll two, keep the lowest (never critical). |
| Resistance | Roll the attribute (its rating = actions with a dot), pay 6 minus the highest die in stress (a critical clears 1), and the harm drops a level. |
| Position | Controlled / risky / desperate. In dialogue the choice's `"dc"` maps to it (`dc_position` in rules.json: up to 10, up to 15, above). On the map: two or more foes close, or severe harm, is one step worse; a ranged shot with nobody close is one better; the engagement roll sets the score's starting position. |
| Effect | Limited / standard / great (zero and extreme at the edges): weapon and special bonuses, the threat's scale and armor, a weakness tag, your own lesser harm. A critical adds one. |
| Consequence | A partial or bad result: the target hits back with harm sized by position (`consequence` table). A bad result also ticks the combat clock. |
| Stress, trauma | Assist costs 1, a push 2, resisting costs the roll; past the maximum is a trauma and the PC is out of the fight. |
| XP | A desperate roll marks the attribute track (an action dot when it fills); dialogue events mark the playbook track (a special ability when it fills). |

## Mapping onto the shared engine
| Fiction | Engine |
|---|---|
| Turn order | Crew first (initiative 100+), then the GM: every threat in turn. |
| A PC's action | One ability with an `"action"`: `attack_roll` rolls it, `final_damage` returns the clock ticks, the `attack_resolved` hook adds consequences. |
| A threat | A unit with a `"threat"` block (clock, harm, scale, armor, tier, weakness). Its HP is its clock. |
| A GM move | A threat's ability (`"gm_move": true`): no roll, `harm` levels land on the target, which may resist. |
| Harm | Five boxes on the PC (2 lesser, 2 moderate, 1 severe) in `u.rs["harm"]`; a full row bumps the harm up a level; level 4 is fatal. `u.hp` is the free boxes. |
| Armor | A special or gear `"fitd": {"armor": n}`: reduces harm once per fight (reset at rest). |
| Clocks | Flags `clock_<id>`, ticked by dialogue events or the combat clock; `on_full` flags fire when one fills. |
| Crew | Flags `fitd_crew` (type), `fitd_crew_rep`, `fitd_heat`, `fitd_coin`, `fitd_crew_xp`; the crew type grants a bonus die or effect to all PCs. |
| Downtime | A long rest: vice clears stress (the lowest attribute's highest die), harm eases a level. |

## Dialogue
Checks name an action or attribute (`prowl`, `sway`, `resolve`). A choice may carry `success`, `partial`, `critical` and `failure`
targets (critical falls back to success, partial to success). `"who": "all"` is a group action: the best roll counts.
A partial or bad result costs stress (`dialogue_stress`). Events: `{"type": "ruleset", "do": "clock" | "xp" | "stress" |
"downtime" | "crew" | "engagement", ...}` (fields in `dialogue_event`).

## Not done
Heat and wanted level are only counters, no claims or turf, no downtime project clocks, no flashbacks or loadout choice
(load is shown, not enforced), the 12 actions are fixed per rules.json, no level-up screen (XP is applied automatically).
