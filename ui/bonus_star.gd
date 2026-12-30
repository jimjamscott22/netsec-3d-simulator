class_name BonusStar
extends Control
## The star beside a mission with a bonus objective on mission select: filled
## once the bonus has been earned, an outline until then, so the two differ by
## shape and not only by colour. It is drawn because the project's font has no
## star glyph, and a web build has no system font to fall back on.

const POINTS: int = 5
## Inner corner radius of a regular five-pointed star, as a share of the outer one.
const INNER: float = 0.382
const LINE_WIDTH: float = 1.2

var earned: bool = false:
	set(value):
		earned = value
		queue_redraw()
var color: Color = Color.WHITE:
	set(value):
		color = value
		queue_redraw()


func _init() -> void:
	custom_minimum_size = Vector2(14.0, 14.0)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var outer: float = minf(size.x, size.y) * 0.5 - LINE_WIDTH * 0.5
	var centre: Vector2 = size * 0.5
	var corners := PackedVector2Array()
	for i: int in POINTS * 2:
		var radius: float = outer if i % 2 == 0 else outer * INNER
		corners.append(centre + Vector2.UP.rotated(i * PI / POINTS) * radius)
	if earned:
		draw_colored_polygon(corners, color)
	corners.append(corners[0])
	draw_polyline(corners, color, LINE_WIDTH, true)
