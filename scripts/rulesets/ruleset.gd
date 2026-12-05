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


## Appends problems with this ruleset's own tables and references to `p`.
func validate(_p: Array) -> void:
	pass


# --- Stats, skills, checks ----------------------------------------------------------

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


## Opposed side of a contested check from a raw stat block (dialogue "vs").
func opposed_roll(_stat_block: Dictionary, _stat: String) -> int:
	return Dice.d20()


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


## One attack roll. Returns {"roll", "total", "hit", "crit"}.
func attack_roll(_user, _ability: Dictionary, _target, adv: bool, dis: bool, bonus: int, target_defense: int) -> Dictionary:
	var r := roll_die(adv, dis)
	var total: int = int(r["roll"]) + bonus
	return {"roll": int(r["roll"]), "total": total, "hit": total >= target_defense, "crit": false}


## Chance (0..1) that attack_roll hits. Used by the AI and the hit preview.
func hit_chance(bonus: int, target_defense: int, _adv: bool, _dis: bool) -> float:
	return clampf((21.0 - (target_defense - bonus)) / 20.0, 0.0, 1.0)


## Chance (0..1) that `u` fails a saving throw against `dc`. Used by the AI.
func save_fail_chance(u, stat: String, dc: int) -> float:
	return clampf((dc - check_bonus(u, stat) - 1) / 20.0, 0.0, 1.0)


## Extra damage on a critical hit for a damage expression.
func crit_extra(_dmg_expr: String) -> int:
	return 0


## Difficulty of a unit's own effects (spell save DC in 5e).
func effect_dc(_u) -> int:
	return 10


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


## Ruleset-owned screens: "creator" (a scene), "level_up" and "spellbook" (node scripts with
## open(unit) and a `done` signal). "" = this ruleset has none (the menu hides the button).
func ui_path(_kind: String) -> String:
	return ""


# --- Engine hooks (added for Lancer; additive, base versions keep 5e behaviour) --------------
## Rulesets whose units are not "one HP pool + one target number" (Lancer: structure, heat, armor,
## E-defense, quick/full actions) plug in here. Every default is a no-op that matches today's code.

## Called by Rules.use_ruleset after modules load: hook events the same way modules do.
func register_hooks(_rules) -> void:
	pass


## End of Unit.recalc_stats: derive this system's numbers (max_hp, ac, speed, abilities, u.rs).
func recalc(_u) -> void:
	pass


## Unit.take_damage, after resistances and before temp HP: armor, heat damage... Returns HP damage.
func damage_taken(_u, amount: int, _element: String) -> int:
	return amount


## HP reached 0. Return true if the unit stays up (Lancer: loses a structure point, HP refills).
func on_zero_hp(_u) -> bool:
	return false


## The defense an ability is rolled against (Lancer: tech attacks use E-Defense).
func defense_against(u, _ability: Dictionary) -> int:
	return defense(u)


## Damage on a critical hit, given the first damage roll.
func crit_damage(dmg_expr: String, first_roll: int) -> int:
	return first_roll + crit_extra(dmg_expr)


## Turn order from initiative rolls (unit -> int). Lancer alternates sides instead.
func order_turns(units: Array, rolls: Dictionary) -> Array:
	var out := units.duplicate()
	out.sort_custom(func(a, b): return rolls[a] > rolls[b])
	return out


## Extra per-ability gate beyond action economy and uses (Lancer: once-per-turn Overcharge, disabled mounts).
func can_use_ability(_u, _ability_id: String, _ability: Dictionary) -> bool:
	return true


## Long rest / full repair: reset this system's pools (Unit.long_rest).
func rest(_u) -> void:
	pass


## Whether a party unit can advance now (pause menu badge, level-up button).
func can_level_up(u) -> bool:
	return u.cls != "" and u.level < level_cap() and GameState.party_xp >= xp_for_level(u.level + 1)


## Extra line under the HUD's turn status (Lancer: heat / structure / stress). "" = none.
func hud_line(_u) -> String:
	return ""


## Name tag text above a unit.
func unit_label(u) -> String:
	return "%s %d/%d" % [u.display_name, u.hp, u.max_hp] if u.alive else "%s DOWN" % u.display_name


## Character creator: build this ruleset's tabs into `tabs` and return true to replace the 5e
## class/origin/abilities/skills tabs (Identity name and Look stay). Default: false (5e tabs).
func creator_tabs(_creator, _tabs) -> bool:
	return false


## Character creator: finish the units.json-style entry (`def` holds name, appearance, level).
func creator_def(_creator, def: Dictionary) -> Dictionary:
	return def


## Content this ruleset adds to the shared tables, merged by GameState at load (ids must not clash;
## prefix them). {"units": "res://data/rulesets/<id>/units.json", ...}. Validated by validate_content().
func content() -> Dictionary:
	return {}


## Checks this ruleset's own content even when another ruleset is active (boot validation).
func validate_content(_p: Array) -> void:
	pass
