extends Node
## Player settings, saved to user://settings.cfg and applied at startup.
## Read: Settings.get_value("text_speed"). Change: Settings.set_value("music", 0.5) (applies + saves).

const PATH := "user://settings.cfg"
const DEFAULTS := {
	"master": 1.0, "music": 0.8, "sfx": 0.9, "ui": 0.8,
	"fullscreen": false,
	"text_speed": 60.0,       # characters per second; 0 = instant
	"wobble": true,           # PS1 vertex jitter (some players get motion sick)
	"dither": true,
	"shove_mode": "bg3",
	"keys": {},               # action -> physical keycode
}

var values: Dictionary = {}
signal changed(key: String)


func _ready() -> void:
	values = DEFAULTS.duplicate(true)
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		for k in DEFAULTS:
			values[k] = cfg.get_value("settings", k, DEFAULTS[k])
	apply_all.call_deferred()


func get_value(key: String):
	return values.get(key, DEFAULTS.get(key))


func set_value(key: String, value) -> void:
	values[key] = value
	_apply(key)
	save()
	changed.emit(key)


func save() -> void:
	var cfg := ConfigFile.new()
	for k in values:
		cfg.set_value("settings", k, values[k])
	cfg.save(PATH)


func apply_all() -> void:
	for k in values:
		_apply(k)


func _apply(key: String) -> void:
	var v = values[key]
	match key:
		"master": Audio.set_volume("Master", float(v))
		"music": Audio.set_volume("Music", float(v))
		"sfx": Audio.set_volume("SFX", float(v))
		"ui": Audio.set_volume("UI", float(v))
		"fullscreen":
			if DisplayServer.get_name() != "headless":
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if v else DisplayServer.WINDOW_MODE_WINDOWED)
		"wobble":
			for m in Placeholder._material_cache.values():
				m.set_shader_parameter("snap_resolution", 120.0 if v else 4000.0)
		"shove_mode":
			if Rules.modules.has("shove"):
				Rules.modules["shove"].set_mode(str(v))
		"keys":
			for action in v:
				Controls.rebind(action, int(v[action]))
		# dither is read by main when it builds the screen shader (and on change)
