# Aesthetic audit (December 2026)

Audit of every game screen and the editor against the stated direction: **N64 / Snowboard Kids feel** (Titan One,
chunky bevelled blue buttons, `ui/n64_theme.tres`), **PS2-style dark animated backdrop** (`shaders/ps2_bg.gdshader`),
**slightly translucent in-game menus**, **N64-pad touch layout** (`scripts/ui/touch_bar.gd`), **subtle hold-to-reveal
highlights**, a **BG3/GTA radial ability wheel** and a **Kingdom Hearts command menu**.

No code was changed in this run. Screenshots are in `docs/audit/` (game shots at the native 640x480 game
resolution; editor shots downscaled from 1600x900). Captured with Xvfb + `--rendering-driver opengl3` via the
existing `--shot` modes plus a temporary helper (deleted) for creators and the editor.

**How to read this.** Each finding is tagged:

- **[OBJ]** objective: clipping, overlap, unreadable contrast, inconsistency between screens, broken layout,
  leftover default Godot look where the theme should apply. These are worth fixing whatever the taste call.
- **[TASTE]** a suggestion toward the stated direction. The owner decides.

Sizes: **S** = under an hour, theme/constant tweak · **M** = a few hours, one script · **L** = a day+, several
screens or new art.

Not captured: credits (the screen is a CanvasLayer opened from the title; the helper only got a blank frame),
the `clash`/`ult` cinematic (timed out under Xvfb), and the 24XX/Ironsworn creators (the 5e/BRP/FitD/PbtA/FU/
Cairn/Lancer ones were). Sound was not audible in this environment; sound notes come from reading the code.

## Status after the first fix pass (December 2026)

The owner changed direction on two points after this audit: the menu font is now **Russo One** (OFL, a heavy
squared face in the spirit of the Mega Man Legends 64 start menu) instead of Titan One, and the menu backdrop
gains a **diagonally scrolling wordmark** plus a title-screen **parade** (heroes and creatures from
`data/sprites.json` walk on, use an ability or take a hit, and walk off; all set in `data/menu.json`,
`scripts/ui/menu_backdrop.gd`). Mentions of Titan One below describe the screens as they were audited.

Fixed in that pass (numbers refer to the top-15 list at the end):

| # | Fix | Where |
|---|-----|-------|
| 1 | Modals are near-opaque (95 %) over a dim; level-up dim raised | `UIKit.panel`, `level_up_dialog.gd` |
| 2 | Radial wheel uses the theme font | `ability_radial.gd` |
| 3 | One panel style (`UIKit.panel_style`, palette constants `NAVY/EDGE/GOLD/HELP`): pause, shop, level-up (gold = reward), command menu, HUD pills | `ui_kit.gd` and callers |
| 4 | Themed tabs, sliders, checkboxes (no more blue bar behind "Fullscreen"), item-list selection, disabled buttons keep the blue silhouette | `ui/n64_theme.tres` |
| 5 | Party name tags only in a fight or while the reveal key is held; tags that would overlap stack upward; tags hide under dialogue | `hud.gd` |
| 6 | Hint line shortened, right-aligned and clipped; hidden on touch, under dialogue and when paused | `hud.gd` |
| 7 | "Entered room_a." gone: a room shows its new `display_name` (Inspector) on arrival, or nothing. The creator's companion tools were already editor-only (the audit ran from the editor binary) | `room.gd`, `main.gd` |
| 8 | Touch pad: A = Skills while exploring, End turn in a fight; Next reads Leader outside fights; Dev only in editor / `--dev` | `touch_bar.gd` |
| 9 | Every ability has a game-icons.net icon (271 abilities across the 5e table, data systems and rulesets; Shove and Disengage too), so the wheel no longer shows two "SH" | `data/**/abilities.json`, shove/reactions modules |
| 12 | Status line and hover line stack (no overlap); status and turn order sit in small pills; the combat log has a backing and fades after 5 s | `hud.gd` |
| 14 | Title menu is a narrow 300 px column (long adventure/campaign names clip), so the parade shows either side | `title_screen.gd` |
| 15 (part) | Story editor: help text 12 px at 82 % (was 11 px at 65 %); empty form panes show a centred prompt | `story_base.gd`, `dialogue_editor.gd`, db/event/system editors |
| also | Dialogue: no small portrait when the speaker already stands on stage; "Continue ›" is a small corner pill | `dialogue_manager.gd` |
| also | FitD creator: "Skirmish **, Wreck *" instead of a dictionary dump | `fitd_creator.gd` |

Still open: 10 (type scale as theme variations), 11 (BRP/FitD creators in the shared frame), 13 (level-up
banner), the rest of 15 (grouping the 16 Story tabs; left alone while the forms work is in flight), item icons in
inventory/shop, party-tab stat grid, shop list fill, and the taste items.

---

## 1. Title — `audit/title.png`

Works: the Titan One logo in warm yellow is exactly the Snowboard Kids note; the blue bevelled buttons read well;
the PS2 backdrop (dark blue with vertical light streaks and stars) is present and moody.

- [OBJ] **Vertical crowding.** 11 rows stacked edge to edge at 640x480; *Quit* sits ~10 px from the bottom edge, and
  the two separator lines are the only grouping. Suggest: two columns (left: story/campaign pickers; right: Continue/
  Load/Settings/Credits/Quit), or collapse "Campaigns" behind a button. **M**
- [OBJ] **Disabled buttons look like a different widget** (flat grey, no bevel) and *Continue* appears twice with
  different widths (full-width vs. half). Suggest one disabled style in the theme (the blue button at 45 % alpha
  keeps the silhouette). **S**
- [TASTE] Full-width buttons feel more like a web form than a console menu. Snowboard Kids / PS2 menus use a
  narrow centred column of fat pills (≈ 260 px) with a selected item that grows/glows. **M**
- [TASTE] "[PLACEHOLDER] working title" under the logo: fine for now, but a small logo bounce/shine on idle
  would sell the N64 feel cheaply. **S**

## 2. Settings — `audit/settings.png`

- [OBJ] **The settings panel is drawn over the pause menu without dimming it**: "Settings / Quit to title / Quit to
  desktop" labels from the System tab bleed through the panel body (visible behind "Text speed"). Either hide the
  pause menu while settings are open or give the dialog an opaque body. **S**
- [OBJ] **"Fullscreen" is a full-width blue bar** with a checkbox, while the sliders above are label + slider. A
  checkbox should not look like a primary button. Use the same label-left / control-right grid. **S**
- [OBJ] Tab strip (General / Visuals & rules / Controls) uses the default Godot dark tab style with thin text,
  not the theme's blue. Same issue in the pause menu (see 6). **S** (theme `TabContainer`/`TabBar` styles)
- [TASTE] Sliders are stock Godot (thin grey rail, white knob). A chunky rail with a blue fill and a yellow knob
  would match the buttons. **S**

## 3. Character creators

5e `audit/cc_5e.png` · BRP `audit/cc_brp.png` · FitD `audit/cc_fitd.png` · PbtA `audit/cc_pbta.png` ·
FU `audit/cc_fate.png` · Cairn `audit/cc_cairn.png` · Lancer `audit/cc_lancer.png`

Works: the shared "portrait left, tabs right" layout (5e, PbtA, FU) is clear; the live sprite preview is charming.

- [OBJ] **Three different creator layouts.** 5e/PbtA/FU use portrait + tabs; BRP and FitD are a two-column wall of
  controls with no portrait, no tabs and no panel background (controls float on the backdrop). Players who
  switch systems in a campaign see three different products. Suggest: BRP/FitD adopt the same frame (portrait or
  emblem left, tabbed panel right). **L**
- [OBJ] **BRP header text overlaps/wraps badly**: "Profession points left 250  Personal points (INT x10) left 120"
  wraps mid-phrase at the top right; "Damage bonus computed in play" wraps under HP. **S**
- [OBJ] **Tiny −/+ buttons repeated 15–20 times** (BRP skills, FitD dots) are ~24 px at 640x480: below the 44 px
  touch minimum, and visually noisy. Suggest a single row widget: name · value pips · −/+ as one pill (or tap to
  cycle on touch). **M**
- [OBJ] FitD shows raw data: `Starting dots: ( "skirmish": 2.0, "wreck": 1.0 )` is a dictionary dump. Format as
  "Skirmish ●●, Wreck ●". **S**
- [OBJ] FU creator: the tab strip overflows (chevrons at top right) and the left column is cut off at the bottom
  ("Load companion..." half visible). PbtA creator has a stray vertical scrollbar between columns. **S**
- [OBJ] "Companion (editor only)" controls ship in the player-facing creator. Hide them unless running from the
  editor / `--dev`. **S**
- [OBJ] Body / Species pickers render `‹ Body A ›` as three separate widgets spread across the row, with the
  value floating far from its arrows. Use one compact spinner pill. **S**
- [TASTE] The empty right half of the 5e Identity tab (below Level 1 pick) is dead space; a class emblem or
  short flavour blurb would fill it. **M**
- [TASTE] "Before you begin:" checklist in red-orange (PbtA/FU) is useful; make it the same component in every
  creator, and turn the *Begin* button yellow when it becomes available. **S**

## 4. Exploration HUD

Island `audit/explore_island.png` · 5e room `audit/reveal.png` (and party HUD) · BRP `audit/explore_brp_horror.png` ·
PbtA neon `audit/explore_pbta_neon.png` · noir `audit/explore_noir_case.png` · Cairn `audit/explore_cairn_feast.png` ·
Lancer `audit/explore_lancer.png` · FitD `audit/explore_fitd_vampires.png` · world map `audit/worldmap.png`

Works: the diorama rooms look great at 640x480 with the dither; party portraits top-left with a yellow selection
frame are clean; exit labels ("→ Second floor") in blue are readable.

- [OBJ] **Overlapping name/HP labels** whenever the party bunches up: "Cleric 10/10:ard 8/8", "Ranger 12/12" over
  "Hero 12/12", "[PLACEHOLDER] Decker / Patch / Runner" stacked into each other. Suggest: show labels only for
  the hovered unit and enemies, or declutter vertically (stack with offset when screen rects collide). **M**
- [OBJ] **The bottom hint line is clipped** on the right at 640 wide ("...Esc menu · C party · I items" just fits;
  the combat variant "… Space: end turn | Q/E" is cut). It is also tiny (≈ 9 px) and low-contrast grey on dark.
  Suggest: shorter context hints, or show controls only in the pause menu / for the first minutes. **S**
- [OBJ] **"Entered room_a." / "Entered noir_apt_2b."** shows internal room ids to the player. Use the room's
  display name or drop the line. **S**
- [OBJ] The noir adventure shows the **command menu permanently open in exploration** (Attack / Items / Other,
  "Punch · Action 1.6 m") while the other adventures show only an "Abilities [R]" pill. Pick one behaviour. **S**
- [OBJ] The top-left status line "Explore | Leader: Hero" is plain white text with pipes, unlike every other
  piece of HUD (which is in panels or pills). **S**
- [TASTE] "Abilities [R]" pill bottom-left floats alone. A small N64-style button-prompt cluster (R = wheel,
  Alt = reveal) in one corner would feel more like a console HUD. **M**
- [TASTE] HP as "12/12" text over heads is very CRPG-debug; small segmented bars under the portrait (already
  there, green) could carry it and leave names for hover only. **M**

## 5. Reveal highlight — `audit/reveal.png`

- [OBJ] The reveal screenshot is almost indistinguishable from the normal HUD: the only change is a faint blue
  wash near the party. Names appear in the same style as always-on unit labels, so the reveal key adds little.
  Either make normal labels hover-only (see 4) so the reveal is the moment names appear, or give revealed objects
  a subtle rim/outline pulse. This matches the "subtle hold-to-reveal" direction better than more text. **M**

## 6. Pause menu: Party / Inventory / Journal — `audit/party.png`, `audit/inventory.png`, `audit/journal.png`

Works: the gold title + gold "Gold: 50", yellow section headers ("Hotbar", "Equipment") and blue dropdowns give a
clear hierarchy in the Party tab.

- [OBJ] **The panel is near-opaque charcoal with a thin grey border**, not the theme's translucent navy panel
  (`n64_theme` panel is `Color(0.02,0.04,0.14,0.8)` with a light-blue border, used by settings and dialogue). So
  the two most-used menus are the least on-direction. **S** (use the theme panel)
- [OBJ] **Tabs (Party/Inventory/Journal/System) are default Godot tabs.** **S**
- [OBJ] Party tab: dense wall of stats in one font size ("STR 16(+3) DEX 12(+1) … CHA 12(+1)" wraps with CHA on its
  own line). Put ability scores in a 6-cell grid. **M**
- [OBJ] Inventory list items are plain text rows with hairline separators and a grey selection bar, while Party uses
  blue pills: two list styles in one menu. Right pane is empty below the description; "Drop one" is a small pill
  far from the list. **M**
- [OBJ] Journal: "[PLACEHOLDER]" quest text and "none" are fine for now, but section labels, titles and body are
  all the same size; quest titles need to be a step larger. **S**
- [TASTE] Item icons are missing everywhere (inventory, shop, equipment dropdowns). `data/icons.json` exists;
  a 16x16 icon column would add a lot of PS1 charm. **L** (art)

## 7. Shop — `audit/shop.png`

- [OBJ] **Teal border** on the shop panel; settings uses light blue, pause menu grey, level-up gold. Four panel
  colours across five menus. **S**
- [OBJ] The "For sale" list is cut mid-row at the bottom (a half-visible line under "Studded Leather Armor") with
  large empty space below it; the scroll area should fill to the buttons. **S**
- [OBJ] *Buy* and *Sell* are disabled grey until something is selected, but nothing says so; there is no selection
  shown in the shot. Add a hint or select the first row by default. **S**
- [TASTE] Prices are inline ("Healing Potion 24g (x4)"). A right-aligned price column in gold would scan faster. **S**

## 8. Level-up — `audit/levelup.png`

- [OBJ] The dialog is a small box with a **gold border** over an un-dimmed pause menu, so Party content shows on
  all four sides and through the gaps. Dim the background. **S**
- [OBJ] Large empty area under two lines of content; Confirm / Not now sit in the middle-left rather than at the
  bottom. **S**
- [TASTE] This is the most "reward" moment in the game and it is a plain text box. A Snowboard-Kids-style
  banner (big "LEVEL UP!" slide-in, stat deltas ticking up, a jingle) is the obvious upgrade. **M**

## 9. Dialogue with portraits and a check — `audit/check.png`, `audit/explore_island.png`, `audit/camp.png`

Works: VN layout (big bust sprites left/right, box at the bottom, speaker name in gold) is right for the genre;
choices as blue pills match the theme; skill checks show DC and modifier clearly.

- [OBJ] **The dialogue box covers the bottom hint line**, which peeks out below it (garbled text visible under the
  box at y≈470). Hide the hint line during dialogue. **S**
- [OBJ] **Portrait in the box duplicates the bust sprite** above it (same character twice, once large, once small).
  Keep one. **S**
- [OBJ] Check choices show "[Persuasion DC 14] [PLACEHOLDER] Talk your way past. (Hero +3)" in one colour. Put
  the skill tag in a coloured chip (e.g. yellow for Persuasion), the text in white, the modifier right-aligned. **S**
- [OBJ] Narration boxes ("A storm, a wreck…", camp opening line) have a single "[Continue]" pill stretched across
  the full box width. A small blinking ▼ in the corner is the convention and leaves the box for text. **S**
- [TASTE] Bust sprites are upscaled 64-px LPC heads; at this size they look blurry-chunky next to the crisp UI.
  Either 2x nearest-neighbour exactly, or a painted portrait set later. **L** (art)

## 10. Party select / camp — `audit/partymenu.png`, `audit/camp.png`

Works: party select card grid is the most "console" screen in the game: big cards, portraits, clear selected
state (blue) vs. unselected (slate), one big *Set out* button.

- [OBJ] Every card says "Neutral" in the same weight as the name; approval should be a small coloured tag. **S**
- [OBJ] The header text "Who travels with you?" sits on the un-dimmed exploration HUD (HUD labels bleed through
  above it). **S**
- [TASTE] Camp scene: lovely firelit diorama; the crowd of 12 sprites with no name tags is fine for mood, but
  the camp needs an on-screen menu hint (Rest / Talk / Party) rather than relying on clicking. **M**

## 11. Spell prep — `audit/spells.png`

- [OBJ] Drawn straight over the game with no panel or dim (the title "Wizard - spells" overlaps HUD text). **S**
- [OBJ] Disabled row (Thunderwave) is grey-on-grey, hard to read. **S**
- Works: big checkbox pills are touch-friendly and on-theme.

## 12. Game over — `audit/gameover.png`

Works: dimmed background, big red Titan One title, three centred pills: closest to the target feel.
- [TASTE] The red title could use the same outline/drop shadow as the logo, and a slow fade-in. **S**

## 13. Combat: radial wheel — `audit/combat_radial.png`, `audit/combat_radial_1080.png`, `audit/touch_combat.png`

Works: the wheel geometry is good (slots, number keys, slot-level and charge badges, gold highlight on hover,
centre readout with name and cost).

- [OBJ] **Radial text uses the default Godot font** (`scripts/ui/ability_radial.gd`: `_font = ThemeDB.fallback_font`),
  so the wheel is the one place without Titan One. **S**
- [OBJ] **Two-letter placeholder icons** ("AT", "SF", "SH"…) and duplicates: on the fighter's wheel *Shortbow* and
  *Shove* are both "SH". Even before real icons, use icons from `data/icons.json` or distinct glyphs. **M**/**L**
- [OBJ] **The combat log shows through the wheel** (log lines are readable behind the top segments). Dim/blur the
  scene behind the wheel more, or hide the log while the wheel is open. **S**
- [OBJ] Top-left status line overlaps itself: "Move cost 0.0m / 9.0m left" is drawn on top of another line. **S**
- [TASTE] GTA/BG3 wheels slow time and darken the world; a stronger vignette + a short open/close scale animation
  (80–120 ms) would sell it. **S**

## 14. Combat: command menu — `audit/combat_command.png`

Works: the KH structure is there (Attack / Magic / Abilities / Items / Other with a gold selection bar and a
sub-list with key and slot hints, a description box above).

- [OBJ] The command menu uses **a different panel style again** (navy with a thin light border, square corners)
  and a different selected-row style (olive/gold bar) from every other list. **S**
- [OBJ] Initiative order (top right) is bare white text with a "›" cursor, no panel, overlapping the scene. **S**
- [OBJ] Combat log lines in the middle of the screen ("-- Combat! Initiative: Wizard 20, Archer 19…") wrap across
  the playfield and sit over units. Move the log into a fading strip at top or bottom. **M**
- [TASTE] KH command menus are tilted slightly, have a thick rounded frame and an animated cursor arrow; the
  current one reads as a flat list. **M**

## 15. Touch layout — `audit/touch_phone_land.png` (1600x720), `audit/touch_land.png` (1280x720), `audit/touch_phone_port.png` (720x1600), `audit/touch_combat.png`

Works: the N64-pad metaphor is clear: yellow C-button diamond, big blue A, green B, red Start, shoulder pills.

- [OBJ] **Labels do not match actions in exploration**: "A End turn" and "Next" are shown outside combat. Labels
  should change with mode (A = Interact/Confirm in explore). **S**
- [OBJ] **Portrait: the game view is a small 640x480 box at the top and ~70 % of the screen is buttons** on the
  backdrop, with large empty bands. Either scale the game to full width (it already is) and move the pad up
  directly under it, or offer a landscape-only lock on phones. **M**
- [OBJ] The in-game HUD hint line ("Click: move/talk/attack | 1-6…") is still shown in touch mode; it describes
  mouse/keyboard controls. **S**
- [OBJ] Grey utility pills (Journal / Shot / Save / Load / Dev) at the bottom use a grey style not in the theme,
  and "Dev" ships to players. **S**
- [TASTE] The C-diamond labels (Zoom+, Party, Bag, Zoom−) mix camera and menus; N64 used C for camera only.
  Consider C = camera (rotate/zoom) and put Party/Bag on the shoulder or Start menu. **S**
- [TASTE] Buttons are flat-filled circles; a 2-tone bevel (lighter top, darker rim) like the theme's buttons would
  tie the pad to the rest of the UI. **S**

## 16. World map template — `audit/worldmap.png`

- [OBJ] The world map is a walled green room with blue exit pads and "[PLACEHOLDER] Place A" labels; it reads as a
  test room, not a map. **(template, expected)** For release: a painted/textured map floor and node markers. **L**
- [OBJ] "Entered isle_beach. / Entered world_map_template." internal ids again (see 4). **S**

## 17. Editor: Story screen — `audit/ed_story_*.png` (all 16 tabs)

Works: the editor is consistent with Godot's own UI (correct for a tool); every tab follows list-left /
form-right with a yellow section header and grey help text; Problems panels are a nice touch.

- [OBJ] **16 tabs in one strip** overflow behind chevrons on a 1600-wide window (Shops, Factions, Classes,
  Animations, Statuses are off-screen). Group them: *Story* (Dialogue, Cutscenes, Events, Quests, Flag quests),
  *World* (Adventures, Campaigns, Factions, Shops), *Rules* (Systems, Classes, Abilities, Statuses, Units, Items,
  Animations), as a two-level tab or a left rail. **M**
- [OBJ] **Empty right pane on open** ("Pick an entry on the left, or make one.") is ~75 % of the screen of dead
  grey with 11-px text in the corner. Center a larger empty-state with the help text and a New button. **S**
- [OBJ] Help text is 11 px light grey on dark grey (low contrast, ~3:1) in every tab and in the PSX Room dock.
  Bump to the editor's normal size and a lighter grey. **S**
- [OBJ] Folder labels are truncated with "…" ("A Feast for Flies (Cairn) (…", "Occult noir (CC boilerpla…") because the
  list column is fixed-width. Make the split draggable or wrap. **S**
- [TASTE] A tiny N64-blue accent (tab underline or header colour) would brand the Story screen without fighting
  Godot's theme.

## 18. Editor: PSX Room dock — `audit/ed_room_build.png`, `_props`, `_paint`, `_import`

- [OBJ] The dock shares the bottom-right slot under the Inspector and only gets ~400 px height; Import's form
  scrolls immediately and the Build tab's tips are cut off at the bottom. **S** (default to its own dock slot)
- [OBJ] Paint tab thumbnails have truncated names ("lpc_castle_castle_ou…") and only two per row. Show names on
  hover, three-four per row. **S**
- [OBJ] In the 3D viewport, in-world debug labels ("mud", "Bandit", "Merchant (hold) [talk]") render at huge
  sizes up close and dominate the view. Scale them with distance or cap their pixel size. **S**

---

## Cross-cutting themes

**Typography.** One font family (Titan One) is good, but sizes are ad hoc: the theme default is 13 px and code
overrides use 10, 11, 12, 13, 15, 16, 22 and 40 (`font_size` overrides across `scripts/`). Proposal: a 5-step
scale in the theme as type variations: *Caption 10*, *Body 13*, *Subhead 16* (yellow), *Title 22*, *Display 40*;
replace numeric overrides with `theme_type_variation`. The radial wheel must use the theme font. **[OBJ] M**

**Colour palette.** The theme defines blue buttons (`#2147BF` / hover `#386BF2`, yellow focus border) and a navy
translucent panel, but screens use at least five panel treatments (navy+light-blue, charcoal+grey, teal, gold,
none) and ~170 hard-coded `Color(...)`/hex literals in `scripts/`. Proposal: one palette in the theme
(navy panel, blue action, yellow accent/selection, green good, red danger, slate disabled) and panels via a
single `PanelContainer` style; gold border reserved for rewards (level-up, loot). **[OBJ] M**

**Spacing grid.** Margins vary (panels hug the screen edge in pause/shop, 40 px in settings, 0 in creators). At
640x480 an 8-px grid with 16-px outer margin and 8-px gaps would cover everything. **[OBJ] S–M**

**Overlays and dimming.** Settings, level-up, spell prep and party select open over un-dimmed UI and bleed
through. One `UiKit.modal()` helper that adds a 50 % black dim (and pauses HUD) fixes all four. **[OBJ] S**

**Translucency.** The direction asks for slightly translucent in-game menus; currently dialogue and settings are,
pause/shop are not, creators have no panel at all. Use the theme's 0.8 alpha navy everywhere in-game, opaque
only in the creator. **[TASTE] S**

**Iconography.** Almost none: two-letter circles on the wheel, no item icons, text-only touch buttons (except the
eye). Even a 30-icon 16x16 set (abilities by type, item slots, conditions) would lift every screen. **[TASTE] L**

**Motion / feedback.** Most UI appears instantly. Cheap wins: 100 ms scale-in on panels and the wheel, a bounce
on button press, selection cursor bob in the command menu, damage numbers popping. **[TASTE] M**

**Sound.** Not audible here; code has an "Interface sounds" volume. Make sure every theme button, tab switch,
wheel hover and command-menu move has a click/blip (N64 menus are very "bleepy"), with a distinct confirm and
cancel. **[TASTE] M**

**Player-facing debug text.** "Entered room_a.", "[PLACEHOLDER]", "Companion (editor only)", "Dev" button,
raw dict dumps in the FitD creator, mouse hints in touch mode. **[OBJ] S each**

---

## Top 15 (ranked by impact ÷ effort)

1. **[OBJ] S** Dim the background for every modal (settings, level-up, spell prep, party select): stops bleed-through on 4 screens.
2. **[OBJ] S** Radial wheel uses the theme font instead of `ThemeDB.fallback_font`.
3. **[OBJ] S** One panel style: pause menu, shop, command menu, level-up use the theme's translucent navy panel (gold border only for rewards).
4. **[OBJ] S** Theme the `TabContainer`/`TabBar` (pause, settings, creators) so tabs stop looking like stock Godot.
5. **[OBJ] M** Fix overlapping unit name/HP labels (hover-only for party, or collision offset); makes the reveal key meaningful.
6. **[OBJ] S** Hide the bottom hint line during dialogue/menus and in touch mode; shorten it so it never clips.
7. **[OBJ] S** Stop showing internal ids ("Entered room_a.") and dev-only controls (Companion fields, Dev button) to players.
8. **[OBJ] S** Touch pad labels follow the mode (A = Interact in explore; hide Next/End turn outside combat).
9. **[OBJ] M** Distinct ability icons on the wheel (no duplicate "SH"), from `data/icons.json`.
10. **[OBJ] M** Type scale as theme variations (10/13/16/22/40), replacing ad-hoc `font_size` overrides.
11. **[OBJ] L** Bring BRP and FitD creators into the shared portrait + tabs frame; format FitD dot dumps.
12. **[OBJ] S** Fix the combat status-line overlap ("Move cost…") and move the combat log off the playfield.
13. **[TASTE] M** Level-up as a celebratory banner (slide-in, stat tick-up, jingle).
14. **[TASTE] M** Title menu as a narrow centred pill column with an animated selection, not full-width rows.
15. **[OBJ] M** Story editor: group the 16 tabs, give empty states a centred prompt, raise help-text contrast.
