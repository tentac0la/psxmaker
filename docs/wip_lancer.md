# Lancer ruleset: status

Branch `ruleset-lancer`, built on the consolidated Ruleset interface (see docs/ruleset_layer.md). Unofficial work published via
the Lancer Third Party License; Lancer is copyright Massif Press. Own wording only.

## Done
- Shared hooks added with 5e-preserving defaults: `order_turns`, `can_use_ability`, `on_zero_hp`, `can_level_up`, `hud_line`,
  `unit_label`; ability cost `"full"`; Rules events `ability_used`, `combat_end`, `ai_turn`.
- `scripts/rulesets/lancer/ruleset.gd`, `scripts/ui/lancer_level_up.gd`, data in `data/rulesets/lancer/` (rules, abilities,
  statuses, units (4 pilots + 6 enemies), items), Kenney Space/Factory/Tower Defense models.
- Rooms `ln_dock/yard/relay/core` via `tools/build_lancer_rooms.tscn` (writes only `rooms/ln_*.tscn`), `[PLACEHOLDER]` dialogues
  (`ln_*`, `"ruleset": "lancer"`), adventure `lancer`, `scripts/tests/lancer_test.gd`.

## Rules written without the source text (uncertain)
All of these are our own simplifications; check against the book before relying on them:
- Overheating: heat over the cap loses a stress and the excess carries over (the real reset may differ); danger zone is not modelled.
- Structure/stress tables: dice count (1d6 per point lost incl. the current one), outcomes and their effects are our own.
- Skirmish/quick actions: weapon attack = action, system/tech = bonus action, Barrage and Stabilize = full. No mount limits beyond the creator's picks.
- HP = frame HP + 2 x hull; grit = ceil(LL/2); talents are flat status mods, not ranked talents; triggers are +2 per rank, flat.
- Heat interlock (a heat weapon will not fire if it would overheat you) and the Overcharge heat ladder are design choices.
- Frame/NPC numbers (HP, evasion, heat cap...) are plausible placeholders, not the published stat lines.

## Left
- Tier/NPC template scaling, danger zone, ranged threat/area rules, systems with real ranges/duration, more talents.
- Story > Adventures has no ruleset field; dialogue editor still reads `Ruleset.active()`.
