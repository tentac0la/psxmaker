class_name Surface
extends Node3D
## DOS2-style ground surface (mud, oil, fire...). A flat disc; rules come from surfaces.json.
## Not part of the navmesh: movement cost and hazards are computed by MoveRules.

var type := ""
var radius := 1.0
var rounds_left := -1   # -1 = permanent
var rules: Dictionary = {}
var _mesh: MeshInstance3D
var _t := 0.0


func setup(surface_type: String, r: float, rounds: int = -1) -> void:
	radius = r
	_mesh = MeshInstance3D.new()
	add_child(_mesh)
	set_type(surface_type, rounds)


func set_type(surface_type: String, rounds: int = -1) -> void:
	type = surface_type
	rules = GameState.surfaces_db.get("types", {}).get(type, {})
	rounds_left = rounds if rounds != -1 else int(rules.get("default_rounds", -1))
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = 0.02
	cyl.radial_segments = 12   # low-poly on purpose
	_mesh.mesh = cyl
	_mesh.position.y = 0.02
	_mesh.material_override = Placeholder.flat_material(Color(str(rules.get("color", "#888888"))), 0.75)


func contains(p: Vector3) -> bool:
	if absf(p.y - global_position.y) > 1.0:   # a different floor level
		return false
	return Vector2(p.x - global_position.x, p.z - global_position.z).length() <= radius


func overlaps(other: Surface) -> bool:
	var d := Vector2(global_position.x - other.global_position.x, global_position.z - other.global_position.z).length()
	return d <= radius + other.radius


func cost_multiplier() -> float:
	return float(rules.get("cost", 1.0))


func is_hazard() -> bool:
	return bool(rules.get("hazard", false))


func hazard_element() -> String:
	return str(rules.get("element", ""))


func hazard_damage() -> String:
	return str(rules.get("damage", "0"))


## Called once per combat round (and every 6s while exploring). Returns false when expired.
func tick_round() -> bool:
	if rounds_left < 0:
		return true
	rounds_left -= 1
	if rounds_left <= 0:
		queue_free()
		return false
	return true


func _process(delta: float) -> void:
	if type == "fire":
		_t += delta
		var m := _mesh.material_override as StandardMaterial3D
		m.albedo_color.a = 0.6 + 0.25 * sin(_t * 9.0)
