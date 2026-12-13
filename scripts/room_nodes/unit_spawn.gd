@tool
@icon("res://addons/psx_room_tools/icon_unit.svg")
class_name UnitSpawn
extends RoomMarker
## A unit placed in a room. unit_id comes from data/units.json; dialogue from data/dialogue/.
## The node name doubles as its save id, so rename before shipping, not after.

@export var unit_id := "bandit":
	set(v):
		unit_id = v
		refresh_preview()
@export_enum("enemy", "neutral") var faction: String = "enemy":
	set(v):
		faction = v
		refresh_preview()
@export_enum("aggressive", "ranged", "trickster", "cautious", "hold") var role: String = "aggressive"
## Units sharing a group turn hostile together (dialogue event or being attacked).
@export var group := ""
## Flag set when this unit turns hostile; if already set on load, it spawns hostile.
@export var hostile_flag := ""
@export var dialogue := ""
## Optional data/events/<id>.json run when it is clicked (instead of the dialogue, while the event's "if" holds).
@export var event := ""
## Only appears while this condition is true, e.g. "quest_watch == 99 and not warlock_met". Empty = always.
@export var when := ""
## Story faction (data/factions.json) this character belongs to; empty = the unit's own "allegiance" in units.json.
## Attacking it lowers that faction's affinity; while the faction is hostile, a neutral member spawns hostile.
@export var allegiance := ""
## Metres this unit strolls around its spot while the party explores (idle wandering). -1 = the unit's own
## "wander" from units.json (default 0), 0 = stands still. Stops when the party comes to talk or a fight starts.
@export var wander := -1.0


func _validate_property(property: Dictionary) -> void:
	match property["name"]:
		"unit_id":
			GameData.enum_hint(property, PackedStringArray(GameData.content("units").keys().filter(func(k): return not str(k).begins_with("_"))))
		"dialogue":
			GameData.enum_hint(property, GameData.file_ids("res://data/dialogue", "json"), true)
		"event":
			GameData.enum_hint(property, GameData.file_ids("res://data/events", "json"), true)
		"allegiance":
			GameData.enum_hint(property, PackedStringArray([""] + Array(GameData.keys("factions"))))


func to_def(room_id: String) -> Dictionary:
	return {"uid": _uid(room_id), "id": unit_id, "pos": global_position, "faction": faction, "role": role,
		"group": group, "hostile_flag": hostile_flag, "dialogue": dialogue, "event": event, "when": when, "wander": wander, "allegiance": allegiance}


func _build_preview(root: Node3D) -> void:
	var data: Dictionary = GameData.content("units").get(unit_id, {})
	var s := Sprite3D.new()
	var sheet: Dictionary = GameData.table("sprites").get(str(data.get("sprite", unit_id)), {})
	if not sheet.is_empty() and ResourceLoader.exists(str(sheet["texture"])):
		# first idle frame facing the camera ("down" row = +2)
		var fs := Vector2(sheet["frame"][0], sheet["frame"][1])
		s.texture = load(str(sheet["texture"]))
		s.region_enabled = true
		s.region_rect = Rect2(0, (int(sheet["anims"]["idle"]["row"]) + 2) * fs.y, fs.x, fs.y)
		s.pixel_size = 1.6 / fs.y
		s.position.y = 1.6 / 2.0
	else:
		s.texture = Placeholder.character_texture(Color(str(data.get("color", "#9a9a9a"))))   # neutral grey, not magenta, when no sprite/colour
		s.pixel_size = 0.05
		s.position.y = 0.6
	s.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	s.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	root.add_child(s)
	if faction == "enemy":
		_disc(root, float(data.get("sight", 6.0)), Color("#ff4f4f"), 0.08)   # sight radius
	# Short tag (the unit id, not its possibly long "[PLACEHOLDER] ..." name), staggered per marker so
	# neighbours' labels don't pile up at one height (L4).
	var tag := "%s (%s)" % [unit_id, role]
	if dialogue != "" or event != "":
		tag += " [talk]"
	_text(root, tag, 1.8 + float(absi(hash(str(name))) % 4) * 0.25, Color("#ff9a9a") if faction == "enemy" else Color("#e8e0a0"))
