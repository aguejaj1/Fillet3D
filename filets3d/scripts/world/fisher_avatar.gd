class_name FisherAvatar
extends Node3D
## Le pêcheur en 3D : un personnage articulé aux couleurs de son village, et sa barque à rames.
## Il lit l'état du pêcheur dans la simulation : quand une sortie commence, il marche jusqu'au ponton,
## rame jusqu'à son coin de pêche, lance et relève son filet, revient avec son panier, passe au marché
## et rentre chez lui. Le soir, il rejoint le conseil autour du feu chez l'ancien.

enum Phase { IDLE, TO_DOCK, ROW_OUT, FISHING, ROW_BACK, TO_MARKET, ERRAND, TRADING }

const WALK := 260.0   ## vitesse à pied (unités par jour simulé)
const ROW := 230.0    ## vitesse en barque
const FISH_TIME := 0.05
const SCALE := 1.55

static var _hull: ArrayMesh

var f: Fisher
var world: WorldBuilder
var sim: Simulation
var boat: Node3D
var body: Node3D
var hips: Node3D
var torso: Node3D
var leg_l: Node3D
var leg_r: Node3D
var arm_l: Node3D
var arm_r: Node3D
var head: Node3D
var basket: Node3D
var oar_l: Node3D
var oar_r: Node3D
var wake: CPUParticles3D
var name_label: Label3D
var bubble: Label3D
var catch_label: Label3D
var net: Node3D
var net_mat: StandardMaterial3D

var phase: int = Phase.IDLE
var path: PackedVector3Array = PackedVector3Array()
var wait_left: float = 0.0
var fish_total: float = FISH_TIME
var seen_trip: int = 0
var mooring: Vector3
var spot: Vector3
var home: Vector3
var idle_goal: Vector3
var at_council: bool = false
var _bubble_until: float = 0.0
var _gait: float = 0.0
var _row: float = 0.0
var _speed: float = 0.0
var _last_pos: Vector3
var rig: AnglerRig                   ## canne, ligne et bouchon (null avec le modèle d'origine : pêche au filet)
var _move_left: float = 0.0          ## jours restants pour finir le trajet en cours
var _ease: float = 1.0               ## 0..1 : fondu en cours depuis la pose précédente
var _face := Vector3.ZERO            ## ce qu'il regarde pendant qu'il marchande


# ---------------------------------------------------------------------------
# CONSTRUCTION
# ---------------------------------------------------------------------------

static func hull_mesh() -> ArrayMesh:
	if _hull:
		return _hull
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 14
	var L := 2.8
	var W := 1.15
	var D := 0.48
	var rings: Array = []
	for i in n + 1:
		var t: float = float(i) / n
		var z: float = lerpf(-L * 0.5, L * 0.5, t)
		var w: float = W * 0.5 * pow(sin(t * PI), 0.55) + 0.02
		var d: float = D * (0.55 + 0.45 * pow(sin(t * PI), 0.4))
		var sheer: float = 0.12 * pow(absf(t - 0.5) * 2.0, 2.0)   # bords relevés à l'avant et à l'arrière
		rings.append([
			Vector3(-w, 0.18 + sheer, z), Vector3(-w * 0.85, -d * 0.45, z), Vector3(0, -d, z),
			Vector3(w * 0.85, -d * 0.45, z), Vector3(w, 0.18 + sheer, z)])
	for i in n:
		for k in 4:
			var a0: Vector3 = rings[i][k]
			var a1: Vector3 = rings[i][k + 1]
			var b0: Vector3 = rings[i + 1][k]
			var b1: Vector3 = rings[i + 1][k + 1]
			for v in [a0, b0, a1, a1, b0, b1]:
				st.add_vertex(v)
	st.generate_normals()
	_hull = st.commit()
	return _hull


func _part(parent: Node3D, mesh: Mesh, pos: Vector3, m: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	mi.material_override = m
	parent.add_child(mi)
	return mi


func _capsule(r: float, h: float) -> CapsuleMesh:
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = h
	c.radial_segments = 10
	c.rings = 4
	return c


func setup(fisher: Fisher, w: WorldBuilder, s: Simulation) -> void:
	f = fisher
	world = w
	sim = s
	seen_trip = f.trip_id
	var col: Color = Geo.VILLAGE_COLORS[f.village_index]
	var r := RandomNumberGenerator.new()
	r.seed = 4000 + f.id
	var skin := w.mat(Color(0.93, 0.76, 0.62).lerp(Color(0.62, 0.43, 0.3), r.randf()))
	var shirt := w.mat(col.lerp(Color(0.9, 0.88, 0.82), 0.15 if f.profile == "prudent" else 0.0))
	var trousers := w.mat(Color(0.25, 0.27, 0.32).lerp(Color(0.4, 0.33, 0.24), r.randf()))
	var boots := w.mat(Color(0.18, 0.14, 0.11))
	# --- Personnage articulé
	body = Node3D.new()
	body.scale = Vector3.ONE * SCALE
	add_child(body)
	hips = Node3D.new()
	hips.position = Vector3(0, 0.58, 0)
	body.add_child(hips)
	for side in [-1.0, 1.0]:
		var leg := Node3D.new()
		leg.position = Vector3(side * 0.1, 0, 0)
		hips.add_child(leg)
		_part(leg, _capsule(0.075, 0.56), Vector3(0, -0.27, 0), trousers)
		var boot := BoxMesh.new()
		boot.size = Vector3(0.13, 0.08, 0.22)
		_part(leg, boot, Vector3(0, -0.54, 0.04), boots)
		if side < 0:
			leg_l = leg
		else:
			leg_r = leg
	torso = Node3D.new()
	hips.add_child(torso)
	_part(torso, _capsule(0.17, 0.58), Vector3(0, 0.26, 0), shirt)
	var belt := CylinderMesh.new()
	belt.top_radius = 0.172
	belt.bottom_radius = 0.172
	belt.height = 0.05
	_part(torso, belt, Vector3(0, 0.03, 0), w.mat(Color(0.3, 0.2, 0.12)))
	for side in [-1.0, 1.0]:
		var arm := Node3D.new()
		arm.position = Vector3(side * 0.22, 0.47, 0)
		torso.add_child(arm)
		_part(arm, _capsule(0.06, 0.5), Vector3(0, -0.22, 0), shirt)
		var hand := SphereMesh.new()
		hand.radius = 0.055
		hand.height = 0.11
		_part(arm, hand, Vector3(0, -0.48, 0), skin)
		if side < 0:
			arm_l = arm
		else:
			arm_r = arm
	head = Node3D.new()
	head.position = Vector3(0, 0.66, 0)
	torso.add_child(head)
	var hm := SphereMesh.new()
	hm.radius = 0.13
	hm.height = 0.27
	_part(head, hm, Vector3(0, 0.05, 0), skin)
	if r.randf() < 0.45:   # barbe
		var bm := SphereMesh.new()
		bm.radius = 0.1
		bm.height = 0.14
		_part(head, bm, Vector3(0, -0.03, 0.06), w.mat(Color(0.35, 0.27, 0.2).lerp(Color(0.75, 0.72, 0.7), r.randf())))
	# Chapeau : large chapeau de paille pour les familles prudentes, bonnet sombre pour les nouveaux venus
	if f.profile == "prudent":
		var brim := CylinderMesh.new()
		brim.top_radius = 0.3
		brim.bottom_radius = 0.32
		brim.height = 0.03
		_part(head, brim, Vector3(0, 0.15, 0), w.mat(Color(0.88, 0.78, 0.5)))
		var crown := CylinderMesh.new()
		crown.top_radius = 0.1
		crown.bottom_radius = 0.13
		crown.height = 0.12
		_part(head, crown, Vector3(0, 0.22, 0), w.mat(Color(0.85, 0.74, 0.46)))
	else:
		var cap := SphereMesh.new()
		cap.radius = 0.14
		cap.height = 0.18
		_part(head, cap, Vector3(0, 0.12, 0), w.mat(Color(0.2, 0.2, 0.24).lerp(Color(0.45, 0.15, 0.12), r.randf() * 0.6)))
	# Panier de poissons (porté sur le dos au retour de la pêche)
	basket = Node3D.new()
	basket.position = Vector3(0, 0.28, -0.24)
	torso.add_child(basket)
	var bk := CylinderMesh.new()
	bk.top_radius = 0.16
	bk.bottom_radius = 0.12
	bk.height = 0.28
	_part(basket, bk, Vector3.ZERO, w.mat(Color(0.6, 0.45, 0.25)))
	for k in 3:
		var fishm := BoxMesh.new()
		fishm.size = Vector3(0.05, 0.16, 0.04)
		_part(basket, fishm, Vector3(-0.06 + k * 0.06, 0.16, 0), w.mat(Color(0.72, 0.76, 0.78)), Vector3(0, 0, 0.3 - k * 0.3))
	basket.visible = false
	# Étiquettes
	name_label = Label3D.new()
	name_label.text = f.nom
	name_label.font_size = 44
	name_label.pixel_size = 0.008
	name_label.outline_size = 10
	name_label.modulate = col.lightened(0.35)
	name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_label.no_depth_test = true
	name_label.position = Vector3(0, 1.75, 0)
	name_label.visibility_range_end = 70.0
	body.add_child(name_label)
	bubble = Label3D.new()
	bubble.font_size = 40
	bubble.pixel_size = 0.008
	bubble.outline_size = 10
	bubble.outline_modulate = Color(0.05, 0.08, 0.1, 0.95)
	bubble.modulate = Color(1, 1, 0.92)
	bubble.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	bubble.no_depth_test = true
	bubble.autowrap_mode = TextServer.AUTOWRAP_WORD
	bubble.width = 520
	bubble.position = Vector3(0, 2.3, 0)
	bubble.visible = false
	bubble.visibility_range_end = 60.0   # illisible de plus loin ; le Journal garde tout
	bubble.render_priority = 10
	bubble.outline_render_priority = 9
	body.add_child(bubble)
	# --- Barque à rames (indépendante du personnage)
	boat = Node3D.new()
	boat.scale = Vector3.ONE * 1.35
	w.add_child(boat)
	var hull := MeshInstance3D.new()
	hull.mesh = hull_mesh()
	var hmat := StandardMaterial3D.new()
	hmat.albedo_color = Color(0.5, 0.35, 0.22).lerp(Color(0.62, 0.5, 0.38), r.randf())
	hmat.roughness = 0.85
	hmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	hull.material_override = hmat
	boat.add_child(hull)
	var stripe := BoxMesh.new()
	stripe.size = Vector3(0.04, 0.08, 1.7)
	for side in [-1.0, 1.0]:
		_part(boat, stripe, Vector3(side * 0.56, 0.14, 0), w.mat(col))
	var seat := BoxMesh.new()
	seat.size = Vector3(1.0, 0.05, 0.28)
	_part(boat, seat, Vector3(0, 0.0, -0.15), w.mat(Color(0.42, 0.3, 0.2)))
	_part(boat, seat, Vector3(0, 0.0, 0.85), w.mat(Color(0.42, 0.3, 0.2)))
	var oar := Node3D.new()
	for side in [-1.0, 1.0]:
		var piv := Node3D.new()
		piv.position = Vector3(side * 0.58, 0.2, 0.05)
		boat.add_child(piv)
		var shaft := CylinderMesh.new()
		shaft.top_radius = 0.025
		shaft.bottom_radius = 0.025
		shaft.height = 2.1
		_part(piv, shaft, Vector3(side * 0.75, 0, 0), w.mat(Color(0.6, 0.48, 0.32)), Vector3(0, 0, PI / 2.0))
		var blade := BoxMesh.new()
		blade.size = Vector3(0.45, 0.03, 0.16)
		_part(piv, blade, Vector3(side * 1.65, 0, 0), w.mat(Color(0.55, 0.42, 0.28)))
		if side < 0:
			oar_l = piv
		else:
			oar_r = piv
	oar.queue_free()
	# Sillage
	wake = CPUParticles3D.new()
	var wq := QuadMesh.new()
	wq.size = Vector2(0.5, 0.5)
	wq.orientation = PlaneMesh.FACE_Y
	var wm := StandardMaterial3D.new()
	wm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wm.vertex_color_use_as_albedo = true
	wq.material = wm
	wake.mesh = wq
	wake.amount = 26
	wake.lifetime = 2.2
	wake.local_coords = false
	wake.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	wake.emission_box_extents = Vector3(0.35, 0, 0.1)
	wake.direction = Vector3(0, 0, -1)
	wake.spread = 30.0
	wake.initial_velocity_min = 0.2
	wake.initial_velocity_max = 0.5
	wake.gravity = Vector3.ZERO
	var wc := Curve.new()
	wc.add_point(Vector2(0, 0.6))
	wc.add_point(Vector2(1, 2.6))
	wake.scale_amount_curve = wc
	var wg := Gradient.new()
	wg.set_color(0, Color(0.95, 0.97, 1.0, 0.55))
	wg.set_color(1, Color(0.9, 0.95, 1.0, 0.0))
	wake.color_ramp = wg
	wake.position = Vector3(0, 0.02, -1.4)
	wake.emitting = false
	boat.add_child(wake)
	catch_label = Label3D.new()
	catch_label.font_size = 48
	catch_label.pixel_size = 0.012
	catch_label.outline_size = 12
	catch_label.modulate = Color(1.0, 0.85, 0.4)
	catch_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	catch_label.no_depth_test = true
	catch_label.position = Vector3(0, 2.7, 0)
	catch_label.visible = false
	boat.add_child(catch_label)
	# Filet : disque de mailles avec une ralingue de flotteurs
	net = Node3D.new()
	w.add_child(net)
	net_mat = StandardMaterial3D.new()
	net_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	net_mat.albedo_color = Color(0.95, 0.95, 0.88, 0.25)
	net_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var disc := CylinderMesh.new()
	disc.top_radius = 1.0
	disc.bottom_radius = 1.0
	disc.height = 0.01
	disc.radial_segments = 24
	_part(net, disc, Vector3.ZERO, net_mat)
	var rim := TorusMesh.new()
	rim.inner_radius = 0.96
	rim.outer_radius = 1.04
	rim.rings = 24
	rim.ring_segments = 4
	_part(net, rim, Vector3.ZERO, w.mat(Color(0.95, 0.92, 0.85)))
	for k in 10:
		var fl := SphereMesh.new()
		fl.radius = 0.07
		fl.height = 0.14
		var ang: float = TAU * k / 10.0
		_part(net, fl, Vector3(cos(ang), 0.03, sin(ang)), w.mat(Color(0.95, 0.5, 0.15)))
	net.visible = false
	# --- Lieux
	var d: Dictionary = w.docks[f.village_index]
	var side2: float = -1.0 if f.slot % 2 == 0 else 1.0
	var along: float = 0.25 + 0.2 * float(f.slot / 2)
	var perp := Vector3(d["dir"].z, 0, -d["dir"].x)
	mooring = (d["base"] as Vector3).lerp(d["end"], 0.45 + along) + perp * side2 * 2.1
	mooring.y = 0.0
	var a: float = Geo.VILLAGE_ANGLES[f.village_index] + r.randf_range(-0.7, 0.7)
	spot = Geo.ring(a, r.randf_range(0.2, 0.6))
	var doors: Array = w.houses[f.village_index]
	home = Geo.on_ground(doors[f.slot % doors.size()])
	idle_goal = home
	position = home
	_last_pos = position
	_place_boat_moored()
	if s.fishing != null:
		rig = AnglerRig.new()
		rig.name = "Canne_" + f.nom
		w.add_child(rig)
		rig.setup(self, s.fishing, w.fx, w.fish_mm.mesh)
		rig.state_shown.connect(_on_fishing_state)


func _place_boat_moored() -> void:
	var d: Dictionary = world.docks[f.village_index]
	boat.position = Vector3(mooring.x, Geo.water_level, mooring.z)
	boat.rotation.y = atan2(d["dir"].x, d["dir"].z)


func say(text: String) -> void:
	var t := text.strip_edges()
	if t.length() > 110:
		t = t.substr(0, 107) + "…"
	bubble.text = "« " + t + " »"
	bubble.visible = true
	_bubble_until = Time.get_ticks_msec() / 1000.0 + 4.5


func _dock_end() -> Vector3:
	return world.docks[f.village_index]["end"]


func _dock_base() -> Vector3:
	return world.docks[f.village_index]["base"]


func _walk_to(target: Vector3) -> void:
	var from := position
	path = PackedVector3Array()
	if Geo.ell_d(from.x, from.z) < 1.05:
		path.append(_dock_base())
		from = _dock_base()
	path.append_array(Geo.land_path(from, target))


func _to_dock() -> void:
	_walk_to(_dock_base())
	path.append(_dock_end())


# ---------------------------------------------------------------------------
# COMPORTEMENT ET ANIMATION
# ---------------------------------------------------------------------------

## Appelé à chaque image avec le temps simulé écoulé (en jours) et le temps réel écoulé (en secondes).
func step(dt_days: float, council_goal: Variant, real_dt: float = 0.016) -> void:
	var now: float = Time.get_ticks_msec() / 1000.0
	if bubble.visible and now > _bubble_until:
		bubble.visible = false
	if f.busy and not bubble.visible:
		bubble.text = "…"
		bubble.visible = true
		_bubble_until = now + 0.5
	name_label.visible = world.get_meta("show_names", true)

	if rig != null:
		_step_live(dt_days, council_goal, real_dt, now)
		return
	if f.trip_id != seen_trip:
		seen_trip = f.trip_id
		phase = Phase.TO_DOCK
		_to_dock()
		catch_label.visible = false
		net.visible = false
		basket.visible = false

	at_council = false
	if phase == Phase.IDLE:
		var goal: Vector3 = council_goal if council_goal != null else home
		if goal.distance_to(idle_goal) > 0.5:
			idle_goal = goal
			_walk_to(goal)
		at_council = council_goal != null and path.is_empty()
	_move(dt_days)
	_animate(real_dt, now)


# ---------------------------------------------------------------------------
# PÊCHE RÉALISTE : l'avatar suit les états annoncés par FishingSystem
# ---------------------------------------------------------------------------

func _on_fishing_state(st: int, info: Dictionary) -> void:
	_move_left = float(info["duree"])
	if st in range(Angler.St.IDLE, Angler.St.REST + 1) and phase != Phase.FISHING:
		# En accéléré, plusieurs étapes passent en une image : se recaler sur la place annoncée
		var at: Vector3 = info["pos"]
		path.clear()
		position = Vector3(at.x, Geo.water_level, at.z)
		_last_pos = position
	match st:
		Angler.St.WALK_OUT:
			phase = Phase.TO_DOCK
			_to_dock()
			catch_label.visible = false
			basket.visible = false
		Angler.St.ROW_OUT, Angler.St.RELOCATE, Angler.St.ROW_BACK, Angler.St.ROW_MARKET:
			if phase == Phase.TO_DOCK:
				position = Vector3(mooring.x, Geo.water_level, mooring.z)
			elif phase in [Phase.ERRAND, Phase.TRADING]:     # il remonte dans la barque laissée au quai de la Halle
				position = Vector3(boat.position.x, Geo.water_level, boat.position.z)
			phase = Phase.ROW_BACK if st == Angler.St.ROW_BACK else Phase.ROW_OUT
			catch_label.visible = false
			path = PackedVector3Array([mooring if st == Angler.St.ROW_BACK else info["cible"]])
		Angler.St.DOCKED:
			if world.live_market:
				_go_home(float(info["vivier"]) > 0.5)
			else:
				basket.visible = float(info["kg"]) > 0.0
				_leave_boat()
		Angler.St.WALK_STALL:
			_walk_to_stall(int(info["etal"]), info["cible"], float(info["vivier"]) > 0.5)
		Angler.St.TRADE, Angler.St.INN:
			phase = Phase.TRADING
			_ease = 0.0
			path.clear()
			var at2 := Geo.stall_spot(int(info["etal"]), f.id)
			position = Vector3(at2.x, position.y, at2.z)
			_last_pos = position
			_face = _stall_center(int(info["etal"]))
			basket.visible = float(info["vivier"]) > 0.5 and st == Angler.St.TRADE
		Angler.St.WALK_QUAY:
			phase = Phase.ERRAND
			_ease = 0.0
			basket.visible = float(info["vivier"]) > 0.5
			path = PackedVector3Array([info["cible"], _beside_boat()])
		Angler.St.LAND:
			phase = Phase.FISHING
			catch_label.text = "+%d kg" % int(round(float(info["kg"])))
			catch_label.visible = true
		_:
			phase = Phase.FISHING
			if st == Angler.St.WINDUP:
				catch_label.visible = false


## Sur le quai de la Halle, à hauteur de sa barque.
func _beside_boat() -> Vector3:
	var b := Geo.market_berth(f.id)
	var q := Geo.market_point(0.0, 0.0)
	var out := (Geo.market_point(0.0, 1.0) - q)
	return q + out * (b - q).dot(out)


func _stall_center(stall: int) -> Vector3:
	match stall:
		Tuning.SHOP:
			return Geo.market_point(-10.6, -1.8)
		Tuning.INN:
			return Geo.market_point(11.2, -1.8)
	return world.hub.stalls[stall].origin


func _walk_to_stall(stall: int, to: Vector3, loaded: bool) -> void:
	basket.visible = loaded
	catch_label.visible = false
	_ease = 0.0
	if stall >= Tuning.VILLAGE_STALL and stall < Tuning.SHOP:
		if phase == Phase.ROW_BACK:                 # il débarque chez lui
			_place_boat_moored()
			position = _dock_end()
			path = PackedVector3Array([_dock_base()])
			path.append_array(Geo.land_path(_dock_base(), to))
		else:
			_walk_to(to)
	elif phase == Phase.TRADING or phase == Phase.ERRAND:
		path = PackedVector3Array([to])
	else:                                           # il débarque à la Halle
		var berth := Geo.market_berth(f.id)
		boat.position = Vector3(berth.x, boat.position.y, berth.z)
		position = _beside_boat()
		path = PackedVector3Array([Geo.market_point(0.0, -7.4), to])
	phase = Phase.ERRAND
	_last_pos = position


## Journée finie : il rentre chez lui, son poisson invendu sur le dos.
func _go_home(loaded: bool) -> void:
	basket.visible = loaded
	catch_label.visible = false
	if phase in [Phase.ROW_BACK, Phase.ROW_OUT, Phase.FISHING]:
		_place_boat_moored()
		position = _dock_end()
	elif boat.position.distance_to(mooring) > 3.0:
		_place_boat_moored()
	phase = Phase.IDLE
	_ease = 0.0
	idle_goal = Vector3(1e6, 0, 0)


func _leave_boat() -> void:
	phase = Phase.TO_MARKET
	_place_boat_moored()
	catch_label.visible = false
	position = _dock_end()
	path = PackedVector3Array([_dock_base()])
	path.append_array(Geo.land_path(_dock_base(), world.markets[f.village_index]))


func _step_live(dt_days: float, council_goal: Variant, dt: float, now: float) -> void:
	at_council = false
	if phase == Phase.IDLE:
		var goal: Vector3 = council_goal if council_goal != null else home
		if goal.distance_to(idle_goal) > 0.5:
			idle_goal = goal
			_walk_to(goal)
		at_council = council_goal != null and path.is_empty()
	match phase:
		Phase.FISHING:
			pass
		Phase.TRADING:
			_fix_height(false)
			rotation.y = lerp_angle(rotation.y, atan2(_face.x - position.x, _face.z - position.z), 1.0 - exp(-dt * 7.0))
		Phase.TO_DOCK, Phase.ROW_OUT, Phase.ROW_BACK, Phase.ERRAND:
			# Le trajet dure exactement ce que dit la simulation
			var total := 0.0
			var p := position
			for q in path:
				total += Vector2(q.x - p.x, q.z - p.z).length()
				p = q
			var share: float = clampf(dt_days / maxf(_move_left, 0.00001), 0.0, 1.0)
			_move_left -= dt_days
			_advance_path(total * share)
			_fix_height(phase in [Phase.ROW_OUT, Phase.ROW_BACK])
		_:
			_advance_path(WALK * dt_days)
			_fix_height(false)
			if path.is_empty() and phase == Phase.TO_MARKET:
				phase = Phase.IDLE
				basket.visible = false
				idle_goal = Vector3(1e6, 0, 0)
	_float_boat(dt)
	if phase == Phase.FISHING:
		wake.emitting = false
		_last_pos = position
		oar_l.rotation = oar_l.rotation.lerp(Vector3(0, 1.25, 0.05), 0.15)
		oar_r.rotation = oar_r.rotation.lerp(Vector3(0, -1.25, -0.05), 0.15)
	elif phase == Phase.TRADING:
		wake.emitting = false
		_last_pos = position
		_speed = 0.0
		_blend_pose(AnglerPose.target(rig.state, rig.progress(), now, 0.0, rig.energy, f.id), 1.0 - exp(-dt * float(Tuning.FX["fondu_pose"])))
	else:
		head.rotation = head.rotation.lerp(Vector3.ZERO, 0.2)
		torso.rotation.z = lerpf(torso.rotation.z, 0.0, 0.2)
		_animate_eased(dt, now)
	rig.step(dt_days, dt)


func _blend_pose(goal: PackedFloat32Array, k: float) -> void:
	hips.position.y = lerpf(hips.position.y, goal[AnglerPose.HIPS_Y], k)
	body.position = body.position.lerp(Vector3.ZERO, k)
	body.rotation.y = lerp_angle(body.rotation.y, 0.0, k)
	torso.rotation = torso.rotation.lerp(Vector3(goal[AnglerPose.TORSO_X], 0, goal[AnglerPose.TORSO_Z]), k)
	arm_l.rotation = arm_l.rotation.lerp(Vector3(goal[AnglerPose.ARM_L_X], 0, goal[AnglerPose.ARM_L_Z]), k)
	arm_r.rotation = arm_r.rotation.lerp(Vector3(goal[AnglerPose.ARM_R_X], 0, goal[AnglerPose.ARM_R_Z]), k)
	leg_l.rotation.x = lerpf(leg_l.rotation.x, goal[AnglerPose.LEG_L], k)
	leg_r.rotation.x = lerpf(leg_r.rotation.x, goal[AnglerPose.LEG_R], k)
	head.rotation = head.rotation.lerp(Vector3(goal[AnglerPose.HEAD_X], goal[AnglerPose.HEAD_Y], 0), k)


## Même animation que d'habitude (marche, rame, repos), en fondu depuis la pose d'avant quand il vient de changer d'activité.
func _animate_eased(dt: float, now: float) -> void:
	if _ease >= 1.0:
		_animate(dt, now)
		return
	var from: Array = [hips.position.y, torso.rotation, arm_l.rotation, arm_r.rotation, leg_l.rotation.x, leg_r.rotation.x]
	_animate(dt, now)
	_ease = minf(1.0, _ease + dt * 2.5)
	var k: float = 1.0 - exp(-dt * lerpf(8.0, 60.0, _ease))
	hips.position.y = lerpf(from[0], hips.position.y, k)
	torso.rotation = (from[1] as Vector3).lerp(torso.rotation, k)
	arm_l.rotation = (from[2] as Vector3).lerp(arm_l.rotation, k)
	arm_r.rotation = (from[3] as Vector3).lerp(arm_r.rotation, k)
	leg_l.rotation.x = lerpf(from[4], leg_l.rotation.x, k)
	leg_r.rotation.x = lerpf(from[5], leg_r.rotation.x, k)


func _advance_path(budget: float) -> void:
	while budget > 0.0 and path.size() > 0:
		var t: Vector3 = path[0]
		var flat := Vector3(t.x - position.x, 0, t.z - position.z)
		var dist: float = flat.length()
		if dist <= budget + 0.0001:
			position = Vector3(t.x, position.y, t.z)
			path.remove_at(0)
			budget -= dist
			continue
		rotation.y = lerp_angle(rotation.y, atan2(flat.x, flat.z), 0.35)
		position += flat / dist * budget
		return


## La barque épouse la houle ; elle penche vers le poisson pendant un combat.
func _float_boat(dt: float) -> void:
	var aboard: bool = phase == Phase.ROW_OUT or phase == Phase.ROW_BACK or phase == Phase.FISHING
	if aboard:
		boat.position.x = position.x
		boat.position.z = position.z
		if phase != Phase.FISHING:
			boat.rotation.y = rotation.y
	var y: float = Geo.water_level + WaveField.height(boat.position.x, boat.position.z) * 0.8 + 0.10
	boat.position.y = lerpf(boat.position.y, y, 1.0 - exp(-dt * 8.0))
	var s := WaveField.slope(boat.position.x, boat.position.z).rotated(boat.rotation.y)
	var heel: float = 0.0
	if phase == Phase.FISHING and rig.state == Angler.St.FIGHT:
		var to := rig.facing() - boat.position
		heel = clampf(rig.tension, 0.0, 1.2) * 0.13 * signf(boat.global_transform.basis.x.dot(to))
	boat.rotation.x = lerpf(boat.rotation.x, clampf(s.y, -0.3, 0.3), 1.0 - exp(-dt * 5.0))
	boat.rotation.z = lerpf(boat.rotation.z, clampf(-s.x - heel, -0.35, 0.35), 1.0 - exp(-dt * 5.0))
	if aboard:
		position.y = boat.position.y


func _move(dt_days: float) -> void:
	var rowing: bool = phase == Phase.ROW_OUT or phase == Phase.ROW_BACK
	if phase == Phase.FISHING:
		wait_left -= dt_days
		var k: float = 1.0 - wait_left / fish_total
		# le filet s'étale puis se resserre quand on le relève
		var spread: float = sin(clampf(k, 0.0, 1.0) * PI) * 2.2 + 0.2
		net.position = boat.position + Vector3(0, 0.04, 0) + boat.global_transform.basis.x * 1.6
		net.scale = Vector3(spread, 1.0, spread)
		if wait_left <= 0.0:
			phase = Phase.ROW_BACK
			net.visible = false
			basket.visible = f.last_catch > 0
			path = PackedVector3Array([mooring])
		boat.position.y = Geo.water_level + sin(Time.get_ticks_msec() / 700.0) * 0.04
		position.y = boat.position.y
		return
	var budget: float = (ROW if rowing else WALK) * dt_days
	while budget > 0.0 and path.size() > 0:
		var target: Vector3 = path[0]
		var p := position
		var flat := Vector3(target.x - p.x, 0, target.z - p.z)
		var dist: float = flat.length()
		if dist < 0.001:
			path.remove_at(0)
			continue
		var stepd: float = minf(budget, dist)
		var np: Vector3 = p + flat / dist * stepd
		rotation.y = lerp_angle(rotation.y, atan2(flat.x, flat.z), 0.35)
		budget -= stepd
		if dist <= stepd + 0.0001:
			np = Vector3(target.x, np.y, target.z)
			path.remove_at(0)
		position = np
	_fix_height(rowing)
	if rowing:
		boat.position = Vector3(position.x, Geo.water_level + sin(Time.get_ticks_msec() / 600.0) * 0.03, position.z)
		boat.rotation.y = rotation.y
	if path.is_empty():
		_arrived()


func _fix_height(rowing: bool) -> void:
	if rowing:
		position.y = Geo.water_level
		return
	var d: float = Geo.ell_d(position.x, position.z)
	if d < 1.1:
		position.y = Geo.DECK_Y + 0.06
	else:
		position.y = Geo.height(position.x, position.z)


func _arrived() -> void:
	match phase:
		Phase.TO_DOCK:
			phase = Phase.ROW_OUT
			position = Vector3(mooring.x, Geo.water_level, mooring.z)
			path = PackedVector3Array([spot])
		Phase.ROW_OUT:
			phase = Phase.FISHING
			wait_left = FISH_TIME
			fish_total = FISH_TIME
			net.visible = true
			world.splash(boat.position + boat.global_transform.basis.x * 1.6, true)
			catch_label.text = "+%d kg" % int(f.last_catch)
			catch_label.visible = true
		Phase.ROW_BACK:
			phase = Phase.TO_MARKET
			_place_boat_moored()
			catch_label.visible = false
			position = _dock_end()
			path = PackedVector3Array([_dock_base()])
			path.append_array(Geo.land_path(_dock_base(), world.markets[f.village_index]))
		Phase.TO_MARKET:
			phase = Phase.IDLE
			basket.visible = false
			idle_goal = Vector3(1e6, 0, 0)
		_:
			pass


func _animate(dt: float, now: float) -> void:
	var moved: float = Vector2(position.x - _last_pos.x, position.z - _last_pos.z).length()
	_last_pos = position
	_speed = lerpf(_speed, moved / maxf(dt, 0.001), 0.2)
	var rowing: bool = phase == Phase.ROW_OUT or phase == Phase.ROW_BACK
	var in_boat: bool = rowing or phase == Phase.FISHING
	wake.emitting = rowing and _speed > 0.5
	if in_boat:
		# Assis dans la barque, face à l'arrière comme un vrai rameur
		body.position = Vector3(0, 0.22, -0.2)
		body.rotation.y = PI if rowing else 0.0
		leg_l.rotation.x = -1.35
		leg_r.rotation.x = -1.35
		hips.position.y = 0.3
		if rowing:
			_row += dt * clampf(_speed * 0.25, 2.5, 6.0)
			var s: float = sin(_row)
			arm_l.rotation = Vector3(-1.2 - s * 0.45, 0, 0.15)
			arm_r.rotation = Vector3(-1.2 - s * 0.45, 0, -0.15)
			torso.rotation.x = s * 0.18
			oar_l.rotation = Vector3(0, s * 0.6, 0.25 + cos(_row) * 0.15)
			oar_r.rotation = Vector3(0, -s * 0.6, -0.25 - cos(_row) * 0.15)
		else:
			# Lancer puis relever le filet
			var k: float = 1.0 - wait_left / fish_total
			var pull: float = sin(now * 5.0) * 0.5 + 0.5
			arm_l.rotation = Vector3(-1.6 + pull * 0.6 * k, 0, 0.3)
			arm_r.rotation = Vector3(-1.6 + pull * 0.6 * k, 0, -0.3)
			torso.rotation.x = 0.25 + pull * 0.15
			body.rotation.y = PI / 2.0
			oar_l.rotation = Vector3(0, 0.9, 0.05)
			oar_r.rotation = Vector3(0, -0.9, -0.05)
		return
	body.position = Vector3.ZERO
	body.rotation.y = 0.0
	hips.position.y = 0.58
	oar_l.rotation = Vector3(0, 1.3, 0.05)
	oar_r.rotation = Vector3(0, -1.3, -0.05)
	if _speed > 0.3:
		# Marche : fréquence limitée pour rester lisible même en accéléré
		_gait += dt * clampf(_speed * 0.55, 3.0, 11.0)
		var s2: float = sin(_gait)
		leg_l.rotation.x = s2 * 0.6
		leg_r.rotation.x = -s2 * 0.6
		arm_l.rotation = Vector3(-s2 * 0.5, 0, 0.08)
		arm_r.rotation = Vector3(s2 * 0.5, 0, -0.08)
		torso.rotation.x = 0.06
		hips.position.y = 0.58 + absf(cos(_gait)) * 0.03
	else:
		# Au repos : légère respiration ; au conseil, face au feu, et geste quand il parle
		leg_l.rotation.x = lerpf(leg_l.rotation.x, 0.0, 0.2)
		leg_r.rotation.x = lerpf(leg_r.rotation.x, 0.0, 0.2)
		var breathe: float = sin(now * 1.6 + f.id) * 0.03
		torso.rotation.x = breathe
		arm_l.rotation = Vector3(breathe, 0, 0.1)
		arm_r.rotation = Vector3(-breathe, 0, -0.1)
		if bubble.visible and bubble.text != "…":
			arm_r.rotation = Vector3(-1.1 + sin(now * 4.0) * 0.35, 0, -0.35)
			head.rotation.x = sin(now * 3.0) * 0.08
		if at_council:
			var fp: Vector3 = world.fire_pos()
			rotation.y = lerp_angle(rotation.y, atan2(fp.x - position.x, fp.z - position.z), 0.1)
