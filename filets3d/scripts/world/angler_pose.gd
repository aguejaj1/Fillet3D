class_name AnglerPose
extends RefCounted
## Bibliothèque de poses du pêcheur en barque. Chaque état de la pêche a sa pose cible, éventuellement animée ;
## AnglerRig passe de l'une à l'autre en fondu, donc aucun changement d'état ne provoque de saut.

const St := Angler.St
## Canaux d'une pose
enum { HIPS_Y, BODY_Y, TORSO_X, TORSO_Z, ARM_L_X, ARM_L_Z, ARM_R_X, ARM_R_Z, LEG_L, LEG_R, HEAD_X, HEAD_Y, ROD, COUNT }

const STAND_HIPS := 0.58
const SIT_HIPS := 0.30


static func _p(sit: float, torso_x: float, torso_z: float, al: Vector2, ar: Vector2, head: Vector2, rod: float) -> PackedFloat32Array:
	return PackedFloat32Array([
		lerpf(STAND_HIPS, SIT_HIPS, sit), lerpf(0.02, 0.22, sit), torso_x, torso_z, al.x, al.y, ar.x, ar.y,
		-1.35 * sit, -1.35 * sit, head.x, head.y, rod])


## `k` : avancement de l'état (0..1) · `t` : temps réel · `tension` : tension de la ligne · `energy` : énergie
## ROD est l'angle de la canne au-dessus de l'horizon (radians).
static func target(st: int, k: float, t: float, tension: float, energy: float, id: int) -> PackedFloat32Array:
	var breathe: float = sin(t * 1.6 + id) * 0.03
	var droop: float = clampf((0.45 - energy) * 1.6, 0.0, 0.5)      # la fatigue se lit dans les épaules
	match st:
		St.WINDUP:
			var w: float = smoothstep(0.0, 1.0, k)
			return _p(0.0, -0.22 * w, 0.12 * w, Vector2(-1.9 * w - 0.6, 0.35), Vector2(-2.7 * w - 0.5, -0.25), Vector2(-0.1, 0.0), lerpf(0.9, 2.45, w))
		St.CAST:
			var c: float = smoothstep(0.0, 0.45, k)
			return _p(0.0, lerpf(-0.22, 0.42, c), 0.0, Vector2(lerpf(-2.4, -1.35, c), 0.3), Vector2(lerpf(-3.0, -1.45, c), -0.15), Vector2(-0.15, 0.0), lerpf(2.45, 0.22, c))
		St.WAIT:
			return _p(1.0, 0.10 + breathe + droop, 0.0, Vector2(-0.85, 0.25), Vector2(-1.15, -0.12), Vector2(0.12 + droop * 0.6, sin(t * 0.37 + id) * 0.35), 0.55)
		St.APPROACH:      # il se fige et se penche vers le bouchon
			return _p(1.0, 0.34, 0.0, Vector2(-1.05, 0.2), Vector2(-1.25, -0.1), Vector2(0.05, 0.0), 0.42)
		St.BITE:          # sursaut, il se lève
			return _p(0.25, 0.05, 0.0, Vector2(-1.3, 0.2), Vector2(-1.6, -0.1), Vector2(-0.1, 0.0), 0.75)
		St.FIGHT:
			var pull: float = clampf(tension, 0.0, 1.2)
			var pump: float = sin(t * (4.0 + 3.0 * pull) + id)
			var shake: float = sin(t * 31.0) * 0.05 * smoothstep(0.6, 1.0, pull)
			return _p(0.0, -0.10 - 0.42 * pull + pump * 0.10, shake + sin(t * 1.7) * 0.10,
				Vector2(-1.25 + sin(t * 13.0) * 0.32, 0.28), Vector2(-1.55 - 0.45 * pull + pump * 0.12, -0.1), Vector2(0.1, shake * 2.0),
				0.85 + 0.40 * pull + pump * 0.12)
		St.LAND:          # il brandit sa prise
			var up: float = smoothstep(0.0, 0.3, k)
			var hop: float = absf(sin(k * PI * 3.0)) * 0.08 * up
			var p := _p(0.0, -0.15 * up, sin(t * 9.0) * 0.06, Vector2(-0.5 - 1.35 * up, -0.60 * up), Vector2(-1.6, -0.3), Vector2(-0.3 * up, 0.0), 1.25)
			p[BODY_Y] += hop
			return p
		St.MISS:          # épaules qui tombent, tête qui fait non
			return _p(0.35, 0.42, 0.0, Vector2(-0.25, 0.08), Vector2(-0.75, -0.05), Vector2(0.45, sin(t * 7.0) * 0.35 * (1.0 - k)), 0.25)
		St.SNAP:          # recul brutal, puis abattement en refaisant le montage
			if k < 0.28:
				var j: float = 1.0 - k / 0.28
				return _p(0.0, -0.65 * j, 0.22 * j, Vector2(-2.3 * j - 0.3, 0.7 * j + 0.1), Vector2(-2.5 * j - 0.4, -0.5 * j), Vector2(-0.4 * j, 0.0), 1.2 + 0.7 * j)
			return _p(1.0, 0.55, 0.0, Vector2(-1.2 + sin(t * 8.0) * 0.12, -0.25), Vector2(-1.2 + cos(t * 7.0) * 0.12, 0.25), Vector2(0.5, 0.0), 0.95)
		St.REST:          # avachi, il souffle
			return _p(1.0, 0.62 + sin(t * 1.1 + id) * 0.06, 0.0, Vector2(-0.55, 0.12), Vector2(-0.55, -0.12), Vector2(0.55, 0.0), 0.12)
		St.TRADE:         # il montre sa prise, discute les prix des deux mains, puis tope
			if k > 0.80:
				var shake2: float = sin(t * 16.0) * 0.14
				return _p(0.0, 0.16, 0.0, Vector2(-0.15, 0.10), Vector2(-1.35 + shake2, 0.10), Vector2(0.10 + shake2 * 0.4, 0.0), 0.8)
			var talk: float = sin(t * 3.1 + id)
			var no: float = sin(t * 5.0) * smoothstep(0.35, 0.45, k) * (1.0 - smoothstep(0.60, 0.70, k))   # il refuse la première offre
			return _p(0.0, 0.06 + 0.05 * talk, 0.03 * talk, Vector2(-0.95 + 0.35 * maxf(talk, 0.0), 0.20 + 0.15 * talk), Vector2(-0.95 - 0.35 * minf(talk, 0.0), -0.20 + 0.15 * talk), Vector2(0.06 * talk, 0.30 * no), 0.8)
		St.INN:           # attablé, il lève son verre de temps en temps
			var sip: float = smoothstep(0.55, 0.95, sin(t * 1.3 + id))
			return _p(1.0, 0.22 - 0.22 * sip, 0.0, Vector2(-0.80, 0.15), Vector2(-0.85 - 1.05 * sip, -0.05), Vector2(0.18 - 0.35 * sip, sin(t * 0.5 + id) * 0.3), 0.1)
		_:                # IDLE : debout, il observe l'eau
			return _p(0.15, 0.08 + breathe + droop, 0.0, Vector2(-0.45, 0.12), Vector2(-0.95, -0.1), Vector2(0.05, sin(t * 0.9 + id) * 0.5), 0.8)
