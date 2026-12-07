# Ironsworn ruleset: licence and attribution

The rules (action roll d6 + stat + adds against two d10 challenge dice, strong/weak/miss, momentum, health/spirit/supply,
progress tracks and ranks, moves, assets, oracles) are **Ironsworn** by **Shawn Tomkin** (https://www.ironswornrpg.com),
licensed under **Creative Commons Attribution 4.0 International** (https://creativecommons.org/licenses/by/4.0/).
Ironsworn is a trademark of Shawn Tomkin; this is an adaptation and is not endorsed by him.

Move, asset and oracle text in `system.json` (skills, the assets list, oracles) comes from **Datasworn** (https://github.com/rsek/datasworn, package
`@datasworn/ironsworn-classic` 0.0.10). Datasworn's tooling is MIT; the Ironsworn text it carries is CC BY 4.0.
`tools/datasworn_import.py` kept only entries whose `_source.license` is CC BY 4.0. Entries under CC BY-NC-SA 4.0
(the NPC and foe collections) are dropped; the threats in `units.json` are our own generic stat lines.

Changes: moves became tactical actions (Strike marks progress on a threat's track, a threat's turn is the target's Clash,
End the Fight is a progress roll), dialogue checks use the moves directly, stats and assets are data. Story text is "[PLACEHOLDER]".
