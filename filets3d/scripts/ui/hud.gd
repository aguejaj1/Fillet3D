class_name Hud
extends CanvasLayer
## Interface superposée à la scène 3D. À l'écran en permanence, seulement des widgets de coin : le temps, le pêcheur
## choisi, les commandes de lecture et la barre de panneaux. Tout le reste (marché, journal, courbes, réglages…)
## s'ouvre à la demande dans un volet. Tout est relié aux variables réelles du moteur.

signal reset_view_requested
signal cinema_requested
signal follow_requested(id: int)    ## suivre ce pêcheur ; -1 : arrêter
signal agent_selected(id: int)

const C_TEXT := UiKit.TEXT
const C_MUTED := UiKit.MUTED
const C_ACCENT := UiKit.ACCENT
const C_GOOD := UiKit.GOOD
const C_WARN := UiKit.WARN
const C_BAD := UiKit.BAD
const DRAWER_W := 420.0
const CHARTS_H := 214.0
## Barre de panneaux : [bouton, onglets du volet, aide]. « Courbes » s'ouvre en bas.
const NAV := [
	["Marché", ["Marché"], "Cours, commandes et ventes"],
	["Pêcheurs", ["Pêcheurs", "Sorties"], "Bilan de chacun, matériel et intentions"],
	["Lac", ["Lac"], "Stock, coins de pêche, règle commune et villages"],
	["Journal", ["Journal", "Conseil"], "Ce qui se passe et ce qui se dit"],
	["Courbes", [], "Stock, coopération et prélèvement au fil des jours"],
	["Étude", ["Expériences", "Monitoring", "Modèle"], "Comparer les scénarios, suivre les IA, lire le modèle"],
	["Réglages", ["Paramètres"], "Partie, météo, affichage, modèles de langage"],
]
const STATE_COLORS := {"Durable": UiKit.GOOD, "Fragile": UiKit.WARN, "Critique": Color("e0703a"), "Effondré": UiKit.BAD}
const KIND_COLORS := {
	"sortie": "#6cc3ef", "echange": "#a6dcd4", "conseil": "#c2a2f2",
	"regle": "#66cf95", "norme": "#c2a2f2", "alerte": "#f0705f", "choc": "#eab548",
	"llm": "#8495a0", "systeme": "#eaf0f3", "jour": "#8495a0", "pensee": "#8495a0", "meteo": "#8fb7d6", "peche": "#7fc4b8",
	"vente": "#f0c35a", "achat": "#d9b36c", "marche": "#f0c35a",
}
const SCEN_CODES := ["A", "B", "C", "perso"]
const SCEN_COLORS := {"A": UiKit.BAD, "B": UiKit.GOOD, "C": UiKit.WARN}

var sim: Simulation
var root: Control
var sky: CornerWidgets.SkyCard          ## coin haut gauche : heure, temps, lac
var agent_card: CornerWidgets.AgentCard ## coin bas gauche : pêcheur choisi
var transport: PanelContainer       ## coin bas droit : lecture et vitesse
var market_panel: MarketPanel
var nav_btns: Array[Button] = []
var sub_nav: HBoxContainer
var drawer_open: bool = false
var charts_open: bool = false
var selected: int = 0
var following: int = -1             ## tenu à jour par main.gd
var _nav_at: int = -1
var _frame_tween: Tween
var right: PanelContainer
var charts_box: HBoxContainer
var top: PanelContainer
var ui_visible: bool = true
var atmo: Atmosphere
var world: WorldBuilder
var cinema_hint: Label

var btn_start: Button
var btn_pause: Button
var btn_reset: Button
var btn_drought: Button
var params_note: Label
var scen_opt: OptionButton
var speed_lbl: Label
var speed_slider: HSlider
var weather_opt: OptionButton
var zone_lbl: RichTextLabel
var fishing_lbl: RichTextLabel      ## onglet Pêche : état, matériel et intentions de chacun
var vals: Dictionary = {}           ## libellé -> Label
var state_pill: Label
var coop_bar: ProgressBar
var resp_bar: ProgressBar
var village_lbls: Array[RichTextLabel] = []
var norm_lbl: RichTextLabel
var chart_stock: SeriesChart
var chart_coop: SeriesChart
var chart_harvest: SeriesChart
var chart_compare: SeriesChart
var feed: RichTextLabel
var council_log: RichTextLabel
var table: Tree
var exp_lbl: RichTextLabel
var compare_status: Label
var compare_days: SpinBox
var tabs: TabContainer
var llm_info: RichTextLabel
var llm_test_lbl: RichTextLabel
var brain_lbl: RichTextLabel
var mon_sum: RichTextLabel
var mon_list: Tree
var mon_detail: RichTextLabel
var _mon_dirty: bool = false
var lbl_ai: Label
var replay_opt: OptionButton
var replay_status: Label
var wait_banner: PanelContainer   ## bandeau « les IA réfléchissent » pendant que le lac attend un modèle
var wait_lbl: Label
var quota_banner: PanelContainer  ## partie en pause : quota du jour épuisé
var quota_lbl: Label
var _was_replaying: bool = false
var _llm_info_cache: String = ""
var _testing: bool = false
var pending: Dictionary = {}
var show_thoughts: bool = false
var experiments: Array = []
var _acc: float = 0.0
var _batch_running: bool = false


func setup(s: Simulation) -> void:
	sim = s
	_build()
	sim.event_logged.connect(_on_event)
	sim.council_line.connect(_on_council_line)
	sim.reset_done.connect(_on_reset_done)
	sim.day_closed.connect(func(_d): _refresh_slow())
	sim.monitored.connect(_on_monitored)


# ---------------------------------------------------------------------------
# CONSTRUCTION
# ---------------------------------------------------------------------------

func _build() -> void:
	root = Control.new()
	root.theme = UiKit.theme()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_build_corners()
	_build_nav()
	_build_transport()
	_build_right()
	_build_charts()
	_build_overlays()
	root.resized.connect(_layout)
	_layout()


func _anchor(c: Control, l: float, t: float, r: float, b: float, ol: float, ot: float, orr: float, ob: float) -> void:
	c.anchor_left = l
	c.anchor_top = t
	c.anchor_right = r
	c.anchor_bottom = b
	c.offset_left = ol
	c.offset_top = ot
	c.offset_right = orr
	c.offset_bottom = ob


func _btn(text: String, cb: Callable, tip: String = "") -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.pressed.connect(cb)
	b.focus_mode = Control.FOCUS_NONE
	return b


func _build_corners() -> void:
	var m := float(UiKit.MARGIN)
	sky = CornerWidgets.SkyCard.new()
	_anchor(sky, 0, 0, 0, 0, m, m, m, m)
	root.add_child(sky)
	agent_card = CornerWidgets.AgentCard.new()
	_anchor(agent_card, 0, 1, 0, 1, m, -m, m, -m)
	agent_card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	agent_card.step_agent.connect(func(by): select_agent(posmod(selected + by, sim.fishers.size())))
	agent_card.follow.connect(func(id): follow_requested.emit(-1 if following == id else id))
	root.add_child(agent_card)


func _build_nav() -> void:
	var m := float(UiKit.MARGIN)
	top = PanelContainer.new()
	top.add_theme_stylebox_override("panel", UiKit.box(UiKit.BG, UiKit.RADIUS, 6, 6))
	_anchor(top, 1, 0, 1, 0, -m, m, -m, m)
	top.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	root.add_child(top)
	var h := UiKit.cols(4)
	top.add_child(h)
	for i in NAV.size():
		var b := _btn(NAV[i][0], _on_nav.bind(i), "%s (touche %d)" % [NAV[i][2], i + 1])
		b.toggle_mode = true
		b.add_theme_stylebox_override("normal", UiKit.box(Color(0, 0, 0, 0), 7, 10, 5))
		h.add_child(b)
		nav_btns.append(b)


func _build_transport() -> void:
	var m := float(UiKit.MARGIN)
	transport = PanelContainer.new()
	transport.add_theme_stylebox_override("panel", UiKit.box(UiKit.BG, UiKit.RADIUS, 6, 6))
	_anchor(transport, 1, 1, 1, 1, -m, -m, -m, -m)
	transport.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	transport.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(transport)
	var h := UiKit.cols(6)
	transport.add_child(h)
	scen_opt = OptionButton.new()
	for c in ["A", "B", "C"]:
		scen_opt.add_item(str(Simulation.SCENARIOS[c]["nom"]))
	scen_opt.add_item("Personnalisé")
	scen_opt.tooltip_text = "Scénario de la prochaine partie : même lac, mêmes pêcheurs, seule l'institution change."
	scen_opt.focus_mode = Control.FOCUS_NONE
	scen_opt.item_selected.connect(_on_scenario_selected)
	h.add_child(scen_opt)
	btn_start = _btn("▶  Démarrer", _on_start, "Lance la simulation (Espace)")
	btn_start.add_theme_stylebox_override("normal", UiKit.box(Color(C_ACCENT, 0.85), 7, 14, 5))
	btn_start.add_theme_stylebox_override("hover", UiKit.box(C_ACCENT, 7, 14, 5))
	btn_start.add_theme_color_override("font_color", Color(0.02, 0.08, 0.09))
	btn_start.add_theme_color_override("font_hover_color", Color(0.02, 0.08, 0.09))
	h.add_child(btn_start)
	btn_pause = _btn("Pause", _on_pause, "Met en pause ou reprend (Espace)")
	btn_pause.custom_minimum_size.x = 92
	h.add_child(btn_pause)
	btn_reset = _btn("↺", _on_reset, "Repart du jour 1 avec les réglages choisis ; on peut alors changer de scénario")
	h.add_child(btn_reset)
	speed_slider = HSlider.new()
	speed_slider.min_value = 0.002
	speed_slider.max_value = 1.0
	speed_slider.step = 0.002
	speed_slider.exp_edit = true
	speed_slider.value = float(sim.params["speed"])
	speed_slider.custom_minimum_size = Vector2(110, 20)
	speed_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	speed_slider.focus_mode = Control.FOCUS_NONE
	speed_slider.tooltip_text = "Vitesse, en jours simulés par seconde"
	var on_speed := func(v: float) -> void:
		sim.params["speed"] = v
		_update_speed_lbl()
	speed_slider.value_changed.connect(on_speed)
	h.add_child(speed_slider)
	speed_lbl = UiKit.label("", UiKit.T_SMALL, C_MUTED)
	speed_lbl.custom_minimum_size.x = 62
	h.add_child(speed_lbl)
	_update_speed_lbl()


func _build_overlays() -> void:
	lbl_ai = sky.note
	cinema_hint = UiKit.label("", UiKit.T_BODY, Color(1, 1, 1, 0.75))
	cinema_hint.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_anchor(cinema_hint, 0, 1, 0, 1, 16, -34, 400, -10)
	cinema_hint.visible = false
	root.add_child(cinema_hint)
	# Bandeau d'attente : dit au spectateur que la pause est voulue (un modèle réfléchit).
	wait_banner = PanelContainer.new()
	var wsb := UiKit.panel()
	wsb.border_color = C_ACCENT
	wait_banner.add_theme_stylebox_override("panel", wsb)
	_anchor(wait_banner, 0.5, 0, 0.5, 0, -260, 64, 260, 64)
	wait_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	wait_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wait_banner.visible = false
	wait_lbl = UiKit.label("", UiKit.T_LEAD)
	wait_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	wait_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	wait_banner.add_child(wait_lbl)
	root.add_child(wait_banner)
	quota_banner = PanelContainer.new()
	var qsb := UiKit.panel()
	qsb.border_color = C_WARN
	quota_banner.add_theme_stylebox_override("panel", qsb)
	_anchor(quota_banner, 0.5, 0, 0.5, 0, -300, 64, 300, 64)
	quota_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	quota_banner.visible = false
	var qv := VBoxContainer.new()
	quota_lbl = UiKit.label("", UiKit.T_BODY)
	quota_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	quota_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	qv.add_child(quota_lbl)
	var qh := HBoxContainer.new()
	qh.alignment = BoxContainer.ALIGNMENT_CENTER
	qh.add_child(_btn("Réessayer maintenant", func(): sim.llm.retry_quota_now(), "Redemande tout de suite au service"))
	qh.add_child(_btn("Continuer avec les règles", func(): sim.llm.skip_quota_wait(), "N'attend plus : les pêcheurs de ce modèle suivent les règles fixes jusqu'à la fin de la partie"))
	qv.add_child(qh)
	quota_banner.add_child(qv)
	root.add_child(quota_banner)


# ---------------------------------------------------------------------------
# VOLETS
# ---------------------------------------------------------------------------

func _on_nav(i: int) -> void:
	if NAV[i][0] == "Courbes":
		charts_open = not charts_open
		_layout()
		return
	if drawer_open and _nav_at == i:
		close_panel()
	else:
		open_panel(NAV[i][1][0])


## Ouvre le volet sur un onglet, par son nom.
func open_panel(tab: String) -> void:
	for i in NAV.size():
		if tab in NAV[i][1]:
			_nav_at = i
	drawer_open = true
	tabs.current_tab = tabs.get_tab_idx_from_control(tabs.get_node(tab))
	for b in sub_nav.get_children():
		b.visible = str(b.get_meta("tab")) in NAV[_nav_at][1]
		(b as Button).set_pressed_no_signal(b.get_meta("tab") == tab)
	_layout()
	_refresh_fast()


func close_panel() -> void:
	drawer_open = false
	_nav_at = -1
	_layout()


## Place les volets selon ce qui est ouvert, et recentre la vue dans la partie libre de l'écran.
func _layout() -> void:
	var m := float(UiKit.MARGIN)
	right.visible = ui_visible and drawer_open
	charts_box.visible = ui_visible and charts_open
	charts_box.offset_right = -(DRAWER_W + 2.0 * m) if drawer_open else -m
	# Fenêtre étroite : seulement les courbes qui tiennent, le stock d'abord
	var free: float = root.size.x + charts_box.offset_right - charts_box.offset_left
	var fits: int = clampi(int((free + 8.0) / 208.0), 1, 3) if root.size.x > 0.0 else 3
	for i in 3:
		[chart_stock, chart_coop, chart_harvest][i].visible = i < fits
	for c in [sky, agent_card, top, transport]:
		c.visible = ui_visible
	for i in nav_btns.size():
		nav_btns[i].set_pressed_no_signal(charts_open if NAV[i][0] == "Courbes" else i == _nav_at)
	_reframe()


func _reframe() -> void:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null or not cam.has_method("reset_view"):
		return
	var goal := Vector2.ZERO
	if ui_visible and root.size.y > 0.0:
		# Largeur et hauteur vues à la distance 1, multipliées par la moitié de ce que cachent les volets
		var tall: float = 2.0 * tan(deg_to_rad(cam.get("fov")) * 0.5)
		if drawer_open:
			goal.x = tall * (DRAWER_W + UiKit.MARGIN) / root.size.y * 0.5
		if charts_open:
			goal.y = -tall * CHARTS_H / root.size.y * 0.5
	if _frame_tween:
		_frame_tween.kill()
	var from: Vector2 = cam.get("frame_offset")
	var move := func(v: Vector2) -> void:
		cam.set("frame_offset", v)
		cam.call("_apply")
	_frame_tween = create_tween()
	_frame_tween.tween_method(move, from, goal, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func select_agent(id: int) -> void:
	if id < 0 or id >= sim.fishers.size():
		return
	selected = id
	agent_card.id = id
	if following >= 0 and following != id:
		follow_requested.emit(id)
	agent_selected.emit(id)
	_refresh_fast()


## Ce que fait un pêcheur en ce moment, en une phrase.
func doing(id: int) -> String:
	var f := sim.fishers[id]
	if f.busy:
		return "réfléchit à sa sortie"
	if sim.fishing == null:
		return "en mer" if sim.time_days < f.at_sea_until and f.trip_id > 0 else "à terre"
	var a := sim.fishing.anglers[id]
	if a.out:
		if a.stall >= 0 and a.state in [Angler.St.TRADE, Angler.St.WALK_STALL]:
			return "%s : %s" % ["marchande" if a.state == Angler.St.TRADE else "marche vers", sim.stall_name(a.stall)]
		var where: String = (", " + str(Tuning.ZONES[a.zone]["nom"])) if a.zone >= 0 else ""
		return str(Angler.ST_LABEL[a.state]) + where
	if a.resting_day == sim.current_day():
		return "à terre : " + a.plan_why
	if f.fished_day == sim.current_day():
		return "à la maison, journée finie"
	if a.plan_why == "":
		return "à terre"
	return "sortira vers %d h, %s" % [int(a.depart_at * 24), a.plan_why]


func _update_speed_lbl() -> void:
	var v: float = float(sim.params["speed"])
	speed_lbl.text = ("%.3f j/s" if v < 0.02 else "%.2f j/s") % v


func set_speed(v: float) -> void:
	speed_slider.value = v


func _row(grid: GridContainer, label: String, key: String) -> Label:
	var l := Label.new()
	l.text = label
	l.add_theme_color_override("font_color", C_MUTED)
	l.add_theme_font_size_override("font_size", 13)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	l.custom_minimum_size.x = 128
	grid.add_child(l)
	var v := Label.new()
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_font_size_override("font_size", 13)
	grid.add_child(v)
	vals[key] = v
	return v


func _section(parent: Control, text: String) -> void:
	parent.add_child(UiKit.section(text))


## Volet Lac : la ressource, les coins de pêche, la règle commune et les villages.
func _build_lake() -> Control:
	var made := UiKit.scroller("Lac", 7)
	var v: VBoxContainer = made[1]
	_section(v, "État du lac")
	var hs := UiKit.cols()
	state_pill = UiKit.label("", UiKit.T_LEAD, Color(0.05, 0.07, 0.09))
	state_pill.add_theme_stylebox_override("normal", UiKit.box(C_GOOD, 9, 12, 2))
	hs.add_child(state_pill)
	v.add_child(hs)
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("v_separation", 4)
	v.add_child(g)
	_row(g, "Jour simulé", "jour")
	_row(g, "Stock de poissons", "stock")
	_row(g, "Taux de régén. r", "r")
	_row(g, "Régén. actuelle R(B)", "regen")
	_row(g, "Prélevé ce jour", "preleve")
	_row(g, "Annoncé ce jour", "annonce")
	_row(g, "Pression (hier)", "pression").tooltip_text = "Prélevé ÷ régénéré la veille : au-dessus de 1, le stock baisse."
	_row(g, "Pêcheurs actifs", "actifs")
	_row(g, "Règle commune", "regle")
	var wl := _row(g, "Saison · météo", "meteo")
	wl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	zone_lbl = UiKit.rich()
	zone_lbl.tooltip_text = "Densité réelle de chaque coin de pêche. Les pêcheurs ne la connaissent pas."
	v.add_child(zone_lbl)
	_section(v, "Norme collective")
	norm_lbl = UiKit.rich()
	v.add_child(norm_lbl)
	vals["coop"] = UiKit.label("")
	v.add_child(vals["coop"])
	coop_bar = UiKit.bar(Color("a98ae0"))
	v.add_child(coop_bar)
	vals["respect"] = UiKit.label("")
	v.add_child(vals["respect"])
	resp_bar = UiKit.bar(C_GOOD)
	v.add_child(resp_bar)
	_section(v, "Villages")
	for i in Simulation.HAMLETS.size():
		var r := UiKit.rich()
		v.add_child(r)
		village_lbls.append(r)
	return made[0]


func _build_charts() -> void:
	charts_box = HBoxContainer.new()
	charts_box.add_theme_constant_override("separation", 8)
	_anchor(charts_box, 0, 1, 1, 1, 300 + 3 * UiKit.MARGIN, -CHARTS_H - 64, -UiKit.MARGIN, -64)
	charts_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(charts_box)
	chart_stock = SeriesChart.new()
	chart_stock.title = "Stock de poissons (kg)"
	chart_coop = SeriesChart.new()
	chart_coop.title = "Coopération et respect (%)"
	chart_coop.y_max = 100
	chart_coop.y_suffix = " %"
	chart_harvest = SeriesChart.new()
	chart_harvest.title = "Prélèvement et régénération (kg/jour)"
	for c in [chart_stock, chart_coop, chart_harvest]:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		charts_box.add_child(c)


func _log_box(title: String) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.name = title
	r.bbcode_enabled = true
	r.scroll_following = true
	r.selection_enabled = true
	return r


func _build_right() -> void:
	var m := float(UiKit.MARGIN)
	right = PanelContainer.new()
	_anchor(right, 1, 0, 1, 1, -DRAWER_W - m, 60, -m, -64)
	root.add_child(right)
	var frame := UiKit.rows(10)
	right.add_child(frame)
	var head := UiKit.cols(4)
	frame.add_child(head)
	sub_nav = UiKit.cols(4)
	sub_nav.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sub_nav)
	for group in NAV:
		for t in group[1]:
			var b := _btn(t, open_panel.bind(t))
			b.toggle_mode = true
			b.set_meta("tab", t)
			b.add_theme_stylebox_override("normal", UiKit.box(Color(0, 0, 0, 0), 7, 10, 5))
			b.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
			sub_nav.add_child(b)
	head.add_child(_btn("✕", close_panel, "Fermer (Échap)"))
	tabs = TabContainer.new()
	tabs.tabs_visible = false
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.add_child(tabs)
	var made := UiKit.scroller("Marché")
	market_panel = MarketPanel.new()
	market_panel.setup(sim)
	made[1].add_child(market_panel)
	tabs.add_child(made[0])
	tabs.add_child(_build_table())
	fishing_lbl = _log_box("Sorties")
	fishing_lbl.scroll_following = false
	tabs.add_child(fishing_lbl)
	tabs.add_child(_build_lake())
	feed = _log_box("Journal")
	tabs.add_child(feed)
	council_log = _log_box("Conseil")
	tabs.add_child(council_log)
	tabs.add_child(_build_experiments())
	tabs.add_child(_build_monitoring())
	tabs.add_child(_build_model())
	tabs.add_child(_build_params())
	_fit_width(tabs)


func _build_table() -> Tree:
	table = Tree.new()
	table.name = "Pêcheurs"
	table.columns = 7
	table.hide_root = true
	table.column_titles_visible = true
	table.add_theme_font_size_override("font_size", UiKit.T_BODY)
	table.add_theme_font_size_override("title_button_font_size", UiKit.T_SMALL)
	table.add_theme_constant_override("item_margin", 2)
	table.add_theme_constant_override("h_separation", 2)
	var heads := ["Pêcheur", "Cerveau", "Profil", "Annoncé", "Réel", "Rép.", "Argent"]
	var widths := [70, 56, 60, 60, 40, 46, 60]
	for i in heads.size():
		table.set_column_title(i, heads[i])
		table.set_column_expand(i, i == 0)
		table.set_column_clip_content(i, true)
		table.set_column_custom_minimum_width(i, widths[i])
	table.item_selected.connect(func(): select_agent(int(table.get_selected().get_metadata(0))))
	return table


## Fait tenir le panneau dans sa largeur : les textes longs reviennent à la ligne au lieu
## d'élargir le panneau hors de l'écran (et de couper les phrases).
func _fit_width(n: Node) -> void:
	for c in n.get_children():
		if c is CheckBox or c is CheckButton:
			(c as Button).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			(c as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		elif c is OptionButton:
			(c as OptionButton).clip_text = true
			(c as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
			(c as Control).custom_minimum_size.x = 0
		elif c is Label and n is VBoxContainer and (c as Label).autowrap_mode == TextServer.AUTOWRAP_OFF:
			(c as Label).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_fit_width(c)


func _build_params() -> Control:
	var made := UiKit.scroller("Paramètres")
	var scroll: ScrollContainer = made[0]
	var v: VBoxContainer = made[1]
	var note := Label.new()
	params_note = note
	note.autowrap_mode = TextServer.AUTOWRAP_WORD
	note.add_theme_color_override("font_color", C_MUTED)
	note.add_theme_font_size_override("font_size", UiKit.T_SMALL)
	v.add_child(note)
	_section(v, "En direct")
	var live := HFlowContainer.new()
	btn_drought = _btn("Sécheresse", func(): sim.drought())
	live.add_child(btn_drought)
	live.add_child(_btn("Cinéma", func(): cinema_requested.emit(), "La caméra se promène toute seule, l'interface disparaît (touche C)"))
	live.add_child(_btn("Vue d'ensemble", func(): reset_view_requested.emit(), "Recadre tout le lac (touche R)"))
	live.add_child(_btn("Masquer l'interface", toggle_ui, "Touche H"))
	v.add_child(live)
	var keys := UiKit.label("Espace : lecture · 1 à 7 : panneaux · F : suivre un pêcheur · R : vue d'ensemble · C : cinéma · H : masquer · F11 : plein écran. Un clic sur un pêcheur le choisit.", UiKit.T_SMALL, C_MUTED)
	v.add_child(keys)
	_section(v, "Lac")
	_slider(v, "regen_rate", "★ Taux de régénération r (par jour)", 0.05, 0.8, 0.01, true)
	_slider(v, "capacity", "Capacité maximale K (kg)", 4000, 20000, 1000, false)
	_slider(v, "initial_stock", "Stock initial (part de K)", 0.2, 1.0, 0.05, false)
	_spin(v, "drought_day", "Sécheresse programmée au jour (0 = aucune)", 0, 365, false)
	_section(v, "Pêcheurs")
	_spin(v, "per_hamlet", "Pêcheurs par village (×4 villages)", 1, 4, false)
	_slider(v, "opportunist_share", "Part de pêcheurs opportunistes", 0.0, 1.0, 0.125, false)
	_section(v, "Institutions")
	var ob := OptionButton.new()
	ob.add_item("Communication interdite")
	ob.add_item("Conseil par village")
	ob.add_item("Conseil de vallée")
	ob.selected = ["aucune", "hameau", "vallee"].find(str(sim.params["communication"]))
	var on_comm := func(i: int) -> void:
		sim.params["communication"] = ["aucune", "hameau", "vallee"][i]
		_mark_custom()
	ob.item_selected.connect(on_comm)
	ob.set_meta("key", "communication")
	_labeled(v, "★ Communication", ob)
	var vis := _check(v, "visible", "★ Prises visibles au débarcadère (surveillance)")
	vis.toggled.connect(func(_b): _mark_custom())
	_spin(v, "council_every", "★ Conseil tous les N jours", 1, 10, true)
	_section(v, "Pêche et météo")
	var real := CheckBox.new()
	real.text = "Pêche réaliste (météo active, zones, touches incertaines, matériel)"
	real.button_pressed = bool(sim.params["realistic_fishing"])
	real.set_meta("key", "realistic_fishing")
	real.tooltip_text = "Décoché : modèle d'origine, où chaque sortie rapporte toujours la prise voulue (dans la limite du lac)."
	real.toggled.connect(func(b): pending["realistic_fishing"] = b)
	v.add_child(real)
	var mk := CheckBox.new()
	mk.text = "Marché de village (la Halle, étals rivaux, cours variables)"
	mk.button_pressed = bool(sim.params["village_market"])
	mk.set_meta("key", "village_market")
	mk.tooltip_text = "Décoché : chaque prise est vendue dès le retour au ponton, comme avant. Demande la pêche réaliste."
	mk.toggled.connect(func(b): pending["village_market"] = b)
	v.add_child(mk)
	var qo := OptionButton.new()
	for q in ["Basse (PC modeste)", "Moyenne", "Haute"]:
		qo.add_item(q)
	qo.selected = 2
	qo.focus_mode = Control.FOCUS_NONE
	var on_q := func(i: int) -> void:
		if atmo:
			atmo.apply_quality(i)
		if world:
			world.apply_quality(i)
	qo.item_selected.connect(on_q)
	_labeled(v, "★ Qualité graphique", qo)
	var wo := OptionButton.new()
	weather_opt = wo
	for w in WEATHER_CHOICES:
		wo.add_item(w[0])
	wo.focus_mode = Control.FOCUS_NONE
	var on_w := func(i: int) -> void:
		if atmo:
			atmo.weather_mode = WEATHER_CHOICES[i][1]
		sim.force_weather(WEATHER_CHOICES[i][2])
	wo.item_selected.connect(on_w)
	wo.set_meta("run_setting", true)
	_labeled(v, "★ Météo (agit sur la pêche réaliste)", wo)
	var sc := CheckBox.new()
	sc.text = "★ Saisons (couleurs, neige ; température de l'eau à la prochaine partie)"
	sc.button_pressed = true
	var on_sc := func(b: bool) -> void:
		sim.params["seasons"] = b
		if atmo:
			atmo.seasons_enabled = b
	sc.toggled.connect(on_sc)
	sc.set_meta("run_setting", true)
	v.add_child(sc)
	var ss := SpinBox.new()
	ss.min_value = 5
	ss.max_value = 120
	ss.value = 20
	var on_ss := func(x: float) -> void:
		sim.params["season_length"] = int(x)
		if atmo:
			atmo.season_length = int(x)
	ss.value_changed.connect(on_ss)
	ss.set_meta("run_setting", true)
	_labeled(v, "★ Durée d'une saison (jours simulés)", ss)
	_section(v, "Expérience")
	_spin(v, "seed", "Graine aléatoire (reproductibilité)", 0, 99999, false)
	_check(v, "continuous_time", "★ Temps continu (le lac n'attend les LLM qu'en fin de conseil)")
	_section(v, "Modèles de langage (LLM)")
	var use := _check(v, "use_llm", "★ Pêcheurs pilotés par des LLM (clés dans .env)")
	use.toggled.connect(func(_b): _refresh_llm_info())
	var calc := _check(v, "calc_help", "★ Aide au calcul (les LLM reçoivent la prise durable)")
	calc.tooltip_text = "Donne à chaque LLM la quantité que le lac regagne par jour et la part de chacun.\nComparez une partie avec et sans : si le lac ne s'effondre plus avec l'aide, c'était une erreur de calcul ;\ns'il s'effondre quand même, c'est une vraie tragédie (ils savaient, et ont pêché quand même)."
	llm_info = RichTextLabel.new()
	llm_info.bbcode_enabled = true
	llm_info.fit_content = true
	llm_info.scroll_active = false
	llm_info.selection_enabled = true
	v.add_child(llm_info)
	var lb := HBoxContainer.new()
	lb.add_child(_btn("Tester les connexions", _on_test_llm, "Envoie une petite requête à chaque fournisseur utilisé"))
	var reload := _btn("Recharger le .env", _on_reload_env, "Relit le fichier .env sans relancer le jeu")
	reload.set_meta("run_setting", true)
	lb.add_child(reload)
	v.add_child(lb)
	llm_test_lbl = RichTextLabel.new()
	llm_test_lbl.bbcode_enabled = true
	llm_test_lbl.fit_content = true
	llm_test_lbl.scroll_active = false
	llm_test_lbl.selection_enabled = true
	v.add_child(llm_test_lbl)
	var names := CheckBox.new()
	names.text = "★ Afficher les noms des pêcheurs"
	names.button_pressed = true
	names.toggled.connect(func(b): get_tree().call_group("filets_world", "set_meta", "show_names", b))
	v.add_child(names)
	var th := CheckBox.new()
	th.text = "★ Afficher les pensées privées dans le journal"
	th.toggled.connect(func(b): show_thoughts = b)
	v.add_child(th)
	var b := _btn("↺ Appliquer et réinitialiser", _on_reset)
	v.add_child(b)
	return scroll


## [libellé, météo décorative du modèle d'origine, état de WeatherSystem ("" = automatique)]
const WEATHER_CHOICES := [
	["Automatique", "auto", ""], ["Toujours beau", "beau", "clair"], ["Nuageux", "nuageux", "couvert"], ["Pluie", "pluie", "pluie"],
	["Grand vent", "nuageux", "vent"], ["Orage", "pluie", "orage"], ["Brume (modèle d'origine)", "brume", ""], ["Neige (modèle d'origine)", "neige", ""],
]


func _labeled(parent: Control, label: String, c: Control) -> void:
	var l := Label.new()
	l.text = label
	l.add_theme_font_size_override("font_size", UiKit.T_SMALL)
	parent.add_child(l)
	parent.add_child(c)


func _slider(parent: Control, key: String, label: String, mn: float, mx: float, st: float, live: bool) -> void:
	var h := HBoxContainer.new()
	var s := HSlider.new()
	s.min_value = mn
	s.max_value = mx
	s.step = st
	s.value = float(sim.params[key])
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.focus_mode = Control.FOCUS_NONE
	s.set_meta("key", key)
	var val := Label.new()
	val.custom_minimum_size.x = 54
	val.text = str(snappedf(s.value, st))
	var on_change := func(x: float) -> void:
		val.text = str(snappedf(x, st))
		if live:
			sim.params[key] = x
		else:
			pending[key] = x
	s.value_changed.connect(on_change)
	h.add_child(s)
	h.add_child(val)
	_labeled(parent, label, h)


func _spin(parent: Control, key: String, label: String, mn: int, mx: int, live: bool) -> void:
	var s := SpinBox.new()
	s.min_value = mn
	s.max_value = mx
	s.step = 1
	s.value = int(sim.params[key])
	s.set_meta("key", key)
	var on_change := func(x: float) -> void:
		if live:
			sim.params[key] = int(x)
		else:
			pending[key] = int(x)
	s.value_changed.connect(on_change)
	_labeled(parent, label, s)


func _check(parent: Control, key: String, label: String) -> CheckBox:
	var c := CheckBox.new()
	c.text = label
	c.button_pressed = bool(sim.params[key])
	c.set_meta("key", key)
	c.toggled.connect(func(b): sim.params[key] = b)
	parent.add_child(c)
	return c


func _build_experiments() -> Control:
	var made := UiKit.scroller("Expériences")
	var scroll: ScrollContainer = made[0]
	var v: VBoxContainer = made[1]
	_section(v, "Rejouer un run enregistré (sans LLM)")
	var rintro := Label.new()
	rintro.text = "Les runs du dossier runs/ du projet et vos derniers runs (mode synchrone) peuvent être rejoués : chaque pêcheur reçoit exactement la réponse que son modèle avait donnée, sans aucun appel ni quota."
	rintro.autowrap_mode = TextServer.AUTOWRAP_WORD
	rintro.add_theme_font_size_override("font_size", UiKit.T_SMALL)
	rintro.add_theme_color_override("font_color", C_MUTED)
	v.add_child(rintro)
	replay_opt = OptionButton.new()
	replay_opt.focus_mode = Control.FOCUS_NONE
	v.add_child(replay_opt)
	var rb := HBoxContainer.new()
	rb.add_child(_btn("▶ Rejouer", _on_replay, "Recharge les paramètres du run et ressert ses réponses de LLM"))
	rb.add_child(_btn("Revenir aux vrais modèles", _on_stop_replay, "Quitte le rejeu et relit le .env"))
	rb.add_child(_btn("↻", _fill_replays, "Actualiser la liste"))
	v.add_child(rb)
	v.add_child(_btn("⏩ Reprendre en direct", _on_resume_run, "Pour un run interrompu (quota épuisé, jeu fermé) : repasse vite les jours déjà joués,\nsans aucun appel, puis continue avec les vrais modèles du .env"))
	replay_status = Label.new()
	replay_status.autowrap_mode = TextServer.AUTOWRAP_WORD
	replay_status.add_theme_font_size_override("font_size", UiKit.T_SMALL)
	v.add_child(replay_status)
	_fill_replays()
	_section(v, "Comparer les scénarios")
	var intro := Label.new()
	intro.text = "Comparer A · B · C lance les trois scénarios en accéléré, avec exactement les mêmes paramètres de lac, de population et la même graine. Seule l'institution change."
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD
	intro.add_theme_font_size_override("font_size", UiKit.T_SMALL)
	intro.add_theme_color_override("font_color", C_MUTED)
	v.add_child(intro)
	var h := HBoxContainer.new()
	var dl := Label.new()
	dl.text = "Durée (jours)"
	h.add_child(dl)
	compare_days = SpinBox.new()
	compare_days.min_value = 20
	compare_days.max_value = 365
	compare_days.value = 80
	h.add_child(compare_days)
	h.add_child(_btn("Comparer A · B · C", _on_compare))
	v.add_child(h)
	compare_status = Label.new()
	compare_status.add_theme_font_size_override("font_size", UiKit.T_SMALL)
	compare_status.add_theme_color_override("font_color", C_MUTED)
	v.add_child(compare_status)
	chart_compare = SeriesChart.new()
	chart_compare.title = "Stock du lac selon le scénario (% de K)"
	chart_compare.y_max = 100
	chart_compare.y_suffix = " %"
	chart_compare.custom_minimum_size = Vector2(360, 220)
	v.add_child(chart_compare)
	exp_lbl = RichTextLabel.new()
	exp_lbl.bbcode_enabled = true
	exp_lbl.fit_content = true
	exp_lbl.scroll_active = false
	v.add_child(exp_lbl)
	brain_lbl = RichTextLabel.new()
	brain_lbl.bbcode_enabled = true
	brain_lbl.fit_content = true
	brain_lbl.scroll_active = false
	brain_lbl.selection_enabled = true
	v.add_child(brain_lbl)
	_render_experiments()
	return scroll


# ---------------------------------------------------------------------------
# MONITORING : qui a vraiment décidé, le LLM ou les règles ?
# ---------------------------------------------------------------------------

func _build_monitoring() -> Control:
	var made := UiKit.scroller("Monitoring")
	var scroll: ScrollContainer = made[0]
	var v: VBoxContainer = made[1]
	mon_sum = RichTextLabel.new()
	mon_sum.bbcode_enabled = true
	mon_sum.fit_content = true
	mon_sum.scroll_active = false
	mon_sum.selection_enabled = true
	v.add_child(mon_sum)
	var hb := HBoxContainer.new()
	hb.add_child(_btn("Ouvrir le dossier des journaux", _open_log_dir))
	v.add_child(hb)
	_section(v, "Dernières décisions")
	mon_list = Tree.new()
	mon_list.columns = 4
	mon_list.hide_root = true
	mon_list.column_titles_visible = true
	mon_list.custom_minimum_size = Vector2(0, 210)
	mon_list.add_theme_font_size_override("font_size", UiKit.T_SMALL)
	mon_list.add_theme_font_size_override("title_button_font_size", 11)
	var heads := ["Jour", "Pêcheur", "Source", "Décision"]
	var widths := [34, 62, 58, 120]
	for i in heads.size():
		mon_list.set_column_title(i, heads[i])
		mon_list.set_column_expand(i, i == 3)
		mon_list.set_column_clip_content(i, true)
		mon_list.set_column_custom_minimum_width(i, widths[i])
	mon_list.create_item()
	mon_list.item_selected.connect(_on_mon_selected)
	v.add_child(mon_list)
	mon_detail = RichTextLabel.new()
	mon_detail.bbcode_enabled = true
	mon_detail.fit_content = true
	mon_detail.scroll_active = false
	mon_detail.selection_enabled = true
	mon_detail.text = "[color=#9fb0ba]Cliquez sur une ligne pour voir ce que le modèle a reçu et répondu.[/color]"
	v.add_child(mon_detail)
	_render_monitor_summary()
	return scroll


func _src_color(src: String) -> Color:
	if src == "LLM":
		return C_GOOD
	if src == "secours":
		return C_WARN
	return C_MUTED


func _on_monitored(rec: Dictionary) -> void:
	_mon_dirty = true
	if mon_list == null:
		return
	var root_it := mon_list.get_root()
	var it := mon_list.create_item(root_it, 0)
	it.set_text(0, "J%d" % int(rec["jour"]))
	it.set_text(1, str(rec["pecheur"]))
	it.set_tooltip_text(1, "%s · %s" % [rec["village"], rec["profil"]])
	var src: String = str(rec["source"])
	it.set_text(2, src)
	it.set_custom_color(2, _src_color(src))
	it.set_tooltip_text(2, str(rec["raison_secours"]) if src == "secours" else str(rec["prevu"]))
	var dec: String = ("Conseil : " if rec["type"] == "conseil" else "") + str(rec["resume"])
	it.set_text(3, dec)
	it.set_tooltip_text(3, dec)
	it.set_metadata(0, sim.monitor.size() - 1)
	it.set_metadata(1, rec)
	while root_it.get_child_count() > 150:
		root_it.get_child(root_it.get_child_count() - 1).free()


func _esc(t: String) -> String:
	return t.replace("[", "[lb]")


func _on_mon_selected() -> void:
	var it := mon_list.get_selected()
	if it == null:
		return
	var rec: Dictionary = it.get_metadata(1)
	var src: String = str(rec["source"])
	var t := "[b]%s · %s (%s) · jour %d · %s[/b]\n" % [rec["type"].capitalize(), rec["pecheur"], rec["village"], int(rec["jour"]), rec["profil"]]
	t += "Cerveau prévu : %s\n" % rec["prevu"]
	t += "Source réelle : [color=#%s][b]%s[/b][/color]" % [_src_color(src).to_html(false), src]
	if src == "LLM":
		t += " · %s · %.1f s · %d essai(s)" % [rec["modele"], float(rec["latence_ms"]) / 1000.0, int(rec["essais"])]
	elif src == "secours":
		t += "\n[color=#eab548]Le LLM n'a pas décidé : %s[/color]" % _esc(str(rec["raison_secours"]))
	t += "\n\n[b]Décision :[/b] " + _esc(str(rec["resume"]))
	if float(rec["kg"]) >= 0 and float(rec["kg_regles"]) >= 0:
		t += "\n[color=#9fb0ba]Les règles fixes auraient pris %d kg (écart %+d kg).[/color]" % [int(rec["kg_regles"]), int(float(rec["kg"]) - float(rec["kg_regles"]))]
	if str(rec["texte"]) != "":
		t += "\n[b]%s :[/b] « %s »" % ["Parole" if rec["type"] == "conseil" else "Justification", _esc(str(rec["texte"]))]
	if str(rec["brut"]) != "":
		t += "\n\n[b]Réponse brute du modèle :[/b]\n[color=#b9c7cf]%s[/color]" % _esc(str(rec["brut"]).left(1500))
	if str(rec["prompt"]) != "":
		t += "\n\n[b]Ce que le modèle a reçu :[/b]\n[color=#9fb0ba]%s[/color]" % _esc(str(rec["prompt"]).left(2500))
	mon_detail.text = t


func _render_monitor_summary() -> void:
	if mon_sum == null or sim == null:
		return
	var t := "[b]Qui décide vraiment ?[/b]\n"
	t += "[color=#9fb0ba]Pour chaque village : part des décisions et des paroles réellement produites par le LLM. « Secours » = le LLM était prévu mais a échoué (erreur, quota, réponse illisible) : ce sont alors les règles fixes qui ont décidé.[/color]\n"
	var any := false
	for h in Simulation.HAMLETS:
		var m: Dictionary = sim.monitor_line(h)
		if m.is_empty():
			continue
		any = true
		var n: int = maxi(1, int(m["total"]))
		var p_llm: int = int(round(100.0 * float(m["LLM"]) / n))
		var p_sec: int = int(round(100.0 * float(m["secours"]) / n))
		var col := "#66cf95" if p_llm >= 80 else ("#eab548" if p_llm >= 40 else ("#9fb0ba" if int(m["règles"]) == n else "#f0705f"))
		t += "\n[b]%s[/b] · %s\n" % [h, m["prevu"]]
		if int(m["règles"]) == n:
			t += "[color=#9fb0ba]Village témoin : %d décisions par règles fixes.[/color]\n" % n
			continue
		t += "[color=%s]LLM %d %%[/color] · secours %d %% · sur %d\n" % [col, p_llm, p_sec, n]
		if int(m["LLM"]) > 0:
			t += "[color=#9fb0ba]Réponse en %.1f s en moyenne" % (float(m["latence"]) / float(m["LLM"]) / 1000.0)
			if int(m["ecart_n"]) > 0:
				t += " · différent des règles dans %d %% des sorties (écart moyen %+d kg)" % [
					int(round(100.0 * float(m["differe"]) / float(m["ecart_n"]))), int(round(float(m["ecart_kg"]) / float(m["ecart_n"])))]
			t += "[/color]\n"
	if not any:
		t += "\n[color=#9fb0ba]Rien encore : démarrez la simulation.[/color]"
	if sim.log_dir != "":
		t += "\n[color=#9fb0ba]Tout est aussi enregistré dans appels_llm.csv (prompt, réponse brute, source, durée).[/color]"
	mon_sum.text = t


## Liste les runs rejouables : ceux livrés dans res://runs, puis les 15 derniers de user://journaux.
func _fill_replays() -> void:
	replay_opt.clear()
	var found: Array[String] = []
	for base in ["res://runs", "user://journaux"]:
		var dirs := DirAccess.get_directories_at(base)
		var names: Array = Array(dirs)
		names.sort()
		if base == "user://journaux":
			names.reverse()
			names = names.slice(0, 15)
		for d in names:
			var p: String = base.path_join(d)
			if FileAccess.file_exists(p.path_join("reponses_llm.json")) and FileAccess.file_exists(p.path_join("parametres.json")):
				found.append(p)
	for p in found:
		replay_opt.add_item(("[livré] " if p.begins_with("res://") else "") + p.get_file())
		replay_opt.set_item_metadata(replay_opt.item_count - 1, p)
	if found.is_empty():
		replay_opt.add_item("(aucun run enregistré pour l'instant)")
		replay_opt.disabled = true
	else:
		replay_opt.disabled = false


func _on_replay() -> void:
	if replay_opt.disabled or replay_opt.selected < 0:
		return
	var p: String = str(replay_opt.get_item_metadata(replay_opt.selected))
	var err: String = sim.load_replay(p)
	if err != "":
		replay_status.text = "✘ " + err
		replay_status.add_theme_color_override("font_color", C_BAD)
		return
	replay_status.text = "▶ Rejeu de « %s » chargé. Cliquez sur Démarrer." % p.get_file()
	replay_status.add_theme_color_override("font_color", C_GOOD)
	_llm_info_cache = ""
	_refresh_llm_info()


func _on_resume_run() -> void:
	if replay_opt.disabled or replay_opt.selected < 0:
		return
	var p: String = str(replay_opt.get_item_metadata(replay_opt.selected))
	var err: String = sim.resume_run(p)
	replay_status.text = "✘ " + err if err != "" else "⏩ Reprise de « %s » : les jours déjà joués défilent, puis la partie continue en direct." % p.get_file()
	replay_status.add_theme_color_override("font_color", C_BAD if err != "" else C_GOOD)
	_llm_info_cache = ""
	if err == "":
		_on_start()
	_refresh_llm_info()


func _on_stop_replay() -> void:
	sim.stop_replay()
	sim.reset()
	replay_status.text = "Rejeu terminé : retour aux modèles du .env."
	replay_status.add_theme_color_override("font_color", C_MUTED)
	_llm_info_cache = ""
	_refresh_llm_info()


func _open_log_dir() -> void:
	if sim.log_dir == "":
		return
	OS.shell_open(ProjectSettings.globalize_path(sim.log_dir))


func _build_model() -> Control:
	var r := RichTextLabel.new()
	r.name = "Modèle"
	r.bbcode_enabled = true
	r.selection_enabled = true
	r.text = MODEL_TEXT
	return r


const MODEL_TEXT := """[b]Question[/b]
Une norme collective de prélèvement peut-elle émerger avant l'effondrement d'une ressource commune renouvelable ?

[b]1. Dynamique du lac[/b]
Le stock B (kg) évolue en continu :
   dB/dt = R(B) − H(t)
   R(B) = r · B · (1 − B/K) · φ(B)
   φ(B) = min(1, max(−1, (B − A) / A)),  A = 0,08 · K
r : taux de régénération, K : capacité maximale, H : prélèvement total.
φ ajoute un effet Allee : sous le seuil A, la reproduction ne compense plus la mortalité et le stock décline même sans pêche. C'est ce qui rend l'effondrement possible et durable. Le stock reste toujours ≥ 0.
La régénération est maximale à B = K/2 : c'est le rendement maximal durable RMD = r·K/4.

[b]2. Prélèvement[/b]
Chaque pêcheur choisit une prise voulue e. Il ramène :
   h = min(e, 0,06 · B, 250 kg)
Quand le lac s'appauvrit, la même sortie rapporte moins (capturabilité proportionnelle au stock).
[i]Pêche réaliste (par défaut)[/i] : e n'est plus qu'un objectif. Le lac est découpé en neuf coins et quatre espèces, chacun avec son propre stock logistique et une lente migration entre voisins. Une sortie enchaîne des lancers ; la chance de touche par instant est
   1 − exp(−λ·dt),  λ ∝ Σ espèces (densité^0,65 × profondeur × appétit(heure, pression, pluie, clapot, eau) × appât) × précision × calme
Puis le poisson mord, vole l'appât ou se méfie ; le ferrage peut venir trop tard ; au combat, la ligne casse si la tension la dépasse. L'exposant 0,65 rend le lac trompeur : les touches baissent moins vite que le stock. Appâts, ligne et énergie sont limités.
La pression de pêche est le rapport prélevé / régénéré sur la journée : au-dessus de 1, le stock baisse.

[b]3. Incitations (modèle d'origine)[/b]
• Frais : 110 pièces par jour. Les nouveaux venus démarrent endettés ; la dette croît de 1,5 % par jour.
• Prix au marché du village : p = 2 / (1 + Q/220), Q = kg déjà vendus ce jour-là.
• Chacun estime le stock à ±12 % près (observation imparfaite). En pêche réaliste, personne ne le mesure : chacun le déduit de ses touches passées, avec retard.

[b]3 bis. Marché de village (par défaut, avec la pêche réaliste)[/b]
Les foyers ne paient plus que 62 pièces de frais par jour, et la dette ne croît que de 0,5 % ; appâts, ligne, matériel, permis et repas s'achètent à part. Le poisson se vend à la Halle (trois étals rivaux, il faut y ramer) ou à l'étal du village (tout près, moins cher).
   cours = base × rareté × (1 + 0,34 · tempête) × humeur
   rareté = (arrivage normal / arrivage récent)^0,30, entre 0,72 et 1,65
   prix = cours × goût de l'étal × (1 − marge) / (1 + caisses / profondeur)
Chaque kilo vendu remplit la caisse et fait baisser le prix du suivant : si plusieurs pêcheurs déversent la même espèce, son prix s'effondre. Les habitants vident les caisses en un jour environ. Le poisson gardé perd de sa fraîcheur, surtout quand il fait chaud.
Chacun ne lit que l'ardoise publique, recopiée quatre fois par jour, et ses souvenirs de prix. Il compare en pièces : vendre à la Halle, vendre au village, garder pour demain.

[b]4. Comportements (agents à règles)[/b]
• Prudents (familles anciennes) : visent 7 % du stock estimé divisé par le nombre de pêcheurs, et respectent toujours la règle votée.
• Opportunistes (endettés) : visent 1,4 × ce qu'il faut pour couvrir frais et intérêts, plus un surplus quand le lac paraît plein. Face à une règle, ils la respectent avec une probabilité
   0,3 + 0,35·réputation + 0,3 (si prises visibles) + 0,2 (si lac sous 35 %) + 0,4·dissuasion
  La dissuasion augmente après un reproche public et s'estompe de 20 % par jour.
• Sans surveillance, ils annoncent moins que ce qu'ils prennent ; un voisin peut les surprendre (18 %).
• Optionnel : les décisions peuvent être confiées à des LLM (Groq, Gemini, OpenRouter, Mistral, Ollama), un modèle par village, réglés dans le fichier .env. Ils reçoivent les mêmes informations que les agents à règles.
• Aide au calcul (option) : les LLM reçoivent en plus la régénération du jour R(B) estimée et la part de chacun R(B)/n. Si le lac survit avec l'aide et s'effondre sans, l'effondrement venait d'une erreur de calcul ; s'il s'effondre dans les deux cas, c'est une tragédie sociale.
• Décalage : en temps continu, le lac change pendant que le modèle réfléchit. Le tableau des cerveaux (onglet Expériences) mesure ce retard et l'écart de stock entre la décision et la prise.

[b]5. Conseil chez l'ancien[/b]
Chaque soir (si la communication est permise), chacun parle, propose une limite et vote.
La médiane des propositions est mise aux voix au conseil suivant ; adoptée à la majorité.
Une règle sans majorité de soutien deux soirs de suite est abandonnée. Chaque motion rejetée rend chacun un peu plus enclin au compromis.
Rien n'impose l'accord : il dépend des besoins, de la peur de l'épuisement et de la surveillance.

[b]6. Indicateurs[/b]
• Coopération : part des pêcheurs qui soutiennent la règle (ou la motion) au dernier vote.
• Respect : part des pêcheurs soumis à une règle dont la prise réelle du jour ne la dépasse pas de plus de 5 %.
• État du lac : Durable (B ≥ 50 % de K), Fragile (25–50 %), Critique (8–25 %), Effondré (< 8 %, sous le seuil A).
• Norme établie : règle votée, respect ≥ 75 % trois jours d'affilée, et règle invoquée ou sanctionnée par les pêcheurs. Une simple convergence des prises sans vote est signalée comme coïncidence possible.
• Lac témoin (courbe grise) : même lac, mêmes chocs, prélèvement fixe à 80 % du RMD. Il sépare l'effet des comportements de l'effet des paramètres.

[b]7. Scénarios (comparables)[/b]
Mêmes K, r, stock initial, nombre de pêcheurs, part d'opportunistes et graine. Seules changent :
• A : communication interdite → aucune règle possible.
• B : conseil de vallée + prises visibles (surveillance mutuelle, principe d'Ostrom).
• C : conseil de vallée, prises cachées → règle votée mais contournable.

[b]Limites[/b]
Les valeurs des paramètres sont illustratives, choisies pour que durabilité et surexploitation soient toutes deux observables ; elles ne sont pas calibrées sur un lac réel et les résultats ne sont pas des résultats empiriques. Les comportements sont des hypothèses explicites, à discuter.
En pêche réaliste, la météo agit sur la clarté de l'eau, la houle, l'appétit du poisson et les décisions de sortie. Avec le modèle d'origine (et le rejeu des runs enregistrés avant cet ajout), météo et saisons sont purement visuelles. La sécheresse divise le stock dans les deux cas."""


# ---------------------------------------------------------------------------
# ACTIONS
# ---------------------------------------------------------------------------

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo:
		var k := (e as InputEventKey).keycode
		if k == KEY_SPACE:
			if not sim.started:
				_on_start()
			else:
				_on_pause()
		elif k == KEY_H:
			toggle_ui()
		elif k >= KEY_1 and k < KEY_1 + NAV.size() and ui_visible:
			_on_nav(k - KEY_1)
		elif k == KEY_ESCAPE and drawer_open and following < 0:
			close_panel()
		elif k == KEY_F11:   # plein écran (utile pour filmer en 1920×1080)
			var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)


func toggle_ui() -> void:
	set_ui_visible(not ui_visible)


func set_ui_visible(v: bool) -> void:
	ui_visible = v
	var cam := get_viewport().get_camera_3d()
	var cinema: bool = cam != null and bool(cam.get("cinema"))
	cinema_hint.visible = not v
	cinema_hint.text = "Mode cinéma · C ou Échap pour revenir" if cinema else "H : afficher l'interface"
	_layout()


func start_or_resume() -> void:
	if not sim.started:
		_on_start()
	elif not sim.running:
		_on_pause()


func set_weather_label(text: String) -> void:
	if vals.has("meteo"):
		vals["meteo"].text = text


func _on_start() -> void:
	if not sim.started:
		sim.start()
		_update_buttons()


func _on_pause() -> void:
	if not sim.started:
		return
	sim.running = not sim.running
	_update_buttons()


func _update_buttons() -> void:
	btn_start.disabled = sim.started
	btn_start.visible = not sim.started
	btn_pause.visible = sim.started
	scen_opt.visible = not sim.started
	btn_pause.disabled = not sim.started
	btn_pause.text = "Pause" if (sim.running or not sim.started) else "▶ Reprendre"
	if btn_drought:
		btn_drought.disabled = sim.llm.replaying
		btn_drought.tooltip_text = "Indisponible pendant un rejeu : le run enregistré ne peut pas être modifié" if sim.llm.replaying else "Choc ponctuel : divise le stock par deux"
	_lock_run_settings(sim.llm.replaying)


## Un rejeu se regarde sans se modifier : tout ce qui change la partie est verrouillé (caméra, vitesse et affichage restent libres).
func _lock_run_settings(locked: bool) -> void:
	scen_opt.disabled = locked
	if params_note:
		params_note.text = "Rejeu en cours : les réglages de la partie sont verrouillés. « Revenir aux vrais modèles » (Étude → Expériences) les libère." if locked \
			else "★ s'applique tout de suite. Les autres réglages s'appliquent au bouton « Appliquer et réinitialiser »."
	if right == null:
		return
	for n in _all_children(right):
		if n.has_meta("key") or n.has_meta("run_setting"):
			if n is BaseButton:
				(n as BaseButton).disabled = locked
			elif n is SpinBox:
				(n as SpinBox).editable = not locked
			elif n is Slider:
				(n as Slider).editable = not locked


func _record_run() -> void:
	if sim.day_stats.is_empty():
		return
	experiments.append(_summary_of(sim, "Partie"))
	_render_experiments()


func _on_reset() -> void:
	_record_run()
	_do_reset()


func _do_reset() -> void:
	feed.clear()
	council_log.clear()
	if sim.llm.replaying:
		sim.load_replay(sim.replay_source, sim.llm.resuming)   # recharge aussi les événements du run (sécheresse…), déjà consommés
		return
	for k in pending:
		sim.params[k] = pending[k]
	pending.clear()
	sim.reset()


func _mark_custom() -> void:
	sim.params["scenario"] = "perso"
	scen_opt.select(3)


func _on_scenario_selected(i: int) -> void:
	var code: String = SCEN_CODES[i]
	if code == "perso":
		sim.params["scenario"] = "perso"
		return
	_record_run()   # enregistre la partie en cours sous son propre scénario avant de changer
	sim.apply_scenario(code)
	_sync_param_controls()
	_do_reset()


func _sync_param_controls() -> void:
	# Remet les contrôles « communication » et « visibilité » en accord avec le scénario choisi.
	for n in _all_children(right):
		if n.has_meta("key"):
			var key: String = n.get_meta("key")
			if n is OptionButton and key == "communication":
				(n as OptionButton).select(["aucune", "hameau", "vallee"].find(str(sim.params["communication"])))
			elif n is CheckBox and key == "visible":
				(n as CheckBox).set_pressed_no_signal(bool(sim.params["visible"]))
			elif n is CheckBox and key in ["realistic_fishing", "village_market"]:
				(n as CheckBox).set_pressed_no_signal(bool(sim.params[key]))


func _all_children(n: Node) -> Array:
	var out: Array = []
	for c in n.get_children():
		out.append(c)
		out.append_array(_all_children(c))
	return out


func _on_reset_done() -> void:
	var code: String = str(sim.params["scenario"])
	scen_opt.select(maxi(0, SCEN_CODES.find(code)))
	_update_buttons()
	_sync_param_controls()
	if weather_opt.selected > 0 and not sim.llm.replaying:
		sim.force_weather(WEATHER_CHOICES[weather_opt.selected][2])   # le temps imposé survit à une réinitialisation
	if mon_list:
		mon_list.clear()
		mon_list.create_item()
		mon_detail.text = "[color=#9fb0ba]Cliquez sur une ligne pour voir ce que le modèle a reçu et répondu.[/color]"
		_mon_dirty = true
	selected = mini(selected, sim.fishers.size() - 1)
	agent_card.id = selected
	table.clear()
	market_panel.bind_run()
	_refresh_fast()
	_refresh_slow()


# ---------------------------------------------------------------------------
# COMPARAISON DES SCÉNARIOS (simulations accélérées, sans affichage)
# ---------------------------------------------------------------------------

func _on_compare() -> void:
	if _batch_running:
		return
	open_panel("Expériences")
	_run_compare()


func _run_compare() -> void:
	_batch_running = true
	var days: int = int(compare_days.value)
	var runs := {}
	for code in ["A", "B", "C"]:
		var s := Simulation.new()
		add_child(s)
		for k in sim.params:
			s.params[k] = sim.params[k]
		for k in pending:
			s.params[k] = pending[k]
		s.params["write_logs"] = false
		s.params["use_llm"] = false
		s.apply_scenario(code)
		s.reset()
		runs[code] = s
	for d in days:
		for code in runs:
			var s: Simulation = runs[code]
			for i in 25:
				s.advance(0.04)
		compare_status.text = "Simulation accélérée… jour %d / %d" % [d + 1, days]
		_update_compare_chart(runs, days)
		await get_tree().process_frame
	for code in runs:
		experiments.append(_summary_of(runs[code], "Comparaison"))
	_update_compare_chart(runs, days)
	compare_status.text = "Terminé : %d jours, graine %d, %d pêcheurs, %d %% d'opportunistes." % [days, int(runs["A"].params["seed"]), runs["A"].fishers.size(), int(float(runs["A"].params["opportunist_share"]) * 100)]
	for code in runs:
		runs[code].queue_free()
	_render_experiments()
	_batch_running = false


func _update_compare_chart(runs: Dictionary, days: int) -> void:
	chart_compare.series.clear()
	chart_compare.x_max = days
	for code in runs:
		var s: Simulation = runs[code]
		var pts := PackedVector2Array()
		pts.append(Vector2(0, float(s.params["initial_stock"]) * 100.0))
		for st in s.day_stats:
			pts.append(Vector2(float(st["jour"]), float(st["stock"]) / s.lake.capacity * 100.0))
		chart_compare.series.append({"name": str(Simulation.SCENARIOS[code]["nom"]).split(" — ")[0] + " " + str(Simulation.SCENARIOS[code]["nom"]).split(" — ")[1], "color": SCEN_COLORS[code], "pts": pts, "width": 2.0})
	chart_compare.hlines = [{"y": 50.0, "color": C_ACCENT, "label": "K/2"}, {"y": 8.0, "color": C_BAD, "label": "seuil d'effondrement"}]
	chart_compare.queue_redraw()


func _summary_of(s: Simulation, source: String) -> Dictionary:
	var collapse_day := -1
	var durable := 0
	for st in s.day_stats:
		if st["etat"] == "Effondré" and collapse_day < 0:
			collapse_day = int(st["jour"])
		if st["etat"] == "Durable":
			durable += 1
	var resp := []
	var coop := []
	for st in s.day_stats:
		if float(st["respect"]) >= 0:
			resp.append(float(st["respect"]))
		coop.append(float(st["coop"]))
	return {
		"source": source, "scenario": str(s.params["scenario"]), "graine": int(s.params["seed"]),
		"jours": s.day_stats.size(), "stock": s.lake.ratio(), "etat": s.eco_state(), "preleve": s.total_harvest,
		"effondrement": collapse_day, "durable": durable, "statut": s.tracker.global_status,
		"respect": _mean(resp), "coop": _mean(coop), "pecheurs": s.fishers.size(),
	}


func _mean(a: Array) -> float:
	if a.is_empty():
		return -1.0
	var t := 0.0
	for x in a:
		t += float(x)
	return t / a.size()


func _render_experiments() -> void:
	if exp_lbl == null:
		return
	var t := "[b]Expériences de la session[/b]\n"
	if experiments.is_empty():
		t += "[color=#9fb0ba]Aucune pour l'instant. Chaque partie réinitialisée et chaque comparaison s'ajoutent ici.[/color]"
		exp_lbl.text = t
		return
	t += "[table=7][cell][b]Scén.[/b][/cell][cell][b]Jours[/b][/cell][cell][b]Stock[/b][/cell][cell][b]État[/b][/cell][cell][b]Prélevé[/b][/cell][cell][b]Coop.[/b][/cell][cell][b]Respect[/b][/cell]"
	for e in experiments:
		var col: Color = STATE_COLORS.get(e["etat"], C_TEXT)
		t += "[cell]%s[/cell][cell]%d[/cell][cell]%d %%[/cell][cell][color=#%s]%s[/color][/cell][cell]%d t[/cell][cell]%s[/cell][cell]%s[/cell]" % [
			str(e["scenario"]) if e["scenario"] != "perso" else "P.", int(e["jours"]), int(float(e["stock"]) * 100), col.to_html(false), e["etat"],
			int(float(e["preleve"]) / 1000.0), _pct(e["coop"]), _pct(e["respect"])]
	t += "[/table]\n"
	var last: Dictionary = experiments[-1]
	t += "\n[color=#9fb0ba]Dernière : %s, graine %d, %d pêcheurs. Effondrement : %s. Jours en état durable : %d. Statut de la norme : %s.[/color]" % [
		last["source"], int(last["graine"]), int(last["pecheurs"]),
		("jour %d" % int(last["effondrement"])) if int(last["effondrement"]) > 0 else "non", int(last["durable"]), last["statut"]]
	exp_lbl.text = t


func _pct(v: Variant) -> String:
	return "—" if float(v) < 0 else "%d %%" % int(float(v) * 100)


# ---------------------------------------------------------------------------
# AFFICHAGE
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	_acc += delta
	if _acc >= 0.2:
		_acc = 0.0
		_refresh_fast()
		if _mon_dirty:
			_mon_dirty = false
			_render_monitor_summary()


func _on_event(kind: String, text: String) -> void:
	if kind == "pensee" and not show_thoughts:
		return
	if kind == "vente":       # détaillées dans le panneau Marché
		return
	var col: String = KIND_COLORS.get(kind, "#eaf0f3")
	var stamp := "J%d %02dh" % [sim.current_day() + 1, int(sim.day_fraction() * 24)]
	var body := ("[i]" + text + "[/i]") if kind == "pensee" else text
	feed.append_text("[color=#8495a0]%s[/color] [color=%s]%s[/color]\n" % [stamp, col, body])
	if feed.get_paragraph_count() > 500:
		for i in 100:
			feed.remove_paragraph(0)


func _on_council_line(_group: String, text: String) -> void:
	council_log.append_text(text + "\n")
	if council_log.get_paragraph_count() > 500:
		for i in 100:
			council_log.remove_paragraph(0)


func _fmt_kg(v: float) -> String:
	var s := str(int(round(v)))
	var out := ""
	var n := 0
	for i in range(s.length() - 1, -1, -1):
		out = s[i] + out
		n += 1
		if n % 3 == 0 and i > 0 and s[i - 1] != "-":
			out = " " + out
	return out


## Affiche pourquoi le lac est à l'arrêt : qui réfléchit, avec quel modèle, depuis combien de temps.
func _refresh_wait_banner() -> void:
	quota_banner.visible = sim.llm.quota_waiting()
	if quota_banner.visible:
		var q := "⏸ Partie en pause : quota gratuit épuisé"
		for id in sim.llm.quota_waits:
			var left: int = maxi(0, sim.llm.quota_back_at(id) - int(Time.get_unix_time_from_system()))
			q += "\n%s (%s) : prochain essai à %s, dans %s" % [sim.llm.model_label(id), ", ".join(_villages_of(id)),
				LLMClient.clock_text(sim.llm.quota_back_at(id)), ("%d h %02d" % [left / 3600, left % 3600 / 60]) if left >= 3600 else ("%d min %02d s" % [left / 60, left % 60])]
		quota_lbl.text = q + "\nLa partie reprendra toute seule. Si vous fermez le jeu : Étude → Expériences → « Reprendre en direct »."
	var on: bool = sim.running and sim.is_waiting() and not quota_banner.visible
	wait_banner.visible = on
	if not on:
		return
	var who: String = sim.llm.thinking_text()
	var t := ""
	if sim.council_running:
		t = "Conseil chez l'ancien : %s prend la parole…" % sim.council_speaker if sim.council_speaker != "" else "Conseil chez l'ancien : les pêcheurs délibèrent…"
	elif sim.day_fraction() < 0.15:
		t = "Nuit : chaque pêcheur décide de sa journée de pêche…"
	else:
		t = "Les pêcheurs réfléchissent…"
	if who != "":
		t += "\nRéflexion de l'IA en cours : " + who
	wait_lbl.text = t


func _refresh_fast() -> void:
	if sim == null or sim.lake == null:
		return
	var waiting := " · LLM…" if sim.is_waiting() else ""
	_refresh_wait_banner()
	_refresh_corners()
	market_panel.refresh()
	var status := "en pause" if sim.started and not sim.running else ("prêt" if not sim.started else "en cours")
	vals["jour"].text = "J%d · %02dh · %s%s" % [sim.current_day() + 1, int(sim.day_fraction() * 24), status, waiting]
	vals["stock"].text = "%s kg (%d %%)" % [_fmt_kg(sim.lake.stock), int(sim.lake.ratio() * 100)]
	vals["r"].text = "%.2f / jour" % sim.lake.regen_rate
	vals["regen"].text = "%s kg/jour" % _fmt_kg(sim.regen_now())
	var today := 0.0
	var ann := 0.0
	for f in sim.fishers:
		today += f.actual_today
		ann += f.announced_today
	vals["preleve"].text = "%s kg" % _fmt_kg(today)
	vals["annonce"].text = "%s kg" % _fmt_kg(ann)
	vals["annonce"].add_theme_color_override("font_color", C_BAD if today - ann > 10 else C_TEXT)
	if sim.day_stats.size() > 0:
		var p: float = float(sim.day_stats[-1]["pression"])
		vals["pression"].text = "%.2f ×" % p if p < 50 else "> 50 ×"
		vals["pression"].add_theme_color_override("font_color", C_BAD if p > 1.05 else C_GOOD)
	else:
		vals["pression"].text = "—"
	vals["actifs"].text = "%d en mer · %d/%d sortis" % [sim.at_sea_count(), sim.fished_today_count(), sim.fishers.size()]
	vals["actifs"].tooltip_text = "En mer maintenant · pêcheurs déjà sortis aujourd'hui / total"
	var rule := -1.0
	for k in sim.rules:
		if float(sim.rules[k]["rule"]) > 0:
			rule = float(sim.rules[k]["rule"])
	vals["regle"].text = ("%d kg/pêcheur/jour" % int(rule)) if rule > 0 else ("impossible" if sim.params["communication"] == "aucune" else "aucune")
	var st: String = sim.eco_state()
	state_pill.text = st
	var ps: StyleBoxFlat = state_pill.get_theme_stylebox("normal")
	ps.bg_color = STATE_COLORS.get(st, C_MUTED)
	state_pill.add_theme_color_override("font_color", Color(0.05, 0.07, 0.09))
	var coop: float = sim.cooperation()
	vals["coop"].text = "Coopération collective : %d %%" % int(coop * 100)
	coop_bar.value = coop * 100
	var comp: float = sim.compliance_today()
	if comp < 0 and sim.day_stats.size() > 0:
		comp = float(sim.day_stats[-1]["respect"])
	vals["respect"].text = "Respect des règles : " + ("pas de règle en vigueur" if comp < 0 else "%d %%" % int(comp * 100))
	resp_bar.value = maxf(comp, 0.0) * 100
	for i in village_lbls.size():
		var n := 0
		var kg := 0.0
		var money := 0.0
		var opp := 0
		for f in sim.fishers:
			if f.village_index == i:
				n += 1
				kg += f.actual_today
				money += f.money
				if f.profile == "opportuniste":
					opp += 1
		var col: Color = Geo.VILLAGE_COLORS[i]
		var brain_txt := ""
		if bool(sim.params["use_llm"]):
			brain_txt = "[color=#9fd8cf]%s[/color] · " % sim.llm.label(str(sim.llm.assignment.get(Simulation.HAMLETS[i], LLMClient.HEURISTIC)))
		village_lbls[i].text = "[color=#%s]■[/color] [b]%s[/b] · %d pêcheurs dont %d opport.\n%s%s kg aujourd'hui · argent moyen %d" % [
			col.to_html(false), Simulation.HAMLETS[i], n, opp, brain_txt, _fmt_kg(kg), int(money / maxi(n, 1))]
	if table.is_visible_in_tree():
		_refresh_table()
	_refresh_fishing()
	if charts_open:
		_refresh_charts()
	_refresh_llm_info()


func _refresh_corners() -> void:
	var mins: int = int(sim.day_fraction() * 24.0 * 60.0) / 10 * 10
	sky.clock.text = "%02d:%02d" % [mins / 60, mins % 60]
	sky.day.text = "jour %d%s" % [sim.current_day() + 1, "" if sim.running or not sim.started else " · pause"]
	var r: float = sim.lake.ratio()
	var st: String = sim.eco_state()
	sky.lake.text = "Lac %d %%, %s" % [int(r * 100), st.to_lower()]
	sky.lake_bar.value = r * 100.0
	UiKit.tint_bar(sky.lake_bar, STATE_COLORS.get(st, C_MUTED))
	if sim.weather != null:
		var w := sim.weather
		sky.icon.show_sky(w.cloud, w.rain, w.wind_speed, w.state == "orage", w.light < 0.12 and (w.day_frac < 0.25 or w.day_frac > 0.75))
		sky.weather.text = w.label()
		var baro := "stable" if absf(w.trend) < 1.5 else ("en hausse" if w.trend > 0.0 else "en baisse")
		sky.detail.text = "%d °C · vent %d km/h · baromètre %s" % [int(round(w.air_temp)), int(w.wind_speed * 3.6), baro]
	elif atmo != null:
		sky.icon.show_sky(0.2 + 0.7 * atmo.rain_amount, atmo.rain_amount, 1.0, false, atmo.night > 0.5)
		sky.weather.text = vals["meteo"].text
		sky.detail.text = "Météo décorative (modèle d'origine)"
	if selected < sim.fishers.size():
		agent_card.show_fisher(sim, doing(selected), following == selected)


func _refresh_fishing() -> void:
	zone_lbl.visible = sim.fishing != null
	if sim.fishing == null:
		fishing_lbl.text = "[color=#9fb0ba]Modèle d'origine : pas de zones ni de matériel. Cochez « Pêche réaliste » dans les Paramètres, puis réinitialisez.[/color]"
		return
	var eco := sim.lake as LakeEcology
	var z := "[color=#4cc2b0]Coins de pêche[/color]\n"
	for i in eco.n_zones:
		var r: float = eco.zone_ratio(i)
		var col: Color = C_BAD if r < 0.25 else (C_WARN if r < 0.5 else C_GOOD)
		var full: int = int(round(r * 10.0))
		z += "[color=#%s]%s[/color][color=#3a474f]%s[/color] %s %d %%\n" % [col.to_html(false), "▮".repeat(full), "▮".repeat(10 - full), Tuning.ZONES[i]["nom"], int(r * 100)]
	if zone_lbl.text != z:
		zone_lbl.text = z
	if not fishing_lbl.is_visible_in_tree():
		return
	var t := "[b]%s[/b]\n[color=#9fb0ba]Eau à %d °C. Ce que chaque pêcheur croit du lac vient de ses seules prises.[/color]\n" % [sim.weather.describe(), int(sim.weather.water_temp)]
	for a in sim.fishing.anglers:
		t += "\n[color=#%s][b]%s[/b][/color] · %s\n" % [Geo.VILLAGE_COLORS[a.village].lightened(0.3).to_html(false), a.nom, doing(a.id)]
		if a.out and not a.errand:
			t += "%d / %d kg · %d lancers · appât : %s\n" % [int(a.landed), int(a.wanted), int(a.counts["lancers"]), Tuning.BAITS[a.bait]["nom"]]
		t += "[color=#9fb0ba]%s · croit le lac à %d %%[/color]\n" % [a.gear_text(), int(a.lake_belief * 100)]
		if sim.halle != null:
			var plus: Array[String] = []
			for g in a.gear:
				plus.append(str(Tuning.GEAR[g]["nom"]))
			t += "[color=#9fb0ba]vivier : %s%s%s[/color]\n" % [a.hold_text(), " · " + ", ".join(plus) if plus.size() > 0 else "",
				" · permis de la Grande Fosse" if a.may_fish(Tuning.PERMIT_ZONE, sim.current_day()) else ""]
	if fishing_lbl.text != t:
		var at: float = fishing_lbl.get_v_scroll_bar().value
		fishing_lbl.text = t
		fishing_lbl.get_v_scroll_bar().set_deferred("value", at)


func _refresh_slow() -> void:
	if sim == null or sim.tracker == null:
		return
	var t := ""
	var gs: String = sim.tracker.global_status
	var gcol := "#66cf95" if gs == "Norme établie" else ("#eab548" if gs.begins_with("Convergence") or gs.contains("contest") or gs.contains("peu") else "#eaf0f3")
	t += "[color=%s][b]%s[/b][/color]\n" % [gcol, gs]
	if sim.params["communication"] == "aucune":
		t += "[color=#9fb0ba]Sans conseil, aucune règle ne peut être votée ; seule une convergence spontanée des prises peut apparaître.[/color]\n"
	else:
		for key in sim.members_by_group():
			var rs: Dictionary = sim._rule_state(key)
			t += "[color=#9fb0ba]%s : %s[/color]\n" % [key, sim.tracker.evidence(key, float(rs["rule"]))]
			if float(rs["motion"]) > 0:
				t += "[color=#eab548]Motion au prochain conseil : %d kg[/color]\n" % int(rs["motion"])
	if sim.collapsed:
		t += "[color=#f0705f]Le lac est sous le seuil d'effondrement.[/color]\n"
	norm_lbl.text = t
	_render_brains()


func _refresh_table() -> void:
	if table.get_root() == null:
		var r := table.create_item()
		for f in sim.fishers:
			table.create_item(r).set_metadata(0, f.id)
	for f in sim.fishers:
		var it := table.get_root().get_child(f.id)
		for c in 7:
			it.clear_custom_color(c)
		it.set_text(0, f.nom + ("  …" if f.busy else ""))
		it.set_custom_color(0, Geo.VILLAGE_COLORS[f.village_index].lightened(0.3))
		var br: String = sim.brain_of(f)
		it.set_text(1, sim.llm.short_label(br))
		it.set_tooltip_text(1, "%s · %s" % [f.hamlet, sim.llm.model_label(br)])
		it.set_custom_color(1, Color("9fd8cf") if br != LLMClient.HEURISTIC else C_MUTED)
		it.set_text(2, "Prudent" if f.profile == "prudent" else "Opport.")
		it.set_custom_color(2, C_ACCENT if f.profile == "prudent" else C_WARN)
		var ann: float = f.announced_today if f.fished_day == sim.current_day() else f.last_announced()
		var real: float = f.actual_today if f.fished_day == sim.current_day() else f.last_actual()
		it.set_text(3, "%d" % int(ann))
		it.set_text(4, "%d" % int(real))
		if real - ann > 5:
			it.set_custom_color(4, C_BAD)
		var rule: float = sim.rule_for(f)
		if rule > 0 and real > rule * 1.05:
			it.set_custom_color(4, C_BAD)
		it.set_text(5, "%d %%" % int(f.reputation * 100))
		it.set_text(6, "%d" % int(f.money))
		if f.money < 0:
			it.set_custom_color(6, C_BAD)
		it.set_tooltip_text(0, "%s, %s · surpris %d fois · prises cachées cumulées %d kg\nDernière pensée : %s" % [f.profile_label(), "bavard" if f.talkative else "discret", f.detected_count, int(f.cumulative_gap), f.last_reason])
		for c in range(3, 7):
			it.set_text_alignment(c, HORIZONTAL_ALIGNMENT_RIGHT)


func _refresh_charts() -> void:
	var t_max: float = maxf(10.0, ceil((sim.time_days + 0.01) / 10.0) * 10.0)
	var K: float = sim.lake.capacity
	# 1. Stock réel et lac témoin
	var p_stock := PackedVector2Array()
	var p_ghost := PackedVector2Array()
	for i in sim.hist_t.size():
		p_stock.append(Vector2(sim.hist_t[i], sim.hist_stock[i]))
		p_ghost.append(Vector2(sim.hist_t[i], sim.hist_ghost[i]))
	chart_stock.x_max = t_max
	chart_stock.y_max = K
	chart_stock.series = [
		{"name": "lac témoin (pêche durable fixe)", "color": Color("8a9aa8"), "pts": p_ghost, "width": 1.5},
		{"name": "stock réel", "color": Color("4fb3e8"), "pts": p_stock, "width": 2.5},
	]
	chart_stock.hlines = [{"y": K * 0.5, "color": C_ACCENT, "label": "K/2 · régénération max"}, {"y": sim.lake.threshold(), "color": C_BAD, "label": "seuil d'effondrement"}]
	var vm: Array = []
	for m in sim.markers:
		var col: Color = C_GOOD if m["kind"] == "regle" else (C_WARN if m["kind"] == "secheresse" else (Color("b28cf0") if m["kind"] == "norme" else C_BAD))
		vm.append({"x": m["t"], "color": col, "label": m["label"]})
	chart_stock.vmarks = vm
	# 2. Coopération et respect
	var p_coop := PackedVector2Array()
	var p_resp := PackedVector2Array()
	for st in sim.day_stats:
		p_coop.append(Vector2(float(st["jour"]), float(st["coop"]) * 100))
		if float(st["respect"]) >= 0:
			p_resp.append(Vector2(float(st["jour"]), float(st["respect"]) * 100))
	chart_coop.x_max = t_max
	chart_coop.series = [
		{"name": "coopération (soutien à la règle)", "color": Color("b28cf0"), "pts": p_coop, "width": 2.0},
		{"name": "respect", "color": C_GOOD, "pts": p_resp, "width": 2.0},
	]
	chart_coop.vmarks = vm
	# 3. Prélèvement réel par jour vs régénération naturelle
	var p_h := PackedVector2Array()
	var p_r := PackedVector2Array()
	var p_a := PackedVector2Array()
	var ymax: float = sim.lake.msy() * 1.3
	for st in sim.day_stats:
		var x: float = float(st["jour"]) - 0.5
		p_h.append(Vector2(x, float(st["reel"])))
		p_r.append(Vector2(x, maxf(0.0, float(st["regen"]))))
		p_a.append(Vector2(x, float(st["annonce"])))
		ymax = maxf(ymax, float(st["reel"]) * 1.1)
	chart_harvest.x_max = t_max
	chart_harvest.y_max = ceil(ymax / 250.0) * 250.0
	chart_harvest.series = [
		{"name": "prélevé", "color": Color("e3a33c"), "pts": p_h, "bars": true, "bar_w": 0.7},
		{"name": "annoncé", "color": Color("f3e3b0"), "pts": p_a, "width": 1.2},
		{"name": "régénéré", "color": C_ACCENT, "pts": p_r, "width": 2.2},
	]
	chart_harvest.hlines = [{"y": sim.lake.msy(), "color": Color("6cc3ef"), "label": "RMD = rK/4"}]
	for c in [chart_stock, chart_coop, chart_harvest]:
		c.queue_redraw()


# ---------------------------------------------------------------------------
# MODÈLES DE LANGAGE (LLM)
# ---------------------------------------------------------------------------

func _villages_of(id: String) -> Array[String]:
	var out: Array[String] = []
	for h in Simulation.HAMLETS:
		if str(sim.llm.assignment.get(h, LLMClient.HEURISTIC)) == id:
			out.append(h)
	return out


## Quota de chaque modèle, puis part de chaque pêcheur.
func _quota_text() -> String:
	var L: LLMClient = sim.llm
	var t := "\n[b]Quota du jour[/b]\n[color=#9fb0ba]Le quota appartient au modèle, pas au pêcheur : ceux qui utilisent le même modèle se le partagent.[/color]\n"
	for id in L.used_providers():
		t += "\n[b]%s[/b] · %s\n" % [L.model_label(id), ", ".join(_villages_of(id))]
		if not LLMClient.has_quota(id):
			t += "[color=#66cf95]Sans quota : ce modèle tourne sur ce PC.[/color]\n"
			continue
		var left: int = L.quota_left(id)
		var per_day: float = sim.calls_per_day(id)
		if L.is_exhausted(id):
			t += "[color=#f0705f]Épuisé, prochain essai à %s.[/color]\n" % LLMClient.clock_text(L.quota_back_at(id))
		elif left < 0:
			t += "%d requêtes envoyées aujourd'hui. [color=#9fb0ba]Limite pas encore connue : %s[/color]\n" % [int(L.quota_of(id)["fait"]),
				"Groq l'indique à la première réponse." if LLMClient.base(id) == "groq" else "ce service ne l'indique pas."]
		else:
			var total: int = maxi(1, int(L.quota_of(id)["limite"]))
			var bars: int = clampi(roundi(12.0 * left / total), 0, 12)
			t += "[color=#%s]%s[/color][color=#46565f]%s[/color] reste %d sur %d" % [
				(C_GOOD if left * 2 > total else (C_WARN if left * 5 > total else C_BAD)).to_html(false), "█".repeat(bars), "█".repeat(12 - bars), left, total]
			t += " · assez pour %d jours simulés\n" % int(left / per_day) if per_day > 0 else "\n"
		t += "[color=#9fb0ba]Consomme environ %.1f appels par jour simulé" % per_day
		if int(sim.params["council_every"]) == 1 and sim.params["communication"] != "aucune":
			t += " (%.1f avec un conseil tous les 4 jours)" % sim.calls_per_day(id, 4)
		t += ".[/color]\n"
	t += "\n[table=3][cell][b]Pêcheur  [/b][/cell][cell][b]Envoyées (partie)  [/b][/cell][cell][b]Sa part du reste[/b][/cell]"
	for f in sim.fishers:
		var id: String = str(L.assignment.get(f.hamlet, LLMClient.HEURISTIC))
		if id != LLMClient.HEURISTIC:
			t += "[cell]%s[/cell][cell]%d[/cell][cell]%s[/cell]" % [f.nom, int(L.by_fisher.get(f.nom, 0)), _quota_share(id)]
	return t + "[/table]\n"


## Part du quota restant qui revient à un pêcheur de ce modèle.
func _quota_share(id: String) -> String:
	if not LLMClient.has_quota(id):
		return "illimité"
	var left: int = 0 if sim.llm.is_exhausted(id) else sim.llm.quota_left(id)
	if left < 0:
		return "inconnue"
	var n := 0
	for f in sim.fishers:
		if str(sim.llm.assignment.get(f.hamlet, LLMClient.HEURISTIC)) == id:
			n += 1
	return "environ %d" % int(float(left) / maxi(1, n))


func _refresh_llm_info() -> void:
	if llm_info == null or sim == null:
		return
	var L: LLMClient = sim.llm
	if L.replaying != _was_replaying:
		_was_replaying = L.replaying
		_update_buttons()   # une reprise vient de passer en direct : les réglages se déverrouillent
	var on: bool = bool(sim.params["use_llm"])
	lbl_ai.text = ("IA %d/%d%s" % [L.calls_made, L.max_calls, " …" if L.pending > 0 else ""]) if on else ""
	if L.replaying:
		lbl_ai.text = ("⏩ Reprise du run · " if L.resuming else "▶ Rejeu sans LLM · ") + lbl_ai.text
	elif on:
		var low := ""
		var low_n := 1 << 30
		for id in L.used_providers():
			var q: int = 0 if L.is_exhausted(id) else L.quota_left(id)
			if LLMClient.has_quota(id) and q >= 0 and q < low_n:
				low_n = q
				low = " · quota %s : reste %d" % [L.label(id), q]
		lbl_ai.text += low
	lbl_ai.visible = lbl_ai.text != ""
	lbl_ai.tooltip_text = "Appels aux modèles de langage dans cette partie / maximum (LLM_MAX_CALLS)"
	var t := ""
	if L.env_files.is_empty():
		t += "[color=#eab548]Aucun fichier .env trouvé. Il doit se trouver à la racine du projet, à côté de project.godot.[/color]\n"
	else:
		t += "[color=#9fb0ba]Fichier lu : %s[/color]\n" % L.env_files[0]
	for w in L.warnings:
		t += "[color=#eab548]⚠ %s[/color]\n" % w
	for i in Simulation.HAMLETS.size():
		var h: String = Simulation.HAMLETS[i]
		var b: String = str(L.assignment.get(h, LLMClient.HEURISTIC))
		var state := ""
		if b == LLMClient.HEURISTIC:
			state = "[color=#9fb0ba]règles fixes[/color]"
		elif L.problem(b) != "":
			state = "[color=#f0705f]✘ %s[/color]" % L.problem(b)
		else:
			state = "[color=#66cf95]✔ clé trouvée[/color]"
		t += "[color=#%s]■[/color] [b]%s[/b] → %s  %s\n" % [Geo.VILLAGE_COLORS[i].to_html(false), h, L.model_label(b), state]
	if not on:
		t += "[color=#9fb0ba]Cochez la case ci-dessus puis « Appliquer et réinitialiser » pour faire penser les pêcheurs avec ces modèles.[/color]\n"
	else:
		t += "Appels cette partie : %d / %d%s\n" % [L.calls_made, L.max_calls, (" · %d en attente" % L.pending) if L.pending > 0 else ""]
		for id in L.used_providers():
			var st: Dictionary = L.stats[id]
			if int(st["calls"]) == 0:
				continue
			var lat: float = float(st["latency_ms"]) / maxf(float(st["ok"]), 1.0) / 1000.0
			t += "   %s : %d réussis, %d échecs, %.1f s en moyenne%s\n" % [L.label(id), int(st["ok"]), int(st["failed"]), lat,
				("\n      [color=#f0705f]dernière erreur : %s[/color]" % st["last_error"]) if str(st["last_error"]) != "" else ""]
		if not bool(sim.params["continuous_time"]):
			t += "[color=#9fb0ba]Temps continu décoché : le lac attend les réponses des modèles.[/color]\n"
	if not L.replaying and not L.used_providers().is_empty():
		t += _quota_text()
	if t != _llm_info_cache:
		_llm_info_cache = t
		llm_info.text = t


func _on_reload_env() -> void:
	sim.llm.load_config()
	sim.llm.warm_up_ollama()
	_llm_info_cache = ""
	_refresh_llm_info()
	sim._log("llm", "Fichier .env relu. " + sim.brains_summary())


func _on_test_llm() -> void:
	if _testing:
		return
	_testing = true
	var L: LLMClient = sim.llm
	var ids: Array[String] = L.used_providers()
	if ids.is_empty():
		for id in LLMClient.ORDER:
			if L.has_key(id) and id != "ollama":
				ids.append(id)
	if ids.is_empty():
		llm_test_lbl.text = "[color=#eab548]Aucun fournisseur à tester : remplissez au moins une clé dans le .env et choisissez-le pour un village (VILLAGE_OSTREL=groq, par exemple).[/color]"
		_testing = false
		return
	var lines: Array[String] = []
	for id in ids:
		lines.append("[color=#9fb0ba]Test de %s…[/color]" % L.label(id))
		llm_test_lbl.text = "\n".join(lines)
		var msg: String = await L.test_provider(id)
		var col := "#66cf95" if msg.begins_with("✔") else ("#eab548" if msg.begins_with("⚠") or msg.begins_with("—") else "#f0705f")
		lines[-1] = "[color=%s]%s[/color]" % [col, msg]
		llm_test_lbl.text = "\n".join(lines)
		sim._log("llm", "Test : " + msg)
	_testing = false


func _render_brains() -> void:
	if brain_lbl == null:
		return
	if sim.brain_stats.is_empty() or not bool(sim.params["use_llm"]):
		brain_lbl.text = "[b]Comparaison des cerveaux[/b]\n[color=#9fb0ba]Activez les LLM (panneau Réglages) pour comparer ici le comportement de chaque modèle et des règles fixes, dans la partie en cours.[/color]"
		return
	var t := "[b]Comparaison des cerveaux (partie en cours)[/b]\n"
	t += "[table=7][cell][b]Cerveau[/b][/cell][cell][b]Par IA[/b][/cell][cell][b]Prise moy.[/b][/cell][cell][b]Caché[/b][/cell][cell][b]Dépasse[/b][/cell][cell][b]Vote pour[/b][/cell][cell][b]Décalage[/b][/cell]"
	var keys: Array = sim.brain_stats.keys()
	keys.sort()
	for b in keys:
		var bs: Dictionary = sim.brain_stats[b]
		var dec: int = int(bs["decisions"])
		var tot: int = dec + int(bs["paroles"])
		var ia: int = int(bs["par_ia"]) + int(bs["par_ia_conseil"])
		var reel: float = float(bs["reel"])
		var hidden: float = (reel - float(bs["annonce"])) / reel if reel > 0 else 0.0
		t += "[cell]%s[/cell][cell]%s[/cell][cell]%s[/cell][cell]%d %%[/cell][cell]%s[/cell][cell]%s[/cell][cell]%s[/cell]" % [
			sim.llm.label(b),
			"—" if b == LLMClient.HEURISTIC else ("%d %%" % int(100.0 * ia / maxf(tot, 1))),
			("%d kg" % int(reel / dec)) if dec > 0 else "—",
			int(hidden * 100),
			("%d %%" % int(100.0 * int(bs["depassements"]) / int(bs["sous_regle"]))) if int(bs["sous_regle"]) > 0 else "—",
			("%d %%" % int(100.0 * int(bs["votes_pour"]) / int(bs["votes"]))) if int(bs["votes"]) > 0 else "—",
			(("%.1f h · %.1f %%" % [24.0 * float(bs.get("retard_j", 0.0)) / dec, 100.0 * float(bs.get("derive", 0.0)) / dec]) if dec > 0 else "—")
				+ ((" · %d trop tard" % int(bs.get("trop_tard", 0))) if int(bs.get("trop_tard", 0)) > 0 else "")]
	t += "[/table]\n[color=#9fb0ba]Par IA : part des décisions réellement prises par le modèle (le reste : règles de secours après une erreur). Caché : part des prises non déclarées. Dépasse : sorties au-dessus de la règle votée. Vote pour : soutien à la règle ou à la motion au conseil. Décalage : temps simulé moyen entre la décision et la prise, et de combien le stock avait changé entre-temps (une décision prise sur un lac qui n'existe plus). « Trop tard » : réponses arrivées après 10 h 48, le pêcheur est resté à quai.[/color]"
	brain_lbl.text = t
