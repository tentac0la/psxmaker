# How do I…?

Short recipes for common changes. Each one names the file or form to use. After any change, run the game
once (or `godot --headless --path . --quit-after 300`) and look for `[data] 0 problem(s)`: if something is
wrong, that line's warnings name the file and field. More background: `docs/DEVELOPER.md`.

## Characters and monsters

**Change a monster's HP, damage or loot.** 5e monsters: `data/units.json` (e.g. `"bandit"`: `hp`, `ac`,
`abilities`, `loot`). Other systems: `data/systems/<system>/units.json`. Damage lives on the ability in the
matching `abilities.json` (`"damage": "1d6"`).

**Add a new monster.** Copy an existing entry in the same `units.json`, give it a new id (other systems:
start it with the system's prefix, e.g. `cairn_`), then place it in a room with the PSX Room dock (Build › Unit).

**Give a character a different look.** Edit its `appearance` (LPC layers and colours) in its `units.json`
entry, or point `sprite` at an entry in `data/sprites.json` for a creature sheet. The dialogue portrait
comes from the same look.

**Add a companion to an adventure.** Story › Adventures › your adventure › Companions (joins at the start)
or Roster (waits at camp). Companions need their own `abilities` and `hp` in their unit entry.

**The database tabs: Story › Units, Items, Statuses, Shops, Classes, Animations.** Each has a source picker
(5e, or a data system that has that file), a search box and a form that saves to the file the entry came from.
**New** makes an empty entry (a system's ids get its prefix), **Copy** duplicates the selected one. Numbers have a
tick box: unticked = not in the file (the game's default). Lists of ids (abilities, passives) take
comma-separated ids, ▾ adds one; loot and shop stock are rows of item + number. Anything the form has no widget
for is under *Other fields* as JSON, kept as it is unless you edit it. Units link to Story › Abilities (▾ per
ability) and, for a system, to Story › Systems. Faction, group and dialogue belong to the placed unit (PSX Room ›
Unit › Inspector), not to the database entry. Classes edits 5e `data/classes.json`; a data system's classes stay
in Story › Systems.

**A hit animation.** Story › Animations › New: a `sheet` (a PNG flipbook, `frames` across; `frame` [w, h] for a
grid) or a `sprite` from `data/sprites.json`, `fps`, `scale`, a screen `flash` colour, camera `shake`, and `sfx`
played on frame `sfx_frame`; ▶ Preview plays it. Then Story › Abilities › *Hit animation* (writes
`"animation": "<id>"` on the ability): it plays on the target whenever that ability hits.

## Items, shops, money

**Change a price or add stock.** Story › Items (price) and Story › Shops (stock, sell ratio), or by hand: `price` on the item in `data/items.json` (or the system's
`items.json`). Stock: `data/shops.json` (`-1` = unlimited); `sell_ratio` is what the shop pays back.

**Make a new item.** Copy an entry in `items.json`, new id, set `slot` (weapon, armor, accessory...) and
its numbers. Give it to the player in a shop, as `loot`, or from dialogue with `"give": {"id": 1}`.

**Starting gold or gear.** Story › Adventures › Gold / Inventory.

## Rooms

**Move a wall or prop, add a chest or a door.** Open the room in Godot and use the PSX Room dock (Build,
Props, Textures). If a "Generated room" warning appears when you open it, the room is made by a script in
`tools/` instead: edit that script (look for the room's `_begin("<room id>")` function, change the
`_block`/`_prop`/`_unit` line's position or size) and run it:
`godot --headless --path . res://tools/<script>.tscn -- <room id>`.

**Connect two rooms.** PSX Room dock › Build › Exit, pick the target room and its spawn point. Keep spawn
points at least 1.8 m from exits or the party bounces straight back.

**Change a room's music.** Story › Adventures › Music › Per room.

## Dialogue and story

**Edit what someone says.** Story › Dialogue, find the conversation (folders are per adventure), click
the line. Who says what is set on the character in the room (select the unit, Inspector › dialogue).

**Add a skill check to a choice.** In the choice, set Check: the skill (5e `persuasion`; other systems
use their own stat or skill ids), a DC, and which lines success / failure go to.

**Make something happen once.** Set a flag in the line (`set: {"door_open": true}`) and hide the choice
or line later with a condition (`if: "!door_open"`). Conditions: `flag`, `!flag`, `a and b`, `a or b`,
`gold >= 50`, `has_<item id>`. Unlock something after a fight with `<room id>_cleared`.

**A speech when you walk into a room.** Make a cutscene (Story › Cutscenes) whose steps `say` a dialogue,
and put a Cutscene marker at the room's arrival spot (PSX Room dock › Build › Cutscene).

**Start a fight from dialogue.** Event `start_combat` with the enemies' `group` (set on each unit in the
room). `leave` makes a group walk away instead.

## Events (RPG Maker-style)

**Make an event.** Story › Events › New. An event is a list of commands that runs top to bottom and saves to
`data/events/<id>.json`. *Runs*: when clicked (a unit or object), on entering (a room's list or an EventTrigger
marker) or when its condition holds (a room's list). *Only if* is a condition; *Only once* never runs it again
(flag `event_done_<id>`). **+ Add command** offers: show dialogue (an existing conversation) or one line of
text, choice (each option has its own indented commands and an optional `if`), if / else, set or add to a flag,
give / take an item, give gold, heal party, start combat with a group, play a cutscene, play a sound, change
music, travel to a room and spawn, wait, fade out / in, end adventure. ↑ ↓ reorder, ✕ removes.

**Hook it up.** Select a unit or object in the room › Inspector › `event` (it runs instead of the dialogue
while its *Only if* holds). Or add an **EventTrigger** node (Add Child Node › EventTrigger; walk into the circle).
Or select the room's root node › Inspector › `events` for on-entering and condition events.

**Try it.** *Test in room* picks a room and spawn; **▶ Run event** plays the game straight into it and runs the
event; ▶ on a command runs it from there (from that command's top-level step). In code / tests:
`main.events.run("<id>")`; `godot --headless --path . -- --event-test`.

## Rules

**Tweak a data-driven system** (everything but 5e). Story › Systems, pick it: dice, difficulty, harm,
classes, creator steps. ▶ Test in game tries it. Reference: `docs/system_format.md`.

**Tweak 5e.** Numbers live in data (`classes.json`, `abilities.json`, `feats.json`); the dice maths is in
`scripts/rulesets/dnd5e/ruleset.gd`. Optional rules (shove, stealth, terrain...) switch on and off in
`data/rules.json` › `modules`.

## Sound, music, art

**Swap a sound effect.** Put the file in `audio/sfx/`, point the id at it in `data/audio.json` › `sfx`
(ids like `hit`, `door`, `blip`), and credit it in `data/assets.json` › `packs`.

**Add or change music.** File in `audio/music/`, entry in `data/audio.json` › `music`, then pick it in
Story › Adventures › Music (▶ previews it). Credit in `data/assets.json`.

**Change an adventure's sounds for key moments.** Story › Adventures › Sounds: one dropdown per moment
(▶ plays it): `combat_start` (initiative), `combat_end` (victory), `defeat`, `level_up`, `turn_start` (a party
member's turn), `spotted`, `door`, `chest`, `menu` (button press). It writes `adventures.json` › `"sfx": {"door":
"crash"}`; slots left out use the game's default (`orchestra_hit_minor` / `orchestra_hit_major` for battle start /
victory, silent for defeat and turn start, the old sound for the rest). In code: `Audio.slot("door")`.

**Title music.** `data/audio.json` › `"menu_shuffle": true` makes the title and creator screens play a random
music track, then another when it ends (never the same twice running). Only tracks whose file is credited in a
`data/assets.json` pack take part. `false` plays `explore` on a loop.

**Import art or sound packs.** PSX Room dock › Import tab: it copies the files and records the credit.

**Change the menu look.** Fonts, button and panel styles: `ui/n64_theme.tres` (open it in Godot's theme
editor). The animated menu background: `shaders/ps2_bg.gdshader`. Phone buttons: `scripts/ui/touch_bar.gd`.

## Abilities: icons, sounds, projectiles

All of these are optional fields on the ability in `data/abilities.json` (5e) or
`data/systems/<system>/abilities.json`; leave a field out and the ability looks and sounds as before.

**The form: Story › Abilities.** Pick 5e or a system at the top left, then an ability. Edit its name,
description, range, damage, animation, icon (… picks a PNG, the thumbnail shows it), sounds (▶ plays one) and
projectile (sprite, speed, arc, scale). It saves to the file the ability came from. In Story › Systems, the
abilities table's **Edit in Story › Abilities ▾** opens one of that system's abilities there.

**Give an ability an icon.** `"icon": "res://art/icons/fire_bolt.png"` (any PNG in the project; an icon-sheet ref
`"sheet:name"` from `data/icons.json` also works). The ability menus show it; without one they draw a disc with
the ability's initials.

**Give an ability its own sound.** `"sfx": "<id>"` plays when it is used, instead of the animation's swing /
cast / shoot sound. `"hit_sfx": "<id>"` plays when it hits (or heals) instead of `hit`; a critical still plays
`crit`. Ids are the keys of `data/audio.json` › `sfx` (add the file there first, see below).

**Make an ability throw something.** `"projectile": {"sprite": "res://art/fx/arrow.png", "speed": 14, "arc": 1.5,
"scale": 1}`. `sprite` is a PNG or a `data/sprites.json` id (its first frame); `speed` in metres per second
(default 12), `arc` how high it climbs in metres (0 = straight), `scale` its size (1 = 0.02 m per pixel). The
hit is rolled when it lands. The animation the user plays is still `"anim"` (`slash`, `thrust`, `shoot`, `spellcast`).

The data check names any icon, sprite or sound id that doesn't resolve.

**Pick a system's ability menu.** Three looks for choosing an ability in a fight:
- *(not set)*: the small six-slot wheel in the lower left (keys 1-6).
- `"radial"`: a big see-through wheel in the middle of the screen, one slice per ability with its icon (or a
  coloured disc with its initials); the slice under the pointer shows its name, cost and description, or why it
  can't be used. Open it with **R** (gamepad: right stick click) or the button in the lower left; pick with the
  mouse, a tap, the stick + A, arrows + Enter or 1-9; Esc / right click / B closes it.
- `"command"`: a command menu in the lower left: Attack, Magic, Abilities (or each ability's `"group"`), Items,
  Other (End turn). Up/Down move, Right/Enter open a list or use the ability, Left/Backspace go back (D-pad the same).

Data systems: Story › Systems › Meta › *ability menu* (writes `"ui": {"ability_menu": "radial"}` in
`system.json`). 5e: `"ability_menu": "radial"` in `data/rules.json`. Try one without changing data:
`godot --path . -- --shot combat --ability-menu command` (or add `--ability-menu <style>` to any run).

**Group abilities in the command menu.** `"group": "Songs"` on the ability (Story › Abilities › Menu group).

## Playtest and export

**Play the room you're building.** Open the room, then **▶ Playtest this room** in the 3D view's toolbar (or
Alt+F6). The game starts straight in that room with the adventure that lists it in Story › Adventures › Rooms,
a default party, no title screen, creator or intro card. If several adventures list the room, or it has several
spawn points, a small window asks which. Same from a terminal:
`godot --path . -- --adventure <id> --room <room> --spawn <spawn>`.

**Export the game.** **⇪ Export** beside it: pick a preset (Web, Android, Windows Desktop, Linux from
`export_presets.cfg`) and press Export. It needs Godot's export templates once (Editor › Manage Export
Templates › Download). Builds land in `build/<preset>/` (`build/web/index.html`, `build/android/<game>.apk`,
`build/windows_desktop/<game>.exe`, `build/linux/<game>.x86_64`); `build/` is not committed. Android also needs
the Android SDK and a keystore set in Editor Settings (never commit a keystore). **Export test build starting in
this room** makes a build that skips the title and starts in the open room (it adds `test_start.json` to that
build only). From a terminal: `godot --headless --path . --export-release "Web" build/web/index.html`.

### What each Test / Run button launches

Each button runs `scenes/main.tscn` with these user args (the console prints them as `[playtest] ...`). The
Cutscenes, Dialogue and Events buttons find the **owning adventure** with `PlaytestLaunch`
(`addons/psx_dialogue/playtest_launch.gd`): rooms whose scene names the id (a cutscene trigger, a talk prop,
a unit's dialogue, an event), rooms placing a unit whose `units.json` "dialogue" is the id, adventures.json
entries naming it, then an adventure id prefix (`24xx_derelict_beacon` → `24xx_derelict`). A room that no
adventure lists is the 5e demo (no `--adventure`). When several adventures match you get a small picker.

| Button | Command |
|---|---|
| Story › Cutscenes **▶ Test** | `-- [--adventure A] [--room R --spawn S] --cutscene <id>` |
| Story › Dialogue **▶ Test** | `-- [--adventure A] [--room R --spawn S] --talk <id>` (`--dialogue <id>` works too) |
| Story › Events **Run from here** | `-- [--adventure A] --room <test room> --spawn <test spawn> --event <id> --event-from <n>`; with no test room picked, the owning room as above |
| Story › Systems **▶ Test in game** | `-- --adventure <picked adventure> --system <system id>` |
| Story › Adventures **▶ Play** | `-- --adventure <id>` |
| PSX Room **▶ Playtest this room** (Alt+F6) | `-- [--adventure A] --room <open room> --spawn <picked spawn>` (picker when several adventures or spawns) |

The adventure brings its ruleset, system, party, level and items; `--cutscene`, `--talk` and `--event` skip
its intro card.

## Checking your work

**The data check** runs at every start: `[data] 0 problem(s)` means every id, file and reference resolves.
**Play it**: the title screen's adventure list, or `godot --path . -- --adventure <id>`.
**Screenshots**: F12 in game. **Full tests** (smoke, per-adventure): see `docs/DEVELOPER.md` §1.
