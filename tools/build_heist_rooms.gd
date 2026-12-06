extends "res://tools/build_isle_rooms.gd"
## One-off: generates the mouse heist rooms (rooms/shoes_heist_*.tscn) ONLY, then quits.
##     godot --headless --path . res://tools/build_heist_rooms.tscn            # all four (overwrites them)
##     ... -- shoes_heist_pantry                                              # just one
## Reuses the island builder's helpers (its _ready never runs here); never builds the demo, island or any other system's rooms.
## After the first run, edit the rooms in the editor (PSX Room dock) like any other; don't re-run over rooms you changed.

const ROOMS := ["shoes_heist_burrow", "shoes_heist_festival", "shoes_heist_pantry", "shoes_heist_escape"]
const LABELS := {"shoes_heist_burrow": "Burrow", "shoes_heist_festival": "Festival", "shoes_heist_pantry": "Pantry cellar", "shoes_heist_escape": "Rooftops"}
const TREES := ["nature_tree_default", "nature_tree_oak", "nature_tree_fat", "nature_tree_detailed"]
const SHRUBS := ["nature_plant_bush", "nature_plant_bushdetailed", "nature_plant_flattall", "nature_flower_reda", "nature_flower_yellowa", "nature_flower_purplea"]


func _ready() -> void:
	var only: Array = Array(OS.get_cmdline_user_args()).filter(func(a): return str(a).begins_with("shoes_heist_"))
	for id in ROOMS:
		if only.is_empty() or id in only:
			print("[heist] building ", id)
			call("_" + id)
			await _save(id)
	get_tree().quit()


# --- helpers ---------------------------------------------------------------------------

func _door(n: String, to_room: String, to_spawn: String, pos: Vector3) -> void:
	var ex := RoomExit.new()
	ex.to_room = to_room
	ex.to_spawn = to_spawn
	ex.label = str(LABELS.get(to_room, ""))
	ex.radius = 1.1
	_marker(n, ex, pos)


## An interactable of a data/interactables.json kind (the kind carries its dialogue / lock / trap data).
func _obj(n: String, kind: String, pos: Vector3, prop := "") -> void:
	var it := InteractableSpawn.new()
	it.kind = kind
	it.prop = prop
	_marker(n, it, pos)


## A wall across x from x0..x1 at depth z with a doorway gap [-1.0, 1.0] (the closed door fills it).
func _split_wall(prefix: String, z: float, x0: float, x1: float, gap: float) -> void:
	_block(prefix + "L", Vector3((x0 - gap) / 2.0, 0.6, z), Vector3(-gap - x0, 1.2, 0.4), "wall")
	_block(prefix + "R", Vector3((gap + x1) / 2.0, 0.6, z), Vector3(x1 - gap, 1.2, 0.4), "wall")


func _frame(half: Vector2) -> void:
	_block("WallN", Vector3(0, 0.6, -half.y - 0.2), Vector3(half.x * 2 + 0.8, 1.2, 0.4), "wall")
	_block("WallS", Vector3(0, 0.6, half.y + 0.2), Vector3(half.x * 2 + 0.8, 1.2, 0.4), "wall")
	_block("WallW", Vector3(-half.x - 0.2, 0.6, 0), Vector3(0.4, 1.2, half.y * 2), "wall")
	_block("WallE", Vector3(half.x + 0.2, 0.6, 0), Vector3(0.4, 1.2, half.y * 2), "wall")


# --- rooms -----------------------------------------------------------------------------

## The crew's burrow: briefing (Gran), the plan table, practice objects. Exit east to the festival.
func _shoes_heist_burrow() -> void:
	_begin("shoes_heist_burrow")
	_mood("explore", Color("#b09a80"), 0.55, 0.45, Color("#ffd8a0"), Color("#1c1610"))
	_ground("Floor", Vector3(0, -0.25, 0), Vector3(14, 0.5, 10), SAND)
	_frame(Vector2(7, 5))
	_prop("Bedroll1", "survival_bedroll", Vector3(-6, 0, 3.8), 90)
	_prop("Bedroll2", "survival_bedroll", Vector3(-6, 0, 2.2), 90)
	_prop("Barrel", "survival_barrel", Vector3(6.2, 0, -4), 0)
	_prop("Pots", "dungeon_pot", Vector3(-6.2, 0, -4.2), 30)
	_prop("Lantern", "survival_campfire_stand", Vector3(0, 0, 0.4), 0)
	_spawn("Start", "start", Vector3(-3.5, 0, 3.2))
	_spawn("FromFestival", "from_festival", Vector3(5, 0, 0))
	_door("ToFestival", "shoes_heist_festival", "from_burrow", Vector3(6.2, 0, 0))
	var gran := _unit("Gran", "shoes_gran", Vector3(-4.2, 0, -0.8), "neutral", "hold")
	gran.dialogue = "heist_gran"
	_obj("PlanTable", "heist_map", Vector3(1.2, 0, -3.4), "dungeon_table")
	_obj("CheeseCrate", "heist_taste", Vector3(-2.8, 0, -3.8), "survival_box_open")
	_obj("CostumeRack", "heist_costumes", Vector3(4.6, 0, -3.2), "dungeon_banner")
	_obj("TrainingRope", "heist_rope", Vector3(4.4, 0, 3.4), "survival_tree_log")
	_obj("OathJar", "heist_oath", Vector3(0.2, 0, 2.8), "nature_pot_large")


## The spring festival: stalls and a crowd to distract, a guard dog, the cellar grate to the north.
func _shoes_heist_festival() -> void:
	_begin("shoes_heist_festival")
	_mood("explore", Color("#c0d0b0"), 0.6, 0.7, Color("#fff0d0"), Color("#506890"))
	_ground("Green", Vector3(0, -0.25, 0), Vector3(18, 0.5, 14), GRASS)
	_edge("Tree", TREES, Vector2(9, 7), 1.5, [{"side": "w", "from": -1.5, "to": 1.5}, {"side": "n", "from": -1.6, "to": 1.6}], 71)
	_split_wall("Hedge", -5.0, -9.0, 9.0, 1.0)
	_scatter("Bloom", SHRUBS, Rect2(-8, -4, 16, 11), 16, [Vector3(-7, 0.8, 2.0), Vector3(0, 0, 2.0), Vector3(0, -5, 2.0)], 72)
	_prop("TentA", "nature_tent_detailedopen", Vector3(-7, 0, -3), 20)
	_prop("TentB", "nature_tent_smallopen", Vector3(7.5, 0, 3), 160)
	_spawn("Start", "start", Vector3(-7, 0, 0.8))
	_spawn("FromBurrow", "from_burrow", Vector3(-7, 0, 0.8))
	_spawn("FromPantry", "from_pantry", Vector3(0, 0, -5.9))
	_door("ToBurrow", "shoes_heist_burrow", "from_festival", Vector3(-8.2, 0, 0))
	_door("ToPantry", "shoes_heist_pantry", "from_festival", Vector3(0, 0, -6.4))
	_obj("Grate", "heist_gate", Vector3(0, 0, -5.0), "survival_box_large")
	var jug := _unit("Juggler", "shoes_juggler", Vector3(-3, 0, 2.2), "neutral", "hold")
	jug.dialogue = "heist_juggler"
	var ven := _unit("Vendor", "shoes_vendor", Vector3(3.4, 0, 3.6), "neutral", "hold")
	ven.dialogue = "heist_vendor"
	var dog := _unit("Dog", "shoes_dog", Vector3(5.2, 0, -2.8), "neutral", "hold")
	_watch("DogWatch", "heist_dog_watch", Vector3(5.2, 0, -2.8))
	dog.dialogue = "heist_dog"
	dog.group = "dog"
	dog.hostile_flag = "dog_hostile"
	_obj("RingToss", "heist_rings", Vector3(-5.2, 0, -3.2), "survival_workbench")
	_obj("Puddle", "heist_puddle", Vector3(-0.5, 0, -2.6), "nature_ground_rivertile")
	_obj("RibbonPole", "heist_pole", Vector3(6.4, 0, 1.0), "nature_tree_thin")
	_obj("Scarecrow", "heist_scarecrow", Vector3(-6.5, 0, 4.4), "nature_statue_column")
	_obj("Bunting", "heist_bunting", Vector3(1.8, 0, 0.2), "survival_signpost_single")
	_obj("NoticeBoard", "heist_board", Vector3(-1.2, 0, 5.4), "survival_signpost")
	_obj("Pedestal", "heist_pedestal", Vector3(7, 0, -4), "nature_statue_block")
	_obj("GardenCart", "heist_gardener", Vector3(-3.4, 0, -4.1), "survival_resource_wood")


## The pantry cellar: the cat, a mousetrap, shelves, and the vault (with an air vent for plan B) holding the Grand Wheel.
func _shoes_heist_pantry() -> void:
	_begin("shoes_heist_pantry")
	_mood("explore", Color("#8a8a9a"), 0.4, 0.3, Color("#ffe0b0"), Color("#0c0c14"))
	_ground("Flags", Vector3(0, -0.25, 0), Vector3(14, 0.5, 12), STONE)
	_frame(Vector2(7, 6))
	_split_wall("VaultWall", -1.5, -7.0, 7.0, 1.0)
	_prop("Sacks", "survival_box", Vector3(-6.2, 0, 5.2), 10)
	_prop("Crates", "survival_box_large", Vector3(6.2, 0, 5.2), 350)
	_prop("Cask", "dungeon_barrel", Vector3(-6.3, 0, -3.2), 0)
	_prop("Torch", "survival_campfire_stand", Vector3(6.2, 0, -3.2), 0)
	_spawn("Start", "start", Vector3(0, 0, 4.2))
	_spawn("FromFestival", "from_festival", Vector3(0, 0, 4.2))
	_spawn("FromEscape", "from_escape", Vector3(0, 0, -4.2))
	_door("ToFestival", "shoes_heist_festival", "from_pantry", Vector3(0, 0, 5.4))
	_door("ToRooftops", "shoes_heist_escape", "from_pantry", Vector3(0, 0, -5.3))
	var cat := _unit("Cat", "shoes_cat", Vector3(-3.6, 0, 1.4), "neutral", "hold")
	_watch("CatWatch", "heist_cat_watch", Vector3(-3.6, 0, 1.4))
	cat.dialogue = "heist_cat"
	cat.group = "cat"
	cat.hostile_flag = "cat_hostile"
	_obj("Trap", "heist_trap", Vector3(2.4, 0, 1.0))
	_obj("SpiceShelf", "heist_shelf", Vector3(-5.6, 0, 3.6), "dungeon_wood_structure")
	_obj("Pulley", "heist_pulley", Vector3(5.6, 0, 3.0), "survival_workbench_anvil")
	_obj("PickleBarrel", "heist_pickles", Vector3(-5.6, 0, -0.6), "survival_barrel_open")
	_obj("Vent", "heist_vent", Vector3(3.8, 0, -0.5), "dungeon_rocks")
	_obj("VaultDoor", "heist_vault", Vector3(0, 0, -1.5), "dungeon_chest")
	_obj("GrandWheel", "heist_wheel", Vector3(0, 0, -3.3), "lpc_objects_kitchen_01")


## The rooftops and the lane home: an owl on watch, a drainpipe, a clothesline, a hay cart, and the getaway hole.
func _shoes_heist_escape() -> void:
	_begin("shoes_heist_escape")
	_mood("explore", Color("#a0a8d0"), 0.5, 0.35, Color("#c0c8ff"), Color("#10142c"))
	_ground("Roof", Vector3(0, -0.25, 0), Vector3(16, 0.5, 10), STONE)
	_edge("Chimney", ["nature_rock_talla", "nature_rock_largea", "nature_stone_talla", "nature_rock_tallb"], Vector2(8, 5), 2.0, [{"side": "w", "from": -1.5, "to": 1.5}], 73)
	_spawn("Start", "start", Vector3(-5.6, 0, 0))
	_spawn("FromPantry", "from_pantry", Vector3(-5.6, 0, 0))
	_door("ToPantry", "shoes_heist_pantry", "from_escape", Vector3(-7.2, 0, 0))
	var owl := _unit("Owl", "shoes_owl", Vector3(0.5, 0, -2.4), "neutral", "hold")
	_watch("OwlWatch", "heist_owl_watch", Vector3(0.5, 0, -2.4))
	owl.dialogue = "heist_owl"
	owl.group = "owl"
	owl.hostile_flag = "owl_hostile"
	_obj("Drainpipe", "heist_gutter", Vector3(-2.6, 0, 3.0), "survival_signpost_single")
	_obj("Clothesline", "heist_line", Vector3(3.2, 0, 3.0), "survival_signpost")
	_obj("HayCart", "heist_hay", Vector3(4.6, 0, -3.0), "survival_resource_wood")
	_obj("Getaway", "heist_finish", Vector3(6.6, 0, 0.4), "nature_stump_round")


## A circle around a guard: walking into it rolls Sneak without asking (heist_<guard>_watch cutscene).
func _watch(n: String, cutscene: String, pos: Vector3) -> void:
	var cut := CutsceneTrigger.new()
	cut.cutscene = cutscene
	cut.radius = 3.0
	_marker(n, cut, pos)
