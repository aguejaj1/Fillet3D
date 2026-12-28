class_name MarketSystem
extends RefCounted
## Marché de la vallée : étals rivaux, cours par espèce (offre récente, rareté, tempêtes, caisses pleines),
## commandes spéciales et comptoir. Ne connaît ni les pêcheurs ni l'affichage : on lui vend, on lui achète.

signal board_posted(board: Dictionary)             ## l'ardoise publique vient d'être recopiée
signal stall_changed(stall: int, info: Dictionary) ## {part: caisses 0..1, kg: par espèce, prix: par espèce}
signal morning(prices: Array)                      ## cours à l'ouverture, référence des flèches de l'ardoise
signal order_posted(order: Dictionary)
signal order_closed(order: Dictionary, filled: bool)
signal crashed(species: String, stall: int, price: float)

const TPD := Tuning.TICKS_PER_DAY

var rng := RandomNumberGenerator.new()
var species: Array = Tuning.FISH_PRICE.keys()
var stock: Array[Dictionary] = []                  ## par étal : espèce -> kg en caisse
var supply: Dictionary = {}                        ## espèce -> kg livrés récemment (mémoire glissante)
var _arrivals: Dictionary = {}                     ## livraisons pas encore entrées dans le cours général
var mood: Dictionary = {}                          ## espèce -> humeur du marché (1 = normale)
var storm: float = 0.0
var orders: Array[Dictionary] = []                 ## {id, etal, espece, reste, kg, prime, fin}
var next_order: float = 0.4
var bait: Dictionary = {}                          ## bacs du comptoir
var board: Dictionary = {}                         ## dernière ardoise publique
var history: Array = []                            ## par jour clos : {jour, espèce: cours moyen, kg}
var now: int = 0
var _order_id: int = 0
var _morning: Dictionary = {}                      ## cours de référence du matin, pour repérer un effondrement
var _crashed: Dictionary = {}
var _day_kg: Dictionary = {}
var _day_rev: Dictionary = {}


func setup(seed_: int) -> void:
	rng.seed = hash("marche|%d" % seed_)
	for i in Tuning.STALLS.size():
		var st := {}
		for s in species:
			st[s] = Tuning.STALLS[i]["profondeur"] * rng.randf_range(0.02, 0.10)
		stock.append(st)
	for s in species:
		supply[s] = float(Tuning.SUPPLY_REF[s]) * Tuning.SUPPLY_MEMORY * rng.randf_range(0.8, 1.1)
		mood[s] = 1.0
		_arrivals[s] = 0.0
		_day_kg[s] = 0.0
		_day_rev[s] = 0.0
	for b in Tuning.SHOP_BAIT:
		bait[b] = float(Tuning.SHOP_BAIT[b])
	next_order = rng.randf_range(0.2, 0.6)
	_open_morning()
	_post()


## `sky` : ce que tout le monde voit du temps (WeatherSystem.snapshot).
func tick(n: int, sky: Dictionary) -> void:
	now = n
	if n % Tuning.ECOLOGY_EVERY != 0:
		return
	var dt: float = float(Tuning.ECOLOGY_EVERY) / TPD
	var rough: float = clampf(float(sky["pluie"]) * 0.45 + maxf(0.0, float(sky["vent"]) - 6.0) / 8.0, 0.0, 1.0)
	storm += (rough - storm) * (1.0 - exp(-dt / Tuning.TAU_STORM))
	var sold: float = exp(-Tuning.STALL_SALES * dt)
	for i in stock.size():
		for s in species:
			stock[i][s] *= sold
	var fade: float = exp(-dt / Tuning.SUPPLY_MEMORY)
	for s in species:
		supply[s] = supply[s] * fade + _arrivals[s]
		_arrivals[s] = 0.0
		mood[s] += (1.0 - mood[s]) * dt * 0.8 + rng.randfn(0.0, 1.0) * Tuning.PRICE_MOOD * sqrt(dt * 1.6)
		mood[s] = clampf(mood[s], 0.75, 1.3)
	for b in bait:
		bait[b] += (float(Tuning.SHOP_BAIT[b]) - bait[b]) * (1.0 - exp(-Tuning.SHOP_REFILL * dt))
	var t: float = float(n) / TPD
	_orders(t)
	if n % Tuning.BOARD_EVERY == 0:
		_post()
		for i in stock.size():
			stall_changed.emit(i, view(i))


# ---------------------------------------------------------------------------
# COURS
# ---------------------------------------------------------------------------

func scarcity(s: String) -> float:
	var flow: float = supply[s] / Tuning.SUPPLY_MEMORY
	var ref: float = Tuning.SUPPLY_REF[s]
	return clampf(pow(ref / (flow + 0.12 * ref), Tuning.SCARCITY_EXP), Tuning.SCARCITY_RANGE[0], Tuning.SCARCITY_RANGE[1])


## Cours général d'une espèce, avant l'étal : rareté, tempête, humeur.
func going_rate(s: String) -> float:
	return float(Tuning.FISH_PRICE[s]) * scarcity(s) * (1.0 + Tuning.STORM_DEMAND * storm) * mood[s]


func _crates(i: int, s: String) -> float:
	var others := 0.0
	for o in species:
		if o != s:
			others += stock[i][o]
	return stock[i][s] + Tuning.CROSS_GLUT * others


func total(i: int) -> float:
	var kg := 0.0
	for s in species:
		kg += stock[i][s]
	return kg


func fill(i: int) -> float:
	return clampf(total(i) / float(Tuning.STALLS[i]["plafond"]), 0.0, 1.0)


## Ce qu'un passant voit de l'étal (pour l'affichage).
func view(i: int) -> Dictionary:
	var p := {}
	for s in species:
		p[s] = price(i, s)
	return {"part": fill(i), "kg": stock[i].duplicate(), "prix": p}


## Prix du prochain kilo bien frais que cet étal paierait.
func price(i: int, s: String) -> float:
	var def: Dictionary = Tuning.STALLS[i]
	var top: float = going_rate(s) * float(def["gouts"][s]) * (1.0 - float(def["marge"]))
	return top / (1.0 + _crates(i, s) / float(def["profondeur"]))


## Prix payé par un habitant pour le même poisson : c'est l'écart qui fait vivre l'étal.
func retail(i: int, s: String) -> float:
	return price(i, s) * (1.0 + Tuning.RETAIL_SPREAD) / (1.0 - float(Tuning.STALLS[i]["marge"]))


## Ce qu'il reste d'un prix pour un poisson de cette fraîcheur (0 : refusé).
static func fresh_factor(i: int, fresh: float) -> float:
	var def: Dictionary = Tuning.STALLS[i]
	if fresh < float(def["frais_min"]):
		return 0.0
	return 1.0 - float(def["frais_poids"]) * (1.0 - fresh)


func room(i: int) -> float:
	return maxf(0.0, float(Tuning.STALLS[i]["plafond"]) - total(i))


## Combien rapporterait la vente de `kg` : le prix baisse au fur et à mesure que la caisse se remplit.
func value(i: int, s: String, kg: float, fresh: float) -> float:
	var q: float = minf(kg, room(i))
	var depth: float = Tuning.STALLS[i]["profondeur"]
	var load_: float = depth + _crates(i, s)
	return price(i, s) * load_ * log((load_ + q) / load_) * fresh_factor(i, fresh) + _bonus(i, s, q, fresh)


## Prix du kilo suivant une fois `q` kg déjà vendus à cet étal (0 : il n'en prend plus).
func price_after(i: int, s: String, q: float, fresh: float) -> float:
	if q >= room(i):
		return 0.0
	var load_: float = float(Tuning.STALLS[i]["profondeur"]) + _crates(i, s)
	var p: float = price(i, s) * load_ / (load_ + q) * fresh_factor(i, fresh)
	for o in orders:
		if o["etal"] == i and o["espece"] == s and q < float(o["reste"]) and fresh >= 0.5:
			p += float(o["prime"])
	return p


func _bonus(i: int, s: String, kg: float, fresh: float) -> float:
	var sum := 0.0
	if fresh < 0.5:
		return 0.0
	for o in orders:
		if o["etal"] == i and o["espece"] == s:
			sum += minf(kg, float(o["reste"])) * float(o["prime"])
	return sum


## Vente réelle. Renvoie {kg, revenu, prime}.
func sell(i: int, s: String, kg: float, fresh: float) -> Dictionary:
	if fresh_factor(i, fresh) <= 0.0:
		return {"kg": 0.0, "revenu": 0.0, "prime": 0.0}
	var q: float = minf(kg, room(i))
	var bonus: float = _bonus(i, s, q, fresh)
	var revenue: float = value(i, s, q, fresh)
	stock[i][s] += q
	_arrivals[s] += q
	_day_kg[s] += q
	_day_rev[s] += revenue
	if bonus > 0.0:
		for o in orders.duplicate():
			if o["etal"] == i and o["espece"] == s:
				o["reste"] = maxf(0.0, float(o["reste"]) - q)
				if o["reste"] < 0.5:
					orders.erase(o)
					order_closed.emit(o, true)
	stall_changed.emit(i, view(i))
	var p: float = price(i, s)
	if i < Tuning.HUB_STALLS and not _crashed.has(s) and p < float(_morning[i][s]) * Tuning.CRASH_DROP:
		_crashed[s] = true
		crashed.emit(s, i, p)
	return {"kg": q, "revenu": revenue, "prime": bonus}


# ---------------------------------------------------------------------------
# ARDOISE PUBLIQUE ET COMMANDES
# ---------------------------------------------------------------------------

## Prix du moment ; c'est tout ce qu'un pêcheur peut lire, jamais les caisses des autres ni le stock du lac.
func quotes() -> Dictionary:
	var p: Array = []
	for i in stock.size():
		var row := {}
		for s in species:
			row[s] = price(i, s)
		p.append(row)
	return {"prix": p, "commandes": orders.duplicate(true), "t": float(now) / TPD}


func _post() -> void:
	board = quotes()
	board_posted.emit(board)


func _orders(t: float) -> void:
	for o in orders.duplicate():
		if t > float(o["fin"]):
			orders.erase(o)
			order_closed.emit(o, false)
	if t < next_order:
		return
	next_order = t + rng.randf_range(Tuning.ORDER_EVERY[0], Tuning.ORDER_EVERY[1])
	var s: String = species[rng.randi_range(0, species.size() - 1)]
	var i: int = rng.randi_range(0, Tuning.HUB_STALLS - 1)
	var kg: float = snappedf(rng.randf_range(Tuning.ORDER_KG[0], Tuning.ORDER_KG[1]), 5.0)
	var bonus: float = float(Tuning.FISH_PRICE[s]) * rng.randf_range(Tuning.ORDER_BONUS[0], Tuning.ORDER_BONUS[1])
	var days: float = rng.randf_range(Tuning.ORDER_DAYS[0], Tuning.ORDER_DAYS[1])
	if orders.size() >= Tuning.ORDER_MAX:
		return
	_order_id += 1
	var o := {"id": _order_id, "etal": i, "espece": s, "reste": kg, "kg": kg, "prime": snappedf(bonus, 0.05), "fin": t + days}
	orders.append(o)
	order_posted.emit(o)


# ---------------------------------------------------------------------------
# COMPTOIR
# ---------------------------------------------------------------------------

func bait_price(b: String) -> float:
	return float(Tuning.BAITS[b]["prix"]) * (1.0 + Tuning.SHOP_SCARCE * (1.0 - bait[b] / float(Tuning.SHOP_BAIT[b])))


## Prend jusqu'à `n` appâts dans le bac, sans dépasser `budget`. Renvoie {n, cout}.
func buy_bait(b: String, n: int, budget: float) -> Dictionary:
	var p: float = bait_price(b)
	var got: int = maxi(0, mini(n, mini(int(bait[b]), int(budget / p))))
	bait[b] -= got
	return {"n": got, "cout": got * p}


func meal_price() -> float:
	return Tuning.INN_PRICE + Tuning.INN_FISH * retail(2, "perche")


# ---------------------------------------------------------------------------
# JOURNÉE
# ---------------------------------------------------------------------------

func _open_morning() -> void:
	_crashed.clear()
	_morning = {}
	for i in stock.size():
		_morning[i] = {}
		for s in species:
			_morning[i][s] = price(i, s)
	morning.emit(range(stock.size()).map(func(i): return _morning[i].duplicate()))


## Clôt la journée et renvoie le résumé (cours moyen payé, kg vendus par espèce).
func close_day(day: int) -> Dictionary:
	var row := {"jour": day + 1, "prix": {}, "kg": {}, "affiche": {}}
	for s in species:
		var kg: float = _day_kg[s]
		row["kg"][s] = kg
		row["affiche"][s] = price(0, s)
		row["prix"][s] = _day_rev[s] / kg if kg > 0.0 else price(0, s)
		_day_kg[s] = 0.0
		_day_rev[s] = 0.0
	history.append(row)
	_open_morning()
	return row
