class_name RevealMarker
extends Node3D
## "You can use this", on demand (BG3 / Divinity style): while the player holds the reveal key (Controls
## "reveal", default Left Alt) or has the touch bar's eye button on, every usable interactable and talkable
## character on screen gets a faint soft glow disc under it and its name floating above (main._update_reveal).

var _disc: MeshInstance3D
var _label: Label3D
var _t := 0.0

const TINT := Color(0.75, 0.9, 1.0)


func _init(radius := 0.6, height := 1.6, text := "") -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	mat.albedo_color = Color(TINT, 0.7)
	mat.albedo_texture = _soft_texture()
	var quad := PlaneMesh.new()
	quad.size = Vector2.ONE * radius * 2.4
	_disc = MeshInstance3D.new()
	_disc.mesh = quad
	_disc.material_override = mat
	_disc.position.y = 0.05
	_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_disc)
	_label = Label3D.new()
	_label.text = text
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.fixed_size = false
	_label.pixel_size = 0.012
	_label.font_size = 20
	_label.outline_size = 6
	_label.modulate = Color(TINT, 0.85)
	_label.outline_modulate = Color(0, 0, 0, 0.6)
	_label.position.y = height
	add_child(_label)
	visible = false


## Radial falloff: bright centre fading to nothing at the rim, so it reads as a glow, not a ring.
static var _tex: Texture2D
static func _soft_texture() -> Texture2D:
	if _tex:
		return _tex
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 64
	gt.height = 64
	_tex = gt
	return _tex


func set_text(text: String) -> void:
	_label.text = text


func _process(delta: float) -> void:
	if not visible:
		return
	_t += delta
	(_disc.material_override as StandardMaterial3D).albedo_color.a = 0.6 + 0.1 * sin(_t * 3.0)
