extends RuleModule
## STEALTH: vision cones + sneaking.
##   Hostile units see in a cone (cone_degrees wide, their sight radius long) in the
##   direction they face, plus anyone within close_radius all around.
##   Not sneaking + seen = spotted. Sneaking + seen = Stealth roll vs the watcher's
##   passive Perception (10 + Perception bonus), re-rolled every reroll_seconds while seen.
##   Cones are drawn on the floor while the party sneaks.
## The core handles the rest: Z toggles sneak, and an attack from hiding surprises every enemy.

var _last_roll: Dictionary = {}   # "enemy_id:party_id" -> time of last stealth roll
var _cones: Dictionary = {}       # enemy instance id -> MeshInstance3D


func register() -> void:
	rules.hook("sight_check", _on_sight_check)
	rules.hook("explore_tick", _on_explore_tick)


func passive_perception(u: Unit) -> int:
	return 10 + u.check_bonus("perception")


func in_view(e: Unit, p: Unit) -> bool:
	var to := p.global_position - e.global_position
	to.y = 0
	var d := to.length()
	if d <= float(option("close_radius", 1.5)):
		return true
	if d > e.sight_radius:
		return false
	var f := e.facing
	f.y = 0
	return rad_to_deg(f.normalized().angle_to(to.normalized())) <= float(option("cone_degrees", 110)) / 2.0


func _on_sight_check(ctx: Dictionary) -> void:
	ctx["handled"] = true
	var e: Unit = ctx["enemy"]
	var p: Unit = ctx["unit"]
	var main = ctx["main"]
	if not in_view(e, p) or not main.combat.has_los(e.global_position, main.combat.aim(p)):
		return
	if not main.sneaking:
		ctx["detected"] = true
		return
	var key := "%s:%s" % [e.get_instance_id(), p.get_instance_id()]
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_last_roll.get(key, -999.0)) < float(option("reroll_seconds", 2.0)):
		return
	_last_roll[key] = now
	var pp := passive_perception(e)
	var r := Rules.check(p, "stealth", pp)
	main.hud.post("  %s sneaks past %s? Stealth %d vs %d - %s" % [p.display_name, e.display_name, r["total"], pp,
		"unseen" if r["success"] else "SPOTTED"])
	if not r["success"]:
		ctx["detected"] = true


## Draw / hide cones each exploration frame.
func _on_explore_tick(ctx: Dictionary) -> void:
	var main = ctx["main"]
	var show: bool = main.sneaking
	var alive_ids := {}
	for e in main.room.get_units():
		if e.faction != "enemy":
			continue
		alive_ids[e.get_instance_id()] = true
		var cone: MeshInstance3D = _cones.get(e.get_instance_id())
		if cone == null or not is_instance_valid(cone):
			cone = _make_cone(e)
			_cones[e.get_instance_id()] = cone
		cone.visible = show
		if show:
			var f: Vector3 = e.facing
			cone.rotation = Vector3(0, atan2(f.x, f.z), 0)
	for id in _cones.keys():
		if not alive_ids.has(id):
			if is_instance_valid(_cones[id]):
				_cones[id].queue_free()
			_cones.erase(id)


func _make_cone(e: Unit) -> MeshInstance3D:
	var half := deg_to_rad(float(option("cone_degrees", 110)) / 2.0)
	var r := e.sight_radius
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 12
	for i in n:
		var a0 := -half + 2.0 * half * i / n
		var a1 := -half + 2.0 * half * (i + 1) / n
		st.add_vertex(Vector3.ZERO)
		st.add_vertex(Vector3(sin(a1) * r, 0, cos(a1) * r))
		st.add_vertex(Vector3(sin(a0) * r, 0, cos(a0) * r))
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := Placeholder.flat_material(Color("#ff4040"), 0.16)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	mi.position.y = 0.05
	mi.top_level = false
	e.add_child(mi)
	return mi
