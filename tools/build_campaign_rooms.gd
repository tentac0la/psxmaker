extends "res://tools/room_builder_helpers.gd"
## Builds the rooms of a GENERATED campaign (scripts/worldgen/campaign_gen.gd), then quits:
##     godot --headless --path . res://tools/build_campaign_rooms.tscn -- <campaign id>
## Story > Generator runs this after "Generate campaign". Reads data/campaigns/<id>/world.json and writes
##   rooms/gen_<id>_map.tscn      the world map: one flat coloured tile per region (terrain colour), a
##                                WorldMapNode per town (label "Town (Region)") and an "at_<town>" spawn by it;
##                                "start" spawn by the start town. Tiles use the region's biome ground
##                                (data/biomes.json) tinted by terrain colour; or replace the plane with your own map image in the PSX Room dock.
##   rooms/gen_<id>_<town>.tscn   one small town square per town (or a clearing per site), dressed from its
##                                region's biome (ground, walls, buildings, scenery): "start" spawn, exit
##                                back to the world map (spawn at_<town>). Room "title" = the town's name.
## Overwrites these generated rooms each run (regenerate = rebuild); never touches other rooms.

const CELL := 8.0
const ROAD_STEP := 0.002   # metres between stacked road strips on the world map


## World map road width: at least 1.5 vertex-snap steps at the map's camera size (a ground strip across the screen
## is foreshortened about 2x by the isometric pitch; one snap step is camera_size / (2 * snap_resolution 120)).
func road_width() -> float:
	return maxf(0.18, float(room_root.camera_size) / 80.0)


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
	for q in w.get("sidequests", []):
		if q.has("site"):
			ids.append(WorldgenPlay.quest_room(cid, str(q["id"])))
	for b in WorldgenPlay.road_biomes(w):
		ids.append(WorldgenTravel.road_room(cid, b))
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
		for q in _world.get("sidequests", []):
			if WorldgenPlay.quest_room(_cid, str(q["id"])) == id:
				_build_site(q)
		for b in WorldgenPlay.road_biomes(_world):
			if WorldgenTravel.road_room(_cid, b) == id:
				_build_road(b)
	await super(id)


func _build_map() -> void:
	var t := CampaignGen._read(CampaignGen.TABLES)
	var g: int = int(_world.get("grid", 4))
	_begin(map_id(_cid))
	_mood("explore", Color("#8090a0"), 0.6, 0.6, Color("#ffffff"), Color("#202830"))
	room_root.title = "World map"
	# The camera frames the whole map (an isometric square needs ~1.06 x its side at 4:3) and stays on its centre.
	room_root.camera_size = g * CELL * 1.12 + 2.0
	room_root.camera_fixed = true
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
		col = col.lerp(Color(str(_world.get("nations", {}).get(str(r.get("nation", "")), {}).get("color", "#5a7a50"))), 0.25)
		(geo.get_node(tile) as PSXBlock).color_a = col
		(geo.get_node(tile) as PSXBlock).color_b = col
		_tex(tile, str(biome_for(str(r.get("biome", r["terrain"]))).get("ground", "")))
		var towns: Array = by_region.get(rid, [])
		for k in towns.size():
			var tid: String = towns[k]
			var ang := TAU * float(k) / maxf(1.0, towns.size()) + 0.4
			var p := c + Vector3(cos(ang), 0, sin(ang)) * (CELL * 0.28 if towns.size() > 1 else 0.0)
			if _world["towns"][tid].has("pos"):
				p = Vector3(-half + float(_world["towns"][tid]["pos"][0]) * CELL, 0, -half + float(_world["towns"][tid]["pos"][1]) * CELL)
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
	# Roads: thin strips between settlements (red-tinted when they cross a national border).
	var tw: Dictionary = _world["towns"]
	var rn := 0
	for rd in _world.get("roads", []):
		if not tw.has(rd["from"]) or not tw.has(rd["to"]) or not tw[rd["from"]].has("pos") or not tw[rd["to"]].has("pos"):
			continue
		var a := Vector3(-half + float(tw[rd["from"]]["pos"][0]) * CELL, 0, -half + float(tw[rd["from"]]["pos"][1]) * CELL)
		var b := Vector3(-half + float(tw[rd["to"]]["pos"][0]) * CELL, 0, -half + float(tw[rd["to"]]["pos"][1]) * CELL)
		var nm := "Road%d" % rn
		# Wide enough that the PSX vertex snap (shaders/psx.gdshader snap_resolution) never collapses the strip to
		# nothing: thinner roads blinked in and out as the camera moved. Each road sits a few mm above the last
		# (border roads on top), so roads overlapping at a town never share a plane.
		var lift: float = ROAD_STEP * (rn + (_world.get("roads", []).size() if rd.get("border", false) else 0))
		_block(nm, (a + b) / 2.0 + Vector3(0, -0.08 + lift, 0), Vector3(a.distance_to(b), 0.04, road_width()), "floor")
		var blk := geo.get_node(nm) as PSXBlock
		blk.rotation.y = -atan2(b.z - a.z, b.x - a.x)
		var rc := Color("#b05050") if rd.get("border", false) else Color("#c8b890")
		blk.color_a = rc
		blk.color_b = rc
		rn += 1
	# Sidequest sites: a node by the destination, shown once the quest is taken.
	for q in _world.get("sidequests", []):
		if not q.has("site"):
			continue
		var sp: Array = q["site"]["pos"]
		var at := Vector3(-half + float(sp[0]) * CELL, 0, -half + float(sp[1]) * CELL)
		var sn := WorldMapNode.new()
		sn.label = str(q.get("source_title", q["id"]))
		sn.to_room = WorldgenPlay.quest_room(_cid, str(q["id"]))
		sn.to_spawn = "start"
		sn.radius = 0.6
		sn.unlock_if = "quest_gen_%s_%s >= 1" % [_cid, q["id"]]
		_marker("Site_" + str(q["id"]), sn, at)
		_spawn("At_" + str(q["id"]), "at_" + str(q["id"]), at + Vector3(0, 0, 1.4))


func _build_town(tid: String) -> void:
	var town: Dictionary = _world["towns"][tid]
	_begin(town_room(_cid, tid))
	var reg: Dictionary = _world["regions"].get(str(town.get("region", "")), {})
	var bio := biome_for(str(reg.get("biome", reg.get("terrain", ""))))
	_mood("explore", Color(str(bio.get("ambient", "#a09080"))), 0.7, 0.8, Color("#fff0d0"), Color("#304050"))
	room_root.title = str(town["name"])
	var w := 10.0 if town["size"] in ["hamlet", "village", "site"] else 14.0
	if str(town.get("kind", "")) == "site":   # a site: the biome's scenery, no buildings
		bio = bio.duplicate()
		bio["buildings"] = {}
	_block("Ground", Vector3(0, -0.25, 0), Vector3(w, 0.5, w), "floor")
	_tex("Ground", str(bio.get("ground", DIRT)))
	_box(w, w, false, true, str(bio.get("wall", CEMENT)))
	_dress(bio, w, hash(_cid + tid))
	_spawn("Start", "start", Vector3(0, 0, w / 2 - 2))
	_place_people(tid, w)
	var ex := RoomExit.new()
	ex.to_room = "@world_map"
	ex.to_spawn = "at_" + tid
	ex.label = "World map"
	ex.radius = 1.2
	_marker("ToMap", ex, Vector3(0, 0, w / 2 - 0.4))   # on the floor: the nav mesh stops short of the wall gap


## The settlement's people (world.json "people" with this town) as neutral UnitSpawns that talk through the
## generated dialogue (data/dialogue/worldgen_npc.json). Shop, inn and quest people stand in a row before the
## buildings, guards flank the way out, companions and commoners fill two columns beside the middle lane.
func _place_people(tid: String, w: float) -> void:
	var h := w / 2.0
	var ppl: Dictionary = _world.get("people", {})
	var here: Array = ppl.keys().filter(func(pid): return str(ppl[pid].get("town", "")) == tid)
	here.sort_custom(func(a, b): return int(str(a).substr(1)) < int(str(b).substr(1)))
	var front: Array = [Vector3(-1.6, 0, -h + 3.8), Vector3(0, 0, -h + 3.8), Vector3(1.6, 0, -h + 3.8)]
	var mid: Array = []
	var z := -h + 5.2
	while z <= h - 3.2:
		mid.append(Vector3(-1.6, 0, z))
		mid.append(Vector3(1.6, 0, z))
		z += 1.4
	var gates: Array = [Vector3(-1.7, 0, h - 1.0), Vector3(1.7, 0, h - 1.0)]
	var extra := 0
	for role in ["shopkeeper", "innkeeper", "quest_giver", "guard", "companion", "commoner"]:
		for pid in here:
			if str(ppl[pid].get("role", "")) != role:
				continue
			var pos: Vector3
			if role == "guard" and not gates.is_empty():
				pos = gates.pop_front()
			elif role in ["shopkeeper", "innkeeper", "quest_giver"] and not front.is_empty():
				pos = front.pop_front()
			elif not mid.is_empty():
				pos = mid.pop_front()
			elif not front.is_empty():
				pos = front.pop_front()
			else:   # more people than places: a further column (may stand among the scenery)
				pos = Vector3(-2.8 if extra % 2 == 0 else 2.8, 0, -h + 3.8 + 1.4 * (extra / 2))
				extra += 1
			var u := _unit("Npc_" + str(pid), WorldgenPeople.unit_id(_cid, str(pid)), pos, "neutral", "hold")
			u.dialogue = "worldgen_npc"
			u.wander = float(ppl[pid].get("wander", 0.0))


## A sidequest's site: one of the wild-place templates in the destination region's biome, with the quest's foes.
func _build_site(q: Dictionary) -> void:
	var site: Dictionary = q["site"]
	_build_wild(WorldgenPlay.quest_room(_cid, str(q["id"])), str(site.get("biome", "plains")), str(site.get("template", "clearing")),
		str(q.get("source_title", q["id"])), site.get("fight", []), "at_" + str(q["id"]), hash(_cid + str(q["id"])))


## A road-encounter room for a biome (scripts/worldgen/worldgen_travel.gd): the "pass" template with no foes of its
## own; spawn points foe_1..foe_8 at the far end for a hostile group and "traveller" for a peaceful meeting; the way
## out continues to where the party was going ("@road_dest").
func _build_road(biome: String) -> void:
	_build_wild(WorldgenTravel.road_room(_cid, biome), biome, "pass", "Road", [], "", hash(_cid + biome))
	for i in 8:
		_spawn("Foe%d" % (i + 1), "foe_%d" % (i + 1), Vector3((float(i % 4) - 1.5) * 1.5, 0, -7.5 + 1.4 * (i / 4)))
	_spawn("Traveller", "traveller", Vector3(0.8, 0, -2.0))
	var ex := room_root.get_node("ToMap") as RoomExit
	ex.to_room = "@road_dest"
	ex.to_spawn = "start"
	ex.label = "Continue"


## A wild place from a template (tables.json quest_play.templates), dressed from a biome:
##   clearing  open ground, scenery round the edge, foes at the far side
##   walled    a walled yard (the biome's wall texture) with an inner enclosure holding the foes
##   pass      a long narrow way between walls of scenery, foes at the far end
## Foes are hostile UnitSpawns in group "site"; the way out (front) goes back to the world map at `back_spawn`.
func _build_wild(rid: String, biome: String, template: String, title: String, foes: Array, back_spawn: String, seed_val: int) -> void:
	_begin(rid)
	var bio := biome_for(biome)
	_mood("explore", Color(str(bio.get("ambient", "#a09080"))), 0.65, 0.75, Color("#fff0d0"), Color("#283038"))
	room_root.title = title
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var w := 14.0
	var d := 14.0 if template != "pass" else 20.0
	if template == "pass":
		w = 8.0
	_block("Ground", Vector3(0, -0.25, 0), Vector3(w, 0.5, d), "floor")
	_tex("Ground", str(bio.get("ground", DIRT)))
	_box(w, d, false, true, str(bio.get("wall", CEMENT)))
	var props: Dictionary = bio.get("props", {})
	var hd := d / 2.0
	var hw := w / 2.0
	if template == "walled":
		var wt := str(bio.get("wall", CEMENT))
		_texb("InnerW", Vector3(-3.5, 1.0, -2.5), Vector3(0.4, 2, 5), wt)
		_texb("InnerE", Vector3(3.5, 1.0, -2.5), Vector3(0.4, 2, 5), wt)
		_texb("InnerS1", Vector3(-2.4, 1.0, 0.0), Vector3(2.2, 2, 0.4), wt)
		_texb("InnerS2", Vector3(2.4, 1.0, 0.0), Vector3(2.2, 2, 0.4), wt)
	if not props.is_empty():
		var n := 10 if template != "pass" else 14
		for i in n:
			var side := -1.0 if i % 2 == 0 else 1.0
			var p := Vector3(side * rng.randf_range(hw - 1.6, hw - 0.6), 0, rng.randf_range(-hd + 1.0, hd - 3.0))
			if template == "clearing":
				p = Vector3(side * rng.randf_range(3.5, hw - 0.6), 0, rng.randf_range(-hd + 1.0, hd - 3.0))
			_prop("Scenery%d" % i, _weighted_pick(rng, props), p, rng.randf_range(0.0, 360.0))
	var fz := -hd + 2.5 if template != "walled" else -3.5
	for i in foes.size():
		var x := (float(i) - (foes.size() - 1) / 2.0) * 1.6
		var u := _unit("Foe%d" % i, str(foes[i]), Vector3(x, 0, fz), "enemy", "aggressive")
		u.group = "site"
	_spawn("Start", "start", Vector3(0, 0, hd - 2.2))
	var ex := RoomExit.new()
	ex.to_room = "@world_map"
	ex.to_spawn = back_spawn
	ex.label = "World map"
	ex.radius = 1.2
	_marker("ToMap", ex, Vector3(0, 0, hd - 0.4))


## data/biomes.json entry for a terrain id (falls back to "plains", then {}).
static func biome_for(terrain: String) -> Dictionary:
	var all := CampaignGen._read(BIOMES)
	return all.get(terrain, all.get("plains", {}))


const BIOMES := "res://data/biomes.json"


## Dresses a w x w square from a biome: buildings along the back wall, props scattered down the sides
## (the middle lane from the start spawn to the exit stays clear). Same seed, same layout.
func _dress(bio: Dictionary, w: float, seed_val: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var half := w / 2.0
	var builds: Dictionary = bio.get("buildings", {})
	var nb := 0 if builds.is_empty() else (2 if w < 12.0 else 3)
	for i in nb:
		var x := -half + w * (float(i) + 0.5) / float(nb)
		_prop("Building%d" % i, _weighted_pick(rng, builds), Vector3(x, 0, -half + 1.8), rng.randf_range(-15.0, 15.0))
	var props: Dictionary = bio.get("props", {})
	if props.is_empty():
		return
	for i in int(w * 0.8):
		var side := -1.0 if i % 2 == 0 else 1.0
		var p := Vector3(side * rng.randf_range(2.0, half - 0.8), 0, rng.randf_range(-half + 3.5, half - 0.8))
		_prop("Scenery%d" % i, _weighted_pick(rng, props), p, rng.randf_range(0.0, 360.0))


static func _weighted_pick(rng: RandomNumberGenerator, table: Dictionary) -> String:
	var total := 0.0
	for k in table:
		total += float(table[k])
	var r := rng.randf() * total
	for k in table:
		r -= float(table[k])
		if r <= 0.0:
			return str(k)
	return str(table.keys()[0])
