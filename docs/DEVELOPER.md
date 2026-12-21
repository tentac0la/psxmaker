# Developer guide

For people who would rather edit GDScript and JSON than use the Story / PSX Room forms. The forms write
the same files described here, so you can mix both. Godot 4.6.2, GDScript only.

## 1. Run, check, test

```
godot --headless --import --path .
godot --headless --path . --quit-after 300                # boot + data validator: "[data] 0 problem(s)"
godot --headless --path . --quit-after 90000 -- --smoke   # 29 "[P1] ... PASS", then "[smoke] DONE"
godot --headless --path . -- --adventure <id> --reach-test <room>,<room>   # can the party reach every interactable?
godot --path . -- --adventure <id> --shot room=<room>     # screenshot.png (needs a display)
godot --headless --editor --path . -- --psx-dialogue-selftest   # editor round trip of every conversation
godot --headless --path . -- --worldgen <id> --seed N --nations N --map small   # generate a campaign (docs/WORLDGEN_GUIDE.md)
godot --headless --path . --quit-after 90000 -- --worldgen-test   # generate the example world and play it: "[worldgen] RESULT"
godot --headless --path . --quit-after 90000 -- --adventure cellar --cellar-test   # The Cellar one-shot (docs/CELLAR.md): "[cellar] RESULT fails=0"
```

Per-adventure tests live in `scripts/tests/<name>_test.gd`; `scripts/tests/runner.gd` maps each flag
(`--isle-test`, `--heist-test`, `--noir-test`, ...) to its script and holds the `--smoke` test. CI (GitHub "smoke") runs the validator and smoke test on
every PR. Dice are real: run combat changes several times.

## 2. The map

| Where | What |
|---|---|
| `autoload/game_state.gd` | flags, party, inventory, save/load (`SAVE_VERSION`, `migrate`), JSON loading, adventure music lookup |
| `autoload/rules.gd` | `Rules.ruleset` (the active ruleset), the condition language, rule-module loader and hook events (documented at the top) |
| `autoload/dialogue_manager.gd` | dialogue box; the node format is documented at the top |
| `autoload/audio.gd` | `Audio.sfx(id)`, `Audio.music(id)`; ids come from `data/audio.json` |
| `scripts/main.gd` | room loading, modes (explore / combat / dialogue), input, dialogue events |
| `scripts/tests/runner.gd` | test entry points (flag -> script) and the 5e smoke test |
| `scripts/event_runner.gd` | RPG Maker-style events (`data/events/<id>.json`); the format and commands are documented at the top |
| `scripts/combat.gd`, `ai_controller.gd`, `unit.gd` | turns, AI scoring, a unit's stats/statuses/abilities |
| `scripts/rulesets/<id>/ruleset.gd` | coded ruleset (5e); 24XX, PbtA, Shoes, Ironsworn, BRP, Fate (Majestic), FitD and Lancer are data systems (`data/systems/`) |
| `scripts/rulesets/custom/ruleset.gd` | the data-driven ruleset that reads `data/systems/<id>/system.json`; its logic lives in static helpers beside it (`resolution.gd`, `combat_rules.gd`, `harm.gd`, `dialogue_events.gd`, `advancement.gd`, `validation.gd`) behind same-signature forwards |
| `scripts/modules/<id>/module.gd` | optional rules (shove, stealth, terrain, reactions, weapon mastery, clash) |
| `scripts/data_validator.gd` | every cross-file reference check; runs at boot |
| `scripts/quest_book.gd`, `scripts/factions.gd` | staged quests (`data/quests/<id>.json`), factions / affinity / shop price formula |
| `scripts/data_formats.gd` | data format numbers and upgrade steps (`CHANGELOG.md` policy) |
| `toolkit_manifest.json`, `tools/demo_content.gd`, `tools/new_project.gd` | engine vs demo content; remove demos; blank starter |
| `addons/psx_dialogue/` | Story screen (dialogue, adventures, systems, cutscenes...) |
| `addons/psx_room_tools/` | PSX Room dock (rooms, props, paint, import) |
| `tools/build_*_rooms.gd` | scripts that generate an adventure's rooms |
| `data/` | all content; `data/systems/<id>/` holds a data-driven system and its content |

## 3. Content by hand

**Adventure** (`data/adventures.json`): `name`, `desc`, `ruleset`, `system` (custom only), `room`, `spawn`, `player` (a pregenerated protagonist's unit id: no creator),
`flags`, `gold`, `inventory`, `companions` (join at start), `roster` (waiting at camp), `rooms`, `credit`,
`music`, `combat_music`, `room_music` `{room: track}`, `room_rings` `{room: ring}` + `ring_music` `{ring: track}` (regional music), `music_fade` (crossfade seconds), `credits_music`, `species`, `watch_flags`.
A companion is dropped only if it is the unit the player was made from (test/default players copy the
companion of their class); companions sharing the player's class still join.

**Units, abilities, items, statuses**: `data/*.json` for 5e; `data/systems/<id>/*.json` for a custom
system (ids must start with `<id>_`). A unit needs `appearance` (LPC look) or `sprite` (an entry in
`data/sprites.json`) to have a body and a portrait. `"confront": "<condition>"` makes it start its
`dialogue` when it sees you; `group` ties units together for `start_combat` / `leave`.

**Dialogue** (`data/dialogue/<id>.json`): see the top of `dialogue_manager.gd`. Useful events:
`start_combat {group, flag}`, `leave {group}`, `travel {room, spawn, text}`, `heal_party`,
`ruleset {harm, who}` (custom systems), `end_adventure {title, text, music?}`. `folder` is editor-only.
Portraits: narration has none; a speaker's `portrait` is a unit id (its sprite face); no picture = text only.

**Conditions** (`if`, `confront`, cutscene `when`): `flag`, `!flag`, `a and not b`, `gold >= 50`,
`has_<item>`, `has_pick_<id>` (custom ruleset: a party member has that pick), `party_class_<id>`. No arithmetic. `<room id>_cleared` is set when a room's enemies are
beaten; use it to unlock things after a fight rather than a flag set in dialogue.

**Events** (`data/events/<id>.json`): `trigger` (interact / enter / condition), `if`, `once`, `commands`
(see the top of `scripts/event_runner.gd`). Units and objects take an `event`, rooms an `events` list, and
an `EventTrigger` marker runs one when walked into. Play straight into a room: `-- --adventure <id> --room
<room> [--spawn <spawn>] [--event <id> [--event-from <n>]]`.

**Cutscenes** (`data/cutscenes/<id>.json`): `once_flag` + `steps` (`cinematic`, `camera`, `say`,
`check`...). Put a `CutsceneTrigger` at a room's arrival point for speeches that must play on entry.

**Music**: add the file under `audio/music/`, an entry in `data/audio.json` `"music"`, and credit it in
`data/assets.json` `"packs"`. Rooms that say only `explore` (or the non-track `dungeon`) use the
adventure's track.

**Sprites**: `data/sprites.json` maps an id to a sheet: `frame [w, h]` and `anims` (`row`, `dirs`,
`frames`, `fps`, `loop`). Frames taller than 64 px stand on their bottom edge; `face [x, y, w, h]`
overrides the portrait crop. Credit art in `art/sprites/CREDITS*.md` or `data/assets.json`.

## 4. Rooms in code

Never hand-edit `rooms/*.tscn`. Either use the PSX Room dock or write a builder:

```gdscript
# tools/build_my_rooms.gd  (+ a one-node .tscn that runs it)
extends "res://tools/build_isle_rooms.gd"

func _ready() -> void:
	_my_room()
	await _save("my_room")
	get_tree().quit()

func _my_room() -> void:
	_begin("my_room")
	_mood("dungeon", Color("#605848"), 0.35, 0.2, Color("#d0c0a0"), Color("#0c0a08"))
	_ground("Floor", Vector3(0, -0.25, 0), Vector3(10, 0.5, 10), "res://art/textures/lpc_terrain_dungeon/010.png")
	_block("WallN", Vector3(0, 1.5, -5.2), Vector3(10, 3, 0.4), "wall")
	_prop("Barrel", "dungeon_barrel", Vector3(3, 0, 2))
	_talk("Lever", "sign", "my_lever_dialogue", "", Vector3(-2, 0, 0))
	var u := _unit("Guard", "my_guard", Vector3(0, 0, -3), "enemy", "aggressive")
	u.group = "guards"
	_spawn("Start", "start", Vector3(0, 0, 4))
```

Run it with `godot --headless --path . res://tools/build_my_rooms.tscn`. For walled boxes, labelled exits
(`_pexit`), textured walls (`_texb`) and grouped foes (`_foe`), extend `tools/room_builder_helpers.gd` instead
and override `_names()`. `tools/build_tot_rooms.gd` and
`tools/build_feast_rooms.gd` are small complete examples (exits, cutscene triggers, groups). Keep spawns
at least 1.8 m from exits. Do not run `build_demo_rooms` / `build_isle_rooms`: they overwrite hand-tuned rooms.

## 5. Rules in code

Shared code never does 5e math. Ask the ruleset: `Rules.ruleset.check(unit, "str", dc)`,
`.attack_roll(...)`, `.defense(unit)`, `.on_zero_hp(unit, overflow)`, `.dialogue_event(ev, party)`...
The full interface with defaults is `scripts/rulesets/ruleset.gd`.

- **New rule for every system** → add a method with a neutral default to `ruleset.gd`, implement it in the
  rulesets that care (5e: `scripts/rulesets/dnd5e/ruleset.gd`; 5e table checks go in `RulesetDnd5e.validate`).
- **New option for data-driven systems** → read it from `system.json` in `scripts/rulesets/custom/ruleset.gd`,
  document it in `docs/system_format.md`, and add the field to its form section in
  `addons/psx_dialogue/system_sections/` (composed by `system_editor.gd`).
- **Optional rule** → a module: `scripts/modules/<id>/module.gd` extending `RuleModule`, switched on in
  `data/rules.json` `"modules"`, loaded only if `supports_module(id)`. Hook events are listed at the top of
  `autoload/rules.gd`; handlers get one Dictionary they may modify and may be async.

## 6. Rules of the road

- Explicit types for anything from a Dictionary: `var hp: int = d["hp"]` (`:=` on a Variant is a parse error).
- New saved state → `GameState.save_game` / `load_game` (or `Unit.to_save` / `from_save`) with a default;
  bump `SAVE_VERSION` and handle it in `GameState.migrate` if the format changes.
- New cross-file reference → a check in `scripts/data_validator.gd`.
- Editor tools run without autoloads: use `GameData.table("items")`, not `GameState` / `Rules`.
- Names in content come from the source material or the user's lists, never invented.
- Third-party content keeps its licence and credit (`credit` on the adventure, `data/assets.json` for assets).
