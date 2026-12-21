extends RefCounted
## Silk city walk check (docs/SILK_CITY_LOOK.md): loads every rooms/sc_*.tscn, and from the room's "start"
## spawn checks the navmesh reaches every exit and every person (kit buildings must keep doors walkable), that
## every exit's target room and spawn exist, and counts the kit buildings, dressing and crowd spawns.
##     godot --headless --path . --quit-after 90000 -- --adventure silk_city --silk-test
## Prints "[silk] <room> <what> PASS|FAIL" and "[silk] RESULT fails=N".

var main
var fails := 0


func ok(label: String, cond: bool, detail := "") -> void:
	if not cond:
		fails += 1
	print("[silk] %s %s %s" % ["PASS" if cond else "FAIL", label, detail])


func _reach(from: Vector3, to: Vector3, within: float) -> bool:
	var p: PackedVector3Array = main.nav_path(from, to)
	return p.size() > 0 and Vector2(p[p.size() - 1].x, p[p.size() - 1].z).distance_to(Vector2(to.x, to.z)) <= within


## Wall Shape (data: abilities sc_wall_shape -> status sc_war_form): the war form raises AC by the status mod.
func _bat_knight(u) -> void:
	ok("bat knight has Wall Shape", "sc_wall_shape" in u.abilities and int(u.uses.get("sc_wall_shape", 0)) == 2, str(u.uses))
	var before: int = u.ac
	u.add_status("sc_war_form", 600)
	ok("bat knight war form AC", u.ac == before + 4, "%d -> %d" % [before, u.ac])
	u.remove_status("sc_war_form")
	ok("bat knight back to wright form", u.ac == before)


func run(m) -> void:
	main = m
	await main.get_tree().create_timer(0.5).timeout
	for id in GameData.file_ids("res://rooms", "tscn"):
		if not str(id).begins_with("sc_"):
			continue
		await main.load_room(id, "start")
		for i in 3:
			await main.get_tree().physics_frame
		var room: Node = main.room
		var from: Vector3 = main.leader().global_position
		var kit := room.find_children("*", "PSXBuilding", true, false).size()
		var dress := room.find_children("*", "PSXDressing", true, false).size()
		var crowd := room.find_children("*", "CrowdSpawn", true, false).size()
		print("[silk] %s buildings=%d dressing=%d crowds=%d" % [id, kit, dress, crowd])
		for ex in room.find_children("*", "RoomExit", true, false):
			var to_room := str(ex.to_room)
			if to_room == id:
				continue   # stairs inside the room (crypt, cellar): reached through their partner exit
			var target_ok := to_room == "@world_map" or ResourceLoader.exists("res://rooms/%s.tscn" % to_room)
			if target_ok and to_room != "@world_map":
				var txt := FileAccess.get_file_as_string("res://rooms/%s.tscn" % to_room)
				target_ok = txt.contains('spawn_name = "%s"' % ex.to_spawn)
			ok("%s exit %s" % [id, ex.name], target_ok and _reach(from, ex.global_position, float(ex.radius) + 0.6), "-> %s/%s" % [to_room, ex.to_spawn])
		for u in room.get_units():
			if u.unit_id == "sc_bat_knight":
				_bat_knight(u)
			if u.faction == "player":
				continue
			ok("%s reach %s" % [id, u.name], _reach(from, u.global_position, 2.0))
	await _barks()
	await _music()
	print("[silk] RESULT fails=%d" % fails)
	main.get_tree().quit()


## Barks (data/barks.json): a named person and a crowd sprite each bark when the leader walks up.
func _barks() -> void:
	var b: Barks = main.city.barks
	await main.load_room("sc_merchant_gate", "start")
	var guard = main.room.get_units().filter(func(u): return u.unit_id == "sc_gate_clerk").front()
	var before := b.shown
	await _stand_near(guard)
	await main.get_tree().create_timer(1.5).timeout
	ok("bark: gate clerk", b.shown > before and b.last_line.contains("SC-005"), b.last_line)
	await main.load_room("sc_market_square", "start")
	var crowd = main.room.find_child("MarketW", true, false)
	await main.get_tree().create_timer(1.0).timeout
	for u in main.room.get_units():
		u.global_position += Vector3(0, 0, 200)   # out of range: only the crowd may bark
	before = b.shown
	await _stand_near(crowd.people()[0])
	await main.get_tree().create_timer(1.5).timeout
	ok("bark: market crowd", b.shown > before and b.last_line.contains("SC-043"), b.last_line)


## Regional music (adventures.json room_rings / ring_music): each room plays its ring's track.
func _music() -> void:
	var adv: Dictionary = GameState.adventure_data()
	for room in ["sc_market_square", "sc_waterfront", "sc_tavern", "sc_outskirts_east"]:
		await main.load_room(room, "start")
		var want := str(adv["ring_music"][adv["room_rings"][room]])
		ok("music %s" % room, Audio._music_id == want, "%s (want %s)" % [Audio._music_id, want])


func _stand_near(n: Node3D) -> void:
	for p in main.party:
		p.stop()
		p.global_position = n.global_position + Vector3(1.2, 0, 0)
	main.city.barks.room_changed()
	main.city.barks._room_cd = 0.0
	await main.get_tree().physics_frame
