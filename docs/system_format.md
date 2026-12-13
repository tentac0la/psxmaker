# System file format (`ruleset: custom`)

A **system file** describes a tabletop RPG's rules as data, so a user can bring their own system without
code. The `custom` ruleset (`scripts/rulesets/custom/ruleset.gd`) implements the whole shared `Ruleset`
interface (docs/ruleset_layer.md) by reading it.

```
data/systems/<system_id>/system.json      the rules (this document)
data/systems/<system_id>/units.json       optional content, merged like a ruleset pack
data/systems/<system_id>/abilities.json   (GameData.content); ids must start "<system_id>_"
data/systems/<system_id>/items.json
data/systems/<system_id>/statuses.json
```

An adventure selects it: `"ruleset": "custom", "system": "<system_id>"` in `data/adventures.json` (like
`"pack"` for 24XX/PbtA/Fate). Which system is active: a test's `system_override`, `--system <id>`, the
adventure's `"system"`, else the first system folder in alphabetical order.

The format is meant to be filled in by a form: every field has one type, enums are closed lists of words,
lists of records are arrays of flat objects, and the only expression language is dice notation
(`NdX`, `NdX+M`, `NdF`). Unknown keys are ignored; keys starting with `_` are comments.
`"format": 3` is the version of this document. Format 1 files (classes and backgrounds keyed by id) and format 2
files (the same as lists of records with an `"id"`, which suits forms) still load; format 3 adds `lists` and the
character creator's `creator.steps`. Edit a system in the editor:
**Story > Systems** (meta, stats/skills/tags, resolution, bands with live odds, difficulty, resources, harm, combat,
advancement, classes/backgrounds and their picks, lists, creator steps with a **Preview creator** button, trackers,
a dice tester, and the validator's problems).

Shipped examples: `data/systems/24xx/` (24XX re-expressed, runs the `24xx_derelict_data` adventure),
`data/systems/fu_classic/` (FU Classic: dice, bands, descriptors, FU points and its character creation),
`data/systems/shoes/` (Do Anything: opposed d6 pools and skills learned in play; runs `shoes_demo` and `mouse_heist`),
`data/systems/pbta_hearth/` (the PbtA "hearth" pack: 2d6 + stat moves, GM moves; runs `pbta_hearth`),
`data/systems/ironsworn/` (Ironsworn: action and challenge dice, momentum, progress tracks, assets, oracles; runs `ironsworn`),
`data/systems/brp/` (Basic Roleplaying: d100 percentile skills, special/critical/fumble, skill improvement, Sanity; runs `brp_horror`),
`data/systems/msr/` (Fate Core with the Majestic superhero genre: aspects, fate points, stress and consequences; runs `majestic`).

### Ability presentation (optional, any abilities.json)
| Field | Type | Notes |
|---|---|---|
| `anim` | enum `slash` \| `thrust` \| `shoot` \| `spellcast` | the user's one-shot animation (default `slash`) |
| `icon` | string | `res://` PNG (or `"sheet:name"` from `data/icons.json`); shown by the ability menus |
| `sfx` | string | `data/audio.json` sfx id played on use (replaces the animation's sound) |
| `hit_sfx` | string | sfx id played on a hit or heal (replaces `hit`; crits still play `crit`) |
| `group` | string | the command menu's list it goes in (default: Attack for `weapon`, Magic for spells, else Abilities) |
| `projectile` | object | `{"sprite": res:// PNG or data/sprites.json id, "speed": m/s (12), "arc": m (0), "scale": 1}`; the hit resolves when it lands |

Code: `scripts/ability_fx.gd`. The validator checks that files, sprite ids and sfx ids exist. Edit them in **Story > Abilities** (the Systems form's
abilities table links there).

## ui (optional)
| Field | Type | Notes |
|---|---|---|
| `ability_menu` | enum `radial` \| `command` \| `wheel` | the combat ability menu (see `docs/COOKBOOK.md`); absent = `radial` (the big wheel); `wheel` = the old small hotbar wheel. 5e: `data/rules.json` `"ability_menu"` |

Code: `scripts/ui/ability_radial.gd`, `scripts/ui/ability_command.gd`, chosen in `Hud._set_bar` via `Ruleset.ability_menu()`.

---

## renames (written by the editor)
`[{"kind": "resource" | "stat", "from", "to"}]`. When an existing stat or resource id is changed in Story > Systems,
saving records it here; loading a save (`GameState.load_game`) rewrites the units' rules state
(`RulesetCustom.apply_renames`: meters at `rs[id]`, stats at `rs.stats[id]`) so old saves keep their values.
Chains collapse (`a`->`b` then `b`->`c` also records `a`->`c`). Deleting a record is not a rename.

## modules (array of strings, optional)
Rule modules (`scripts/modules/<id>`) this system allows when `data/rules.json` switches them on: `supports_module(id)`
is true only for ids listed here (BRP: `["terrain"]`). The other modules assume d20 math.

## meta (required)
| Field | Type | Notes |
|---|---|---|
| `name` | string | shown on the title screen and sheets |
| `version` | string | the system file's own version |
| `author` | string | the rules' author |
| `licence` | string | e.g. `CC BY 4.0` |
| `credit` | string | the attribution line the licence asks for (shown in credits) |
| `source_url` | string | where the rules come from |
| `desc` | string | optional |

## stats (array, may be empty)
`{"id", "name", "min", "max", "default", "desc"?}` (ints). A unit's value: `rs.stats[id]` (advancement),
else the unit's `"stats"` in units.json, else `default`.

## skills (array)
`{"id", "name", "text"?, "stat"?, "on_partial"?, "on_fail"?, ...}`. Skill ids are the **check ids** dialogues name. `stat` = the stat the
skill keys off (its value is added per `resolution.modifiers.stat`). A unit is **trained** in a skill if it is
in its class's `skills`, its own `"skills"` list, or a background/pick gave it; a unit's `"skill_ranks"`
(`{id: n}`) gives ranks. A check may also name a stat id directly.
`on_<result>` (`partial`, `fail`, `success`, ...; PbtA move outcomes) applies when a **party attack** rolls this skill and
gets that result: `{"counter": true}` (the target's first plain attack in reach hits back, armor soaking it),
`{"damage_minus": "1d6"}` (taken off the damage), `{"status": id, "rounds": n}` (on the attacker). An ability names
the skill it rolls with `"skill"` or `"move"` (else `combat.default_skill`).

## tags (array, optional)
Free-text descriptor slots (FU's Body/Mind/Edge/Flaw): `{"id", "name", "roll_mod", "auto"}`. A unit carries
`"tags": {"body": "Strong", "flaw": "Reckless"}`. A check on a tag id applies its `roll_mod` if the unit has
that tag; a dialogue check may also list `"invoke": ["flaw"]` to apply other tags. `auto: true` applies the
tag to every roll (rarely right).

## resolution (required)
| Field | Type | Meaning |
|---|---|---|
| `family` | enum `pool_keep` \| `sum` \| `count` \| `fate` \| `opposed_pool` \| `challenge` \| `percentile` \| `fate_core` \| `fitd` \| `lancer` | the dice model (`lancer`: "Lancer" below; `fitd`: "Forged in the Dark" below; `opposed_pool`: see "Opposed pools and learned skills"; `challenge`: "Action and challenge dice"; `percentile`: "Percentile skills"; `fate_core`: "Fate Core" below) |
| `die` | int | faces (ignored for `fate`) |
| `dice` | int | base number of dice (`sum`: N in NdX; `count`: base pool; `pool_keep`: 1 usually; `fate`: 4) |
| `natural` | array `{"face", "result"}` | `sum`: when the raw roll (one die's face, or the dice total) equals `face`, the result is forced whatever the modifiers (Cairn d20: 1 = success, 20 = fail; Disco-style 2d6: 2 = fail, 12 = success) |
| `direction` | enum `over` \| `under` | `sum`/`fate`: roll over a target, or roll under it (BRP-style) |
| `max_steps` | int | `pool_keep`: modifiers are **steps**, capped at +-this; each step adds a die, keep highest (>=0) or lowest (<0) |
| `success_on` | int | `count`: a die at or above this is one success |
| `min_dice` | int | `count`: pool never drops below this (default 1) |
| `advantage` | enum `modifier` \| `keep` | `modifier`: advantage = +1 modifier, disadvantage = -1 (a step for pools); `keep` (`sum` only): roll one extra die, drop the lowest (advantage) or highest |
| `modifiers` | object | where the modifier comes from, below |
| `base_target` | enum `none` \| `stat` \| `skill` \| `stat_plus_skill` | `direction: under`: the number to roll under |
| `stat_table` | array `[max score, modifier]` | ascending; `modifiers.stat: table` uses the first row whose max >= the score (above the last row: its modifier). Dungeon World: `[[3,-3],[5,-2],[8,-1],[12,0],[15,1],[17,2],[18,3]]` |

`modifiers` (all optional ints/enums; the sum is the roll's modifier: steps for `pool_keep`, extra dice for
`count`, a flat add for `sum`/`fate`):
| Field | Type | Meaning |
|---|---|---|
| `trained` | int | added when the unit is trained in the checked skill (24XX: 1) |
| `rank` | enum `none` \| `add` | add the unit's `skill_ranks[skill]` |
| `stat` | enum `none` \| `value` \| `mod` \| `table` | add the keyed stat's value, `(value - 10) / 2`, or its row in `resolution.stat_table` |
| `gear_field` | string | item field `{skill: n, "*": n}` added while equipped (24XX: `steps`) |
| `statuses` | bool | add the unit's status `mods.hit` (shared status format) |

## bands (required, ordered: first match wins)
`{"result", "label", "min"?, "max"?, "values"?}`. `result` is one of `critical` \| `success` \| `partial` \|
`fail` \| `fumble`. A band matches the **band value** if it is within `min..max` (either may be omitted) or
listed in `values` (FU's even/odd table). `band_on` (top level, enum `value` \| `margin`): `value` = the kept
die / the total / the success count; `margin` = total minus target (`over`) or target minus roll (`under`).

Mapping onto the engine:
| result | dialogue branch | `success` | combat (party attack) | combat (target defends) |
|---|---|---|---|---|
| critical | `"critical"` if the choice has it, else success | true | hit, `combat.critical_damage` | avoided |
| success | success | true | hit | avoided |
| partial | `"partial"` if present, else success | true | hit + `on_partial_attack` | `defend_partial_damage` x harm |
| fail | failure | false | miss | full harm |
| fumble | failure | false | miss | full harm |

## difficulty (required)
How a dialogue's `"dc"` number enters the model.
| Field | Type | Meaning |
|---|---|---|
| `mode` | enum `ladder` \| `target` | `ladder`: dc picks a rung that adds a modifier; `target`: dc is the target number (`band_on: margin`) |
| `ladder` | array `{"max_dc", "mod", "label"}` | ascending; the first rung with `dc <= max_dc` (last rung otherwise) |
| `hint` | string | editor hint text for the dc field |
| `opposed` | int | the dc used when a dialogue check is contested (`vs`) |
| `text` | string | fixed text for every check's difficulty when the bands ignore the dc (PbtA: `2d6: 10+ / 7-9 / 6-`) |

## resources (array)
`{"id", "name", "min", "max", "start", "role", "refresh", "hud", "spend"}`.
- `role`: `hp` (the unit's health: `u.hp`; `max` is ignored, see `harm`) \| `meter` (stored in `Unit.rs[id]`).
- `refresh`: `long_rest` \| `never`; refill to `start`.
- `who`: `party` \| `all` (who holds it; default party).
- `flag`: optional. The meter lives in this GameState flag instead of `Unit.rs`; `{unit}` in it is replaced by the unit's id
  (`ironsworn_spirit_{unit}`), and without `{unit}` the whole party shares one value (`ironsworn_supply`). Adventures can
  seed such a flag in their `flags`.
- `at_zero`: `""` \| `down`: emptying the meter takes the unit out (a second health track, like Morale).
- Conditions can read the first party member's meters: `meter_<id>` (value) and `meter_<id>_pct` (0 to 1 of max), e.g. `meter_morale_pct < 0.5`.
- `spend`: array `{"on": "fail", "effect": "reroll", "cost": 1}`. The only automatic spend for now:
  `on: fail` + `effect: reroll` (a failed party roll is rolled again once, the better result kept) or
  `effect: bump` (`amount` added to the band value). Dialogue events can add to a meter:
  `{"type": "ruleset", "resource": "edge", "add": 1}` (also `{"edge": 1}` for any meter id).

## harm
| Field | Type | Meaning |
|---|---|---|
| `hp_field` | string | class field with max hp (24XX: `base_hp`); units without a class use their `"hp"` |
| `hp_stat` | string | a stat whose score is added to a class unit's max hp (PbtA: `con`) |
| `armor_field` | string | unit field with armor (24XX: `armor`); plus gear/status `mods.ac` |
| `armor_max` | int | cap on armor |
| `armor_mode` | enum `steps` \| `reduce` \| `target` | `steps`: armor is a modifier against the attacker and for the defender's roll; `reduce`: subtract from damage; `target`: armor + `defense_base` is the target number |
| `defense_base` | int | for `armor_mode: target` |

With `armor_mode: reduce`, an ability's `"piercing": N` ignores N points of the target's armor (also on counter-blows).
| `wounded_at` | float | hp fraction at or below which `wounded_mod` applies (24XX: 0.5, Bloodied) |
| `wounded_mod` | int | |
| `absorb` | string | a meter that soaks harm before hp (fills toward its max) |
| `thresholds` | array `{"at", "status", "rounds"}` | when hp falls to `at` or below, add a status |
| `zero_hp` | enum `down` \| `stand` | at 0 hp the unit drops (default), or keeps going until overflow or a table row takes it out (Cairn) |
| `overflow` | `{"stat", "fail_status", "save_dc", "rounds", "fail_down"}` | harm past 0 hp comes off `stat` (in `Unit.rs["stats"]`), then a check on that stat at `save_dc`; on a fail (or the stat reaching 0) the unit gets `fail_status` and, if `fail_down` (default true), drops (Cairn: STR loss, critical damage) |
| `zero_table` | `{"when": "exact" \| "any", "rows": [...]}` | when a hit lands hp on exactly 0 (or any 0, including past it when there is no overflow stat), the row whose `min`..`max` holds the hp that hit took runs. Row: `name`, `text` (logged), `status` + `rounds`, `save` (a stat/skill check that gates the rolls), `max_hp_dice` + `max_hp_mode` (`raise` = keep the roll if it beats max hp, `add`, `set`), `stat` + `stat_dice` + `stat_mode` (same modes), `down` (the unit drops). Max hp gains are kept in `Unit.rs["max_hp_bonus"]` (Cairn scars). |
| `risk_partial` | float | a dialogue check's `"risk": n` harm on fail; this fraction of it on a partial (24XX: 0.5) |

## combat
| Field | Type | Meaning |
|---|---|---|
| `turn_order` | enum `party_first` \| `roll` | spotlight (party, then threats) or a check on `initiative_skill` |
| `initiative_skill` | string | |
| `party_attack` | enum `roll` \| `auto` | party rolls the ability's `"skill"` (default `default_skill`); `auto`: always hits, only damage is rolled (Cairn) |
| `enemy_attack` | enum `target_defends` \| `roll` \| `auto` | 24XX: the target rolls (`defend_skill`, armor as modifier); `roll`: the enemy rolls with its `"attack"` modifier |
| `default_skill` | string | |
| `defend_skill` | string | "" = no skill, only armor/statuses/wounds |
| `damage` | enum `weapon` \| `by_band` | weapon/ability dice, or `damage_by_band` `{"partial": n, "success": n, "critical": n}` |
| `critical_damage` | enum `none` \| `double` \| `max` | |
| `on_partial_attack` | `{"status", "rounds"}` | 24XX: Exposed |
| `defend_partial_damage` | float | harm scale on a partial defense |
| `partial_damage_rounding` | enum `up` \| `down` | `up` (default): scaled harm rounds up and is at least 1; `down`: rounds down, can be 0 (PbtA) |
| `class_damage_field` | string | `"CLASS"` in an ability's damage becomes this field of the user's class (PbtA: the playbook's `damage` die) |

## gm_moves (array, optional)
`{"id", "name", "text", "track"?, "add"?}`. A threat ability with `"gm_move": id` attacks as that GM move: with
`enemy_attack: target_defends` the target rolls `defend_skill` (PbtA's "act under pressure"); the attack note names the
move, and on a hit `track` (a `trackers` id) moves by `add`.

## trackers
`{id: {"name", "max", "start"}}`, flag `<tracker_flag_prefix><id>` and `..._full`. Event
`{"type": "ruleset", "clock": id, "add": n}` (or `"track": id`, the coded PbtA spelling). Also `{"harm": n, "who": "leader"|"all"}`.

## advancement
`rank_cap`: `fixed` (default: `max_rank` for every skill) \| `stat` (a skill's ranks are capped by its stat's value, and by `max_rank`).

| Field | Type | Meaning |
|---|---|---|
| `mode` | enum `none` \| `xp` \| `milestone` | `xp`: the shared party XP reaching `xp[level-2]` lets a unit gain a level (party menu > Level up); `milestone`: a dialogue event `{"type": "ruleset", "advance": true}` gives every party member a level |
| `level_cap` | int | |
| `xp` | array of ints | XP for level 2, 3, ... |
| `per_level` | object `{"stat_points", "skill_ranks", "picks"}` | grants each new level adds to `Unit.rs["unspent"]` |
| `pick_list` | string | the `lists` id level-up picks come from (required when `per_level.picks` > 0) |
| `max_rank` | int | the highest skill rank a level-up rank can reach (default 99) |
| `purchase` | object `{"list", "new", "upgrade"}` | XP purchases (Ironsworn's Advance: "spend 3 experience to add a new asset, or 2 experience to upgrade an asset"): every unit marks the party XP and spends its own share (available = party XP - `Unit.rs["xp_spent"]`) on a `list` entry it lacks (`new` XP) or one of an owned entry's `upgrades` (`upgrade` XP), on the level-up screen. Works with any `mode` |
| `xp_on_fail` | int | a party member's failed or fumbled roll (checks and attacks) adds this to the party XP (PbtA: mark XP on a miss); works with any `mode` |

The level-up dialog (`scripts/rulesets/custom/level_up_dialog.gd`, the ruleset's `ui_path("level_up")`) gains the level
and spends grants one at a time: a stat point raises a stat by 1 (up to its `max`, into `rs.stats`), a skill rank adds
to `rs.skill_ranks`, a pick takes a list entry not taken yet (its abilities, skill and items, recorded in `rs.picks`).
The party menu shows the button while `can_level_up` is true: XP reached, or grants are left to spend.

## classes, backgrounds
`classes`: `[{"id", "name", "desc", <hp_field>, "skills", "equipment", "levels": {"1": {"abilities"}}, "picks", "preset"}]`
(the shape of classes.json / 24XX careers, plus `id`). `backgrounds`: `[{"id", "name", "desc", "skill", "items"}]`. Ids are unique. `skill` may be empty; `items` (optional) is a list of item ids the character starts with when they pick that background (repeat an id for more than one).
Format 1 wrote both as objects keyed by id (`{id: {...}}`); the ruleset turns either form into the keyed one on load.
Custom stats live in `Unit.rs["stats"]`, not in the engine's six scores.
Each class should have a sample unit with the same id (test runs and companions).

**Class features**: `levels.<n>.features: [{"id", "name", "desc", "abilities"?, "items"?, "skill"?, "effects"?}]`.
A feature's grants (abilities, a trained skill, items into the party inventory) are added when the unit reaches
level n (level 1: when the character is made); its `effects` run from that level on. The Systems form edits them
under each class ("Features", one "+ feature" per level up to the level cap), with the same Effects sub-editor
as list entries. (Recipe: COOKBOOK "Give a pick a rule". Story › Classes is 5e `data/classes.json`; its `levels` stay a JSON field.)

## lists (array, optional)
Named lists that `picks`/`gear` steps and level-up picks choose from:
`{"id", "name", "kind", "entries": [{"id", "name", "desc", "abilities"?, "items"?, "skill"?, "status"?}]}`.
- `kind`: `abilities` \| `items` \| `statuses` \| `text` (a hint; `text` entries are also written on the sheet as gear).
- `upgrades` (optional): `[{"name"?, "desc", "abilities"?, "skill"?, "effects"?}]`, abilities bought later with XP
  (`advancement.purchase`). Marked upgrades are kept in `Unit.rs["upgrades"]` `{entry id: [index, ...]}`; their
  grants are added when bought and their effects run like the entry's own (Ironsworn assets: abilities 2 and 3).
- An entry grants: `abilities` (ids, added to the unit through `Unit.rs["abilities"]`), `items` (`{id: n}` added to the
  party inventory), `skill` (trained, `Unit.rs["skills"]`), `status` (a lasting passive; creator only, not level-up).

## effects (on any pick, optional)
Structured effects that make a pick's card text do something, run by one interpreter
(`scripts/rulesets/custom/effects.gd`) for every custom family. A pick is: a `lists` entry the unit took,
a FitD special (`fitd.playbooks.<id>.specials.<id>`), a Fate stunt (`fate_core.stunts[]`), a class feature
(`classes[].levels.<n>.features[]`, up to the unit's level). Picks whose record lives outside system.json
(Lancer talents and systems, statuses, items, abilities) get theirs from the top-level map
`"pick_effects": {"<id>": [effects]}` (abilities already use `"effects"` for their own on-use block).

`"effects": [{"when": trigger, "if"?: condition, "do": result, ...params}]`

| when | fires |
|---|---|
| `check` | any check (narrow with `"skill"` / `"move"`: an id or a list) |
| `strong_hit` / `weak_hit` / `miss` | the check's (or attack roll's) outcome: critical/success, partial, fail/fumble |
| `attack` | the unit attacks (bonus/advantage: before the roll; other results after) |
| `hit` / `kill` | the unit's attack hit / dropped the target |
| `take_harm` | the unit lost hp |
| `rest` | a long rest |
| `turn_start` / `combat_start` | the unit's turn begins / a fight begins |
| `always` | with bonus/extra_die/advantage/disadvantage: every check (narrowed by skill/move) |
| `burn` | the unit spent or reset a resource to change a roll: Ironsworn burning momentum, a meter's `spend`. `"spent": "<resource id>"` narrows it to that resource; skill/move narrow it to the check that was changed. Fires after the reset, with the attack's target |
| `taken` | once, the first time the unit has the pick (when it is taken, or on the next load for a sample unit). Recorded in `Unit.rs["taken"]` (`"<pick id>#<effect index>"`), so a load never applies it again |

`when` may be a list (`["strong_hit", "weak_hit"]` = "on a hit").

| do | params | does |
|---|---|---|
| `bonus` | `n` | +n to the roll, in the family's own units (dice for pools, % for percentile) |
| `extra_die` | `n` | +n dice (pool families); elsewhere the same as bonus |
| `reroll` | | once per check, on a miss: roll again and keep the new result |
| `advantage` / `disadvantage` | | the family's advantage |
| `resource` | `resource`, `n` | +-n of a meter (`momentum`, `supply`...), `hp`, `xp` (party XP), or a number in the unit's rules state (`stress`, `fp`) |
| `status` | `status`, `rounds`, `to` | apply a status to `self` (default) or the `target` |
| `damage` | `n` or `dice`, | extra damage to the target (hit/kill/attack/burn); challenge family: n is harm (x the threat's rank ticks) |
| `set_flag` | `flag`, `value` | set a story flag (default true) |
| `stat` | `stat`, `n` | a permanent +n/-n to a system stat (into `Unit.rs["stats"]`, kept within the stat's min/max); only on `taken` |

`"if"` is a condition (`ironsworn_supply > 0`). Each applied effect is posted to the log as
"Wayfinder: +1 momentum". The validator checks triggers, results, resource/status ids and skill/move ids.
Dialogue and event conditions can test picks with `has_pick_<id>` (a living party member has it), so a
narrative-only pick can still unlock a choice. The form edits effects under each list entry, FitD
special, Fate stunt and class feature, plus the "Pick effects" section.

## creator (format 3: ordered steps)
`{"steps": [step, ...]}`. The creator (`scenes/custom_creator.tscn`, `scripts/rulesets/custom/creator.gd`; its state
and checks are `CustomCreator`, `scripts/rulesets/custom/creator_model.gd`) draws one tab per step, in order; steps
with the same `tab` share a tab. **Begin** stays disabled while any step has a problem (listed under the preview).
Files without `steps` (format 1/2) get: `name_look`, `class`, `background` if there are backgrounds, and `stats`
(array or fixed) if there are stats.

Every step has:
| Field | Type | Meaning |
|---|---|---|
| `id` | string | unique among the steps; the key of its value |
| `type` | enum | one of the types below |
| `title` | string | the tab name (and heading) |
| `tab` | string | optional: put this step on another step's tab |
| `help` | string | shown under the title |
| `required` | bool | the step must be completed before Begin |

Types and their own fields:
| type | Fields | Player's choice | Stored on the character |
|---|---|---|---|
| `name_look` | `max_length` (name, default 20) | name, body, species, and a **Look** tab (the shared appearance editor) | `name`, `appearance` |
| `class` | | a class, then one option of each of the class's `picks` | `class` (hp, skills, equipment, level-1 abilities) and the picks' grants |
| `background` | | a background | `background`; its skill is trained |
| `stats` | `mode`: `array` (`array`: one value per stat, assigned as a permutation), `point_buy` (`points`, `min`, `max`, `cost`: `[{"value", "cost"}]` covering min..max, empty = 1 per step above min; `spend_all`), `fixed` (each stat's `default`), `roll` (`dice`: `NdX` or `NdX+M` per stat, clamped to the stat's min/max; `rerolls`: whole rerolls allowed) | values | `Unit.rs["stats"]` (and the unit's `"stats"`) |
| `skills` | `mode`: `pick` (`count`) or `ranks` (`budget`, `max_rank`); `from`: skill ids (empty = all) | skills, or ranks | `"skills"` / `Unit.rs["skill_ranks"]` |
| `tags` | `slots`: `[{"tag", "placeholder", "suggestions": [strings], "optional"}]`, `max_length` | free text per tag slot (suggestions are a menu, not a limit) | `Unit.rs["tags"]` |
| `gear` | `mode`: `list` (`list`, `count`) or `text` (`count`, `label`, `placeholder` e.g. "adjective + noun", `suggestions`, `max_length`) | entries of a list, or free-text items | list: the entries' grants; text: `Unit.rs["gear"]` (descriptive, on the sheet) |
| `picks` | `list`, `count` | entries of a list | their grants; ids in `Unit.rs["picks"]` |
| `resources` | `resources`: meter ids (empty = all), `budget` (max total, 0 = none) | starting values within each meter's min..max | `Unit.rs[meter]` |
| `text` | `fields`: `[{"id", "label", "placeholder", "multiline", "optional"}]`, `max_length` | free text | `Unit.rs["text"][field]` |

Checks: a required step must be complete (name given, each array value used once, stats rolled, `count` skills/entries
chosen, all ranks spent, every non-optional tag slot and text field filled). Limits apply to every step: point-buy
budget and min/max, ranks over budget or `max_rank`, more than `count`, text over `max_length`, resources over `budget`.

The finished units.json-style entry carries `"rs": {...}` (stats, tags, text, gear, skill_ranks, skills, abilities,
picks, meters), which the unit copies into `Unit.rs` (saved with the unit), plus `"_creator"` (the step values) so the
editor's companion tools can load the character back. Companions saved from the creator are units.json entries like any
other. Run `-- --creator-preview --system <id>` (Story > Systems > Preview creator) to try a system's creator.

Example (FU Classic, abridged):
```json
"creator": {"steps": [
  {"id": "identity", "type": "name_look", "title": "Identity", "required": true},
  {"id": "descriptors", "type": "tags", "title": "Descriptors", "required": true, "max_length": 24,
   "slots": [{"tag": "body", "suggestions": ["Strong", "Agile"]}, {"tag": "flaw", "suggestions": ["Reckless"]}]},
  {"id": "gear", "type": "gear", "title": "Gear", "mode": "text", "count": 2, "placeholder": "adjective + noun", "required": true},
  {"id": "fu_points", "type": "resources", "title": "FU points", "resources": ["fu"], "budget": 1}
]}
```

## text
`{"bonus_word": "step", "keep_text": true}`: display only.

## Opposed pools and learned skills (`resolution.family: "opposed_pool"`)
Both sides roll a pool of `resolution.die`-sided dice and sum them; the higher total wins, ties go to the opposition.
This family takes over every rule (code: `scripts/rulesets/custom/learned_pool.gd`), so `bands`, `difficulty` and the
`hp` resource are only there to satisfy the shared checks (give one `success` band `min 1`, one `fail` band, `difficulty.mode`
`target`, and a `role: hp` resource). `stats`/`skills` list the check ids dialogues may name; ids starting `<system>_`
and `save_<stat>` are also accepted.

`opposed` (ints):
| Field | Meaning |
|---|---|
| `dc_per_die` | a dialogue `dc` n becomes round(n / this) opposing dice (at least 1); a `vs` uses the stat block's `threat` |
| `damage_cap` | hp one hit can take; damage = the attack's margin, 1..cap |
| `hp_character` | health of characters (units with a class or `"kind": "character"`) |
| `max_threat`, `hp_per_threat` | monsters roll their units.json `"threat"` dice (1..max); without `"hp"` they get threat x this |
| `threat_per_hp`, `threat_hp_divisor` | 5e stat blocks played under this system: threat = 1 + hp / threat_per_hp, hp = hp / divisor (2..15) |

`learning` (skill improvement by use):
| Field | Type | Meaning |
|---|---|---|
| `base_skill` | string | the catch-all skill everyone starts with at level 1 |
| `max_level` | int | top skill level (= dice) |
| `xp_per_fail` | int | XP (`Unit.rs["xp"]`) a party member gains per failed roll (checks and attacks) |
| `spend_xp` | bool | after a learnable roll that was not all top faces, spend 1 XP per other die to learn anyway |
| `combat_tag` | string | attack and defense roll the best skill with this tag (else the base skill) |
| `default_check` | string | the check id when a check names none |
| `aliases` | object `{check id: [tags]}` | extra tags a check looks for, also given to a skill learned on it (`athletics: ["brawn", "combat"]`) |

Learning happens only on dialogue and interactable checks (`check_def`), never in combat: a check may name
`"learn": "<Skill Name>"` (else the check id, prettified). If every die shows the top face, the character learns that
skill one level above the skill rolled; otherwise XP is spent as above. The check's own result never changes. A learned
skill is stored as `{"name", "level", "tags": [slug(name), check id, aliases]}` in `Unit.rs["skills"]`; a check rolls the
highest-level skill sharing a tag with `[slug(learn), check id, aliases]` (ties: learned later), else the base skill.
Classes may set `"hidden": true` (not offered in the creator); the creator is the shared one (name and look), and a new
character gets its class's level-1 `abilities`.

## Action and challenge dice (`resolution.family: "challenge"`)
Ironsworn's action roll (code: `scripts/rulesets/custom/challenge_dice.gd`). One action die + the move's stat + adds, capped,
against challenge dice: beat all of them = `success` (strong hit), some = `partial` (weak hit, the choice's `"partial"`
node), none = `fail` (miss). Stats, skills, classes, lists, resources and the creator are the ordinary sections; `bands`
are only used for their labels (give `success` min 2, `partial` min 1, `fail` max 0); `difficulty.text` is shown as the
difficulty (`vs 2d10`), the dc is unused.

- **Skills are moves.** `skills[].stats` (array) lists every stat the move may roll; the unit's best is used (else `stat`).
  A stat id may be a resource id (Make Camp rolls +supply). A check may also name a stat directly, or `clash_check`.
- **Adds**: entries of the `asset_list` list carry `"adds": {move or ability id: n}`; a unit's assets are its units.json
  `"assets"` plus its creator/level-up picks (`Unit.rs["picks"]`). While `prepared_status` is on, +1 (removed by the roll).
- **Momentum**: the resource `momentum`. A party roll burns it automatically when it would beat more challenge dice than
  the score (then it resets to `momentum_reset`); +`momentum_on_strong` on a strong hit, `momentum_on_miss` on a miss.

`challenge` (object):
| Field | Type | Meaning |
|---|---|---|
| `action_die`, `challenge_die`, `challenge_dice`, `score_cap` | int | 6, 10, 2, 10 |
| `momentum`, `momentum_reset`, `momentum_on_strong`, `momentum_on_miss` | string, int | the momentum resource id ("" = none) and its changes |
| `track_boxes`, `ticks_per_box` | int | progress tracks: 10 boxes of 4 ticks; a progress roll is the filled boxes vs the challenge dice |
| `ranks` | array `{"id", "ticks", "harm", "xp"?, "xp_weak"?}` | ticks one harm marks on a threat of this rank, and the harm the threat deals; `xp` / `xp_weak`: party XP a vow of this rank marks on a strong / weak hit of its progress roll (Fulfill Your Vow) |
| `default_rank` | string | rank of a unit or vow that names none |
| `prepared_status` | string | status id worth +1 on the next roll (Secure an Advantage) |
| `clash_stats`, `clash_check` | array, string | a threat's attack: the target rolls `clash_check` with its best of these stats |
| `initiative_stat`, `initiative_add`, `threat_initiative` | string, int, dice | party: action die + stat + add; threats roll the dice |
| `end_fight_move`, `end_fight_cost` | string, int | the ability `move` that is a progress roll on the threat's track; momentum lost on a weak hit or miss |
| `asset_list` | string | the `lists` id whose entries are assets |
| `save_map` | object | trap saves (`str`, `dex`, ...) to stats |
| `moves` | array `{"id", "name", "text"}` | moves that are not stat rolls (progress moves), for labels and validation |

Combat: a party ability rolls its `"move"` with its `"stat"`; a hit marks harm x the threat's rank ticks (the threat's hp is
its progress track: units.json `"rank"`, hp = boxes x ticks); +1 harm on a strong hit. A threat's turn is the target's Clash:
strong = no harm, weak = harm - 1, miss = the rank's harm.

`oracles` (top level, array): `{"id", "name", "dice": "1d100", "rows": [{"min", "max", "text"}]}`.

Dialogue events (`{"type": "ruleset", "do": ...}`):
| `do` | Fields | Effect |
|---|---|---|
| `swear_vow` | `vow`, `rank`, `name` | a new progress track (flag `<tracker_flag_prefix><vow>`, rank in `..._rank`) |
| `mark_progress` | `vow`, `times` | marks the rank's ticks |
| `progress_roll` | `vow`, `move` | sets flag `<vow>_result` to `strong` / `weak` / `miss` |
| `oracle` | `tables`, `flag` | rolls each oracle, logs it and stores the text in `flag` |
| `meter` | `meter`, `amount`, `who` (`party` \| `leader`) | changes a meter (shared meters once; `health` is hp) |

## Percentile skills (`resolution.family: "percentile"`)
Basic Roleplaying's d100 roll-under (code: `scripts/rulesets/custom/percentile.gd`). Like `opposed_pool`, the family takes
over every rule; `bands` only name the levels (band value 4 critical, 3 special, 2 success, 1 failure, 0 fumble),
`difficulty` holds labels and the hint. Levels: critical (roll <= chance / `critical_div`, at least 1), special
(<= chance / `special_div`), success, failure, fumble (the top 1 / `fumble_div` of the failure range); 01..`auto_success`
always succeed, `auto_fail`..00 always fail. A dialogue dc reads as Easy (<= `easy_max`: chance x2), Normal or Difficult
(>= `difficult_min`: chance / 2); advantage and disadvantage step it. Saves are resistance rolls
(`resistance_base` + (stat - dc) x `resistance_step`, 5..95).

- **Stats** are the characteristics (`str`, `con`, `siz`, `pow`, `dex` are required; the creator rolls `creation_rolls`).
  They go into `Unit.scores`; HP = (CON + SIZ) / 2 (or units.json `hp`), armour = units.json `armor`.
- **Skills**: `{"id", "name", "base"}` (a flat %) or `"base_stat"` + `"base_x"` (a stat times a multiplier), `"group"` (a hint).
  A unit's units.json `"skills": {id: %}` is its full percentage; experience gains are added from `Unit.rs["gains"]`.
  A check may name a stat (x `characteristic_roll_mult`), `save_<stat>` or `sanity`.
- **Classes** are professions: `skills` (where profession points go), `levels.1.abilities` (starting weapons), `armor`,
  `parry` (the parry skill), `sprite`. Sample units carry `"kind": "character"` and `"profession": <class id>`.
- **5e content**: `skill_map` `[{"from": 5e check id, "to": skill}]`, `stat_map` `[{"from", "to"}]`,
  `characteristic_from_5e` `[{"stat", "from": 5e score}]` (a 5e stat block borrows these; SIZ = `siz_default`; armour =
  (AC - 10) / 2), `trained_bonus` (a 5e-proficient skill), `five_e_attack_base`/`_step` (a 5e attack's %).
- **Combat**: initiative by DEX; an attack rolls its ability's `"skill"`; on a hit the target parries (melee, its `parry`)
  or dodges, and the defence works if its level is at least the attack's; each extra defence since the defender's turn
  is at -`defense_penalty`%. Special adds the weapon dice again, critical maximises them and ignores armour; abilities
  with `"db": true` (or melee `"weapon"`) add the damage bonus (`damage_bonus` rows `{"max", "dice"}` on STR+SIZ, then
  +1d6 per `damage_bonus_step`). Physical damage minus armour.
- **Experience**: a successful roll ticks the skill (`Unit.rs["checks"]`); at a long rest each ticked skill rolls d100 and
  gains `improvement_dice` if the roll is above it (or >= `auto_fail`), up to `skill_max`.
- **Sanity**: the resource `sanity_resource` (`Unit.rs[id]`), starting at POW x `sanity_mult`. Dialogue event
  `{"type": "ruleset", "sanity": ["0", "1d4"]}` (every party member rolls; flag `sanity_failed`), item use
  `{"ruleset": {"sanity": "1d3"}}`.
- **Creation** (`scenes/brp_creator.tscn`): roll `creation_rolls`, pick a class, spend `creation_profession_points` on its
  skills and INT x `creation_personal_mult` anywhere, `creation_step` a click, up to `creation_skill_cap`.
- `party`: unit ids a new game starts with when the adventure names none (`start_party`).
- `encounters.json` beside system.json: test encounters (`-- --smoke --ruleset custom --system brp`).

## Fate Core (`resolution.family: "fate_core"`)
The Fate Core SRD engine (code: `scripts/rulesets/custom/fate_core.gd`; roll screen `fate_roll_picker.gd`, milestone dialog
`fate_advance_dialog.gd`, creator `scenes/fate_creator.tscn`). The family takes over every rule; `bands` only name results.
**Approaches are the `stats`** (dialogue checks name them; 5e stat ids map through `stat_map`).

- **Rolls**: 4dF + approach rating (+ stunt) against the dc on the ladder; shifts >= 0 succeed (0 = a tie, the `partial`
  branch), `style_shifts`+ is success with style. Dialogue checks open the roll screen (invoke an aspect: +`invoke_bonus` or a
  reroll, one fate point each); other rolls invoke automatically only when it turns a miss into a hit.
- **Combat**: initiative = 4dF + the first `defend_with` approach; an attack (ability `"approach"`, optional `"stunt"`,
  `"harm"`) is opposed by 4dF + the defender's best `defend_with` approach; harm = shifts + `harm` (+1 with style).
- **Stress and consequences**: stress is hp (classes' `stress`, units' `hp`); a hit stress can't take fills the smallest
  free consequence that keeps the unit up (`consequences` `[{"id", "absorb"}]`; threats list theirs). A long rest clears
  stress, steps consequences down (severe > moderate > mild > gone; each recovered = one growth) and refreshes fate points.
- **Milestones**: growth (recovered consequences + one per `growth_xp` party XP) buys +1 to an approach (up to
  `approach_cap`) or a stunt (the party menu's level-up button).
- Units: `"fate": {"archetype", "approaches": {id: rating}, "aspects": [...], "stunts": [ids], "refresh"}` (heroes) or
  `{"rating", "consequences": [ids], "fp"}` (threats); state in `Unit.rs` (`fp`, `cons`, `growth`, `spent`, `up`, `stunts`).
- Dialogue events: `{"type": "ruleset", "do": "compel", "aspect": i}` (the leader gains a fate point),
  `{"do": "fate", "add": n}`.

`fate_core` (object):
| Field | Type | Meaning |
|---|---|---|
| `approach_array` | array of ints | the ratings the creator deals out, one per approach |
| `refresh`, `default_refresh` | int | heroes' starting fate points; threats without `fp` |
| `approach_cap` | int | highest rating a milestone can reach |
| `defend_with` | array of stat ids | approaches a defender may roll (best used) |
| `consequences` | array `{"id", "absorb"}` | consequence slots, smallest first |
| `growth_xp` | int | party XP per growth point |
| `invoke_bonus`, `style_shifts` | int | 2, 3 |
| `ladder` | array `{"value", "label"}` | names of the numbers (Mediocre 0 ... Legendary 8) |
| `stunts` | array `{"id", "name", "desc", "approaches", "bonus", "checks"}` | `checks`: also adds to checks of those approaches |
| `archetypes` | array `{"id", "name", "unit", "stress", "stunts", "aspects", "abilities", "approach_order", "desc"}` | the creator's choices; `unit` = sample hero = the hero's class |
| `stat_map` | array `{"from", "to"}` | 5e stat ids (saves, effects) to approaches |

Each archetype also needs a `classes` entry with the sample unit's id (the shared class checks; `stress` is the hp field).

---

## Forged in the Dark (`resolution.family: "fitd"`)
The Blades in the Dark SRD engine (One Seven Design, CC BY 3.0; code: `scripts/rulesets/custom/fitd_core.gd`, creator
`scripts/rulesets/custom/fitd_creator.gd` / `scenes/fitd_creator.tscn`). The system needs no `stats`/`skills`/`bands`: the
actions, attributes and every number are the `fitd` section, and the validator checks only that section, the system's content
and its dialogues. Example: `data/systems/fitd/` (the vampire hack). Rules in our words: `docs/ruleset_fitd.md`.

`resolution`: `{"family": "fitd", "die": 6}`. `fitd` (object of four tables):
| Key | Contents |
|---|---|
| `rules` | `attributes` {attr: [actions]}, `creation_dots`, `max_creation_dots`, `max_dots`, `stress_max`, `push_stress`, `assist_stress`, harm rows, trauma, `consequence` (harm by position), `dc_position` (dialogue dc -> controlled/risky/desperate), `dialogue_stress`, `combat_clock`, `xp_triggers` |
| `playbooks` | the classes: id -> {`name`, `dots` {action: n}, `specials` {id: {`bonus_die`, `effect_up`, `armor`, `stress_max`, `resist_die`, `grants`}}, `xp_trigger`}. Each playbook id is also a sample unit's id. |
| `crews` | crew types: id -> {`name`, `bonus_die`, `effect_up`, ...}; the adventure's flag `fitd_crew` picks one |
| `clocks` | id -> {`name`, `size` (4/6/8/10/12)}; state in the flag `clock_<id>` |

Units: PCs carry `actions` {action: dots}, `specials`, `vice`, `"class"` (a playbook); threats a `threat` block (`tier`,
`harm`, `scale`, `armor`, `weakness`; hp is their clock). Items may carry a `fitd` effect block. Unit state in `Unit.rs`:
`stress`, `trauma`, `harm`, `xp`, `specials`.

Dialogue checks name an action or an attribute; the result's `"branch"` is `"partial"` / `"critical"`; group checks take
the best roll; a desperate check marks attribute XP. Events `{"type": "ruleset", "do": ...}`:
| `do` | Fields | Effect |
|---|---|---|
| `clock` | `clock`, `ticks` | ticks a clock |
| `xp` | `trigger`, `amount` | playbook XP for every PC |
| `stress` | `amount` | stress for every PC |
| `downtime` | | every PC's long rest: vice clears stress, harm eases (the chapel's rest alcove) |
| `crew` | `rep`, `heat`, `coin`, `xp` | crew flags (`fitd_crew_rep`, `fitd_heat`, `fitd_coin`, `fitd_crew_xp`) |
| `engagement` | `bonus`, `bonus_if` | the engagement roll: sets `fitd_position` |
| `bargain` | `clock`, `ticks`, `stress`, `text` | a devil's bargain taken: +1d on the next action roll (flag `fitd_bargain`), paid now by the clock and/or stress |

## Lancer (`resolution.family: "lancer"`)
Mech tactics after Lancer (unofficial, Lancer Third Party License; Lancer is copyright Massif Press; own wording and numbers).
Code: `scripts/rulesets/custom/lancer.gd` (level-up dialog `scripts/ui/lancer_level_up.gd`). Example: `data/systems/ln/`.
Like `fitd`, the system needs no `stats`/`skills`/`bands`; the validator checks the `lancer` section and the content.

`resolution`: `{"family": "lancer", "die": 20}`. `lancer` (object): `frames` (id -> name, model, hp, evasion, edef, heat
cap, speed, armor, size, weapons, systems, core; each frame makes a pilot class `ln_pilot_<frame>`), `npc_classes`
(enemy templates), `hase_presets` (per frame; points sum to 2 + `start_ll`), `start_ll`, `ll_cap`, `ll_xp`, `talents`
(id -> name; each is a status), `generic_actions`, `difficulty_by_dc`, `structure_table` / `stress_table` (d6 result ->
effect id) with `structure_effects` / `stress_effects` (id -> {status, ...}), `square`, `model_scale`.

Rules: checks and attacks are d20 + bonus vs 10 (checks), Evasion or E-Defense; accuracy adds the best of N d6, difficulty
subtracts it; a dialogue dc becomes difficulty dice. Heat fills a meter (over the cap: stress damage and a stress-table
roll); HP 0 costs a structure (structure-table roll); turns alternate sides (`order_turns`); full actions use both quick
actions. Units: pilots carry `{"lancer": {"triggers": {...}}}`, enemies `{"lancer": {"npc": "<npc class>"}}`. Event:
`{"type": "ruleset", "do": "repair"}` (field repair).

## Packs (sharing a system)
A **pack** is a system plus, optionally, the adventures that use it, as a folder and a `.zip` with a manifest
`pack.json` at its root. Story > Systems has **Export pack…** and **Import pack…**; the code is
`scripts/system_pack.gd` (`SystemPack`), the headless flags are in `scripts/pack_cli.gd`:
```
godot --headless --path . -- --pack-export <system_id> <out_dir>          # writes <out_dir>/<id>/ and <out_dir>/<id>.zip
godot --headless --path . -- --pack-import <folder|zip|pack.json> [--pack-on-conflict skip|overwrite|rename] [--pack-new-id <id>]
godot --headless --path . --quit-after 400000 -- --pack-test              # scripts/tests/pack_test.gd
```

### pack.json
| Field | Type | Notes |
|---|---|---|
| `pack_format` | int | 1 (this section) |
| `id` | string | the system id; every content id in the pack starts `<id>_` |
| `name`, `version` | string | from `meta`; `version` is compared numerically (`1.10` > `1.9`) |
| `format_min` | int | the system file format it needs (the system's `format`); rejected if above what the build reads (3) |
| `engine_min` | string | Godot version, `"4.6"`; rejected if the running engine is older |
| `author`, `licence`, `credit`, `source_url` | string | **`licence` and `credit` are required** on export and on import |
| `depends` | array `{"id", "version"?}` | other systems (`data/systems/<id>`, `meta.version` >= `version`) or rulesets (`data/rulesets/<id>`) whose ids the pack uses; export fills it from the `"<other>_..."` ids it finds |
| `adventures` | array of ids | the adventures the pack carries |
| `files` | array `{"path", "sha256", "size"}` | every file in the pack except pack.json, relative to the pack root |

Pack layout mirrors the project: `data/systems/<id>/*.json`, `data/adventures.json`, `data/quests.json` and
`data/campaigns.json` (the campaigns whose chapters are all adventures in the pack; manifest `campaigns`)
(**fragments**: only the pack's keys, merged key by key into the project's table on import), `data/dialogue/*.json`,
`data/cutscenes/*.json`, `rooms/*.tscn`, `art/...`, `audio/...`.

### Export
The system folder always; then, by checkbox: the adventures whose `"system"` is this id, the rooms they list (`room` +
`rooms`), the dialogue and cutscenes those rooms and files name (followed to a fixed point), the quests whose id or
`flag` they name, and the assets the rooms load whose path names the system, an adventure or a room. Other assets the
rooms load are taken as core and listed in a warning (not guessed at). Export refuses an empty licence or credit.

### Import
1. Read the folder or zip. Every path must be relative with no `..`/`.`/empty segment, no `\`, no drive (zip-slip): one
   bad entry rejects the whole pack.
2. Check pack.json: required fields, `pack_format`, `format_min`, `engine_min`, `depends`, that every listed file is
   present with a matching sha256, that nothing unlisted is in the pack, and that each path is allowed:
   `data/systems/<id>/*.json` (its own id only), `data/dialogue/*.json`, `data/cutscenes/*.json`, the three merge
   tables, `rooms/*.tscn` (no embedded GDScript), `art/` and `audio/` media files. Nothing else is ever written.
3. Plan: each file / table key is `write` (new), `same` (identical: not written) or a **conflict**. Policy:
   `skip` (keep yours), `overwrite` (take the pack's) or `rename`: if the system exists it is imported as a new id
   (`--pack-new-id`, default `<id>_2`) and every `<id>` / `<id>_...` token in the pack's text files and paths is
   rewritten to it; any other item that still clashes (an adventure, room, dialogue, cutscene or quest with a
   different body) gets `<new id>_` in front of its id, with its references rewritten the same way. Renamed rooms
   lose their scene uid (Godot assigns a new one).
4. Write, then run the data validator (the editor runs a headless boot and shows its `[data]` problems).

Story > Systems > **Copy** uses the same rewrite: the whole system folder is duplicated and `<old>_` prefixes become
`<new>_`.

---

## Not expressible yet (use a code ruleset)
- Natural-die triggers on more than one die (only single-die `sum` rolls, via `resolution.natural`), exploding dice, dice that
  change size (step dice d4..d12), wild dice, PbtA moves' outcome lists
  outside combat (dialogue branches carry them; `on_<result>` covers attacks) (FitD position/effect: the `fitd` family; Lancer heat/structure: the `lancer` family).
- Spending more than one resource per roll, or choosing when to spend (spends are automatic on a failure).
- Opposed rolls where both sides roll and compare, except in the `opposed_pool` family (`vs` uses `difficulty.opposed`).
- Per-ability custom outcomes beyond the skill's `on_<result>` (only global bands).
- Multiple damage types, resistances by system rule (the shared `resists` still work), stress tracks with
  boxes of different sizes (consequences: the `fate_core` family).
- Skill improvement by use outside the `opposed_pool` family; level-up grants other than stat points, skill ranks and list
  picks; statuses from level-up picks.
- Inventory slot limits (Cairn's 10 slots, bulky items), swapping two rolled stats in the creator, healing that waits on time (a scar's "after you recover").
- Free-text gear has no rules effect (it is descriptive); creator steps that depend on another step's choice.

## 24XX as data: differences from the coded `24xx` ruleset
`data/systems/24xx/system.json` runs the `24xx_derelict` rooms, dialogue and content unchanged. Known differences:
- **Content is shared, not copied**: the system reuses the `24xx_*` items, abilities, statuses and units of
  `data/rulesets/24xx` (the classes/backgrounds/trackers are copied from the derelict pack). A system brought by a user
  would ship its own `<system>_*` content.
- **One system, not core + packs**: the core skill list and the pack's renames are merged into one `skills` list.
- **Armor in a party attack** also counts attack-time `mods.ac` from the combat layer (cover etc.); the coded ruleset reads
  only `target.ac`. Same odds when there are no such modifiers.
- **Defend rolls** use `combat.defend_skill` (empty) through the generic modifier, so an equipped item's `steps."*"` also
  helps defense (no 24XX item has one).
- **Results are named** `success`/`partial`/`fail` (`tier`), not `full`/`mixed`/`fail`; the attack note prints the band
  label ("FULL SUCCESS") instead of "full".
- **Validator**: the 24XX-specific checks (career id prefix, preset all 10s, item `steps` naming known skills, tracker ids in
  dialogue events) are either generic now or not done (dialogue files say `"ruleset": "24xx"` and are validated by the
  coded ruleset).
- Initiative, Edge, risk, Bloodied, Exposed, half harm, trackers (`x24_track_` flags) and the creator behave the same; the
  test compares pool odds and hit chances numerically against `Ruleset24xx`.

## Ironsworn as data: differences from the coded `ironsworn` ruleset
`data/systems/ironsworn/` replaces `scripts/rulesets/ironsworn` (removed) and runs the `ironsworn` adventure; saves with
ruleset `ironsworn` migrate to custom/ironsworn (meters keep their `ironsworn_*` flags).
- Datasworn's moves are `skills` (action rolls) and `challenge.moves` (the rest); the assets list keeps only the 15 creator
  assets (the only ones the rules or units use); oracles are `oracles`. `rules.json` became the `challenge` section and the
  list entries' `adds`/`abilities`.
- The creator is the custom one (name and look, archetype, the 3/2/2/1/1 array, three assets) instead of the shared creator
  with stats on STR..CHA.
- Health is the `hp` resource; spirit, supply and momentum are flag meters (as before).

## BRP as data: differences from the coded `brp` ruleset
`data/systems/brp/` replaces `scripts/rulesets/brp` (removed); saves with ruleset `brp` migrate to custom/brp.
- Professions are classes with ids `brp_<profession>` (the sample units' `profession` follows); `rules.json` maps became
  `{from, to}` record lists; units no longer carry `"ruleset": "brp"` (a BRP stat block is one with SIZ).
- The content is merged like every system's (always), and validated by the custom ruleset's validator.

## Lancer as data: differences from the coded `lancer` ruleset
`data/systems/ln/` replaces `scripts/rulesets/lancer` and `data/rulesets/lancer/` (removed): `rules.json` became system.json's
`lancer` section; the system id is `ln` (the prefix its ids and rooms already use); saves with ruleset `lancer` migrate to
custom/ln. Dialogues say `"ruleset": "custom", "system": "ln"`. Units lost their `"ruleset": "lancer"` tag.

## FitD as data: differences from the coded `fitd` ruleset
`data/systems/fitd/` replaces `scripts/rulesets/fitd` + `fitd_core` and `data/rulesets/fitd/` (removed): `rules.json`,
`playbooks.json`, `crews.json` and `clocks.json` became system.json's `fitd` section; saves with ruleset `fitd` migrate to
custom/fitd. Dialogues say `"ruleset": "custom", "system": "fitd"`. New: the `bargain` event (devil's bargains). A new hack
(crime, heist, monster hunters) is a new system folder with family `fitd`; no code.

## Fate as data: differences from the coded `fate` ruleset
`data/systems/msr/` replaces `scripts/rulesets/fate` and its pack `majestic` (removed); saves with ruleset `fate` migrate to
custom/msr. The genre packs became systems: a new genre is a new system folder using family `fate_core` (its ids must start
with the system id, so Majestic's system id is `msr`, the prefix its rooms already use). The adventure's `"pack"` is gone.

## PbtA as data: differences from the coded `pbta` ruleset
Every PbtA pack is a system: `data/systems/pbta_hunters`, `pbta_capes`, `pbta_neon`, `pbta_ashlands`, `pbta_hearth`.
- Moves are `skills` (with `stat`), playbooks are `classes` (`base_hp` + the `con` score, `damage` die via `CLASS`),
  threats' abilities keep `gm_move`, and the pack's GM moves are `gm_moves`; pack `trackers` are the system's
  `trackers` (the dialogue event `{"type": "ruleset", "track": id, "add": n}`). Core abilities/items/statuses
  (`pbta_*`) are shared from `data/rulesets/pbta` (no ruleset there any more).
- 2d6 + stat via `sum` (2 dice, `stat_table` = the DW score table), bands 10+ `success` (STRONG HIT) / 7-9 `partial`
  (WEAK HIT) / 6- `fail` (MISS); advantage keeps the best two of 3d6, as before.
- Combat: party first (by Dex); Strike (`hack_and_slash`) counters on 7-9 and 6-, Toss (`volley`) loses 1d6 on 7-9,
  `cast_a_spell` on 7-9 drains the caster (`pbta_drained`, 3 rounds); threats' GM moves are defended with the pack's
  defy stat (`combat.defend_skill`; 10+ avoids, 7-9 half rounded down, 6- full); armor reduces damage, less `piercing`.
- Differences: results are named `success`/`partial`/`fail` with band labels; the creator is the custom one
  (name and look, playbook with its picks, the pack's score array). The pack's `threats` list is not kept (threats
  are the system's units without a class).
