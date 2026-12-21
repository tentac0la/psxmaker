# Silk city: the concept look, built

The owner approved the concept renders in `drafts/silk_city/concept/` ("Keep the orange. I like it. Implement.").
This is what got built from them, how to walk it, and what is still missing.

## What was built

| Step | PR | What |
|---|---|---|
| 1. Building kit | #170 | `PSXBuilding` room node + `data/buildings.json` specs; `PSXDressing` (crest banner, drying silk, tiled patch, fruit); textures moved to `art/textures/silk_city/` and credited; `--shot room=<id> at=x,z zoom=N` |
| 2. Rings | #171 | All 21 `sc_*` rooms rebuilt through `tools/build_silk_city_rooms.gd`: kit buildings, per-ring dressing, interiors with kit back walls; `--silk-test` |
| 3. Life | #172 | `CrowdSpawn` ambient townsfolk (market, waterfront, gate queue, lanes, outskirts, palace) |
| 4. The Bat of the Walls | #173 | CLAUDE-DRAFT unit "Rook" (name generator, seed 1215), Wall Shape as ability + status data, draft dialogue, crests on the walls; `--name-gen` |
| 5. Review | this PR | Screenshots, fixes from them (fountain crowd, bigger oranges), this document |

**The building kit.** A `PSXBuilding` under a room's Geometry is assembled at load from the Kenney fantasy-town
pieces already in `art/models`: walls by family (plaster / wood / stone) per storey, windows above the ground
floor, a door piece, balcony rails, thatch / tile / flat / crowned roofs, an azulejo band, crest banners. The kit's
colours stay, **orange trim included**; a spec's `tint` paints over them and `light` brightens plaster. It has
collision with a walkable door gap (so the navmesh, exits and x-ray all work), and hides its upper storeys and
roof while the leader is inside. Specs: barraca, weaver_house, plaster_house, workshop, warehouse, shrine,
hall, lonja, civic, cathedral, palace, palace_wing, harbour_office, city_wall, tower, bell_tower, sea_wall,
interior_plaster / wood / stone / tiled.

**Tile richness rises toward the palace:** none outside the walls, crests at the gate, a band and a tiled
forecourt at the Exchange, full tile cladding and a tiled courtyard at the palace.

## How to walk it

- Play: `godot --path . -- --adventure silk_city` (starts at the merchant gate).
- One room: `godot --path . -- --adventure silk_city --room sc_market_square`.
- Screenshot a ring: `godot --rendering-driver opengl3 --path . -- --adventure silk_city --shot room=sc_palace at=0,2 zoom=24`.
- Check every exit and person is reachable, and the knight's war form: `godot --headless --path . --quit-after 90000 -- --adventure silk_city --silk-test`.
- Rebuild rooms (keeps any node you placed by hand, i.e. without the builder's `built` meta):
  `godot --headless --path . res://tools/build_silk_city_rooms.tscn -- sc_palace`.
- Restyle every building of a kind: edit its entry in `data/buildings.json` (no rebuild needed).

Ring order: west/east outskirts and the mulberry groves → merchant gate → market square (Silk Exchange,
town hall, cathedral) → weavers' streets → waterfront; palace courtyard off the square.

## Shots

Before (left) and after (right), 640x480 under Xvfb with `--rendering-driver opengl3`:

- Outskirts: ![](review/silk_look/outskirts_before_after.jpg)
- Merchant gate: ![](review/silk_look/gate_before_after.jpg)
- Weavers' streets: ![](review/silk_look/weavers_before_after.jpg)
- Market square and the Silk Exchange: ![](review/silk_look/exchange_before_after.jpg)
- Waterfront: ![](review/silk_look/waterfront_before_after.jpg)
- Palace courtyard: ![](review/silk_look/palace_before_after.jpg)
- Cathedral bell tower from the square: ![](review/silk_look/cathedral.jpg)
- Interiors: ![](review/silk_look/exchange_hall.jpg) ![](review/silk_look/palace_hall.jpg)

Compared with the concept renders: the weavers' lanes, the Exchange front and the palace courtyard read
closest (balconies, silk over the lane, crowned hall with crest banners, tile band and forecourt, tiled
courtyard). The gate reads right from inside the city but its arch is thin next to the concept's. The
outskirts barracas match; the wall on the horizon sits at the room's north edge, so the default camera only
catches it when you walk north. Fixed after the first shots: the fountain crowd clumped inside the
fountain (moved), the oranges were lost in the foliage (bigger), the palace's west inner gate wall covered the
exit to the square (gap added, #171), and market stalls were too small beside people (scaled 1.6x).

## Limits

- The game camera is closer and lower than the concept renders' wide orthographic view, so a screenshot shows
  one corner of a ring, not the whole ring at once.
- Kit cells stretch to each building's footprint, so window spacing varies between buildings.
- The concept's octagonal cathedral tower is a square crowned tower.
- Interiors keep their layouts; only their far walls are kit walls, and the tiled band shows in the Exchange,
  palace hall and consul chambers. The camera-facing sides stay low kerbs.
- Crowds are scenery: they don't talk, react, or get out of the party's way (they have no collision).
  No overheard-dialogue system existed, so none was wired in; lines would be the owner's to write.
- The Bat of the Walls: Wall Shape's war form applies +4 AC (14 → 18), +4 weapon damage (standing in for 1d8),
  temporary HP 2 × level and advantage on Strength saves. Not yet applied, recorded in the unit's `forms`
  block: Large size / bigger sprite, advantage on Strength checks, the fear aura, holding the line, the
  weak-point action and climbing. The war-form lines (`sc_bat_knight_war`) wait for crisis cutscenes that don't
  exist yet. Rook stands inside the gate's north wall in wright form.
- Owner edits: nodes you add as children *inside* a builder-made node (e.g. under a PSXBuilding) are not kept on
  rebuild; put hand-placed things directly under the room, Geometry, Units, Surfaces or Interactables.

## Verdict

The city now reads as a place rather than a set of boxes: plastered, tiled and crowned buildings with the
kit's orange trim, crests on every wall, silk over the lanes and people in the market, at the gate and on the
quay. Walking it, the rings are distinct, and the step up in tile and stone toward the palace is visible. It is
not yet as dense as the renders: the streets are wide (the layouts came from the city plan at 1 m scale),
the crowds are scattered and silent, and interiors changed least. "Alive" is fair for the market and the
waterfront; the outskirts and the west shrines are still quiet.

## Not yet built

- Overheard dialogue and crowd reactions (needs owner-written lines).
- War-form extras listed under Limits, a Large sprite for the war form, and crisis cutscenes using `sc_bat_knight_war`.
- The rumour/reputation hook and the "who is mapping the knight" quest skeleton from bat_knight.md (owner's to write).
- Octagonal bell tower; arcaded ground floor for the Exchange; denser street frontage between the big buildings.

## Choices I made

1. Buildings are a room node driven by JSON specs rather than kit pieces baked into the .tscn, so a spec edit restyles the city.
2. Kit cells stretch to fit each building's existing rectangle (cells = round(size / module)), so no layout, door or exit moved.
3. Tint multiplies the kit's colours, trim included (as the concept script did); plaster gets a 1.35 `light` to read white under the PS1 shader.
4. Cutaway hides everything above the ground floor while the leader is inside; behind-building visibility is left to the existing x-ray circle.
5. The cathedral's west tower is the 26 m landmark; the east one is 14 m.
6. Street props (stalls, carts) are scaled 1.6x to sit beside 1.6 m characters.
7. Sea wall is a low crowned parapet with gaps at the piers.
8. Crowds are scenery sprites with random catalogue looks, capped at 40 per room, not units.
9. Wall Shape is ability + status data; flat +4 damage stands in for 1d8.
10. The knight's name is the first draw of seed 1215 ("Rook").
11. The builder's owner-edit protection uses a `built` meta; rooms from before it were verified to hold no hand edits.
12. Review shots are 640x480 JPEGs, before/after side by side, about 1.3 MB in total.
