class_name CampScene
extends Node3D
## Long-rest cutscene: fade out, the party sits around a campfire on a small set,
## close camera with a slow orbit, plays data/dialogue/camp.json, then rests
## (full HP, downed members revived, timed statuses cleared) and returns.
##
## The set is rooms/camp.tscn: an ordinary room, edited in the editor like any other
## (PSX Room panel: props, paint). The camera circles the scene's origin (put the fire there);
## spawn points named seat_1, seat_2... are where the party sits; OmniLights whose name
## starts with "Fire" flicker; the room's music/ambient/sun/background set the mood.
## It's placed far from the current room, so nothing has to be unloaded.
## Without rooms/camp.tscn a plain built-in set is used.

const ORIGIN := Vector3(500, 0, 500)
const SET_SCENE := "res://rooms/camp.tscn"
const DIALOGUE := "camp"
const CAMERA_ZOOM := 6.5
const ORBIT_DEG_PER_SEC := 6.0
const SIT_RADIUS := 1.7

var _fire_lights: Array = []
var _seats: Array = []   # local positions
var _mood: Dictionary = {}
var want_party := false   # the camp talk asked for the party screen (event "party_select")
var _benched: Array = []   # companions waiting at camp, shown sitting around the fire
var _flames: Array = []
var _t := 0.0
var _orbiting := false
var _rig: CameraRig


func play(main) -> void:
	main.mode = main.Mode.BUSY
	main.busy = true
	main.path_preview.clear()
	main.hud.set_hover("")
	for u in main.party:
		u.stop()
	await main.hud.fade(true, 0.6)

	# remember everything we change
	var saved_pos: Array = main.party.map(func(u): return u.global_position)
	_rig = main.camera_rig
	var saved_target: Node3D = _rig.target
	var saved_zoom: float = _rig.camera.size
	var env: Environment = main.environment
	var saved_ambient := env.ambient_light_energy
	var saved_bg := env.background_color
	var saved_sun: float = main.sun.light_energy

	var saved_ambient_col := env.ambient_light_color
	var saved_sun_col: Color = main.sun.light_color
	if not _load_set():
		_build_set()
	reseat(main)
	env.ambient_light_energy = float(_mood.get("ambient_energy", 0.15))
	env.ambient_light_color = _mood.get("ambient_color", saved_ambient_col)
	env.background_color = _mood.get("background", Color("#05050a"))
	main.sun.light_energy = float(_mood.get("sun_energy", 0.05))
	main.sun.light_color = _mood.get("sun_color", saved_sun_col)
	_rig.target = self
	_rig.global_position = ORIGIN
	_rig.camera.size = CAMERA_ZOOM
	main.hud.set_cinematic(true)
	_orbiting = true
	await main.hud.fade(false, 0.8)

	Audio.music(str(_mood.get("music", "camp")) if str(_mood.get("music", "")) != "" else "camp")
	Dialogue.start(DIALOGUE)
	if Dialogue.active:
		await Dialogue.finished
	await get_tree().process_frame   # let the talk's end events arrive
	if want_party:
		main.hud.set_cinematic(false)
		await main.party_menu.open_menu(main)
		reseat(main)
		main.hud.set_cinematic(true)

	# long rest
	for u in main.party:
		u.long_rest()   # full HP, revive, clear timed statuses, restore per-rest abilities
	GameState.set_flag("camps_made", int(GameState.get_flag("camps_made", 0)) + 1)
	main.hud.post("The party rests. HP restored.")

	await main.hud.fade(true, 0.8)
	_orbiting = false
	for b in _benched:
		b.queue_free()
	_benched.clear()
	for i in main.party.size():
		main.party[i].global_position = saved_pos[min(i, saved_pos.size() - 1)] + (Vector3(0.6 * (i - saved_pos.size() + 1), 0, 0) if i >= saved_pos.size() else Vector3.ZERO)
	env.ambient_light_energy = saved_ambient
	env.ambient_light_color = saved_ambient_col
	env.background_color = saved_bg
	main.sun.light_energy = saved_sun
	main.sun.light_color = saved_sun_col
	Audio.music(GameState.explore_music(main.room.room_id, main.room.music))
	# the party screen may have benched (freed) whoever the camera followed
	_rig.target = saved_target if is_instance_valid(saved_target) and not saved_target.is_queued_for_deletion() else main.leader()
	_rig.snap_to_target()
	_rig.camera.size = saved_zoom
	main.hud.set_cinematic(false)
	visible = false
	await main.hud.fade(false, 0.6)
	main.busy = false
	main.mode = main.Mode.EXPLORE
	main._update_highlights()
	queue_free()


## Party on the seats (seat_1, seat_2...), then everyone else on the roster in an outer ring.
## Called again after the party screen changes who travels.
func reseat(main) -> void:
	for b in _benched:
		b.queue_free()
	_benched.clear()
	var people: Array = main.party.duplicate()
	for id in GameState.roster:
		if GameState.available(id) and not main.party.any(func(u): return u.unit_id == id):
			var b := Unit.new()
			b.setup(id, GameState.units_db.get(id, {}))
			b.faction = "neutral"
			add_child(b)
			_benched.append(b)
			people.append(b)
	var outer: int = people.size() - maxi(_seats.size(), main.party.size())
	for i in people.size():
		var u: Unit = people[i]
		var seat: Vector3
		if i < _seats.size():
			seat = _seats[i]
		elif i < main.party.size():
			var a: float = TAU * i / main.party.size() + 0.4
			seat = Vector3(cos(a), 0, sin(a)) * SIT_RADIUS
		else:
			var k: int = i - maxi(_seats.size(), main.party.size())
			var a: float = TAU * k / maxi(1, outer) + 0.15
			seat = Vector3(cos(a), 0, sin(a)) * (SIT_RADIUS + 1.1)
		u.global_position = ORIGIN + seat
		u.act("", ORIGIN)   # face the fire
		u.set_highlight("")


func _process(delta: float) -> void:
	_t += delta
	for i in _fire_lights.size():
		var fl: OmniLight3D = _fire_lights[i]
		fl.light_energy = float(fl.get_meta("base", 2.2)) * (1.0 + 0.23 * sin(_t * 11.0 + i) + 0.14 * sin(_t * 23.0 + i))
	for i in _flames.size():
		var f: Node3D = _flames[i]
		f.scale.y = 1.0 + 0.25 * sin(_t * (9.0 + i * 3.0))
	if _orbiting and _rig:
		_rig.orbit(ORBIT_DEG_PER_SEC * delta)


## rooms/camp.tscn as scenery only (no units, exits or navmesh needed). False if missing.
func _load_set() -> bool:
	if not ResourceLoader.exists(SET_SCENE):
		return false
	var set_room: Node3D = (load(SET_SCENE) as PackedScene).instantiate()
	global_position = ORIGIN
	add_child(set_room)
	var seats := {}
	for n in set_room.find_children("*", "", true, false):
		if n is SpawnPoint and str(n.spawn_name).begins_with("seat"):
			seats[str(n.spawn_name)] = n.position
		elif n is OmniLight3D and n.name.begins_with("Fire"):
			n.set_meta("base", n.light_energy)
			_fire_lights.append(n)
		if n is RoomMarker:
			n.visible = false
	var names: Array = seats.keys()
	names.sort_custom(func(a, b): return a.naturalnocasecmp_to(b) < 0)
	_seats = names.map(func(k): return seats[k])
	for k in ["music", "ambient_color", "ambient_energy", "sun_energy", "sun_color", "background"]:
		_mood[k] = set_room.get(k)
	return true


func _build_set() -> void:
	global_position = ORIGIN
	# ground
	var ground := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 6.0
	cyl.bottom_radius = 6.0
	cyl.height = 0.1
	cyl.radial_segments = 14
	ground.mesh = cyl
	ground.position.y = -0.05
	ground.material_override = Placeholder.psx_material(Color("#2a3a22"), Color("#22301c"))
	add_child(ground)
	# fire ring stones + logs
	for i in 8:
		var a := TAU * i / 8.0
		_box(Vector3(cos(a) * 0.55, 0.08, sin(a) * 0.55), Vector3(0.22, 0.16, 0.22), Color("#55555d"))
	_box(Vector3(0, 0.08, 0), Vector3(0.8, 0.12, 0.14), Color("#4a2e18"), 35.0)
	_box(Vector3(0, 0.1, 0), Vector3(0.8, 0.12, 0.14), Color("#4a2e18"), -35.0)
	# flames: crossed unshaded quads that flicker
	for i in 3:
		var q := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(0.5 - i * 0.12, 0.7 - i * 0.15)
		q.mesh = qm
		var m := Placeholder.flat_material([Color("#ff7a1e"), Color("#ffb43a"), Color("#fff07a")][i])
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
		q.material_override = m
		q.position.y = 0.35 - i * 0.03
		add_child(q)
		_flames.append(q)
	var fire_light := OmniLight3D.new()
	fire_light.light_color = Color("#ff9a4a")
	fire_light.omni_range = 7.0
	fire_light.position.y = 0.8
	add_child(fire_light)
	_fire_lights.append(fire_light)
	# bedrolls + a tent for silhouette
	for i in 4:
		var a := TAU * i / 4.0 + 0.4 + PI / 4.0
		_box(Vector3(cos(a) * 3.0, 0.05, sin(a) * 3.0), Vector3(0.7, 0.1, 1.6), Color("#5a3a3a"), rad_to_deg(-a))
	var tent := MeshInstance3D.new()
	var prism := PrismMesh.new()
	prism.size = Vector3(2.2, 1.6, 2.4)
	tent.mesh = prism
	tent.position = Vector3(-3.6, 0.8, -2.4)
	tent.rotation_degrees.y = 30
	tent.material_override = Placeholder.psx_material(Color("#7a6a4a"), Color("#6a5a3a"))
	add_child(tent)


func _box(pos: Vector3, size: Vector3, col: Color, yaw := 0.0) -> void:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.position = pos
	mi.rotation_degrees.y = yaw
	mi.material_override = Placeholder.psx_material(col, col.darkened(0.2))
	add_child(mi)
