extends Node
## Core rules facade: the active RULESET (scripts/rulesets/, chosen by data/rules.json "ruleset"),
## the condition language, and the module system. Checks, dice and advancement math are
## answered by `ruleset`; the helpers below (check, d20, proficiency...) forward to it.
##
## MODULES live in scripts/modules/<id>/module.gd (extends RuleModule) and are switched
## on in data/rules.json -> "modules". A module loads only if the active ruleset supports it
## (Ruleset.supports_module; all current modules are 5e modules). They hook into named events:
##   unit_abilities(ctx)   ctx.unit, ctx.abilities (Array to append to)
##   perform_special(ctx)  ctx.user, ctx.ability_id, ctx.ability, ctx.target, ctx.handled  (async ok)
##   after_move(ctx)       ctx.unit, ctx.combat                                            (async ok)
##   round_start(ctx)      ctx.combat                                                       (async ok)
##   ai_special(ctx)       ctx.unit, ctx.ability_id, ctx.ability, ctx.target, ctx.from, ctx.score (number to set)
##   dialogue_event(ctx)   ctx.event, ctx.main                                              (async ok)
##   attack_advantage(ctx) ctx.user, ctx.ability, ctx.target, ctx.adv, ctx.dis (bools to set)
##   attack_resolved(ctx)  ctx.user, ctx.ability, ctx.target, ctx.hit, ctx.crit, ctx.damage, ctx.combat (after one swing)
##   ability_used(ctx)     ctx.user, ctx.ability_id, ctx.ability, ctx.target, ctx.combat (after the cost is spent, before it resolves)
##   ai_turn(ctx)          ctx.unit, ctx.combat (an AI unit's turn, after its openers; async ok)
##   combat_end(ctx)       ctx.combat, ctx.party_alive (a fight just ended); set ctx.defeat_handled to skip game over
##   dialogue_line(ctx)    ctx.node (a dialogue line as it is shown)
##   dialogue_choice(ctx)  ctx.choice (a dialogue choice as it is picked)
##   dialogue_text(ctx)    ctx.text (line / choice text before display; rewrite it to fill slots)
##   combat_start(ctx)     ctx.combat, ctx.units (turn order, after initiative)
##   turn_start(ctx)       ctx.unit, ctx.combat (before a unit acts)
## Handlers receive one Dictionary they may modify. Async handlers are awaited in order.

signal flag_changed(flag_name: String, value)

var data: Dictionary = {}
var ruleset: Ruleset
var modules: Dictionary = {}     # id -> RuleModule
var _hooks: Dictionary = {}      # event -> [Callable]
var cli_override := ""           # --ruleset <id>


## The ruleset id a game would use: --ruleset, else the adventure's "ruleset", else rules.json.
func ruleset_id_for(adventure_ruleset: String) -> String:
	if cli_override != "":
		return cli_override
	if adventure_ruleset != "":
		return adventure_ruleset
	return str(data.get("ruleset", "dnd5e"))


## Switches the active ruleset (GameState.reset / load_game call this) and reloads the modules
## it supports. Only modules hook events, so the hook table is rebuilt from scratch.
func use_ruleset(adventure_ruleset: String) -> void:
	if data.is_empty():   # GameState.reset() may run before this autoload's _ready
		data = GameState.load_json("res://data/rules.json")
		var cli := OS.get_cmdline_user_args().find("--ruleset")   # -- --ruleset <id>: overrides rules.json and adventures
		if cli >= 0 and cli + 1 < OS.get_cmdline_user_args().size():
			cli_override = OS.get_cmdline_user_args()[cli + 1]
	var rid := ruleset_id_for(adventure_ruleset)
	if ruleset and ruleset.id == rid:
		return
	ruleset = Ruleset.create(data, rid)
	print("[rules] ruleset: ", ruleset.id)
	for m in modules.values():
		remove_child(m)
		m.queue_free()
	modules.clear()
	_hooks.clear()
	ruleset.attach(self)   # the ruleset's own hooks (PbtA: counterattacks, marking XP)
	for id in data.get("modules", {}):
		if module_enabled(id):
			_load_module(id)


func _ready() -> void:
	use_ruleset(GameState.ruleset if GameState.ruleset != "" else "")
	if OS.is_debug_build():
		_validate_data.call_deferred()   # after every autoload is ready


## Debug builds check every data file at boot (title screen included).
func _validate_data() -> void:
	var problems: Array = DataValidator.validate()
	for prob in problems:
		push_warning("[data] " + prob)
	print("[data] %d problem(s)" % problems.size())
	for w in DataValidator.warnings:
		print("[data] warning: " + str(w))


# --- Modules -----------------------------------------------------------------------

func module_enabled(id: String) -> bool:
	if ruleset and not ruleset.supports_module(id):
		return false
	return bool(data.get("modules", {}).get(id, {}).get("enabled", false))


func module_option(id: String, key: String, default_value = null):
	return data.get("modules", {}).get(id, {}).get(key, default_value)


func set_module_option(id: String, key: String, value) -> void:
	data["modules"][id][key] = value


func _load_module(id: String) -> void:
	var path := "res://scripts/modules/%s/module.gd" % id
	if not ResourceLoader.exists(path):
		push_warning("Rule module '%s' enabled but %s is missing" % [id, path])
		return
	var m: RuleModule = load(path).new()
	m.id = id
	m.rules = self
	modules[id] = m
	add_child(m)
	m.register()
	print("[rules] module loaded: ", id)


func hook(event: String, handler: Callable) -> void:
	if not _hooks.has(event):
		_hooks[event] = []
	_hooks[event].append(handler)


## Calls every handler for `event` in order, awaiting async ones. Returns ctx.
func emit(event: String, ctx: Dictionary) -> Dictionary:
	for h in _hooks.get(event, []):
		await h.call(ctx)
	return ctx


## Synchronous variant for hot paths (AI scoring, ability lists). Handlers must not await.
func emit_sync(event: String, ctx: Dictionary) -> Dictionary:
	for h in _hooks.get(event, []):
		h.call(ctx)
	return ctx


# --- Ruleset forwarders ----------------------------------------------------------------
## Kept so modules and UI read naturally; the answers come from `ruleset`.

## 5e ability modifier (character creator, stat blocks). 5e-only helper.
static func mod(score: int) -> int:
	return RulesetDnd5e.ability_mod(score)


func proficiency(level: int) -> int:
	return ruleset.proficiency(level)


func skill_stat(skill: String) -> String:
	return str(ruleset.skills().get(skill, "str"))


func xp_for_level(level: int) -> int:
	return ruleset.xp_for_level(level)


func level_cap() -> int:
	return ruleset.level_cap()


## The ruleset's check die (d20 with advantage/disadvantage in 5e). Returns {"roll", "rolls"}.
func d20(advantage := false, disadvantage := false) -> Dictionary:
	return ruleset.roll_die(advantage, disadvantage)


## Check for a unit. Returns {"total", "roll", "rolls", "bonus", "success", "dc"}.
func check(u: Unit, skill_or_stat: String, dc: int, advantage := false, disadvantage := false) -> Dictionary:
	return ruleset.check(u, skill_or_stat, dc, advantage, disadvantage)


func pretty(skill: String) -> String:
	return ruleset.check_label(skill) if ruleset else skill.replace("_", " ").capitalize()


# --- Condition language ----------------------------------------------------------------
## Used by dialogue "if", clashes "when", and anywhere data needs a condition.
## Examples:  bandits_paid      !bandits_paid      not bandits_paid and gold >= 50
##            approval_wizard > 10 or (camps_made >= 2 and room_b_cleared)
## Unknown flags are false/0. Built-in names: gold, party_level, party_xp.

var _expr_cache: Dictionary = {}
var _ident := RegEx.create_from_string("[A-Za-z_][A-Za-z0-9_]*")
const _KEYWORDS := ["and", "or", "not", "true", "false"]


func eval(condition: String) -> bool:
	condition = condition.strip_edges()
	if condition == "":
		return true
	var src := condition.replace("&&", " and ").replace("||", " or ")
	src = RegEx.create_from_string("(?<![=!<>])=(?!=)").sub(src, "==", true)   # "loop=1" reads as "loop == 1"
	src = RegEx.create_from_string("!(?!=)").sub(src, " not ", true)
	var names: Array = []
	for m in _ident.search_all(src):
		var n := m.get_string()
		if n not in _KEYWORDS and n not in names:
			names.append(n)
	var key := src + "|" + ",".join(names)
	var e: Expression = _expr_cache.get(key)
	if e == null:
		e = Expression.new()
		if e.parse(src, PackedStringArray(names)) != OK:
			push_error("Bad condition '%s': %s" % [condition, e.get_error_text()])
			return false
		_expr_cache[key] = e
	# A flag compared with a number ("quest_toll == 0", "approval_wizard > 3") is a number:
	# unset counts as 0, true/false as 1/0. Bare flags ("room_a_cleared") stay true/false.
	var numeric := {}
	for n in names:
		if RegEx.create_from_string("\\b%s\\s*(==|!=|<=|>=|<|>)\\s*-?\\d|-?\\d\\s*(==|!=|<=|>=|<|>)\\s*%s\\b" % [n, n]).search(src):
			numeric[n] = true
	var values: Array = names.map(func(n):
		var v = _value(n)
		return int(v) if numeric.has(n) and (v is bool) else v)
	var result = e.execute(values)
	if e.has_execute_failed():
		push_error("Condition failed '%s': %s" % [condition, e.get_error_text()])
		return false
	return bool(result)


func _value(n: String):
	match n:
		"gold": return GameState.gold
		"party_xp": return GameState.party_xp
		"party_level": return GameState.party_level()
		"party_passive_perception":   # the best 10 + Perception among living party members (spotting hidden things)
			var best := 0
			for u in GameState.party_ref:
				if u.alive:
					best = maxi(best, 10 + u.check_bonus("perception"))
			return best
	if n.begins_with("party_class_"):   # party_class_druid: someone travelling (player included) has that class
		var want := n.substr(12)
		for u in GameState.party_ref:
			if is_instance_valid(u) and str(u.cls) == want:
				return true
		return false
	if n.begins_with("has_pick_"):   # has_pick_wayfinder: a living party member has that pick (custom ruleset effects)
		for u in GameState.party_ref:
			if is_instance_valid(u) and ruleset.has_pick(u, n.substr(9)):
				return true
		return false
	if n.begins_with("has_"):   # has_watch_key: the party carries at least one
		return GameState.count(n.substr(4)) > 0
	if n.begins_with("with_"):   # with_ranger: that companion is travelling with the player
		return n.substr(5) in GameState.party_ids()
	if n.begins_with("faction_") and not GameState.flags.has(n):   # faction affinity: unset = its default_affinity
		var fd = GameState.factions_db.get(n.substr(8), null)
		if fd is Dictionary:
			return int(fd.get("default_affinity", 0))
	var v = GameState.flags.get(n, false)
	return v
