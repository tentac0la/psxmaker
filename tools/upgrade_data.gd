extends SceneTree
## Upgrades every data file to the current data format (scripts/data_formats.gd), then quits.
##     godot --headless --path . -s tools/upgrade_data.gd             # write the upgrades
##     godot --headless --path . -s tools/upgrade_data.gd -- --check  # only list files that are not current
## Story › Adventures › "Upgrade data files" does the same from the editor.

func _init() -> void:
	if "--check" in OS.get_cmdline_user_args():
		var st := DataFormats.stale()
		for s in st:
			print("[formats] %s: format %d, current %d" % s)
		print("[formats] %d file(s) not current" % st.size())
	else:
		var msgs := DataFormats.upgrade_all()
		for m in msgs:
			print("[formats] " + str(m))
		print("[formats] %d file(s) upgraded" % msgs.size())
	quit()
