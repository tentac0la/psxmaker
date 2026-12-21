# psxmaker: notes for Claude sessions

PS1-style tactical RPG (BG3/5e rules, visual-novel layer) in **Godot 4.6.2, GDScript**. Read `README.md` for the full system list.
The owner's world (nations, factions, Seda's main quest) is in `docs/WORLD.md`: keep generated content consistent with it.

## Ground rules
- **Claude authors no content.** Names, places, story, dialogue, descriptions, flavour text, cultures, plot and quest skeletons, line banks, example entries and art come either from an openly licensed source (CC0 / CC BY / CC BY-SA / OFL, verified on the source's page and credited in `data/assets.json` or the adventure's `credit`) and are then combined procedurally, or are left as `[PLACEHOLDER]` for the owner to write. Code, data structure (field names, empty tables, slots) and documentation are fine. List every unspecified decision under "Choices I made" in the PR body.
- **Data first.** Content lives in `data/*.json` and `rooms/*.tscn`. Prefer a JSON field over new code.
- **Game-system rules go through the ruleset** (`Rules.ruleset`, `scripts/rulesets/`; editor tools: `Ruleset.active()`). Don't hard-code 5e math (d20, AC, saves, proficiency, skills) in shared code; add a `Ruleset` method and implement it in `scripts/rulesets/dnd5e/ruleset.gd`. 5e table checks go in `RulesetDnd5e.validate`.
- **Optional rules are modules** in `scripts/modules/<id>/module.gd` (extend `RuleModule`), switched on in `data/rules.json`, and load only if the active ruleset's `supports_module(id)` says so. Hook events are documented at the top of `autoload/rules.gd`.
- **Never hand-edit `rooms/*.tscn` for layout**; rooms are built in the editor (PSX Room dock). `tools/build_demo_rooms.tscn` regenerates the three demo rooms and overwrites them (rooms/camp.tscn only if missing; `-- camp` rebuilds just the camp). The long-rest set is rooms/camp.tscn (scripts/camp_scene.gd: seat_N spawns, Fire* lights).
- GDScript: write explicit types when a value comes from a Dictionary or untyped var (`var x: int = d["x"]`); `:=` on Variant is a parse error here.
- New persistent state must be added to `GameState.save_game`/`load_game` (or `Unit.to_save`/`from_save`) with a default, and to `GameState.migrate` if the format changes (`SAVE_VERSION`).
- New cross-file references need a check in `scripts/data_validator.gd`.
- Editor tools (`addons/`, `tools/asset_importer.gd`) run without the game's autoloads: read data with `GameData.table("items")`, not `GameState`/`Rules`.
- Asset import is GDScript (`tools/asset_importer.gd`, used by the PSX Room panel's Import tab). `tools/lpc_compose.py` and `tools/lpc_layers.py` are dev-only (they need the LPC generator repo).
- Editor self-tests: `godot --headless --editor --path . -- --psx-plugin-selftest` (room panel, then delete rooms/selftest_room.tscn) and `-- --psx-dialogue-selftest`.

## Verify every change
```
godot --headless --import --path .
godot --headless --path . --quit-after 300                 # title boot + data validator: expect "[data] 0 problem(s)"
godot --headless --path . --quit-after 90000 -- --smoke    # full playthrough; all 29 "[P1] ... PASS", then "[smoke] DONE"
```
Run the smoke test 3+ times after AI or balance changes (dice). Adventure: `-- --adventure island --isle-test clan` (also dryad, peace; ends with "[isle] RESULT"). Class changes: also run it per class with `-- --smoke --player-class <id>`. Screenshots: `godot --path . -- --shot <mode>` (needs a display; see README).
