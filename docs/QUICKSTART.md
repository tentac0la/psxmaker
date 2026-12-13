# Quickstart: zero to a playable room

Godot 4.6.x, this folder open in the editor. Everything below uses the forms; the same files can be written by
hand (`docs/DEVELOPER.md`). More recipes: `docs/COOKBOOK.md`.

## 0. Start clean (optional)

- **Story › Adventures › New blank project content** makes a working starter: an adventure `starter`, a room
  `rooms/starter_room.tscn` with a Guard who talks and two Bandits, and the Guard's dialogue. Type a name in
  the box above the button first to call it something else. All text is `[PLACEHOLDER]`.
- To drop the bundled demo adventures: commit, then `godot --headless --path . -s tools/demo_content.gd`
  (lists them) and `... -- --apply` (removes them). `toolkit_manifest.json` says what is engine, library
  (5e tables, rule systems, art), demo and example.

## 1. First room

1. Scene › New Scene, root **Room** (or open `rooms/starter_room.tscn`). Save it as `rooms/<id>.tscn`.
2. **PSX Room** dock › Build: Floor, Wall, Pillar… Click in the 3D view to place; Textures tab to paint.
3. Build › **Spawn point** named `start` (where the party arrives).
4. Story › Adventures › New (or your starter) › *Where it starts*: pick the room and `start`.

## 2. First NPC with dialogue

1. Story › Dialogue › New `my_npc`. Write a line, add choices (each choice can set flags, give items,
   start a fight, open a shop).
2. PSX Room › Build › **Unit**, pick a `unit_id` (e.g. `guard`), Inspector: faction `neutral`,
   dialogue `my_npc`. Optional: *allegiance* (Story › Factions), *event* (Story › Events).

## 3. First fight

- Place units with faction `enemy`: they attack on sight. Or give neutral units the same **group** and end a
  dialogue line with *Start combat* on that group. Beating a room's enemies sets `<room id>_cleared`, which
  conditions and quest objectives can test.

## 4. Playtest

- Story › Adventures › **▶ Play it**, or **▶ Playtest** in the 3D toolbar (plays the open room), or F6.
- Check your data: run the game once and read the Output: `[data] 0 problem(s)`. Problems name the file and field.

## 5. Export

- **⇪ Export** in the 3D toolbar (or Project › Export) with the presets in `export_presets.cfg`
  (Windows, Linux, Android, Web). See COOKBOOK › *Playtest and export*.

## Next

Quests (Story › Quests), factions and shop prices, a world map, events: `docs/COOKBOOK.md`.
Worked examples are labelled EXAMPLE: `data/quests/example_quest.json`, `data/events/example_quest_event.json`,
`example_guild` in `data/factions.json`, `example_hit` in `data/animations.json`, `rooms/world_map_template.tscn`.
