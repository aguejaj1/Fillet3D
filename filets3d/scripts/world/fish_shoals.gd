class_name FishShoals
extends MultiMeshInstance3D
## Silhouettes de poissons sous la surface. Leur nombre dans chaque zone suit le stock réel de CETTE zone,
## annoncé par LakeEcology.zone_changed ; un bruit (FishingSystem.fish_spooked) les fait fuir.

var _pos := PackedVector3Array()
var _vel := PackedVector3Array()
var _aim := PackedVector3Array()
var _size := PackedFloat32Array()
var _show := PackedFloat32Array()        ## 0 absent, 1 présent (fondu)
var _panic := PackedFloat32Array()
var _zone := PackedInt32Array()
var _rank := PackedFloat32Array()        ## rang dans la zone, 0..1 : visible tant que la densité le dépasse
var _ratio := PackedFloat32Array()


func build(mesh: Mesh) -> void:
	name = "OmbresPoissons"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	material_override = m
	var total: int = int(Tuning.FX["ombres_poissons"])
	for z in Tuning.ZONES.size():
		_ratio.append(0.0)
		var n: int = int(round(total * float(Tuning.ZONES[z]["part"])))
		for i in n:
			_zone.append(z)
			_rank.append((float(i) + 0.5) / n)
			_pos.append(_random_point(z))
			_aim.append(_random_point(z))
			_vel.append(Vector3.ZERO)
			_size.append(randf_range(0.75, 1.5) * (1.35 if float(Tuning.ZONES[z]["prof"]) > 6.0 else 1.0))
			_show.append(0.0)
			_panic.append(0.0)
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = mesh
	multimesh.instance_count = _pos.size()
	for i in _pos.size():
		var g: float = randf_range(0.02, 0.06)
		multimesh.set_instance_color(i, Color(g + 0.05, g * 1.6 + 0.07, g * 1.9 + 0.08))


func _random_point(z: int) -> Vector3:
	var a: float = randf() * TAU
	var c := LakeEcology.zone_center(z)
	var r: float = sqrt(randf()) * float(Tuning.ZONES[z]["rayon"]) * 1.35
	var p := c + Vector3(cos(a) * r, 0, sin(a) * r)
	var d: float = Geo.ell_d(p.x, p.z)
	if d > 0.86:
		p *= 0.86 / d
	p.y = -randf_range(0.42, 0.80)
	return p


func bind(eco: LakeEcology, fishing: FishingSystem) -> void:
	visible = eco != null
	if eco == null:
		return
	for z in _ratio.size():
		_ratio[z] = eco.zone_ratio(z)
	eco.zone_changed.connect(func(z, r): _ratio[z] = r)
	fishing.fish_spooked.connect(_on_spooked)


func _on_spooked(zone: int, pos: Vector3, strength: float) -> void:
	var reach: float = 2.5 + 4.0 * strength
	for i in _pos.size():
		if _zone[i] != zone:
			continue
		var away := Vector3(_pos[i].x - pos.x, 0, _pos[i].z - pos.z)
		var d: float = away.length()
		if d < reach:
			_panic[i] = maxf(_panic[i], strength * (1.0 - d / reach) + 0.25)
			_vel[i] = away.normalized().rotated(Vector3.UP, randf_range(-0.5, 0.5)) * float(Tuning.FX["fuite"]) * _panic[i]
			_aim[i] = _pos[i] + _vel[i]


func _process(delta: float) -> void:
	if not visible:
		return
	var dt: float = minf(delta, 0.05)
	var wl: float = Geo.water_level
	for i in _pos.size():
		var want: float = 1.0 if _rank[i] < _ratio[_zone[i]] else 0.0
		_show[i] = move_toward(_show[i], want, dt * 0.7)
		if _show[i] <= 0.0:
			multimesh.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ONE * 0.001), Vector3(0, -40, 0)))
			continue
		var to := _aim[i] - _pos[i]
		to.y = 0.0
		if to.length() < 0.6:
			_aim[i] = _random_point(_zone[i])
		_panic[i] = maxf(0.0, _panic[i] - dt * 0.9)
		var cruise: float = 0.55 + 0.35 * _rank[i]
		_vel[i] = _vel[i].lerp(to.normalized() * cruise, dt * (0.9 if _panic[i] <= 0.0 else 0.35))
		var p := _pos[i] + _vel[i] * dt
		var d: float = Geo.ell_d(p.x, p.z)
		if d > 0.9:
			p *= 0.9 / d
		p.y = lerpf(_pos[i].y, _aim[i].y, dt)
		_pos[i] = p
		var fwd := Vector3(_vel[i].x, 0, _vel[i].z)
		if fwd.length_squared() < 0.0001:
			fwd = Vector3.FORWARD
		# Le maillage nage vers +Z ; ondulation de la nage par un léger lacet
		var yaw: float = atan2(fwd.x, fwd.z) + sin(WaveField.time * (5.0 + 14.0 * _panic[i]) + i) * 0.16
		var b := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * _size[i] * _show[i])
		multimesh.set_instance_transform(i, Transform3D(b, Vector3(p.x, wl + p.y, p.z)))
