# The Cellar: "Shemshime's Pontypool Loop"

The owner's one-shot. "Shemshime's Pontypool Loop" combines the locked-room nursery-rhyme curse of
Shemshime's Bedtime Rhyme with the linguistic horror of Pontypool. Its baked-in solution: dissociate the
rhyme's words from their meaning, and Shemshime is powerless.

**Status: playable end to end, but the rhyme is not written yet.** The verses and trigger words in
`data/cellar_rhyme.json` are empty placeholders on purpose (the owner writes them). Until they are filled,
nothing infects anyone: the story, checks, plans and endings all play, but the curse has no words to spread.

## How to play

Title screen → **New: The Cellar** (no character creator; Lu'un is pregenerated), or
`godot --path . -- --adventure cellar`.

- **Loop 1.** Gloria shows Lu'un down (her choices are the owner's: answer kindly, or notice the bar).
  Talk to Martha, Gail and Tomas; the sending stone on the table by Gail is the Mentor's line; Lu'un's
  notebook is on the small table in the west corner, far from the stone.
  - Ask about Martha's tune and the words start to travel. Near the stone, the Mentor hears them too.
  - **Early win:** in the notebook, the easy Intelligence check shows other languages are safe; the hard one
    ("what a word actually is") opens satiation. Repeat each word under your breath (watch the meter), then let
    its meaning go (hard check). When every word has slipped, look at Shemshime and bind him to the book.
- **Loop 2** (after any reset): your notes come back. The notebook's plans page offers Plan 1 (the millstone
  verse, which Martha knows; ask her to write it in Elvish once you know languages are safe), Plan 2 (the cure,
  once every word has slipped) and Plan 3 (clues from Gail and Tomas, then ask the Mentor for a reset).
- **Loop 3:** one last shot at Plan 1 or 2, with advantage if retrying. Failing pushes Stress to its peak.
- **Loop 4:** Gloria's "Escape. Now." choice appears (the owner's own condition, `Stress > 4 and loop > 2`).
  Fail and you're back in loop 3; succeed and it's the Doomed Loop.
- If the Mentor's infection reaches 5 at any time, the tether breaks: bad end.

## Flag and counter map

| Flag | Kind | Kept across loops | Meaning |
|---|---|---|---|
| `adventure_cellar` | bool | yes | switches the cellar module on |
| `loop` | int 1–4 | yes | which loop (capped at 4) |
| `Stress` | int | yes | +1 per lost loop; a failed loop-3 plan sets it to 5 (the owner's capital S) |
| `mentor_infection` | int | yes | rhyme words said within 4 m of the stone; 5 = bad end |
| `cellar_infection` | int | no | words spoken aloud in the cellar this loop (total) |
| `cellar_heard_<unit>` | int | no | words each traveller has heard (Martha 3, Gail 6, Tomas 9 = succumbs) |
| `cellar_lost_<unit>`, `cellar_deaths` | bool / int | no | who has fallen; Shemshime's variant is picked by `cellar_deaths` |
| `lu_un_infection` | int | no | Lu'un's own risk meter during satiation (edge 8) |
| `cellar_word`, `cellar_satiation`, `cellar_words_open`, `cellar_can_slip`, `cellar_over_edge` | | no | satiation state |
| `immune_<N>`, `immune_all` | bool | yes | word N (1-based) has lost its meaning for her / all of them |
| `languages_safe` | bool | yes | the easy check: only Common carries it |
| `lexicon_notes` | int | yes | clues gathered (2+ = advantage on the hard checks) |
| `note_spread`, `note_stone`, `note_millstone`, `note_final_verse`, `note_gail`, `note_tomas`, `note_loop_<N>` | bool | yes | what Lu'un wrote down |
| `plan_millstone_tried`, `plan_cure_tried` | bool | yes | a failed attempt (advantage on the retry) |
| `cellar_stone_wrapped`, `cellar_stone_reacted` | bool | no | the stone muffled / it heard something this loop |
| `cellar_gloria_done`, `cellar_met_*` | bool | no | per-loop conversation state |

Numbers live in `data/rules.json` → `modules.cellar` (`travellers`, `mentor_limit`, `lu_un_edge`,
`satiation_min`, `stress_peak`, `max_loop`, `stone_range`, `per_loop`).

## Writing the rhyme (`data/cellar_rhyme.json`)

```json
"verses": { "verse_1": "...", "verse_2": "...", ..., "verse_6": "...", "verse_final": "the millstone verse" },
"trigger_words": ["first", "second", "..."]
```

- **`trigger_words`** are the words that carry the curse. Matching is whole-word and ignores case and
  punctuation. Their order is the order Lu'un satiates them in (`{rhyme_word}` is the current one,
  `{rhyme_word_N}` the Nth). More words make the cure longer and riskier.
- **`verse_1`** is what Martha and Gail sing in loop 1: every trigger word in it is spoken aloud (infection).
  If it holds no trigger words, the tune is harmless and the loop-1 escalation won't happen.
- **`verse_final`** is the millstone verse: Martha recites it, Plan 1 speaks it at Shemshime.
- **`verse_1`–`verse_6` and `verse_final`** are all shown in the Doomed Loop cutscene, when the whole rhyme is
  forced into the Mentor's mind.
- You can add more slots (`verse_7`...); a dialogue line can quote any slot as `{slot}` and tag it with
  `"rhyme": "slot"` to make it infect.

To make any other line infectious, add `"rhyme": "verse_2"` (or `"word"`, `"word_3"`, `"all"`) to the node
(someone else says it) or to the choice (Lu'un says it; words she is immune to don't count). `"lang": "other"`
makes it safe.

## CLAUDE-DRAFT inventory

Everything drafted is tagged `"draft": "CLAUDE-DRAFT"` (file and node). For the cellar's drafts:
`grep -rl CLAUDE-DRAFT data/ | grep cellar`.

- `data/dialogue/cellar_gail.json`: Gail (goat, roads and stew, letters, the tune, the word-list puzzle)
- `data/dialogue/cellar_tomas.json`: Tomas (fixing, home over the bakery, floorboards, the tune, the music box)
- `data/dialogue/cellar_martha.json`: Martha's extra lines (the tune, copying, her plans, the last verse)
- `data/dialogue/cellar_stone.json`: the Mentor through the sending stone
- `data/dialogue/cellar_mentor_reset.json`: the Mentor at each reset (by loop and Stress)
- `data/dialogue/cellar_shemshime.json`: Shemshime manifesting (one, two, three deaths)
- `data/dialogue/cellar_notes.json`: Lu'un's notebook: loop notes, both checks, satiation, the seal, the plans and their endings
- `data/dialogue/cellar_end_doomed.json`, `cellar_end_mentor_lost.json`: end cards
- `data/cutscenes/cellar_doomed.json`, `cellar_mentor_lost.json`: the Doomed Loop and the bad end
- `data/dialogue/cellar_gloria.json`: only the added node `cellar_doom`

The owner's own text (`martha1a`, `cellar_gloria`, `cellar_loop1_intro`, `cellar_enter`) is unchanged; the
files that were called `new_conversation`, `new_event` and `new_cutscene` were renamed to `cellar_gloria`,
`cellar_enter` and `cellar_loop1_intro`.

## Testing

```
godot --headless --path . --quit-after 90000 -- --adventure cellar --cellar-test   # "[cellar] RESULT fails=0"
godot --path . --quit-after 90000 -- --adventure cellar --cellar-test --cellar-shots  # + screenshots in user://
```

The test injects its own two test words in memory (never into the data file) and forces d20 rolls.

## Honest verdict

- **What works.** The whole loop structure plays: spread one person at a time, Shemshime scaling with deaths, the
  Mentor's reset and bad end, both Intelligence checks, satiation with a meter, the seal, three loop-2 plans with
  win/loss, advantage on retries, the Stress peak, Gloria's escape and the Doomed Loop. The test covers each
  ending path except Plan 1/2 victories (they are the same dialogue mechanism as the failures it does cover).
- **What isn't there yet.** The rhyme itself, so the curse is mechanically inert until it's written. The tuning
  numbers are first guesses: with five or six real trigger words, loop 1 escalates after one or two sung lines.
  The Shemshime fight is hard for a solo level 3 wizard by design (losing resets the loop), but it hasn't been
  balance-tested beyond a few runs.
- **Rough edges.** Shemshime manifests by reloading the room (Lu'un reappears at the hatch). The owner's loop-1
  intro cutscene line is still empty (it was empty in the owner's file). The stone's range is measured from
  where Lu'un stands, which is not shown on screen.

## Choices I made

1. Lu'un is a level 3 human wizard (Int 17, Arcana and Investigation); Martha's line places her at Candlekeep.
2. Pregenerated protagonists are a new adventure field, `player` (unit id); the title skips the creator.
3. Martha, Gail, Tomas, Gloria and the Mentor have 4 HP commoner stats and LPC looks.
4. Shemshime is the SRD Specter scaled in three variants (22/34/48 HP), with the `lpc_ghost` sprite.
5. Gail and Tomas sit by the east bedrolls; the stone is on the workbench by Gail; the notebook is on a table in
   the west corner, far from the stone. They were added by `tools/build_cellar_units.tscn`, which keeps the
   owner's layout.
6. The owner's flag name `Stress` (capital S) is the stress counter.
7. Conditions accept a single `=` so the owner's `"when": "loop=1"` parses.
8. The curse is a rule module (`scripts/modules/cellar`), active only when `adventure_cellar` is set.
9. Thresholds: Martha 3, Gail 6, Tomas 9; Mentor 5; Lu'un's edge 8; 3 repeats before a word may slip; Stress
   peak 5; stone range 4 m.
10. Satiation is under Lu'un's breath: her own infection (and the Mentor's near the stone), not the cellar's.
11. Immunity, notes, `languages_safe`, lexicon notes, tried plans and the Mentor's infection persist across
    loops; everything else in the cellar resets.
12. Named DCs: 5e easy 10, medium 15, hard 20 (DMG); other systems 8/10/13.
13. Lexicon: 2+ notes give advantage on the hard checks; Gail and Tomas each give one in loop 2–3.
14. Plan 3's "win" is a chosen reset with no stress; its loss is the ordinary one (spread or edge).
15. A failed escape in loop 4 sets `loop` to 3; resets past loop 4 stay at 4.
16. The "book" Shemshime is bound to is Martha's copybook.
17. Ending titles: "Sealed", "The Millstone", "Meaning Let Go", "The Doomed Loop", "The Tether Breaks".
18. Martha's later conversations go to `cellar_martha` through a new dialogue `redirect` field; the owner's
    `martha1a` only gained a flag on its first line.
19. Losing the Shemshime fight resets the loop instead of the game-over screen (`combat_end` `defeat_handled`).
20. No new names were needed, so the name generator wasn't used.

## Not yet built

- The rhyme (owner).
- Plan 1 and Plan 2 victories aren't driven by the test (only their failures are).
- Shemshime appearing in place, without a room reload.
- A visible marker for the stone's listening range.
