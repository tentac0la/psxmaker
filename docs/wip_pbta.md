# WIP: PbtA monster-hunt ruleset (branch ruleset-pbta)

Licence route: Dungeon World SRD, CC-BY 3.0 only (acodispo.github.io/Dungeon-World-HTML-SRD). No "Monster of the Week" name or text.

## Done
- Rebased on origin/main (PR #2 groundwork: registry, Rules.use_ruleset, --ruleset, title dropdown).
- Additive Ruleset methods (base + dnd5e keeps 5e behaviour): attach(rules), data_dir/rule_table, class_table,
  default_class, stat_mod, derive_stats(u, m), has_partial_results, check_tag, check_spin_text, check_result_text,
  defense_against(attacker, target), damage_expr(user, ab, expr), mitigate(target, dmg, ab),
  creator_scores/creator_tabs/creator_picks_title/creator_picks/creator_finish/starting_hp/class_summary.
- Rules.use_ruleset calls ruleset.attach(self) after clearing hooks.
- Shared code wired to them: Unit (class_def, mod, derive_stats), Combat (defense_against, roll_info extras
  text/damage_scale/damage_mod passed to attack_resolved as "roll", mitigate, damage_expr), DialogueManager
  (check text via ruleset, choice "partial" branch), character_creator.gd (ruleset-driven tabs, point-buy or
  array, Picks tab), party_menu/default_player use class_table, main uses default_class.
- GameData.content(table) merges data/rulesets/*/<table>.json packs; GameState merges units/abilities/items/statuses;
  read-only editor lookups of units use content().
- Validator: units' class checked against every ruleset's class_table; every registered ruleset's validate() runs;
  dialogue files may set "ruleset" (checks validated against it); "partial" targets checked.
- Dialogue editor: uses the dialogue's "ruleset" field; Partial target row when has_partial_results().
- Data written: data/rulesets/pbta/{ruleset,moves,playbooks,abilities,statuses,items,units}.json
  (5 playbooks = DW Fighter/Ranger/Thief/Wizard/Cleric reskinned; DW gear; ghoul, zombie, wight-wolf, vampire
  + exposed variant; NPCs). Generator was a throwaway script; edit the JSON directly.
- Verified at this commit: import + boot "[data] 0 problem(s)"; 5e smoke 29 PASS + DONE (1 run).
  NOTE: the pbta manifest now exists but scripts/rulesets/pbta/ruleset.gd does NOT yet -> boot will report it. Next step fixes that.

## Left (next step first)
1. scripts/rulesets/pbta/ruleset.gd (design settled):
   - 2d6+stat; 10+ strong / 7-9 weak (branch "partial") / 6- miss (mark XP); adv = 3d6 keep best 2.
   - stat_mod DW table (1-3 -3, 4-5 -2, 6-8 -1, 9-12 0, 13-15 +1, 16-17 +2, 18 +3); skills() = moves.json id->stat.
   - Party attacks: roll vs 7 (defense_against). hack_and_slash 7-9/6- -> "counter": target strikes back
     (handled in attach() hook on attack_resolved). volley 7-9 damage_mod -1d6. cast_a_spell 7-9 -> pb_drained.
   - Monster attacks = GM moves: the target Defies Danger (2d6+DEX): 10+ dodge, 7-9 half (damage_scale 0.5), 6- full.
     defense_against(enemy, t) = 5 + DEX mod (exact by 2d6 symmetry) so AI hit_chance stays right.
   - mitigate: dmg - armor (+ ability piercing). derive_stats: max_hp = base_hp + CON score; ac = base.armor + mods.ac.
   - damage_expr: CLASS -> playbook damage die. Initiative: hunters first (spotlight), then monsters.
   - level_cap 1 (advancement stubbed), ui_path creator = shared creator scene, level_up/spellbook "".
   - creator: array 16,15,13,12,9,8; tabs Identity, Picks("Playbook"), Abilities, Look; creator_finish merges
     pick options (items -> start inventory?, equipment, abilities, passives); validate() checks the pbta tables.
2. data/rulesets/pbta/LICENSE.md (CC-BY 3.0 attribution) + credits line.
3. Adventure "hunt" (adventures.json "ruleset": "pbta"): 4 rooms built by a new tools/build_hunt_rooms.gd
   (extends build_isle_rooms.gd helpers; touches only rooms/hunt_*.tscn): town (case + Parley/Discern clue),
   graveyard (ghouls, Spout Lore clue), chapel (zombies, clue; coffin: with 2+ clues sanctify -> flag
   vampire_weakness), crypt (UnitSpawn when "!vampire_weakness" pb_vampire / "vampire_weakness" pb_vampire_exposed,
   then end_adventure). All story text "[PLACEHOLDER]"; dialogues carry "ruleset": "pbta". Existing art only
   (LPC sprites, Kenney graveyard/nature) - already credited.
4. scripts/tests/hunt_test.gd (-- --adventure hunt --hunt-test, prints "[hunt] RESULT"), hooked in main.gd.
5. Docs (README Rulesets section, ruleset_layer form table), form audit, 3x tests, screenshot, PR.
