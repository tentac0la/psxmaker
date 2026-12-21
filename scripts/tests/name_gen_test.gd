extends RefCounted
## Prints names from the project's name generator (CampaignGen.markov_name over the CC BY Ironsworn corpus) for
## a recorded seed, through the game's normal boot (a bare -s script around it hung once):
##     godot --headless --path . --quit-after 20000 -- --adventure silk_city --name-gen 1215
## Prints "[names] seed=<s> <i>: <name>" for the first five draws.


func run(m) -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--name-gen")
	var s := int(args[i + 1]) if i >= 0 and i + 1 < args.size() else 1
	var ng: Dictionary = CampaignGen._read(CampaignGen.TABLES).get("name_generator", {})
	var corpus := CampaignGen._corpus(CampaignGen._read(CampaignGen.NAMES), ng)
	var rng := RandomNumberGenerator.new()
	rng.seed = s
	for k in 5:
		print("[names] seed=%d %d: %s" % [s, k, CampaignGen.markov_name(rng, corpus, ng)])
	m.get_tree().quit()
