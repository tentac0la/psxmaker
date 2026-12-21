@tool
class_name Ruleset
extends RefCounted
## The game system behind the engine. Everything that is "the rules of a tabletop RPG"
## (how a check is rolled, how an attack hits, what health and defense are, initiative,
## advancement, which data tables exist and how they are validated) is answered here.
## Rooms, movement, sight, dialogue/cutscene/quest flow, inventory, saves and editors stay generic.
##
## One ruleset is active, chosen in data/rules.json -> "ruleset" (default "dnd5e").
## Implementations live in scripts/rulesets/<id>/ruleset.gd and extend this class.
## In game: Rules.ruleset. In editor tools (no autoloads): Ruleset.active().
##
## Every method below is the interface; the base versions are neutral placeholders
## (2d6-free, "roll d20 + bonus >= difficulty") so a half-written ruleset still runs.

var id := ""
var data: Dictionary = {}   # data/rules.json (the ruleset reads its own tables from it)


## REGISTRY: each ruleset has a manifest data/rulesets/<id>/ruleset.json
## {"name": "...", "script": "res://scripts/rulesets/<id>/ruleset.gd"}. Adding a system means adding
## a manifest; no shared code changes. Without a manifest the script path falls back to
## scripts/rulesets/<id>/ruleset.gd (so a half-registered ruleset still loads).
const MANIFEST_DIR := "res://data/rulesets"


static func manifest(ruleset_id: String) -> Dictionary:
	var path := "%s/%s/ruleset.json" % [MANIFEST_DIR, ruleset_id]
	if not FileAccess.file_exists(path):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


## Every registered ruleset id (one per data/rulesets/<id>/ruleset.json), sorted.
static func ids() -> PackedStringArray:
	var out := PackedStringArray()
	var dir := DirAccess.open(MANIFEST_DIR)
	if dir:
		for sub in dir.get_directories():
			if FileAccess.file_exists("%s/%s/ruleset.json" % [MANIFEST_DIR, sub]):
				out.append(sub)
	out.sort()
	return out


static func exists(ruleset_id: String) -> bool:
	return ResourceLoader.exists(path_for(ruleset_id))


## The ruleset's display name from its manifest (no script load), e.g. for menus.
static func name_for(ruleset_id: String) -> String:
	return str(manifest(ruleset_id).get("name", ruleset_id))


static func path_for(ruleset_id: String) -> String:
	var m := manifest(ruleset_id)
	if m.has("script"):
		return str(m["script"])
	return "res://scripts/rulesets/%s/ruleset.gd" % ruleset_id


## Builds the ruleset named in `rules` (data/rules.json contents). Works in the editor.
## `override_id` (an adventure's "ruleset") wins over rules["ruleset"].
static func create(rules: Dictionary, override_id := "") -> Ruleset:
	var rid := override_id if override_id != "" else str(rules.get("ruleset", "dnd5e"))
	var r: Ruleset
	if ResourceLoader.exists(path_for(rid)):
		r = load(path_for(rid)).new()
	else:
		push_warning("Ruleset '%s' not found, using the base ruleset" % rid)
		r = Ruleset.new()
	r.id = rid
	r.data = rules
	return r


## The active ruleset for editor tools, read straight from data/rules.json.
static func active() -> Ruleset:
	return create(GameData.table("rules"))



# --- Identity / data ----------------------------------------------------------------

func display_name() -> String:
	return id


## data/*.json tables this ruleset owns (loaded by GameState, validated by validate()).
func tables() -> PackedStringArray:
	return PackedStringArray()


## Optional rule modules (scripts/modules/<id>) this ruleset supports.
func supports_module(module_id: String) -> bool:
	return false


## Plain-language guide for the character creator's "?" button: the core roll, what the stats mean, what to pick.
## From the manifest's "help" (a string, or an array of paragraphs).
func help_text() -> String:
	var h = manifest(id).get("help", "")
	return "\n\n".join(PackedStringArray(h)) if h is Array else str(h)


## BG3-style Help: an action to get a downed party member back up mid-fight (click them).
## Off unless the manifest (data/rulesets/<id>/ruleset.json) says "help_action": true; 5e turns it on.
func help_action() -> bool:
	return bool(manifest(id).get("help_action", false))


## Appends problems with this ruleset's own tables and references to `p`.
func validate(_p: Array) -> void:
	pass


## Called once when the ruleset becomes active in game: hook Rules events here
## (Rules.hook("attack_resolved", ...)). Hooks are cleared when the ruleset changes.
func attach(_rules: Node) -> void:
	pass


## The ruleset's own data folder: data/rulesets/<id>/. Rule tables live there (read with rule_table);
## content packs there (units/abilities/items/statuses .json) are merged into the shared tables
## by GameData.content(), so rooms and dialogue reference them by id like any other content.
func data_dir() -> String:
	return "res://data/rulesets/%s/" % id


func rule_table(table_name: String) -> Dictionary:
	var path := data_dir() + table_name + ".json"
	if not FileAccess.file_exists(path):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


## Classes / playbooks / archetypes: id -> definition (Unit.class_def, the creator).
func class_table() -> Dictionary:
	return {}


## Classes the creator offers (PbtA: only the pack in play). Default: class_table().
func creator_classes() -> Dictionary:
	return class_table()


## Class for test runs and F6 when no character was made (--player-class overrides).
func default_class() -> String:
	var ids: Array = class_table().keys().filter(func(k): return not str(k).begins_with("_"))
	return str(ids[0]) if not ids.is_empty() else ""


# --- Stats, skills, checks ----------------------------------------------------------

## Modifier for a raw stat score (Unit.mod). Default: the 5e table.
func stat_mod(score: int) -> int:
	return floori((score - 10) / 2.0)



## Raw stats a check can name ("str", ...). Editors and the validator use it.
func stats() -> PackedStringArray:
	return PackedStringArray()


## skill id -> governing stat.
func skills() -> Dictionary:
	return {}


## Every id a dialogue/interactable check may name, in editor order.
func check_ids() -> PackedStringArray:
	var out := PackedStringArray(skills().keys())
	out.sort()
	out.append_array(stats())
	return out


func is_check_id(what: String) -> bool:
	return what in check_ids()


func check_label(what: String) -> String:
	return what.replace("_", " ").capitalize()


## The bonus a unit adds to a check named `what`.
func check_bonus(_u, _what: String) -> int:
	return 0


## One die roll for a check. Returns {"roll", "rolls"}.
func roll_die(_advantage := false, _disadvantage := false) -> Dictionary:
	var a := Dice.d20()
	return {"roll": a, "rolls": [a]}


## Check for a unit. Returns {"total", "roll", "rolls", "bonus", "success", "dc"}.
func check(u, what: String, dc: int, advantage := false, disadvantage := false) -> Dictionary:
	var r := roll_die(advantage, disadvantage)
	var bonus := check_bonus(u, what)
	var total: int = int(r["roll"]) + bonus
	return {"total": total, "roll": r["roll"], "rolls": r["rolls"], "bonus": bonus, "dc": dc, "success": total >= dc}


## A dialogue / interactable check dict {"skill", "dc", "learn"?...}. Default: check() on its skill.
## A ruleset may add result keys: "note" (a log line appended under the result, e.g. a skill learned).
func check_def(u, c: Dictionary, dc: int, advantage := false) -> Dictionary:
	return check(u, str(c.get("skill", "str")), dc, advantage)


## One raw stat roll against a difficulty, no proficiency (traps: interactables.json "save_dc").
func stat_save(u, stat: String, dc: int) -> bool:
	return Dice.d20() + int(u.mod_for(stat)) >= dc


## Faces of the check die (the spinning die in the dialogue box).
func die_faces() -> int:
	return 20


## How a check's difficulty reads on a dialogue choice ("DC 12").
## A named difficulty ("easy", "medium", "hard"...) as this system's DC. Dialogue checks may say "dc": "hard".
func difficulty_dc(level: String) -> int:
	return {"very_easy": 5, "easy": 8, "medium": 10, "hard": 13, "very_hard": 16}.get(level, 10)


func dc_text(dc: int) -> String:
	return "DC %d" % dc


## Editor tooltip for a check's difficulty number.
func dc_hint() -> String:
	return "5 very easy · 10 easy · 15 medium · 20 hard · 25 very hard"


## How a unit's chance at a check reads next to a choice ("+5").
func bonus_text(bonus: int) -> String:
	return "%+d" % bonus


## A check result for the dialogue box: "[ 14 ] +3 = 17".
func roll_text(r: Dictionary) -> String:
	return "[ %d ] %+d = %d" % [r["roll"], r["bonus"], r["total"]]


## Short result for group-check lines: "[14]+3 = 17".
func roll_text_short(r: Dictionary) -> String:
	return "[%d]%+d = %d" % [r["roll"], r["bonus"], r["total"]]


## The result word in the dialogue box ("SUCCESS"). A check() result may carry "branch"
## (e.g. "partial") to send the dialogue to the choice's node of that name.
func result_text(r: Dictionary) -> String:
	return "SUCCESS" if r["success"] else "FAILURE"


## True when check() can return "branch": "partial" (a mixed result); editors offer a Partial target.
func has_partial_results() -> bool:
	return false


## Opposed side of a contested check from a raw stat block (dialogue "vs").
func opposed_roll(_stat_block: Dictionary, _stat: String) -> int:
	return Dice.d20()


## Group check ("who": "all"): `results` is every living member's check() result. Returns the overall
## success. Default (5e): everyone must pass. FitD: the best roller carries the group.
func group_success(results: Array) -> bool:
	return results.all(func(r): return r["success"])


## After a dialogue check resolved for `u` with result `r` (consequences, XP marks, stress...).
## Not called for group checks' other members. Default: nothing.
func after_check(_u, _what: String, _r: Dictionary) -> void:
	pass


## Does the unit have this pick (custom ruleset effects language)? Conditions: has_pick_<id>. Default: no.
func has_pick(_u, _id: String) -> bool:
	return false


## The unit just took `amount` harm (after soak). Custom: "take_harm" effects. Default: nothing.
func on_harm_taken(_u, _amount: int) -> void:
	pass


## Saving throw / resistance roll against an effect.
func saving_throw(u, stat: String, dc: int, advantage := false) -> Dictionary:
	return check(u, stat, dc, advantage)


# --- Combat ------------------------------------------------------------------------

func initiative(_u) -> int:
	return Dice.d20()


## Bonus a unit adds to an attack with `ability`.
func attack_bonus(_user, _ability: Dictionary) -> int:
	return 0


## The number an attack has to beat ("AC" in 5e).
func defense(u) -> int:
	return int(u.get("ac"))


## The number `attacker`'s attack on `target` has to beat (combat + AI). Default: defense(target).
func defense_against(_attacker, target) -> int:
	return defense(target)


## Damage expression after combat's MOD/LEVEL substitution (a ruleset can swap in its own dice).
func damage_expr(_user, _ability: Dictionary, expr: String) -> String:
	return expr



## One attack roll. Returns {"roll", "total", "hit", "crit"}.
func attack_roll(_user, _ability: Dictionary, _target, adv: bool, dis: bool, bonus: int, target_defense: int) -> Dictionary:
	var r := roll_die(adv, dis)
	var total: int = int(r["roll"]) + bonus
	return {"roll": int(r["roll"]), "total": total, "hit": total >= target_defense, "crit": false}


## Extra advantage/disadvantage sources this ruleset adds to an attack roll, as short reasons for the
## preview and log: {"adv": ["..."], "dis": ["..."]}. `units` = every unit in the fight. Called from
## Combat.attack_advantage. 5e: a ranged attack with a conscious enemy within 5 ft has disadvantage.
func attack_advantage_sources(_user, _ability: Dictionary, _target, _units: Array) -> Dictionary:
	return {"adv": [], "dis": []}


## Chance (0..1) that attack_roll hits. Used by the AI and the hit preview.
func hit_chance(bonus: int, target_defense: int, _adv: bool, _dis: bool) -> float:
	return clampf((21.0 - (target_defense - bonus)) / 20.0, 0.0, 1.0)


## Chance (0..1) that `u` fails a saving throw against `dc`. Used by the AI.
func save_fail_chance(u, stat: String, dc: int) -> float:
	return clampf((dc - check_bonus(u, stat) - 1) / 20.0, 0.0, 1.0)


## The number a damage expression's "MOD" stands for (5e: the ability modifier).
func damage_mod(u, stat: String) -> int:
	return int(u.mod_for(stat))


## Last word on one hit's damage, after dice, crits and riders (before resistances/halving).
## `roll` is attack_roll()'s result ({} for saves and auto hits). 5e: unchanged.
func final_damage(_user, _ability: Dictionary, _target, dmg: int, _dmg_expr: String, _roll: Dictionary) -> int:
	return dmg


## Extra damage on a critical hit for a damage expression.
func crit_extra(_dmg_expr: String) -> int:
	return 0


## Difficulty of a unit's own effects (spell save DC in 5e).
func effect_dc(_u) -> int:
	return 10


# --- Turn order, ability limits, downed units (Lancer; the defaults are 5e) -------------

## The turn order for a fight. `order` = the fighters, `rolls` = unit -> initiative(u). 5e: highest roll first.
## Lancer alternates sides. Return the new Array (it becomes Combat.order).
func order_turns(order: Array, rolls: Dictionary) -> Array:
	var out := order.duplicate()
	out.sort_custom(func(a, b): return rolls[a] > rolls[b])
	return out


## Extra conditions on an ability beyond Unit.can_use's cost/uses/slots checks (heat limits, systems knocked
## offline, once-per-turn actions). `ab` = the abilities.json entry. Called from Unit.can_use. 5e: always true.
func can_use_ability(_u, _ability_id: String, _ab: Dictionary) -> bool:
	return true


## A unit's HP just reached 0 (`overflow` = damage past 0). Return true to keep it standing: the ruleset has
## set u.hp itself (Lancer: structure damage refills it). Return false = the unit goes down. Called by
## Unit.take_damage. 5e: false.
func on_zero_hp(_u, _overflow: int) -> bool:
	return false


## Whether `u` can take a level now (the party menu's button, the HUD hint, "▲" marks). Default: XP reached
## the next level and the cap is not hit; an own ruleset may add conditions.
func can_level_up(u) -> bool:
	var gs = Engine.get_main_loop().root.get_node_or_null("GameState") if Engine.get_main_loop() is SceneTree else null
	return u.cls != "" and gs != null and u.level < level_cap() and int(gs.party_xp) >= xp_for_level(u.level + 1)


## Which ability menu the HUD shows: "radial" (big popup wheel), "command" (stacked command menu) or "" (the
## small hotbar wheel). Default: data/rules.json "ability_menu". Data systems: system.json "ui": {"ability_menu"}.
const ABILITY_MENUS := ["", "radial", "command"]
func ability_menu() -> String:
	return str(data.get("ability_menu", "radial"))   # "radial" (default), "command", or "wheel" for the old small wheel


## An extra line under the turn status in the HUD (Lancer: heat / structure / stress). "" = none.
func hud_line(_u) -> String:
	return ""


## The text drawn over a unit in the world (name and health). Override to add meters.
func unit_label(u) -> String:
	return "%s %d/%d" % [u.display_name, u.hp, u.max_hp] if u.alive else "%s DOWN" % u.display_name


# --- Units ---------------------------------------------------------------------------
## Unit is still built 5e-shaped by Unit.recalc_stats; a ruleset finishes it here
## (derived health, defense, its own stats). `mods` = summed item/status "mods".
func recalc(_u, _mods: Dictionary) -> void:
	pass


## A long rest / camp for one unit (after Unit.long_rest restored it).
func on_long_rest(_u) -> void:
	pass


## Party unit ids a new game starts with instead of start.json/adventure companions ([] = those).
func start_party() -> Array:
	return []


## A consumable's "use": {"ruleset": {...}} block. Returns effect texts. 5e: none.
func item_use(_spec: Dictionary, _target) -> Array:
	return []


## A dialogue event {"type": "ruleset", ...} for the party. Returns log lines. 5e: none.
func dialogue_event(_ev: Dictionary, _party: Array) -> Array:
	return []


# --- Advancement -------------------------------------------------------------------

func level_cap() -> int:
	return 1


func xp_for_level(_level: int) -> int:
	return 0


func proficiency(_level: int) -> int:
	return 0


# --- Presentation --------------------------------------------------------------------

func health_label() -> String:
	return "HP"


func defense_label() -> String:
	return "DEF"


## Stat-block lines for the character sheet (pause menu / inspect), under the name line.
func sheet_lines(u) -> Array:
	return ["%s %d / %d   %s %d   Move %.0f m" % [health_label(), u.hp, u.max_hp, defense_label(), defense(u), u.speed]]


## Character creator (scripts/character_creator.gd asks these).
## Scores: {"mode": "point_buy", "points", "min", "max", "cost": {score: cost}} or {"mode": "array", "array": [..]}.
func creator_scores() -> Dictionary:
	return {"mode": "array", "array": [10, 10, 10, 10, 10, 10]}


## Ability scores for a generated NPC (worldgen leaders): `priority` lists stat ids best-first; stats not listed
## come after them. Base: every stat 10. Rulesets return {stat id: score}.
func npc_scores(_rng: RandomNumberGenerator, _priority: Array) -> Dictionary:
	var out := {}
	for st in stats():
		out[st] = 10
	return out


## Which creator tabs to show: Identity, Origin, Abilities, Skills, Picks, Look.
func creator_tabs() -> PackedStringArray:
	return PackedStringArray(["Identity", "Abilities", "Look"])


## Title of the "Picks" tab and its picks for class `cls`: [{"id", "label", "options": [{"id", "name", "desc"}]}].
func creator_picks_title() -> String:
	return "Picks"


func creator_picks(_cls: String) -> Array:
	return []


## Finish the units.json-style def the creator built (picks: pick id -> option id).
func creator_finish(_def: Dictionary, _picks: Dictionary) -> void:
	pass


## Starting health for a class def and final scores (creator summary).
func starting_hp(_class_def: Dictionary, _scores: Dictionary) -> int:
	return 10


## One-paragraph class info under the class dropdown.
func class_summary(c: Dictionary) -> String:
	return str(c.get("desc", ""))


## The buyer's bargaining modifier for shop prices (Factions.price): 0 = none. 5e: the CHA modifier;
## data systems: system.json "prices": {"stat": "<stat id>"}.
func price_modifier(_u) -> int:
	return 0


## Ruleset-owned screens: "creator" (a scene), "level_up" and "spellbook" (node scripts with
## open(unit) and a `done` signal). "" = this ruleset has none (the menu hides the button).
func ui_path(_kind: String) -> String:
	return ""
