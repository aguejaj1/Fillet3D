class_name MarketHub
extends Node3D
## La Halle de Vellmor et les étals de village en 3D : quai, étals rivaux, comptoir, auberge, badauds.
## Purement visuel et piloté par les signaux de MarketSystem et TradeSystem : les caisses se remplissent, l'ardoise
## change, un fanion annonce une commande et la foule grossit quand il se passe quelque chose.

const FISH_COLORS := {"perche": Color(0.60, 0.68, 0.30), "brochet": Color(0.40, 0.52, 0.32), "carpe": Color(0.80, 0.58, 0.28), "truite": Color(0.80, 0.74, 0.70)}
const AWNING: Array[Color] = [Color("3f7f93"), Color("a8573a"), Color("6d8a4a")]
const CHALK := Color(0.93, 0.94, 0.90)
const UP := Color(0.62, 0.90, 0.62)
const DOWN := Color(1.0, 0.62, 0.52)
const TRAY_FISH := 5
const CRATES := 10
const PEOPLE := 16

var world: WorldBuilder
var stalls: Array[Transform3D] = []        ## repère de chaque étal (z vers le client)
var boards: Array = []                     ## par étal : espèce -> [nom, prix]
var flags: Array[Node3D] = []              ## fanion de commande
var flag_text: Array[Label3D] = []
var coins: Array[CPUParticles3D] = []
var crate_mm: MultiMesh
var heap_mm: MultiMesh
var fish_mm: MultiMesh
var body_mm: MultiMesh
var head_mm: MultiMesh
var title: Label3D
var fills := PackedFloat32Array()
var bustle: float = 0.0                    ## agitation du marché, 0..1 (ventes récentes)
var _morning: Array = []                   ## prix affichés le matin, pour les flèches
var _people: Array = []                    ## {pos, goal, wait, phase}
var _crowd: float = 0.0
var _t: float = 0.0


# ---------------------------------------------------------------------------
# CONSTRUCTION
# ---------------------------------------------------------------------------

## Point de la place dans le repère du monde (x le long de la rive, z vers le lac).
func _at(x: float, z: float) -> Vector3:
	return Geo.on_ground(Geo.market_point(x, -z))


func build(w: WorldBuilder) -> void:
	world = w
	var out := Geo.market_point(0.0, 1.0) - Geo.market_point(0.0, 0.0)
	var face: float = atan2(-out.x, -out.z)
	_quay()
	for i in Tuning.STALLS.size():
		var t: Transform3D
		if i < Tuning.HUB_STALLS:
			var spot := Geo.market_point([-4.6, 0.0, 4.6][i], [1.2, 2.2, 1.2][i])
			t = Transform3D(Basis(Vector3.UP, face), Geo.on_ground(spot + out * 1.55))
			_hub_stall(i, t)
		else:
			var mk: Vector3 = w.markets[i - Tuning.VILLAGE_STALL]
			t = Transform3D(Basis(Vector3.UP, atan2(-mk.x, -mk.z)), mk)
		stalls.append(t)
		fills.append(0.0)
		_board(i, t)
		_flag(i, t)
	_shop(face)
	_inn(face)
	_square()
	crate_mm = _multi(_crate_mesh(), CRATES * stalls.size(), false)
	heap_mm = _multi(_heap_mesh(), CRATES * stalls.size(), true)
	fish_mm = _multi(w.fish_mm.mesh, TRAY_FISH * 4 * stalls.size(), true)
	body_mm = _multi(_body_mesh(), PEOPLE + Tuning.HUB_STALLS, true)
	head_mm = _multi(_head_mesh(), PEOPLE + Tuning.HUB_STALLS, true)
	var r := RandomNumberGenerator.new()
	r.seed = 77
	for k in PEOPLE:
		_people.append({"pos": _stroll(r), "goal": _stroll(r), "wait": r.randf() * 4.0, "phase": r.randf() * TAU, "yaw": 0.0})
		body_mm.set_instance_color(k, [Color(0.52, 0.36, 0.30), Color(0.34, 0.42, 0.50), Color(0.55, 0.50, 0.36), Color(0.42, 0.30, 0.42), Color(0.36, 0.46, 0.36)][k % 5].lightened(r.randf() * 0.15))
		head_mm.set_instance_color(k, Color(0.90, 0.74, 0.60).lerp(Color(0.60, 0.42, 0.30), r.randf()))
	for i in Tuning.HUB_STALLS:       # les marchands, derrière leur comptoir
		var at := stalls[i] * Vector3(0.3, 0.0, -0.85)
		var tr := Transform3D(stalls[i].basis, at)
		body_mm.set_instance_transform(PEOPLE + i, tr)
		head_mm.set_instance_transform(PEOPLE + i, tr)
		body_mm.set_instance_color(PEOPLE + i, AWNING[i].lightened(0.25))
		head_mm.set_instance_color(PEOPLE + i, Color(0.88, 0.70, 0.56))
	for i in stalls.size():
		_fill_stall(i, 0.0, {})


func _multi(mesh: Mesh, n: int, tinted: bool) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = n
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = tinted
	m.roughness = 0.8
	if not tinted:
		m.albedo_color = Color(0.60, 0.46, 0.30)
	node.material_override = m
	add_child(node)
	for k in n:
		mm.set_instance_transform(k, _nowhere())
		mm.set_instance_color(k, Color.WHITE)
	return mm


static func _nowhere() -> Transform3D:
	return Transform3D(Basis().scaled(Vector3.ONE * 0.001), Vector3(0, -60, 0))


func _crate_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for part in [[Vector3(0.74, 0.05, 0.52), Vector3(0, 0.03, 0)], [Vector3(0.74, 0.26, 0.05), Vector3(0, 0.15, 0.24)],
			[Vector3(0.74, 0.26, 0.05), Vector3(0, 0.15, -0.24)], [Vector3(0.05, 0.26, 0.52), Vector3(0.35, 0.15, 0)], [Vector3(0.05, 0.26, 0.52), Vector3(-0.35, 0.15, 0)]]:
		var b := BoxMesh.new()
		b.size = part[0]
		st.append_from(b, 0, Transform3D(Basis(), part[1]))
	return st.commit()


func _heap_mesh() -> Mesh:
	var s := SphereMesh.new()
	s.radius = 0.32
	s.height = 0.28
	s.radial_segments = 10
	s.rings = 4
	return s


func _body_mesh() -> Mesh:
	var c := CapsuleMesh.new()
	c.radius = 0.24
	c.height = 1.25
	c.radial_segments = 10
	c.rings = 4
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.append_from(c, 0, Transform3D(Basis(), Vector3(0, 0.82, 0)))
	for side in [-1.0, 1.0]:
		var a := CapsuleMesh.new()
		a.radius = 0.075
		a.height = 0.66
		a.radial_segments = 6
		a.rings = 2
		st.append_from(a, 0, Transform3D(Basis(Vector3.RIGHT, -0.35), Vector3(side * 0.27, 0.98, 0.10)))
	var cap := SphereMesh.new()          # bonnet, de la couleur du manteau
	cap.radius = 0.20
	cap.height = 0.26
	cap.radial_segments = 10
	cap.rings = 4
	st.append_from(cap, 0, Transform3D(Basis(), Vector3(0, 1.74, -0.02)))
	return st.commit()


func _head_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var s := SphereMesh.new()
	s.radius = 0.18
	s.height = 0.38
	s.radial_segments = 10
	s.rings = 5
	st.append_from(s, 0, Transform3D(Basis(), Vector3(0, 1.62, 0)))
	return st.commit()


func _quay() -> void:
	var a := Geo.market_point(0.0, -7.4)
	var b := Geo.market_point(0.0, -18.0)
	a.y = Geo.DECK_Y
	b.y = Geo.DECK_Y
	var dir := (b - a).normalized()
	var yaw: float = atan2(dir.x, dir.z)
	var len_: float = a.distance_to(b)
	for k in int(len_ / 0.45):
		var shade: float = 0.04 * sin(k * 2.3)
		world.box(self, Vector3(2.3, 0.12, 0.4), a.lerp(b, (k + 0.5) * 0.45 / len_), Color(0.54 + shade, 0.40 + shade, 0.27 + shade), yaw)
	for k in 6:
		for side in [-1.05, 1.05]:
			var p: Vector3 = a.lerp(b, k / 5.0) + Vector3(dir.z, 0, -dir.x) * side
			world.cyl(self, 0.11, 0.12, 2.6, p + Vector3(0, -0.8, 0), Color(0.36, 0.27, 0.18), 6)
	_lantern(b + Vector3(dir.z, 0, -dir.x) * 1.0)
	_lantern(_at(-3.0, 6.0))
	_lantern(_at(3.0, 6.0))


func _lantern(p: Vector3) -> void:
	world.cyl(self, 0.05, 0.07, 2.4, p + Vector3(0, 1.2, 0), Color(0.28, 0.22, 0.16), 6)
	var s := SphereMesh.new()
	s.radius = 0.17
	s.height = 0.34
	var mi := MeshInstance3D.new()
	mi.mesh = s
	mi.material_override = world.lamp_mat
	mi.position = p + Vector3(0, 2.5, 0)
	add_child(mi)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.72, 0.4)
	l.omni_range = 9.0
	l.light_energy = 0.0
	l.position = p + Vector3(0, 2.6, 0)
	add_child(l)
	world.lanterns.append(l)


func _hub_stall(i: int, t: Transform3D) -> void:
	var s := Node3D.new()
	s.transform = t
	add_child(s)
	var col := AWNING[i]
	world.box(s, Vector3(3.0, 0.85, 0.95), Vector3(0, 0.42, 0), Color(0.56, 0.42, 0.28))
	world.box(s, Vector3(3.1, 0.08, 1.1), Vector3(0, 0.89, 0), Color(0.68, 0.54, 0.38))
	for sx in [-1.5, 1.5]:
		world.box(s, Vector3(0.1, 2.5, 0.1), Vector3(sx, 1.25, -1.25), Color(0.4, 0.3, 0.2))
		world.box(s, Vector3(0.1, 2.2, 0.1), Vector3(sx, 1.1, 0.35), Color(0.4, 0.3, 0.2))
	# Auvent rayé, incliné et reculé pour laisser voir le comptoir d'en haut
	for k in 6:
		var strip := world.box(s, Vector3(0.55, 0.06, 1.45), Vector3(-1.375 + k * 0.55, 2.42, -0.78), col if k % 2 == 0 else Color(0.93, 0.90, 0.82))
		strip.rotation.x = 0.20
	var name_ := _text(s, str(Tuning.STALLS[i]["nom"]).to_upper(), Vector3(0, 2.12, 0.02), 40, CHALK)
	name_.rotation.x = 0.0
	var sign_ := world.box(s, Vector3(2.9, 0.36, 0.05), Vector3(0, 2.12, -0.02), col.darkened(0.45))
	sign_.name = "Enseigne"
	if i == 1:       # le fumoir fume
		world.box(s, Vector3(1.3, 2.3, 1.2), Vector3(0.9, 1.15, -2.4), Color(0.40, 0.34, 0.30))
		world.cyl(s, 0.16, 0.20, 1.2, Vector3(0.9, 2.8, -2.4), Color(0.32, 0.30, 0.29), 8)
		world._smoke(s, Vector3(0.9, 3.5, -2.4))
	var gold := CPUParticles3D.new()
	var q := SphereMesh.new()
	q.radius = 0.045
	q.height = 0.03
	q.radial_segments = 6
	q.rings = 2
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(1.0, 0.80, 0.28)
	gm.metallic = 0.8
	gm.roughness = 0.3
	gm.emission_enabled = true
	gm.emission = Color(0.55, 0.38, 0.08)
	q.material = gm
	gold.mesh = q
	gold.amount = 14
	gold.lifetime = 0.8
	gold.one_shot = true
	gold.explosiveness = 0.9
	gold.emitting = false
	gold.direction = Vector3(0, 1, 0.6)
	gold.spread = 28.0
	gold.initial_velocity_min = 1.6
	gold.initial_velocity_max = 2.8
	gold.gravity = Vector3(0, -7, 0)
	gold.position = Vector3(0, 1.05, 0.4)
	s.add_child(gold)
	coins.append(gold)


func _text(parent: Node3D, txt: String, pos: Vector3, px: int, col: Color) -> Label3D:
	var l := Label3D.new()
	l.text = txt
	l.font_size = px
	l.pixel_size = 0.0052
	l.outline_size = 0
	l.modulate = col
	l.position = pos
	l.shaded = false
	l.visibility_range_end = 60.0
	parent.add_child(l)
	return l


## Ardoise : une ligne par espèce, avec une flèche par rapport au matin.
func _board(i: int, t: Transform3D) -> void:
	var b := Node3D.new()
	b.transform = t * Transform3D(Basis(Vector3.UP, -0.28), Vector3(2.45, 0.0, 0.75))
	add_child(b)
	world.box(b, Vector3(1.34, 1.42, 0.06), Vector3(0, 1.0, 0), Color(0.42, 0.31, 0.20))
	world.box(b, Vector3(1.22, 1.30, 0.07), Vector3(0, 1.0, 0.01), Color(0.10, 0.13, 0.13))
	for sx in [-0.5, 0.5]:
		world.box(b, Vector3(0.07, 0.6, 0.07), Vector3(sx, 0.2, -0.05), Color(0.42, 0.31, 0.20))
	_text(b, "PRIX DU KILO", Vector3(0, 1.52, 0.055), 25, Color(1, 1, 1, 0.6))
	var rows := {}
	var y := 1.29
	for s in Tuning.FISH_PRICE:
		var l := _text(b, "", Vector3(-0.54, y, 0.055), 28, CHALK)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		var v := _text(b, "", Vector3(0.55, y, 0.055), 28, CHALK)
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		rows[s] = [l, v]
		y -= 0.225
	boards.append(rows)


func _flag(i: int, t: Transform3D) -> void:
	var f := Node3D.new()
	f.transform = t * Transform3D(Basis(), Vector3(-1.9, 0, 0.5))
	add_child(f)
	world.cyl(f, 0.04, 0.05, 3.3, Vector3(0, 1.65, 0), Color(0.35, 0.27, 0.18), 6)
	world.box(f, Vector3(0.06, 0.66, 1.05), Vector3(0, 2.9, 0.55), Color(0.86, 0.30, 0.22))
	var l := _text(f, "", Vector3(0, 3.55, 0.3), 46, Color(1.0, 0.86, 0.55))
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.outline_size = 12
	l.outline_modulate = Color(0.05, 0.08, 0.1, 0.9)
	f.visible = false
	flags.append(f)
	flag_text.append(l)


func _hut(pos: Vector3, yaw: float, size: Vector3, wall: Color, roof_col: Color) -> Node3D:
	var h := Node3D.new()
	h.position = pos
	h.rotation.y = yaw
	add_child(h)
	world.box(h, Vector3(size.x + 0.1, 0.5, size.z + 0.1), Vector3(0, 0.1, 0), Color(0.48, 0.46, 0.43))
	world.box(h, size, Vector3(0, size.y * 0.5 + 0.2, 0), wall)
	for cx in [-size.x * 0.5, size.x * 0.5]:
		world.box(h, Vector3(0.14, size.y, size.z + 0.05), Vector3(cx, size.y * 0.5 + 0.2, 0), Color(0.36, 0.25, 0.16))
	var pr := PrismMesh.new()
	pr.size = Vector3(size.z + 0.7, 1.5, size.x + 0.6)
	var roof := MeshInstance3D.new()
	roof.mesh = pr
	roof.material_override = world.mat(roof_col)
	roof.position = Vector3(0, size.y + 0.95, 0)
	roof.rotation.y = PI / 2.0
	h.add_child(roof)
	world.box(h, Vector3(0.8, 1.45, 0.08), Vector3(-size.x * 0.22, 0.95, size.z * 0.5 + 0.02), Color(0.30, 0.20, 0.12))
	var win := world.box(h, Vector3(0.8, 0.6, 0.06), Vector3(size.x * 0.22, 1.45, size.z * 0.5 + 0.02), Color.WHITE)
	win.material_override = world.window_mat
	return h


func _shop(face: float) -> void:
	var h := _hut(_at(-10.6, 1.8), face + PI * 0.5, Vector3(4.0, 2.2, 2.8), Color(0.70, 0.62, 0.50), Color(0.30, 0.38, 0.42))
	var s := _text(h, "COMPTOIR · appâts, lignes, permis", Vector3(0, 2.25, 1.47), 38, CHALK)
	s.position.y = 2.18
	for k in 4:      # rouleaux de ligne et paniers devant la porte
		world.cyl(h, 0.20, 0.20, 0.32, Vector3(0.55 + k * 0.42, 0.42, 1.9), [Color(0.80, 0.70, 0.50), Color(0.62, 0.30, 0.22), Color(0.35, 0.45, 0.50), Color(0.72, 0.62, 0.35)][k], 10)
	for k in 3:
		var rod := world.cyl(h, 0.012, 0.03, 2.6, Vector3(-1.75 + k * 0.16, 1.5, 1.55), Color(0.60, 0.44, 0.24), 5)
		rod.rotation.x = -0.12


func _inn(face: float) -> void:
	var h := _hut(_at(11.2, 1.8), face - PI * 0.5, Vector3(4.8, 2.8, 3.4), Color(0.86, 0.79, 0.66), Color(0.44, 0.24, 0.17))
	_text(h, "AUBERGE DU HÉRON", Vector3(0, 2.72, 1.78), 44, Color(0.98, 0.88, 0.62))
	world._smoke(h, Vector3(1.4, 4.6, 0))
	world.box(h, Vector3(0.45, 1.3, 0.45), Vector3(1.4, 3.9, 0), Color(0.45, 0.42, 0.40))
	world.box(h, Vector3(1.6, 0.08, 0.7), Vector3(1.2, 0.72, 2.7), Color(0.52, 0.38, 0.24))      # table et banc
	world.box(h, Vector3(1.6, 0.08, 0.3), Vector3(1.2, 0.42, 3.3), Color(0.46, 0.34, 0.22))
	for sx in [0.55, 1.85]:
		world.box(h, Vector3(0.08, 0.7, 0.6), Vector3(sx, 0.36, 2.7), Color(0.40, 0.30, 0.20))


## Dallage, beffroi et mât : la place se reconnaît de loin.
func _square() -> void:
	for ix in range(-6, 7):
		for iz in range(-1, 5):
			if absi(ix) == 6 and iz > 3:
				continue
			var p := _at(ix * 1.25 + 0.3 * sin(iz * 2.0), iz * 1.2)
			var g: float = 0.52 + 0.05 * sin(ix * 3.1 + iz * 1.7)
			world.box(self, Vector3(1.12, 0.08, 1.08), p + Vector3(0, 0.02, 0), Color(g, g * 0.95, g * 0.86), ix * 0.7)
	var b := _at(0.0, -6.4)
	for sx in [-0.7, 0.7]:
		for sz in [-0.7, 0.7]:
			world.box(self, Vector3(0.18, 5.4, 0.18), b + Vector3(sx, 2.7, sz), Color(0.40, 0.30, 0.20))
	world.box(self, Vector3(1.9, 0.12, 1.9), b + Vector3(0, 3.7, 0), Color(0.46, 0.35, 0.24))
	world.cyl(self, 0.16, 0.36, 0.5, b + Vector3(0, 4.5, 0), Color(0.78, 0.62, 0.28), 12)
	world.cyl(self, 0.02, 1.6, 1.3, b + Vector3(0, 6.0, 0), Color(0.34, 0.24, 0.20), 4).rotation.y = PI / 4.0
	title = world._label("LA HALLE", b + Vector3(0, 7.8, 0), Color(1.0, 0.88, 0.62), 64)


# ---------------------------------------------------------------------------
# SIGNAUX
# ---------------------------------------------------------------------------

func bind_run(market: MarketSystem, trade: TradeSystem) -> void:
	visible = market != null
	title.visible = visible
	bustle = 0.0
	for f in flags:
		f.visible = false
	if market == null:
		return
	market.stall_changed.connect(_on_stall)
	market.order_posted.connect(_on_order)
	market.order_closed.connect(func(o, _ok): flags[o["etal"]].visible = false)
	trade.sold.connect(_on_sold)
	_morning = market.quotes()["prix"]
	market.morning.connect(func(p): _morning = p)
	for i in stalls.size():
		_on_stall(i, market.view(i))


func _on_stall(i: int, info: Dictionary) -> void:
	fills[i] = info["part"]
	_fill_stall(i, info["part"], info["kg"])
	for s in boards[i]:
		var l: Label3D = boards[i][s][0]
		var v: Label3D = boards[i][s][1]
		var p: float = info["prix"][s]
		var ref: float = _morning[i][s] if i < _morning.size() else p
		var arrow := "  "
		l.modulate = CHALK
		if p > ref * 1.06:
			arrow = "▲"
			l.modulate = UP
		elif p < ref * 0.94:
			arrow = "▼"
			l.modulate = DOWN
		l.text = "%s %s" % [arrow, s]
		v.text = "%.2f" % p
		v.modulate = l.modulate


func _on_order(o: Dictionary) -> void:
	flags[o["etal"]].visible = true
	flag_text[o["etal"]].text = "Cherche %d kg de %s · +%.2f/kg" % [int(o["kg"]), o["espece"], float(o["prime"])]


func _on_sold(_id: int, i: int, _lot: Dictionary) -> void:
	bustle = minf(1.0, bustle + 0.22)
	if i < coins.size():
		coins[i].restart()
		coins[i].emitting = true


## Bacs du comptoir (une couleur par espèce) et caisses empilées de part et d'autre.
func _fill_stall(i: int, share: float, kg: Dictionary) -> void:
	var t := stalls[i]
	var hub: bool = i < Tuning.HUB_STALLS
	var top: float = 0.95 if hub else 1.02
	var col := 0
	var main := "perche"
	for s in Tuning.FISH_PRICE:
		var amount: float = kg.get(s, 0.0)
		if amount > float(kg.get(main, 0.0)):
			main = s
		var n: int = clampi(int(ceil(amount / float(Tuning.STALLS[i]["plafond"]) * 14.0 - 0.15)), 0, TRAY_FISH)
		for k in TRAY_FISH:
			var id: int = (i * 4 + col) * TRAY_FISH + k
			if k >= n:
				fish_mm.set_instance_transform(id, _nowhere())
				continue
			var p := Vector3((col - 1.5) * (0.70 if hub else 0.46) + (k % 2 - 0.5) * 0.20, top + 0.06 * (k / 2), (k % 3 - 1) * 0.17)
			fish_mm.set_instance_transform(id, t * Transform3D(Basis(Vector3.UP, 0.25 * sin(k * 5.0)).scaled(Vector3.ONE * 1.35), p))
			fish_mm.set_instance_color(id, FISH_COLORS[s].lightened(0.06 * k))
		col += 1
	var full: int = clampi(int(round(pow(share, 0.6) * CRATES * 1.15)), 0, CRATES)
	for k in CRATES:
		var id2: int = i * CRATES + k
		if k >= maxi(full, 1):
			crate_mm.set_instance_transform(id2, _nowhere())
			heap_mm.set_instance_transform(id2, _nowhere())
			continue
		var side: float = -1.0 if k % 2 == 0 else 1.0
		var level: int = k / 4
		var back: int = (k / 2) % 2
		var reach: float = 2.05 if hub else 1.75
		var at := Transform3D(Basis(Vector3.UP, 0.12 * sin(k * 3.7 + i)), Vector3(side * reach, level * 0.30, -0.25 - back * 0.62))
		crate_mm.set_instance_transform(id2, t * at)
		if full == 0:
			heap_mm.set_instance_transform(id2, _nowhere())      # une caisse vide attend
		else:
			heap_mm.set_instance_transform(id2, t * at * Transform3D(Basis(), Vector3(0, 0.22, 0)))
			heap_mm.set_instance_color(id2, FISH_COLORS[main if k % 3 != 2 else "perche"])


# ---------------------------------------------------------------------------
# FOULE
# ---------------------------------------------------------------------------

func _stroll(r: RandomNumberGenerator = null) -> Vector3:
	var x: float = (r.randf() if r else randf()) * 13.0 - 6.5
	var z: float = (r.randf() if r else randf()) * 4.4 - 0.4
	return _at(x, z)


func _process(delta: float) -> void:
	if not visible or world.atmo == null:
		return
	_t += delta
	bustle = maxf(0.0, bustle - delta * 0.05)
	var a := world.atmo
	var open_: float = smoothstep(0.24, 0.32, a.day_frac) * (1.0 - smoothstep(0.72, 0.80, a.day_frac))
	var stock: float = (fills[0] + fills[1] + fills[2]) / 3.0
	var want: float = open_ * (1.0 - 0.65 * a.rain_amount) * clampf(0.22 + 0.9 * stock + 0.7 * bustle, 0.0, 1.0)
	_crowd = lerpf(_crowd, want, 1.0 - exp(-delta * 0.6))
	var n: int = int(round(_crowd * PEOPLE))
	for k in PEOPLE:
		var p: Dictionary = _people[k]
		if k >= n:
			body_mm.set_instance_transform(k, _nowhere())
			head_mm.set_instance_transform(k, _nowhere())
			continue
		var pos: Vector3 = p["pos"]
		var to: Vector3 = p["goal"] - pos
		to.y = 0.0
		var bob := 0.0
		if p["wait"] > 0.0:
			p["wait"] -= delta
			bob = 0.02 * sin(_t * 2.0 + p["phase"])
		elif to.length() < 0.25:
			p["wait"] = randf_range(2.0, 8.0)
			# La plupart vont vers un étal bien garni, les autres flânent
			var i: int = randi() % Tuning.HUB_STALLS
			p["goal"] = Geo.on_ground(stalls[i] * Vector3(randf_range(-1.3, 1.3), 0.0, randf_range(1.6, 2.6))) if randf() < 0.35 + fills[i] else _stroll()
		else:
			pos += to.normalized() * delta * 1.15
			pos.y = maxf(Geo.height(pos.x, pos.z), 0.0)
			p["pos"] = pos
			p["yaw"] = lerp_angle(p["yaw"], atan2(to.x, to.z), 1.0 - exp(-delta * 6.0))
			bob = absf(sin(_t * 6.0 + p["phase"])) * 0.06
		var tr := Transform3D(Basis(Vector3.UP, p["yaw"]) * Basis(Vector3.FORWARD, 0.03 * sin(_t * 6.0 + p["phase"])), pos + Vector3(0, bob, 0))
		body_mm.set_instance_transform(k, tr)
		head_mm.set_instance_transform(k, tr)
