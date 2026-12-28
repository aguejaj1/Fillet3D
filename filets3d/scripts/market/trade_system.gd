class_name TradeSystem
extends RefCounted
## Le volet marchand d'une sortie : aller à la Halle en barque, passer d'étal en étal, vendre, acheter, souffler
## à l'auberge, ou vendre à l'étal de son village. Prolonge la machine à états de FishingSystem.
##
## Ne modifie pas l'argent : il annonce ventes et achats (signaux), Simulation tient les comptes.

signal sold(id: int, stall: int, lot: Dictionary)                 ## lot : espece, kg, revenu, prime, frais
signal bought(id: int, stall: int, item: String, n: float, cost: float)
signal spoiled(id: int, species: String, kg: float)

const TPD := Tuning.TICKS_PER_DAY
const St := Angler.St

var market: MarketSystem
var fishing: FishingSystem
var fishers: Array[Fisher]
var rng := RandomNumberGenerator.new()


func setup(seed_: int, m: MarketSystem, f: FishingSystem, owners: Array[Fisher]) -> void:
	rng.seed = hash("negoce|%d" % seed_)
	market = m
	fishing = f
	fishers = owners
	for a in fishing.anglers:
		a.permit_until = rng.randi_range(2, 9)
		if rng.randf() < 0.12:
			a.gear["tresse"] = true
		TradeMind.read_board(a, market.board)
	market.board_posted.connect(_on_board)


func _money(a: Angler) -> float:
	return fishers[a.id].money


func _air() -> float:
	return fishing.weather.air_temp


## Le crieur passe : chacun relit l'ardoise publique.
func _on_board(board: Dictionary) -> void:
	for a in fishing.anglers:
		TradeMind.read_board(a, board)


## Le poisson vieillit ; les courses du jour partent à leur heure.
func tick(n: int) -> void:
	if n % Tuning.ECOLOGY_EVERY != 0:
		return
	var dt: float = float(Tuning.ECOLOGY_EVERY) / TPD
	for a in fishing.anglers:
		if not a.hold.is_empty():
			var keep: float = exp(-TradeMind.decay_rate(a, _air()) * dt)
			for s in a.hold.keys():
				a.hold[s][1] *= keep
				if a.hold[s][1] < Tuning.FRESH_LOST:
					var kg: float = a.hold[s][0]
					a.hold.erase(s)
					spoiled.emit(a.id, s, kg)
		if a.errand_at >= 0 and n >= a.errand_at and not a.out:
			_start_errand(a)


func close_day() -> void:
	for a in fishing.anglers:
		a.sales_today = 0.0
		a.spent_today = 0.0
		a.errand_at = -1


# ---------------------------------------------------------------------------
# TEMPS DE TRAJET
# ---------------------------------------------------------------------------

func _walk(from: Vector3, to: Vector3) -> float:
	return maxf(0.004, from.distance_to(to) / Tuning.MARKET_WALK)


## Détour par la Halle depuis `from`, retour au ponton compris.
func hub_days(a: Angler, from: Vector3) -> float:
	var quay := Geo.market_berth(a.id)
	return fishing.row_days(a, from, quay) + fishing.row_days(a, quay, FishingSystem.dock(a.village)) \
		+ 2.0 * _walk(quay, Geo.stall_spot(1)) + 3.0 * Tuning.T_TRADE + 0.035


# ---------------------------------------------------------------------------
# DÉCISIONS
# ---------------------------------------------------------------------------

## Le matin au départ : prévoit-il de passer à la Halle ? Si oui il se garde le temps du détour.
func plan_trip(a: Angler, wanted: float) -> void:
	var dist: float = Geo.market_berth(a.id).distance_to(FishingSystem.dock(a.village))
	var c := TradeMind.outlet(a, market.board, fishing.needs[a.id], _air(), dist, true, rng, wanted * 0.6)
	a.hub_plan = c["lieu"] == "halle"
	a.outlet_why = c["raison"]


## Jour sans pêche : il peut quand même aller vendre ou se ravitailler.
func plan_errand(a: Angler) -> void:
	var dist: float = 2.0 * Geo.market_berth(a.id).distance_to(FishingSystem.dock(a.village))
	var c := TradeMind.outlet(a, market.board, fishing.needs[a.id], _air(), dist, true, rng)
	if c["lieu"] in ["halle", "village"]:
		a.hub_plan = c["lieu"] == "halle"
		a.outlet_why = c["raison"]
		var frac: float = float(fishing.now % TPD) / TPD
		var at: float = maxf(frac + 0.01, rng.randf_range(0.28, 0.42))
		a.errand_at = fishing.now - fishing.now % TPD + int(at * TPD)


func _start_errand(a: Angler) -> void:
	a.errand_at = -1
	if a.hub_plan and AnglerMind.leave_check(a, fishing.sense(a), 0.99, fishing.needs[a.id]) != 0:
		a.hub_plan = false      # trop de vent pour traverser
	if not a.hub_plan and a.hold_kg() < 0.5:
		return
	a.errand = true
	fishing.begin_errand(a)
	fishing.decided.emit(a.id, "halle" if a.hub_plan else "vendre", a.outlet_why)
	if a.hub_plan:
		a.goal = Geo.market_berth(a.id)
		fishing.enter(a, St.WALK_OUT, Tuning.T_WALK, {"cible": a.pos})
	else:
		_to_village_stall(a)


## La pêche est finie : il compare la Halle, son village et l'attente. Renvoie true s'il part pour la Halle.
func after_fishing(a: Angler) -> bool:
	var time_ok: bool = fishing.now + int(hub_days(a, a.pos) * TPD) < a.trip_end_by
	var c := TradeMind.outlet(a, market.board, fishing.needs[a.id], _air(), a.pos.distance_to(Geo.market_berth(a.id)) * 1.3, time_ok, rng)
	a.outlet_why = c["raison"]
	a.hub_plan = c["lieu"] == "halle"
	if not a.hub_plan:
		return false
	a.goal = Geo.market_berth(a.id)
	fishing.decided.emit(a.id, "halle", a.outlet_why)
	fishing.enter(a, St.ROW_MARKET, fishing.row_days(a, a.pos, a.goal), {"cible": a.goal})
	return true


## De retour au ponton avec du poisson : le vendre au village ou le garder. Renvoie true s'il va à l'étal.
func at_home(a: Angler) -> bool:
	if a.hold_kg() < 0.5:
		return false
	var c := TradeMind.outlet(a, market.board, fishing.needs[a.id], _air(), 0.0, false, rng)
	if c["lieu"] != "village" or market.room(Tuning.VILLAGE_STALL + a.village) < 5.0:
		fishing.decided.emit(a.id, "garder", "les cours sont bas, mieux vaut attendre")
		return false
	_to_village_stall(a)
	return true


func _to_village_stall(a: Angler) -> void:
	a.stall = -1
	a.stops = [Tuning.VILLAGE_STALL + a.village]
	a.foot = Geo.ring(Geo.VILLAGE_ANGLES[a.village], 1.02)
	_next_stop(a)


# ---------------------------------------------------------------------------
# ÉTATS
# ---------------------------------------------------------------------------

func step(a: Angler) -> void:
	match a.state:
		St.ROW_MARKET:
			a.pos = a.goal
			a.stall = -1
			a.foot = Geo.market_point(0.0, -8.0)
			# Sur place il lit les prix du moment, pas ceux du matin
			var live := market.quotes()
			TradeMind.read_board(a, live)
			a.stops = TradeMind.plan_stops(a, live, _money(a), fishing.needs[a.id])
			_next_stop(a)
		St.WALK_STALL:
			a.foot = Geo.stall_spot(a.stall, a.id)
			if a.stall == Tuning.INN:
				fishing.enter(a, St.INN, Tuning.T_INN, {"etal": a.stall})
			else:
				fishing.enter(a, St.TRADE, Tuning.T_TRADE, {"etal": a.stall})
		St.TRADE:
			if a.stall == Tuning.SHOP:
				_shop(a)
			else:
				_sell(a)
			_next_stop(a)
		St.INN:
			var cost: float = market.meal_price()
			a.stamina = minf(1.0, a.stamina + Tuning.INN_STAMINA)
			_pay(a, Tuning.INN, "repas", 1.0, cost)
			_next_stop(a)
		St.WALK_QUAY:
			a.stall = -1
			a.goal = FishingSystem.dock(a.village)
			fishing.enter(a, St.ROW_BACK, fishing.row_days(a, a.pos, a.goal), {"cible": a.goal, "zone_visee": -1})


## Reste-t-il le temps d'un arrêt de plus à la Halle avant de rentrer ?
func _time_for(a: Angler, stop: int) -> bool:
	var to := Geo.stall_spot(stop, a.id)
	var days: float = _walk(a.foot, to) + (Tuning.T_INN if stop == Tuning.INN else Tuning.T_TRADE) + _walk(to, Geo.market_point(0.0, -8.0)) \
		+ fishing.row_days(a, a.pos, FishingSystem.dock(a.village))
	return fishing.now + int(days * TPD) + 12 < a.trip_end_by


func _next_stop(a: Angler) -> void:
	while not a.stops.is_empty() and a.stall != -1 and a.stops[0] != Tuning.VILLAGE_STALL + a.village and not _time_for(a, a.stops[0]):
		a.stops.pop_front()
	if a.stops.is_empty():
		if a.stall >= Tuning.VILLAGE_STALL and a.stall < Tuning.SHOP:
			a.stall = -1
			fishing.finish(a)
			return
		var quay := Geo.market_point(0.0, -8.0)
		fishing.enter(a, St.WALK_QUAY, _walk(a.foot, quay), {"de": a.foot, "cible": quay})
		return
	a.stall = a.stops.pop_front()
	var to := Geo.stall_spot(a.stall, a.id)
	fishing.enter(a, St.WALK_STALL, _walk(a.foot, to), {"de": a.foot, "cible": to, "etal": a.stall})


func _sell(a: Angler) -> void:
	var i: int = a.stall
	var next: int = a.stops[0] if a.stops.size() > 0 and int(a.stops[0]) < Tuning.HUB_STALLS else -1
	for s in a.hold.keys():
		var fresh: float = a.hold[s][1]
		var other: float = market.price(next, s) * MarketSystem.fresh_factor(next, fresh) if next >= 0 else 0.0
		var q := TradeMind.how_much(a, s, fishing.needs[a.id], _air(), other, func(x): return market.price_after(i, s, x, fresh))
		if q < 0.5:
			continue
		var r := market.sell(i, s, q, fresh)
		if r["kg"] <= 0.0:
			continue
		a.unstow(s, r["kg"])
		a.sales_today += r["revenu"]
		sold.emit(a.id, i, {"espece": s, "kg": r["kg"], "revenu": r["revenu"], "prime": r["prime"], "frais": fresh})
	if a.hold_kg() > 1.0 and next < 0:
		fishing.decided.emit(a.id, "garder", "le prix a trop baissé, il remporte le reste")
	# À l'étal du village, seulement des vers, et plus chers
	if i >= Tuning.VILLAGE_STALL and a.bait_total() < 8:
		var p: float = float(Tuning.BAITS["ver"]["prix"]) * Tuning.VILLAGE_BAIT
		var n: int = mini(10, int(TradeMind.budget(a, _money(a)) / p))
		if n > 0:
			a.baits["ver"] = int(a.baits["ver"]) + n
			_pay(a, i, "ver", n, n * p)


func _pay(a: Angler, stall: int, item: String, n: float, cost: float) -> void:
	a.spent_today += cost
	bought.emit(a.id, stall, item, n, cost)


## Au comptoir : d'abord de quoi pêcher demain, puis le permis, puis une amélioration s'il en a les moyens.
func _shop(a: Angler) -> void:
	var day: int = fishing.now / TPD
	var purse: float = TradeMind.budget(a, _money(a))
	if a.line < 0.72:
		var fix: float = minf(1.0 - a.line, purse / Tuning.LINE_PRICE)
		if fix > 0.02:
			a.line += fix
			purse -= fix * Tuning.LINE_PRICE
			_pay(a, Tuning.SHOP, "réparation", fix, fix * Tuning.LINE_PRICE)
	var wish: Array = Tuning.BAITS.keys()
	var fav: int = a.zone_rate.find(Array(a.zone_rate).max())
	wish.sort_custom(func(x, y): return TradeMind.bait_pull(a, fav, x) > TradeMind.bait_pull(a, fav, y))
	for b in wish:
		var want: int = int(ceil(float(Tuning.BAITS[b]["visee"]) * 1.6)) - int(a.baits[b])
		if want <= 0:
			continue
		var r := market.buy_bait(b, want, purse * 0.7)
		if int(r["n"]) > 0:
			a.baits[b] = int(a.baits[b]) + int(r["n"])
			purse -= r["cout"]
			_pay(a, Tuning.SHOP, b, r["n"], r["cout"])
	if TradeMind.wants_permit(a, day, _money(a), maxf(purse, _money(a) * 0.4)):
		a.permit_until = maxi(day, a.permit_until) + Tuning.PERMIT_DAYS
		_pay(a, Tuning.SHOP, "permis", 1.0, Tuning.PERMIT_PRICE)
	var g := TradeMind.upgrade(a, _money(a))
	if g != "":
		a.gear[g] = true
		if g == "tresse":
			a.line = 1.0
		_pay(a, Tuning.SHOP, g, 1.0, Tuning.GEAR[g]["prix"])
