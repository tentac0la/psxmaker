class_name CameraRig
extends Node3D
## Orthographic isometric camera. Q/E rotates in 90° steps, wheel zooms, follows a target.

const PITCH := -35.264   # true isometric
var camera: Camera3D
var target: Node3D
var _pivot: Node3D
# Yaw lives in our own floats. Reading rotation back from the node is unreliable:
# moving the rig each frame re-derives Euler angles from the basis, wrapping them to
# +-180 deg, which made a tween toward 405/495/... spin extra full turns.
var _yaw := 45.0
var _yaw_target := 45.0
const ROTATE_SPEED := 360.0   # degrees per second -> 0.25 s per 90 deg step


func _init() -> void:
	_pivot = Node3D.new()
	_pivot.rotation_degrees.x = PITCH
	add_child(_pivot)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 14.0
	camera.near = 0.1
	camera.far = 200.0
	camera.position = Vector3(0, 0, 40)
	_pivot.add_child(camera)
	rotation.y = deg_to_rad(_yaw)


func _ready() -> void:
	camera.make_current()


func rotate_step(dir: int) -> void:
	_yaw_target += 90.0 * dir


## Continuous yaw change (cutscene orbits).
func orbit(degrees: float) -> void:
	_yaw += degrees
	_yaw_target = _yaw


var anchor: Variant = null   # Vector3: look here instead of following the target (Room.camera_fixed)
var max_size := 26.0


func zoom(delta: float) -> void:
	camera.size = clamp(camera.size + delta, 6.0, max_size)


func _aim() -> Vector3:
	if anchor is Vector3:
		return anchor
	return target.global_position if target and is_instance_valid(target) else global_position


func snap_to_target() -> void:
	global_position = _aim()


func _process(delta: float) -> void:
	if _yaw != _yaw_target:
		_yaw = move_toward(_yaw, _yaw_target, ROTATE_SPEED * delta)
		if _yaw == _yaw_target:   # keep numbers small; 405 == 45
			_yaw = fposmod(_yaw, 360.0)
			_yaw_target = _yaw
	rotation = Vector3(0, deg_to_rad(_yaw), 0)
	if anchor is Vector3 or (target and is_instance_valid(target)):
		global_position = global_position.lerp(_aim(), min(1.0, 6.0 * delta))
