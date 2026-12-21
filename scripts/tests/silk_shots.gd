extends RefCounted
## Screenshots for docs/SILK_CITY_SYSTEMS.md (needs a display):
##     xvfb-run -a godot --path . --rendering-driver opengl3 -- --adventure silk_city --silk-shots docs/screens/silk
## Writes guild.png, cat.png, bark.png (and jail.png once the jail room exists).

var main
var out := "/tmp"


func _shot(name: String) -> void:
	for i in 3:
		await RenderingServer.frame_post_draw
	var img: Image = main.get_viewport().get_texture().get_image()
	img.resize(640, 480, Image.INTERPOLATE_NEAREST)
	img.save_png("%s/%s.png" % [out, name])
	print("[shots] ", name)


func _leader_at(p: Vector3) -> void:
	for u in main.party:
		u.stop()
		u.global_position = p
	main.camera_rig.snap_to_target()


func run(m) -> void:
	main = m
	var args := OS.get_cmdline_user_args()
	var i := args.find("--silk-shots")
	if i + 1 < args.size():
		out = args[i + 1]
	await main.get_tree().create_timer(0.5).timeout
	await main.load_room("sc_guild", "start")
	main.camera_rig.camera.size = 9.0
	await _leader_at(Vector3(-1, 0, -2.5))
	await main.get_tree().create_timer(0.6).timeout
	await _shot("guild")
	await main.load_room("sc_market_square", "start")
	var c: Dictionary = main.city.cats.cats[0]
	c["wait"] = 99.0
	c["hole_t"] = 99.0
	await _leader_at(c["node"].global_position + Vector3(1.4, 0, 1.0))
	main.camera_rig.camera.size = 6.0
	main.city.cats.approach(c["node"])
	await main.get_tree().create_timer(0.4).timeout
	print("[shots] cat state=%s pos=%s vis=%s lead=%s" % [c["state"], c["node"].global_position, c["node"].visible, main.leader().global_position])
	await _shot("cat")
	await main.load_room("sc_market_square", "start")
	var crowd = main.room.find_child("MarketW", true, false)
	await main.get_tree().create_timer(0.5).timeout
	await _leader_at(crowd.people()[0].global_position + Vector3(1.5, 0, 1.0))
	main.camera_rig.camera.size = 7.0
	main.city.barks._room_cd = 0.0
	main.city.barks.room_changed()
	main.city.barks._room_cd = 0.0
	await main.get_tree().create_timer(1.0).timeout
	await _shot("bark")
	if ResourceLoader.exists("res://rooms/sc_jail.tscn"):
		await main.load_room("sc_jail", "cell")
		main.camera_rig.anchor = Vector3(-2, 0, -2)
		main.camera_rig.camera.size = 11.0
		main.camera_rig.snap_to_target()
		await _shot("jail")
	main.get_tree().quit()
