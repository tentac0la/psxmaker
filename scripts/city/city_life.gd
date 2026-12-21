class_name CityLife
extends Node
## City life (docs/SILK_CITY_SYSTEMS.md): barks (scripts/city/barks.gd) and cats (scripts/city/cats.gd).
## Main adds one CityLife, calls room_loaded() after every room load, offers cats to clicks (pick / click).
## Barks run in every room (a room with no speakers in data/barks.json stays quiet); cats only in the rooms
## data/city_life.json gives them.

var main
var barks: Barks
var cats: CityCats
var crime: CityCrime
var hooks: CityHooks


func _ready() -> void:
	barks = Barks.new()
	barks.main = main
	add_child(barks)
	cats = CityCats.new()
	cats.main = main
	add_child(cats)
	crime = CityCrime.new()
	crime.main = main
	add_child(crime)
	hooks = CityHooks.new()
	hooks.main = main
	add_child(hooks)


func room_loaded(id: String) -> void:
	barks.room_changed()
	cats.room_loaded(id)
	crime.room_loaded(id)


## Something main can click besides units and interactables (a cat), or null.
func pick(cam: Camera3D, mp: Vector2, best_d: float):
	return cats.pick(cam, mp, best_d)


## Handles a click on what pick() returned; true = handled.
func click(picked) -> bool:
	if picked is Node3D and not cats.cat_of(picked).is_empty():
		cats.approach(picked)
		return true
	return false


func _process(delta: float) -> void:
	if main == null or main.room == null:
		return
	cats.tick(delta)
	hooks.tick(delta)
	var lead = main.leader()
	var rng := float(barks.opt("range", 5.0)) + 1.0
	barks.cat_near = lead != null and cats.nodes().any(func(n): return n.global_position.distance_to(lead.global_position) <= rng)
	barks.tick(delta)
