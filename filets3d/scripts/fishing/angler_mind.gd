class_name AnglerMind
extends RefCounted
## Décisions tactiques d'un pêcheur, par score d'utilité : quand sortir, où aller, quel appât, quand se reposer.
##
## Information imparfaite garantie par construction : ces fonctions ne reçoivent JAMAIS le lac. Elles ne voient
## que `seen` (le temps qu'il fait, les barques à portée de vue, l'agitation autour de soi) et la mémoire de
## l'Angler. La carte des coins (nom, profondeur, distance) est un savoir commun de la vallée.
## Combien prendre et quoi annoncer reste la décision du « cerveau » (LLM ou règles fixes, voir brain.gd).


static func condition(seen: Dictionary) -> String:
	if float(seen["trouble"]) > 0.40:
		return "trouble"
	if float(seen["vague"]) > 0.38:
		return "agite"
	if float(seen["lumiere"]) < 0.35:
		return "sombre"
	return "calme"


static func _noise(rng: RandomNumberGenerator) -> float:
	return rng.randfn(0.0, 1.0) * Tuning.U_NOISE


## QUAND : à minuit, sortir ou se reposer aujourd'hui, et à quelle heure partir.
static func plan_day(a: Angler, seen: Dictionary, need: float, rng: RandomNumberGenerator) -> Dictionary:
	var storm: float = clampf(float(seen["pluie"]) * 0.5 + maxf(0.0, float(seen["vent"]) - 8.0) / 8.0, 0.0, 1.0)
	var worn: float = clampf((Tuning.LINE_MIN + 0.25 - a.line) / 0.25, 0.0, 1.0)
	var no_bait: float = 1.0 if a.bait_total() == 0 else 0.0
	var tired: float = Tuning.REST_FATIGUE * pow(1.0 - a.stamina, 1.4)
	var gear: float = Tuning.REST_GEAR * worn + 0.8 * no_bait
	var sky: float = Tuning.REST_WEATHER * storm * (1.2 - a.boldness)
	var rest: float = tired + gear + sky + _noise(rng)
	var fish: float = Tuning.FISH_BASE + Tuning.FISH_NEED * need + 0.25 * (a.lake_belief - 0.5) + _noise(rng)
	fish -= Tuning.HOLD_LAZY * a.hold_kg() / Tuning.HOLD_CAP
	if a.line < Tuning.LINE_MIN or a.bait_total() == 0 or rest > fish:
		var why := "fatigué, il reprend des forces"
		if a.bait_total() == 0:
			why = "plus d'appâts, il déterre des vers"
		elif gear >= tired and gear >= sky:
			why = "il répare sa ligne"
		elif sky > tired:
			why = "le temps est trop mauvais"
		elif a.hold_kg() > 90.0:
			why = "son vivier est plein, il veut d'abord vendre"
		return {"repos": true, "depart": a.habit, "raison": why}
	# L'aube est réputée bonne ; un baromètre qui chute invite à partir tôt, un orage à attendre
	var best := -1e9
	var pick: float = a.habit
	var falling: float = clampf(-float(seen["tendance"]) / 5.0, 0.0, 1.0)
	for i in 8:
		var t: float = lerpf(Tuning.DEPART_WINDOW[0], 0.42, float(i) / 7.0)
		var u: float = 0.55 * exp(-pow((t - 0.21) / 0.07, 2.0)) - 1.6 * absf(t - a.habit)
		u += falling * (0.42 - t) * 2.0 + storm * (t - 0.17) * 2.5 + _noise(rng)
		if u > best:
			best = u
			pick = t
	var why2 := "à son heure"
	if falling > 0.3:
		why2 = "avant que le temps se gâte"
	elif storm > 0.4:
		why2 = "après l'accalmie"
	elif pick < 0.24:
		why2 = "à l'aube, quand ça mord"
	return {"repos": false, "depart": pick, "raison": why2}


## Au moment de partir : y aller (0), attendre une éclaircie (1), ou renoncer pour aujourd'hui (2).
static func leave_check(a: Angler, seen: Dictionary, frac: float, need: float) -> int:
	var limit: float = Tuning.SAFE_WIND * (0.8 + 0.6 * a.boldness + 0.25 * need)
	var bad: bool = float(seen["vent"]) > limit or (str(seen["etat"]) == "orage" and a.boldness + 0.3 * need < 0.95)
	if not bad:
		return 0
	return 1 if frac < float(Tuning.DEPART_WINDOW[1]) - 0.01 else 2


## OÙ : le meilleur coin d'après ses souvenirs, la distance, les barques aperçues et l'envie d'explorer.
static func choose_zone(a: Angler, seen: Dictionary, from: Vector3, rng: RandomNumberGenerator, exclude: int = -1) -> Dictionary:
	var best := -1e9
	var pick := 0
	var why := ""
	for z in Tuning.ZONES.size():
		if z == exclude or not a.may_fish(z, int(seen.get("jour", 0))):
			continue
		var conf: float = a.zone_conf[z]
		var expected: float = lerpf(Tuning.PRIOR_ZONE * a.lake_belief, a.zone_rate[z], conf)
		var dist: float = from.distance_to(LakeEcology.zone_center(z))
		var boats: int = int((seen["barques"] as Dictionary).get(z, 0))
		var u: float = Tuning.U_CATCH * expected + Tuning.U_EXPLORE * a.curiosity * (1.0 - conf)
		u -= Tuning.U_TRAVEL * dist + Tuning.U_CROWD * boats
		if float(Tuning.ZONES[z]["prof"]) > 6.0:
			u -= Tuning.U_WAVES * float(seen["vague"]) * (1.3 - a.boldness)
		if a.left_zones.has(z):
			u -= Tuning.U_JUST_LEFT
		var worth: float = a.zone_appeal[z] if z < a.zone_appeal.size() else 0.0
		u += Tuning.U_PRICE * worth
		u += _noise(rng)
		if u > best:
			best = u
			pick = z
			why = "le poisson d'ici se vend bien" if worth > 0.12 else "bon souvenir de l'endroit" if conf > 0.35 and a.zone_rate[z] > 0.8 else ("il n'y est pas allé depuis longtemps" if conf < 0.2 else "le moins mauvais choix")
	return {"zone": pick, "u": best, "raison": why}


## QUEL APPÂT : savoir populaire corrigé par sa propre expérience, et par ce qu'il lui reste.
static func choose_bait(a: Angler, seen: Dictionary, zone: int, rng: RandomNumberGenerator, avoid: String = "") -> String:
	var cond := condition(seen)
	var best := -1e9
	var pick := ""
	for b in Tuning.BAITS:
		var left: int = int(a.baits.get(b, 0))
		if left <= 0:
			continue
		var u: float = lerpf(0.7, float(Tuning.BAIT_LORE[cond][b]), 0.4 + 0.6 * a.skill)
		var mem: Array = a.bait_memory.get(cond + "|" + b, [0.0, 0.0])
		var tries: float = mem[1]
		u = lerpf(u, float(mem[0]) / maxf(tries, 1.0) * 1.4, tries / (tries + 8.0))
		if float(Tuning.ZONES[zone]["prof"]) > 6.0 and b in ["vairon", "cuiller"]:
			u += Tuning.LURE_DEPTH_BONUS
		if left <= 1:
			u -= 0.08
		u += Tuning.U_BAIT_PRICE * TradeMind.bait_pull(a, zone, b)
		if b == avoid:
			u -= 0.35
		u += _noise(rng)
		if u > best:
			best = u
			pick = b
	return pick


static func learn_bait(a: Angler, seen: Dictionary, bit: bool) -> void:
	var k := condition(seen) + "|" + a.bait
	var mem: Array = a.bait_memory.get(k, [0.0, 0.0])
	a.bait_memory[k] = [float(mem[0]) + (1.0 if bit else 0.0), float(mem[1]) + 1.0]


## Rendement ressenti ici (1 = normal) : touches rapportées au temps de ligne, tempéré par ce qu'il espérait.
static func felt_rate(a: Angler) -> float:
	return (float(a.zone_hits) + 0.9) / (a.zone_effort * Tuning.REF_RATE + 1.2)


## Entre deux lancers : continuer, changer d'appât, viser ailleurs, lever l'ancre, souffler ou rentrer.
static func next_move(a: Angler, seen: Dictionary, need: float, rng: RandomNumberGenerator) -> Dictionary:
	if a.landed >= a.wanted - 0.5:
		return {"acte": "rentrer", "raison": "il a ce qu'il voulait"}
	if a.bait_total() == 0:
		return {"acte": "rentrer", "raison": "plus d'appâts"}
	if a.line < Tuning.LINE_MIN:
		return {"acte": "rentrer", "raison": "ligne hors d'usage"}
	if leave_check(a, seen, 0.99, need) != 0:
		return {"acte": "rentrer", "raison": "le gros temps arrive"}
	if a.stamina < Tuning.STAMINA_LOW:
		if a.stamina < 0.08 or int(a.counts["pauses"]) >= 2 or need < 0.35:
			return {"acte": "rentrer", "raison": "épuisé"}
		return {"acte": "repos", "raison": "il souffle un peu"}
	if a.dry < Tuning.DRY_CASTS + int(round(a.patience * 2.0)):
		if a.spot_casts >= 3 and rng.randf() < 0.35 + 0.5 * a.skill:
			return {"acte": "decaler", "raison": "il laisse reposer ce poste"}
		return {"acte": "lancer", "raison": ""}
	# Ça ne mord plus : comparer les solutions
	var here: float = felt_rate(a) + _noise(rng)
	var other: Dictionary = choose_zone(a, seen, a.pos, rng, a.zone)
	var move: float = float(other["u"]) - Tuning.MOVE_COST - 0.25 * a.patience
	var swap: float = here + 0.16 * a.skill + (0.10 if a.baits.size() > 1 else -1.0) - Tuning.U_SWAP_FADE * a.swaps
	var quit_u: float = 0.42 - 0.35 * need + 0.05 * a.dry - 0.5 * a.lake_belief
	if move > swap and move > quit_u:
		return {"acte": "changer", "zone": other["zone"], "raison": "ça ne mord plus ici"}
	if quit_u > swap:
		return {"acte": "rentrer", "raison": "découragé, le lac ne donne rien"}
	return {"acte": "appat", "raison": "il essaie autre chose"}


## En quittant un coin : retenir ce qu'il a donné.
static func remember_zone(a: Angler) -> void:
	if a.zone < 0 or a.zone_effort < 0.004:
		return
	var weight: float = Tuning.LEARN_ZONE * clampf(a.zone_effort / 0.05, 0.3, 1.5)
	var obs: float = clampf(felt_rate(a), 0.0, 1.8)
	a.zone_rate[a.zone] = lerpf(a.zone_rate[a.zone], obs, clampf(weight, 0.0, 0.85))
	a.zone_conf[a.zone] = clampf(a.zone_conf[a.zone] + weight, 0.0, 0.95)


## Au retour : réviser son idée de l'état du lac, uniquement d'après ses touches du jour.
static func remember_lake(a: Angler) -> void:
	if a.trip_effort < 0.008:
		return
	var rate: float = (float(a.trip_hits) + 0.5) / (a.trip_effort * Tuning.REF_RATE + 0.5)
	var obs: float = clampf(pow(rate, 1.0 / Tuning.DENSITY_EXP), 0.01, 1.05)
	a.lake_belief = lerpf(a.lake_belief, obs, Tuning.LEARN_LAKE * clampf(a.trip_effort / 0.06, 0.4, 1.4))


static func forget(a: Angler) -> void:
	for z in a.zone_conf.size():
		a.zone_conf[z] *= Tuning.FORGET
