# 5e as data: status and plan (not ported)

Every other system is now data on the custom ruleset (24XX, Shoes, PbtA hearth, Ironsworn, BRP, Fate/Majestic, FitD #63,
Lancer #64). D&D 5e (`scripts/rulesets/dnd5e/ruleset.gd`, 290 lines) stays a coded ruleset for now. It is the reference
implementation and the smoke test (29 `[P1] ... PASS`) is its gate, so it is only moved when the move is clean.

## Why it was not moved in this batch
- **It is the default, not a pack.** `data/rules.json` `"ruleset"` defaults to `dnd5e`; `Ruleset.create`, `Rules.ruleset_id()`,
  the data validator and `system_pack.gd` (core ids `custom`, `dnd5e`) all fall back to it. Adventures without a `"ruleset"`
  (island, the campaign, the demo rooms, every 5e save) run on it. A move has to change that default and migrate saves
  without a `"ruleset"` key, not just ones that name `dnd5e`.
- **Its content is the shared tables.** `tables()` owns `data/classes.json`, `spell_lists`, `backgrounds`, `feats`, `deities`
  and the 5e part of `abilities/statuses/units/items.json` (no `dnd5e_` prefix; ids like `fighter`, `fireball`, `goblin` are
  used by rooms, dialogues, quests, shops and other systems' tests). The custom format requires content under
  `data/systems/<id>/` with `<id>_` prefixed ids; renaming several hundred ids touches rooms (`rooms/*.tscn`, which must
  not be hand-edited and whose builders must not be re-run here) and saves.
- **The base class is 5e.** `Ruleset` itself keeps the 5e defaults (`stat_mod`, `group_success`, `order_turns`,
  `crit_extra`, `on_zero_hp`, `recalc`...), and `Unit.recalc_stats` builds every unit 5e-shaped (AC, six scores, proficiency,
  spell slots, hit dice). Data systems override this; 5e *is* it.
- **Modules assume it.** `supports_module` lists shove, clash, reactions, stealth, terrain, weapon_mastery; they read d20,
  AC and saves directly. Systems can opt into modules (`"modules"`), but the d20 ones only make sense with 5e math.
- **Format gaps** (custom `sum` family vs 5e):
  - proficiency bonus by level (`proficiency` table) added to proficient skills and saves; expertise;
  - saving throws as their own check ids (`save_dex`) with class save proficiencies;
  - ability modifier table `(score - 10) / 2` (expressible as `modifiers.stat: "mod"`), AC from armor + DEX cap + shield;
  - crits that double the dice only, natural 1 auto-miss, `crit_min` from class features (Champion 19);
  - spell slots, prepared spells, concentration, spell save DC (`effect_dc`), cantrip scaling, spell lists per class;
  - class level tables with choices/subclasses/ASI-or-feat, multiclass-free XP table, hit dice and short/long rest;
  - backgrounds and feats granting proficiencies; deities; BG3-style advantage sources (surfaces, height, flanking).

## Plan (each step a merged PR, smoke 3x + per-class smoke after each)
1. **Format features first** (custom ruleset + docs/system_format.md + system editor): a `d20` family or `sum` options for
   proficiency-by-level, save ids, nat-1/nat-20 rules with `crit_min`, crit-doubles-dice; class `save_proficiencies`,
   expertise. Test them on a small throwaway system.
2. **A `dnd5e` system that points at the shared tables**: let a system declare `"content": "shared"` so its classes,
   spells, feats and backgrounds come from `data/*.json` without prefixes (validator exception documented). This avoids
   renaming ids in rooms and saves.
3. **Switch the default**: `rules.json` `"ruleset": "custom"`, `"system": "dnd5e"`; `Ruleset.create` and
   `GameState.migrate` (bump `SAVE_VERSION`) map missing / `dnd5e` to custom + `dnd5e`; `system_pack.gd` core ids.
4. **Move `Ruleset` base 5e defaults** into the 5e system's family code, leaving neutral defaults in `Ruleset`.
5. **Remove `scripts/rulesets/dnd5e`** once smoke (3x), every `--smoke --player-class <id>`, the island tests
   (clan/dryad/peace), the campaign test and the editor self-tests pass unchanged.
