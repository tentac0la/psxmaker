extends Control
## Anime focus lines: thin wedges radiating from the edges toward the center, re-randomized
## every frame. Color and density are set by the overlay.

var line_color := Color(1, 1, 1, 0.55)
var count := 70
var inner := 0.32      # fraction of the half-diagonal left clear in the middle


func _process(_delta: float) -> void:
	if visible:
		queue_redraw()


func _draw() -> void:
	var c := size / 2.0
	var r_out := c.length() * 1.1
	for i in count:
		var a := randf() * TAU
		var r_in := c.length() * (inner + randf() * 0.35)
		var w := randf_range(0.004, 0.018)
		var p0 := c + Vector2(cos(a), sin(a)) * r_in
		var p1 := c + Vector2(cos(a - w), sin(a - w)) * r_out
		var p2 := c + Vector2(cos(a + w), sin(a + w)) * r_out
		draw_colored_polygon(PackedVector2Array([p0, p1, p2]), line_color)
