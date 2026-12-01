class_name ArtLight
extends Node2D
## Light layer over the street (design "lichtlaag"): golden hour = warm haze from the top left and a low sun; evening
## round = dusk from the top, darker below. Plus a soft vignette. Drawn in world space over the visible rect, under
## the overlay (arrows, points), so marks stay crisp.

var view_rect := Rect2(0, 0, 1920, 1080)
var _wash: GradientTexture2D
var _sun: GradientTexture2D
var _vignette: GradientTexture2D
var _theme := ""


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR


func _build() -> void:
	_theme = Art.active()
	var dusk := Art.color("sun").a == 0.0
	_wash = _gradient([Art.color("light_a"), Art.color("light_b"), Art.color("light_c")], [0.0, 0.3 if dusk else 0.55, 1.0])
	_wash.fill_to = Vector2(0, 1) if dusk else Vector2(1, 1)
	_sun = _gradient([Art.color("sun"), Color(Art.color("sun"), 0.0)], [0.0, 1.0])
	_sun.fill = GradientTexture2D.FILL_RADIAL
	_sun.fill_from = Vector2(0.5, 0.5)
	_sun.fill_to = Vector2(1.0, 0.5)
	_vignette = _gradient([Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0.28)], [0.0, 0.6, 1.0])
	_vignette.fill = GradientTexture2D.FILL_RADIAL
	_vignette.fill_from = Vector2(0.5, 0.5)
	_vignette.fill_to = Vector2(1.2, 0.5)


static func _gradient(colors: Array, offsets: Array) -> GradientTexture2D:
	var g := Gradient.new()
	g.colors = PackedColorArray(colors)
	g.offsets = PackedFloat32Array(offsets)
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 128
	t.height = 128
	t.fill_from = Vector2(0, 0)
	t.fill_to = Vector2(1, 1)
	return t


func _draw() -> void:
	if _theme != Art.active():
		_build()
	draw_texture_rect(_wash, view_rect, false)
	if Art.color("sun").a > 0.0:
		var r := view_rect.size.y * 0.6
		draw_texture_rect(_sun, Rect2(view_rect.position + Vector2(-r * 0.9, -r * 1.1), Vector2(r, r) * 2.0), false)
	draw_texture_rect(_vignette, view_rect, false)
