class_name Tuning
extends RefCounted
## TOUS les réglages du jeu réaliste : météo, écologie, touches, combat, matériel, marché, agents, effets visuels.
## C'est le seul fichier à modifier pour équilibrer le jeu. Les durées sont en jours simulés (0,01 j ≈ 14 min).

# ---------------------------------------------------------------------------
# HORLOGE INTERNE (pas fixe : le résultat ne dépend pas du nombre d'images par seconde)
# ---------------------------------------------------------------------------
const TICKS_PER_DAY := 2000
const WEATHER_EVERY := 5          ## la météo avance tous les N pas
const ECOLOGY_EVERY := 10         ## le poisson se reproduit et migre tous les N pas
const HAZARD_EVERY := 5           ## la chance de touche est recalculée tous les N pas

# ---------------------------------------------------------------------------
# MÉTÉO
# ---------------------------------------------------------------------------
## Par état : nuages, pluie (0..1), vent (m/s), pression (hPa), écart de température (°C),
## durée [min, max] en jours, et poids de passage vers les autres états.
const WEATHER := {
	"clair": {"nom": "Ciel clair", "nuages": 0.12, "pluie": 0.0, "vent": 1.6, "pression": 1024.0, "temp": 2.0,
		"duree": [0.35, 1.10], "suite": {"couvert": 0.60, "vent": 0.40}},
	"couvert": {"nom": "Couvert", "nuages": 0.66, "pluie": 0.0, "vent": 3.0, "pression": 1013.0, "temp": -1.0,
		"duree": [0.20, 0.70], "suite": {"clair": 0.40, "pluie": 0.33, "vent": 0.17, "orage": 0.10}},
	"pluie": {"nom": "Pluie", "nuages": 0.90, "pluie": 0.60, "vent": 4.5, "pression": 1005.0, "temp": -3.0,
		"duree": [0.12, 0.45], "suite": {"couvert": 0.55, "clair": 0.20, "orage": 0.15, "vent": 0.10}},
	"vent": {"nom": "Grand vent", "nuages": 0.38, "pluie": 0.0, "vent": 9.0, "pression": 1009.0, "temp": -2.0,
		"duree": [0.15, 0.50], "suite": {"clair": 0.45, "couvert": 0.35, "pluie": 0.10, "orage": 0.10}},
	"orage": {"nom": "Orage", "nuages": 1.0, "pluie": 1.0, "vent": 13.0, "pression": 996.0, "temp": -5.0,
		"duree": [0.06, 0.20], "suite": {"pluie": 0.60, "couvert": 0.30, "vent": 0.10}},
}
const FRONT_LEAD := 0.14            ## la pression bouge avant le changement de temps (baromètre)
const TAU_CLOUD := 0.035            ## constantes de temps des transitions
const TAU_RAIN := 0.022
const TAU_WIND := 0.030
const TAU_PRESSURE := 0.070
const TAU_WAVE := 0.045             ## la houle suit le vent avec retard
const TREND_WINDOW := 0.10          ## durée sur laquelle on juge si le baromètre monte ou baisse
const WIND_TURN := 1.1              ## vitesse de rotation du vent (rad/√jour)
const GUST := 0.28                  ## amplitude des rafales
const WAVE_FULL_WIND := 14.0        ## vent (m/s) qui donne une houle maximale
const TURBID_RAIN := 1.5            ## eau troublée par le ruissellement (par jour de pluie forte)
const TURBID_WAVE := 0.9            ## eau troublée par le brassage
const TURBID_CLEAR := 1.5           ## décantation (par jour)
const TEMP_MEAN := 14.0
const TEMP_SEASON := 6.0            ## écart été/hiver
const TEMP_DAY := 5.0               ## écart jour/nuit
const TAU_WATER_TEMP := 1.4
const LIGHTNING_PER_DAY := 260.0    ## éclairs par jour d'orage plein

# ---------------------------------------------------------------------------
# ZONES DE PÊCHE (part = part de la capacité du lac ; composition par espèce)
# ---------------------------------------------------------------------------
const ZONES: Array[Dictionary] = [
	{"nom": "baie d'Ostrel", "angle": -1.5708, "d": 0.60, "rayon": 3.6, "prof": 3.0, "part": 0.11, "especes": {"perche": 4, "brochet": 2, "carpe": 2, "truite": 2}},
	{"nom": "roselière du Levant", "angle": -0.7854, "d": 0.64, "rayon": 3.6, "prof": 2.0, "part": 0.10, "especes": {"perche": 3, "brochet": 4, "carpe": 3, "truite": 0}},
	{"nom": "baie de Bramois", "angle": 0.0, "d": 0.60, "rayon": 3.8, "prof": 3.5, "part": 0.11, "especes": {"perche": 5, "brochet": 2, "carpe": 1, "truite": 2}},
	{"nom": "hauts-fonds", "angle": 0.7854, "d": 0.62, "rayon": 3.6, "prof": 1.8, "part": 0.10, "especes": {"perche": 3, "brochet": 2, "carpe": 5, "truite": 0}},
	{"nom": "baie de Tilque", "angle": 1.5708, "d": 0.60, "rayon": 3.6, "prof": 3.0, "part": 0.11, "especes": {"perche": 4, "brochet": 1, "carpe": 4, "truite": 1}},
	{"nom": "anse de l'Ancien", "angle": 2.3562, "d": 0.64, "rayon": 3.6, "prof": 2.6, "part": 0.10, "especes": {"perche": 3, "brochet": 3, "carpe": 3, "truite": 1}},
	{"nom": "baie de Hennad", "angle": 3.1416, "d": 0.60, "rayon": 3.8, "prof": 4.0, "part": 0.11, "especes": {"perche": 4, "brochet": 2, "carpe": 1, "truite": 3}},
	{"nom": "herbiers du Couchant", "angle": -2.3562, "d": 0.64, "rayon": 3.6, "prof": 2.4, "part": 0.10, "especes": {"perche": 4, "brochet": 4, "carpe": 2, "truite": 0}},
	{"nom": "Grande Fosse", "angle": 0.0, "d": 0.0, "rayon": 4.6, "prof": 11.0, "part": 0.16, "especes": {"perche": 2, "brochet": 1, "carpe": 0, "truite": 7}},
]
const MIGRATION := 0.10             ## part échangée par jour entre deux zones voisines, selon l'écart de densité
const INITIAL_PATCHINESS := 0.18    ## irrégularité de la répartition au départ

# ---------------------------------------------------------------------------
# ESPÈCES
# ---------------------------------------------------------------------------
## kg : prise moyenne d'une ligne à plusieurs hameçons · force : combat · fenetre : temps pour ferrer ·
## prof/tol : profondeur préférée · temp : eau préférée · heures : appétit [nuit, aube, jour, crépuscule] ·
## vue : chasse à vue (gêné par l'eau trouble) · pluie : effet de la pluie · clapot : effet des vagues ·
## vol : tendance à voler l'appât · appats : attrait de chaque appât · repro : vitesse de repeuplement relative
const SPECIES := {
	"perche": {"nom": "perche", "kg": 24.0, "force": 0.70, "fenetre": 0.0024, "prof": 3.0, "tol": 3.0, "temp": 17.0,
		"heures": [0.15, 1.15, 1.0, 1.1], "vue": 0.45, "pluie": 0.15, "clapot": 0.20, "vol": 0.40, "repro": 1.08,
		"appats": {"ver": 1.0, "pate": 0.30, "vairon": 0.80, "cuiller": 0.75}},
	"brochet": {"nom": "brochet", "kg": 39.0, "force": 1.12, "fenetre": 0.0019, "prof": 2.2, "tol": 2.2, "temp": 15.0,
		"heures": [0.20, 1.35, 0.65, 1.35], "vue": 0.55, "pluie": 0.10, "clapot": 0.35, "vol": 0.18, "repro": 0.86,
		"appats": {"ver": 0.20, "pate": 0.05, "vairon": 1.10, "cuiller": 1.05}},
	"carpe": {"nom": "carpe", "kg": 42.0, "force": 1.22, "fenetre": 0.0028, "prof": 2.0, "tol": 2.4, "temp": 20.0,
		"heures": [0.80, 1.05, 0.65, 1.20], "vue": 0.0, "pluie": 0.35, "clapot": 0.05, "vol": 0.50, "repro": 0.95,
		"appats": {"ver": 0.70, "pate": 1.15, "vairon": 0.05, "cuiller": 0.05}},
	"truite": {"nom": "truite", "kg": 29.0, "force": 0.95, "fenetre": 0.0017, "prof": 9.5, "tol": 5.0, "temp": 11.0,
		"heures": [0.25, 1.30, 0.80, 1.10], "vue": 0.65, "pluie": 0.20, "clapot": 0.25, "vol": 0.25, "repro": 1.05,
		"appats": {"ver": 0.75, "pate": 0.20, "vairon": 0.85, "cuiller": 0.95}},
}
const TEMP_TOL := 9.0

# ---------------------------------------------------------------------------
# TOUCHE
# ---------------------------------------------------------------------------
const BITE_RATE := 720.0            ## approches par jour d'attente, conditions idéales et lac plein
const DENSITY_EXP := 0.65           ## < 1 : le poisson restant se regroupe, la baisse se voit tard (hyperstabilité)
const PRESSURE_FALL_GAIN := 0.035   ## appétit gagné par hPa/0,1 j de baisse (avant l'orage)
const PRESSURE_RISE_LOSS := 0.025
const PRESSURE_CLAMP := 0.40
const HIGH_PRESSURE := 1021.0       ## au-dessus, temps lourd et fixe : poisson calé
const HIGH_PRESSURE_MULT := 0.88
const THUNDER_MULT := 0.45
const REPEAT_PENALTY := 0.86        ## chaque lancer de plus au même endroit multiplie la chance par ce facteur
const SPOOK_WEIGHT := 0.85          ## une zone effrayée à 100 % perd 85 % de ses touches
const BITE_BASE := 0.76             ## chance qu'un poisson approché morde (appât parfait)
const CLOSE_REFUSAL := 0.35         ## sinon : part de vols d'appât pondérée par l'espèce

const SPOOK_CAST := 0.05            ## bruit d'un lancer propre
const SPOOK_BAD_CAST := 0.22        ## bruit ajouté par un lancer raté
const SPOOK_LAND := 0.09
const SPOOK_SNAP := 0.16
const SPOOK_BOAT := 0.07            ## arrivée d'une barque
const SPOOK_THUNDER := 0.10
const SPOOK_DECAY := 14.0           ## retour au calme (par jour)
const SPOOK_VISIBLE := 0.12         ## au-dessus, la fuite des poissons se voit en surface

# ---------------------------------------------------------------------------
# DURÉES DES ÉTAPES
# ---------------------------------------------------------------------------
const T_WALK := 0.018
const ROW_SPEED := 330.0            ## unités par jour
const T_ASSESS := 0.0010
const T_WINDUP := 0.0015
const T_CAST := 0.0010
const T_WAIT_MIN := 0.007           ## patience avant de relever la ligne
const T_WAIT_MAX := 0.016
const T_APPROACH := [0.0015, 0.0040]
const T_LAND := 0.0020
const T_MISS := 0.0020
const T_SNAP := 0.0060              ## refaire le montage
const T_REST := 0.018
const TRIP_MAX := 0.42
const TRIP_LATEST := 0.720          ## tout le monde est à quai avant le conseil (0,75)
const DEPART_WINDOW := [0.17, 0.45]

const REACTION := 0.0012            ## temps de réaction moyen
const REACTION_SPREAD := 0.38

# ---------------------------------------------------------------------------
# COMBAT
# ---------------------------------------------------------------------------
const FIGHT_REEL := 0.105           ## distance reprise par pas à plein effort
const FIGHT_TIRE := 0.050           ## fatigue du poisson par pas
const FIGHT_PULL := 0.66            ## part de la tension due au poisson
const FIGHT_HAND := 0.40            ## part due au pêcheur qui mouline
const FIGHT_SURGE := 0.46           ## violence des coups de tête
const TENSION_WARN := 0.72          ## la ligne vibre et change de couleur
const TENSION_SNAP := 1.0           ## au-dessus, la ligne peut casser à chaque pas
const SNAP_CHANCE := 0.55
const SLACK_LOSS := 0.10            ## en dessous, le poisson peut se décrocher
const SLIP_CHANCE := 0.10

# ---------------------------------------------------------------------------
# MATÉRIEL ET ÉNERGIE
# ---------------------------------------------------------------------------
## prix en pièces ; visee : quantité que l'on cherche à avoir le matin ; leurre : réutilisable
const BAITS := {
	"ver": {"nom": "vers", "prix": 0.4, "visee": 12, "leurre": false},
	"pate": {"nom": "pâte", "prix": 0.5, "visee": 7, "leurre": false},
	"vairon": {"nom": "vairons", "prix": 1.2, "visee": 5, "leurre": false},
	"cuiller": {"nom": "cuiller", "prix": 7.0, "visee": 2, "leurre": true},
}
const DEBT_BUDGET := 14.0           ## ce qu'un endetté peut dépenser par soir
const DIG_WORMS := 8                ## vers déterrés gratuitement un jour de repos
const LINE_WEAR := 0.0028           ## usure par pas de combat, multipliée par la tension
const LINE_SNAP_WEAR := 0.16
const LINE_MEND := 0.02             ## ravaudage gratuit chaque soir
const LINE_MIN := 0.22              ## en dessous : inutilisable, il faut réparer
const LINE_PRICE := 28.0            ## réparation complète
const LINE_WEAK := 0.62             ## solidité d'une ligne usée à fond (1 = neuve)
const STAMINA_CAST := 0.016
const STAMINA_ROW := 0.9            ## par jour de rame
const STAMINA_FIGHT := 0.0065       ## par pas de combat, multipliée par la tension
const STAMINA_NIGHT := 0.40
const STAMINA_REST := 0.16          ## une pause en barque
const STAMINA_LOW := 0.22

# ---------------------------------------------------------------------------
# MARCHÉ (la Halle de Vellmor, ses étals rivaux et les étals de village)
# ---------------------------------------------------------------------------
const FISH_PRICE := {"perche": 2.15, "brochet": 3.05, "carpe": 1.90, "truite": 3.65}   ## cours normal, pièces/kg
const HOUSE_COST := 62.0            ## frais quotidiens d'un foyer (le matériel et les appâts se paient en plus)
const HOUSE_INTEREST := 0.005       ## intérêt quotidien sur la dette : un lac bien géré permet de la rembourser
const SUPPLY_REF := {"perche": 190.0, "brochet": 95.0, "carpe": 95.0, "truite": 60.0}  ## arrivage normal, kg/jour
## gouts : ce que l'acheteur paie de plus ou de moins par espèce · marge : sa part sur le cours ·
## profondeur : kg en caisse qui divisent son prix par deux · plafond : au-delà il n'achète plus ·
## frais_min : fraîcheur exigée · frais_poids : combien un poisson moins frais perd de valeur chez lui
const STALLS: Array[Dictionary] = [
	{"id": "criee", "nom": "Criée d'Odile", "lieu": "halle", "marge": 0.10, "profondeur": 210.0, "plafond": 520.0, "frais_min": 0.25, "frais_poids": 0.75,
		"gouts": {"perche": 1.0, "brochet": 1.0, "carpe": 1.0, "truite": 1.0}},
	{"id": "fumoir", "nom": "Fumoir Kerlou", "lieu": "halle", "marge": 0.13, "profondeur": 120.0, "plafond": 260.0, "frais_min": 0.12, "frais_poids": 0.25,
		"gouts": {"perche": 1.10, "brochet": 0.92, "carpe": 1.20, "truite": 0.85}},
	{"id": "auberge", "nom": "Auberge du Héron", "lieu": "halle", "marge": 0.06, "profondeur": 60.0, "plafond": 110.0, "frais_min": 0.60, "frais_poids": 1.0,
		"gouts": {"perche": 0.85, "brochet": 1.18, "carpe": 0.65, "truite": 1.22}},
	{"id": "etal0", "nom": "Étal d'Ostrel", "lieu": "village", "marge": 0.27, "profondeur": 90.0, "plafond": 130.0, "frais_min": 0.35, "frais_poids": 0.85,
		"gouts": {"perche": 1.0, "brochet": 1.0, "carpe": 1.0, "truite": 1.0}},
	{"id": "etal1", "nom": "Étal de Bramois", "lieu": "village", "marge": 0.27, "profondeur": 90.0, "plafond": 130.0, "frais_min": 0.35, "frais_poids": 0.85,
		"gouts": {"perche": 1.0, "brochet": 1.0, "carpe": 1.0, "truite": 1.0}},
	{"id": "etal2", "nom": "Étal de Tilque", "lieu": "village", "marge": 0.27, "profondeur": 90.0, "plafond": 130.0, "frais_min": 0.35, "frais_poids": 0.85,
		"gouts": {"perche": 1.0, "brochet": 1.0, "carpe": 1.0, "truite": 1.0}},
	{"id": "etal3", "nom": "Étal de Hennad", "lieu": "village", "marge": 0.27, "profondeur": 90.0, "plafond": 130.0, "frais_min": 0.35, "frais_poids": 0.85,
		"gouts": {"perche": 1.0, "brochet": 1.0, "carpe": 1.0, "truite": 1.0}},
]
const HUB_STALLS := 3               ## les premiers de la liste sont à la Halle
const VILLAGE_STALL := 3            ## indice du premier étal de village
const SHOP := 100                   ## « étal » du comptoir (matériel, appâts, permis)
const INN := 101                    ## salle de l'auberge (repas, repos)
const RETAIL_SPREAD := 0.22         ## écart entre l'achat au pêcheur et la revente aux habitants
const CROSS_GLUT := 0.25            ## les autres espèces en caisse pèsent un peu sur le prix
const STALL_SALES := 1.7            ## vitesse à laquelle les habitants vident les caisses (par jour)
const SUPPLY_MEMORY := 2.5          ## jours pendant lesquels un arrivage pèse sur le cours
const SCARCITY_EXP := 0.30          ## force de l'effet de rareté
const SCARCITY_RANGE := [0.72, 1.65]
const STORM_DEMAND := 0.34          ## hausse par tempête : peu de barques sorties
const TAU_STORM := 0.12
const PRICE_MOOD := 0.07            ## humeur du marché (écart-type)
const BOARD_EVERY := 500            ## l'ardoise publique est recopiée dans les villages tous les N pas
const CRASH_DROP := 0.58            ## cours tombé sous cette part de son niveau du matin : on parle d'effondrement
## Commandes spéciales
const ORDER_EVERY := [1.2, 2.8]     ## jours entre deux commandes
const ORDER_KG := [30.0, 75.0]
const ORDER_BONUS := [0.35, 0.75]   ## prime, en part du cours normal
const ORDER_DAYS := [1.6, 3.6]
const ORDER_MAX := 3
## Fraîcheur : part perdue par jour à 12 °C, double tous les 10 °C
const FRESH_DECAY := 0.42
const FRESH_LOST := 0.12            ## en dessous, le poisson est jeté
const HOLD_CAP := 260.0             ## kg dans le vivier et les caisses d'un pêcheur
## Comptoir : prix en pièces
const SHOP_BAIT := {"ver": 90, "pate": 60, "vairon": 45, "cuiller": 14}   ## stock plein ; le prix monte quand il baisse
const SHOP_REFILL := 0.9            ## part du manque recomplétée par jour
const SHOP_SCARCE := 0.6            ## hausse de prix quand le bac est vide
const VILLAGE_BAIT := 1.5           ## vers vendus au village : plus chers
const GEAR := {
	"tresse": {"nom": "ligne tressée", "prix": 210.0, "effet": "casse moins, s'use moins"},
	"glaciere": {"nom": "caisse à glace", "prix": 260.0, "effet": "garde le poisson frais"},
	"rames": {"nom": "rames en frêne", "prix": 170.0, "effet": "rame plus vite"},
}
const BRAID_STRENGTH := 1.18
const BRAID_WEAR := 0.60
const ICE_DECAY := 0.42
const OARS_SPEED := 1.22
const PERMIT_PRICE := 36.0
const PERMIT_DAYS := 7
const PERMIT_ZONE := 8              ## la Grande Fosse est réservée aux titulaires du permis
const INN_PRICE := 9.0              ## repas chaud et repos, plus le poisson du jour au prix de revente
const INN_FISH := 1.5               ## kg servis
const INN_STAMINA := 0.30
const INN_BELOW := 0.60             ## énergie sous laquelle l'auberge devient tentante
# Déplacements et durées
const ROW_SPEED_MARKET := 560.0     ## unités par jour ; plus vite que ROW_SPEED, pour que le détour laisse le temps de pêcher
const TRIP_MAX_MARKET := 0.52
const TRIP_LATEST_MARKET := 0.712   ## au ponton avant cette heure ; reste le temps de vendre au village
const MARKET_WALK := 620.0          ## unités par jour
const T_TRADE := 0.0080
const T_INN := 0.0140
# Décisions de vente
const MEMORY_PRICE := 0.28          ## vitesse à laquelle un pêcheur retient les cours affichés
const HOLD_PATIENCE := 0.93         ## valeur accordée à une vente de demain par rapport à aujourd'hui
const HOLD_NEED := 0.38             ## la dette rend pressé
const HOLD_CROWDED := 0.35          ## un vivier plein aussi
const HUB_COST := 14.0              ## peine du détour par la Halle, en pièces
const HUB_DIST := 0.35              ## par unité de distance
const HUB_SUPPLY := 34.0            ## intérêt d'y passer quand le matériel manque
const HUB_NOISE := 7.0
const STALL_STEP := 4.0             ## kg vendus d'un coup avant de regarder à nouveau le prix
const SECOND_STALL := 6.0           ## gain (pièces) qui justifie un étal de plus
const U_PRICE := 0.34               ## attrait d'un coin dont les espèces se vendent bien
const U_BAIT_PRICE := 0.22
const HOLD_LAZY := 0.45             ## un vivier plein donne moins envie de pêcher
const BUDGET_SALES := 0.22          ## part de la vente du jour qu'un endetté peut dépenser
const INVEST_MARGIN := 1.5          ## on investit quand la bourse vaut tant de fois le prix

# ---------------------------------------------------------------------------
# AGENTS (utilités ; ils ne connaissent que ce qu'ils voient et se rappellent)
# ---------------------------------------------------------------------------
const SIGHT := 15.0                 ## portée de vue, réduite par brume et pluie
const REF_RATE := 70.0              ## prises par jour de ligne à l'eau attendues sur un lac plein
const LEARN_ZONE := 0.45
const LEARN_LAKE := 0.18
const FORGET := 0.94                ## confiance gardée chaque jour dans un souvenir
const PRIOR_ZONE := 0.75            ## ce qu'on suppose d'un coin inconnu
const U_CATCH := 1.0
const U_EXPLORE := 0.28
const U_TRAVEL := 0.022             ## par unité de distance
const U_CROWD := 0.22               ## par barque aperçue
const U_WAVES := 0.55               ## la Grande Fosse par gros temps
const U_JUST_LEFT := 0.60
const U_NOISE := 0.10
const U_SWAP_FADE := 0.17            ## chaque appât déjà essayé ici rend le suivant moins tentant
const MOVE_COST := 0.08             ## avantage qu'il faut à un autre coin pour lever l'ancre
const DRY_CASTS := 2                ## lancers sans prise avant de se poser des questions
const SAFE_WIND := 11.0             ## vent au-delà duquel un prudent ne sort pas
const REST_FATIGUE := 2.6
const REST_GEAR := 0.9
const REST_WEATHER := 0.5
const FISH_BASE := 0.62
const FISH_NEED := 0.35
## Savoir populaire : quel appât par quelles conditions (imparfait ; chacun l'ajuste avec ses prises)
const BAIT_LORE := {
	"trouble": {"ver": 0.85, "pate": 1.00, "vairon": 0.45, "cuiller": 0.35},
	"sombre": {"ver": 0.80, "pate": 0.65, "vairon": 0.95, "cuiller": 0.70},
	"agite": {"ver": 0.70, "pate": 0.45, "vairon": 0.80, "cuiller": 0.95},
	"calme": {"ver": 0.90, "pate": 0.60, "vairon": 0.75, "cuiller": 0.80},
}
const LURE_DEPTH_BONUS := 0.12      ## en eau profonde, on préfère ce qui brille ou bouge

# ---------------------------------------------------------------------------
# EFFETS VISUELS (aucun effet sur la simulation)
# ---------------------------------------------------------------------------
const FX := {
	"vague": 0.34,                  ## hauteur des vagues par tempête (unités)
	"vague_min": 0.035,
	"ecume": 1.0,
	"pluie_ronds": 46.0,            ## impacts de pluie par seconde
	"pluie_gouttes": 1.0,
	"brume": 1.0,
	"ombre_nuages": 0.55,
	"eclair": 5.0,
	"eclaboussure": 1.0,
	"ombres_poissons": 260,         ## silhouettes quand le lac est plein
	"fuite": 6.5,                   ## vitesse des poissons effrayés
	"canne_courbure": 1.25,         ## radians sous tension maximale
	"ligne_epaisseur": 0.022,
	"ligne_vibration": 0.07,
	"fondu_pose": 9.0,              ## vitesse de fondu entre deux animations
}
const SPEED_DEFAULT := 0.02         ## jours par seconde en pêche réaliste
const SPEED_FOLLOW := 0.004         ## vitesse quand la caméra suit un pêcheur (touche F)
