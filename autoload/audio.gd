extends Node
## Audio: sound effects by id, music with crossfades, bus volumes. See data/audio.json.
##   Audio.sfx("hit")            Audio.music("combat")         Audio.set_volume("Music", 0.6)
## Placeholder sounds are synthesized at startup (crunchy, PS1-ish); swap in files later.

const BUSES := ["Music", "SFX", "UI"]
const POOL := 12

var table: Dictionary = {}
var _streams: Dictionary = {}
var _players: Array = []
var _next := 0
var _music_a: AudioStreamPlayer
var _music_b: AudioStreamPlayer
var _music_id := ""
var _shuffle := false       # title / menu shuffle running (menu_music)
var _shuffling_now := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for b in BUSES:
		if AudioServer.get_bus_index(b) == -1:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, b)
			AudioServer.set_bus_send(i, "Master")
	table = GameState.load_json("res://data/audio.json")
	for id in table.get("sfx", {}):
		var s = _make(table["sfx"][id])
		if s:
			_streams[id] = s
	for i in POOL:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	_music_a = AudioStreamPlayer.new()
	_music_b = AudioStreamPlayer.new()
	for m in [_music_a, _music_b]:
		m.bus = "Music"
		add_child(m)
		m.finished.connect(_on_music_finished)


func sfx(id: String, volume_db := 0.0) -> void:
	var s = _streams.get(id)
	if s == null:
		return
	var d: Dictionary = table["sfx"][id]
	var p: AudioStreamPlayer = _players[_next]
	_next = (_next + 1) % POOL
	p.stream = s
	p.bus = str(d.get("bus", "SFX"))
	p.volume_db = volume_db + float(d.get("volume_db", 0.0))
	var pv := float(d.get("pitch_var", 0.0))
	p.pitch_scale = 1.0 + randf_range(-pv, pv)
	p.play()


## Plays a named moment (combat_start, door, menu...) through GameState.sfx_slot.
func slot(name: String, volume_db := 0.0) -> void:
	var id: String = GameState.sfx_slot(name)
	if id != "":
		sfx(id, volume_db)


## Title / menu music. data/audio.json "menu_shuffle": true plays a random credited track (its file is
## listed in a data/assets.json pack) and moves to another random one when it ends, never the same twice
## in a row. Otherwise (or with no credited tracks) plays `fallback`.
func menu_music(fallback := "explore") -> void:
	var pool := shuffle_pool()
	if not bool(table.get("menu_shuffle", false)) or pool.is_empty():
		music(fallback)
		return
	if _shuffle:
		return   # already shuffling: keep the current track going
	_shuffle = true
	_next_shuffle()


## Music ids whose file is credited in data/assets.json "packs" (a pack's "files" key).
func shuffle_pool() -> Array:
	var credited := {}
	var packs = GameState.load_json("res://data/assets.json").get("packs", {})
	if packs is Dictionary:
		for k in packs:
			if packs[k] is Dictionary and packs[k].get("files") is Dictionary:
				for f in packs[k]["files"]:
					credited[str(f)] = true
	var out: Array = []
	for id in table.get("music", {}):
		var d = table["music"][id]
		if d is Dictionary and credited.has(str(d.get("file", ""))) and ResourceLoader.exists(str(d.get("file", ""))):
			out.append(str(id))
	out.sort()
	return out


func _next_shuffle() -> void:
	var pool := shuffle_pool()
	if pool.size() > 1:
		pool.erase(_music_id)
	if pool.is_empty():
		return
	_shuffling_now = true
	music(str(pool[randi() % pool.size()]))
	_shuffling_now = false


func _on_music_finished() -> void:
	if _shuffle:
		_next_shuffle()


func music(id: String, fade := 1.0) -> void:
	if not _shuffling_now:
		_shuffle = false
	if id == _music_id:
		return
	var path := str(table.get("music", {}).get(id, {}).get("file", ""))
	_music_id = id
	var stream: AudioStream = load(path) if path != "" and ResourceLoader.exists(path) else null
	var out := _music_a if _music_a.playing else _music_b
	var into := _music_b if out == _music_a else _music_a
	var tw := create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	if out.playing:
		tw.tween_property(out, "volume_db", -40.0, fade)
		tw.tween_callback(out.stop)
	if stream:
		var loop: bool = bool(table["music"][id].get("loop", true)) and not _shuffle
		if stream is AudioStreamWAV:
			(stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD if loop else AudioStreamWAV.LOOP_DISABLED
			if loop and (stream as AudioStreamWAV).loop_end <= 0:
				(stream as AudioStreamWAV).loop_end = int((stream as AudioStreamWAV).get_length() * (stream as AudioStreamWAV).mix_rate)
		elif "loop" in stream:
			stream.set("loop", loop)
		into.stream = stream
		into.volume_db = -40.0
		into.play()
		var tw2 := create_tween()
		tw2.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		tw2.tween_property(into, "volume_db", 0.0, fade)


## 0..1 linear volume per bus ("Master", "Music", "SFX", "UI").
func set_volume(bus: String, linear: float) -> void:
	var i := AudioServer.get_bus_index(bus)
	if i >= 0:
		AudioServer.set_bus_volume_db(i, linear_to_db(clamp(linear, 0.0001, 1.0)))


func get_volume(bus: String) -> float:
	var i := AudioServer.get_bus_index(bus)
	return db_to_linear(AudioServer.get_bus_volume_db(i)) if i >= 0 else 1.0


func _make(d: Dictionary):
	if d.has("file"):
		var path := str(d["file"])
		return load(path) if ResourceLoader.exists(path) else null
	if not d.has("synth"):
		return null
	var sy: Dictionary = d["synth"]
	var rate := 22050
	var dur := float(sy.get("dur", 0.1))
	var n := int(rate * dur)
	var f0 := float(sy.get("f0", 440.0))
	var f1 := float(sy.get("f1", f0))
	var decay := float(sy.get("decay", 8.0))
	var vol := float(sy.get("vol", 0.3))
	var wave := str(sy.get("wave", "square"))
	var data := PackedByteArray()
	data.resize(n * 2)
	var phase := 0.0
	var hold := 0.0
	for i in n:
		var t := float(i) / rate
		var f := lerpf(f0, f1, t / dur)
		phase = fmod(phase + f / rate, 1.0)
		var v := 0.0
		match wave:
			"sine": v = sin(phase * TAU)
			"saw": v = phase * 2.0 - 1.0
			"noise":
				if i % 3 == 0:   # sample-and-hold noise: crunchier
					hold = randf_range(-1.0, 1.0)
				v = hold
			_: v = 1.0 if phase < 0.5 else -1.0
		v *= vol * exp(-decay * t)
		v = round(v * 24.0) / 24.0   # bit crush
		data.encode_s16(i * 2, int(clamp(v, -1.0, 1.0) * 32767))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	return w
