# Rulesets: what comes next

The ruleset layer (`scripts/rulesets/`, README "Rulesets") moves the resolution math behind `Ruleset`.
D&D 5e is the only implementation. This note is for whoever adds the second one.

## What a second ruleset has to provide
- `scripts/rulesets/<id>/ruleset.gd` extending `Ruleset`, and `"ruleset": "<id>"` in `data/rules.json`.
- **Checks:** `stats()`, `skills()`, `check_bonus(u, what)`, `roll_die()`, and `check()` if success is not
  "total >= dc" (roll-under systems such as Mothership/CoC override `check()` whole; dice pools such as
  Vampire return successes in `total`). `opposed_roll`, `saving_throw`, `save_fail_chance` (AI).
- **Combat:** `initiative`, `attack_bonus`, `defense`, `attack_roll`, `hit_chance` (AI + preview), `crit_extra`,
  `effect_dc`.
- **Advancement:** `level_cap`, `xp_for_level`, `proficiency`.
- **Presentation/UI:** `health_label`, `defense_label`, `sheet_lines(u)`, `ui_path()` for creator / level-up /
  spellbook (return "" to hide the menu buttons; the title screen needs a creator scene).
- **Data:** `tables()`, `validate(p)`, and its own content files (classes, gear, monsters).
- **Modules:** `supports_module(id)`. Today every module is 5e.

## Least certain parts of the interface
- **`Unit` is still a 5e character.** Six scores, proficient saves/skills, spell slots, class levels, ASIs,
  `recalc_stats`, `catch_up`, `to_save`/`from_save`. A ruleset with different stats can store them in `scores`
  (it is a Dictionary), but HP/AC derivation in `recalc_stats` is 5e. The likely next step is a
  `ruleset.recalc(u)` / `ruleset.level_up(u, ...)` pair plus a per-ruleset block in the save (needs
  `SAVE_VERSION` + `migrate`). Not done here because it changes the save format and touches most of unit.gd.
- **Damage riders and the status vocabulary** in `combat.gd._resolve_hit` (Sneak Attack, Savage Attacker,
  Divine Smite, Evasion, resistances, `attackers_advantage`...). They are data-driven keys, so another ruleset can
  simply not use them, but they are 5e concepts living in shared code.
- **Binary advantage/disadvantage** is passed to `attack_roll`/`roll_die`. Systems with step dice, bonus dice
  (CoC) or accuracy/difficulty counts (Lancer) may want an integer "edge" instead.
- **"DC" as an int** everywhere (dialogue `dc`, trap `save_dc`). Roll-under systems would read it as a modifier.
- **Ability data** (`abilities.json`: `stat`, `save`, `dc`, `MOD` in damage) is 5e-shaped and shared.
- **Health/defense** are assumed to be one HP pool and one target number. Mothership (stress, wounds) and Lancer
  (structure, heat) need more than `hp`/`ac`.

## Plan: Shadowdark to validate the layer
Shadowdark is 5e-adjacent (d20 + stat mod vs DC/AC, advantage, nat 20 crits), so it tests the plumbing without
reshaping `Unit`.
1. `scripts/rulesets/shadowdark/ruleset.gd`: no skills (`skills()` = {}; checks are raw stats), no proficiency
   (0), `check_bonus` = stat mod, `attack_bonus` = mod + talents, crits double the dice, `effect_dc` = spell
   casting check DC (tier-based), XP per level `level * 10` with cap 10.
2. `supports_module`: shove, terrain, reactions, stealth yes; weapon_mastery no.
3. Small data: four classes (fighter, priest, thief, wizard) in `data/sd_classes.json`, a few monsters; reuse
   items/abilities where they fit.
4. A minimal creator (3d6 in order) via `ui_path("creator")`; level-up via a talent-roll dialog.
5. Flip rules.json, run the smoke test (it will need a ruleset-aware subset), fix every 5e assumption it hits,
   and promote each into a `Ruleset` method. That list is the real to-do for `Unit`.
