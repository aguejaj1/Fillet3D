class_name Angler
extends RefCounted
## Ce qu'un pêcheur possède et sait en pêche réaliste : habileté, matériel, énergie, souvenirs, sortie en cours.
## Séparé de Fisher, qui garde inchangés l'argent, la réputation et l'historique enregistrés dans les journaux.

enum St { DOCKED, WALK_OUT, ROW_OUT, IDLE, WINDUP, CAST, WAIT, APPROACH, BITE, FIGHT, LAND, MISS, SNAP, REST, RELOCATE, ROW_BACK,
	ROW_MARKET, WALK_STALL, TRADE, INN, WALK_QUAY }
const ST_LABEL := ["à quai", "marche au ponton", "rame", "observe l'eau", "arme son lancer", "lance", "attend",
	"un poisson approche", "touche !", "combat", "prise !", "raté", "ligne cassée", "se repose", "change de coin", "rentre",
	"va à la Halle", "marche vers l'étal", "marchande", "se repose à l'auberge", "retourne à sa barque"]

var id: int = 0
var nom: String = ""
var village: int = 0
# Tempérament
var skill: float = 0.5
var patience: float = 0.5
var boldness: float = 0.5            ## accepte le gros temps
var curiosity: float = 0.5
var habit: float = 0.25              ## heure de sortie habituelle
# Consommables
var baits: Dictionary = {}           ## appât -> quantité
var line: float = 1.0                ## 1 neuve, 0 en miettes
var stamina: float = 1.0
# Marché (vides quand le marché de village est coupé)
var hold: Dictionary = {}            ## poisson gardé : espèce -> [kg, fraîcheur 0..1]
var gear: Dictionary = {}            ## améliorations achetées : "tresse", "glaciere", "rames"
var permit_until: int = -1           ## dernier jour de validité du permis ; -1 : aucun permis demandé dans cette partie
var price_mem: Dictionary = {}       ## espèce -> cours habituel, d'après les ardoises qu'il a lues
var zone_appeal := PackedFloat32Array()   ## attrait marchand des coins, d'après ces cours
var species_value: Dictionary = {}   ## espèce -> valeur relative (1 = moyenne)
var stops: Array = []                ## étals encore à visiter
var stall: int = -1                  ## étal où il se trouve
var foot := Vector3.ZERO             ## où il est à pied
var hub_plan: bool = false           ## compte passer par la Halle après la pêche
var errand: bool = false             ## sortie pour le marché seulement
var errand_at: int = -1              ## pas de départ prévu pour cette course
var sales_today: float = 0.0
var spent_today: float = 0.0
var outlet_why: String = ""
# Mémoire
var lake_belief: float = 0.8         ## part du lac plein, d'après ses seules prises
var zone_rate := PackedFloat32Array()   ## rendement retenu par coin (1 = normal)
var zone_conf := PackedFloat32Array()   ## confiance dans ce souvenir
var bait_memory: Dictionary = {}     ## "condition|appât" -> [touches, essais]
# Journée
var resting_day: int = -1
var depart_at: float = 0.25
var plan_why: String = ""
# État courant
var state: int = St.DOCKED
var since: int = 0                   ## pas d'entrée dans l'état
var until: int = 0                   ## pas de sortie prévu
var pos := Vector3.ZERO              ## position de la barque
var zone: int = -1
var goal := Vector3.ZERO
var goal_zone: int = -1
# Sortie
var out: bool = false
var wanted: float = 0.0
var landed: float = 0.0
var kept_log: Dictionary = {}        ## espèce -> kg
var trip_end_by: int = 0
var heading_home: String = ""        ## raison du retour
var counts: Dictionary = {}
var left_zones: Dictionary = {}      ## coins quittés pendant cette sortie
var zone_effort: float = 0.0         ## jours de ligne à l'eau dans ce coin
var zone_hits: int = 0
var swaps: int = 0                   ## changements d'appât déjà tentés dans ce coin
var trip_effort: float = 0.0
var trip_hits: int = 0
# Lancer en cours
var bait: String = "ver"
var accuracy: float = 0.7
var hook := Vector3.ZERO             ## où flotte le bouchon
var spot := Vector3.ZERO             ## où il lance d'habitude
var spot_casts: int = 0
var dry: int = 0                     ## lancers sans prise de suite
var wait_until: int = 0
var hazard: float = 0.0              ## chance de touche par pas
var weights := PackedFloat32Array()
var species: int = 0
var reaction_ok: bool = false
var steals: bool = false
var miss_why: String = ""
# Combat
var tension: float = 0.0
var tension_max: float = 0.0
var fish_energy: float = 0.0
var fish_kg: float = 0.0
var distance: float = 0.0
var surge: float = 0.0
var effort: float = 0.5


func bait_total() -> int:
	var n := 0
	for b in baits:
		n += int(baits[b])
	return n


func line_strength() -> float:
	return lerpf(Tuning.LINE_WEAK, 1.0, line) * (Tuning.BRAID_STRENGTH if gear.has("tresse") else 1.0)


func hold_kg() -> float:
	var kg := 0.0
	for s in hold:
		kg += float(hold[s][0])
	return kg


## Range du poisson dans le vivier ; la fraîcheur du lot est la moyenne pondérée.
func stow(s: String, kg: float, fresh: float) -> void:
	var lot: Array = hold.get(s, [0.0, 1.0])
	var total: float = float(lot[0]) + kg
	if total > 0.0:
		hold[s] = [total, (float(lot[0]) * float(lot[1]) + kg * fresh) / total]


func unstow(s: String, kg: float) -> void:
	var left: float = float(hold[s][0]) - kg
	if left < 0.05:
		hold.erase(s)
	else:
		hold[s][0] = left


func may_fish(z: int, day: int) -> bool:
	return z != Tuning.PERMIT_ZONE or permit_until < 0 or day <= permit_until


func hold_text() -> String:
	var parts: Array[String] = []
	for s in hold:
		parts.append("%d kg de %s (frais à %d %%)" % [int(round(float(hold[s][0]))), s, int(float(hold[s][1]) * 100)])
	return ", ".join(parts) if parts.size() > 0 else "rien"


func gear_text() -> String:
	var parts: Array[String] = []
	for b in baits:
		if int(baits[b]) > 0:
			parts.append("%d %s" % [int(baits[b]), Tuning.BAITS[b]["nom"]])
	return "ligne à %d %%, énergie %d %%, appâts : %s" % [int(line * 100), int(stamina * 100), ", ".join(parts) if parts.size() > 0 else "aucun"]
