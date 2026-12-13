# Changelog

Changes that matter to people making content with the toolkit: data formats, new fields, new editor tabs,
things that need a step from you. Engine-internal fixes belong in the commit log, not here.

## Entry policy

- One entry per merged PR that changes what a content file may contain, how the editors behave, or the save
  format. Newest first, under **Unreleased** until a version is tagged.
- Say what changed and what a content author has to do (usually nothing: old files load and are upgraded).
- **Data format changes** (`scripts/data_formats.gd`): bump `CURRENT[<kind>]`, add the upgrade step in
  `_step()`, and write an entry headed `Format: <kind> N -> N+1` that describes the change. Never remove a
  step: content made with any older toolkit must still load.
- **Save format changes**: bump `GameState.SAVE_VERSION`, add a `GameState.migrate` step, and note it here.
- Mark removals and renames **Breaking** and say how to update content by hand if the upgrade can't.

## Unreleased

- **Format: all data files 0 -> 1.** Every top-level data file carries its format number: id tables
  (`adventures.json`, `units.json`, items, abilities, statuses, shops, campaigns, quests, factions, classes,
  animations, and a system's units/items/abilities/statuses) as `"_format": 1`; dialogue, events, cutscenes and
  `data/quests/<id>.json` as `"format": 1`. Files without one load as format 0 and are upgraded on load;
  Story › Adventures › **Upgrade data files** (or `godot --headless --path . -s tools/upgrade_data.gd`) writes it.
- **Toolkit vs demos**: `toolkit_manifest.json` lists engine, library, demo and example content;
  `tools/demo_content.gd` lists or removes the demos. Story › Adventures › **New blank project content** makes a
  minimal adventure (`tools/new_project.tscn`). New `docs/QUICKSTART.md`.
- **World map template** (#102): `WorldMapNode` marker, `tools/build_world_map_template.gd`, adventure `world_map`,
  room id `@world_map` in exits and travel.
- **Factions** (#101): `data/factions.json`, `allegiance` on units and placed units, `faction_<id>` affinity
  flags, shop `faction` and `prices`, `rules.json` `prices` and `factions`.
- **Staged quests** (#100): `data/quests/<id>.json`, Story › Quests, event commands quest_start / advance /
  complete / fail. Save format 6 (`quest_log`). The older flag quests moved to Story › Flag quests.
