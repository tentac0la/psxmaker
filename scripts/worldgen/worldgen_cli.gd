class_name WorldgenCli
## Headless campaign generator (the title screen runs it and quits). Same path as Story > Generator's
## "Generate campaign…": generate, write the data, build the rooms, then validate and print a summary.
##   godot --headless --path . -- --worldgen <id> [--seed N] [--nations N] [--map small|medium|large]
##   godot --headless --path . -- --worldgen-encounters   (rebuilds data/worldgen/encounters.json "tables")
## Any other setting from tables.json "defaults" can be given as --set key=value (ints where they parse).


static func wants(args: PackedStringArray) -> bool:
	return "--worldgen" in args or "--worldgen-encounters" in args


static func _arg(args: PackedStringArray, flag: String, dflt := "") -> String:
	var at := args.find(flag)
	return args[at + 1] if at >= 0 and at + 1 < args.size() else dflt


## Settings from the command line laid over CampaignGen.default_settings().
static func settings_from(args: PackedStringArray) -> Dictionary:
	var s := CampaignGen.default_settings()
	if _arg(args, "--seed") != "":
		s["seed"] = int(_arg(args, "--seed"))
	if _arg(args, "--nations") != "":
		s["nations"] = int(_arg(args, "--nations"))
	if _arg(args, "--map") != "":
		s["map_size"] = _arg(args, "--map")
	for i in args.size():
		if args[i] == "--set" and i + 1 < args.size() and "=" in args[i + 1]:
			var kv := args[i + 1].split("=", true, 1)
			s[kv[0]] = int(kv[1]) if kv[1].is_valid_int() else kv[1]
	return s


## Generates, writes and builds campaign `id`. Returns {"camp", "files", "rooms_code", "problems"}.
static func generate(id: String, settings: Dictionary) -> Dictionary:
	var camp := CampaignGen.generate(settings)
	var files := CampaignGen.write(camp, id)
	var code := CampaignGen.run_room_builder(id)
	var problems := CampaignGen.validate("res://data/campaigns/%s/world.json" % CampaignGen._id(id), "worldgen " + id)
	return {"camp": camp, "files": files, "rooms_code": code, "problems": problems}


static func run(args: PackedStringArray) -> int:
	if "--worldgen-encounters" in args:   # rebuild data/worldgen/encounters.json "tables" from its settings
		var n := WorldgenEncounters.build()
		var probs := WorldgenEncounters.validate()
		print("[worldgen] encounters.json: %d hostile entries; %d problem(s)" % [n, probs.size()])
		for pr in probs:
			print("[worldgen] problem: " + str(pr))
		return 0 if probs.is_empty() else 1
	var id := _arg(args, "--worldgen")
	if id == "" or id.begins_with("--"):
		print("[worldgen] usage: --worldgen <id> [--seed N] [--nations N] [--map small|medium|large] [--set key=value]")
		return 1
	var r := generate(id, settings_from(args))
	print("[worldgen] " + CampaignGen.summary(r["camp"]).replace("\n", "\n[worldgen] "))
	print("[worldgen] wrote: %s" % ", ".join(r["files"]))
	print("[worldgen] rooms: %s" % ("built" if r["rooms_code"] == 0 else "builder failed (exit %d)" % r["rooms_code"]))
	for p in r["problems"]:
		print("[worldgen] problem: " + str(p))
	print("[worldgen] %d problem(s). Play: godot --path . -- --adventure gen_%s" % [r["problems"].size(), CampaignGen._id(id)])
	return 0 if r["problems"].is_empty() and r["rooms_code"] == 0 else 1
