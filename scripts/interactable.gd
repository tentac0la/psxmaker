class_name Interactable
extends Node3D
## "Smart object": advertises an environmental action that players AND the AI can use.
## Rules come from interactables.json; the AI only reads advertise(), so new tricks
## need data + visuals, not new AI code.

var uid := ""
var kind := ""
var data: Dictionary = {}
var used := false
var contents: Dictionary = {}   # containers: item id -> qty ("gold" allowed)
var drop_record: Dictionary = {}   # loot bags: the GameState entry to remove when emptied
var open := false               # doors
var detected := false           # traps: spotted by the party
var _rolled: Dictionary = {}    # traps: party members who already rolled to spot it
var _body: StaticBody3D         # doors: blocks sight + clicks while closed
var _visual: Node3D
var _shadow: MeshInstance3D   # blob shadow on the floor (under hanging objects)
var _area: MeshInstance3D     # faint ring showing what it would hit


func setup(id: String, interactable_kind: String, prop := "") -> void:
	uid = id
	kind = interactable_kind
	data = GameState.interactables_db.get(kind, {})
	_build_visual()
	_use_prop_art(prop if prop != "" else str(data.get("prop", "")))


## Imported art (data/props.json) replaces the placeholder shape; rings and shadows stay.
func _use_prop_art(prop_id: String) -> void:
	if prop_id == "" or is_door():
		return
	var s := PSXProp.make_visual(prop_id)
	if s == null:
		return
	for c in _visual.get_children():
		if c is MeshInstance3D:
			c.visible = false
	if data.get("marker", false):   # make it obvious where to click: art stood on the spot, a "use" ring under it
		_visual.position = Vector3.ZERO
		s.ready.connect(func():   # mesh transforms are only known once it's in the tree
			var box: AABB = PSXProp._aabb(s)
			var c := box.get_center()
			s.position = Vector3(-c.x, -box.position.y, -c.z) * s.scale)
	_visual.add_child(s)
	if data.get("marker", false):
		var ring := Placeholder.ground_ring(float(data.get("marker_radius", 0.9)), Color("#7fe0ff"), 0.6)
		ring.name = "UseMarker"
		add_child(ring)


var _reveal: RevealMarker


## Show or hide the on-demand "you can use this" highlight (main._update_reveal, while the reveal key is held).
func set_revealed(on: bool) -> void:
	on = on and can_highlight()
	if on and _reveal == null:
		_reveal = RevealMarker.new(maxf(0.5, radius() * 0.6), 1.4 if not is_door() else 2.6, display_name())
		add_child(_reveal)
	if _reveal:
		_reveal.visible = on


## Worth pointing out: not spent containers, not hidden or disarmed traps, not open doors.
func can_highlight() -> bool:
	if is_trap():
		return detected and not used
	if is_container():
		return not used
	if is_door():
		return not open
	return visible


func display_name() -> String:
	return str(data.get("name", kind))


func radius() -> float:
	return float(data.get("area_radius", 2.0))


## Point that attacks aim at (for range + line-of-sight checks and screen picking).
func target_point() -> Vector3:
	return global_position + Vector3(0, float(data.get("height", 0.5)), 0)


func is_door() -> bool:
	return data.get("type", "") == "door"


## "talk" objects (signs, altars, pools): clicking opens their dialogue (data "dialogue", or the spawn's).
func is_talk() -> bool:
	return data.get("type", "") == "talk"


func is_trap() -> bool:
	return data.get("type", "") == "trap"


func is_locked() -> bool:
	return is_door() and bool(data.get("locked", false)) and not open


## Doors: is this point inside the closed door's footprint? (path trimming)
func blocks(p: Vector3) -> bool:
	if not is_door() or open:
		return false
	var l := to_local(p)
	return absf(l.x) <= float(data.get("width", 2.0)) / 2.0 + 0.2 and absf(l.z) <= 0.55 and absf(l.y) < 2.0


func open_door(main, quiet := false) -> void:
	if open:
		return
	var was_locked := bool(data.get("locked", false))
	open = true
	used = true
	GameState.mark_used(main.room.room_id, uid)
	if _body:
		_body.queue_free()
		_body = null
	Audio.slot("door")
	var tw := create_tween()
	tw.tween_property(_visual, "rotation_degrees:y", 95.0, 0.35).set_trans(Tween.TRANS_SINE)
	if data.has("set_on_open"):
		GameState.set_flag(str(data["set_on_open"]))
	if not quiet:
		main.hud.post("%s opens." % display_name())
		if was_locked and data.has("xp"):
			GameState.add_xp(int(data["xp"]))
			main.hud.post("  +%d XP" % int(data["xp"]))


## Traps: someone stepped on it.
func spring(victim: Unit, main) -> void:
	if used:
		return
	used = true
	detected = true
	GameState.mark_used(main.room.room_id, uid)
	_visual.visible = true
	main.hud.post("%s triggers a %s!" % [victim.display_name, display_name()])
	Audio.sfx("trap")
	var dmg := Dice.roll(str(data.get("damage", "1d6")))
	var note := ""
	if data.has("save_dc"):
		var r := Rules.ruleset.saving_throw(victim, str(data.get("save_stat", "dex")), int(data["save_dc"]))
		if r["success"]:
			dmg = dmg / 2
			note = " (saved)"
	var taken: int = victim.take_damage(dmg, str(data.get("element", "")))
	main.hud.post("  %s takes %d%s" % [victim.display_name, taken, note])
	if data.has("status") and victim.alive and note == "":
		victim.add_status(str(data["status"]), int(data.get("status_rounds", 1)))
	if data.has("surface"):
		main.room.add_surface(str(data["surface"]), global_position, float(data.get("surface_radius", 1.5)), int(data.get("surface_rounds", -1)))


func disarm(main) -> void:
	used = true
	GameState.mark_used(main.room.room_id, uid)
	_visual.visible = false
	main.hud.post("%s disarmed." % display_name())
	if data.has("xp"):
		GameState.add_xp(int(data["xp"]))
		main.hud.post("  +%d XP" % int(data["xp"]))


## Passive Perception check when a party member comes near. Returns true if newly spotted.
func try_detect(u: Unit) -> bool:
	if detected or used or _rolled.has(u):
		return false
	_rolled[u] = true
	if 10 + u.check_bonus("perception") >= int(data.get("detect_dc", 10)):
		detected = true
		_visual.visible = true
		return true
	return false


func is_container() -> bool:
	return data.get("type", "trap") == "container"


func accepts(trigger: String) -> bool:
	if is_container() or is_door() or is_trap() or is_talk():
		return false
	return trigger in data.get("triggers", ["attack"])


## Containers: move everything into the party's bag.
func open_container(main) -> void:
	if used:
		return
	used = true
	Audio.slot("chest")
	if contents.has("gold"):
		Audio.sfx("coin")
	if contents.is_empty():
		main.hud.post("%s: empty." % display_name())
	for id in contents:
		GameState.add_item(id, int(contents[id]))
		main.hud.post("Took %s x%d" % [GameState.item_name(id), int(contents[id])])
	contents = {}
	if kind == "loot_bag":
		GameState.room(main.room.room_id)["drops"].erase(drop_record)
		queue_free()
	else:
		GameState.mark_used(main.room.room_id, uid)
		apply_used_state()


## What the AI sees. Empty = unavailable.
func advertise() -> Dictionary:
	if used or is_container() or is_door() or is_trap():
		return {}
	return {
		"center": global_position,
		"radius": radius(),
		"avg_damage": Dice.average(str(data.get("damage", "0"))),
		"label": "%s the %s" % [data.get("action", "Use"), display_name()],
	}


func trigger(main) -> void:
	if used:
		return
	used = true
	if data.get("single_use", true):
		GameState.mark_used(main.room.room_id, uid)
	main.hud.post("%s: %s!" % [display_name(), data.get("action", "triggered")])
	Audio.sfx("crash")

	_hide_markings()
	if kind == "chandelier":
		var tw := create_tween()
		tw.tween_property(_visual, "position:y", 0.15, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		await tw.finished
	else:
		_visual.visible = false
		await get_tree().create_timer(0.15).timeout

	var center := global_position
	for u in main.all_units():
		if not u.alive:
			continue
		if Vector2(u.global_position.x - center.x, u.global_position.z - center.z).length() > radius():
			continue
		var dmg: int = Dice.roll(str(data.get("damage", "0")))
		var note := ""
		if data.has("save_dc"):
			if Rules.ruleset.stat_save(u, str(data.get("save_stat", "dex")), int(data["save_dc"])):
				dmg = dmg / 2
				note = " (saved)"
		var taken: int = u.take_damage(dmg, str(data.get("element", "")))
		main.hud.post("  %s takes %d%s" % [u.display_name, taken, note])

	if data.has("surface"):
		main.room.add_surface(str(data["surface"]), center, float(data.get("surface_radius", 1.5)), int(data.get("surface_rounds", -1)))


## Restore look when re-entering a room after it was used.
func apply_used_state() -> void:
	used = true
	if is_door():
		open = true
		if _body:
			_body.queue_free()
			_body = null
		_visual.rotation_degrees.y = 95.0
		return
	if is_trap():
		_visual.visible = false
		return
	if is_container():
		_visual.scale = Vector3(1, 0.6, 1)   # "opened" look; replace with a lid animation
		for c in _visual.get_children():
			if c is MeshInstance3D:
				c.material_override = Placeholder.flat_material(Color("#3a2a1a"))
		return
	if kind == "chandelier":
		_visual.position.y = 0.15
	else:
		_visual.visible = false
	_hide_markings()


func _hide_markings() -> void:
	if _shadow:
		_shadow.visible = false
	if _area:
		_area.visible = false


func _build_visual() -> void:
	_visual = Node3D.new()
	add_child(_visual)
	var mi := MeshInstance3D.new()
	if is_door():
		var w := float(data.get("width", 2.0))
		var box := BoxMesh.new()
		box.size = Vector3(w, 2.2, 0.2)
		mi.mesh = box
		mi.position = Vector3(w / 2.0, 1.1, 0)   # hinge on the left edge
		mi.material_override = Placeholder.psx_material(Color("#7a5a3a") if not data.get("locked", false) else Color("#5a4a5a"), Color("#5a3a22"))
		_visual.position = Vector3(-w / 2.0, 0, 0)
		_visual.add_child(mi)
		_body = StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = box.size
		cs.shape = shape
		cs.position = Vector3(0, 1.1, 0)
		_body.add_child(cs)
		add_child(_body)
		return
	if is_trap():
		var cyl := CylinderMesh.new()
		cyl.top_radius = float(data.get("trigger_radius", 0.8))
		cyl.bottom_radius = cyl.top_radius
		cyl.height = 0.04
		cyl.radial_segments = 8
		mi.mesh = cyl
		mi.material_override = Placeholder.psx_material(Color("#8a2a2a"), Color("#3a1a1a"))
		_visual.position.y = 0.03
		_visual.add_child(mi)
		_visual.visible = false   # hidden until spotted
		return
	if kind == "chest" or kind == "loot_bag":
		var box := BoxMesh.new()
		box.size = Vector3(0.9, 0.55, 0.6) if kind == "chest" else Vector3(0.45, 0.3, 0.45)
		mi.mesh = box
		mi.material_override = Placeholder.psx_material(Color("#9a6a2a"), Color("#6a4a1a")) if kind == "chest" \
			else Placeholder.flat_material(Color("#c9b07a"))
		_visual.position.y = box.size.y / 2.0
		add_child(Placeholder.blob_shadow(0.5 if kind == "chest" else 0.3))
		_visual.add_child(mi)
		return
	if kind == "chandelier":
		var box := BoxMesh.new()
		box.size = Vector3(1.4, 0.25, 1.4)
		mi.mesh = box
		mi.material_override = Placeholder.psx_material(Color("#d8b44a"), Color("#8a6a20"))
		_visual.position.y = float(data.get("height", 2.6))
		var chain := MeshInstance3D.new()
		var cbox := BoxMesh.new()
		cbox.size = Vector3(0.06, 2.0, 0.06)
		chain.mesh = cbox
		chain.position.y = 1.1
		chain.material_override = Placeholder.flat_material(Color("#444444"))
		_visual.add_child(chain)
		_shadow = Placeholder.blob_shadow(0.75, 0.6)
		add_child(_shadow)
		_area = Placeholder.ground_ring(radius(), Color("#ffd23f"), 0.35)
		add_child(_area)
	else:
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.35
		cyl.bottom_radius = 0.35
		cyl.height = 0.9
		cyl.radial_segments = 8
		mi.mesh = cyl
		mi.material_override = Placeholder.psx_material(Color("#8a3a22"), Color("#5a2414"))
		_visual.position.y = 0.45
		if data.has("area_radius") or data.has("damage"):   # only things that blow up / spill show what they'd hit
			_area = Placeholder.ground_ring(radius(), Color("#ff6a3f"), 0.25)
			add_child(_area)
	_visual.add_child(mi)
