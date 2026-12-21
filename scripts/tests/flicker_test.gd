extends RefCounted
## Road flicker check (docs/SILK_CITY_SYSTEMS.md, "road fix"): loads each room, aims the camera at a point, then
## FRAMES times steps the camera away (so the renderer re-sorts its draws) and back, capturing the same view each
## time. Coplanar surfaces (z-fighting) are the only thing that renders differently at the same camera: prints
## "[flicker] <view> flips=N" (pixels that changed by > 0.25 between two captures, checked every 2nd pixel) and
## saves the first capture as <out>/<room>_<i>.png. Needs a display (xvfb-run):
##     godot --path . -- --adventure gen_example --flicker-test gen_example_map@0,0,0@20 [--out /tmp/shots]
## Each view is room@x,y,z@size (size = camera size; 0 = the room's).

const FRAMES := 24
const PAN := 3.0   # metres: the step away that re-sorts the draws

var main


func run(m) -> void:
	main = m
	var args := OS.get_cmdline_user_args()
	var i := args.find("--flicker-test")
	var views: PackedStringArray = args[i + 1].split(";") if i + 1 < args.size() else PackedStringArray()
	var o := args.find("--out")
	var out := args[o + 1] if o >= 0 and o + 1 < args.size() else "/tmp"
	await main.get_tree().create_timer(0.5).timeout
	for v in views:
		var parts := v.split("@")
		await main.load_room(parts[0], "start")
		for u in main.room.get_units() + main.party:
			u.visible = false
		for l in main.room.find_children("*", "Label3D", true, false):
			l.visible = false
		var at := Vector3.ZERO
		if parts.size() > 1:
			var c := parts[1].split(",")
			at = Vector3(float(c[0]), float(c[1]), float(c[2]))
		var rig = main.camera_rig
		rig.anchor = at
		if parts.size() > 2 and float(parts[2]) > 0.0:
			rig.camera.size = float(parts[2])
		rig.snap_to_target()
		for k in 10:
			await main.get_tree().process_frame
		var frames: Array = []
		for k in FRAMES:
			# step away (draw order re-sorts) and come back: the same view must render the same pixels
			rig.anchor = at + Vector3(cos(k * 2.4), 0, sin(k * 2.4)) * PAN * (1 + k % 5)
			rig.snap_to_target()
			await RenderingServer.frame_post_draw
			rig.anchor = at
			rig.snap_to_target()
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			frames.append(main.get_viewport().get_texture().get_image())
		var name := "%s_%d" % [parts[0], views.find(v)]
		frames[0].save_png("%s/%s.png" % [out, name])
		# a slow pan, saved as a strip of frames: snapping-induced depth fights show as speckles that move
		for k in 4:
			rig.anchor = at + Vector3(0.07 * k, 0, 0.05 * k)
			rig.snap_to_target()
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			main.get_viewport().get_texture().get_image().save_png("%s/%s_pan%d.png" % [out, name, k])
		print("[flicker] %s flips=%d" % [v, _flips(frames)])
	main.get_tree().quit()


func _flips(frames: Array) -> int:
	var img: Image = frames[0]
	var w := img.get_width()
	var h := img.get_height()
	var n := 0
	for y in range(0, h, 2):
		for x in range(0, w, 2):
			var changes := 0
			for k in range(1, frames.size()):
				var a: Color = frames[k - 1].get_pixel(x, y)
				var b: Color = frames[k].get_pixel(x, y)
				if absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) > 0.25:
					changes += 1
			if changes > 0:
				n += 1
	return n
