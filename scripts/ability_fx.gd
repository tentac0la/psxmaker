@tool
class_name AbilityFx
## Optional presentation fields of an ability (data/abilities.json, data/systems/<id>/abilities.json):
##   "icon": "res://...png" (or an icon-sheet ref "sheet:name", data/icons.json)
##   "sfx": data/audio.json sfx id played on use (replaces the anim's swing / cast / shoot sound)
##   "hit_sfx": sfx id played on a hit or heal (replaces "hit"; a crit still plays "crit")
##   "projectile": {"sprite": "res://...png" or a data/sprites.json id, "speed": m/s, "arc": m, "scale": n}
## Absent fields keep the old behaviour. Read by combat.gd, unit.gd and the ability menus.

const PROJ_SPEED := 12.0    # m/s when "speed" is left out
const PROJ_PX := 0.02       # metres per sprite pixel at scale 1 (a 32 px sprite is 0.64 m)
const PROJ_HEIGHT := 1.0    # leaves the hand and lands at chest height


## The ability's icon, or null (menus then draw a disc with its initials).
static func icon(ab: Dictionary) -> Texture2D:
	var ref := str(ab.get("icon", ""))
	if ref == "":
		return null
	if ref.begins_with("res://"):
		return load(ref) as Texture2D if ResourceLoader.exists(ref) else null
	return sheet_icon(ref)


## "<sheet>:<name or index>" from data/icons.json (e.g. "gi:lorc/fire-ray"). Works in the editor too.
static func sheet_icon(ref: String) -> Texture2D:
	var at := ref.find(":")
	if at < 0:
		return null
	var sh = GameData.table("icons").get(ref.left(at), {})
	if not sh is Dictionary:
		return null
	var name := ref.substr(at + 1)
	var idx: int = int(sh.get("names", {}).get(name, int(name) if name.is_valid_int() else -1))
	var path := str(sh.get("texture", ""))
	if idx < 0 or not ResourceLoader.exists(path):
		return null
	var sz: int = int(sh["size"][0])
	var cols: int = int(sh.get("columns", 1))
	var t := AtlasTexture.new()
	t.atlas = load(path)
	t.region = Rect2((idx % cols) * sz, (idx / cols) * sz, sz, sz)
	return t


## "Fire Bolt" -> "FB", "Shove" -> "SH".
static func initials(name: String) -> String:
	var words := name.replace(":", " ").replace("(", " ").split(" ", false)
	if words.size() >= 2:
		return (words[0].left(1) + words[1].left(1)).to_upper()
	return name.left(2).to_upper()


## The texture a projectile shows: a PNG, or the first frame of a data/sprites.json sheet.
static func projectile_texture(sprite: String, sprites_db: Dictionary) -> Texture2D:
	if sprite.begins_with("res://"):
		return load(sprite) as Texture2D if ResourceLoader.exists(sprite) else null
	var sd: Dictionary = sprites_db.get(sprite, {})
	var path := str(sd.get("texture", ""))
	if path == "" or not ResourceLoader.exists(path):
		return null
	var tex: Texture2D = load(path)
	var fr: Array = sd.get("frame", [])
	if fr.size() < 2:
		return tex
	var at := AtlasTexture.new()
	at.atlas = tex
	at.region = Rect2(0, 0, float(fr[0]), float(fr[1]))
	return at


## Fly the ability's projectile from `from` to `to` (world positions at the feet) and wait for it to land.
## Returns at once when the ability has no projectile or no usable sprite.
static func fly(parent: Node3D, ab: Dictionary, from: Vector3, to: Vector3, sprites_db: Dictionary) -> void:
	var pj = ab.get("projectile", null)
	if not pj is Dictionary or parent == null or not parent.is_inside_tree():
		return
	var tex := projectile_texture(str(pj.get("sprite", "")), sprites_db)
	if tex == null:
		return
	var s := Sprite3D.new()
	s.texture = tex
	s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	s.shaded = false
	s.pixel_size = PROJ_PX * float(pj.get("scale", 1.0))
	parent.add_child(s)
	var a := from + Vector3(0, PROJ_HEIGHT, 0)
	var b := to + Vector3(0, PROJ_HEIGHT, 0)
	var arc := float(pj.get("arc", 0.0))
	var speed := maxf(float(pj.get("speed", PROJ_SPEED)), 0.5)
	var dur := clampf(a.distance_to(b) / speed, 0.05, 3.0)
	s.global_position = a
	var tw := s.create_tween()
	tw.tween_method(func(t: float):
		if is_instance_valid(s):
			s.global_position = a.lerp(b, t) + Vector3(0, arc * 4.0 * t * (1.0 - t), 0), 0.0, 1.0, dur)
	await tw.finished
	s.queue_free()
