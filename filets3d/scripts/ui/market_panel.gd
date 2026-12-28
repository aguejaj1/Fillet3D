class_name MarketPanel
extends VBoxContainer
## Onglet Marché : cours par étal, évolution, commandes en cours, caisses et dernières ventes.

const SALES_KEPT := 8

var sim: Simulation
var grid: GridContainer
var cells: Array = []                 ## [espèce][étal] -> Label
var trend: Dictionary = {}
var chart: SeriesChart
var orders := UiKit.rich()
var fills: Array[ProgressBar] = []
var fill_txt: Array[Label] = []
var sales := UiKit.rich()
var off := UiKit.label("", UiKit.T_BODY, UiKit.MUTED)
var body := UiKit.rows(10)
var _sales: Array[String] = []


func setup(s: Simulation) -> void:
	sim = s
	add_theme_constant_override("separation", 10)
	off.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(off)
	add_child(body)
	body.add_child(UiKit.section("Prix du kilo à la Halle"))
	grid = GridContainer.new()
	grid.columns = Tuning.HUB_STALLS + 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 6)
	body.add_child(grid)
	_cell("", UiKit.MUTED, false).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for h in ["Criée", "Fumoir", "Auberge", "vs hier"]:
		_cell(h, UiKit.MUTED)
	for sp in Tuning.FISH_PRICE:
		var n := UiKit.cols(6)
		var dot := ColorRect.new()
		dot.color = UiKit.SPECIES[sp]
		dot.custom_minimum_size = Vector2(10, 10)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		n.add_child(dot)
		n.add_child(UiKit.label(sp.capitalize()))
		grid.add_child(n)
		var row: Array[Label] = []
		for i in Tuning.HUB_STALLS:
			row.append(_cell("", UiKit.TEXT))
		cells.append(row)
		trend[sp] = _cell("", UiKit.MUTED)
	chart = SeriesChart.new()
	chart.title = "Cours affiché à la Criée (pièces/kg)"
	chart.decimals = 1
	chart.custom_minimum_size.y = 180
	body.add_child(chart)
	body.add_child(UiKit.section("Commandes spéciales"))
	body.add_child(orders)
	body.add_child(UiKit.section("Caisses des étals"))
	for i in Tuning.HUB_STALLS:
		var h := UiKit.cols(8)
		var l := UiKit.label(str(Tuning.STALLS[i]["nom"]), UiKit.T_BODY)
		l.custom_minimum_size.x = 128
		h.add_child(l)
		var pb := UiKit.bar(UiKit.ACCENT)
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(pb)
		var v := UiKit.label("", UiKit.T_SMALL, UiKit.MUTED)
		v.custom_minimum_size.x = 84
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		h.add_child(v)
		fills.append(pb)
		fill_txt.append(v)
		body.add_child(h)
	body.add_child(UiKit.section("Dernières ventes"))
	body.add_child(sales)


func _cell(text: String, col: Color, right: bool = true) -> Label:
	var l := UiKit.label(text, UiKit.T_BODY if col != UiKit.MUTED else UiKit.T_SMALL, col)
	if right:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		l.custom_minimum_size.x = 56
	grid.add_child(l)
	return l


func bind_run() -> void:
	_sales.clear()
	if sim.trade != null:
		sim.trade.sold.connect(_on_sold)
	refresh()


func _on_sold(id: int, stall: int, lot: Dictionary) -> void:
	_sales.push_front("[color=%s]%s[/color] · %d kg de %s, %s  [color=%s]+%d[/color]" % [
		UiKit.hex(Geo.VILLAGE_COLORS[sim.fishers[id].village_index].lightened(0.35)), sim.fishers[id].nom, int(round(float(lot["kg"]))), lot["espece"],
		sim.stall_name(stall), UiKit.hex(UiKit.GOLD), int(lot["revenu"])])
	if _sales.size() > SALES_KEPT:
		_sales.pop_back()


func refresh() -> void:
	var m := sim.halle
	body.visible = m != null
	off.visible = m == null
	if m == null:
		off.text = "Pas de marché de village dans cette partie : chaque prise est vendue dès le retour au ponton. Pour l'activer, cochez « Pêche réaliste » et « Marché de village » dans les Réglages, puis réinitialisez."
		return
	if not is_visible_in_tree():
		return
	var past: Dictionary = m.history[-1]["affiche"] if m.history.size() > 0 else m.board["prix"][0]
	var k := 0
	for sp in Tuning.FISH_PRICE:
		var best := 0
		for i in Tuning.HUB_STALLS:
			if m.price(i, sp) > m.price(best, sp):
				best = i
		for i in Tuning.HUB_STALLS:
			var l: Label = cells[k][i]
			l.text = "%.2f" % m.price(i, sp)
			l.add_theme_color_override("font_color", UiKit.GOLD if i == best else UiKit.TEXT)
		var d: float = m.price(0, sp) / maxf(float(past[sp]), 0.01) - 1.0
		var t: Label = trend[sp]
		t.text = "= stable" if absf(d) < 0.03 else "%s %d %%" % ["▲" if d > 0.0 else "▼", absi(int(round(d * 100)))]
		t.add_theme_color_override("font_color", UiKit.MUTED if absf(d) < 0.03 else (UiKit.GOOD if d > 0.0 else UiKit.BAD))
		k += 1
	var lines: Array[String] = []
	for o in m.orders:
		var left: float = float(o["fin"]) - sim.time_days
		lines.append("%s cherche [b]%d kg de %s[/b], prime [color=%s]+%.2f/kg[/color], encore %.1f j" % [
			sim.stall_name(o["etal"]), int(o["reste"]), o["espece"], UiKit.hex(UiKit.GOLD), float(o["prime"]), maxf(left, 0.0)])
	_put(orders, "\n".join(lines) if lines.size() > 0 else "[color=%s]Aucune en ce moment.[/color]" % UiKit.hex(UiKit.MUTED))
	for i in fills.size():
		var x: float = m.fill(i)
		fills[i].value = x * 100.0
		UiKit.tint_bar(fills[i], UiKit.BAD if x > 0.85 else (UiKit.WARN if x > 0.6 else UiKit.ACCENT))
		fill_txt[i].text = "%d / %d kg" % [int(m.total(i)), int(Tuning.STALLS[i]["plafond"])]
	_put(sales, "\n".join(_sales) if _sales.size() > 0 else "[color=%s]Personne n'a encore vendu.[/color]" % UiKit.hex(UiKit.MUTED))
	_draw_chart(m)


func _draw_chart(m: MarketSystem) -> void:
	chart.x_max = maxf(10.0, ceil((m.history.size() + 0.01) / 10.0) * 10.0)
	chart.series = []
	var top := 3.0
	for sp in Tuning.FISH_PRICE:
		var pts := PackedVector2Array()
		for d in m.history:
			pts.append(Vector2(float(d["jour"]), float(d["affiche"][sp])))
			top = maxf(top, float(d["affiche"][sp]))
		chart.series.append({"name": sp, "color": UiKit.SPECIES[sp], "pts": pts, "width": 2.0})
	chart.y_max = ceil(top)
	chart.queue_redraw()


func _put(r: RichTextLabel, t: String) -> void:
	if r.text != t:
		r.text = t
