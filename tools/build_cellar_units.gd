extends Node
## Adds the cellar one-shot's people and objects to rooms/5e_cellar.tscn without touching anything the
## owner placed (layout, props, Martha, spawn). Safe to re-run: nodes it already added are replaced.
##   godot --headless --path . res://tools/build_cellar_units.tscn

const ROOM := "res://rooms/5e_cellar.tscn"


func _ready() -> void:
	var ps: PackedScene = load(ROOM)
	var root: Node = ps.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
	_unit(root, "Gail", "cellar_gail", Vector3(4.4, 0, -2.4), "neutral", "cellar_gail")
	_unit(root, "Tomas", "cellar_tomas", Vector3(4.3, 0, 5.6), "neutral", "cellar_tomas")
	# Shemshime: one variant per traveller lost this loop (scripts/modules/cellar)
	_unit(root, "Shemshime1", "shemshime", Vector3(0, 0, 3.5), "enemy", "", "cellar_deaths == 1", "shemshime")
	_unit(root, "Shemshime2", "shemshime_2", Vector3(0, 0, 3.5), "enemy", "", "cellar_deaths == 2", "shemshime")
	_unit(root, "Shemshime3", "shemshime_3", Vector3(0, 0, 3.5), "enemy", "", "cellar_deaths >= 3", "shemshime")
	_object(root, "SendingStone", "cellar_stone", "survival_rock_a", Vector3(4.2, 0, -5.6))   # the Mentor's stone, by Gail
	_object(root, "Notebook", "cellar_notes", "dungeon_table", Vector3(-6.2, 0, -0.6))   # Lu'un's notes, far from the stone
	var evs: PackedStringArray = root.get("events")
	if not "cellar_enter" in evs:
		evs.append("cellar_enter")
	root.set("events", evs)
	var uid := ResourceLoader.get_resource_uid(ROOM)
	ps.pack(root)   # repack the loaded scene so it keeps its path and uid
	print("[cellar build] save: ", ResourceSaver.save(ps, ROOM), " uid kept: ", ResourceLoader.get_resource_uid(ROOM) == uid)
	root.free()
	get_tree().quit()


func _unit(root: Node, node_name: String, uid: String, pos: Vector3, faction: String, dlg: String, when := "", group := "") -> void:
	var old := root.get_node_or_null(node_name)
	if old:
		root.remove_child(old)
		old.free()
	var u := UnitSpawn.new()
	u.name = node_name
	u.unit_id = uid
	u.faction = faction
	u.role = "cautious" if faction == "neutral" else "aggressive"
	u.dialogue = dlg
	u.when = when
	u.group = group
	root.add_child(u)
	u.owner = root
	u.position = pos


func _object(root: Node, node_name: String, dlg: String, prop: String, pos: Vector3) -> void:
	var old := root.get_node_or_null(node_name)
	if old:
		root.remove_child(old)
		old.free()
	var st := InteractableSpawn.new()
	st.name = node_name
	st.kind = "sign"
	st.dialogue = dlg
	st.prop = prop
	root.add_child(st)
	st.owner = root
	st.position = pos
