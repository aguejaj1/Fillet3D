class_name LakeFx
extends Node3D
## Effets de surface : gerbes d'eau, impacts de pluie, embruns, nappes de brume, éclairs.
## N'interroge jamais la simulation : tout part des signaux de WeatherSystem et de FishingSystem.

const POOL := 14

var world: WorldBuilder
var atmo: Atmosphere
var quality: int = 2
var _bursts: Array[CPUParticles3D] = []
var _next: int = 0
var _rain_drops: CPUParticles3D
var _spray: CPUParticles3D
var _mist: CPUParticles3D
var _bolt: MeshInstance3D
var _bolt_mesh := ImmediateMesh.new()
var _bolt_age: float = 9.0
var _bolt_wait: float = 0.0
var _snap: Dictionary = {}
var _ring_acc: float = 0.0


static func soft_texture() -> GradientTexture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 64
	t.height = 64
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	return t


func _mat(tex: Texture2D = null) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true     # sinon les particules éteintes (échelle nulle) s'empilent en disque noir à l'origine
	m.albedo_texture = tex
	return m


func _fade(a: Color, b: Color) -> Gradient:
	var g := Gradient.new()
	g.set_color(0, a)
	g.set_color(1, b)
	return g


func _emitter(quad: float, tex: Texture2D, amount: int, life: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(quad, quad)
	q.material = _mat(tex)
	p.mesh = q
	p.amount = amount
	p.lifetime = life
	p.local_coords = false
	p.emitting = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	return p


func build(w: WorldBuilder, a: Atmosphere) -> void:
	world = w
	atmo = a
	var soft := soft_texture()
	for i in POOL:
		var p := _emitter(0.16, soft, 26, 0.75)
		p.one_shot = true
		p.explosiveness = 0.92
		p.direction = Vector3.UP
		p.spread = 38.0
		p.gravity = Vector3(0, -9.0, 0)
		p.color_ramp = _fade(Color(0.95, 0.98, 1.0, 0.95), Color(0.85, 0.93, 1.0, 0.0))
		_bursts.append(p)
	# Pluie qui éclabousse la surface
	_rain_drops = _emitter(0.09, soft, 260, 0.28)
	_rain_drops.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_rain_drops.emission_box_extents = Vector3(Geo.RX * 0.8, 0.02, Geo.RZ * 0.8)
	_rain_drops.direction = Vector3.UP
	_rain_drops.spread = 30.0
	_rain_drops.initial_velocity_min = 0.8
	_rain_drops.initial_velocity_max = 1.7
	_rain_drops.gravity = Vector3(0, -9.0, 0)
	_rain_drops.color_ramp = _fade(Color(0.9, 0.95, 1.0, 0.7), Color(0.9, 0.95, 1.0, 0.0))
	# Embruns arrachés aux crêtes par gros temps
	_spray = _emitter(0.7, soft, 70, 1.1)
	_spray.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_spray.emission_box_extents = Vector3(Geo.RX * 0.75, 0.05, Geo.RZ * 0.75)
	_spray.spread = 14.0
	_spray.gravity = Vector3(0, -1.2, 0)
	_spray.color_ramp = _fade(Color(0.92, 0.96, 1.0, 0.34), Color(0.92, 0.96, 1.0, 0.0))
	# Nappes de brume qui dérivent au ras de l'eau
	_mist = _emitter(11.0, soft, 34, 16.0)
	_mist.preprocess = 16.0
	_mist.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_mist.emission_box_extents = Vector3(Geo.RX * 1.1, 0.5, Geo.RZ * 1.1)
	_mist.scale_amount_min = 0.6
	_mist.scale_amount_max = 1.3
	_mist.gravity = Vector3.ZERO
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0))
	g.add_point(0.3, Color(1, 1, 1, 1))
	g.add_point(0.7, Color(1, 1, 1, 1))
	g.set_color(g.get_point_count() - 1, Color(1, 1, 1, 0))
	_mist.color_ramp = g
	_bolt = MeshInstance3D.new()
	_bolt.mesh = _bolt_mesh
	var bm := StandardMaterial3D.new()
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.albedo_color = Color(0.86, 0.9, 1.0)
	bm.emission_enabled = true
	bm.emission = Color(0.8, 0.87, 1.0)
	bm.emission_energy_multiplier = 4.0
	bm.cull_mode = BaseMaterial3D.CULL_DISABLED
	_bolt.material_override = bm
	_bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bolt.visible = false
	add_child(_bolt)


## Branche les effets sur la partie en cours (à refaire après chaque réinitialisation).
func bind(weather: WeatherSystem, fishing: FishingSystem) -> void:
	_snap = {}
	for p in [_rain_drops, _spray, _mist]:
		p.emitting = false
	if weather == null:
		return
	_snap = weather.snapshot()
	weather.sampled.connect(func(s): _snap = s)
	weather.lightning.connect(_on_lightning)
	fishing.fish_spooked.connect(_on_spooked)


func burst(p: Vector3, strength: float) -> void:
	var fx: float = strength * float(Tuning.FX["eclaboussure"])
	var e := _bursts[_next]
	_next = (_next + 1) % POOL
	e.global_position = Vector3(p.x, Geo.water_level + WaveField.height(p.x, p.z) + 0.05, p.z)
	e.initial_velocity_min = 1.2 * sqrt(fx)
	e.initial_velocity_max = 4.6 * sqrt(fx)
	e.scale_amount_min = 0.5 + fx * 0.4
	e.scale_amount_max = 1.0 + fx * 1.3
	e.restart()
	world.splash(p, strength > 0.3)


func _on_spooked(_zone: int, pos: Vector3, strength: float) -> void:
	# V de fuite : plusieurs petits ronds qui s'éloignent du bruit
	for i in int(2 + strength * 5.0):
		var a: float = randf() * TAU
		world.splash(pos + Vector3(cos(a), 0, sin(a)) * randf_range(0.6, 1.4 + strength * 2.0), false)


func _on_lightning(pos: Vector3, strength: float) -> void:
	if _bolt_wait > 0.0:
		return   # en accéléré, ne pas transformer l'orage en stroboscope
	_bolt_wait = randf_range(1.0, 2.6)
	_bolt_age = 0.0
	atmo.flash(strength)
	_bolt_mesh.clear_surfaces()
	_bolt_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var p := pos * 1.25 + Vector3(0, 48.0, 0)
	var ground: float = Geo.height(pos.x * 1.25, pos.z * 1.25)
	_branch(p, ground, 0.34 * strength + 0.1, 15, true)
	_bolt_mesh.surface_end()
	_bolt.visible = true


func _branch(from: Vector3, ground: float, width: float, steps: int, fork: bool) -> void:
	var p := from
	var drop: float = (from.y - ground) / steps
	for i in steps:
		var q := p + Vector3(randf_range(-2.2, 2.2), -drop, randf_range(-2.2, 2.2))
		for side in [Vector3(width, 0, 0), Vector3(0, 0, width)]:
			for v in [p - side, p + side, q - side, q - side, p + side, q + side]:
				_bolt_mesh.surface_add_vertex(v)
		if fork and i > 3 and randf() < 0.22:
			_branch(q, q.y - randf_range(8.0, 15.0), width * 0.45, 5, false)
		p = q


func _process(delta: float) -> void:
	_bolt_wait -= delta
	_bolt_age += delta
	if _bolt.visible:
		_bolt.visible = _bolt_age < 0.05 or (_bolt_age > 0.09 and _bolt_age < 0.2)
		if _bolt_age > 0.25:
			_bolt.visible = false
	if _snap.is_empty():
		return
	var rain: float = atmo.rain_amount * (1.0 - atmo.snow_cover)
	var wind := Vector3(cos(atmo.wind_angle), 0, sin(atmo.wind_angle)) * atmo.wind_speed
	_rain_drops.emitting = rain > 0.12 and quality >= 1
	_rain_drops.global_position = Vector3(0, Geo.water_level + 0.08, 0)
	_rain_drops.color = Color(1, 1, 1, clampf(rain * float(Tuning.FX["pluie_gouttes"]), 0.0, 1.0))
	_spray.emitting = atmo.wave > 0.52 and quality >= 1
	_spray.global_position = Vector3(0, Geo.water_level + 0.25, 0)
	_spray.direction = (wind.normalized() + Vector3(0, 0.25, 0)).normalized()
	_spray.initial_velocity_min = atmo.wind_speed * 0.35
	_spray.initial_velocity_max = atmo.wind_speed * 0.6
	_spray.color = Color(1, 1, 1, clampf((atmo.wave - 0.5) * 2.2, 0.0, 1.0) * (1.0 - atmo.night * 0.6))
	var m: float = atmo.mist * float(Tuning.FX["brume"])
	_mist.emitting = m > 0.05 and quality >= 1
	_mist.global_position = Vector3(0, Geo.water_level + 1.1, 0)
	_mist.direction = wind.normalized() if wind.length() > 0.1 else Vector3.RIGHT
	_mist.initial_velocity_min = 0.25 + atmo.wind_speed * 0.06
	_mist.initial_velocity_max = 0.5 + atmo.wind_speed * 0.12
	var tint: Color = atmo.horizon_color.lerp(Color.WHITE, 0.45)
	_mist.color = Color(tint.r, tint.g, tint.b, clampf(m, 0.0, 1.0) * 0.17)
	# Ronds de pluie
	_ring_acc += delta * float(Tuning.FX["pluie_ronds"]) * rain
	while _ring_acc > 1.0:
		_ring_acc -= 1.0
		world.splash(Geo.ring(randf() * TAU, sqrt(randf()) * 0.96), false)
