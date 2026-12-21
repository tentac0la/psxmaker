@tool
class_name CatHole
extends Node3D
## A gap in a wall or a cat door: city cats (scripts/city/cats.gd) walk into one, vanish, and come out of
## another CatHole in the same room. Place it on the walkable side of the wall, at floor level.


func _ready() -> void:
	if Engine.is_editor_hint():
		var l := Label3D.new()
		l.text = "cat hole"
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.pixel_size = 0.008
		l.position.y = 0.5
		add_child(l)
