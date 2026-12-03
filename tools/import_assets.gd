extends SceneTree
## Terminal version of the PSX Room panel's Import tab (see tools/asset_importer.gd):
##     godot --headless --path . --script res://tools/import_assets.gd            # every pack in import/
##     godot --headless --path . --script res://tools/import_assets.gd -- --pack forest
##     ... -- --dry-run


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var only := ""
	var i := args.find("--pack")
	if i >= 0 and i + 1 < args.size():
		only = args[i + 1]
	var imp := AssetImporter.new("", "--dry-run" in args)
	imp.run(only)
	quit()
