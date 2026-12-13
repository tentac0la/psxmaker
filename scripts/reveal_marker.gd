class_name RevealMarker
extends Node3D
## "You can use this", on demand (BG3 / Divinity style): while the player holds the reveal key (Controls
## "reveal", default Left Alt) or has the touch bar's eye button on, every usable interactable and talkable
## character on screen gets a faint soft glow disc under it and its name floating above (main._update_reveal).

var _disc: MeshInstance3D
var _label: Label3D
var _t := 0.0

const TINT := Color(0.75, 0.9, 1.0)
## Per-adventure look (adventures.json "reveal", Story > Adventures > Highlight):
##   {"color": "#bfe6ff", "opacity": 0.7, "glow": true, "labels": true, "pulse": true, "size": 1.0}
const DEFAULTS := {"color": "#bfe6ff", "opacity": 0.7, "glow": true, "labels": true, "pulse": true, "size": 1.0}

var _style := {}


static func style() -> Dictionary:
	var out := DEFAULTS.duplicate()
	var gs = Engine.get_main_loop().root.get_node_or_null("GameState") if Engine.get_main_loop() is SceneTree else null
	var r = gs.adventure_data().get("reveal", {}) if gs else {}
	if r is Dictionary:
		out.merge(r, true)
	return out


func _init(radius := 0.6, height := 1.6, text := "") -> void:
	_style = style()
	var tint := Color.from_string(str(_style["color"]), TINT)
	var alpha := clampf(float(_style["opacity"]), 0.05, 1.0)
	radius *= maxf(0.2, float(_style["size"]))
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	mat.albedo_color = Color(tint, alpha)
	mat.albedo_texture = _soft_texture()
	var quad := PlaneMesh.new()
	quad.size = Vector2.ONE * radius * 2.4
	_disc = MeshInstance3D.new()
	_disc.mesh = quad
	_disc.material_override = mat
	_disc.position.y = 0.05
	_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_disc.visible = bool(_style["glow"])
	add_child(_disc)
	_label = Label3D.new()
	_label.text = text
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.fixed_size = false
	_label.pixel_size = 0.012
	_label.font_size = 20
	_label.outline_size = 6
	_label.modulate = Color(tint, minf(1.0, alpha + 0.15))
	_label.outline_modulate = Color(0, 0, 0, 0.6)
	_label.position.y = height
	_label.visible = bool(_style["labels"])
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
	if not visible or not bool(_style.get("pulse", true)):
		return
	_t += delta
	var a := clampf(float(_style["opacity"]), 0.05, 1.0)
	(_disc.material_override as StandardMaterial3D).albedo_color.a = a * (0.86 + 0.14 * sin(_t * 3.0))
