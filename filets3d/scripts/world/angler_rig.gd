class_name AnglerRig
extends Node3D
## Canne, ligne, bouchon et poisson d'un pêcheur. Écoute FishingSystem et ne lui demande jamais rien :
## chaque signal change l'état affiché, le temps simulé écoulé donne l'avancement, le reste est de la physique visuelle.

signal state_shown(st: int, info: Dictionary)

const St := Angler.St
const SEGS := 9
const SEG_LEN := 0.40
const ROPE := 16
const FISH_COLORS := {"perche": Color(0.55, 0.62, 0.28), "brochet": Color(0.38, 0.48, 0.30), "carpe": Color(0.72, 0.55, 0.28), "truite": Color(0.72, 0.70, 0.66)}
const LINE_CALM := Color(0.93, 0.95, 0.97, 0.75)
const LINE_WARN := Color(1.0, 0.80, 0.25, 0.95)
const LINE_SNAP := Color(1.0, 0.22, 0.12, 1.0)

var av: FisherAvatar
var fx: LakeFx
var id: int = 0
# État affiché
var state: int = St.DOCKED
var dur: float = 0.01
var age: float = 0.0                 ## jours simulés écoulés dans l'état
var energy: float = 1.0
var hook := Vector3.ZERO             ## point visé par le lancer
var tension: float = 0.0
var reel: float = 1.0                ## distance restante du poisson
var fish_from: float = 0.0
# Canne
var rod: Node3D
var joints: Array[Node3D] = []
var tip: Node3D
var bend: float = 0.0
var bend_v: float = 0.0
var rod_pitch: float = 0.8
# Ligne
var line_node: MeshInstance3D
var line_mesh := ImmediateMesh.new()
var pts := PackedVector3Array()
var old := PackedVector3Array()
var broken: float = 0.0              ## > 0 : la ligne vient de casser, son bout est libre
# Bouchon et poisson
var bobber: Node3D
var bob_y: float = 0.0
var bob_v: float = 0.0
var bob_from := Vector3.ZERO
var fish: MeshInstance3D             ## silhouette qui approche
var trophy: MeshInstance3D           ## prise brandie
var trophy_mat: StandardMaterial3D
var _t: float = 0.0
var _shown_tension: float = 0.0
var _splash_in: float = 0.0


func setup(avatar: FisherAvatar, fishing: FishingSystem, effects: LakeFx, fish_mesh: Mesh) -> void:
	av = avatar
	fx = effects
	id = av.f.id
	fishing.angler_state.connect(_on_state)
	fishing.tension_changed.connect(_on_tension)
	fishing.nibble.connect(_on_nibble)
	fishing.bait_stolen.connect(_on_stolen)
	_build(fish_mesh)
	visible = false


func _build(fish_mesh: Mesh) -> void:
	rod = Node3D.new()
	add_child(rod)
	var parent := rod
	for i in SEGS:
		var j := Node3D.new()
		j.position = Vector3(0, 0, SEG_LEN if i > 0 else -0.35)
		parent.add_child(j)
		var c := CylinderMesh.new()
		c.bottom_radius = lerpf(0.038, 0.008, float(i) / SEGS)
		c.top_radius = lerpf(0.038, 0.008, float(i + 1) / SEGS)
		c.height = SEG_LEN
		c.radial_segments = 6
		c.rings = 1
		var mi := MeshInstance3D.new()
		mi.mesh = c
		mi.material_override = av.world.mat(Color(0.32, 0.20, 0.10) if i < 2 else Color(0.62, 0.45, 0.22), 0.5)
		mi.rotation.x = PI / 2.0
		mi.position.z = SEG_LEN * 0.5
		j.add_child(mi)
		joints.append(j)
		parent = j
	tip = Node3D.new()
	tip.position.z = SEG_LEN
	parent.add_child(tip)
	var spool := CylinderMesh.new()
	spool.top_radius = 0.09
	spool.bottom_radius = 0.09
	spool.height = 0.10
	var sm := MeshInstance3D.new()
	sm.mesh = spool
	sm.rotation.z = PI / 2.0
	sm.position = Vector3(0, -0.10, 0.25)
	sm.material_override = av.world.mat(Color(0.25, 0.25, 0.28), 0.4)
	joints[0].add_child(sm)
	# Ligne
	line_node = MeshInstance3D.new()
	line_node.mesh = line_mesh
	line_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var lm := StandardMaterial3D.new()
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lm.vertex_color_use_as_albedo = true
	lm.cull_mode = BaseMaterial3D.CULL_DISABLED
	line_node.material_override = lm
	add_child(line_node)
	pts.resize(ROPE)
	old.resize(ROPE)
	# Bouchon rouge et blanc, avec antenne
	bobber = Node3D.new()
	add_child(bobber)
	for half in [[Color(0.88, 0.14, 0.10), 0.045], [Color(0.96, 0.95, 0.92), -0.045]]:
		var s := SphereMesh.new()
		s.radius = 0.15
		s.height = 0.22
		var b := MeshInstance3D.new()
		b.mesh = s
		b.position.y = half[1]
		b.material_override = av.world.mat(half[0], 0.35)
		bobber.add_child(b)
	var ant := CylinderMesh.new()
	ant.top_radius = 0.018
	ant.bottom_radius = 0.022
	ant.height = 0.36
	var am := MeshInstance3D.new()
	am.mesh = ant
	am.position.y = 0.28
	am.material_override = av.world.mat(Color(1.0, 0.5, 0.1), 0.4)
	bobber.add_child(am)
	# Silhouette et trophée
	fish = MeshInstance3D.new()
	fish.mesh = fish_mesh
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.albedo_color = Color(0.04, 0.08, 0.10)
	fish.material_override = fm
	fish.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fish.visible = false
	add_child(fish)
	trophy = MeshInstance3D.new()
	trophy.mesh = fish_mesh
	trophy_mat = StandardMaterial3D.new()
	trophy_mat.roughness = 0.25
	trophy_mat.metallic = 0.35
	trophy.material_override = trophy_mat
	trophy.visible = false
	add_child(trophy)


# ---------------------------------------------------------------------------
# SIGNAUX
# ---------------------------------------------------------------------------

func _on_state(who: int, from: int, st: int, info: Dictionary) -> void:
	if who != id:
		return
	state = st
	dur = maxf(float(info["duree"]), 0.0002)
	age = 0.0
	energy = float(info.get("energie", energy))
	match st:
		St.CAST:
			hook = info["flotteur"]
			bob_from = bobber.global_position
		St.WAIT:
			if from == St.CAST:
				hook = info["flotteur"]
				_place_bobber(hook)
				bob_v = -1.6
				fx.burst(hook, 0.35 + 0.5 * (1.0 - float(info.get("precision", 0.7))))
		St.APPROACH:
			fish_from = float(info["angle"])
			fish.scale = Vector3.ONE * (2.4 if info["espece"] in ["brochet", "carpe"] else 1.8)
		St.BITE:
			bob_v = -5.0
			fx.burst(hook, 0.75)
		St.FIGHT:
			tension = 0.35
			reel = 1.0
			_splash_in = 0.2
		St.LAND:
			tension = 0.1
			trophy_mat.albedo_color = FISH_COLORS.get(info["espece"], Color.GRAY)
			trophy.scale = Vector3.ONE * clampf(1.5 + float(info["kg"]) / 22.0, 1.6, 4.0)
			fx.burst(_hook_now(), 1.0)
		St.SNAP:
			tension = 0.0
			broken = 1.4
			bend_v -= 16.0             # la canne fouette vers l'arrière
			fx.burst(_hook_now(), 0.9)
		St.MISS:
			tension = 0.0
			bob_v = 3.2                # le bouchon rejaillit
			world_ring(hook)
		St.IDLE, St.REST, St.DOCKED:
			tension = 0.0
	if st not in [St.APPROACH, St.BITE, St.FIGHT, St.MISS, St.SNAP]:
		fish.visible = false
	state_shown.emit(st, info)


func _on_tension(who: int, value: float, dist: float) -> void:
	if who == id:
		tension = value
		reel = dist


func _on_nibble(who: int, strength: float) -> void:
	if who == id:
		bob_v -= 1.1 + 1.9 * strength
		world_ring(hook)


func _on_stolen(who: int) -> void:
	if who == id:
		bob_v -= 2.4


func world_ring(p: Vector3) -> void:
	av.world.splash(p, false)


# ---------------------------------------------------------------------------
# ANIMATION
# ---------------------------------------------------------------------------

func progress() -> float:
	return clampf(age / dur, 0.0, 1.0)


func is_fishing() -> bool:
	return state >= St.IDLE and state <= St.REST


## Vers où il regarde : son bouchon quand il pêche.
func facing() -> Vector3:
	return hook if state != St.IDLE and hook != Vector3.ZERO else Vector3.ZERO


func step(dt_days: float, dt: float) -> void:
	age += dt_days
	_t += dt
	visible = is_fishing()
	if not visible:
		broken = 0.0
		return
	_shown_tension = lerpf(_shown_tension, tension, 1.0 - exp(-dt * 14.0))
	_pose(dt)
	_move_rod(dt)
	_move_bobber(dt)
	_move_fish(dt)
	_move_line(dt)


## Fondu entre la pose actuelle, quelle qu'elle soit, et celle de l'état.
func _pose(dt: float) -> void:
	var goal := AnglerPose.target(state, progress(), _t, _shown_tension, energy, id)
	var fast: bool = state in [St.CAST, St.BITE, St.SNAP]
	var k: float = 1.0 - exp(-dt * float(Tuning.FX["fondu_pose"]) * (2.4 if fast else 1.0))
	av.hips.position.y = lerpf(av.hips.position.y, goal[AnglerPose.HIPS_Y], k)
	av.body.position = av.body.position.lerp(Vector3(0, goal[AnglerPose.BODY_Y], 0), k)
	av.torso.rotation = av.torso.rotation.lerp(Vector3(goal[AnglerPose.TORSO_X], 0, goal[AnglerPose.TORSO_Z]), k)
	av.arm_l.rotation = av.arm_l.rotation.lerp(Vector3(goal[AnglerPose.ARM_L_X], 0, goal[AnglerPose.ARM_L_Z]), k)
	av.arm_r.rotation = av.arm_r.rotation.lerp(Vector3(goal[AnglerPose.ARM_R_X], 0, goal[AnglerPose.ARM_R_Z]), k)
	av.leg_l.rotation.x = lerpf(av.leg_l.rotation.x, goal[AnglerPose.LEG_L], k)
	av.leg_r.rotation.x = lerpf(av.leg_r.rotation.x, goal[AnglerPose.LEG_R], k)
	av.head.rotation = av.head.rotation.lerp(Vector3(goal[AnglerPose.HEAD_X], goal[AnglerPose.HEAD_Y], 0), k)
	rod_pitch = lerpf(rod_pitch, goal[AnglerPose.ROD], k)
	var look := facing()
	if look != Vector3.ZERO:
		var d := look - av.global_position
		av.body.rotation.y = lerp_angle(av.body.rotation.y, atan2(d.x, d.z) - av.rotation.y, k)


func _move_rod(dt: float) -> void:
	# Ressort amorti : la canne plie avec la tension, oscille au lancer et fouette quand la ligne casse
	var load_: float = clampf(_shown_tension, 0.0, 1.25)
	if state == St.CAST:
		load_ = -0.35 * (1.0 - progress())
	elif state in [St.WAIT, St.IDLE, St.REST]:
		load_ = 0.05
	elif state == St.LAND:
		load_ = 0.35
	var goal: float = load_ * float(Tuning.FX["canne_courbure"])
	var h: float = minf(dt, 0.033)
	bend_v += ((goal - bend) * 190.0 - bend_v * 11.0) * h
	bend = clampf(bend + bend_v * h, -0.9, 1.7)
	var hand: Vector3 = av.arm_r.to_global(Vector3(0, -0.5, 0))
	var yaw: float = av.rotation.y + av.body.rotation.y
	rod.global_transform = Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -rod_pitch), hand)
	var total := 0.0
	for i in SEGS:
		total += pow(float(i) / SEGS, 1.2)
	for i in SEGS:
		joints[i].rotation.x = bend * pow(float(i) / SEGS, 1.2) / total   # c'est le bout qui plie le plus


func _surface(p: Vector3) -> float:
	return Geo.water_level + WaveField.height(p.x, p.z)


func _place_bobber(p: Vector3) -> void:
	bobber.global_position = Vector3(p.x, _surface(p), p.z)


## Où est l'hameçon : il se rapproche de la barque pendant le combat.
func _hook_now() -> Vector3:
	if state != St.FIGHT and state != St.LAND and state != St.SNAP:
		return hook
	var base := av.boat.global_position
	var out := Vector3(hook.x - base.x, 0, hook.z - base.z)
	var side := Vector3(-out.z, 0, out.x).normalized()
	var run: float = sin(_t * 2.3 + id) * 1.3 * clampf(reel, 0.0, 1.0) * (0.4 + _shown_tension)
	return base + out.normalized() * lerpf(1.5, out.length(), clampf(reel, 0.0, 1.3)) + side * run


func _move_bobber(dt: float) -> void:
	bobber.visible = state != St.LAND and state != St.REST
	var h: float = minf(dt, 0.033)
	bob_v += (-bob_y * 60.0 - bob_v * 5.5) * h     # flotteur : ressort amorti autour de la surface
	bob_y = clampf(bob_y + bob_v * h, -0.9, 0.55)
	var tip_p := tip.global_position
	match state:
		St.IDLE, St.WINDUP:
			var hang := tip_p + Vector3(sin(_t * 3.0) * 0.12, -0.75, cos(_t * 2.6) * 0.12)
			bobber.global_position = bobber.global_position.lerp(hang, 1.0 - exp(-dt * 12.0))
		St.CAST:
			var k: float = progress()
			var p := bob_from.lerp(Vector3(hook.x, _surface(hook), hook.z), k)
			p.y += sin(k * PI) * 2.6
			bobber.global_position = p
		St.WAIT, St.APPROACH, St.MISS:
			_place_bobber(hook)
			bobber.global_position.y += bob_y
			if state == St.MISS:
				bobber.global_position = bobber.global_position.lerp(tip_p + Vector3(0, -0.8, 0), smoothstep(0.55, 1.0, progress()))
		St.BITE:
			_place_bobber(hook)
			bobber.global_position.y -= 0.65 * smoothstep(0.0, 0.3, progress())
		St.FIGHT:
			var hk := _hook_now()
			_place_bobber(hk)
			bobber.global_position.y -= 0.10 + 0.22 * _shown_tension
			_splash_in -= dt
			if _splash_in <= 0.0:
				_splash_in = randf_range(0.18, 0.55) / (0.5 + _shown_tension)
				fx.burst(hk, 0.12 + 0.55 * clampf(_shown_tension, 0.0, 1.0))
		St.SNAP:
			_place_bobber(_hook_now())
			bobber.global_position.y += bob_y - 1.2 * progress()
	var s := WaveField.slope(bobber.global_position.x, bobber.global_position.z)
	bobber.rotation = Vector3(s.y * 1.5, 0, -s.x * 1.5 + clampf(bob_v * 0.05, -0.4, 0.4))


func _move_fish(_dt: float) -> void:
	match state:
		St.APPROACH:
			fish.visible = true
			var k: float = smoothstep(0.0, 1.0, progress())
			var a: float = fish_from + (1.0 - k) * 1.4      # il tourne autour de l'appât en se rapprochant
			var p := hook + Vector3(cos(a), 0, sin(a)) * lerpf(4.5, 0.45, k)
			_put_fish(p, -0.45, hook - p)
		St.BITE, St.FIGHT:
			fish.visible = true
			var hk := _hook_now()
			var out := hk - av.boat.global_position
			_put_fish(hk + out.normalized() * 0.5, -0.35 - 0.15 * sin(_t * 3.0), out.rotated(Vector3.UP, sin(_t * 9.0) * 0.6))
		St.MISS, St.SNAP:
			# Il file se cacher
			var gone: float = progress()
			fish.visible = gone < 0.6
			var dir := Vector3(cos(fish_from), 0, sin(fish_from))
			_put_fish(_hook_now() + dir * gone * 9.0, -0.35 - gone, dir)
	trophy.visible = state == St.LAND
	if trophy.visible:
		# Au bout de la main gauche levée, encore frétillant
		var hand: Vector3 = av.arm_l.to_global(Vector3(0, -0.55, 0))
		trophy.global_position = hand + Vector3(0, -0.42 * trophy.scale.x * 0.5, 0)
		trophy.rotation = Vector3(-PI / 2.0 + sin(_t * 24.0) * 0.28 * (1.0 - progress()), av.rotation.y + av.body.rotation.y, 0)


func _put_fish(p: Vector3, depth: float, dir: Vector3) -> void:
	fish.global_position = Vector3(p.x, Geo.water_level + depth, p.z)
	fish.rotation = Vector3(0, atan2(dir.x, dir.z) + sin(_t * 12.0) * 0.18, 0)


# ---------------------------------------------------------------------------
# LIGNE : corde de Verlet entre le scion et le bouchon
# ---------------------------------------------------------------------------

func _move_line(dt: float) -> void:
	line_node.visible = state != St.REST
	if not line_node.visible:
		return
	broken = maxf(0.0, broken - dt)
	var a := tip.global_position
	var free: bool = state == St.SNAP
	var b := bobber.global_position + Vector3(0, 0.12, 0)
	if state == St.LAND:
		b = trophy.global_position + Vector3(0, 0.3, 0)
	if pts[0].distance_to(a) > 9.0 or pts[ROPE - 1].distance_to(b) > 14.0:
		for i in ROPE:
			pts[i] = a.lerp(b, float(i) / (ROPE - 1))
			old[i] = pts[i]
	# Mou de la ligne : beaucoup en vol et à l'attente, plus rien sous tension
	var slack: float = 0.10 * (1.0 - clampf(_shown_tension * 1.8, 0.0, 1.0))
	if state == St.CAST:
		slack = 0.22
	var seg: float = a.distance_to(b) * (1.0 + slack) / (ROPE - 1)
	if free:
		seg = 0.28
	var h: float = minf(dt, 0.033)
	var wind := Vector3(cos(fx.atmo.wind_angle), 0, sin(fx.atmo.wind_angle)) * fx.atmo.wind_speed * 0.25
	for i in range(1, ROPE):
		var v := (pts[i] - old[i]) * 0.965
		old[i] = pts[i]
		pts[i] += v + (Vector3(0, -7.0, 0) + wind) * h * h
	for n in 7:
		pts[0] = a
		if not free:
			pts[ROPE - 1] = b
		for i in ROPE - 1:
			var d := pts[i + 1] - pts[i]
			var l: float = maxf(d.length(), 0.0001)
			var fix := d * ((l - seg) / l) * 0.5
			if l < seg:
				continue               # une ligne tire, elle ne pousse pas
			if i > 0:
				pts[i] += fix
			pts[i + 1] -= fix
	for i in range(1, ROPE - 1):
		pts[i].y = maxf(pts[i].y, _surface(pts[i]) + 0.02)   # elle se pose sur l'eau
	_draw_line()


func _draw_line() -> void:
	line_mesh.clear_surfaces()
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var eye := cam.global_position
	var warn: float = smoothstep(Tuning.TENSION_WARN - 0.22, Tuning.TENSION_WARN, _shown_tension)
	var danger: float = smoothstep(Tuning.TENSION_WARN, Tuning.TENSION_SNAP, _shown_tension)
	var col := LINE_CALM.lerp(LINE_WARN, warn).lerp(LINE_SNAP, danger)
	if state == St.SNAP:
		col = LINE_SNAP.lerp(LINE_CALM, progress())
	var buzz: float = float(Tuning.FX["ligne_vibration"]) * (0.25 * warn + danger)
	line_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in ROPE:
		var p := pts[i]
		var along := (pts[mini(i + 1, ROPE - 1)] - pts[maxi(i - 1, 0)]).normalized()
		var side := along.cross((eye - p).normalized()).normalized()
		p += side * sin(_t * 85.0 + i * 1.9) * buzz * sin(PI * float(i) / (ROPE - 1))
		var w: float = maxf(float(Tuning.FX["ligne_epaisseur"]), eye.distance_to(p) * 0.0011) * (1.0 + danger * 0.6)
		line_mesh.surface_set_color(col)
		line_mesh.surface_add_vertex(p - side * w * 0.5)
		line_mesh.surface_set_color(col)
		line_mesh.surface_add_vertex(p + side * w * 0.5)
	line_mesh.surface_end()
