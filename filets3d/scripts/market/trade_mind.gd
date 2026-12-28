class_name TradeMind
extends RefCounted
## Décisions marchandes d'un pêcheur, par comparaison de gains en pièces : que viser, où vendre, quoi garder, qu'acheter.
##
## Ces fonctions ne reçoivent que l'ardoise publique (prix affichés, commandes) et la mémoire du pêcheur.
## Elles ne voient ni les caisses des étals, ni les prises des autres, ni l'état du lac.


## Lit une ardoise : retient les cours et en déduit quelles espèces valent la peine.
static func read_board(a: Angler, board: Dictionary) -> void:
	var sum := 0.0
	var now_price := {}
	for s in Tuning.FISH_PRICE:
		var best := 0.0
		for i in Tuning.HUB_STALLS:
			best = maxf(best, float(board["prix"][i][s]))
		a.price_mem[s] = lerpf(float(a.price_mem.get(s, best)), best, Tuning.MEMORY_PRICE)
		now_price[s] = best + _order_bonus(board, s) * 0.5
		sum += now_price[s]
	var mean: float = maxf(sum / now_price.size(), 0.01)
	for s in now_price:
		a.species_value[s] = float(now_price[s]) / mean
	# Où vivent d'habitude ces espèces : savoir commun de la vallée, pas l'état réel des coins
	a.zone_appeal.resize(Tuning.ZONES.size())
	for z in Tuning.ZONES.size():
		var worth := 0.0
		var parts := 0.0
		for s in Tuning.ZONES[z]["especes"]:
			var share: float = Tuning.ZONES[z]["especes"][s]
			worth += share * float(a.species_value[s])
			parts += share
		a.zone_appeal[z] = worth / parts - 1.0


static func _order_bonus(board: Dictionary, s: String) -> float:
	var best := 0.0
	for o in board["commandes"]:
		if o["espece"] == s:
			best = maxf(best, float(o["prime"]))
	return best


## Attrait d'un appât dans un coin, selon ce que valent les poissons qu'il attire.
static func bait_pull(a: Angler, zone: int, bait: String) -> float:
	if a.species_value.is_empty():
		return 0.0
	var worth := 0.0
	var parts := 0.0
	for s in Tuning.ZONES[zone]["especes"]:
		var share: float = Tuning.ZONES[zone]["especes"][s]
		worth += share * float(a.species_value[s]) * float(Tuning.SPECIES[s]["appats"][bait])
		parts += share
	return worth / parts


## Fraîcheur qu'aura le poisson demain à la même heure (il connaît la saison et sa caisse).
static func fresh_tomorrow(a: Angler, fresh: float, air: float) -> float:
	return fresh * exp(-decay_rate(a, air))


static func decay_rate(a: Angler, air: float) -> float:
	return Tuning.FRESH_DECAY * pow(2.0, (air - 12.0) / 10.0) * (Tuning.ICE_DECAY if a.gear.has("glaciere") else 1.0)


## Prix en dessous duquel il préfère garder ce poisson pour demain.
static func reserve(a: Angler, s: String, need: float, air: float) -> float:
	var fresh: float = a.hold[s][1]
	var later: float = fresh_tomorrow(a, fresh, air)
	if later < 0.3:
		return 0.0
	var full: float = clampf(a.hold_kg() / Tuning.HOLD_CAP, 0.0, 1.0)
	return float(a.price_mem.get(s, Tuning.FISH_PRICE[s])) * (1.0 - 0.75 * (1.0 - later)) \
		* maxf(0.0, Tuning.HOLD_PATIENCE - Tuning.HOLD_NEED * need - Tuning.HOLD_CROWDED * full)


## Estimation d'une vente d'après un prix affiché : il sait qu'une grosse vente fait baisser le prix.
static func _guess(price: float, kg: float, stall: int, fresh: float) -> float:
	var depth: float = Tuning.STALLS[stall]["profondeur"]
	var q: float = minf(kg, float(Tuning.STALLS[stall]["plafond"]) * 0.7)
	return price * depth * 1.4 * log(1.0 + q / (depth * 1.4)) * MarketSystem.fresh_factor(stall, fresh)


static func supplies_wanted(a: Angler) -> float:
	var lack: float = clampf(1.0 - float(a.bait_total()) / 14.0, 0.0, 1.0)
	var worn: float = clampf((0.60 - a.line) / 0.35, 0.0, 1.0)
	return maxf(lack, worn)


## OÙ VENDRE : la Halle (meilleurs prix, matériel, mais loin), l'étal du village, ou garder pour demain.
## `coming` : poisson qu'il espère encore prendre (espèce indifférente), quand il prévoit sa journée le matin.
static func outlet(a: Angler, board: Dictionary, need: float, air: float, dist: float, hub_possible: bool, rng: RandomNumberGenerator, coming: float = 0.0) -> Dictionary:
	var hub := 0.0
	var home := 0.0
	var keep := 0.0
	var lots: Dictionary = a.hold.duplicate(true)
	if coming > 0.0:
		var c: Array = lots.get("perche", [0.0, 1.0])
		lots["perche"] = [float(c[0]) + coming, 0.95]
	for s in lots:
		var kg: float = lots[s][0]
		var fresh: float = lots[s][1]
		var best := 0.0
		for i in Tuning.HUB_STALLS:
			var v: float = _guess(float(board["prix"][i][s]), kg, i, fresh)
			for o in board["commandes"]:
				if o["etal"] == i and o["espece"] == s and fresh >= 0.5:
					v += minf(kg, float(o["reste"])) * float(o["prime"])
			best = maxf(best, v)
		hub += best
		home += _guess(float(board["prix"][Tuning.VILLAGE_STALL + a.village][s]), kg, Tuning.VILLAGE_STALL + a.village, fresh)
		if a.hold.has(s):
			keep += kg * reserve(a, s, need, air)
	hub += Tuning.HUB_SUPPLY * supplies_wanted(a) - Tuning.HUB_COST - Tuning.HUB_DIST * dist + rng.randfn(0.0, 1.0) * Tuning.HUB_NOISE
	if hub_possible and hub > home and hub > keep and hub > 0.0:
		var why := "les prix y sont meilleurs" if home > 0.0 else "besoin de ravitaillement"
		if supplies_wanted(a) > 0.7:
			why = "le matériel manque"
		return {"lieu": "halle", "raison": why}
	if keep > home and a.hold_kg() > 0.0:
		return {"lieu": "garder", "raison": "les cours sont bas, mieux vaut attendre"}
	return {"lieu": "village" if a.hold_kg() > 0.0 else "", "raison": "l'étal du village suffit"}


## Sur place : quels étals visiter, le plus rentable d'abord. `quotes` est l'ardoise du moment.
static func plan_stops(a: Angler, quotes: Dictionary, money: float, need: float) -> Array:
	var gain: Array = []
	for i in Tuning.HUB_STALLS:
		var v := 0.0
		for s in a.hold:
			var p: float = float(quotes["prix"][i][s])
			var lot: float = _guess(p, a.hold[s][0], i, a.hold[s][1])
			for o in quotes["commandes"]:
				if o["etal"] == i and o["espece"] == s and float(a.hold[s][1]) >= 0.5:
					lot += minf(float(a.hold[s][0]), float(o["reste"])) * float(o["prime"])
			v += lot
		gain.append([v, i])
	gain.sort_custom(func(x, y): return x[0] > y[0] or (x[0] == y[0] and x[1] < y[1]))
	var out: Array = []
	if a.hold_kg() > 0.5:
		out.append(gain[0][1])
		# Un deuxième étal vaut le détour s'il paie bien mieux une partie du lot
		if _split_gain(a, quotes, gain[0][1], gain[1][1]) > Tuning.SECOND_STALL:
			out.append(gain[1][1])
	out.append(Tuning.SHOP)
	if a.stamina < Tuning.INN_BELOW - 0.12 * need and maxf(money, 0.0) * 0.2 + float(gain[0][0]) > Tuning.INN_PRICE * 4.0:
		out.append(Tuning.INN)
	return out


static func _split_gain(a: Angler, quotes: Dictionary, first: int, second: int) -> float:
	var g := 0.0
	for s in a.hold:
		var fresh: float = a.hold[s][1]
		var p1: float = float(quotes["prix"][first][s]) * MarketSystem.fresh_factor(first, fresh)
		var p2: float = float(quotes["prix"][second][s]) * MarketSystem.fresh_factor(second, fresh)
		g += maxf(p2 - p1, 0.12 * minf(p1, p2) * float(a.hold[s][0]) / 80.0) * float(a.hold[s][0])
	return g


## COMBIEN VENDRE ici : il lâche son poisson par paniers et s'arrête quand le prix passe sous ce qu'il espère demain,
## ou sous ce que paierait l'étal suivant.
static func how_much(a: Angler, s: String, need: float, air: float, next_price: float, price_after: Callable) -> float:
	var kg: float = a.hold[s][0]
	var floor_: float = maxf(reserve(a, s, need, air), next_price)
	var q := 0.0
	while q < kg:
		if float(price_after.call(q)) < floor_:
			break
		q = minf(kg, q + Tuning.STALL_STEP)
	return q


## Ce qu'il peut dépenser aujourd'hui.
static func budget(a: Angler, money: float) -> float:
	var b: float = Tuning.DEBT_BUDGET + Tuning.BUDGET_SALES * a.sales_today
	if money > 0.0:
		b = maxf(b, money * 0.35)
	return maxf(0.0, b - a.spent_today)


## Améliorations : une seule à la fois, celle qui répond à ce qu'il vit.
static func upgrade(a: Angler, money: float) -> String:
	var best := ""
	var score := 0.0
	for g in Tuning.GEAR:
		if a.gear.has(g) or money < float(Tuning.GEAR[g]["prix"]) * Tuning.INVEST_MARGIN:
			continue
		var u := 0.0
		match g:
			"tresse":
				u = 0.5 + 0.8 * (1.0 - a.line) + 0.2 * (1.0 - a.skill)
			"glaciere":
				u = 0.35 + 0.6 * clampf(a.hold_kg() / 60.0, 0.0, 1.0) + 0.3 * a.patience
			"rames":
				u = 0.45 + 0.4 * (1.0 - a.stamina)
		if u > score:
			score = u
			best = g
	return best


## Le permis de la Grande Fosse se justifie si la truite se vend bien et qu'il ne craint pas le large.
static func wants_permit(a: Angler, day: int, money: float, spend: float) -> bool:
	if a.permit_until - day > 1 or spend < Tuning.PERMIT_PRICE:
		return false
	var trout: float = float(a.species_value.get("truite", 1.3)) - 1.0
	return trout * 1.4 + 0.5 * a.boldness + (0.2 if money > 400.0 else 0.0) > 0.62


static func market_text(a: Angler, board: Dictionary) -> String:
	var parts: Array[String] = []
	for s in Tuning.FISH_PRICE:
		var best := 0
		for i in Tuning.HUB_STALLS:
			if float(board["prix"][i][s]) > float(board["prix"][best][s]):
				best = i
		parts.append("%s %.2f (%s)" % [s, float(board["prix"][best][s]), Tuning.STALLS[best]["nom"]])
	var txt := "Cours affichés à la Halle, en pièces/kg : %s." % ", ".join(parts)
	for o in board["commandes"]:
		txt += " Commande : %d kg de %s, prime de %.2f/kg (%s)." % [int(o["reste"]), o["espece"], float(o["prime"]), Tuning.STALLS[o["etal"]]["nom"]]
	if a.hold_kg() > 0.5:
		txt += " Dans ton vivier : %s." % a.hold_text()
	return txt
