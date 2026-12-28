class_name FishingSystem
extends RefCounted
## Pêche réaliste, sans affichage : avance par pas fixes et fait vivre les sorties.
##
##   à quai → ponton → rame → observe → arme → lance → attend → approche → touche → combat → prise / raté / casse
##
## Tout changement d'état est annoncé par un signal ; la 3D et les sons ne font qu'écouter.
## Le hasard a son propre tirage : il ne perturbe ni celui du conseil ni celui de la météo.

signal angler_state(id: int, from: int, to: int, info: Dictionary)
signal tension_changed(id: int, tension: float, distance: float)
signal nibble(id: int, strength: float)
signal bait_stolen(id: int)
signal fish_spooked(zone: int, pos: Vector3, strength: float)
signal decided(id: int, act: String, why: String)
signal attempt(row: Dictionary)                       ## fin d'un lancer (journal peche.csv)
signal trip_ended(id: int, report: Dictionary)

const St := Angler.St
const TPD := Tuning.TICKS_PER_DAY

var weather: WeatherSystem
var eco: LakeEcology
var anglers: Array[Angler] = []
var needs: PackedFloat32Array = PackedFloat32Array()   ## 0..1, pression financière (donnée par la simulation)
var spook := PackedFloat32Array()                      ## agitation par zone, 0..1
var rng := RandomNumberGenerator.new()
var now: int = 0
var trade: TradeSystem                                 ## volet marchand (null : vente immédiate au retour, comme avant)


func setup(seed_: int, w: WeatherSystem, e: LakeEcology, fishers: Array[Fisher]) -> void:
	rng.seed = hash("peche|%d" % seed_)
	weather = w
	eco = e
	weather.lightning.connect(_on_lightning)
	spook.resize(eco.n_zones)
	for f in fishers:
		var a := Angler.new()
		a.id = f.id
		a.nom = f.nom
		a.village = f.village_index
		var old_family: bool = f.profile == "prudent"
		a.skill = clampf(rng.randfn(0.62 if old_family else 0.48, 0.13), 0.15, 0.95)
		a.patience = clampf(rng.randfn(0.60 if old_family else 0.40, 0.18), 0.0, 1.0)
		a.boldness = clampf(rng.randfn(0.35 if old_family else 0.62, 0.16), 0.0, 1.0)
		a.curiosity = clampf(rng.randfn(0.45, 0.2), 0.05, 1.0)
		a.habit = clampf(f.departure, Tuning.DEPART_WINDOW[0], 0.42)
		a.lake_belief = clampf(eco.ratio() * rng.randf_range(0.88, 1.12), 0.02, 1.05)
		a.pos = dock(a.village)
		for z in eco.n_zones:
			a.zone_rate.append(Tuning.PRIOR_ZONE)
			a.zone_conf.append(0.0)
		# Chacun connaît un peu le coin devant chez lui
		a.zone_conf[a.village * 2] = 0.3
		a.zone_rate[a.village * 2] = 0.9
		for b in Tuning.BAITS:
			a.baits[b] = int(Tuning.BAITS[b]["visee"])
		a.line = rng.randf_range(0.8, 1.0)
		anglers.append(a)
		needs.append(0.5)


static func dock(village: int) -> Vector3:
	return Geo.ring(Geo.VILLAGE_ANGLES[village], 0.78)


# ---------------------------------------------------------------------------
# HORLOGE
# ---------------------------------------------------------------------------

## Avance d'un pas. `n` est le numéro du pas depuis le début de la partie.
func tick(n: int) -> void:
	now = n
	if n % Tuning.WEATHER_EVERY == 0:
		weather.step(float(Tuning.WEATHER_EVERY) / TPD, float(n) / TPD)
	if n % Tuning.ECOLOGY_EVERY == 0:
		var dt: float = float(Tuning.ECOLOGY_EVERY) / TPD
		eco.advance(dt)
		var calm: float = exp(-Tuning.SPOOK_DECAY * dt)
		for z in spook.size():
			spook[z] *= calm
	for a in anglers:
		if a.out:
			_tick_angler(a)
	if trade != null:
		trade.tick(n)


func _day_frac() -> float:
	return float(now % TPD) / TPD


func _ticks(days: float) -> int:
	return maxi(1, int(round(days * TPD)))


func enter(a: Angler, st: int, days: float, extra: Dictionary = {}) -> void:
	var from: int = a.state
	a.state = st
	a.since = now
	a.until = now + _ticks(days)
	var info := {"duree": days, "pos": a.pos, "zone": a.zone, "appat": a.bait, "flotteur": a.hook,
		"precision": a.accuracy, "energie": a.stamina, "ligne": a.line, "vivier": a.hold_kg()}
	info.merge(extra, true)
	angler_state.emit(a.id, from, st, info)


# ---------------------------------------------------------------------------
# PERCEPTION : ce que voit un pêcheur depuis sa barque (ou depuis le quai)
# ---------------------------------------------------------------------------

func sense(a: Angler) -> Dictionary:
	var seen := weather.snapshot()
	var reach: float = Tuning.SIGHT * (1.0 - 0.5 * weather.mist - 0.3 * weather.rain)
	var boats := {}
	for o in anglers:
		if o != a and o.out and o.zone >= 0 and o.pos.distance_to(a.pos) < reach:
			boats[o.zone] = int(boats.get(o.zone, 0)) + 1
	seen["barques"] = boats
	seen["jour"] = now / TPD
	return seen


func out_count() -> int:
	var n := 0
	for a in anglers:
		if a.out:
			n += 1
	return n


# ---------------------------------------------------------------------------
# JOURNÉE
# ---------------------------------------------------------------------------

## À minuit : chacun décide s'il sort et quand. Renvoie true s'il se repose.
func plan_day(id: int, day: int, need: float) -> bool:
	var a := anglers[id]
	needs[id] = need
	var plan := AnglerMind.plan_day(a, sense(a), need, rng)
	a.depart_at = plan["depart"]
	a.plan_why = plan["raison"]
	if plan["repos"]:
		_rest_day(a, day, plan["raison"])
		return true
	return false


func _rest_day(a: Angler, day: int, why: String) -> void:
	a.resting_day = day
	a.plan_why = why
	decided.emit(a.id, "repos", why)
	if trade != null:
		trade.plan_errand(a)


## 0 : il part · 1 : il attend une éclaircie · 2 : il renonce aujourd'hui
func ready_to_leave(id: int, day: int) -> int:
	var a := anglers[id]
	var r := AnglerMind.leave_check(a, sense(a), _day_frac(), needs[id])
	if r == 2:
		_rest_day(a, day, "le gros temps le garde à quai")
	return r


## Reste à terre alors qu'il pouvait sortir (sa décision est de ne rien prendre).
func stay_home(id: int, day: int) -> void:
	anglers[id].resting_day = day
	if trade != null:
		trade.plan_errand(anglers[id])


## Sortie pour le marché seulement, sans pêcher.
func begin_errand(a: Angler) -> void:
	_start_trip(a, 0.0)


func depart(id: int, wanted: float) -> void:
	var a := anglers[id]
	a.errand = false
	a.errand_at = -1
	if trade != null:
		wanted = minf(wanted, Tuning.HOLD_CAP - a.hold_kg())
		trade.plan_trip(a, wanted)
	_start_trip(a, wanted)
	var c := AnglerMind.choose_zone(a, sense(a), a.pos, rng)
	_aim_zone(a, c["zone"])
	decided.emit(a.id, "partir", str(c["raison"]))
	enter(a, St.WALK_OUT, Tuning.T_WALK, {"cible": a.pos})


func _start_trip(a: Angler, wanted: float) -> void:
	a.out = true
	a.wanted = wanted
	a.landed = 0.0
	a.kept_log = {}
	a.left_zones = {}
	a.counts = {"lancers": 0, "touches": 0, "prises": 0, "rates": 0, "casses": 0, "vols": 0, "fuites": 0, "pauses": 0, "zones": 0}
	a.trip_effort = 0.0
	a.trip_hits = 0
	a.heading_home = ""
	a.dry = 0
	a.pos = dock(a.village)
	a.zone = -1
	var day0: int = now - now % TPD
	a.trip_end_by = mini(now + _ticks(Tuning.TRIP_MAX), day0 + _ticks(Tuning.TRIP_LATEST))
	if trade != null:
		a.trip_end_by = mini(now + _ticks(Tuning.TRIP_MAX_MARKET), day0 + _ticks(Tuning.TRIP_LATEST_MARKET))


## Choisit une place libre dans la zone.
func _aim_zone(a: Angler, z: int) -> void:
	a.goal_zone = z
	var c := LakeEcology.zone_center(z)
	var rad: float = Tuning.ZONES[z]["rayon"]
	for k in 10:
		var ang: float = rng.randf() * TAU
		a.goal = c + Vector3(cos(ang), 0, sin(ang)) * sqrt(rng.randf()) * rad
		var free: bool = Geo.ell_d(a.goal.x, a.goal.z) < 0.76
		for o in anglers:
			if o != a and o.out and (o.goal.distance_to(a.goal) < 4.0 or o.pos.distance_to(a.goal) < 4.0):
				free = false
		if free:
			return


func row_days(a: Angler, from: Vector3, to: Vector3) -> float:
	var speed: float = Tuning.ROW_SPEED if trade == null else Tuning.ROW_SPEED_MARKET
	return maxf(0.004, from.distance_to(to) / (speed * (Tuning.OARS_SPEED if a.gear.has("rames") else 1.0)))


## Fin de sortie forcée si la nuit tombe (ne devrait jamais servir).
func close_day() -> void:
	for a in anglers:
		if a.out:
			finish(a)
		var rested: bool = a.resting_day >= 0 and a.resting_day * TPD < now and a.resting_day * TPD >= now - TPD
		a.stamina = clampf(a.stamina + (1.0 if rested else Tuning.STAMINA_NIGHT), 0.0, 1.0)
		if rested:
			a.baits["ver"] = int(a.baits["ver"]) + Tuning.DIG_WORMS
		a.line = minf(1.0, a.line + Tuning.LINE_MEND * (3.0 if rested else 1.0))
		AnglerMind.forget(a)
	if trade != null:
		trade.close_day()


## Achats du soir : appâts et ligne, dans la limite de sa bourse. Renvoie la dépense en pièces.
func restock(id: int, money: float) -> float:
	var a := anglers[id]
	var budget: float = Tuning.DEBT_BUDGET if money < 0.0 else Tuning.DEBT_BUDGET + money * 0.15
	var spent := 0.0
	if a.line < 0.55:
		var fix: float = minf(1.0 - a.line, budget / Tuning.LINE_PRICE)
		a.line += fix
		spent += fix * Tuning.LINE_PRICE
	for b in Tuning.BAITS:
		var def: Dictionary = Tuning.BAITS[b]
		var want: int = maxi(0, int(def["visee"]) - int(a.baits[b]))
		var can: int = mini(want, int((budget - spent) / float(def["prix"])))
		if can > 0:
			a.baits[b] = int(a.baits[b]) + can
			spent += can * float(def["prix"])
	return spent


## Une sécheresse se voit : l'eau baisse, chacun revoit son estimation (à sa façon).
func on_drought() -> void:
	for a in anglers:
		a.lake_belief *= rng.randf_range(0.42, 0.68)


# ---------------------------------------------------------------------------
# MACHINE À ÉTATS
# ---------------------------------------------------------------------------

func _tick_angler(a: Angler) -> void:
	if a.state == St.WAIT:
		_tick_wait(a)
		return
	if a.state == St.FIGHT:
		_tick_fight(a)
		return
	if a.state in [St.ROW_OUT, St.RELOCATE, St.ROW_BACK, St.ROW_MARKET]:
		a.stamina = maxf(0.0, a.stamina - Tuning.STAMINA_ROW / TPD)
	elif a.state == St.APPROACH and rng.randf() < 0.22:
		nibble.emit(a.id, rng.randf_range(0.3, 0.9))
	if now < a.until:
		return
	match a.state:
		St.WALK_OUT:
			_row(a, St.ROW_MARKET if a.errand else St.ROW_OUT)
		St.ROW_OUT, St.RELOCATE:
			a.pos = a.goal
			a.zone = a.goal_zone
			a.zone_effort = 0.0
			a.zone_hits = 0
			a.swaps = 0
			a.counts["zones"] += 1
			a.dry = 0
			_new_spot(a)
			_disturb(a.zone, Tuning.SPOOK_BOAT, a.pos)
			a.bait = AnglerMind.choose_bait(a, sense(a), a.zone, rng)
			enter(a, St.IDLE, Tuning.T_ASSESS)
		St.IDLE:
			_decide(a)
		St.WINDUP:
			_cast(a)
		St.CAST:
			_disturb(a.zone, Tuning.SPOOK_CAST + Tuning.SPOOK_BAD_CAST * pow(1.0 - a.accuracy, 1.5), a.hook)
			_wait(a, rng.randf_range(Tuning.T_WAIT_MIN, Tuning.T_WAIT_MAX) * (0.75 + 0.5 * a.patience))
		St.APPROACH:
			_fish_decides(a)
		St.BITE:
			if a.reaction_ok:
				_start_fight(a)
			else:
				_miss(a, "ferrage trop tardif", rng.randf() < 0.6)
		St.LAND, St.MISS, St.SNAP:
			enter(a, St.IDLE, Tuning.T_ASSESS)
		St.REST:
			a.stamina = minf(1.0, a.stamina + Tuning.STAMINA_REST)
			enter(a, St.IDLE, Tuning.T_ASSESS)
		St.ROW_BACK:
			a.pos = dock(a.village)
			if trade == null or not trade.at_home(a):
				finish(a)
		_:
			trade.step(a)


func _row(a: Angler, st: int) -> void:
	enter(a, st, row_days(a, a.pos, a.goal), {"cible": a.goal, "zone_visee": a.goal_zone})


## Reste-t-il le temps de faire ceci (`days`, en finissant à `from`) puis de rentrer avant le conseil ?
func _has_time(a: Angler, days: float, from: Vector3) -> bool:
	var back: float = trade.hub_days(a, from) if a.hub_plan else row_days(a, from, dock(a.village))
	return now + _ticks(days) + _ticks(back) + 24 < a.trip_end_by


func _must_go(a: Angler) -> bool:
	return not _has_time(a, 0.0, a.pos)


func _go_home(a: Angler, why: String) -> void:
	AnglerMind.remember_zone(a)
	a.heading_home = why
	a.zone = a.zone if trade == null else -1
	if trade != null and trade.after_fishing(a):
		return
	a.goal = dock(a.village)
	decided.emit(a.id, "rentrer", why)
	_row(a, St.ROW_BACK)


func finish(a: Angler) -> void:
	AnglerMind.remember_lake(a)
	a.out = false
	a.zone = -1
	var report := a.counts.duplicate()
	report.merge({"kg": a.landed, "voulu": a.wanted, "raison": a.heading_home, "especes": a.kept_log.duplicate(), "duree": 0.0})
	enter(a, St.DOCKED, 0.0, {"kg": a.landed})
	trip_ended.emit(a.id, report)


func _decide(a: Angler) -> void:
	if _must_go(a):
		_go_home(a, "l'heure tourne")
		return
	var seen := sense(a)
	var m := AnglerMind.next_move(a, seen, needs[a.id], rng)
	match m["acte"]:
		"rentrer":
			_go_home(a, m["raison"])
			return
		"repos":
			if not _has_time(a, Tuning.T_REST, a.pos):
				_go_home(a, "épuisé")
				return
			a.counts["pauses"] += 1
			decided.emit(a.id, "pause", m["raison"])
			enter(a, St.REST, Tuning.T_REST)
			return
		"changer":
			AnglerMind.remember_zone(a)
			a.left_zones[a.zone] = true
			_aim_zone(a, m["zone"])
			if not _has_time(a, row_days(a, a.pos, a.goal) + Tuning.T_WAIT_MAX, a.goal):
				_go_home(a, "l'heure tourne")
				return
			decided.emit(a.id, "changer", m["raison"])
			_row(a, St.RELOCATE)
			return
		"decaler":
			decided.emit(a.id, "decaler", m["raison"])
			_new_spot(a)
		"appat":
			a.dry = maxi(0, a.dry - 2)
			a.swaps += 1
			var b := AnglerMind.choose_bait(a, seen, a.zone, rng, a.bait)
			if b != a.bait:
				a.bait = b
				decided.emit(a.id, "appat", "il passe à : " + str(Tuning.BAITS[b]["nom"]))
			_new_spot(a)
	if int(a.baits.get(a.bait, 0)) <= 0:
		a.bait = AnglerMind.choose_bait(a, seen, a.zone, rng)
	enter(a, St.WINDUP, Tuning.T_WINDUP, {"cible": a.spot})


func _new_spot(a: Angler) -> void:
	a.spot_casts = 0
	for k in 8:
		var ang: float = rng.randf() * TAU
		a.spot = a.pos + Vector3(cos(ang), 0, sin(ang)) * rng.randf_range(4.0, 6.2)
		if Geo.ell_d(a.spot.x, a.spot.z) < 0.86:
			return


func _cast(a: Angler) -> void:
	a.counts["lancers"] += 1
	a.spot_casts += 1
	a.stamina = maxf(0.0, a.stamina - Tuning.STAMINA_CAST)
	# Précision : habileté, vent, fatigue, et une part de chance
	var err: float = absf(rng.randfn(0.0, 0.30)) * (1.25 - a.skill) + 0.022 * weather.wind_speed * (1.2 - a.skill) + 0.15 * (1.0 - a.stamina)
	a.accuracy = clampf(1.0 - err, 0.05, 1.0)
	var drift := weather.wind_vector() * 0.05
	var ang: float = rng.randf() * TAU
	a.hook = a.spot + drift + Vector3(cos(ang), 0, sin(ang)) * (1.0 - a.accuracy) * 2.6
	enter(a, St.CAST, Tuning.T_CAST, {"precision": a.accuracy})


func _wait(a: Angler, days: float) -> void:
	enter(a, St.WAIT, days)
	a.wait_until = a.until
	a.hazard = 0.0
	_update_hazard(a)


func _update_hazard(a: Angler) -> void:
	a.weights = BiteModel.weights(eco, weather, a.zone, a.bait)
	var per_day: float = BiteModel.rate(a.weights, a.accuracy, spook[a.zone], a.spot_casts)
	a.hazard = 1.0 - exp(-per_day / TPD)


func _tick_wait(a: Angler) -> void:
	a.zone_effort += 1.0 / TPD
	a.trip_effort += 1.0 / TPD
	if (now + a.id) % Tuning.HAZARD_EVERY == 0:
		_update_hazard(a)
	if rng.randf() < a.hazard:
		a.species = BiteModel.pick(a.weights, rng.randf())
		var d: Array = Tuning.T_APPROACH
		enter(a, St.APPROACH, rng.randf_range(d[0], d[1]), {"espece": eco.species[a.species], "angle": rng.randf() * TAU})
		return
	if now >= a.wait_until or _must_go(a):
		AnglerMind.learn_bait(a, sense(a), false)
		a.dry += 1
		if a.bait != "cuiller" and rng.randf() < 0.3:
			_lose_bait(a)
		_record(a, "rien", 0.0, "")
		enter(a, St.IDLE, Tuning.T_ASSESS)


## Le poisson est là : il mord, il chipe l'appât, ou il se méfie.
func _fish_decides(a: Angler) -> void:
	var sp: Dictionary = Tuning.SPECIES[eco.species[a.species]]
	var fit: float = sp["appats"][a.bait]
	var bold: float = Tuning.BITE_BASE * clampf(0.55 + 0.45 * fit, 0.4, 1.1) * (1.0 - 0.6 * spook[a.zone])
	if rng.randf() < bold:
		a.counts["touches"] += 1
		a.zone_hits += 1
		a.trip_hits += 1
		var window: float = float(sp["fenetre"]) * (1.0 - 0.25 * weather.wave)
		var react: float = Tuning.REACTION * exp(rng.randfn(0.0, Tuning.REACTION_SPREAD)) * (1.35 - 0.6 * a.skill) \
			* (1.0 + 0.6 * (1.0 - a.stamina)) * (1.0 + 0.45 * weather.wave) * (1.0 + 0.25 * (1.0 - weather.light))
		a.reaction_ok = react <= window
		enter(a, St.BITE, react if a.reaction_ok else window, {"espece": eco.species[a.species]})
	elif not bool(Tuning.BAITS[a.bait]["leurre"]) and rng.randf() < float(sp["vol"]) * (1.0 + Tuning.CLOSE_REFUSAL):
		a.counts["vols"] += 1
		bait_stolen.emit(a.id)
		_miss(a, "appât volé", true)
	else:
		a.counts["fuites"] += 1
		_disturb(a.zone, Tuning.SPOOK_CAST, a.hook, true)
		if now < a.wait_until:
			enter(a, St.WAIT, float(a.wait_until - now) / TPD)
		else:
			_miss(a, "le poisson s'est méfié", false)


func _miss(a: Angler, why: String, lost_bait: bool) -> void:
	a.dry += 1
	a.counts["rates"] += 1
	a.miss_why = why
	AnglerMind.learn_bait(a, sense(a), why != "le poisson s'est méfié")
	if lost_bait and not bool(Tuning.BAITS[a.bait]["leurre"]):
		_lose_bait(a)
	_record(a, why, 0.0, eco.species[a.species])
	enter(a, St.MISS, Tuning.T_MISS, {"raison": why, "espece": eco.species[a.species]})


func _lose_bait(a: Angler) -> void:
	a.baits[a.bait] = maxi(0, int(a.baits[a.bait]) - 1)


func _start_fight(a: Angler) -> void:
	var sp: Dictionary = Tuning.SPECIES[eco.species[a.species]]
	a.fish_kg = float(sp["kg"]) * exp(rng.randfn(0.0, 0.32) - 0.05)
	a.fish_energy = 1.0
	a.distance = 1.0
	a.surge = 0.3
	a.effort = 0.35
	a.tension = 0.35
	a.tension_max = 0.35
	enter(a, St.FIGHT, 0.02, {"espece": eco.species[a.species], "kg": a.fish_kg})


func _tick_fight(a: Angler) -> void:
	var sp: Dictionary = Tuning.SPECIES[eco.species[a.species]]
	var power: float = float(sp["force"]) * pow(a.fish_kg / float(sp["kg"]), 0.5)
	a.surge = a.surge * 0.55 + rng.randfn(0.0, 1.0) * Tuning.FIGHT_SURGE * 0.6
	var pull: float = power * (0.30 + 0.70 * a.fish_energy) * clampf(0.75 + a.surge, 0.05, 2.0)
	# Le pêcheur dose : un bon rend du fil à temps, un débutant tire trop
	a.effort = clampf(a.effort + (0.62 - a.tension) * (0.22 + 0.68 * a.skill) + rng.randfn(0.0, 0.07), 0.05, 1.0)
	var raw: float = Tuning.FIGHT_PULL * pull + Tuning.FIGHT_HAND * a.effort + 0.06 * weather.wave
	a.tension = lerpf(a.tension, raw / a.line_strength(), 0.6)
	a.tension_max = maxf(a.tension_max, a.tension)
	a.fish_energy = maxf(0.0, a.fish_energy - Tuning.FIGHT_TIRE * (0.5 + a.tension) / power)
	a.distance = clampf(a.distance - maxf(-0.03, Tuning.FIGHT_REEL * a.effort * (1.15 - 0.6 * minf(pull, 1.6))), 0.0, 1.35)
	a.line = maxf(0.0, a.line - Tuning.LINE_WEAR * a.tension * (Tuning.BRAID_WEAR if a.gear.has("tresse") else 1.0))
	a.stamina = maxf(0.0, a.stamina - Tuning.STAMINA_FIGHT * a.tension)
	tension_changed.emit(a.id, a.tension, a.distance)
	if a.tension > Tuning.TENSION_SNAP and rng.randf() < Tuning.SNAP_CHANCE * (0.25 + 2.5 * (a.tension - Tuning.TENSION_SNAP)):
		_snap(a)
	elif a.tension < Tuning.SLACK_LOSS and rng.randf() < Tuning.SLIP_CHANCE:
		_miss(a, "décroché, ligne trop molle", true)
	elif a.distance <= 0.0:
		_land(a)


func _snap(a: Angler) -> void:
	a.counts["casses"] += 1
	a.dry += 1
	a.line = maxf(0.0, a.line - Tuning.LINE_SNAP_WEAR)
	_lose_bait(a)
	AnglerMind.learn_bait(a, sense(a), true)
	_record(a, "casse", 0.0, eco.species[a.species])
	_disturb(a.zone, Tuning.SPOOK_SNAP, a.hook, true)
	enter(a, St.SNAP, Tuning.T_SNAP, {"espece": eco.species[a.species], "tension": a.tension_max})


func _land(a: Angler) -> void:
	# On ne sort que ce qui existe, et on ne garde que ce qu'on est venu chercher : le reste est relâché.
	var kg: float = eco.take_from(a.zone, a.species, minf(a.fish_kg, a.wanted - a.landed))
	a.landed += kg
	a.dry = 0
	a.counts["prises"] += 1
	var s: String = eco.species[a.species]
	a.kept_log[s] = float(a.kept_log.get(s, 0.0)) + kg
	if trade != null:
		a.stow(s, kg, 1.0)
	if not bool(Tuning.BAITS[a.bait]["leurre"]):
		_lose_bait(a)
	AnglerMind.learn_bait(a, sense(a), true)
	_record(a, "prise", kg, s)
	_disturb(a.zone, Tuning.SPOOK_LAND, a.pos)
	enter(a, St.LAND, Tuning.T_LAND, {"espece": s, "kg": kg, "total": a.landed})


func _record(a: Angler, outcome: String, kg: float, s: String) -> void:
	attempt.emit({"pecheur": a.nom, "zone": Tuning.ZONES[a.zone]["nom"], "issue": outcome, "espece": s, "kg": kg,
		"appat": a.bait, "precision": a.accuracy, "tension_max": a.tension_max if outcome in ["prise", "casse"] else 0.0,
		"ligne": a.line, "energie": a.stamina, "meteo": weather.state, "agitation": spook[a.zone]})


# ---------------------------------------------------------------------------
# BRUIT
# ---------------------------------------------------------------------------

func _disturb(z: int, amount: float, pos: Vector3, always: bool = false) -> void:
	spook[z] = clampf(spook[z] + amount, 0.0, 1.0)
	if always or amount >= Tuning.SPOOK_VISIBLE or (spook[z] > 0.45 and amount > 0.06):
		fish_spooked.emit(z, pos, clampf(amount * 3.0 + spook[z] * 0.4, 0.15, 1.0))


func _on_lightning(pos: Vector3, strength: float) -> void:
	for z in eco.n_zones:
		var near: float = clampf(1.0 - LakeEcology.zone_center(z).distance_to(pos) / 30.0, 0.0, 1.0)
		if near > 0.0:
			_disturb(z, Tuning.SPOOK_THUNDER * near * strength, LakeEcology.zone_center(z))
