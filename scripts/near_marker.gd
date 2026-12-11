class_name NearMarker
extends Node3D
## "You can use this": a pulsing gold ring on the floor and a bobbing diamond above an interactable or
## a character you can talk to, shown while the party leader stands close (main._update_near_markers).

var _ring: MeshInstance3D
var _gem: MeshInstance3D
var _t := 0.0


func _init(radius := 0.6, height := 1.6) -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.85, 0.2, 0.85)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	var torus := TorusMesh.new()
	torus.inner_radius = radius * 0.82
	torus.outer_radius = radius
	torus.rings = 16
	torus.ring_segments = 4
	_ring = MeshInstance3D.new()
	_ring.mesh = torus
	_ring.material_override = mat
	_ring.position.y = 0.04
	_ring.scale.y = 0.05
	add_child(_ring)
	var gem := PrismMesh.new()
	gem.size = Vector3(0.22, 0.28, 0.22)
	_gem = MeshInstance3D.new()
	_gem.mesh = gem
	_gem.material_override = mat
	_gem.rotation_degrees.z = 180.0   # point down at the thing
	_gem.position.y = height
	add_child(_gem)
	visible = false


func _process(delta: float) -> void:
	if not visible:
		return
	_t += delta
	var s := 1.0 + 0.08 * sin(_t * 5.0)
	_ring.scale = Vector3(s, 0.05, s)
	_gem.position.y = _gem.position.y + (sin(_t * 4.0) * 0.004)
	_gem.rotation_degrees.y += delta * 120.0
