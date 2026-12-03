class_name ArtBackdrop
extends Node2D
## Sea round the map (decor design: the street lies as an island in the sea), behind the ground. Only seen where the
## screen is larger than the map; never takes input.

const REACH := 4000.0

var map_size := Vector2(3200, 2080)


func _draw() -> void:
	var outer := Rect2(-REACH, -REACH, map_size.x + 2.0 * REACH, map_size.y + 2.0 * REACH)
	draw_rect(outer, Art.color("sea"))
	# a bright foam rim along the coast, then a few wave strokes on open water
	draw_rect(Rect2(Vector2.ZERO, map_size).grow(14.0), Color(Art.color("foam"), 0.55), false, 10.0)
	var foam := Color(Art.color("foam"), 0.45)
	for i in 24:
		var p := Vector2(posmod(i * 977, int(outer.size.x)), posmod(i * 613, int(outer.size.y))) + outer.position
		if Rect2(Vector2.ZERO, map_size).grow(60.0).has_point(p):
			continue
		draw_arc(p, 28.0, PI * 1.15, PI * 1.85, 8, foam, 4.0)
		draw_arc(p + Vector2(56, 0), 28.0, PI * 1.15, PI * 1.85, 8, foam, 4.0)
