class_name Unit
extends Node3D
## A party member, enemy or NPC. Billboard sprite + stats + simple path following.
## No physics body: picking is done in screen space, blocking via occupancy checks.

signal died(unit: Unit)
signal move_finished

var unit_id := ""            # key in units.json
var uid := ""                # unique per room, used for persistence
var display_name := ""
var faction := "party"       # party | enemy | neutral
var allegiance := ""         # story faction id (data/factions.json); "" = none
var group_tag := ""          # e.g. "bandits": dialogue can turn a whole group hostile
var hostile_flag := ""       # flag set when this unit turns hostile (persists in saves)
var ai_role := "aggressive"  # see ai_controller.gd
var dialogue_id := ""
var event_id := ""   # data/events id run when talked to (scripts/event_runner.gd)
var _reveal: RevealMarker     # "talk to me" highlight while the reveal key is held (main._update_reveal)
var sight_radius := 6.0

# Effective stats = base (units.json) + equipment + statuses. Never set these
# directly; change base/equipment/statuses and call recalc_stats().
var max_hp := 10
var hp := 10
var ac := 10
var speed := 9.0             # meters per turn
var str_mod := 0             # shortcuts for mod("str") / mod("dex")
var dex_mod := 0
var hit_bonus := 0           # added to attack rolls
var dmg_bonus := 0           # added to weapon damage
var spell_dmg_bonus := 0
var heal_bonus := 0
var attacks := 1             # weapon attacks per action (Extra Attack)
var crit_min := 20           # natural roll needed to crit with weapons
var scores: Dictionary = {}  # effective ability scores
var proficient_skills: Array = []
var proficient_saves: Array = []

# progression (party)
var cls := ""                # class id in classes.json ("" = monster/NPC)
var level := 1
var choices: Array = []      # chosen option ids from level-up choices
var asi: Dictionary = {}     # stat -> bonus from ability score increases
var uses: Dictionary = {}    # ability id (or pool id) -> uses left this long rest
var pools_max: Dictionary = {} # class resource pools (rage, focus, sorcery...) -> size at this level
var temp_hp := 0             # absorbs damage first (Wild Shape, Dark One's Blessing); not saved
var turn_flags: Dictionary = {}  # once-per-turn riders already used (sneak attack...), cleared each turn
var slots_max: Array = []    # spell slots per spell level (index 0 = 1st)
var slots_used: Array = []
var abilities: Array = []
var loadout: Array = []      # the player's pick of up to HOTBAR abilities for the wheel ([] = first ones)
const HOTBAR := 6
var resists: Array = []      # elements that deal half damage
var alive := true

var base: Dictionary = {}
const EQUIP_SLOTS := ["weapon", "ranged", "shield", "armor", "accessory"]
var equipment: Dictionary = {"weapon": "", "ranged": "", "shield": "", "armor": "", "accessory": ""}
var cantrips: Array = []     # chosen from data/spell_lists.json (classes with "spellcasting")
var prepared: Array = []     # leveled spells ready to cast; [] = never chosen -> auto_prepare()
var statuses: Array = []     # timed statuses: [{"id": String, "rounds": int}]
var loot: Dictionary = {}
var rs: Dictionary = {}      # ruleset-owned state, saved as-is (BRP: skill gains, experience checks, sanity)
var bag: Dictionary = {}     # non-party units carry their own consumables (party uses GameState.inventory)

# combat runtime
var movement_left := 0.0
var has_action := false
var has_bonus := false
var has_reaction := true
var _step_t := 0.0

# exploration runtime
var facing := Vector3(0, 0, -1)
var follow_target := Vector3.INF

var move_speed := 4.0
var _path := PackedVector3Array()
var _path_i := 0

var _sprite: Sprite3D
var _anim: SpriteAnimator
var _model: PSXProp   # units.json "model": a props.json id drawn instead of a sprite (awakened trees, statues)
var _shown_look: Dictionary = {}
# _anim: set when this unit has a sprite sheet (else placeholder art)
var _ring: MeshInstance3D


func setup(id: String, data: Dictionary) -> void:
	unit_id = id
	display_name = str(data.get("name", id))
	base = data
	cls = str(data.get("class", ""))
	level = int(data.get("level", 1))
	choices = data.get("choices", []).duplicate()   # level-1 picks (fighting style...) from units.json / the creator
	for l in range(1, level + 1):   # any choice still open up to this level: take the first option
		var opts: Array = class_def().get("levels", {}).get(str(l), {}).get("choose", [])
		if not opts.is_empty() and not opts.any(func(o): return o.get("id", "") in choices):
			choices.append(opts[0]["id"])
	for slot in data.get("equipment", {}):
		equipment[slot] = data["equipment"][slot]
	loot = data.get("loot", {}).duplicate()
	for k in data.get("items", {}):
		bag[k] = int(data["items"][k])
	sight_radius = float(data.get("sight", 6.0))
	recalc_stats()
	hp = max_hp
	_build_visuals(Color(str(data.get("color", "#cccccc"))), str(data.get("sprite", id)))
	update_label()


# --- Stats, equipment, statuses -----------------------------------------------

const STATS := ["str", "dex", "con", "int", "wis", "cha"]


func class_def() -> Dictionary:
	return Rules.ruleset.class_table().get(cls, {})   # 5e: classes.json; other rulesets: their own table


## Features unlocked so far: [{abilities, passives}] from class levels + chosen options,
## plus feats (origin feat from the background, feats taken at ASI levels: choices "feat:<id>").
# --- Spellcasting: known cantrips and prepared spells ----------------------------

## Spells this class can learn (spell_lists.json); [] for non-casters and monsters.
func spell_list() -> Array:
	if class_def().get("spellcasting", {}).is_empty():
		return []
	return GameState.spell_lists_db.get(cls, [])


## Highest spell level this unit has slots for (warlock: its pact slot level).
func max_spell_level() -> int:
	var table: Dictionary = class_def().get("slots", {})
	var row: Array = []
	for l in range(level, 0, -1):
		if table.has(str(l)):
			row = table[str(l)]
			break
	for i in range(row.size() - 1, -1, -1):
		if int(row[i]) > 0:
			return i + 1
	return 0


## How many cantrips / prepared spells (SRD tables in classes.json "spellcasting"), capped at what's learnable.
func spell_limits() -> Dictionary:
	var sc: Dictionary = class_def().get("spellcasting", {})
	var lv := {}
	for k in ["cantrips", "prepared"]:
		var n := 0
		for l in range(level, 0, -1):
			if sc.get(k, {}).has(str(l)):
				n = int(sc[k][str(l)])
				break
		lv[k] = mini(n, learnable(k == "cantrips").size())
	return lv


## The spells that could go in each list right now (cantrips, or leveled spells up to max_spell_level()).
func learnable(cantrip: bool) -> Array:
	var top := max_spell_level()
	return spell_list().filter(func(a):
		var sl := int(GameState.abilities_db.get(a, {}).get("slot", 0))
		return (sl == 0) if cantrip else (sl > 0 and sl <= top))


## Fill cantrips/prepared: the class's level grants first (the old fixed picks), then the list in order.
## Used for companions nobody has set up, older saves, and after a level up adds room.
func auto_prepare() -> void:
	var lim := spell_limits()
	var grants: Array = []
	var levels: Dictionary = class_def().get("levels", {})
	for l in range(1, level + 1):
		grants.append_array(levels.get(str(l), {}).get("abilities", []))
	for want_cantrip in [true, false]:
		var pool: Array = learnable(want_cantrip)
		var into: Array = cantrips if want_cantrip else prepared
		var cap: int = int(lim["cantrips" if want_cantrip else "prepared"])
		into.assign(into.filter(func(a): return a in pool))
		for a in grants.filter(func(g): return g in pool) + pool:
			if into.size() >= cap:
				break
			if a not in into:
				into.append(a)


## Set the spellbook (spell screen). Rejects over-limit or off-list picks.
func set_spells(new_cantrips: Array, new_prepared: Array) -> bool:
	var lim := spell_limits()
	var lc := learnable(true)
	var lp := learnable(false)
	if new_cantrips.size() > int(lim["cantrips"]) or new_prepared.size() > int(lim["prepared"]):
		return false
	if not new_cantrips.all(func(a): return a in lc) or not new_prepared.all(func(a): return a in lp):
		return false
	cantrips = new_cantrips.duplicate()
	prepared = new_prepared.duplicate()
	recalc_stats()
	return true


func class_features() -> Array:
	var out: Array = []
	for fid in base.get("feats", []) + choices.filter(func(c): return str(c).begins_with("feat:")).map(func(c): return str(c).substr(5)):
		var ft = GameState.feats_db.get(fid, {})
		if ft is Dictionary:
			out.append(ft)
	var levels: Dictionary = class_def().get("levels", {})
	for l in range(1, level + 1):
		var f: Dictionary = levels.get(str(l), {})
		out.append(f)
		for opt in f.get("choose", []):
			if opt.get("id", "") in choices:
				out.append(opt)
	return out


## Creator characters: the base look with equipped items' "visual" layered on top.
## items.json: "visual": {"armor": "plate", "colors": {"armor": "#8a8a99"}}
func current_look() -> Dictionary:
	var look: Dictionary = base.get("appearance", {}).duplicate(true)
	if look.is_empty():
		return look
	for slot in equipment:
		var v: Dictionary = GameState.item(str(equipment[slot])).get("visual", {})
		for k in v:
			if k == "colors":
				look["colors"].merge(v[k], true)
			else:
				look[k] = v[k]
	return look


func _refresh_look() -> void:
	if _anim == null or base.get("appearance", {}).is_empty():
		return
	var look := current_look()
	if look != _shown_look:
		_shown_look = look
		_anim.set_look(look)


func recalc_stats() -> void:
	var m := {"hp": 0, "ac": 0, "speed": 0.0, "hit": 0, "dmg": 0, "spell_dmg": 0, "heal_bonus": 0, "attacks": 0, "crit": 0,
		"hp_per_level": 0, "initiative": 0, "save": 0}
	for st in STATS:
		m[st] = 0
	var abil: Array = base.get("abilities", []).duplicate()
	var res: Array = base.get("resists", []).duplicate()   # species (creator) or monster resistances
	var passives: Array = base.get("passives", []).duplicate()   # monster traits (Pack Tactics, Regeneration...)
	var book: Array = spell_list()
	if not book.is_empty() and cantrips.is_empty() and prepared.is_empty():
		auto_prepare()
	for f in class_features():
		for a in f.get("abilities", []):
			if a not in abil and a not in book:   # list spells come from cantrips/prepared instead
				abil.append(a)
		passives.append_array(f.get("passives", []))
	for a in cantrips + prepared:
		if a not in abil and a in book:
			abil.append(a)
	for item_id in equipment.values():
		if item_id == "":
			continue
		var it := GameState.item(item_id)
		_add_mods(m, it.get("mods", {}))
		res.append_array(it.get("resist", []))
		for a in it.get("grants", []):
			if a not in abil:
				abil.append(a)
	_class_passives = passives
	for st_id in all_status_ids():
		var st: Dictionary = GameState.statuses_db.get(st_id, {})
		_add_mods(m, st.get("mods", {}))
		res.append_array(st.get("resist", []))
		for a in st.get("grants", []):   # e.g. Wild Shape's beast attacks
			if a not in abil:
				abil.append(a)
	# "quick" consumables (firebombs) appear as abilities while any are carried
	for item_id in carried():
		var ab := str(GameState.item(item_id).get("ability", ""))
		if ab != "" and ab not in abil and carried()[item_id] > 0:
			abil.append(ab)
	# rule modules can add abilities (e.g. Shove for everyone)
	var ctx := {"unit": self, "abilities": abil}
	Rules.emit_sync("unit_abilities", ctx)

	var base_scores: Dictionary = base.get("stats", {})
	for st in STATS:
		scores[st] = int(base_scores.get(st, 10)) + int(asi.get(st, 0)) + int(m[st])
	str_mod = mod("str")
	dex_mod = mod("dex")
	var cd := class_def()
	proficient_skills = cd.get("skills", []).duplicate() + (base["skills"] if base.get("skills") is Array else [])   # BRP stat blocks: a {skill: %} Dictionary
	proficient_saves = cd.get("saves", []).duplicate()
	if cd.is_empty():
		max_hp = int(base.get("hp", 10)) + int(m["hp"])
	else:
		var die := int(cd.get("hit_die", 8))
		var con := mod("con")
		max_hp = die + con + (level - 1) * (die / 2 + 1 + con) + int(m["hp"]) + int(m["hp_per_level"]) * level
	var armor: Dictionary = GameState.item(str(equipment.get("armor", ""))).get("armor", {})
	if armor.is_empty():
		ac = int(base.get("ac", 10)) + dex_mod + int(m["ac"])
	else:   # SRD armor: base + DEX (capped for medium, none for heavy)
		var cap := int(armor.get("dex_cap", 99))
		ac = int(armor["base"]) + mini(dex_mod, cap) + int(m["ac"])
	var ud = status_value("unarmored_defense")   # Barbarian (con), Monk (wis), Draconic Sorcerer (cha)
	if ud != null and armor.is_empty() and (str(ud) != "wis" or str(equipment.get("shield", "")) == ""):
		ac = max(ac, 10 + dex_mod + mod(str(ud)) + int(m["ac"]))
	initiative_bonus = int(m["initiative"])
	save_bonus_all = int(m["save"])
	speed = max(float(base.get("speed", 9.0)) + float(m["speed"]), 1.0)
	hit_bonus = int(m["hit"])
	dmg_bonus = int(m["dmg"])
	spell_dmg_bonus = int(m["spell_dmg"])
	heal_bonus = int(m["heal_bonus"])
	attacks = 1 + int(m["attacks"])
	crit_min = 20 - int(m["crit"])
	Rules.ruleset.recalc(self, m)   # non-5e rulesets derive their own health/defense/stats here
	abilities = abil
	resists = res
	hp = min(hp, max_hp)
	slots_max = []
	var table: Dictionary = cd.get("slots", {})
	for l in range(level, 0, -1):
		if table.has(str(l)):
			slots_max = table[str(l)].map(func(n): return int(n))
			break
	while slots_used.size() < slots_max.size():
		slots_used.append(0)
	pools_max = {}
	for pool in class_def().get("pools", {}):
		pools_max[pool] = pool_size(class_def()["pools"][pool])
		if not uses.has(pool):
			uses[pool] = pools_max[pool]
	for a in abilities:   # start with full per-rest uses for newly gained abilities
		var n := int(GameState.abilities_db.get(a, {}).get("uses", 0))
		if n > 0 and not uses.has(a):
			uses[a] = n
	_refresh_look()


var _class_passives: Array = []

var initiative_bonus := 0
var save_bonus_all := 0   # Aura of Protection and similar: added to every saving throw


## A pool's size at this level: {"1": 2, "3": 3} (by level), or "LEVEL", "PROF", "CHA"/"WIS"... (min 1), or "LEVELx5".
func pool_size(spec) -> int:
	if spec is Dictionary:
		var best := 0
		var n := 0
		for k in spec:
			if level >= int(k) and int(k) >= best:
				best = int(k)
				n = int(spec[k])
		return n
	var s := str(spec)
	var mult := 1
	if "x" in s:
		mult = int(s.split("x")[1])
		s = s.split("x")[0]
	match s:
		"LEVEL": return level * mult
		"PROF": return proficiency() * mult
	if s.to_lower() in STATS:
		return max(mod(s.to_lower()), 1) * mult
	return int(s) * mult


## Uses left of an ability: its pool (rage, focus...) if it has one, else its own per-rest count.
func uses_key(ability_id: String) -> String:
	return str(GameState.abilities_db.get(ability_id, {}).get("pool", ability_id))


func mod(stat: String) -> int:
	return Rules.ruleset.stat_mod(int(scores.get(stat, 10)))


func proficiency() -> int:
	return Rules.proficiency(level)


func spell_stat() -> String:
	var s := str(class_def().get("spell_stat", ""))
	return s if s != "" else ("int" if mod("int") >= mod("wis") else "wis")


func spell_dc() -> int:
	return Rules.ruleset.effect_dc(self)


## Bonus for a skill ("persuasion"), a save ("save_dex") or a raw stat ("str"): asks the ruleset.
func check_bonus(what: String) -> int:
	return Rules.ruleset.check_bonus(self, what)


func save_bonus(stat: String) -> int:
	return check_bonus("save_" + stat)


## Lowest free slot level (1-based) that can cast a spell of `spell_level`, or 0.
func free_slot(spell_level: int) -> int:
	for i in range(spell_level - 1, slots_max.size()):
		if int(slots_used[i]) < int(slots_max[i]):
			return i + 1
	return 0


func slots_text() -> String:
	var parts: Array = []
	for i in slots_max.size():
		parts.append("L%d %d/%d" % [i + 1, int(slots_max[i]) - int(slots_used[i]), int(slots_max[i])])
	return "  ".join(parts)


func can_use(ability_id: String) -> bool:
	var ab: Dictionary = GameState.abilities_db.get(ability_id, {})
	if int(ab.get("uses", 0)) > 0 and int(uses.get(ability_id, 0)) <= 0:
		return false
	if ab.has("pool") and int(uses.get(str(ab["pool"]), 0)) < int(ab.get("pool_cost", 1)):
		return false
	if ab.has("requires_status") and not all_status_ids().has(str(ab["requires_status"])):
		return false
	if int(ab.get("slot", 0)) > 0 and _innate(ability_id) == 0:
		return false   # a monster's per-day spell, used up
	if int(ab.get("slot", 0)) > 0 and _innate(ability_id) < 0 and free_slot(int(ab["slot"])) == 0:
		return false
	if not Rules.ruleset.can_use_ability(self, ability_id, ab):
		return false
	match str(ab.get("cost", "action")):
		"bonus": return has_bonus
		"free": return true
		"full": return has_action and has_bonus   # both quick actions (Lancer Barrage); no 5e ability uses it
	return has_action


## Why can_use is false, in a few words for the ability menus ("" = usable). in_combat=false checks only
## per-rest uses, like the hotbar does while exploring.
func use_block_reason(ability_id: String, in_combat := true) -> String:
	var ab: Dictionary = GameState.abilities_db.get(ability_id, {})
	if int(ab.get("uses", 0)) > 0 and int(uses.get(ability_id, 0)) <= 0:
		return "used up until you rest"
	if not in_combat:
		if int(ab.get("slot", 0)) > 0 and _innate(ability_id) == 0:
			return "used up today"
		if int(ab.get("slot", 0)) > 0 and _innate(ability_id) < 0 and free_slot(int(ab["slot"])) == 0:
			return "no level %d spell slot left" % int(ab["slot"])
		return ""
	if can_use(ability_id):
		return ""
	if ab.has("pool") and int(uses.get(str(ab["pool"]), 0)) < int(ab.get("pool_cost", 1)):
		return "not enough %s" % str(ab["pool"]).replace("_", " ")
	if ab.has("requires_status") and not all_status_ids().has(str(ab["requires_status"])):
		var st := str(ab["requires_status"])
		return "needs %s" % str(GameState.statuses_db.get(st, {}).get("name", st))
	if int(ab.get("slot", 0)) > 0 and _innate(ability_id) == 0:
		return "used up today"
	if int(ab.get("slot", 0)) > 0 and _innate(ability_id) < 0 and free_slot(int(ab["slot"])) == 0:
		return "no level %d spell slot left" % int(ab["slot"])
	if not Rules.ruleset.can_use_ability(self, ability_id, ab):
		return "not now"
	match str(ab.get("cost", "action")):
		"bonus": return "bonus action used"
		"full": return "needs action and bonus action"
	return "action used"


func spend(ability_id: String) -> void:
	var ab: Dictionary = GameState.abilities_db.get(ability_id, {})
	match str(ab.get("cost", "action")):
		"bonus": has_bonus = false
		"free": pass
		"full":
			has_action = false
			has_bonus = false
		_: has_action = false
	if int(ab.get("uses", 0)) > 0:
		uses[ability_id] = max(int(uses.get(ability_id, 0)) - 1, 0)
	if ab.has("pool"):
		uses[str(ab["pool"])] = max(int(uses.get(str(ab["pool"]), 0)) - int(ab.get("pool_cost", 1)), 0)
	if int(ab.get("slot", 0)) > 0 and _innate(ability_id) > 0:
		uses["innate:" + ability_id] = _innate(ability_id) - 1
	elif int(ab.get("slot", 0)) > 0 and _innate(ability_id) < 0:
		var s := free_slot(int(ab["slot"]))
		if s > 0:
			slots_used[s - 1] = int(slots_used[s - 1]) + 1


## Monsters cast from "spell_uses": {"hold_person": 1, "sacred_flame": 0 (= at will)} instead of slots.
## Returns uses left (999 at will), or -1 when the spell isn't innate (use slots).
func _innate(ability_id: String) -> int:
	var su: Dictionary = base.get("spell_uses", {})
	if not su.has(ability_id):
		return -1
	if int(su[ability_id]) <= 0:
		return 999
	return int(uses.get("innate:" + ability_id, int(su[ability_id])))


func long_rest() -> void:
	uses = {}
	slots_used = slots_used.map(func(_n): return 0)
	statuses = []
	recalc_stats()
	if not alive:
		revive(max_hp)
	heal(max_hp)
	Rules.ruleset.on_long_rest(self)


## Any active status with this key set (prone, asleep...).
func status_value(key: String):
	for st_id in all_status_ids():
		var st: Dictionary = GameState.statuses_db.get(st_id, {})
		if st.has(key):
			return st[key]
	return null


# --- Progression -----------------------------------------------------------------------

func can_level_up() -> bool:
	return Rules.ruleset.can_level_up(self)


## What the next level gives: {"abilities", "passives", "choose", "asi", "hp_gain"}.
func next_level_preview() -> Dictionary:
	var f: Dictionary = class_def().get("levels", {}).get(str(level + 1), {})
	var die := int(class_def().get("hit_die", 8))
	return {"abilities": f.get("abilities", []), "passives": f.get("passives", []), "choose": f.get("choose", []),
		"asi": f.get("asi", false), "hp_gain": die / 2 + 1 + mod("con")}


## choice_id: option picked (if the level has a choice). asi_stat: stat to raise (if ASI).
func level_up(choice_id := "", asi_stat := "") -> void:
	var p := next_level_preview()
	level += 1
	if choice_id != "":
		choices.append(choice_id)
	if p["asi"] and asi_stat.begins_with("feat:"):
		choices.append(asi_stat)   # a feat instead of the ability score increase
	elif p["asi"] and asi_stat != "":
		asi[asi_stat] = int(asi.get(asi_stat, 0)) + Rules.ruleset.asi_amount()
	if not spell_list().is_empty():
		auto_prepare()   # new room in the spellbook gets filled (change it on the Spells screen)
	var old_max := max_hp
	recalc_stats()
	heal(max_hp - old_max)


## Level up to `target` without asking: the first option of each choice, ASIs to the best stat
## under 20 (the class's highest). New games at a higher level, companions joining a stronger party.
## Party and its AI-run allies (faction "ally": lizardfolk who join you) fight on one side.
func party_side() -> bool:
	return faction == "party" or faction == "ally"


func catch_up(target: int) -> void:
	while level < target:
		var p := next_level_preview()
		var choice := str(p["choose"][0]["id"]) if not p["choose"].is_empty() else ""
		var best := ""
		for st in STATS:
			if scores[st] < 20 and (best == "" or scores[st] > scores[best]):
				best = st
		level_up(choice, best if p["asi"] else "")
	hp = max_hp


## Feats this unit can take at an ASI level: not already taken, requirements met.
func available_feats() -> Array:
	var taken: Array = base.get("feats", []) + choices.filter(func(c): return str(c).begins_with("feat:")).map(func(c): return str(c).substr(5))
	var has_style := choices.any(func(c): return str(c).begins_with("style_"))
	var out: Array = []
	for fid in GameState.feats_db:
		if fid.begins_with("_") or fid in taken:
			continue
		var f: Dictionary = GameState.feats_db[fid]
		if f.get("requires", "") == "fighting_style" and not has_style:
			continue
		if int(f.get("skills", 0)) > 0:
			continue   # Skilled needs a skill picker: creator only for now
		out.append(fid)
	return out


## What's on the ability wheel: the loadout (still-known abilities only), topped up in order to 6.
func hotbar() -> Array:
	var out: Array = loadout.filter(func(a): return a in abilities)
	if loadout.is_empty():
		for a in abilities:
			if out.size() >= HOTBAR:
				break
			if a not in out:
				out.append(a)
	return out.slice(0, HOTBAR)


func to_save() -> Dictionary:
	return {"level": level, "choices": choices, "asi": asi, "uses": uses, "slots_used": slots_used, "loadout": loadout,
		"cantrips": cantrips, "prepared": prepared, "rs": rs}


func from_save(d: Dictionary) -> void:
	level = int(d.get("level", level))
	choices = d.get("choices", []).duplicate()
	asi = {}
	for k in d.get("asi", {}):
		asi[k] = int(d["asi"][k])
	uses = {}
	for k in d.get("uses", {}):
		uses[k] = int(d["uses"][k])
	slots_used = d.get("slots_used", []).map(func(n): return int(n))
	loadout = d.get("loadout", []).duplicate()   # older saves: [] = default hotbar
	cantrips = d.get("cantrips", []).duplicate()   # older saves: [] = auto_prepare() picks
	prepared = d.get("prepared", []).duplicate()
	rs = d.get("rs", {}).duplicate(true)   # older saves: {} (no ruleset state)


func _add_mods(total: Dictionary, mods: Dictionary) -> void:
	for k in mods:
		total[k] = total.get(k, 0) + mods[k]


## Items this unit can use: the shared inventory for the party, its own bag otherwise.
func carried() -> Dictionary:
	return GameState.inventory if faction == "party" else bag


func consume(item_id: String) -> bool:
	if faction == "party":
		return GameState.remove_item(item_id)
	if int(bag.get(item_id, 0)) <= 0:
		return false
	bag[item_id] = int(bag[item_id]) - 1
	if bag[item_id] <= 0:
		bag.erase(item_id)
	recalc_stats()
	return true


## Passive statuses from equipment + timed ones.
func all_status_ids() -> Array:
	var ids: Array = []
	for item_id in equipment.values():
		if item_id != "":
			for p in GameState.item(item_id).get("passives", []):
				ids.append(p)
	ids.append_array(_class_passives)
	for s in statuses:
		ids.append(s["id"])
	return ids


func add_status(id: String, rounds: int) -> void:
	for s in statuses:
		if s["id"] == id:
			s["rounds"] = max(int(s["rounds"]), rounds)
			recalc_stats()
			return
	statuses.append({"id": id, "rounds": rounds})
	recalc_stats()


func remove_status(id: String) -> void:
	statuses = statuses.filter(func(s): return s["id"] != id)
	recalc_stats()


## An ability as this unit uses it. Abilities with "uses": "melee" / "ranged" take their dice,
## stat, range and magic bonus from the weapon in that slot (items.json "weapon").
## Without one they keep their own numbers (unarmed / innate attacks).
func ability(id: String) -> Dictionary:
	var ab: Dictionary = GameState.abilities_db.get(id, {})
	# a "weapon" attack with no damage of its own swings the equipped weapon (custom systems' form tables)
	var slot := str(ab.get("uses", "melee" if ab.get("weapon", false) and str(ab.get("damage", "")) == "" else ""))
	if slot == "":
		return ab
	var item_id := str(equipment.get("weapon" if slot == "melee" else slot, ""))
	var w: Dictionary = GameState.item(item_id).get("weapon", {})
	if w.is_empty() or (slot == "melee" and w.get("ranged", false)):
		return ab
	ab = ab.duplicate()
	var props: Array = w.get("props", [])
	var dice := str(w.get("damage", "1d4"))
	if "versatile" in props and str(equipment.get("shield", "")) == "" and w.has("versatile"):
		dice = str(w["versatile"])   # two hands on a versatile weapon
	var magic := int(w.get("magic", 0))
	ab["damage"] = dice + "+MOD" + ("+%d" % magic if magic > 0 else "")
	ab["magic"] = magic
	ab["stat"] = "dex" if w.get("ranged", false) else ("finesse" if "finesse" in props else "str")
	ab["name"] = str(GameState.item(item_id).get("name", ab.get("name", id)))
	if w.get("ranged", false) or "thrown" in props:
		ab["range"] = float(w.get("range", ab.get("range", 1.6))) if w.get("ranged", false) else float(ab.get("range", 1.6))
	elif "reach" in props:
		ab["range"] = 3.0
	ab["element"] = str(w.get("element", w.get("type", "")))   # slashing/piercing/bludgeoning, or a magic element
	return ab


## Puts `item_id` (from the shared inventory) in its slot; the old item goes back to the bag.
func equip(item_id: String) -> bool:
	var it := GameState.item(item_id)
	var slot := str(it.get("slot", ""))
	if not equipment.has(slot) or not GameState.remove_item(item_id):
		return false
	unequip(slot)
	if slot == "shield" and "two_handed" in GameState.item(str(equipment["weapon"])).get("weapon", {}).get("props", []):
		unequip("weapon")   # a shield needs a free hand
	if slot == "weapon" and "two_handed" in it.get("weapon", {}).get("props", []):
		unequip("shield")
	equipment[slot] = item_id
	recalc_stats()
	return true


func unequip(slot: String) -> void:
	if equipment.get(slot, "") != "":
		GameState.add_item(equipment[slot])
		equipment[slot] = ""
		recalc_stats()


## Start-of-turn effects (regen, burning) and timed status countdown.
## Returns log lines.
func tick_statuses() -> Array:
	var lines: Array = []
	if not alive:
		return lines
	for st_id in all_status_ids():
		var st: Dictionary = GameState.statuses_db.get(st_id, {})
		var e: Dictionary = st.get("on_turn_start", {})
		if e.has("heal") and hp < max_hp:
			var n := Dice.roll(str(e["heal"]))
			heal(n)
			lines.append("  %s: %s heals %d" % [display_name, st.get("name", st_id), n])
		if e.has("damage"):
			var n := Dice.roll(str(e["damage"]))
			lines.append("  %s: %s deals %d" % [display_name, st.get("name", st_id), n])
			take_damage(n, str(e.get("element", "")))
	var expired: Array = []
	for s in statuses:
		s["rounds"] = int(s["rounds"]) - 1
		if s["rounds"] <= 0:
			expired.append(s["id"])
	for id in expired:
		remove_status(id)
		lines.append("  %s: %s wears off" % [display_name, GameState.statuses_db.get(id, {}).get("name", id)])
	return lines


func mod_for(stat: String) -> int:
	if stat == "spell":
		return mod(spell_stat())
	if stat == "finesse":   # finesse weapons: the better of STR and DEX
		return maxi(mod("str"), mod("dex"))
	return mod(stat)


func initiative_mod() -> int:
	return dex_mod + initiative_bonus


# --- Movement ------------------------------------------------------------------

func follow_path(path: PackedVector3Array) -> void:
	if not alive:   # downed units don't take move orders
		return
	_path = path
	_path_i = 1 if path.size() > 1 else path.size()


## Await this in combat: returns after the unit reaches the end of the path.
func move_along(path: PackedVector3Array) -> void:
	if path.size() < 2:
		return
	follow_path(path)
	await move_finished


## Stand on whatever floor is under the unit (platforms, ramps). Returns the drop in meters.
func snap_to_ground(from_height := 1.0) -> float:
	if not is_inside_tree():
		return 0.0
	var p := global_position
	var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, from_height, 0), p + Vector3(0, -6, 0))
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return 0.0
	var y: float = hit["position"].y
	var drop := p.y - y
	global_position = Vector3(p.x, y, p.z)
	return drop


func is_moving() -> bool:
	return _path_i < _path.size()


func stop() -> void:
	var was_moving := is_moving()
	_path = PackedVector3Array()
	_path_i = 0
	if was_moving:
		move_finished.emit()


func _process(delta: float) -> void:
	if _path_i >= _path.size():
		return
	var target := _path[_path_i]
	var to := target - global_position
	to.y = 0.0
	var step := move_speed * delta
	if to.length() <= step:
		global_position = Vector3(target.x, global_position.y, target.z)
		_path_i += 1
		if _path_i >= _path.size():
			move_finished.emit()
	else:
		facing = to.normalized()
		global_position += facing * step
	snap_to_ground()
	_step_t -= delta
	if _step_t <= 0.0 and faction == "party":
		_step_t = 0.38 if move_speed > 3.0 else 0.6
		Audio.sfx("step", -6.0 if move_speed > 3.0 else -14.0)
	if _anim:
		_anim.facing = facing
		_anim.moving = _path_i < _path.size()
	elif _model and facing.length() > 0.01:
		_model.rotation.y = lerp_angle(_model.rotation.y, atan2(facing.x, facing.z), minf(1.0, delta * 8.0))
		if _path_i < _path.size():   # a lumbering sway while walking
			_model.rotation.z = sin(Time.get_ticks_msec() / 160.0) * 0.06


# --- Health --------------------------------------------------------------------

## Returns the damage actually taken (after resistances).
func take_damage(amount: int, element := "") -> int:
	if not alive:
		return 0
	var phys: bool = element == "" or element in ["slashing", "piercing", "bludgeoning"]
	var immune: Array = base.get("immune", [])
	if (element != "" and element in immune) or (phys and "physical" in immune):
		amount = 0   # monsters: "immune": ["poison", "physical"]
	elif (element != "" and element in resists) or (phys and "physical" in resists):
		amount = amount / 2   # "physical" = weapon damage (Rage)
	elif (element != "" and element in base.get("vulnerable", [])) or (phys and "physical" in base.get("vulnerable", [])):
		amount = amount * 2
	if temp_hp > 0 and amount > 0:
		var soak: int = min(temp_hp, amount)
		temp_hp -= soak
		amount -= soak
	var hp_before := hp
	hp = max(hp - amount, 0)
	if amount > 0:
		hit_flash()
		for st in statuses.duplicate():
			if GameState.statuses_db.get(st["id"], {}).get("break_on_damage", false):
				remove_status(st["id"])
	update_label()
	if amount > 0:
		Rules.ruleset.on_harm_taken(self, amount)
	if hp <= 0 and Rules.ruleset.on_zero_hp(self, maxi(amount - hp_before, 0)):
		update_label()   # the ruleset kept it standing (Lancer structure damage refills hp)
	elif hp <= 0:
		alive = false
		stop()
		if faction == "party" and _anim:
			_anim.downed = true
		elif faction == "party":
			_sprite.modulate = Color(0.4, 0.4, 0.4)
			_sprite.rotation_degrees.z = 90.0   # "downed"
		else:
			visible = false
		update_label()
		died.emit(self)
	return amount


func heal(amount: int) -> void:
	hp = min(hp + amount, max_hp)
	update_label()


func revive(new_hp: int) -> void:
	alive = true
	hp = clamp(new_hp, 1, max_hp)
	visible = true
	_sprite.modulate = Color.WHITE
	_sprite.rotation_degrees.z = 0.0
	if _anim:
		_anim.downed = false
	update_label()


# --- Visuals -------------------------------------------------------------------

## Text the HUD draws above this unit (at full resolution, not in the 320x240 view).
func label_text() -> String:
	return Rules.ruleset.unit_label(self)


func update_label() -> void:
	pass   # hook for later (floating damage numbers etc.)


## mode: "" (off) | "leader" | "turn" | "target"
func set_highlight(mode: String) -> void:
	_ring.visible = mode != ""
	var col := Color.WHITE
	match mode:
		"turn": col = Color("#ffd23f")
		"target": col = Color("#ff4f4f")
	(_ring.material_override as StandardMaterial3D).albedo_color = col


## Turn toward a point and play a one-shot animation (slash / spellcast / shoot).
## sound: an sfx id to play instead of the animation's own (an ability's "sfx"); "" = the default.
func act(anim: String, toward: Vector3, sound := "") -> void:
	var d := toward - global_position
	d.y = 0
	if d.length() > 0.01:
		facing = d.normalized()
	if _anim:
		_anim.facing = facing
		_anim.play_action(anim)
	elif _model and anim in ["slash", "thrust", "shoot", "spellcast"]:
		var tw := create_tween()
		tw.tween_property(_model, "position", facing * 0.5, 0.12)
		tw.tween_property(_model, "position", Vector3.ZERO, 0.2)
	if sound != "":
		Audio.sfx(sound)
		return
	match anim:
		"slash", "thrust": Audio.sfx("swing")
		"spellcast": Audio.sfx("cast")
		"shoot": Audio.sfx("shoot")


func hit_flash() -> void:
	if _anim:
		_anim.flash()
	elif _model:
		var tw := create_tween()
		tw.tween_property(_model, "rotation:x", 0.15, 0.06)
		tw.tween_property(_model, "rotation:x", 0.0, 0.15)


func _build_visuals(col: Color, sprite_id := "") -> void:
	var look: Dictionary = base.get("appearance", {})
	if base.has("model"):   # a 3D prop as the body: looks like scenery until it moves (False Appearance)
		_model = PSXProp.new()
		_model.collision = "walk_through"   # the unit itself is what gets clicked and pathed around
		_model.prop = str(base["model"])
		_model.scale = Vector3.ONE * float(base.get("scale", 1.0))
		_model.ready.connect(_seat_model)   # its mesh exists (and has world transforms) once it's in the tree
		add_child(_model)
		_sprite = Sprite3D.new()   # invisible stand-in; downed/modulate code still has a target
		add_child(_sprite)
		_build_ring()
		return
	if not look.is_empty() or SpriteAnimator.has_sheet(sprite_id):
		_anim = SpriteAnimator.new()
		if look.is_empty():
			_anim.setup(sprite_id)
			if base.has("scale"):
				_anim.set_height_scale(float(base["scale"]))
		else:
			_shown_look = current_look()
			_anim.setup_layered(_shown_look)
		_sprite = _anim
		add_child(_anim)
		add_child(Placeholder.blob_shadow(0.35))
		_build_ring()
		return
	_sprite = Sprite3D.new()
	_sprite.texture = Placeholder.character_texture(col)
	_sprite.pixel_size = 0.05                         # 16x24 px -> 0.8 x 1.2 m
	_sprite.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	_sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	_sprite.position.y = 0.6
	add_child(_sprite)

	add_child(Placeholder.blob_shadow(0.35))
	_build_ring()


## Model art (Kenney kits) often has its pivot off to one side: centre the mesh on the unit and stand it on the
## floor, so the body is where the unit (ring, label, clicks) is. units.json "hover" (m) lifts real flyers (drones).
func _seat_model() -> void:
	var v := _model.get_node_or_null("_prop_visual") as Node3D
	if v == null:
		return
	var box: AABB = PSXProp._aabb(v)
	var c := box.get_center()
	v.position = Vector3(-c.x, -box.position.y, -c.z) * v.scale + Vector3(0, float(base.get("hover", 0.0)), 0)


func _build_ring() -> void:
	_ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.32
	torus.outer_radius = 0.42
	torus.rings = 16
	torus.ring_segments = 4
	_ring.mesh = torus
	_ring.scale = Vector3(1, 0.15, 1)
	_ring.position.y = 0.03
	_ring.material_override = Placeholder.flat_material(Color.WHITE)
	_ring.visible = false
	add_child(_ring)


func set_revealed(on: bool) -> void:
	if on and _reveal == null:
		_reveal = RevealMarker.new(0.55, 2.3, "")
		add_child(_reveal)
	if _reveal:
		_reveal.visible = on
