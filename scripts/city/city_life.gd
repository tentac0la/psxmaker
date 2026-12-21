class_name CityLife
extends Node
## City life for rooms that belong to a city: barks (scripts/city/barks.gd). Main adds one CityLife and calls
## room_loaded() after every room load. Barks run in every room (a room with no speakers in data/barks.json
## stays quiet).

var main
var barks: Barks


func _ready() -> void:
	barks = Barks.new()
	barks.main = main
	add_child(barks)


func room_loaded(_id: String) -> void:
	barks.room_changed()


func _process(delta: float) -> void:
	if main == null or main.room == null:
		return
	barks.tick(delta)
