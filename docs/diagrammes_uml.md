# Diagrammes UML — FILETS, le lac de Vellmor

Ces deux diagrammes décrivent le projet tel qu'il est codé dans `filets3d/scripts/`. Les noms de classes et de méthodes sont traduits en français ; la table de correspondance en fin de document donne le nom réel dans le code.

---

## 1. Diagramme de cas d'utilisation

Mermaid ne sait pas dessiner les diagrammes de cas d'utilisation : celui-ci est en **PlantUML** (à coller sur https://www.plantuml.com/plantuml ou dans l'extension PlantUML de VS Code).

```plantuml
@startuml
left to right direction
skinparam packageStyle rectangle
skinparam actorStyle awesome

actor "Expérimentateur" as Exp
actor "Fournisseur LLM" as LLM <<système externe>>
actor "Fournisseur en ligne\n(Groq, Gemini, Mistral)" as Cloud
actor "Ollama\n(modèle local)" as Ollama
LLM <|-- Cloud
LLM <|-- Ollama

rectangle "FILETS — Le lac de Vellmor" {
  usecase "Configurer une partie" as UC_Config
  usecase "Choisir un scénario\n(A, B ou C)" as UC_Scen
  usecase "Régler les leviers\n(pêcheurs, opportunistes,\ngraine, aide au calcul)" as UC_Lev
  usecase "Tester un fournisseur LLM" as UC_Test

  usecase "Lancer / mettre en pause\nla simulation" as UC_Run
  usecase "Charger la configuration\nLLM (.env)" as UC_Env
  usecase "Activer le temps continu\n(mode asynchrone)" as UC_Async
  usecase "Simuler une journée" as UC_Day
  usecase "Décider de la pêche" as UC_Decide
  usecase "Appliquer les règles\nde secours" as UC_Fallback
  usecase "Tenir le conseil du soir" as UC_Council
  usecase "Voter une règle\n(médiane des propositions)" as UC_Vote
  usecase "Clore la journée\n(statut de la norme, journaux)" as UC_Close
  usecase "Injecter une sécheresse" as UC_Drought

  usecase "Suivre les indicateurs\n(stock, coopération, norme)" as UC_Ind
  usecase "Comparer au lac témoin" as UC_Ghost
  usecase "Consulter le journal\net le conseil" as UC_Journal
  usecase "Consulter le monitoring LLM" as UC_Monit
  usecase "Comparer les scénarios\nA, B, C (sans LLM)" as UC_Comp

  usecase "Enregistrer un run" as UC_Record
  usecase "Rejouer un run enregistré" as UC_Replay
  usecase "Charger les réponses\nenregistrées" as UC_LoadRec
}

Exp --> UC_Config
Exp --> UC_Test
Exp --> UC_Run
Exp --> UC_Drought
Exp --> UC_Ind
Exp --> UC_Journal
Exp --> UC_Monit
Exp --> UC_Comp
Exp --> UC_Record
Exp --> UC_Replay

UC_Decide --> LLM
UC_Council --> LLM
UC_Test --> LLM

UC_Config ..> UC_Scen : <<include>>
UC_Lev ..> UC_Config : <<extend>>
UC_Run ..> UC_Env : <<include>>
UC_Run ..> UC_Day : <<include>>
UC_Async ..> UC_Run : <<extend>>
UC_Day ..> UC_Decide : <<include>>
UC_Day ..> UC_Close : <<include>>
UC_Council ..> UC_Day : <<extend>>
UC_Council ..> UC_Vote : <<include>>
UC_Fallback ..> UC_Decide : <<extend>>
UC_Ghost ..> UC_Ind : <<extend>>
UC_Replay ..> UC_LoadRec : <<include>>
UC_Replay ..> UC_Day : <<include>>

note right of UC_Council
  Condition d'extension :
  scénario B ou C
  (pas de conseil en A)
end note

note right of UC_Fallback
  Condition d'extension :
  l'appel au LLM échoue,
  ou le village est en
  mode heuristique (groupe témoin)
end note
@enduml
```

---

## 2. Diagramme de classes

```mermaid
classDiagram
direction TB

%% ===== Classes de base fournies par Godot =====
class Node {
  <<Godot>>
}
class Node3D {
  <<Godot>>
}
class CanvasItem {
  <<Godot>>
}
class CanvasLayer {
  <<Godot>>
}
class Control {
  <<Godot>>
}
class RefCounted {
  <<Godot>>
}
Node <|-- Node3D
Node <|-- CanvasItem
Node <|-- CanvasLayer
CanvasItem <|-- Control

%% ===== Assemblage =====
class Principal {
  -Simulation sim
  -ConstructeurMonde monde
  -Atmosphere atmo
  -Interface interface
  -Array~AvatarPecheur~ avatars
  -_ready() void
  -_process(delta: float) void
  -surReinitialisation() void
  -surParole(nom: String, texte: String) void
}

%% ===== Moteur de simulation =====
class Simulation {
  +Dictionary parametres
  +float tempsJours
  +bool enCours
  +Dictionary regles
  +Dictionary marche
  +String sourceRejeu
  +evenementJournalise(type: String, texte: String) «signal»
  +ligneConseil(groupe: String, texte: String) «signal»
  +parole(nom: String, texte: String) «signal»
  +jourClos(jour: int) «signal»
  +reinitialisationFaite() «signal»
  +appliquerScenario(code: String) void
  +reinitialiser() void
  +demarrer() void
  +avancer(dt: float) void
  +secheresse(injectee: bool) void
  +cooperation() float
  +respectDuJour(jour: int) float
  +enregistrer() void
  +chargerRejeu(dossier: String) String
  -preparerJournee(jour: int) void
  -executerSortie(p: Pecheur, decision: Dictionary) void
  -tenirConseil(jour: int) void
  -cloreJournee(jour: int) void
}

class Lac {
  +float capacite
  +float stock
  +float tauxRepeuplement
  +float seuilAllee
  +float partMaxParSortie
  +croissance(s: float) float
  +avancer(dtJours: float, prelevement: float) void
  +prelever(quantite: float) float
  +rendementMaxDurable() float
  +seuil() float
  +ratio() float
}

class Pecheur {
  +int id
  +String nom
  +String hameau
  +String profil
  +bool bavard
  +float argent
  +float reputation
  +float pressionSanction
  +float heureDepart
  +Array~String~ messagesRecus
  +Array~float~ historiqueAnnonces
  +Array~float~ historiquePrises
  +int foisSurpris
  +libelleProfil() String
  +dernierePrise() float
  +derniereAnnonce() float
  +prisesRecentes(n: int) Array~float~
}

class CerveauAgent {
  <<utilitaire>>
  +promptSysteme(p: Pecheur, ctx: Dictionary) String$
  +promptDecision(p: Pecheur, ctx: Dictionary) String$
  +promptConseil(p: Pecheur, ctx: Dictionary) String$
  +lireDecision(reponse: Dictionary, ctx: Dictionary) Dictionary$
  +lireConseil(reponse: Dictionary) Dictionary$
  +deciderSansLLM(p: Pecheur, ctx: Dictionary, rng: RandomNumberGenerator) Dictionary$
  +parlerSansLLM(p: Pecheur, ctx: Dictionary, rng: RandomNumberGenerator) Dictionary$
}

class SuiviNorme {
  +float RESPECT_MIN$
  +int SERIE_MIN$
  +float CV_MAX$
  +Dictionary groupes
  +String statutGlobal
  +Array~String~ chronologie
  +ajouterMention(cle: String) void
  +ajouterSanction(cle: String) void
  +marquerAdoptee(cle: String) void
  +marquerAbandonnee(cle: String) void
  +cloreJour(jour: int, membres: Dictionary, regles: Dictionary, prises: Dictionary) Array
  +preuve(cle: String, regle: float) String
}

class ClientLLM {
  +Dictionary fournisseurs
  +Dictionary affectation
  +int appelsMax
  +float temperature
  +int appelsFaits
  +int appelsEchoues
  +Dictionary enregistrement
  +Dictionary reponsesRejeu
  +bool enRejeu
  +etatModifie() «signal»
  +chargerConfiguration() void
  +demander(id: String, promptSysteme: String, promptUtilisateur: String, meta: Dictionary, cleRejeu: String) Dictionary
  +testerFournisseur(id: String) String
  +demarrerRejeu(reponses: Dictionary, cerveaux: Dictionary, modeles: Dictionary) void
  +arreterRejeu() void
  +budgetRestant() int
}

%% ===== Affichage =====
class Interface {
  +configurer(s: Simulation) void
  +basculerInterface() void
  +demarrerOuReprendre() void
  +definirMeteo(texte: String) void
}

class Graphique {
  +String titre
  +float yMin
  +float yMax
  +Array series
  +Array lignesHorizontales
  -_draw() void
}

class ConstructeurMonde {
  +construire(s: Simulation, a: Atmosphere) void
  +placeAuConseil(rang: int, total: int) Vector3
  +eclaboussure(p: Vector3, grande: bool) void
  +appliquerQualite(q: int) void
  +majEtiquettesVillages() void
}

class Atmosphere {
  +configurer(s: Simulation, soleil: DirectionalLight3D, env: Environment) void
  +appliquerQualite(q: int) void
  +libelleMeteo() String
}

class AvatarPecheur {
  +configurer(p: Pecheur, m: ConstructeurMonde, s: Simulation) void
  +dire(texte: String) void
  +avancer(dtJours: float, objectifConseil: Variant, dtReel: float) void
}

class Geo {
  <<utilitaire>>
  +hauteur(x: float, z: float) float$
  +centreVillage(i: int) Vector3$
  +cheminTerrestre(depart: Vector3, arrivee: Vector3) PackedVector3Array$
}

%% ===== Héritage (vers Godot) =====
Node3D <|-- Principal
Node <|-- Simulation
Node <|-- ClientLLM
RefCounted <|-- Lac
RefCounted <|-- Pecheur
RefCounted <|-- CerveauAgent
RefCounted <|-- SuiviNorme
RefCounted <|-- Geo
CanvasLayer <|-- Interface
Control <|-- Graphique
Node3D <|-- ConstructeurMonde
Node3D <|-- Atmosphere
Node3D <|-- AvatarPecheur

%% ===== Composition (le tout crée et détruit ses parties) =====
Principal "1" *-- "1" Simulation : crée
Principal "1" *-- "1" ConstructeurMonde : crée
Principal "1" *-- "1" Atmosphere : crée
Principal "1" *-- "1" Interface : crée
Simulation "1" *-- "1" Lac : lac
Simulation "1" *-- "1" Lac : lacTemoin
Simulation "1" *-- "4..16" Pecheur : pecheurs
Simulation "1" *-- "1" ClientLLM : llm
Simulation "1" *-- "1" SuiviNorme : suivi
Interface "1" *-- "4" Graphique : courbes
ConstructeurMonde "1" *-- "4..16" AvatarPecheur : nœuds enfants

%% ===== Agrégation (référence sans possession) =====
Principal "1" o-- "4..16" AvatarPecheur : avatars

%% ===== Associations =====
AvatarPecheur "0..1" --> "1" Pecheur : représente
Interface "1" --> "1" Simulation : observe (signaux)
Atmosphere "1" --> "1" Simulation : lit l'état

%% ===== Dépendances =====
Simulation ..> CerveauAgent : utilise
CerveauAgent ..> Pecheur : lit
ConstructeurMonde ..> Geo : utilise
AvatarPecheur ..> Geo : utilise
```

---

## 3. Justification des choix (pour la soutenance)

### Diagramme de cas d'utilisation

- **Un seul acteur humain, l'Expérimentateur.** FILETS est un outil d'expérience : la même personne configure, lance, observe et rejoue. Les pêcheurs ne sont **pas** des acteurs : ce sont des agents simulés *à l'intérieur* du système, pilotés par un LLM ou par des règles fixes.
- **Le Fournisseur LLM est un acteur secondaire (système externe).** Le système l'appelle par HTTP (format OpenAI `chat/completions`) ; il ne déclenche rien de lui-même. La **généralisation** Fournisseur en ligne / Ollama montre que les deux se comportent pareil pour le système (même client, même format), même si l'un est sur Internet et l'autre en local.
- **`<<include>>` = toujours exécuté.** Lancer la simulation charge *toujours* le `.env` et simule *toujours* des journées ; une journée comprend *toujours* une décision de pêche et une clôture (calcul du statut de la norme, écriture des CSV). Rejouer un run charge *toujours* les réponses enregistrées.
- **`<<extend>>` = exécuté sous condition.** Le **conseil du soir** n'existe pas dans le scénario A (pas de communication) : c'est donc une extension de « Simuler une journée », pas une inclusion. Les **règles de secours** ne s'appliquent que si l'appel au LLM échoue ou si le village est en mode heuristique. Le **temps continu**, le **lac témoin** et le **réglage fin des leviers** sont des options.
- **Pourquoi pas d'acteur « Horloge » ?** L'horloge est interne au moteur (`Simulation.advance`). Un acteur doit être extérieur au système ; on a donc rattaché « Simuler une journée » à « Lancer la simulation » par un `<<include>>`.

### Diagramme de classes

- **Séparation moteur / affichage.** `Simulation`, `Lac`, `Pecheur`, `SuiviNorme`, `ClientLLM` et `CerveauAgent` ne connaissent pas la 3D. L'`Interface` et le monde 3D ne font qu'**observer** la simulation via des **signaux Godot** (patron Observateur). Preuve : les scripts de `tests/` font tourner la simulation sans fenêtre.
- **Héritage uniquement vers Godot.** Le projet n'a pas de hiérarchie de classes propre : chaque classe hérite d'une classe du moteur. Les objets de **données** (`Lac`, `Pecheur`, `SuiviNorme`) héritent de `RefCounted` (objets légers, libérés automatiquement, hors arbre de scène) ; les **composants actifs** (`Simulation`, `ClientLLM`) héritent de `Node` pour recevoir `_process` et émettre des signaux ; les éléments **visuels** héritent de `Node3D`, `CanvasLayer` ou `Control`.
- **Composition quand le tout crée et détruit la partie.** `Simulation` crée le lac, le lac témoin, les pêcheurs et le suivi de norme dans `reset()`, et les recrée à chaque nouvelle partie : leur vie dépend d'elle.
- **Agrégation pour les avatars.** Un `AvatarPecheur` est un **nœud enfant** du `ConstructeurMonde` (composition dans l'arbre de scène), mais `Principal` garde aussi une liste de ces avatars pour les animer : il y fait référence sans en être le parent, d'où l'agrégation.
- **Deux compositions vers `Lac`.** Le lac réel et le **lac témoin** (mêmes paramètres, mêmes chocs, pêche durable fixe) sont deux instances de la même classe avec des rôles différents. C'est le témoin qui permet de dire si un effondrement vient des agents ou des paramètres du lac.
- **Multiplicité `4..16` pour les pêcheurs.** Il y a 4 hameaux (Ostrel, Bramois, Tilque, Hennad) et 1 à 4 pêcheurs par hameau (`per_hamlet` borné par `clampi(…, 1, 4)`), soit 4 à 16 pêcheurs.
- **`CerveauAgent` et `Geo` sont des classes utilitaires** (méthodes statiques soulignées, stéréotype `<<utilitaire>>`) : elles n'ont pas d'état. Le cerveau est séparé du client LLM pour qu'un même pêcheur puisse être piloté par un LLM *ou* par les règles fixes du groupe témoin, avec les mêmes prompts et les mêmes contrôles de réponse.
- **Un seul `ClientLLM` pour tous les fournisseurs.** Groq, Gemini, Mistral, OpenRouter et Ollama exposent tous l'API OpenAI `chat/completions` ; un seul client avec une table de réglages par fournisseur suffit, plutôt qu'une classe par fournisseur. Il porte aussi l'enregistrement et le rejeu, ce qui rend une partie reproductible sans LLM.
- **`SuiviNorme` est séparé de la simulation** parce qu'il répond à la question de recherche : une règle n'est une **norme établie** que si elle a été votée, respectée à au moins 75 % pendant 3 jours (`RESPECT_MIN`, `SERIE_MIN`), et invoquée ou sanctionnée ; sinon des prises semblables ne sont qu'une **convergence** (coïncidence, `CV_MAX = 0.2`).

### Simplifications assumées

- Les attributs et méthodes privés secondaires (compteurs internes, fichiers CSV ouverts, helpers de texte) sont omis pour la lisibilité.
- `Control` hérite en réalité de `CanvasItem`, lui-même de `Node` ; `Node` et `RefCounted` héritent tous deux d'`Object` (non représenté).
- La caméra orbitale (`orbit_camera.gd`) est définie dans la scène `main.tscn` et n'est pas représentée.
- `ClientLLM.demander()` est asynchrone en GDScript (`await`) ; UML ne le montre pas.

---

## Correspondance noms du diagramme → code

| Diagramme | Fichier | Nom dans le code |
|---|---|---|
| Principal | `scripts/main.gd` | (sans `class_name`, `extends Node3D`) |
| Simulation | `scripts/simulation.gd` | `Simulation` |
| Lac | `scripts/lake.gd` | `Lake` (`capacity`, `stock`, `regen_rate`, `take()`, `msy()`) |
| Pecheur | `scripts/fisher.gd` | `Fisher` (`money`, `reputation`, `inbox`, `hist_actual`) |
| CerveauAgent | `scripts/brain.gd` | `Brain` (`heuristic_decide()`, `parse_decision()`) |
| SuiviNorme | `scripts/norm_tracker.gd` | `NormTracker` (`close_day()`, `COMPLIANCE_MIN`) |
| ClientLLM | `scripts/llm_client.gd` | `LLMClient` (`ask()`, `load_config()`, `start_replay()`) |
| Interface | `scripts/ui/hud.gd` | `Hud` |
| Graphique | `scripts/ui/series_chart.gd` | `SeriesChart` |
| ConstructeurMonde | `scripts/world/world_builder.gd` | `WorldBuilder` |
| Atmosphere | `scripts/world/atmosphere.gd` | `Atmosphere` |
| AvatarPecheur | `scripts/world/fisher_avatar.gd` | `FisherAvatar` |
| Geo | `scripts/world/geo.gd` | `Geo` |
| Signaux `evenementJournalise`, `ligneConseil`, `parole`, `jourClos`, `reinitialisationFaite` | `simulation.gd` | `event_logged`, `council_line`, `spoke`, `day_closed`, `reset_done` |
