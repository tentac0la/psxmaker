class_name MoveRules
## BG3-style free movement on a navmesh, measured in 0.5 m steps.
##
## The navmesh gives a geometric path. We resample it every STEP meters and charge
## STEP * surface multiplier per step (mud = 2x, etc). This is where per-unit and
## per-surface costs live, since the navmesh itself doesn't know about surfaces.

const STEP := 0.5
const UNIT_RADIUS := 0.6   # can't end a move closer than this to another unit


static func flat(p: Vector3) -> Vector3:
	return Vector3(p.x, 0.0, p.z)


static func flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## Points every STEP meters along the path (the leftover < STEP at the end is dropped,
## which is what snaps movement to 0.5 m increments).
static func resample(path: PackedVector3Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	if path.is_empty():
		return out
	out.append(path[0])
	var leftover := 0.0
	for i in range(1, path.size()):
		var a := path[i - 1]
		var b := path[i]
		var seg := flat_dist(a, b)   # horizontal meters; height comes along for the ride
		if seg <= 0.0001:
			continue
		var d := STEP - leftover
		while d <= seg:
			out.append(a.lerp(b, d / seg))
			d += STEP
		leftover = seg - (d - STEP)
	return out


## Returns:
##   points      - path the unit will actually walk (within budget, not ending on a unit)
##   cost        - movement spent for `points`
##   rest        - the unaffordable remainder (for drawing in red)
##   full_cost   - cost to reach the clicked destination
##   hazards     - hazardous Surfaces crossed by `points`
static func analyze(raw_path: PackedVector3Array, budget: float, surfaces: Array, is_occupied: Callable) -> Dictionary:
	var samples := resample(raw_path)
	var result := {"points": PackedVector3Array(), "cost": 0.0, "rest": PackedVector3Array(),
		"full_cost": 0.0, "hazards": []}
	if samples.size() < 2:
		return result

	var cum := 0.0
	var last_ok := 0
	var cost_ok := 0.0
	var step_hazards: Array = [[]]   # hazards per sample index
	for i in range(1, samples.size()):
		var mid := samples[i - 1].lerp(samples[i], 0.5)
		var mult := 1.0
		var hz: Array = []
		for s in surfaces:
			if not is_instance_valid(s) or not s.contains(mid):
				continue
			mult = max(mult, s.cost_multiplier())
			if s.is_hazard():
				hz.append(s)
		step_hazards.append(hz)
		cum += STEP * mult
		if cum <= budget + 0.001 and not is_occupied.call(samples[i]):
			last_ok = i
			cost_ok = cum

	result["full_cost"] = cum
	result["cost"] = cost_ok
	result["points"] = samples.slice(0, last_ok + 1)
	result["rest"] = samples.slice(last_ok)
	var hazards: Array = []
	for i in range(1, last_ok + 1):
		for s in step_hazards[i]:
			if s not in hazards:
				hazards.append(s)
	result["hazards"] = hazards
	return result
