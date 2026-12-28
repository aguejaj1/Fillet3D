class_name UiKit
extends RefCounted
## Système graphique de l'interface : une palette sourde, trois couleurs d'alerte, une échelle de textes et d'espaces.
## Tout widget passe par ici ; changer une valeur la change partout.

# Surfaces et textes
const BG := Color(0.045, 0.075, 0.095, 0.90)
const RAISED := Color(1, 1, 1, 0.06)
const HOVER := Color(1, 1, 1, 0.11)
const LINE := Color(1, 1, 1, 0.10)
const TEXT := Color("eaf0f3")
const MUTED := Color("9fb0ba")
const FAINT := Color("6f818c")
# Sens
const ACCENT := Color("4cc2b0")
const GOLD := Color("f0c35a")       ## argent
const GOOD := Color("66cf95")
const WARN := Color("eab548")
const BAD := Color("f0705f")
## Une couleur par espèce, vérifiée pour les daltoniens sur ce fond ; elle ne change jamais de sens.
const SPECIES := {"perche": Color("7faf4a"), "brochet": Color("3f94d8"), "carpe": Color("c98a2b"), "truite": Color("cf6f9f")}
# Tailles de texte et espaces
const T_SMALL := 12
const T_BODY := 13
const T_LEAD := 16
const T_BIG := 24
const GAP := 8
const PAD := 12
const MARGIN := 12                  ## marge des widgets au bord de l'écran
const RADIUS := 10


static func box(col: Color, radius: int = RADIUS, pad_x: int = PAD, pad_y: int = PAD) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


static func panel() -> StyleBoxFlat:
	var sb := box(BG)
	sb.border_color = LINE
	sb.set_border_width_all(1)
	sb.shadow_color = Color(0, 0, 0, 0.25)
	sb.shadow_size = 6
	return sb


static func theme() -> Theme:
	var th := Theme.new()
	th.default_font_size = T_BODY
	th.set_stylebox("panel", "PanelContainer", panel())
	th.set_color("font_color", "Label", TEXT)
	th.set_color("default_color", "RichTextLabel", TEXT)
	for k in ["normal_font_size", "bold_font_size", "italics_font_size"]:
		th.set_font_size(k, "RichTextLabel", T_BODY)
	for t in ["Button", "OptionButton"]:
		th.set_stylebox("normal", t, box(RAISED, 7, 10, 5))
		th.set_stylebox("hover", t, box(HOVER, 7, 10, 5))
		th.set_stylebox("pressed", t, box(Color(ACCENT, 0.24), 7, 10, 5))
		th.set_stylebox("hover_pressed", t, box(Color(ACCENT, 0.32), 7, 10, 5))
		th.set_stylebox("disabled", t, box(Color(1, 1, 1, 0.03), 7, 10, 5))
		th.set_color("font_color", t, TEXT)
		th.set_color("font_hover_color", t, Color.WHITE)
		th.set_color("font_pressed_color", t, Color.WHITE)
		th.set_color("font_hover_pressed_color", t, Color.WHITE)
		th.set_color("font_disabled_color", t, FAINT)
	th.set_color("font_color", "CheckBox", TEXT)
	th.set_stylebox("normal", "CheckBox", StyleBoxEmpty.new())
	for k in ["hover", "pressed", "hover_pressed", "disabled"]:
		th.set_stylebox(k, "CheckBox", StyleBoxEmpty.new())
	th.set_color("font_pressed_color", "CheckBox", TEXT)
	th.set_constant("h_separation", "CheckBox", 8)
	th.set_icon("checked", "CheckBox", _tick_box(true))
	th.set_icon("unchecked", "CheckBox", _tick_box(false))
	th.set_stylebox("normal", "LineEdit", box(RAISED, 7, 8, 4))
	th.set_stylebox("panel", "TabContainer", StyleBoxEmpty.new())
	th.set_stylebox("panel", "Tree", StyleBoxEmpty.new())
	th.set_color("font_color", "Tree", TEXT)
	th.set_color("title_button_color", "Tree", MUTED)
	for k in ["normal", "hover", "pressed"]:
		th.set_stylebox("title_button_" + k, "Tree", box(RAISED, 0, 2, 4))
	th.set_stylebox("selected", "Tree", box(Color(ACCENT, 0.22), 4, 4, 2))
	th.set_stylebox("selected_focus", "Tree", box(Color(ACCENT, 0.22), 4, 4, 2))
	th.set_stylebox("focus", "Tree", StyleBoxEmpty.new())
	th.set_constant("v_separation", "Tree", 7)
	th.set_stylebox("panel", "TooltipPanel", box(Color(0.03, 0.05, 0.065, 0.97), 6, 10, 7))
	th.set_color("font_color", "TooltipLabel", TEXT)
	th.set_stylebox("slider", "HSlider", box(Color(1, 1, 1, 0.14), 3, 0, 2))
	th.set_stylebox("grabber_area", "HSlider", box(Color(ACCENT, 0.75), 3, 0, 2))
	th.set_stylebox("grabber_area_highlight", "HSlider", box(ACCENT, 3, 0, 2))
	for t in ["VScrollBar", "HScrollBar"]:
		th.set_stylebox("scroll", t, box(Color(1, 1, 1, 0.04), 5, 4, 4))
		th.set_stylebox("grabber", t, box(Color(1, 1, 1, 0.22), 5, 4, 4))
		th.set_stylebox("grabber_highlight", t, box(Color(ACCENT, 0.7), 5, 4, 4))
		th.set_stylebox("grabber_pressed", t, box(ACCENT, 5, 4, 4))
	return th


## Case à cocher dessinée ici : celle du thème par défaut ne se voit pas sur ce fond.
static func _tick_box(on: bool) -> ImageTexture:
	const N := 16
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	for y in N:
		for x in N:
			var p := Vector2(x + 0.5, y + 0.5)
			var q := (p - Vector2(8, 8)).abs() - Vector2(4.0, 4.0)
			var d: float = q.max(Vector2.ZERO).length() - 3.5     # carré arrondi
			var c := Color(ACCENT if on else MUTED, clampf(0.5 - d, 0.0, 1.0))
			if on:
				var tick: float = minf(_seg(p, Vector2(4.4, 8.4), Vector2(7.0, 11.0)), _seg(p, Vector2(7.0, 11.0), Vector2(11.8, 5.2)))
				c = c.lerp(Color(0.03, 0.08, 0.09, c.a), clampf(1.6 - tick, 0.0, 1.0))
			else:
				c.a *= clampf(d + 2.0, 0.0, 1.0)
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


static func _seg(p: Vector2, a: Vector2, b: Vector2) -> float:
	return p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))


static func label(text: String, px: int = T_BODY, col: Color = TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", col)
	return l


static func rich(px: int = T_BODY) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	for k in ["normal_font_size", "bold_font_size", "italics_font_size"]:
		r.add_theme_font_size_override(k, px)
	return r


static func section(text: String) -> Label:
	var l := label(text, T_SMALL, ACCENT)
	l.add_theme_constant_override("outline_size", 0)
	return l


static func bar(col: Color, height: int = 6) -> ProgressBar:
	var pb := ProgressBar.new()
	pb.min_value = 0
	pb.max_value = 100
	pb.show_percentage = false
	pb.custom_minimum_size.y = height
	pb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pb.add_theme_stylebox_override("fill", box(col, height / 2, 0, 0))
	pb.add_theme_stylebox_override("background", box(Color(1, 1, 1, 0.10), height / 2, 0, 0))
	return pb


static func tint_bar(pb: ProgressBar, col: Color) -> void:
	(pb.get_theme_stylebox("fill") as StyleBoxFlat).bg_color = col


static func rows(gap: int = GAP) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", gap)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return v


static func cols(gap: int = GAP) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", gap)
	return h


## Colonne défilante dont le contenu laisse la place de la barre : elle ne recouvre jamais un chiffre.
static func scroller(title: String, gap: int = GAP) -> Array:
	var sc := ScrollContainer.new()
	sc.name = title
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.add_theme_constant_override("margin_right", 10)
	sc.add_child(pad)
	var v := rows(gap)
	pad.add_child(v)
	return [sc, v]


static func hex(c: Color) -> String:
	return "#" + c.to_html(false)


static func thousands(v: float) -> String:
	var s := str(absi(int(round(v))))
	var out := ""
	for i in s.length():
		if i > 0 and (s.length() - i) % 3 == 0:
			out += " "
		out += s[i]
	return ("−" if v <= -0.5 else "") + out
