class_name BiteModel
extends RefCounted
## Fonctions pures : à quel point chaque espèce mord, ici et maintenant. Aucun hasard, aucun état.


## Appétit d'une espèce selon l'heure, l'eau et le temps (1 = normal).
static func appetite(sp: Dictionary, w: WeatherSystem) -> float:
	var h: Array = sp["heures"]
	var f: float = w.day_frac
	var dawn: float = exp(-pow((f - 0.25) / 0.055, 2.0))
	var dusk: float = exp(-pow((f - 0.79) / 0.055, 2.0))
	var day: float = smoothstep(0.20, 0.33, f) * (1.0 - smoothstep(0.72, 0.84, f))
	var a: float = lerpf(float(h[0]), float(h[2]), day)
	a = lerpf(a, float(h[1]), dawn)
	a = lerpf(a, float(h[3]), dusk)
	# Baromètre : le poisson se nourrit avant le mauvais temps, se cale quand la pression remonte
	var gain: float = -w.trend * (Tuning.PRESSURE_FALL_GAIN if w.trend < 0.0 else Tuning.PRESSURE_RISE_LOSS)
	a *= 1.0 + clampf(gain, -Tuning.PRESSURE_CLAMP, Tuning.PRESSURE_CLAMP)
	if w.pressure > Tuning.HIGH_PRESSURE:
		a *= Tuning.HIGH_PRESSURE_MULT
	if w.state == "orage":
		a *= lerpf(1.0, Tuning.THUNDER_MULT, w.rain)
	a *= 1.0 + float(sp["pluie"]) * w.rain
	a *= 1.0 + float(sp["clapot"]) * (1.0 - absf(w.wave - 0.35) / 0.65)
	a *= 1.0 - float(sp["vue"]) * w.turbidity
	a *= exp(-0.5 * pow((w.water_temp - float(sp["temp"])) / Tuning.TEMP_TOL, 2.0))
	return maxf(a, 0.0)


static func depth_fit(sp: Dictionary, depth: float) -> float:
	return exp(-0.5 * pow((depth - float(sp["prof"])) / float(sp["tol"]), 2.0))


## Poids de chaque espèce pour un appât donné dans une zone : densité locale × habitat × appétit × appât.
static func weights(eco: LakeEcology, w: WeatherSystem, z: int, bait: String) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var depth: float = Tuning.ZONES[z]["prof"]
	for k in eco.n_species:
		var cap: float = eco.caps[z * eco.n_species + k]
		if cap <= 0.0:
			out.append(0.0)
			continue
		var sp: Dictionary = Tuning.SPECIES[eco.species[k]]
		var density: float = pow(eco.species_ratio(z, k), Tuning.DENSITY_EXP)
		var share: float = cap / eco.zone_caps[z]
		out.append(share * density * (0.35 + 0.65 * depth_fit(sp, depth)) * appetite(sp, w) * float(sp["appats"][bait]))
	return out


## Approches par jour d'attente.
static func rate(w: PackedFloat32Array, accuracy: float, spook: float, spot_casts: int) -> float:
	var sum := 0.0
	for x in w:
		sum += x
	return Tuning.BITE_RATE * sum * (0.35 + 0.65 * accuracy) * (1.0 - Tuning.SPOOK_WEIGHT * spook) \
		* pow(Tuning.REPEAT_PENALTY, maxi(0, spot_casts - 1))


static func pick(w: PackedFloat32Array, x: float) -> int:
	var sum := 0.0
	for v in w:
		sum += v
	var r: float = x * sum
	for i in w.size():
		r -= w[i]
		if r <= 0.0 and w[i] > 0.0:
			return i
	return 0
