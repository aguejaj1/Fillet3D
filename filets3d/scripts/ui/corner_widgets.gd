class_name CornerWidgets
extends RefCounted
## Les deux widgets de coin toujours visibles : l'heure et le temps qu'il fait ; le pêcheur choisi.


class SkyCard extends PanelContainer:
	var icon := WeatherIcon.new()
	var clock := UiKit.label("", UiKit.T_BIG)
	var day := UiKit.label("", UiKit.T_BODY, UiKit.MUTED)
	var weather := UiKit.label("", UiKit.T_BODY)
	var detail := UiKit.label("", UiKit.T_SMALL, UiKit.MUTED)
	var lake := UiKit.label("", UiKit.T_SMALL)
	var lake_bar := UiKit.bar(UiKit.GOOD)
	var note := UiKit.label("", UiKit.T_SMALL, UiKit.ACCENT)

	func _init() -> void:
		custom_minimum_size.x = 268
		var v := UiKit.rows(7)
		add_child(v)
		var h := UiKit.cols(10)
		v.add_child(h)
		h.add_child(icon)
		var t := UiKit.rows(0)
		h.add_child(t)
		var line := UiKit.cols(8)
		t.add_child(line)
		line.add_child(clock)
		day.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(day)
		t.add_child(weather)
		v.add_child(detail)
		var l := UiKit.cols(8)
		v.add_child(l)
		l.add_child(lake)
		lake_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.add_child(lake_bar)
		note.visible = false
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(note)


class AgentCard extends PanelContainer:
	signal step_agent(by: int)
	signal follow(id: int)

	var id: int = 0
	var name_lbl := UiKit.label("", UiKit.T_LEAD)
	var who := UiKit.label("", UiKit.T_SMALL, UiKit.MUTED)
	var doing := UiKit.label("", UiKit.T_BODY, UiKit.ACCENT)
	var gold := UiKit.label("", UiKit.T_LEAD, UiKit.GOLD)
	var gain := UiKit.label("", UiKit.T_SMALL, UiKit.GOOD)
	var energy := UiKit.bar(UiKit.GOOD)
	var line := UiKit.bar(UiKit.ACCENT)
	var energy_row: HBoxContainer
	var line_row: HBoxContainer
	var hold := UiKit.label("", UiKit.T_SMALL, UiKit.MUTED)
	var btn_follow: Button

	func _init() -> void:
		custom_minimum_size.x = 300
		var v := UiKit.rows(6)
		add_child(v)
		var h := UiKit.cols(8)
		v.add_child(h)
		var n := UiKit.rows(0)
		h.add_child(n)
		n.add_child(name_lbl)
		n.add_child(who)
		var g := UiKit.rows(0)
		g.size_flags_horizontal = Control.SIZE_SHRINK_END
		h.add_child(g)
		gold.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		gain.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		g.add_child(gold)
		g.add_child(gain)
		doing.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		doing.clip_text = true
		doing.mouse_filter = Control.MOUSE_FILTER_PASS
		v.add_child(doing)
		energy_row = _gauge(v, "Énergie", energy)
		line_row = _gauge(v, "Ligne", line)
		hold.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		hold.clip_text = true
		v.add_child(hold)
		var b := UiKit.cols(6)
		v.add_child(b)
		b.add_child(_button("‹", func(): step_agent.emit(-1), "Pêcheur précédent"))
		b.add_child(_button("›", func(): step_agent.emit(1), "Pêcheur suivant"))
		btn_follow = _button("Suivre", func(): follow.emit(id), "La caméra suit ce pêcheur, au ralenti (F passe au suivant en mer, Échap pour quitter)")
		btn_follow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_child(btn_follow)

	func _button(text: String, cb: Callable, tip: String) -> Button:
		var b := Button.new()
		b.text = text
		b.tooltip_text = tip
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(cb)
		return b

	func _gauge(v: Control, text: String, pb: ProgressBar) -> HBoxContainer:
		var h := UiKit.cols(8)
		var l := UiKit.label(text, UiKit.T_SMALL, UiKit.MUTED)
		l.custom_minimum_size.x = 52
		h.add_child(l)
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(pb)
		v.add_child(h)
		return h

	static func level(x: float) -> Color:
		return UiKit.BAD if x < 0.25 else (UiKit.WARN if x < 0.5 else UiKit.GOOD)

	func show_fisher(sim: Simulation, doing_text: String, following: bool) -> void:
		var f := sim.fishers[id]
		name_lbl.text = f.nom
		name_lbl.add_theme_color_override("font_color", Geo.VILLAGE_COLORS[f.village_index].lightened(0.35))
		who.text = "%s · %s" % [f.hamlet, f.profile]
		gold.text = UiKit.thousands(f.money) + " p."
		gold.tooltip_text = "Bourse, en pièces"
		gold.add_theme_color_override("font_color", UiKit.GOLD if f.money >= 0.0 else UiKit.BAD)
		doing.text = doing_text
		doing.tooltip_text = doing_text
		btn_follow.text = "Arrêter de suivre" if following else "Suivre"
		var real: bool = sim.fishing != null
		for n in [energy_row, line_row]:
			n.visible = real
		hold.visible = real and sim.halle != null
		gain.visible = hold.visible
		if not real:
			return
		var a := sim.fishing.anglers[id]
		energy.value = a.stamina * 100.0
		UiKit.tint_bar(energy, level(a.stamina))
		line.value = a.line * 100.0
		UiKit.tint_bar(line, UiKit.ACCENT if a.line > 0.45 else level(a.line))
		if not hold.visible:
			return
		var net: float = a.sales_today - a.spent_today
		gain.text = "%s%d aujourd'hui" % ["+" if net >= 0.0 else "−", absi(int(net))]
		gain.add_theme_color_override("font_color", UiKit.MUTED if absf(net) < 1.0 else (UiKit.GOOD if net > 0.0 else UiKit.WARN))
		var kg: float = a.hold_kg()
		var fresh := 0.0
		for s in a.hold:
			fresh += float(a.hold[s][0]) * float(a.hold[s][1])
		hold.text = "Vivier vide" if kg < 0.5 else "Vivier : %d kg, frais à %d %%" % [int(round(kg)), int(100.0 * fresh / kg)]
		var extra: Array[String] = []
		for g in a.gear:
			extra.append(str(Tuning.GEAR[g]["nom"]))
		if extra.size() > 0:
			hold.text += " · " + ", ".join(extra)
		hold.tooltip_text = "%s\n%s" % [a.hold_text(), a.gear_text()]
		hold.mouse_filter = Control.MOUSE_FILTER_PASS
