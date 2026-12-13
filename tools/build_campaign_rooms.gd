extends "res://tools/room_builder_helpers.gd"
## Builds the rooms of a GENERATED campaign (scripts/worldgen/campaign_gen.gd), then quits:
##     godot --headless --path . res://tools/build_campaign_rooms.tscn -- <campaign id>
## Story > Generator runs this after "Generate campaign". Reads data/campaigns/<id>/world.json and writes
##   rooms/gen_<id>_map.tscn      the world map: one flat coloured tile per region (terrain colour), a
##                                WorldMapNode per town (label "Town (Region)") and an "at_<town>" spawn by it;
##                                "start" spawn by the start town. Placeholder art: set the tiles' textures
##                                or replace the plane with your own map image in the PSX Room dock.
##   rooms/gen_<id>_<town>.tscn   one small placeholder town square per town: "start" spawn, exit back to
##                                the world map (spawn at_<town>).
## Overwrites these generated rooms each run (regenerate = rebuild); never touches other rooms.

const CELL := 8.0


func _ready() -> void:
	var args := Array(OS.get_cmdline_user_args()).filter(func(a): return not str(a).begins_with("-"))
	if args.is_empty():
		push_error("build_campaign_rooms: pass a campaign id: -- <id>")
		get_tree().quit(1)
		return
	for id in build_all(str(args[0])):
		await _save(id)
	get_tree().quit()


static func map_id(cid: String) -> String:
	return CampaignGen.map_room(cid)


static func town_room(cid: String, town_id: String) -> String:
	return CampaignGen.town_room(cid, town_id)


## Builds every room in turn; _ready saves each before the next _begin (they share room_root).
func build_all(cid: String) -> Array:
	var w := CampaignGen._read("res://data/campaigns/%s/world.json" % cid)
	if w.is_empty():
		push_error("build_campaign_rooms: no data/campaigns/%s/world.json" % cid)
		return []
	_world = w
	_cid = cid
	var ids := [map_id(cid)]
	for tid in w.get("towns", {}):
		ids.append(town_room(cid, tid))
	return ids


var _world: Dictionary = {}
var _cid := ""


## Builds the room with this id, then saves it (the base _save).
func _save(id: String) -> void:
	if id == map_id(_cid):
		_build_map()
	else:
		for tid in _world["towns"]:
			if town_room(_cid, tid) == id:
				_build_town(tid)
	await super(id)


func _build_map() -> void:
	var t := CampaignGen._read(CampaignGen.TABLES)
	var g: int = int(_world.get("grid", 4))
	_begin(map_id(_cid))
	_mood("explore", Color("#8090a0"), 0.6, 0.6, Color("#ffffff"), Color("#202830"))
	var half := g * CELL / 2.0
	_block("MapPlane", Vector3(0, -0.35, 0), Vector3(g * CELL, 0.3, g * CELL), "floor")
	for side in [["RimN", Vector3(0, 0.25, -half - 0.2), Vector3(g * CELL, 0.5, 0.4)], ["RimS", Vector3(0, 0.25, half + 0.2), Vector3(g * CELL, 0.5, 0.4)],
			["RimW", Vector3(-half - 0.2, 0.25, 0), Vector3(0.4, 0.5, g * CELL)], ["RimE", Vector3(half + 0.2, 0.25, 0), Vector3(0.4, 0.5, g * CELL)]]:
		_block(side[0], side[1], side[2], "wall")
	var by_region := {}
	for tid in _world["towns"]:
		var rid: String = _world["towns"][tid]["region"]
		if not by_region.has(rid):
			by_region[rid] = []
		by_region[rid].append(tid)
	var i := 0
	for rid in _world["regions"]:
		var r: Dictionary = _world["regions"][rid]
		var c := Vector3(-half + (float(r["cell"][0]) + 0.5) * CELL, 0, -half + (float(r["cell"][1]) + 0.5) * CELL)
		var tile := "Region%d" % i
		_block(tile, c + Vector3(0, -0.15, 0), Vector3(CELL - 0.3, 0.1, CELL - 0.3), "floor")
		var col := Color(str(t.get("terrains", {}).get(r["terrain"], {}).get("color", "#5a7a50")))
		(geo.get_node(tile) as PSXBlock).color_a = col
		(geo.get_node(tile) as PSXBlock).color_b = col
		var towns: Array = by_region.get(rid, [])
		for k in towns.size():
			var tid: String = towns[k]
			var ang := TAU * float(k) / maxf(1.0, towns.size()) + 0.4
			var p := c + Vector3(cos(ang), 0, sin(ang)) * (CELL * 0.28 if towns.size() > 1 else 0.0)
			var n := WorldMapNode.new()
			n.label = "%s (%s)" % [_world["towns"][tid]["name"], r["name"]]
			n.to_room = town_room(_cid, tid)
			n.to_spawn = "start"
			n.radius = 0.8
			_marker("Node_" + tid, n, p)
			_spawn("At_" + tid, "at_" + tid, p + Vector3(0, 0, 1.6))
			if tid == str(_world.get("start", {}).get("town", "")):
				_spawn("Start", "start", p + Vector3(1.6, 0, 1.6))
		i += 1


func _build_town(tid: String) -> void:
	var town: Dictionary = _world["towns"][tid]
	_begin(town_room(_cid, tid))
	_mood("explore", Color("#a09080"), 0.7, 0.8, Color("#fff0d0"), Color("#304050"))
	var w := 10.0 if town["size"] in ["hamlet", "village"] else 14.0
	_block("Ground", Vector3(0, -0.25, 0), Vector3(w, 0.5, w), "floor")
	_tex("Ground", DIRT)
	_box(w, w, false, true, CEMENT)
	_spawn("Start", "start", Vector3(0, 0, w / 2 - 2))
	var ex := RoomExit.new()
	ex.to_room = "@world_map"
	ex.to_spawn = "at_" + tid
	ex.label = "World map"
	ex.radius = 1.2
	_marker("ToMap", ex, Vector3(0, 0, w / 2 + 0.6))
