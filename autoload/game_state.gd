extends Node

signal inventory_changed
signal xp_changed
signal approval_changed(who: String, delta: int)
signal quest_changed(quest_id: String, stage: int)
signal quest_announce(quest_id: String, text: String)   # data/quests/<id>.json: started, stage changed, done, failed
## Global game state: flags, data tables, per-room persistence, save/load.
## Everything that must survive a room change or a save lives here.

const SAVE_DIR := "user://saves/"
const LEGACY_SAVE := "user://save.json"
const SAVE_VERSION := 7   # v5: campaign context + the active system/pack; v6: quest_log (staged quests); v7: crime
const RULESET_TO_SYSTEM := {"shoes": "shoes", "ironsworn": "ironsworn", "brp": "brp", "fate": "msr", "fitd": "fitd", "lancer": "ln"}   # old ruleset id -> data/systems/<id> (migrate)
const SLOTS := ["1", "2", "3", "4", "5", "6"]   # manual slots; plus "auto" and "quick"

var playtime := 0.0          # seconds, saved
var pending_load := ""       # set by the title screen: main loads this slot on start

var flags: Dictionary = {}
var current_room: String = "room_a"
var start_spawn := "start"
var skip_intro := false   # a test build that starts in a room (PSX Room > Export): no adventure intro card
var adventure := ""             # adventures.json id this game started from ("" = start.json alone)
var next_adventure := ""
var campaign := ""              # campaigns.json id while a campaign runs ("" = a lone adventure)
var campaign_path: Array = []   # adventure ids of the chapters played so far, in order
var campaign_done := false      # the campaign reached "end"
var credits_campaign := ""      # set at a campaign's end: the Credits screen lists its chapters first
var credits_music := ""         # music for the credits after an adventure ends ("" = title music)
var show_credits_next := false   # an adventure just ended: the title screen opens the credits        # picked on the title screen, used by the next reset()
var ruleset := ""               # ruleset id this game runs on (adventure "ruleset" or rules.json; --ruleset overrides)
var start_level := 1            # new-game party level (adventures.json "level")
const MAX_COMPANIONS := 3
var roster: Array = []          # recruited companion ids (start.json "roster" + recruits)
var active: Array = []          # companions travelling with the player, in order
var allies: Array = []         # AI-run helpers travelling with the party: [{"id": unit id, "hp": int}]
var bench: Dictionary = {}      # companion id -> its saved state while it waits at camp   # new game: SpawnPoint name in the start room (start.json)
var room_state: Dictionary = {}   # room_id -> {"dead": [uid...], "used": [uid...]}
var party_saved: Array = []       # filled by load_game(): [{id, hp, pos:[x, z]}]

var units_db: Dictionary = {}
var abilities_db: Dictionary = {}
var surfaces_db: Dictionary = {}
var interactables_db: Dictionary = {}
var items_db: Dictionary = {}
var statuses_db: Dictionary = {}

var inventory: Dictionary = {}    # item id -> quantity (shared by the party)
var gold := 0                     # "gold" also works as an item id in loot/contents
var shops_db: Dictionary = {}
var sprites_db: Dictionary = {}
var classes_db: Dictionary = {}
var spell_lists_db: Dictionary = {}   # class -> spells it can learn/prepare
var appearance_db: Dictionary = {}
var icons_db: Dictionary = {}
var feats_db: Dictionary = {}
var backgrounds_db: Dictionary = {}
var deities_db: Dictionary = {}
var assets_db: Dictionary = {}
var player_def: Dictionary = {}   # the creator-made protagonist (units_db["player"] while set)
var quests_db: Dictionary = {}
var factions_db: Dictionary = {}  # data/factions.json (scripts/factions.gd)
var quest_files: Dictionary = {}  # data/quests/<id>.json (staged quests, scripts/quest_book.gd)
var quest_log: Dictionary = {}    # quest id -> {"stage": int index, "objectives": [bool...]}; saved
var crime: Dictionary = {}        # city id -> {wanted, jailed, escaped, confiscated {items, gold}} (scripts/city/crime.gd); saved
var _quest_guard := false
var party_xp := 0                 # shared by the whole party (BG3-style)
var party_ref: Array = []         # live party units (set by main) for party_level()
var shop_stock: Dictionary = {}   # shop id -> {item: qty}; created on first visit


func _ready() -> void:
	load_content()
	inventory_changed.connect(_auto_quests)
	reset()


## Reads every data table (again: after a campaign was generated in this run, scripts/tests/worldgen_test.gd).
func load_content() -> void:
	units_db = load_json("res://data/units.json")
	abilities_db = load_json("res://data/abilities.json")
	surfaces_db = load_json("res://data/surfaces.json")
	interactables_db = load_json("res://data/interactables.json")
	items_db = load_json("res://data/items.json")
	statuses_db = load_json("res://data/statuses.json")
	shops_db = load_json("res://data/shops.json")
	sprites_db = load_json("res://data/sprites.json")
	classes_db = load_json("res://data/classes.json")
	spell_lists_db = load_json("res://data/spell_lists.json")
	appearance_db = load_json("res://data/appearance.json")
	icons_db = load_json("res://data/icons.json")
	feats_db = load_json("res://data/feats.json")
	backgrounds_db = load_json("res://data/backgrounds.json")
	deities_db = load_json("res://data/deities.json")
	assets_db = load_json("res://data/assets.json")
	quests_db = load_json("res://data/quests.json")
	quest_files = QuestBook.load_all()
	factions_db = load_json("res://data/factions.json")
	_merge_ruleset_content()


## New game: clear flags/rooms and load the starting inventory.
## Explore music for a room, first match wins: the adventure's "room_music"[room]; the room's own
## "music" if it names a real track other than the generic "explore"; the adventure's "music"; "explore".
func explore_music(room_id: String, room_music: String) -> String:
	var adv: Dictionary = adventures().get(adventure, {}) if adventure != "" else {}
	var per_room: Dictionary = adv.get("room_music", {})
	if per_room.has(room_id):
		return str(per_room[room_id])
	var ring := str(adv.get("room_rings", {}).get(room_id, ""))   # regional music: room -> ring -> track
	if ring != "" and adv.get("ring_music", {}).has(ring):
		return str(adv["ring_music"][ring])
	var tracks: Dictionary = load_json("res://data/audio.json").get("music", {})
	if room_music != "" and room_music != "explore" and tracks.has(room_music):
		return room_music
	return str(adv.get("music", "explore"))


## Crossfade seconds between room tracks: the adventure's "music_fade" (default 1.0).
func music_fade() -> float:
	var adv: Dictionary = adventures().get(adventure, {}) if adventure != "" else {}
	return float(adv.get("music_fade", 1.0))


## Battle music: the adventure's "combat_music", else the shared "combat" theme.
func combat_music() -> String:
	var adv: Dictionary = adventures().get(adventure, {}) if adventure != "" else {}
	return str(adv.get("combat_music", "combat"))


## Named sound moments an adventure can re-score with adventures.json "sfx": {slot: sfx id}.
## "" = silent by default. Play one with Audio.slot("<slot>").
const SFX_SLOTS := {
	"combat_start": "orchestra_hit_minor", "combat_end": "orchestra_hit_major", "defeat": "",
	"level_up": "level_up", "turn_start": "", "spotted": "spotted", "door": "door",
	"chest": "chest", "menu": "blip",
}


## The sfx id for a named moment: the adventure's "sfx"[slot], else SFX_SLOTS[slot].
func sfx_slot(slot: String) -> String:
	var adv: Dictionary = adventures().get(adventure, {}) if adventure != "" else {}
	var over: Dictionary = adv.get("sfx", {}) if adv.get("sfx") is Dictionary else {}
	if over.has(slot):
		return str(over[slot])
	return str(SFX_SLOTS.get(slot, ""))


## New game from start.json, with an adventures.json entry's fields laid over it.
func reset(adv := "") -> void:
	var start := load_json("res://data/start.json")
	if adv == "":
		adv = next_adventure
	adventure = adv
	if adv != "":
		start.merge(adventure_data(adv), true)
	Rules.use_ruleset(str(start.get("ruleset", "")))
	ruleset = Rules.ruleset.id
	start_level = int(start.get("level", 1))
	flags = start.get("flags", {}).duplicate()
	current_room = str(start.get("room", "room_a"))
	start_spawn = str(start.get("spawn", "start"))
	room_state = {}
	party_saved = []
	inventory = start.get("inventory", {}).duplicate()
	playtime = 0.0
	set_player({})
	if str(start.get("player", "")) != "" and units_db.has(str(start["player"])):   # a pregenerated protagonist (adventures.json "player")
		var pd: Dictionary = units_db[str(start["player"])].duplicate(true)
		pd["from_unit"] = str(start["player"])
		set_player(pd)
	for k in inventory:
		inventory[k] = int(inventory[k])
	gold = int(start.get("gold", 0))
	shop_stock = {}
	party_xp = 0
	if start_level > 1:   # enough XP for that level
		var th: Array = load_json("res://data/rules.json").get("xp_thresholds", [0])
		party_xp = int(th[mini(start_level, th.size()) - 1])
	active = start.get("companions", []).duplicate()
	roster = start.get("roster", []).duplicate()
	for c in active:
		if c not in roster:
			roster.append(c)
	bench = {}
	allies = []
	quest_log = {}
	crime = {}


# --- Inventory ---------------------------------------------------------------

func item(id: String) -> Dictionary:
	return items_db.get(id, {})


func count(id: String) -> int:
	if id == "gold":
		return gold
	return int(inventory.get(id, 0))


func item_name(id: String) -> String:
	return "Gold" if id == "gold" else str(item(id).get("name", id))


func add_item(id: String, qty := 1) -> void:
	if id == "gold":
		gold += qty
		inventory_changed.emit()
		return
	if not items_db.has(id):
		push_warning("Unknown item: " + id)
		return
	inventory[id] = count(id) + qty
	inventory_changed.emit()


func remove_item(id: String, qty := 1) -> bool:
	if count(id) < qty:
		return false
	if id == "gold":
		gold -= qty
		inventory_changed.emit()
		return true
	inventory[id] = count(id) - qty
	if inventory[id] <= 0:
		inventory.erase(id)
	inventory_changed.emit()
	return true


## Ruleset content packs: data/rulesets/<id>/units, abilities, items and statuses .json are merged into
## the matching tables at boot whatever ruleset is active (their ids carry the ruleset prefix,
## e.g. "brp_soldier"), so rooms, saves and the validator see one table.
func _merge_ruleset_content() -> void:
	for pair in [["units", units_db], ["abilities", abilities_db], ["items", items_db], ["statuses", statuses_db]]:
		var into: Dictionary = pair[1]
		into.merge(GameData.content(pair[0]), false)   # GameData.content: the one pack loader (packs/ subfolders too)


const ADVENTURES := "res://data/adventures.json"
var _adv_cache: Dictionary = {}
var _adv_mtime := -1


## data/adventures.json, parsed once (re-read if the file changes, e.g. a pack install). Read-only:
## duplicate before changing it.
func adventures() -> Dictionary:
	var mt := FileAccess.get_modified_time(ADVENTURES) if FileAccess.file_exists(ADVENTURES) else 0
	if mt != _adv_mtime or _adv_cache.is_empty():
		_adv_cache = load_json(ADVENTURES)
		_adv_mtime = mt
	return _adv_cache


## One adventures.json entry (a deep copy). id "" = the running adventure, else the one about to start
## (next_adventure, for the creator and title screen); {} when there is none.
func adventure_data(id := "") -> Dictionary:
	if id == "":
		id = adventure if adventure != "" else next_adventure
	if id == "":
		return {}
	var ad = adventures().get(id, {})
	return ad.duplicate(true) if ad is Dictionary else {}


func load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("Missing data file: " + path)
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		return DataFormats.migrate(DataFormats.kind_of(path), parsed)   # older data formats upgrade on load
	push_error("Bad JSON in " + path)
	return {}


# --- Flags -------------------------------------------------------------------

func get_flag(flag_name: String, default_value = false):
	return flags.get(flag_name, default_value)


func set_flag(flag_name: String, value = true) -> void:
	var old = flags.get(flag_name, null)
	flags[flag_name] = value
	Rules.flag_changed.emit(flag_name, value)
	for qid in quests_db:
		if qid.begins_with("_"):
			continue
		if quests_db[qid].get("flag", "") == flag_name and old != value and typeof(value) in [TYPE_INT, TYPE_FLOAT]:
			quest_changed.emit(qid, int(value))
	_auto_quests()


## Quest stage rules from quests.json ("auto"), re-checked after every flag change.
func _auto_quests() -> void:
	if _quest_guard:
		return
	_quest_guard = true
	for qid in quests_db:
		if qid.begins_with("_"):
			continue
		var q: Dictionary = quests_db[qid]
		var f := str(q.get("flag", ""))
		for rule in q.get("auto", []):
			var cur := int(flags.get(f, 0))
			var st := int(rule.get("stage", 0))
			if cur == 99 or cur == -1:
				break
			if (st > cur or st == -1) and Rules.eval(str(rule.get("when", "false"))):
				set_flag(f, st)
	QuestBook.update(self)
	_quest_guard = false


## "sheet:name" or "sheet:index" (data/icons.json) -> AtlasTexture, or null.
func icon(ref: String) -> Texture2D:
	var parts := ref.split(":")
	if parts.size() != 2 or not icons_db.has(parts[0]):
		return null
	var sh: Dictionary = icons_db[parts[0]]
	var idx: int = int(sh.get("names", {}).get(parts[1], int(parts[1]) if parts[1].is_valid_int() else -1))
	var path := str(sh.get("texture", ""))
	if idx < 0 or not ResourceLoader.exists(path):
		return null
	var sz: int = int(sh["size"][0])
	var cols: int = int(sh.get("columns", 1))
	var at := AtlasTexture.new()
	at.atlas = load(path)
	at.region = Rect2((idx % cols) * sz, (idx / cols) * sz, sz, sz)
	return at


func item_icon(item_id: String) -> Texture2D:
	return icon(str(item(item_id).get("icon", "")))


## Install the protagonist (from the creator or a save). {} = none.
func set_player(def: Dictionary) -> void:
	player_def = def.duplicate(true)
	if player_def.is_empty():
		units_db.erase("player")
	else:
		units_db["player"] = player_def


## A protagonist for test runs and old saves: the companion of that class, made into "player".
func default_player(cls := "fighter") -> Dictionary:
	var c: Dictionary = units_db.get(cls, {}).duplicate(true)
	if c.is_empty():   # a class with no companion: build one from the class data
		var cd: Dictionary = Rules.ruleset.class_table().get(cls, {})
		c = {"class": cls, "level": 1, "ac": 10, "speed": 9, "color": "#e8d27a", "stats": cd.get("preset", {}).duplicate(),
			"equipment": cd.get("equipment", {}).duplicate(), "background": "soldier", "feats": ["savage_attacker"]}
	if units_db.has(cls):
		c["from_unit"] = cls   # this unit became the player: don't also bring it along (see available())
	c.erase("sprite")
	c["name"] = "Hero"
	c["appearance"] = Appearance.default_look()
	return c


## Party unit ids: the player first, then the companions from start.json minus the player's own unit.
func party_ids() -> Array:
	if player_def.is_empty():
		return active.slice(0, MAX_COMPANIONS + 1)
	return ["player"] + active.filter(func(c): return available(c)).slice(0, MAX_COMPANIONS)


## A recruited companion the player can take along: anyone but the unit the player was made from
## (default_player marks it "from_unit"). Companions of the same class are fine.
func available(id: String) -> bool:
	return id in roster and (player_def.is_empty() or id != str(player_def.get("from_unit", "player")))


## Adds a companion to the roster (dialogue event "recruit"). Joins the party if there's room.
## Returns "joined", "camp" (waits at camp) or "" (already recruited / unknown).
func recruit(id: String) -> String:
	if id in roster or not units_db.has(id):
		return ""
	roster.append(id)
	if party_ids().size() - (0 if player_def.is_empty() else 1) < MAX_COMPANIONS:
		active.append(id)
		return "joined"
	return "camp"


func quest_stage(qid: String) -> int:
	return int(flags.get(str(quests_db.get(qid, {}).get("flag", "")), 0))


## Approval reactions from dialogue: {"wizard": 2, "paladin": -1}. Only companions travelling
## with the player see it happen, so only they react. Clamped to rules.json approval min/max.
func approve(changes: Dictionary) -> void:
	var cfg: Dictionary = load_json("res://data/rules.json").get("approval", {})
	var here: Array = party_ids()
	for key in changes:
		var who := str(key).trim_prefix("approval_")   # tolerate flag-style keys ("approval_wizard")
		if who not in here or who == "player":
			continue
		var cur := int(flags.get("approval_" + str(who), 0))
		var nv := clampi(cur + int(changes[key]), int(cfg.get("min", -20)), int(cfg.get("max", 20)))
		if nv != cur:
			add_flag("approval_" + str(who), nv - cur)


## "devoted" / "friendly" / "neutral" / "wary" / "hostile" (rules.json approval tiers).
func approval_mood(who: String) -> String:
	var v := int(flags.get("approval_" + who, 0))
	var tiers: Dictionary = load_json("res://data/rules.json").get("approval", {}).get("tiers", {"neutral": -999})
	var best := ""
	var best_min := -99999
	var lowest := 99999
	for t in tiers:   # below every tier = the lowest one
		if int(tiers[t]) < lowest:
			lowest = int(tiers[t])
			best = str(t)
	for t in tiers:
		if v >= int(tiers[t]) and int(tiers[t]) >= best_min:
			best = str(t)
			best_min = int(tiers[t])
	return best


## A companion at or below leave_at walks out: off the roster for good (flag left_<id>).
func should_leave(who: String) -> bool:
	return who in roster and int(flags.get("approval_" + who, 0)) <= int(load_json("res://data/rules.json").get("approval", {}).get("leave_at", -10))


## Adds to a numeric flag (approval, counters...).
func add_flag(flag_name: String, amount := 1) -> void:
	var base := int(flags.get(flag_name, 0))
	if not flags.has(flag_name) and flag_name.begins_with("faction_"):   # unset faction affinity starts at its default
		base = int(factions_db.get(flag_name.substr(8), {}).get("default_affinity", 0))
	set_flag(flag_name, base + amount)
	if flag_name.begins_with("approval_"):
		approval_changed.emit(flag_name.substr(9), amount)


## Full condition language, see Rules.eval: "a and not b", "gold >= 50", "approval_wizard > 3".
func check(condition: String) -> bool:
	return Rules.eval(condition)


func add_xp(amount: int) -> void:
	if amount <= 0:
		return
	party_xp += amount
	xp_changed.emit()


func party_level() -> int:
	var best := 1
	for u in party_ref:
		best = max(best, u.level)
	return best


# --- Room persistence ----------------------------------------------------------

func room(id: String) -> Dictionary:
	if not room_state.has(id):
		room_state[id] = {"dead": [], "used": [], "drops": []}
	if not room_state[id].has("drops"):
		room_state[id]["drops"] = []   # [{uid, pos:[x,z], contents:{item: qty}}]
	return room_state[id]


# --- Shops ---------------------------------------------------------------------

func shop_stock_for(shop_id: String) -> Dictionary:
	if not shop_stock.has(shop_id):
		var stock: Dictionary = shops_db.get(shop_id, {}).get("stock", {})
		shop_stock[shop_id] = {}
		for k in stock:
			shop_stock[shop_id][k] = int(stock[k])
	return shop_stock[shop_id]


func mark_dead(room_id: String, uid: String) -> void:
	var r := room(room_id)
	if uid not in r["dead"]:
		r["dead"].append(uid)


func mark_used(room_id: String, uid: String) -> void:
	var r := room(room_id)
	if uid not in r["used"]:
		r["used"].append(uid)


func is_dead(room_id: String, uid: String) -> bool:
	return uid in room(room_id)["dead"]


func is_used(room_id: String, uid: String) -> bool:
	return uid in room(room_id)["used"]


# --- Save / load ---------------------------------------------------------------

func _process(delta: float) -> void:
	playtime += delta


func slot_path(slot: String) -> String:
	return SAVE_DIR + slot + ".json"


## Writes a save. slot: "1".."6", "auto", "quick". Keeps the previous file as .bak.
func save_game(party: Array, slot := "quick") -> void:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	var path := slot_path(slot)
	if FileAccess.file_exists(path):
		DirAccess.copy_absolute(path, path + ".bak")
	var p: Array = []
	for u in party:
		p.append({"id": u.unit_id, "hp": u.hp, "pos": [u.global_position.x, u.global_position.z],
			"equipment": u.equipment, "statuses": u.statuses, "progress": u.to_save()})
	var data := {"version": SAVE_VERSION, "adventure": adventure, "ruleset": ruleset, "system": system_key(),
		"campaign": {"id": campaign, "path": campaign_path, "done": campaign_done}, "player": player_def, "roster": roster, "active": active, "bench": bench, "allies": allies, "flags": flags, "room": current_room, "room_state": room_state, "party": p,
		"inventory": inventory, "gold": gold, "shop_stock": shop_stock, "party_xp": party_xp, "quest_log": quest_log, "crime": crime,
		"meta": {"time": Time.get_datetime_string_from_system(false, true), "unix": Time.get_unix_time_from_system(),
			"room": current_room, "level": party_level(), "playtime": int(playtime),
			"campaign": campaign, "chapter": adventure}}
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(data, "\t"))
	f.close()


func load_game(slot := "quick") -> bool:
	var path := slot_path(slot) if slot != "legacy" else LEGACY_SAVE
	if not FileAccess.file_exists(path):
		return false
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not d is Dictionary:
		return false
	d = migrate(d)
	ruleset = str(d.get("ruleset", ""))   # older saves: "" = rules.json default
	Rules.use_ruleset(ruleset)
	ruleset = Rules.ruleset.id
	playtime = float(d.get("meta", {}).get("playtime", 0))
	set_player(d.get("player", {}))
	flags = d.get("flags", {})
	current_room = d.get("room", "room_a")
	room_state = d.get("room_state", {})
	party_saved = d.get("party", [])
	adventure = str(d.get("adventure", ""))
	var camp: Dictionary = d.get("campaign", {})
	campaign = str(camp.get("id", ""))
	campaign_path = (camp.get("path", []) as Array).duplicate()
	campaign_done = bool(camp.get("done", false))
	apply_system_renames(d)
	roster = d.get("roster", [])
	active = d.get("active", [])
	bench = d.get("bench", {})
	allies = d.get("allies", [])
	inventory = {}
	for k in d.get("inventory", {}):
		inventory[k] = int(d["inventory"][k])
	gold = int(d.get("gold", 0))
	party_xp = int(d.get("party_xp", 0))
	quest_log = d.get("quest_log", {})
	crime = d.get("crime", {})
	shop_stock = {}
	var ss: Dictionary = d.get("shop_stock", {})
	for sid in ss:
		shop_stock[sid] = {}
		for k in ss[sid]:
			shop_stock[sid][k] = int(ss[sid][k])
	inventory_changed.emit()
	return true


## Upgrade older save formats. Add a step whenever you change what a save holds.
func migrate(d: Dictionary) -> Dictionary:
	var v := int(d.get("version", 1))
	# v3 adds "player" (creator character); older saves have none -> companions only
	if v < 2:
		# v1 (single save.json): no meta/version; party progress defaults are fine
		d["meta"] = d.get("meta", {"time": "", "unix": 0, "room": d.get("room", ""), "level": 1, "playtime": 0})
		v = 2
	if v < 3:
		v = 3
	if v < 4:   # v4: recruitable roster; older saves had the fixed start.json companions
		var start := load_json("res://data/start.json")
		d["active"] = start.get("companions", []).duplicate()
		d["roster"] = start.get("roster", []).duplicate()
		for c in d["active"]:
			if c not in d["roster"]:
				d["roster"].append(c)
		d["bench"] = {}
		v = 4
	if v < 5:   # v5: campaign context and the system/pack key; older saves are lone adventures
		d["campaign"] = {"id": "", "path": [], "done": false}
		d["system"] = ""
		v = 5
	if v < 6:   # v6: staged quests (data/quests/<id>.json); older saves have started none
		d["quest_log"] = d.get("quest_log", {})
		v = 6
	if v < 7:   # v7: city crime records (wanted, jailed, escaped, confiscated gear); older saves have none
		d["crime"] = d.get("crime", {})
		v = 7
	# Coded rulesets that became data systems (docs/system_format.md): the save keeps playing under "custom";
	# the adventure's "system" picks the system file. Not a format change, so no version bump.
	if RULESET_TO_SYSTEM.has(str(d.get("ruleset", ""))):
		var sysid: String = RULESET_TO_SYSTEM[str(d["ruleset"])]
		d["ruleset"] = "custom"
		if str(d.get("system", "")) == "" or not str(d["system"]).begins_with("custom/"):
			d["system"] = "custom/" + sysid
		if d.get("player", {}) is Dictionary and RULESET_TO_SYSTEM.has(str(d["player"].get("ruleset", ""))):
			d["player"]["ruleset"] = "custom"
	# The coded PbtA ruleset's packs became the systems data/systems/pbta_<pack> (system key "pbta/<pack>").
	if str(d.get("ruleset", "")) == "pbta":
		var key := str(d.get("system", ""))
		var pk := key.get_slice("/", 1) if key.begins_with("pbta/") else ""
		if pk == "":
			pk = str(load_json("res://data/adventures.json").get(str(d.get("adventure", "")), {}).get("system", "pbta_hunters")).trim_prefix("pbta_")
		d["ruleset"] = "custom"
		d["system"] = "custom/pbta_" + pk
		if d.get("player", {}) is Dictionary and str(d["player"].get("ruleset", "")) == "pbta":
			d["player"]["ruleset"] = "custom"
	d["version"] = v
	return d


## [{slot, meta}] for every existing save, newest first.
func list_saves() -> Array:
	var out: Array = []
	for slot in SLOTS + ["auto", "quick"]:
		var path := slot_path(slot)
		if FileAccess.file_exists(path):
			var d = JSON.parse_string(FileAccess.get_file_as_string(path))
			if d is Dictionary:
				out.append({"slot": slot, "meta": migrate(d).get("meta", {})})
	if FileAccess.file_exists(LEGACY_SAVE):
		out.append({"slot": "legacy", "meta": {"time": "(old save)", "unix": 0, "room": "", "level": 0, "playtime": 0}})
	out.sort_custom(func(a, b): return float(a["meta"].get("unix", 0)) > float(b["meta"].get("unix", 0)))
	return out


func has_save(slot := "") -> bool:
	if slot != "":
		return FileAccess.file_exists(slot_path(slot))
	return not list_saves().is_empty()


func latest_slot() -> String:
	var s := list_saves()
	return "" if s.is_empty() else str(s[0]["slot"])


# --- Systems and campaigns ---------------------------------------------------------------

## "<ruleset>" or "<ruleset>/<system or pack>": what decides whether a party can carry into the next chapter.
func system_key() -> String:
	var rs = Rules.ruleset
	if rs == null:
		return ruleset
	if rs.has_method("system_id"):
		return "%s/%s" % [rs.id, rs.system_id()]
	if rs.has_method("pack_id"):
		return "%s/%s" % [rs.id, rs.pack_id()]
	return str(rs.id)


## Resource renames recorded by Story > Systems (system.json "renames") applied to a save's units' rules state,
## so meters and stats keep their values under the new ids. Only for the custom ruleset.
func apply_system_renames(d: Dictionary) -> void:
	if not Rules.ruleset is RulesetCustom:
		return
	var renames: Array = (Rules.ruleset as RulesetCustom).sys().get("renames", [])
	if renames.is_empty():
		return
	var entries: Array = d.get("party", []).duplicate()
	var bn: Dictionary = d.get("bench", {})
	entries.append_array(bn.values())
	for e in entries:
		if e is Dictionary and e.get("progress", {}) is Dictionary and e.get("progress", {}).has("rs"):
			RulesetCustom.apply_renames(e["progress"]["rs"], renames)


## Starts campaign `id` at its start chapter (or `from_adv`): the next reset() plays that adventure.
func start_campaign(id: String, from_adv := "") -> void:
	var c := Campaign.get_campaign(id)
	campaign = id
	campaign_done = false
	var a := from_adv if from_adv != "" else Campaign.start_of(c)
	campaign_path = [a]
	next_adventure = a
	reset(a)


## Leaves campaign mode (title screen: a plain new game).
func clear_campaign() -> void:
	campaign = ""
	campaign_path = []
	campaign_done = false


func _state_snapshot(party: Array) -> Dictionary:
	var p: Array = []
	for u in party:
		p.append({"id": u.unit_id, "hp": u.hp, "pos": [0, 0], "equipment": u.equipment.duplicate(),
			"statuses": [], "progress": u.to_save()})
	return {"gold": gold, "inventory": inventory.duplicate(), "flags": flags.duplicate(true), "party_xp": party_xp,
		"start_level": start_level, "level": party_level(), "player": player_def.duplicate(true), "roster": roster.duplicate(),
		"active": active.duplicate(), "bench": bench.duplicate(true), "party": p, "key": system_key()}


## Moves the campaign on to chapter `to_adv`: starts that adventure (switching ruleset/system), then lays the
## carried state over it by the campaign's carry rules. Returns Campaign.carry_state's result (carry_party, notes).
func advance_campaign(to_adv: String, party: Array) -> Dictionary:
	var snap := _state_snapshot(party)
	var carry := Campaign.carry_for(Campaign.get_campaign(campaign), to_adv)
	next_adventure = to_adv
	reset(to_adv)
	var fresh := _state_snapshot([])
	fresh["party"] = []
	var r := Campaign.carry_state(snap, fresh, carry, items_db)
	gold = int(r["gold"])
	inventory = {}
	for k in r["inventory"]:
		inventory[str(k)] = int(r["inventory"][k])
	flags = r["flags"]
	party_xp = int(r["party_xp"])
	start_level = int(r["start_level"])
	if r.has("level_set"):
		var th: Array = load_json("res://data/rules.json").get("xp_thresholds", [0])
		party_xp = int(th[clampi(start_level, 1, th.size()) - 1])
	set_player(r["player"])
	roster = r["roster"]
	active = r["active"]
	bench = r["bench"]
	campaign_path.append(to_adv)
	inventory_changed.emit()
	return r
