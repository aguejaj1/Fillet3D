class_name WeatherSystem
extends RefCounted
## Météo de la vallée : machine à états (clair, couvert, pluie, vent, orage) dont les grandeurs physiques
## glissent d'un état à l'autre. Ne dépend ni de l'affichage ni de la pêche : même graine = même ciel.

signal state_changed(from: String, to: String)
signal sampled(snap: Dictionary)          ## grandeurs du moment, à chaque pas météo
signal lightning(pos: Vector3, strength: float)

var rng := RandomNumberGenerator.new()
var state: String = "clair"
var next_state: String = "couvert"
var change_at: float = 0.5                ## jour du prochain changement
var forced: String = ""                   ## état imposé depuis l'interface ("" = automatique)

var cloud: float = 0.12
var rain: float = 0.0
var wind_speed: float = 1.6               ## m/s, rafales comprises
var wind_angle: float = 0.6
var pressure: float = 1022.0
var trend: float = 0.0                    ## hPa gagnés sur TREND_WINDOW (négatif : le baromètre baisse)
var air_temp: float = 12.0
var water_temp: float = 12.0
var turbidity: float = 0.08               ## 0 eau claire, 1 eau trouble
var wave: float = 0.1                     ## 0..1
var mist: float = 0.0
var light: float = 0.0                    ## 0 nuit noire, 1 plein soleil
var day_frac: float = 0.0
var season_days: float = 20.0             ## 0 = pas de saisons
var _wind_base: float = 1.6
var _gust: float = 0.0
var _p_hist: Array[float] = []


func setup(seed_: int, season_length: float) -> void:
	rng.seed = hash("meteo|%d" % seed_)
	season_days = season_length
	wind_angle = rng.randf() * TAU
	state = "clair" if rng.randf() < 0.6 else "couvert"
	var def: Dictionary = Tuning.WEATHER[state]
	cloud = def["nuages"]
	_wind_base = def["vent"]
	wind_speed = _wind_base
	pressure = def["pression"]
	water_temp = _season_mean(0.0)
	air_temp = water_temp
	_schedule(0.0)


func _schedule(t: float) -> void:
	var def: Dictionary = Tuning.WEATHER[state]
	var d: Array = def["duree"]
	change_at = t + rng.randf_range(float(d[0]), float(d[1]))
	next_state = _pick(def["suite"])


func _pick(weights: Dictionary) -> String:
	var total := 0.0
	for k in weights:
		total += float(weights[k])
	var x: float = rng.randf() * total
	for k in weights:
		x -= float(weights[k])
		if x <= 0.0:
			return k
	return weights.keys()[0]


## Impose un état ("" rend la main à la météo automatique).
func force(s: String, t: float) -> void:
	forced = s if Tuning.WEATHER.has(s) else ""
	if forced != "" and forced != state:
		var old := state
		state = forced
		next_state = forced
		state_changed.emit(old, state)
	if forced == "":
		_schedule(t)


func _season_mean(t: float) -> float:
	if season_days <= 0.0:
		return Tuning.TEMP_MEAN + 2.0
	var pos: float = fposmod(t / season_days, 4.0)       # 0 = début du printemps
	return Tuning.TEMP_MEAN + Tuning.TEMP_SEASON * cos(TAU * (pos - 1.5) / 4.0)


static func _k(dt: float, tau: float) -> float:
	return 1.0 - exp(-dt / tau)


func step(dt: float, t: float) -> void:
	day_frac = t - floorf(t)
	if forced == "" and t >= change_at:
		var old := state
		state = next_state
		_schedule(t)
		state_changed.emit(old, state)
	var def: Dictionary = Tuning.WEATHER[state]
	cloud += (float(def["nuages"]) - cloud) * _k(dt, Tuning.TAU_CLOUD)
	rain += (float(def["pluie"]) - rain) * _k(dt, Tuning.TAU_RAIN)
	# Vent : force visée, rafales, direction qui dérive ; un front le fait tourner plus vite
	_wind_base += (float(def["vent"]) - _wind_base) * _k(dt, Tuning.TAU_WIND)
	_gust += (rng.randfn(0.0, 1.0) - _gust) * 0.35
	wind_speed = maxf(0.0, _wind_base * (1.0 + _gust * Tuning.GUST))
	wind_angle = wrapf(wind_angle + rng.randfn(0.0, 1.0) * Tuning.WIND_TURN * sqrt(dt) * (1.0 + cloud), -PI, PI)
	# Pression : annonce le temps suivant avant qu'il n'arrive
	var p_goal: float = def["pression"]
	if forced == "":
		var lead: float = smoothstep(change_at - Tuning.FRONT_LEAD, change_at, t)
		p_goal = lerpf(p_goal, float(Tuning.WEATHER[next_state]["pression"]), lead)
	pressure += (p_goal - pressure) * _k(dt, Tuning.TAU_PRESSURE)
	_p_hist.append(pressure)
	var keep: int = maxi(2, int(round(Tuning.TREND_WINDOW / dt)))
	if _p_hist.size() > keep:
		_p_hist.pop_front()
	trend = pressure - _p_hist[0]
	# Températures : saison, heure, ciel ; l'eau suit lentement
	var mean: float = _season_mean(t)
	air_temp = mean + Tuning.TEMP_DAY * cos(TAU * (day_frac - 0.625)) * (1.0 - cloud * 0.45) + float(def["temp"]) * cloud
	water_temp += (lerpf(mean, air_temp, 0.35) - water_temp) * _k(dt, Tuning.TAU_WATER_TEMP)
	# Houle et clarté de l'eau
	wave += (clampf(pow(wind_speed / Tuning.WAVE_FULL_WIND, 1.4), 0.0, 1.0) - wave) * _k(dt, Tuning.TAU_WAVE)
	turbidity += (rain * Tuning.TURBID_RAIN + wave * wave * Tuning.TURBID_WAVE) * (1.0 - turbidity) * dt
	turbidity = clampf(turbidity - turbidity * Tuning.TURBID_CLEAR * dt, 0.03, 1.0)
	# Brume : matins calmes, eau plus chaude que l'air ; et voile sous la pluie
	var dawn: float = smoothstep(0.08, 0.18, day_frac) * (1.0 - smoothstep(0.30, 0.42, day_frac))
	var m_goal: float = dawn * clampf((water_temp - air_temp) / 5.0, 0.0, 1.0) * clampf(1.0 - wind_speed / 6.0, 0.0, 1.0)
	m_goal = maxf(m_goal, rain * 0.45)
	mist += (m_goal - mist) * _k(dt, 0.03)
	light = smoothstep(0.17, 0.32, day_frac) * (1.0 - smoothstep(0.70, 0.86, day_frac)) * (1.0 - cloud * 0.55)
	if rain > 0.8 and rng.randf() < Tuning.LIGHTNING_PER_DAY * dt * (rain - 0.8) * 5.0:
		lightning.emit(Geo.ring(rng.randf() * TAU, sqrt(rng.randf()) * 2.2), rng.randf_range(0.5, 1.0))
	sampled.emit(snapshot())


func wind_vector() -> Vector3:
	return Vector3(cos(wind_angle), 0.0, sin(wind_angle)) * wind_speed


func label() -> String:
	return Tuning.WEATHER[state]["nom"]


## Ce qu'une personne au bord de l'eau peut constater, et rien de plus (sert aussi à l'affichage).
func snapshot() -> Dictionary:
	return {
		"etat": state, "nuages": cloud, "pluie": rain, "vent": wind_speed, "vent_dir": wind_angle,
		"pression": pressure, "tendance": trend, "air": air_temp, "eau": water_temp, "trouble": turbidity,
		"vague": wave, "brume": mist, "lumiere": light, "heure": day_frac,
	}


## Phrase courte pour les prompts et l'interface.
func describe() -> String:
	var baro := "baromètre stable"
	if trend < -1.5:
		baro = "baromètre en baisse"
	elif trend > 1.5:
		baro = "baromètre en hausse"
	var eau := "eau trouble" if turbidity > 0.45 else ("eau voilée" if turbidity > 0.2 else "eau claire")
	return "%s, vent %d km/h, air %d °C, %s, %s" % [label().to_lower(), int(wind_speed * 3.6), int(round(air_temp)), baro, eau]
