class_name WaveField
extends RefCounted
## Houle partagée : la même formule est calculée par le shader de l'eau et ici, pour que barques et bouchons
## flottent exactement sur les vagues que l'on voit.

const WAVES := [        ## [écart de direction, longueur d'onde, part de la hauteur, vitesse]
	[0.0, 9.0, 0.50, 1.5],
	[0.55, 5.6, 0.30, 1.9],
	[-0.70, 3.7, 0.20, 2.4],
]

static var amp: float = 0.10
static var angle: float = 0.35
static var time: float = 0.0


static func advance(delta: float, goal_amp: float, goal_angle: float) -> void:
	time += delta
	amp = lerpf(amp, goal_amp, 1.0 - exp(-delta * 1.2))
	angle = lerp_angle(angle, goal_angle, 1.0 - exp(-delta * 0.12))


static func height(x: float, z: float) -> float:
	var h := 0.0
	for w in WAVES:
		var a: float = angle + float(w[0])
		h += float(w[2]) * sin((x * cos(a) + z * sin(a)) * TAU / float(w[1]) - time * float(w[3]))
	return h * amp


## Pente de l'eau (pour le roulis et le tangage).
static func slope(x: float, z: float) -> Vector2:
	const E := 0.6
	return Vector2(height(x + E, z) - height(x - E, z), height(x, z + E) - height(x, z - E)) / (2.0 * E)


## Fragment de shader : même calcul, avec les pentes pour l'éclairage.
static func shader_code() -> String:
	var s := "uniform float wave_amp = 0.1;\nuniform float wave_angle = 0.35;\nuniform float wave_time = 0.0;\n"
	s += "vec3 wave_field(vec2 p) {\n\tvec3 r = vec3(0.0);\n\tfloat a; float k; float ph; vec2 d;\n"
	for w in WAVES:
		s += "\ta = wave_angle + %f; d = vec2(cos(a), sin(a)); k = %f; ph = dot(p, d) * k - wave_time * %f;\n" % [w[0], TAU / float(w[1]), w[3]]
		s += "\tr += vec3(sin(ph), d * k * cos(ph)) * %f;\n" % w[2]
	return s + "\treturn r * wave_amp;\n}\n"
