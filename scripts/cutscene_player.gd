class_name CutscenePlayer
extends Node
## Plays data/cutscenes/<id>.json. A cutscene is a list of steps run in order:
##   {"cinematic": true|false}               hide/show the HUD
##   {"fade": "out"|"in", "time": 0.4}
##   {"camera": "<who>" | [x, y, z], "zoom": 8, "rotate": 1}   follow a unit or look at a point
##   {"move": "<who>", "to": [x, z] | "<who>", "wait": true}     walk (wait = finish before next step)
##   {"face": "<who>", "to": [x, z] | "<who>"}
##   {"anim": "<who>", "name": "slash"}
##   {"line": {"speaker": "...", "text": "...", "portrait": "#hex"}}   one dialogue box
##   {"line": {"from": ["ranger", "rogue"], "text": "..."}}   said by the first of them in the party
##   {"say": "<dialogue id>"}                plays a whole conversation (its events fire at the end)
##   {"wait": 0.5}   {"set": {"flag": value}}   {"sfx": "id"}   {"music": "id"}
## <who> = "leader", a party unit id ("fighter"), or a room unit's uid / unit id / node name.
## Top level: "once_flag" (set when it plays; it won't play again), "when" (condition).

var main


func can_play(id: String) -> bool:
	var cs := GameState.load_json("res://data/cutscenes/%s.json" % id)
	if cs.is_empty():
		return false
	if cs.has("once_flag") and GameState.get_flag(str(cs["once_flag"])):
		return false
	return Rules.eval(str(cs.get("when", "")))


func play(id: String) -> void:
	var cs := GameState.load_json("res://data/cutscenes/%s.json" % id)
	if cs.is_empty():
		push_error("Cutscene not found: " + id)
		return
	if cs.has("once_flag"):
		GameState.set_flag(str(cs["once_flag"]))
	var rig: CameraRig = main.camera_rig
	var saved_target: Node3D = rig.target
	var saved_zoom: float = rig.camera.size
	main.mode = main.Mode.BUSY
	main.busy = true
	main.path_preview.clear()
	for u in main.party:
		u.stop()
	for step in cs.get("steps", []):
		await _step(step)
	main.hud.set_cinematic(false)
	rig.target = saved_target if is_instance_valid(saved_target) else main.leader()
	rig.camera.size = saved_zoom
	main.busy = false
	if main.mode == main.Mode.BUSY:   # a step may have started combat or dialogue
		main.mode = main.Mode.EXPLORE


func _step(s: Dictionary) -> void:
	var rig: CameraRig = main.camera_rig
	if s.has("cinematic"):
		main.hud.set_cinematic(bool(s["cinematic"]))
	if s.has("fade"):
		await main.hud.fade(str(s["fade"]) == "out", float(s.get("time", 0.4)))
	if s.has("camera"):
		var c = s["camera"]
		if c is Array:
			var marker := Node3D.new()
			main.world.add_child(marker)
			marker.global_position = Vector3(c[0], c[1], c[2])
			rig.target = marker
			marker.tree_exiting.connect(func(): pass)
		else:
			var u := unit(str(c))
			if u:
				rig.target = u
		if s.has("zoom"):
			var tw := rig.create_tween()
			tw.tween_property(rig.camera, "size", float(s["zoom"]), float(s.get("time", 0.6)))
		if s.has("rotate"):
			rig.rotate_step(int(s["rotate"]))
		await main.get_tree().create_timer(float(s.get("time", 0.6))).timeout
	if s.has("move"):
		var u := unit(str(s["move"]))
		if u:
			var dest := _point(s.get("to"))
			var path: PackedVector3Array = main.nav_path(u.global_position, dest)
			if bool(s.get("wait", true)):
				await u.move_along(path)
			else:
				u.follow_path(path)
	if s.has("face"):
		var u := unit(str(s["face"]))
		if u:
			u.act("", _point(s.get("to")))
	if s.has("anim"):
		var u := unit(str(s["anim"]))
		if u:
			u.act(str(s.get("name", "slash")), u.global_position + u.facing)
			await main.get_tree().create_timer(0.6).timeout
	if s.has("line"):
		var l: Dictionary = s["line"]
		var ln := {"speaker": l.get("speaker", ""), "text": l.get("text", ""), "portrait": l.get("portrait", "#222222")}
		if l.has("from"):   # {"from": ["ranger", "rogue"]}: whoever of them is along says it
			ln["from"] = l["from"]
		Dialogue.start_data({"start": "l", "nodes": {"l": ln}})
		await Dialogue.finished
	if s.has("check"):   # {"check": {...skill, dc, "passive": 6}, "success": {"say", "set"}, "failure": {...}}
		var c: Dictionary = s["check"]
		var who: Unit = main.leader()
		if str(c.get("who", "")) == "best":
			for pu in main.party.filter(func(x): return x.alive):
				if pu.check_bonus(str(c.get("skill", ""))) > who.check_bonus(str(c.get("skill", ""))):
					who = pu
		var passed := false
		if c.has("passive"):
			passed = Dialogue.passive_check(who, c)
		else:
			var r: Dictionary = Rules.check(who, str(c.get("skill", "")), int(c.get("dc", 10)))
			passed = bool(r.get("success", false))
			main.hud.post("%s %s check: %s" % [who.display_name, Rules.pretty(str(c.get("skill", ""))), "success" if passed else "failure"])
		var br: Dictionary = s.get("success" if passed else "failure", {})
		for k in br.get("set", {}):
			GameState.set_flag(k, br["set"][k])
		if br.has("say"):
			Dialogue.start(str(br["say"]))
			if Dialogue.active:
				await Dialogue.finished
	if s.has("say"):
		Dialogue.start(str(s["say"]))
		if Dialogue.active:
			await Dialogue.finished
	if s.has("set"):
		for k in s["set"]:
			GameState.set_flag(k, s["set"][k])
	if s.has("sfx"):
		Audio.sfx(str(s["sfx"]))
	if s.has("music"):
		Audio.music(str(s["music"]))
	if s.has("wait"):
		await main.get_tree().create_timer(float(s["wait"])).timeout


func unit(who: String) -> Unit:
	if who == "leader":
		return main.leader()
	for u in main.party:
		if u.unit_id == who:
			return u
	for u in main.room.get_units():
		if u.uid == who or u.unit_id == who or u.uid.ends_with("_" + who):
			return u
	return null


func _point(v) -> Vector3:
	if v is Array:
		return Vector3(float(v[0]), 0.0, float(v[1]))
	var u := unit(str(v))
	return u.global_position if u else Vector3.ZERO
