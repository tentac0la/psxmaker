# Silk city sample (draft pack)

A quick, light sample of the round coastal silk city planned on the "Round coastal city plan" whiteboard. Everything here is plain data outside the game's `data/` folder, so nothing loads until you merge it.

## Find and replace the drafted content

Claude wrote every line of dialogue, every name not listed below and every description in this pack. All of it is tagged **`CLAUDE-DRAFT`**:

- each dialogue file and each dialogue node has `"draft": "CLAUDE-DRAFT"`;
- each unit, faction, item, shop, quest and the adventure entry has `"draft": "CLAUDE-DRAFT"`, or says it in `_doc`.

`grep -rl CLAUDE-DRAFT drafts/ data/` lists every file still holding drafted text. When you rewrite a line, delete its `draft` field so it drops off the list.

The family and character names (Karra, Stonghmark, Stann, Teakmood, Longhhope, Stongraver, Myrtield, Gridgezeen, Tebrow, Woodfor, Iteakriven, Rood, Gridge, Hill, Stone, Mount) come from the project's name generator, which is trained on the CC BY 4.0 Ironsworn name list (seeds 4242 and 4243). Serena LaGuerra is the owner's.

## What's here

| File | Contents |
|---|---|
| `units.json` | 19 people: LaGuerra (Knight stat block), the five family heads, Mount, four clergy, three merchants, three philosophers, a gate clerk and a gate guard. LPC appearances; stat blocks copied from the SRD units already in `data/units.json`. |
| `factions.json` | The palace, the Church of Light, the outer shrines, and the five houses. |
| `dialogue/` | One file per person, ids match the units (`sc_*`). |
| `quests/` | `sc_q_debts` (The Patient House: buy debts for Longhhope, or take the notes to LaGuerra) and `sc_q_heresy` (Worms in the Cheese: the archpriest and Mount). |
| `shops.json` | House Stann's vestments and Woodfor's no-questions goods. |
| `items.json` | `bag_of_holding`, which the gate clerk's dialogue checks for. |
| `adventure.json` | The `silk_city` adventure entry. It names rooms that don't exist yet. |

## Merging

```
python3 tools/merge_silk_city_draft.py              # everything but the adventure entry
python3 tools/merge_silk_city_draft.py --adventure  # add the adventure once its rooms exist
godot --headless --path . --quit-after 300          # expect "[data] 0 problem(s)"
```

Merged without the adventure entry, the pack validates with 0 problems (checked 2026-12-15).

## Rooms to build (PSX Room dock, 1 unit = 1 m)

Measurements follow the whiteboard. Each room's spawn names and people are listed so you can place UnitSpawns with the matching unit id and dialogue.

| Room id | Size | Contents | People (unit id, also dialogue id) |
|---|---|---|---|
| `sc_merchant_gate` | 80 × 52 | Road with foot lane (north) and wagon lane (south), gate towers, detection arch, intake office, staging yard with 8 cart bays, scales, trough; side lane to the search compound (3 inspection bays, clerk office, seizure lockup, holding pen). Exits: market square (east). Spawn `start` on the foot lane outside the gate. | `sc_gate_clerk` at the arch, `sc_gate_guard` ×2 at the towers |
| `sc_market_square` | 80 × 60 | Square 56 × 33 with fountain, stall pitches and pillory; Silk Exchange front (north-west), town hall and courthouse (north-east), Light cathedral front (south), shop-houses west and east. Exits: gate (west), Silk Exchange (north-west door), palace (east), outskirts (south-east lane). | `sc_stann` and `sc_rood` at stalls, `sc_iteakriven` by the shop-houses, `sc_gridge`, `sc_hill` and `sc_stone` near the fountain, `sc_stongraver` on the cathedral steps |
| `sc_silk_exchange` | 78 × 26 | Trading hall 36 × 26 with 8 spiral pillars in two rows, silk racks, trading tables, enchantment assay table, vestment alcoves, consul's desk; corner tower with stair and debtors' cell; consulate chamber and ledger vault; orange-tree courtyard. | `sc_teakmood` at the consul's desk, `sc_karra` and `sc_stonghmark` at the tables, `sc_longhhope` by the vault |
| `sc_outskirts_east` | ~120 × 80 | Tannery and slaughterhouse sharing a yard, cocoon reeling house with vats, fish market and jetty, mulberry groves and silkworm sheds to the north. | `sc_mount` at the vats, `sc_woodfor` at the jetty |
| `sc_outskirts_west` | ~100 × 80 | Lesser shrines of other domains, orphanage, cottages. | `sc_myrtield` (war shrine), `sc_gridgezeen` (trickery shrine), `sc_tebrow` (death shrine, by the orphanage) |
| `sc_palace` | 50 × 50 courtyard | Inner gate, courtyard, hall. | `sc_laguerra` in the hall |

The spiral pillars can be Kenney castle columns until there's a twisted-column model; the Silk Exchange interior plan on the whiteboard has their positions.
