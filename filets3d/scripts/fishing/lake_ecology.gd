class_name LakeEcology
extends Lake
## Le lac découpé en zones et en espèces : un stock FINI par case, qui repousse vers sa propre capacité
## (croissance logistique + effet Allee, même équation que Lake) et se rééquilibre lentement entre zones voisines.
## `stock` reste la somme de toutes les cases : le reste du programme lit ce lac comme l'ancien.

signal zone_changed(zone: int, ratio: float)   ## la densité d'une zone a bougé d'au moins 1 %

var species: Array = Tuning.SPECIES.keys()
var n_zones: int = Tuning.ZONES.size()
var n_species: int = Tuning.SPECIES.size()
var cells := PackedFloat64Array()       ## kg, rangés [zone * n_species + espèce]
var caps := PackedFloat64Array()
var links: Array = []                   ## paires de zones voisines
var zone_caps := PackedFloat64Array()
var _repro := PackedFloat64Array()
var _grown: float = 0.0                 ## croissance nette depuis le dernier relevé
var _last_ratio := PackedFloat64Array()


func setup_cells(rng: RandomNumberGenerator) -> void:
	cells.resize(n_zones * n_species)
	caps.resize(n_zones * n_species)
	zone_caps.resize(n_zones)
	_last_ratio.resize(n_zones)
	for s in species:
		_repro.append(float(Tuning.SPECIES[s]["repro"]))
	var start: float = stock / capacity
	for z in n_zones:
		var def: Dictionary = Tuning.ZONES[z]
		var total := 0.0
		for s in species:
			total += float(def["especes"][s])
		var patch: float = 1.0 + rng.randf_range(-1.0, 1.0) * Tuning.INITIAL_PATCHINESS
		zone_caps[z] = capacity * float(def["part"])
		for k in n_species:
			var i: int = z * n_species + k
			caps[i] = zone_caps[z] * float(def["especes"][species[k]]) / total
			cells[i] = minf(caps[i], caps[i] * start * patch)
	# Les tirages ne doivent pas changer le stock de départ choisi par l'utilisateur
	var sum := 0.0
	for c in cells:
		sum += c
	for i in cells.size():
		cells[i] = minf(caps[i], cells[i] * stock / maxf(sum, 0.001))
	for z in n_zones - 1:                  # anneau des huit zones de rive, plus la fosse au centre
		links.append([z, (z + 1) % (n_zones - 1)])
		links.append([z, n_zones - 1])
	_sync()
	for z in n_zones:
		_last_ratio[z] = zone_ratio(z)


func _sync() -> void:
	var sum := 0.0
	for c in cells:
		sum += c
	stock = sum


func advance(dt_days: float, _harvest_rate: float = 0.0) -> void:
	var steps: int = maxi(1, int(ceil(dt_days / 0.01)))
	var h: float = dt_days / float(steps)
	for n in steps:
		for i in cells.size():
			var cap: float = caps[i]
			if cap <= 0.0:
				continue
			var s: float = cells[i]
			var a: float = allee_fraction * cap
			var g: float = regen_rate * _repro[i % n_species] * s * (1.0 - s / cap) * clampf((s - a) / a, -1.0, 1.0)
			var ns: float = clampf(s + g * h, 0.0, cap)
			_grown += ns - s
			cells[i] = ns
		for l in links:
			var za: int = l[0]
			var zb: int = l[1]
			for k in n_species:
				var ia: int = za * n_species + k
				var ib: int = zb * n_species + k
				var ca: float = caps[ia]
				var cb: float = caps[ib]
				if ca <= 0.0 or cb <= 0.0:
					continue
				var flow: float = (cells[ia] / ca - cells[ib] / cb) * minf(ca, cb) * Tuning.MIGRATION * h
				cells[ia] -= flow
				cells[ib] += flow
	_sync()
	for z in n_zones:
		_check_zone(z)


func _check_zone(z: int) -> void:
	var r: float = zone_ratio(z)
	if absf(r - _last_ratio[z]) >= 0.01:
		_last_ratio[z] = r
		zone_changed.emit(z, r)


## Croissance nette depuis le dernier appel (pour le bilan de la journée).
func take_growth() -> float:
	var g := _grown
	_grown = 0.0
	return g


func zone_stock(z: int) -> float:
	var s := 0.0
	for k in n_species:
		s += cells[z * n_species + k]
	return s


func zone_ratio(z: int) -> float:
	return zone_stock(z) / maxf(zone_caps[z], 0.001)


func species_ratio(z: int, k: int) -> float:
	var cap: float = caps[z * n_species + k]
	return cells[z * n_species + k] / cap if cap > 0.0 else 0.0


## Prélève dans une seule case : on ne pêche que ce qui est là.
func take_from(z: int, k: int, kg: float) -> float:
	var i: int = z * n_species + k
	var got: float = clampf(kg, 0.0, cells[i])
	cells[i] -= got
	stock -= got
	_check_zone(z)
	return got


func take(amount: float) -> float:
	var got: float = clampf(amount, 0.0, stock * max_take_fraction)
	var keep: float = 1.0 - got / maxf(stock, 0.001)
	for i in cells.size():
		cells[i] *= keep
	_sync()
	return got


func shock(factor: float) -> void:
	for i in cells.size():
		cells[i] *= factor
	_sync()
	for z in n_zones:
		_check_zone(z)


## Croissance instantanée réelle, zone par zone (kg/jour).
func growth_now() -> float:
	var g := 0.0
	for i in cells.size():
		var cap: float = caps[i]
		if cap > 0.0:
			var a: float = allee_fraction * cap
			g += regen_rate * _repro[i % n_species] * cells[i] * (1.0 - cells[i] / cap) * clampf((cells[i] - a) / a, -1.0, 1.0)
	return g


static func zone_center(z: int) -> Vector3:
	return Geo.ring(float(Tuning.ZONES[z]["angle"]), float(Tuning.ZONES[z]["d"]))
