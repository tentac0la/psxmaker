class_name ReachTest
extends IsleTest
## Walks the leader to every object you click to use (altars, signs, chests, doors) in the listed rooms and checks it
## ends up in range (main.LOOT_RANGE), i.e. the navmesh reaches it (raised altars need a ramp):
##     godot --headless --path . --quit-after 400000 -- --adventure <id> --reach-test <room>,<room>,...
## Prints "[reach] <room> <object> <dist> PASS|FAIL" and "[reach] RESULT <fails>".


func say(t: String) -> void:
	log.append(t)
	print("[reach] " + t)


func run(m) -> void:
	main = m
	Engine.time_scale = 6.0
	var args: Array = Array(OS.get_cmdline_user_args())
	var at := args.find("--reach-test")
	var rooms: PackedStringArray = str(args[at + 1]).split(",") if at >= 0 and at + 1 < args.size() else PackedStringArray()
	await _wait(1.0)
	while Dialogue.active:
		await talk_through([])
	var fails := 0
	for room_id in rooms:
		await main.load_room(room_id, "start")
		await _wait(0.5)
		for u in main.room.get_units():   # nobody to fight or chat with: just the walking
			if u.faction != "party":
				u.process_mode = Node.PROCESS_MODE_DISABLED
				u.global_position += Vector3(0, -50, 0)
		await _wait(0.2)
		var lead: Unit = main.leader()
		var start: Vector3 = lead.global_position
		for it in main.room._interactables.get_children():
			if not (it is Interactable) or it.is_queued_for_deletion():
				continue
			var obj: Interactable = it
			if not (obj.is_container() or obj.is_talk()):
				continue
			lead.stop()
			lead.global_position = start
			lead.snap_to_ground()
			await _wait(0.1)
			lead.follow_path(main.nav_path(lead.global_position, obj.global_position))
			for i in 60:
				await _wait(0.25)
				if not lead.is_moving():
					break
			var d: float = MoveRules.flat_dist(lead.global_position, obj.global_position)
			var good: bool = d <= main.LOOT_RANGE
			if not good:
				fails += 1
			say("%s %s dist %.2f %s" % [room_id, obj.uid, d, "PASS" if good else "FAIL"])
	say("RESULT fails=%d" % fails)
	main.get_tree().quit()
