class_name Factions
## Factions: data/factions.json {"_format": 1, "<id>": {"name", "default_affinity", "hostile_below",
## "friendly_above", "price_mod": {"hostile": 0.25, "neutral": 0.0, "friendly": -0.1}}}.
## Affinity is the number flag "faction_<id>" (unset = default_affinity), so dialogue ("add": {"faction_guild": -5}),
## events (Add to flag) and conditions ("faction_guild >= 10") use it like approval_<companion>.
## A character's faction is its "allegiance" (units.json, or a placed unit's Inspector field; the placed one wins).
## Attacking a member costs rules.json "factions" "attack_penalty" affinity; below hostile_below its members turn
## hostile (on room load, and at once in the current room). Shop prices: price() below.

const PREFIX := "faction_"


static func table() -> Dictionary:
	return GameState.factions_db


static func def(id: String) -> Dictionary:
	var d = table().get(id, {})
	return d if d is Dictionary else {}


static func affinity(id: String) -> int:
	return int(GameState.flags.get(PREFIX + id, int(def(id).get("default_affinity", 0))))


static func add(id: String, amount: int) -> void:
	if id != "" and amount != 0:
		GameState.add_flag(PREFIX + id, amount)
		ripple(id, amount)


## Esteem ripple (one level, no chain): factions whose "esteem" names `id` shift by amount * esteem/100 * rules.json
## factions.esteem_ripple. Only generated factions carry esteem, so hand-made ones are unaffected.
static func ripple(id: String, amount: int) -> void:
	var k := float(GameState.load_json("res://data/rules.json").get("factions", {}).get("esteem_ripple", 0.0))
	if k == 0.0:
		return
	for other in table():
		var od = table()[other]
		if od is Dictionary and od.get("esteem", {}).has(id):
			var d := roundi(amount * float(od["esteem"][id]) / 100.0 * k)
			if d != 0:
				GameState.add_flag(PREFIX + str(other), d)


## "hostile", "friendly" or "neutral" by the faction's thresholds.
static func standing(id: String) -> String:
	var d := def(id)
	if d.is_empty():
		return "neutral"
	var a := affinity(id)
	if d.has("hostile_below") and a < int(d["hostile_below"]):
		return "hostile"
	if d.has("friendly_above") and a > int(d["friendly_above"]):
		return "friendly"
	return "neutral"


static func is_hostile(id: String) -> bool:
	return id != "" and standing(id) == "hostile"


## Combat: a party-side unit attacks a faction member.
static func on_attack(user, target) -> void:
	if user == null or target == null or str(target.allegiance) == "" or not user.party_side() or target.party_side():
		return
	var pen := int(GameState.load_json("res://data/rules.json").get("factions", {}).get("attack_penalty", 5))
	add(str(target.allegiance), -pen)


## THE shop price function. base = the shop's stock price or the item price. buyer = the unit haggling
## (the party leader), or null. Returns {"price": int, "mult": float, "parts": ["CHA +2: -10%", ...]}.
## mult = 1 + stat part + faction part, clamped to rules.json "prices" min_mult..max_mult.
##   stat part = -stat_step * Rules.ruleset.price_modifier(buyer) when buying, +stat_step * modifier when selling
##   faction part = the shopkeeper faction's price_mod[standing] (buying), its negative (selling)
## Selling multiplies the shop's buy-back price (price * sell_ratio) the same way.
static func price(base: int, buyer, faction_id: String, selling := false) -> Dictionary:
	var cfg: Dictionary = GameState.load_json("res://data/rules.json").get("prices", {})
	var step := float(cfg.get("stat_step", 0.05))
	var lo := float(cfg.get("min_mult", 0.5))
	var hi := float(cfg.get("max_mult", 2.0))
	var parts: Array = []
	var mult := 1.0
	var sign_ := 1.0 if selling else -1.0
	if buyer != null:
		var m: int = Rules.ruleset.price_modifier(buyer)
		if m != 0:
			var p := sign_ * step * m
			mult += p
			parts.append("%s %+d: %+d%%" % [str(cfg.get("stat_label", "Charisma")), m, roundi(p * 100)])
	if faction_id != "" and not def(faction_id).is_empty():
		var st := standing(faction_id)
		var fm := float(def(faction_id).get("price_mod", {}).get(st, 0.0))
		if fm != 0.0:
			var p2 := -fm if selling else fm
			mult += p2
			parts.append("%s (%s, %d): %+d%%" % [str(def(faction_id).get("name", faction_id)), st, affinity(faction_id), roundi(p2 * 100)])
	var clamped := clampf(mult, lo, hi)
	if not is_equal_approx(clamped, mult):
		parts.append("capped at %d%%" % roundi(clamped * 100))
	var out := roundi(base * clamped)
	if base > 0:
		out = maxi(out, 1)
	return {"price": out, "mult": clamped, "parts": parts}
