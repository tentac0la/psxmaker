class_name WorldgenLines
## Lines for generated campaigns from the owner's line banks (data/worldgen/lines.json, shipped empty).
## A beat is {role: [lines]}; "*" lines suit any role. Slots like {npc}, {town}, {item}, {faction}, {quest},
## {place}, {giver}, {player} are filled from `slots`. With no line written yet the result is
## "[PLACEHOLDER <beat>/<role>]" followed by the optional bracketed `pointer` (mechanical guidance:
## where to go, what to do), so a generated world stays playable before the owner writes anything.

const PATH := "res://data/worldgen/lines.json"


static func bank() -> Dictionary:
	return CampaignGen._read(PATH)


## One line for `beat` spoken by `role`. `key` picks the line (same key, same line).
static func pick(beat: String, role: String, key: String, slots: Dictionary = {}, pointer := "", lines: Dictionary = {}) -> String:
	var b: Dictionary = (lines if not lines.is_empty() else bank()).get(beat, {})
	var pool: Array = b.get(role, [])
	if pool.is_empty():
		pool = b.get("*", [])
	if pool.is_empty():
		return "[PLACEHOLDER %s/%s]%s" % [beat, role if role != "" else "*", (" (%s)" % pointer) if pointer != "" else ""]
	return fill(str(pool[absi(hash(key)) % pool.size()]), slots)


## Replaces {slot} with its value.
static func fill(text: String, slots: Dictionary) -> String:
	for k in slots:
		text = text.replace("{%s}" % k, str(slots[k]))
	return text


## Problems in the line banks: beats must be {role: [strings]}.
static func validate() -> Array:
	var p: Array = []
	var b := bank()
	for beat in b:
		if str(beat).begins_with("_"):
			continue
		if not b[beat] is Dictionary:
			p.append("worldgen/lines.json %s: must be {role: [lines]}" % beat)
			continue
		for role in b[beat]:
			if not b[beat][role] is Array or not (b[beat][role] as Array).all(func(x): return x is String):
				p.append("worldgen/lines.json %s/%s: must be a list of strings" % [beat, role])
	return p
