class_name XRay
extends Node
## X-ray circle (BG3 / Diablo style): when walls, buildings or props hide a party member from the camera,
## the occluding geometry gets a PS1 ordered-dither hole around them (shaders/xray.gdshaderinc, used by
## psx.gdshader and psx_prop.gdshader). One raycast per tracked character per frame; when nobody is hidden
## the globals stay zeroed and the shaders skip the test.
## Per-adventure settings (adventures.json "xray", Story > Adventures > X-ray):
##   {"enabled": true, "radius": 1.6, "who": "leader|party|all_visible"}

const DEFAULTS := {"enabled": true, "radius": 1.6, "who": "party"}
const WHO := ["leader", "party", "all_visible"]
const SLOTS := ["xray_0", "xray_1", "xray_2", "xray_3"]
const BODY_HEIGHT := 0.9   # ray start above the feet (the sprite's middle)

var main: Node
var _active := false
var _cfg := {}
var _cfg_adv := "-"


static func settings() -> Dictionary:
	var out := DEFAULTS.duplicate()
	var gs = Engine.get_main_loop().root.get_node_or_null("GameState") if Engine.get_main_loop() is SceneTree else null
	var x = gs.adventure_data().get("xray", {}) if gs else {}
	if x is Dictionary:
		out.merge(x, true)
	return out


func _process(_delta: float) -> void:
	var gs = get_node_or_null("/root/GameState")
	var adv: String = str(gs.get("adventure")) if gs else ""
	if adv != _cfg_adv:
		_cfg = settings()
		_cfg_adv = adv
	var cam: Camera3D = main.camera_rig.camera if main and main.camera_rig else null
	if not bool(_cfg["enabled"]) or cam == null or main.room == null or not main.room.is_inside_tree():
		_clear()
		return
	var space := cam.get_world_3d().direct_space_state
	var to_cam := cam.global_basis.z   # orthographic: every view ray runs along the camera's back axis
	var view_h := float(cam.get_viewport().get_visible_rect().size.y)
	var r_px := float(_cfg["radius"]) / maxf(0.01, cam.size) * view_h
	var inv := cam.global_transform.affine_inverse()
	var q := PhysicsRayQueryParameters3D.new()
	var slot := 0
	var feet := Vector4.ZERO
	for u in _tracked():
		if slot >= SLOTS.size():
			break
		var centre: Vector3 = u.global_position + Vector3.UP * BODY_HEIGHT
		if cam.is_position_behind(centre):
			continue
		q.from = centre + to_cam * 0.4
		q.to = centre + to_cam * 80.0
		if space.intersect_ray(q).is_empty():
			continue
		var sp := cam.unproject_position(centre)
		RenderingServer.global_shader_parameter_set(SLOTS[slot], Vector4(sp.x, sp.y, r_px, -(inv * centre).z))
		feet[slot] = u.global_position.y
		slot += 1
	if slot == 0:
		_clear()
		return
	for i in range(slot, SLOTS.size()):
		RenderingServer.global_shader_parameter_set(SLOTS[i], Vector4.ZERO)
	RenderingServer.global_shader_parameter_set("xray_feet", feet)
	_active = true


func _tracked() -> Array:
	var out: Array = []
	var lead: Node3D = main.leader()
	if lead and lead.visible:
		out.append(lead)
	match str(_cfg["who"]):
		"party":
			for u in main.party:
				if u != lead and is_instance_valid(u) and u.visible and u.is_inside_tree():
					out.append(u)
		"all_visible":
			for u in main.party + main.room.get_units():
				if u != lead and is_instance_valid(u) and u.visible and u.is_inside_tree() and not u in out:
					out.append(u)
	return out


func _clear() -> void:
	if not _active:
		return
	for s in SLOTS:
		RenderingServer.global_shader_parameter_set(s, Vector4.ZERO)
	_active = false


func _exit_tree() -> void:
	_clear()
