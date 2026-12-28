extends SceneTree
## Tests de la pêche réaliste, sans affichage. Code de sortie 0 si tout passe.
##
##   godot --headless --path . --script res://tests/test_peche.gd -- [groupe]
##
## Groupes : modele, sortie, marche, partie, rejeu (tous par défaut ; à lancer en parallèle pour aller plus vite).

const St := Angler.St
## Passages permis par la machine à états
const ALLOWED := {
	St.DOCKED: [St.WALK_OUT, St.WALK_STALL],
	St.WALK_OUT: [St.ROW_OUT, St.ROW_MARKET],
	St.ROW_OUT: [St.IDLE],
	St.IDLE: [St.WINDUP, St.REST, St.RELOCATE, St.ROW_BACK, St.ROW_MARKET],
	St.WINDUP: [St.CAST],
	St.CAST: [St.WAIT],
	St.WAIT: [St.APPROACH, St.IDLE],
	St.APPROACH: [St.BITE, St.MISS, St.WAIT],
	St.BITE: [St.FIGHT, St.MISS],
	St.FIGHT: [St.LAND, St.SNAP, St.MISS],
	St.LAND: [St.IDLE], St.MISS: [St.IDLE], St.SNAP: [St.IDLE], St.REST: [St.IDLE],
	St.RELOCATE: [St.IDLE],
	St.ROW_BACK: [St.DOCKED, St.WALK_STALL],
	St.ROW_MARKET: [St.WALK_STALL, St.WALK_QUAY],
	St.WALK_STALL: [St.TRADE, St.INN],
	St.TRADE: [St.WALK_STALL, St.WALK_QUAY, St.DOCKED],
	St.INN: [St.WALK_STALL, St.WALK_QUAY],
	St.WALK_QUAY: [St.ROW_BACK],
}

var fails := 0
var done := 0


func check(ok: bool, what: String, detail: String = "") -> void:
	done += 1
	if not ok:
		fails += 1
	print(("  ok     " if ok else "  ÉCHEC  ") + what + ("" if detail == "" else "  [" + detail + "]"))


func make(seed_: int, scenario: String = "C", realistic: bool = true) -> Simulation:
	var sim := Simulation.new()
	root.add_child(sim)
	sim.params["write_logs"] = false
	sim.params["seed"] = seed_
	sim.params["realistic_fishing"] = realistic
	sim.apply_scenario(scenario)
	sim.reset()
	return sim


func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var only: String = args[0] if args.size() > 0 else ""
	if only in ["", "modele"]:
		_weather()
		_ecology()
		_bites()
		_ignorance()
	if only in ["", "sortie"]:
		_states()
		_resources()
	if only in ["", "marche"]:
		_prices()
		_trading()
		_market_minds()
	if only in ["", "partie"]:
		_determinism()
		_classic()
	if only in ["", "rejeu"]:
		_replay()
	print("%d vérifications, %d échec(s)" % [done, fails])
	quit(1 if fails > 0 else 0)


func _weather() -> void:
	print("Météo")
	var w := WeatherSystem.new()
	w.setup(7, 20.0)
	var seen := {}
	var jump := {"nuages": 0.0, "pluie": 0.0, "pression": 0.0, "trouble": 0.0, "vague": 0.0}
	var falling := 0
	var storms := 0
	w.state_changed.connect(func(_f, to):
		if to == "orage":
			storms += 1
	)
	var dt: float = float(Tuning.WEATHER_EVERY) / Tuning.TICKS_PER_DAY
	var prev := w.snapshot()
	var ranges_ok := true
	for i in int(120.0 / dt):
		var before: String = w.state
		var trend: float = w.trend
		w.step(dt, i * dt)
		seen[w.state] = true
		if w.state == "orage" and before != "orage" and trend < -1.0:
			falling += 1
		var s := w.snapshot()
		for k in jump:
			jump[k] = maxf(jump[k], absf(float(s[k]) - float(prev[k])))
		ranges_ok = ranges_ok and s["trouble"] >= 0.0 and s["trouble"] <= 1.0 and s["vague"] >= 0.0 and s["vague"] <= 1.0 and s["pluie"] >= 0.0 and s["pluie"] <= 1.0
		prev = s
	check(seen.size() == 5, "les cinq états apparaissent en 120 jours", str(seen.keys()))
	check(jump["nuages"] < 0.12 and jump["pluie"] < 0.15 and jump["pression"] < 2.0, "aucun saut entre deux pas", str(jump))
	check(ranges_ok, "grandeurs toujours dans leurs bornes")
	var n_storm := 0
	w = WeatherSystem.new()
	w.setup(7, 20.0)
	falling = 0
	for i in int(120.0 / dt):
		var before2: String = w.state
		var trend2: float = w.trend
		w.step(dt, i * dt)
		if w.state == "orage" and before2 != "orage":
			n_storm += 1
			if trend2 < -1.0:
				falling += 1
	check(n_storm > 0 and falling >= n_storm * 0.8, "le baromètre baisse avant l'orage", "%d/%d" % [falling, n_storm])


func _eco(ratio: float) -> LakeEcology:
	var e := LakeEcology.new()
	e.stock = e.capacity * ratio
	var r := RandomNumberGenerator.new()
	r.seed = 1
	e.setup_cells(r)
	return e


func _ecology() -> void:
	print("Écologie")
	var e := _eco(0.8)
	check(absf(e.stock - 8000.0) < 1.0, "le découpage en zones garde le stock de départ", str(e.stock))
	for k in e.n_species:
		e.take_from(0, k, e.cells[k] * 0.85)
	var low: float = e.zone_ratio(0)
	var others: float = e.zone_ratio(4)
	check(low < 0.2 and others > 0.6, "vider une zone n'épuise pas les autres", "%.2f / %.2f" % [low, others])
	e.advance(3.0)
	var mid: float = e.zone_ratio(0)
	e.advance(25.0)
	check(mid > low and e.zone_ratio(0) > 0.7, "une zone vidée se repeuple avec le temps", "%.2f → %.2f → %.2f" % [low, mid, e.zone_ratio(0)])
	var full := _eco(1.0)
	full.advance(30.0)
	check(full.stock <= full.capacity + 0.01, "jamais au-dessus de la capacité")
	var dead := _eco(0.05)
	dead.advance(20.0)
	check(dead.ratio() < 0.05, "sous le seuil Allee, le lac décline même sans pêche", "%.3f" % dead.ratio())
	var got: float = dead.take_from(0, 0, 1e9)
	check(dead.cells[0] == 0.0 and got < 1e6 and dead.take_from(0, 0, 10.0) == 0.0, "on ne prélève jamais plus que ce qui reste")


func _rate(e: LakeEcology, w: WeatherSystem, z: int, bait: String, acc := 0.8, spook := 0.0, casts := 1) -> float:
	return BiteModel.rate(BiteModel.weights(e, w, z, bait), acc, spook, casts)


func _bites() -> void:
	print("Touches")
	var w := WeatherSystem.new()
	w.setup(3, 0.0)
	w.day_frac = 0.4
	var e := _eco(0.8)
	var base := _rate(e, w, 0, "ver")
	check(base > 0.0 and _rate(_eco(0.3), w, 0, "ver") < base, "moins de poisson, moins de touches")
	check(_rate(_eco(0.0001), w, 0, "ver") < base * 0.02, "zone vide : presque aucune touche")
	check(_rate(e, w, 0, "ver", 0.2) < base, "un lancer raté coûte des touches")
	check(_rate(e, w, 0, "ver", 0.8, 0.8) < base * 0.4, "le bruit fait fuir le poisson")
	check(_rate(e, w, 0, "ver", 0.8, 0.0, 6) < base * 0.6, "s'acharner au même endroit rapporte moins")
	var pike := Tuning.ZONES.find_custom(func(z): return z["nom"] == "roselière du Levant")
	check(_rate(e, w, pike, "cuiller") > _rate(e, w, pike, "pate") * 0.8 and BiteModel.weights(e, w, pike, "cuiller")[1] > BiteModel.weights(e, w, pike, "pate")[1] * 5.0, "le brochet préfère la cuiller à la pâte")
	w.day_frac = 0.25
	var dawn := _rate(e, w, 8, "cuiller")
	w.day_frac = 0.02
	check(dawn > _rate(e, w, 8, "cuiller") * 2.0, "la truite mord à l'aube, peu la nuit")
	w.day_frac = 0.4
	w.trend = -8.0
	var before_front := _rate(e, w, 0, "ver")
	w.trend = 8.0
	check(before_front > _rate(e, w, 0, "ver") * 1.3, "ça mord avant le mauvais temps, moins quand la pression remonte")
	w.trend = 0.0
	w.turbidity = 0.9
	check(BiteModel.weights(e, w, 8, "cuiller")[3] < 0.6 * _clear_trout(e, w), "l'eau trouble gêne les chasseurs à vue")


func _clear_trout(e: LakeEcology, w: WeatherSystem) -> float:
	var t := w.turbidity
	w.turbidity = 0.05
	var v: float = BiteModel.weights(e, w, 8, "cuiller")[3]
	w.turbidity = t
	return v


## Un pêcheur ne doit pas réagir à un stock qu'il n'a pas pu observer.
func _ignorance() -> void:
	print("Information imparfaite")
	var src := FileAccess.get_file_as_string("res://scripts/fishing/angler_mind.gd")
	var leak := false
	for bad in ["eco", "zone_ratio(", "species_ratio", "zone_stock", ".cells", "lake.stock", "zone_changed"]:
		leak = leak or src.contains(bad)
	check(not leak, "le module de décision ne touche jamais au lac")
	var a := make(5)
	var b := make(5)
	b.lake.shock(0.1)     # sans prévenir personne
	var same := true
	for i in a.fishers.size():
		same = same and a._context_for(a.fishers[i])["stock_estime"] == b._context_for(b.fishers[i])["stock_estime"]
	check(same, "un lac vidé en secret ne change pas l'estimation des pêcheurs")
	for k in 400:
		b.advance(0.02)
	var belief := 0.0
	for g in b.fishing.anglers:
		belief += g.lake_belief / b.fishing.anglers.size()
	check(belief < 0.6, "ils finissent par s'en rendre compte en pêchant", "%.2f" % belief)
	a.queue_free()
	b.queue_free()


func _states() -> void:
	print("Machine à états")
	var sim := make(42, "A")
	var bad: Array = []
	var last := {}
	var kinds := {}
	var spooks := 0
	var moves := {}
	sim.fishing.angler_state.connect(func(id, from, to, _i):
		if not (to in ALLOWED[from]) or int(last.get(id, St.DOCKED)) != from:
			bad.append("%s→%s" % [Angler.ST_LABEL[from], Angler.ST_LABEL[to]])
		last[id] = to)
	sim.fishing.attempt.connect(func(r): kinds[r["issue"]] = int(kinds.get(r["issue"], 0)) + 1)
	var ends: Array = []
	sim.fishing.trip_ended.connect(func(_id, _r): ends.append(sim.fishing.now % Tuning.TICKS_PER_DAY))
	var sp: Array = []
	sim.fishing.fish_spooked.connect(func(_z, _p, s): sp.append(s))
	sim.fishing.decided.connect(func(_id, act, _w): moves[act] = int(moves.get(act, 0)) + 1)
	while sim.time_days < 30.0:
		sim.advance(0.02)
	check(bad.is_empty(), "aucun passage interdit", str(bad.slice(0, 4)))
	for sd in [43, 45]:     # d'autres météos, d'autres trajets
		var other := make(sd, "C")
		other.fishing.trip_ended.connect(func(_id, _r): ends.append(other.fishing.now % Tuning.TICKS_PER_DAY))
		while other.time_days < 40.0:
			other.advance(0.02)
		other.queue_free()
	var latest := 0.0
	for t in ends:
		latest = maxf(latest, float(t) / Tuning.TICKS_PER_DAY)
	check(ends.size() > 200 and latest < Simulation.COUNCIL_HOUR, "toutes les sorties finissent avant le conseil", "%d sorties, dernière à %.3f" % [ends.size(), latest])
	for k in ["prise", "rien", "casse", "appât volé", "ferrage trop tardif", "le poisson s'est méfié"]:
		check(kinds.has(k), "issue observée : " + k, str(kinds.get(k, 0)))
	var casts := 0
	for k in kinds:
		casts += kinds[k]
	check(float(kinds["prise"]) / casts < 0.6, "aucune prise n'est garantie", "%d %% des lancers" % int(100.0 * kinds["prise"] / casts))
	check(sp.size() > 0, "le bruit effraie le poisson", str(sp.size()))
	for act in ["changer", "appat", "decaler", "repos", "rentrer"]:
		check(moves.has(act), "décision observée : " + act, str(moves.get(act, 0)))
	sim.queue_free()


func _resources() -> void:
	print("Ressources")
	var sim := make(11, "A")
	var start: float = sim.lake.stock
	var growth := 0.0
	var neg := false
	while sim.time_days < 12.0:
		sim.advance(0.02)
		for a in sim.fishing.anglers:
			neg = neg or a.stamina < 0.0 or a.line < 0.0 or a.line > 1.0
			for b in a.baits:
				neg = neg or int(a.baits[b]) < 0
	for st in sim.day_stats:
		growth += float(st["regen"])
	growth += sim.day_regen
	var landed: float = 0.0
	for st in sim.day_stats:
		landed += float(st["reel"])
	var gap: float = absf(start + growth - landed - sim.lake.stock)
	check(gap < 60.0, "bilan de matière : départ + croissance − prises = stock", "écart %.1f kg sur %d prises" % [gap, int(landed)])
	check(not neg, "énergie, ligne et appâts restent dans leurs bornes")
	var a := sim.fishing.anglers[0]
	a.line = 0.05
	check(AnglerMind.plan_day(a, sim.fishing.sense(a), 1.0, sim.fishing.rng)["repos"], "ligne hors d'usage : il reste réparer")
	a.line = 1.0
	for b in a.baits:
		a.baits[b] = 0
	check(AnglerMind.plan_day(a, sim.fishing.sense(a), 1.0, sim.fishing.rng)["repos"], "sans appât : il reste en chercher")
	sim.fishing.trade = null
	var spent: float = sim.fishing.restock(0, -5000.0)
	check(spent <= Tuning.DEBT_BUDGET + 0.01 and a.bait_total() < 27, "un endetté ne peut pas tout racheter", "%.1f pièces" % spent)
	sim.queue_free()


func _sky(rain: float, wind: float) -> Dictionary:
	return {"pluie": rain, "vent": wind}


func _market(seed_: int = 3) -> MarketSystem:
	var m := MarketSystem.new()
	m.setup(seed_)
	return m


func _prices() -> void:
	print("Cours")
	var m := _market()
	var before := m.price(0, "perche")
	var truite := m.price(0, "truite")
	var crashes: Array = []
	m.crashed.connect(func(s, _i, _p): crashes.append(s))
	var first := m.sell(0, "perche", 60.0, 1.0)
	var paid: Array = [first["revenu"] / first["kg"]]
	for k in 4:
		var r := m.sell(0, "perche", 60.0, 1.0)
		paid.append(r["revenu"] / r["kg"])
	var after := m.price(0, "perche")
	check(paid[4] < paid[0] * 0.7 and crashes == ["perche"], "cinq vendeurs de la même espèce font chuter le prix", "%.2f → %.2f par kg" % [paid[0], paid[4]])
	check(m.price(0, "truite") > truite * 0.6 and m.price(0, "truite") / truite > after / before, "les autres espèces baissent moins", "%.0f %% contre %.0f %%" % [100.0 * m.price(0, "truite") / truite, 100.0 * after / before])
	var full := _market()
	var got: float = full.sell(2, "truite", 1000.0, 1.0)["kg"]
	check(got <= float(Tuning.STALLS[2]["plafond"]) and full.sell(2, "truite", 50.0, 1.0)["kg"] < 0.01, "un étal plein n'achète plus", "%d kg" % int(got))
	for i in 3 * Tuning.TICKS_PER_DAY:
		m.tick(i + 1, _sky(0.0, 1.0))
	check(m.price(0, "perche") > after * 1.3, "le cours remonte quand les caisses se vident", "%.2f → %.2f" % [after, m.price(0, "perche")])
	var calm := _market(8)
	var rough := _market(8)
	for i in 800:
		calm.tick(i + 1, _sky(0.0, 1.0))
		rough.tick(i + 1, _sky(1.0, 13.0))
	check(rough.going_rate("perche") > calm.going_rate("perche") * 1.2, "la tempête fait monter les prix", "+%d %%" % int(100.0 * (rough.going_rate("perche") / calm.going_rate("perche") - 1.0)))
	var rare := _market(8)
	rare.supply["truite"] *= 0.2
	check(rare.going_rate("truite") > _market(8).going_rate("truite") * 1.2, "une espèce rare se paie plus cher")
	check(rare.value(0, "perche", 20.0, 0.5) < rare.value(0, "perche", 20.0, 1.0) * 0.8 and MarketSystem.fresh_factor(2, 0.4) == 0.0, "le poisson moins frais vaut moins, l'auberge le refuse")
	check(rare.value(1, "perche", 20.0, 0.4) > rare.value(0, "perche", 20.0, 0.4), "le fumoir paie mieux le poisson fatigué")
	var spread := true
	for i in Tuning.STALLS.size():
		for s in rare.species:
			spread = spread and rare.retail(i, s) > rare.price(i, s)
	check(spread, "chaque étal revend plus cher qu'il n'achète")
	var a := _market(8)
	var b := _market(8)
	var whole: float = a.sell(0, "carpe", 80.0, 1.0)["revenu"]
	var parts := 0.0
	for k in 8:
		parts += b.sell(0, "carpe", 10.0, 1.0)["revenu"]
	check(absf(whole - parts) < 0.01, "vendre en une fois ou par paniers rapporte pareil", "%.2f / %.2f" % [whole, parts])
	var o := {"id": 99, "etal": 1, "espece": "carpe", "reste": 30.0, "kg": 30.0, "prime": 1.0, "fin": 99.0}
	b.orders.append(o)
	var plain := b.value(0, "carpe", 1.0, 1.0)
	var r2 := b.sell(1, "carpe", 40.0, 1.0)
	check(absf(r2["prime"] - 30.0) < 0.01 and plain > 0.0 and b.orders.is_empty(), "une commande spéciale paie sa prime, puis se ferme")
	var p0 := b.bait_price("vairon")
	b.buy_bait("vairon", 30, 999.0)
	check(b.bait_price("vairon") > p0 and b.buy_bait("vairon", 999, 9999.0)["n"] <= 15, "le comptoir a un stock limité, plus cher quand il baisse")


func _trading() -> void:
	print("Commerce")
	var sim := make(42, "A")
	var money0 := 0.0
	for f in sim.fishers:
		money0 += f.money
	var flows := {"vente": 0.0, "achat": 0.0, "kg": 0.0, "perte": 0.0, "interet": 0.0}
	var places := {}
	var items := {}
	var acts := {}
	var away := 0
	var orders := {"ouvertes": 0}
	sim.halle.order_posted.connect(func(_o): orders["ouvertes"] += 1)
	sim.trade.sold.connect(func(id, i, l):
		flows["vente"] += l["revenu"]
		flows["kg"] += l["kg"]
		places[i] = true
		var a: Angler = sim.fishing.anglers[id]
		if a.state != St.TRADE or a.stall != i:
			flows["loin"] = true)
	sim.trade.bought.connect(func(_id, _i, it, _n, c):
		flows["achat"] += c
		items[it] = true)
	sim.trade.spoiled.connect(func(_id, _s, kg): flows["perte"] += kg)
	sim.fishing.decided.connect(func(_id, act, _w): acts[act] = true)
	var fresh_ok := true
	while sim.time_days < 30.0:
		sim.advance(0.01)
		for a in sim.fishing.anglers:
			for s in a.hold:
				fresh_ok = fresh_ok and a.hold[s][0] > 0.0 and a.hold[s][1] <= 1.0 and a.hold[s][1] >= 0.0
			fresh_ok = fresh_ok and a.hold_kg() <= Tuning.HOLD_CAP + 0.1
			if a.state == St.TRADE and a.stall < Tuning.HUB_STALLS:
				away += 1
	var landed := 0.0
	var held := 0.0
	for d in sim.day_stats:
		landed += float(d["reel"])
	for a in sim.fishing.anglers:
		held += a.hold_kg()
	var gap: float = absf(landed - flows["kg"] - flows["perte"] - held)
	check(gap < 200.0 and landed > 5000.0, "pêché = vendu + jeté + gardé", "écart %d kg sur %d (arrondis des relevés)" % [int(gap), int(landed)])
	check(not flows.has("loin") and away > 0, "personne ne vend sans être devant l'étal")
	check(places.size() >= 6, "les étals rivaux ont tous des clients", str(places.keys()))
	check(fresh_ok, "vivier et fraîcheur restent dans leurs bornes")
	for act in ["halle", "garder"]:
		check(acts.has(act), "décision observée : " + act)
	for it in ["ver", "vairon", "réparation", "permis"]:
		check(items.has(it), "achat observé : " + it)
	check(orders["ouvertes"] > 5, "des commandes spéciales paraissent", str(orders["ouvertes"]))
	var booked := 0.0
	for d in sim.market_hist:
		for h in sim.HAMLETS:
			booked += float(d[h]["revenu"])
	for h in sim.HAMLETS:
		booked += float(sim.market[h]["revenu"])
	check(absf(booked - flows["vente"]) < 0.1, "l'historique du marché par village compte toutes les ventes")
	check(flows["achat"] > 500.0, "l'argent gagné sert à s'équiper", "%d pièces dépensées, %d gagnées" % [int(flows["achat"]), int(flows["vente"])])
	sim.queue_free()


func _market_minds() -> void:
	print("Décisions marchandes")
	var src := FileAccess.get_file_as_string("res://scripts/market/trade_mind.gd")
	var leak := false
	for bad in ["eco.", "LakeEcology", "zone_ratio(", ".cells", "lake.stock", "market.stock", ".supply", "going_rate", "scarcity"]:
		leak = leak or src.contains(bad)
	check(not leak, "le module marchand ne voit ni le lac ni les caisses des étals")
	var sim := make(9, "A")
	var a := sim.fishing.anglers[0]
	a.hold = {"perche": [80.0, 0.95]}
	a.bait_memory = {}
	var board := sim.halle.quotes()
	for i in 12:
		TradeMind.read_board(a, board)
	var keep_ok := TradeMind.reserve(a, "perche", 0.0, 10.0)
	check(keep_ok > TradeMind.reserve(a, "perche", 1.0, 10.0), "un endetté accepte un prix plus bas")
	check(keep_ok > TradeMind.reserve(a, "perche", 0.0, 28.0), "par temps chaud, il attend moins")
	var low := board.duplicate(true)
	for row in low["prix"]:
		row["perche"] *= 0.35
	var choice := {}
	for k in 20:
		choice[TradeMind.outlet(a, low, 0.0, 8.0, 20.0, true, sim.fishing.rng)["lieu"]] = true
	check(choice.keys() == ["garder"], "cours effondré : il garde son poisson", str(choice.keys()))
	choice = {}
	for k in 20:
		choice[TradeMind.outlet(a, board, 0.6, 14.0, 20.0, true, sim.fishing.rng)["lieu"]] = true
	check(choice.has("halle"), "bon cours : il va vendre à la Halle", str(choice.keys()))
	var dear := board.duplicate(true)
	for row in dear["prix"]:
		row["truite"] *= 3.0
	TradeMind.read_board(a, dear)
	check(a.zone_appeal[8] > a.zone_appeal[3], "truite chère : la Grande Fosse attire davantage")
	check(TradeMind.bait_pull(a, 8, "cuiller") > TradeMind.bait_pull(a, 8, "pate"), "il choisit l'appât du poisson qui se vend")
	a.permit_until = 0
	check(not a.may_fish(Tuning.PERMIT_ZONE, 1) and a.may_fish(0, 1), "pas de Grande Fosse sans permis")
	sim.queue_free()


func _fingerprint(sim: Simulation, days: float, dt: float) -> Array:
	var out: Array = []
	sim.day_closed.connect(func(_d): out.append(snappedf(sim.lake.stock, 0.001)))
	while sim.time_days < days:
		sim.advance(dt)
	return out


func _determinism() -> void:
	print("Reproductibilité")
	var a := make(42)
	var b := make(42)
	var c := make(43)
	var fa := _fingerprint(a, 8.001, 0.02)
	var fb := _fingerprint(b, 8.001, 0.0037)
	var fc := _fingerprint(c, 8.001, 0.02)
	check(fa.slice(0, 8) == fb.slice(0, 8), "même graine, autre cadence d'images : même partie", "%s / %s" % [str(fa[7]), str(fb[7])])
	check(fa != fc, "autre graine : autre partie")
	for s in [a, b, c]:
		s.queue_free()


func _classic() -> void:
	print("Compatibilité")
	var sim := make(42, "C", false)
	check(sim.fishing == null and sim.weather == null and not (sim.lake is LakeEcology), "le modèle d'origine reste disponible")
	sim.params["realistic_fishing"] = true
	var err := sim.load_replay("res://runs/rendu-final-c42")
	check(err == "" and sim.fishing == null, "un ancien run enregistré se rejoue avec le modèle d'origine", err)
	sim.stop_replay()
	check(bool(sim.params["realistic_fishing"]), "le réglage est rétabli après le rejeu")
	sim.reset()
	check(sim.fishing != null and sim.halle != null, "la partie suivante est de nouveau réaliste, avec sa Halle")
	sim.params["village_market"] = false
	sim.reset()
	check(sim.fishing != null and sim.halle == null and sim.fishing.trade == null, "la Halle peut être coupée seule")
	sim.queue_free()


## Enregistre une partie réaliste (décisions par règles, aucun modèle appelé) avec une sécheresse et un orage
## imposés en direct, puis la rejoue depuis ses fichiers.
func _replay() -> void:
	print("Enregistrement et rejeu")
	var sim := Simulation.new()
	root.add_child(sim)
	sim.llm.providers = {}
	for v in sim.llm.assignment:
		sim.llm.assignment[v] = LLMClient.HEURISTIC
	sim.params["seed"] = 42
	sim.params["use_llm"] = true
	sim.params["continuous_time"] = false
	sim.params["write_logs"] = true
	sim.apply_scenario("C")
	sim.reset()
	sim.started = true
	var acted := 0
	while sim.time_days < 10.0:
		sim.advance(0.02)
		if acted == 0 and sim.time_days >= 2.36:
			acted = 1
			sim.force_weather("orage")
		if acted == 1 and sim.time_days >= 5.4:
			acted = 2
			sim.drought()
	sim.save_recording()
	var stocks := sim.day_stats.map(func(d): return snappedf(float(d["stock"]), 0.001))
	var dir: String = sim.log_dir
	check(FileAccess.file_exists(dir.path_join("peche.csv")), "le journal peche.csv est écrit")
	check(FileAccess.file_exists(dir.path_join("marche.csv")), "le journal marche.csv est écrit")
	check(sim.llm.calls_made == 0, "aucun modèle appelé pendant ce test")
	var again := Simulation.new()
	root.add_child(again)
	again.params["write_logs"] = false
	again.params["realistic_fishing"] = false
	again.params["village_market"] = false
	again.llm.replay_pace = 0.0
	var err := again.load_replay(dir)
	check(err == "" and again.fishing != null and again.halle != null, "un run réaliste se recharge en mode réaliste", err)
	while again.time_days < 9.99:
		again.advance(0.0071)
	var got := again.day_stats.map(func(d): return snappedf(float(d["stock"]), 0.001))
	check(got.size() >= 9 and got.slice(0, 9) == stocks.slice(0, 9), "le rejeu redonne la même partie, événements compris", "%s / %s" % [str(stocks.slice(0, 9)), str(got.slice(0, 9))])
	var purse := func(x: Simulation): return x.market_hist.slice(0, 9).map(func(d): return snappedf(float(d["Ostrel"]["revenu"]), 0.01))
	check(purse.call(sim) == purse.call(again), "les ventes sont rejouées à l'identique")
	sim.queue_free()
	again.queue_free()
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
