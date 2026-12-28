class_name SeriesChart
extends Control
## Petit graphique générique : courbes, barres, lignes horizontales de référence, marqueurs verticaux.
## Les données sont fournies par l'interface à partir des vraies variables de la simulation.

var title: String = ""
var y_min: float = 0.0
var y_max: float = 1.0
var y_suffix: String = ""
var x_max: float = 10.0
var series: Array = []    ## {name, color, pts: PackedVector2Array, width, bars:bool, bar_w}
var hlines: Array = []    ## {y, color, label}
var vmarks: Array = []    ## {x, color, label}

var decimals: int = 0     ## chiffres après la virgule sur l'axe et dans l'infobulle

const C_BG := UiKit.BG
const C_GRID := Color(1, 1, 1, 0.07)
const C_TEXT := UiKit.TEXT
const C_MUTED := UiKit.MUTED


func _ready() -> void:
	custom_minimum_size = Vector2(200, 150)
	mouse_filter = Control.MOUSE_FILTER_PASS
	mouse_exited.connect(queue_redraw)


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		queue_redraw()


func _xp(x: float, x0: float, w: float) -> float:
	return x0 + clampf(x / maxf(x_max, 0.001), 0.0, 1.0) * w


func _yp(y: float, y0: float, h: float) -> float:
	return y0 + h - clampf((y - y_min) / maxf(y_max - y_min, 0.0001), 0.0, 1.0) * h


func _draw() -> void:
	var font := ThemeDB.fallback_font
	draw_style_box(_bg(), Rect2(Vector2.ZERO, size))
	draw_string(font, Vector2(10, 18), title, HORIZONTAL_ALIGNMENT_LEFT, size.x - 20, 13, C_TEXT)
	var x0 := 46.0
	var y0 := 44.0
	var w: float = size.x - x0 - 12.0
	var h: float = size.y - y0 - 22.0
	if w < 20 or h < 20:
		return
	# Grille et graduations
	for i in 5:
		var v: float = y_min + (y_max - y_min) * i / 4.0
		var y: float = _yp(v, y0, h)
		draw_line(Vector2(x0, y), Vector2(x0 + w, y), C_GRID, 1)
		draw_string(font, Vector2(4, y + 4), _fmt(v), HORIZONTAL_ALIGNMENT_RIGHT, x0 - 8, 10, C_MUTED)
	var step: int = maxi(1, int(ceil(x_max / 8.0)))
	var d := 0
	while d <= int(x_max):
		draw_string(font, Vector2(_xp(d, x0, w) - 8, size.y - 6), "J%d" % d, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, C_MUTED)
		d += step
	for hl in hlines:
		var y: float = _yp(float(hl["y"]), y0, h)
		draw_dashed_line(Vector2(x0, y), Vector2(x0 + w, y), Color(hl["color"], 0.8), 1.0, 5.0)
	# Événements : un trait et un fanion ; leur nom se lit sous la souris
	for vm in vmarks:
		var x: float = _xp(float(vm["x"]), x0, w)
		draw_line(Vector2(x, y0), Vector2(x, y0 + h), Color(vm["color"], 0.45), 1.0)
		draw_colored_polygon(PackedVector2Array([Vector2(x, y0), Vector2(x + 7, y0 + 3.5), Vector2(x, y0 + 7)]), vm["color"])
	# Séries
	for s in series:
		var pts: PackedVector2Array = s["pts"]
		var col: Color = s["color"]
		if s.get("bars", false):
			var bw: float = maxf(1.0, w / maxf(x_max, 1.0) * float(s.get("bar_w", 0.7)))
			for p in pts:
				var x: float = _xp(p.x, x0, w)
				var top: float = _yp(p.y, y0, h)
				draw_rect(Rect2(x - bw * 0.5, top, bw, y0 + h - top), Color(col, 0.8))
		else:
			if pts.size() >= 2:
				var out := PackedVector2Array()
				var stride: int = maxi(1, pts.size() / int(maxf(w, 1.0)))
				for i in range(0, pts.size(), stride):
					out.append(Vector2(_xp(pts[i].x, x0, w), _yp(pts[i].y, y0, h)))
				out.append(Vector2(_xp(pts[-1].x, x0, w), _yp(pts[-1].y, y0, h)))
				draw_polyline(out, col, float(s.get("width", 2.0)), true)
			if pts.size() >= 1:
				draw_circle(Vector2(_xp(pts[-1].x, x0, w), _yp(pts[-1].y, y0, h)), 3.0, col)
	# Noms des références, par-dessus les courbes et sur un fond, du côté encore vide
	for hl in hlines:
		var tw: float = font.get_string_size(str(hl["label"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		var ly: float = _yp(float(hl["y"]), y0, h) - 4.0
		draw_rect(Rect2(x0 + w - tw - 4, ly - 10, tw + 4, 13), Color(C_BG, 0.75))
		draw_string(font, Vector2(x0 + w - tw - 2, ly), str(hl["label"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, hl["color"])
	# Légende
	var lx: float = 10.0
	for s in series:
		var nm: String = str(s["name"])
		if nm == "":
			continue
		draw_rect(Rect2(lx, 27, 10, 6), s["color"])
		draw_string(font, Vector2(lx + 14, 34), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, C_TEXT)
		lx += 22 + font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
	if series.is_empty() or (series[0]["pts"] as PackedVector2Array).is_empty():
		draw_string(font, Vector2(x0 + 10, y0 + h * 0.5), "En attente des premières journées…", HORIZONTAL_ALIGNMENT_LEFT, w - 20, 11, C_MUTED)
	else:
		_draw_hover(font, x0, y0, w, h)


## Sous la souris : un repère vertical et la valeur de chaque série ce jour-là.
func _draw_hover(font: Font, x0: float, y0: float, w: float, h: float) -> void:
	var m := get_local_mouse_position()
	if not Rect2(x0, y0, w, h).has_point(m):
		return
	var at: float = (m.x - x0) / w * x_max
	var rows: Array = []
	var day := 0.0
	for s in series:
		var pts: PackedVector2Array = s["pts"]
		if pts.is_empty():
			continue
		var i: int = clampi(pts.bsearch(Vector2(at, -1e9)), 0, pts.size() - 1)
		if i > 0 and at - pts[i - 1].x < pts[i].x - at:
			i -= 1
		day = pts[i].x
		rows.append([s, pts[i]])
	if rows.is_empty():
		return
	var px: float = _xp(day, x0, w)
	var events: Array = vmarks.filter(func(v): return absf(_xp(float(v["x"]), x0, w) - m.x) < 7.0)
	draw_line(Vector2(px, y0), Vector2(px, y0 + h), Color(1, 1, 1, 0.35), 1.0)
	var width := 60.0
	for r in rows:
		width = maxf(width, font.get_string_size("%s  %s" % [r[0]["name"], _fmt(r[1].y)], HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 30.0)
	for e in events:
		width = maxf(width, font.get_string_size(str(e["label"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 30.0)
	var box := Rect2(px + 10.0, y0, width, 20.0 + 15.0 * (rows.size() + events.size()))
	if box.end.x > size.x - 4.0:
		box.position.x = px - 10.0 - width
	draw_style_box(UiKit.box(Color(0.03, 0.05, 0.065, 0.97), 6), box)
	draw_string(font, box.position + Vector2(8, 14), "Jour %d" % int(ceil(day)), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, C_MUTED)
	var y: float = box.position.y + 29.0
	for r in rows:
		draw_rect(Rect2(box.position.x + 8.0, y - 7.0, 8, 4), r[0]["color"])
		draw_string(font, Vector2(box.position.x + 21.0, y), "%s  %s" % [r[0]["name"], _fmt(r[1].y)], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, C_TEXT)
		draw_circle(Vector2(px, _yp(r[1].y, y0, h)), 4.0, r[0]["color"], true, -1.0, true)
		y += 15.0
	for e in events:
		draw_colored_polygon(PackedVector2Array([Vector2(box.position.x + 9, y - 8), Vector2(box.position.x + 16, y - 4.5), Vector2(box.position.x + 9, y - 1)]), e["color"])
		draw_string(font, Vector2(box.position.x + 21.0, y), str(e["label"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, C_TEXT)
		y += 15.0


func _fmt(v: float) -> String:
	if decimals > 0:
		return ("%.*f%s" % [decimals, v, y_suffix]).replace(".", ",")
	if absf(y_max) >= 1000:
		return "%.1fk%s" % [v / 1000.0, y_suffix]
	return "%d%s" % [int(round(v)), y_suffix]


func _bg() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = C_BG
	sb.set_corner_radius_all(UiKit.RADIUS)
	return sb
