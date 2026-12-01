class_name ArtFrame
extends Control
## Wooden frame round the play field (decor design: lijst met touwrand en hoekbeslag). Stays put while the street
## scrolls under it; never takes input. Drawn in screen space, behind the HUD signs.

const EDGE := 30.0 # frame width in base units (design 16 of 844, scaled to the 1920 base)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var inner := r.grow(-EDGE)
	var wood := Art.color("wood")
	var wood2 := Art.color("wood2")
	_band(r, inner, wood)
	_band(r.grow(-EDGE * 0.6), inner, wood2)
	draw_rect(Rect2(0, 0, size.x, 8), Color(1, 1, 1, 0.3))
	draw_rect(Rect2(0, size.y - 8, size.x, 8), Color(0, 0, 0, 0.25))
	# plank joints, then the dark inner lip and the rope
	for i in range(1, 8):
		var x := size.x * i / 8.0 + (i % 3) * 23.0
		draw_line(Vector2(x, 0), Vector2(x, EDGE * 0.6), Color(0, 0, 0, 0.28), 3.0)
		draw_line(Vector2(x - 41.0, size.y), Vector2(x - 41.0, size.y - EDGE * 0.6), Color(0, 0, 0, 0.28), 3.0)
	draw_rect(inner, Color(0, 0, 0, 0.3), false, 8.0)
	_dashed(inner.grow(-8.0), Color(Art.color("rope"), 0.85), 5.0, 14.0, 8.0)
	for c in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		var p := Vector2(EDGE * 0.8 if c.x > 0 else size.x - EDGE * 0.8, EDGE * 0.8 if c.y > 0 else size.y - EDGE * 0.8)
		draw_circle(p + Vector2(2, 4), 18.0, Color(0, 0, 0, 0.25))
		draw_circle(p, 18.0, Art.color("gold"))
		draw_circle(p - Vector2(6, 6), 6.0, Color(1, 1, 1, 0.7))


func _band(outer: Rect2, inner: Rect2, c: Color) -> void:
	draw_rect(Rect2(outer.position, Vector2(outer.size.x, inner.position.y - outer.position.y)), c)
	draw_rect(Rect2(Vector2(outer.position.x, inner.end.y), Vector2(outer.size.x, outer.end.y - inner.end.y)), c)
	draw_rect(Rect2(Vector2(outer.position.x, inner.position.y), Vector2(inner.position.x - outer.position.x, inner.size.y)), c)
	draw_rect(Rect2(Vector2(inner.end.x, inner.position.y), Vector2(outer.end.x - inner.end.x, inner.size.y)), c)


func _dashed(rect: Rect2, c: Color, width: float, dash: float, gap: float) -> void:
	var pts := [rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y), rect.position]
	for i in 4:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var n := int(a.distance_to(b) / (dash + gap))
		var dir := (b - a).normalized()
		for j in n:
			draw_line(a + dir * j * (dash + gap), a + dir * (j * (dash + gap) + dash), c, width)
