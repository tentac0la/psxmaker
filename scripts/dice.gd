class_name Dice
## Dice expressions like "1d20", "2d6+1", "3".


static func roll(expr: String) -> int:
	var total := 0
	for part in _parts(expr):
		if "d" in part:
			var bits := part.split("d")
			var n := 1 if bits[0] == "" else int(bits[0])
			var sides := int(bits[1])
			for i in n:
				total += randi_range(1, sides)
		else:
			total += int(part)
	return total


static func average(expr: String) -> float:
	var total := 0.0
	for part in _parts(expr):
		if "d" in part:
			var bits := part.split("d")
			var n := 1 if bits[0] == "" else int(bits[0])
			total += n * (int(bits[1]) + 1) / 2.0
		else:
			total += float(part)
	return total


## Tests only: when > 0, every d20 rolls this (scripts/tests/cellar_test.gd).
static var forced_d20 := 0


static func d20() -> int:
	if forced_d20 > 0:
		return forced_d20
	return randi_range(1, 20)


static func _parts(expr: String) -> PackedStringArray:
	return expr.replace(" ", "").replace("-", "+-").split("+", false)
