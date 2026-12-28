class_name WeatherIcon
extends Control
## Petit pictogramme météo dessiné à partir des grandeurs du ciel (nuages, pluie, vent, orage, nuit).

var cloud: float = 0.1
var rain: float = 0.0
var wind: float = 1.0
var storm: bool = false
var night: bool = false


func _init() -> void:
	custom_minimum_size = Vector2(44, 44)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func show_sky(c: float, r: float, w: float, s: bool, n: bool) -> void:
	if absf(c - cloud) < 0.02 and absf(r - rain) < 0.02 and absf(w - wind) < 0.3 and s == storm and n == night:
		return
	cloud = c
	rain = r
	wind = w
	storm = s
	night = n
	queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	var sun := Color("f3c65f") if not night else Color("cdd9e6")
	var at := c + (Vector2(-6, -7) if cloud > 0.35 else Vector2.ZERO)
	if cloud < 0.85:
		var r: float = 9.0 if cloud < 0.35 else 7.5
		draw_circle(at, r, sun, true, -1.0, true)
		if night:
			draw_circle(at + Vector2(4.5, -2.5), r * 0.85, UiKit.BG.lightened(0.02), true, -1.0, true)
		else:
			for k in 8:
				var d := Vector2.from_angle(TAU * k / 8.0)
				draw_line(at + d * (r + 3.0), at + d * (r + 6.5), sun, 2.0, true)
	if cloud > 0.35:
		var g := Color(0.86, 0.90, 0.94).lerp(Color(0.52, 0.60, 0.68), clampf((cloud - 0.5) * 1.6 + rain * 0.3, 0.0, 1.0))
		var o := c + Vector2(2, 1)
		draw_circle(o + Vector2(-8, 2), 6.0, g, true, -1.0, true)
		draw_circle(o + Vector2(0, -3), 8.5, g, true, -1.0, true)
		draw_circle(o + Vector2(9, 2), 6.0, g, true, -1.0, true)
		draw_rect(Rect2(o + Vector2(-8, 0), Vector2(17, 8)), g)
	if rain > 0.15:
		for k in 3:
			var p := c + Vector2(-6 + k * 7, 13)
			draw_line(p, p + Vector2(-2.5, 6), Color("6db5ea"), 2.0, true)
	if storm:
		draw_polyline(PackedVector2Array([c + Vector2(4, 7), c + Vector2(-1, 14), c + Vector2(4, 14), c + Vector2(-1, 21)]), Color("ffd75e"), 2.2, true)
	elif wind > 6.5 and rain < 0.3:
		for k in 2:
			var y: float = 13.0 + k * 5.0
			draw_line(c + Vector2(-14 + k * 5, y), c + Vector2(10 + k * 4, y), Color("b9cad6"), 2.0, true)
