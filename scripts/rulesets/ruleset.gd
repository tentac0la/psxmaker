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


# --- Added for plug-in rulesets (additive; the base versions keep 5e behaviour) -------------

## Called once the ruleset is active in game (Rules autoload): hook Rules events here
## (dialogue_event, round_start...). Hooks owned by this object are dropped when the ruleset changes.
func register(_rules) -> void:
	pass


## This ruleset's own data folder (data/rulesets/<id>/). Its units/abilities/items/statuses.json are
## merged into the shared tables by GameData.table(); other files are read with table().
func content_dir() -> String:
	return "res://data/rulesets/%s/" % id


func table(name: String) -> Dictionary:
	return GameData.raw_table("rulesets/%s/%s" % [id, name])


## Take over one attack/effect against one unit (combat.gd _resolve_hit). Return true when handled;
## false = the shared 5e-style resolution (attack roll or save vs damage dice) runs.
func resolve_hit(_combat, _user, _ability: Dictionary, _ability_name: String, _target) -> bool:
	return false


## After Unit.long_rest() (camp, rest events): a ruleset's own recovery (stress, harm...).
func on_long_rest(_u) -> void:
	pass


## Extra dialogue event types this ruleset handles (validator; handled through register()'s hooks).
func dialogue_events() -> PackedStringArray:
	return PackedStringArray()


## Text on a dialogue choice with a check. c = the choice's "check"; roller = who would roll (or null).
func check_choice_label(c: Dictionary, label: String, roller, vs_name: String) -> String:
	if c.has("vs"):
		label = "[%s vs %s] %s" % [check_label(str(c.get("skill", "str"))), vs_name, label]
	else:
		label = "[%s DC %d%s] %s" % [check_label(str(c.get("skill", "str"))), int(c.get("dc", 10)),
			", advantage" if c.get("_adv", false) else "", label]
	if roller:
		label += "   (%s %+d)" % [roller.display_name, roller.check_bonus(str(c.get("skill", "str")))]
	return label


## The dialogue box while the dice spin, then the result line.
func check_spin_text(dc: int) -> String:
	return "DC %d\n\n[ %d ]" % [dc, randi_range(1, 20)]


func check_result_text(r: Dictionary, dc: int, adv: bool) -> String:
	return "DC %d%s\n\n[ %d ] %+d = %d   %s" % [dc, "  (advantage)" if adv else "", r["roll"], r["bonus"], r["total"], "SUCCESS" if r["success"] else "FAILURE"]


func check_member_text(name: String, r: Dictionary) -> String:
	return "%s [%d]%+d = %d %s" % [name, r["roll"], r["bonus"], r["total"], "ok" if r["success"] else "X"]


## Which branch of the choice a result takes: "success", "failure", or a ruleset tier
## ("partial", "critical") that falls back to success/failure when the choice lacks it.
func check_branch(r: Dictionary) -> String:
	return "success" if r["success"] else "failure"


## Group check ("who": "all"): 5e = everyone must pass. Returns the overall success.
func group_success(results: Array) -> bool:
	return results.all(func(r): return r["success"])


## After a dialogue check resolved for `u` (consequences, XP marks...).
func after_check(_u, _what: String, _r: Dictionary) -> void:
	pass


# --- Character creator extension -----------------------------------------------------------

## Build this ruleset's creator tabs into `tabs` (the creator keeps the preview, name and Look tab).
## Return false to use the 5e tabs (class, origin, point-buy, skills).
func creator_build(_creator, _tabs: TabContainer) -> bool:
	return false


## The finished character (units.json-style entry) from this ruleset's tabs.
func creator_def(_creator) -> Dictionary:
	return {}


## Summary text under the preview.
func creator_summary(_creator) -> String:
	return ""


## Called on Begin, after GameState.set_player (crew choice, flags...).
func creator_begin(_creator) -> void:
	pass
