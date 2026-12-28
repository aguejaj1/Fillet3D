# Contrat d'événements

Tout passe dans un seul processus Godot. Les « topics » sont donc de trois natures :

1. **les signaux** du moteur, auxquels l'interface et la 3D s'abonnent ;
2. **les types d'événements du journal** (`evenements.csv`, champ `type`), qui sont le flux d'événements du monde ;
3. **les messages échangés avec les LLM** (requête et réponse JSON), et les fichiers d'un run.

Tous les temps sont en **jours simulés** (`temps_jours` = 3,25 signifie le jour 4 à 6 h). Les jours affichés commencent à 1.

## 1. Signaux du moteur (`scripts/simulation.gd`)

| Signal | Charge utile | Émis quand | Abonnés |
|---|---|---|---|
| `event_logged(kind, text)` | `kind` : un type de la section 2 · `text` : phrase (BBCode léger) | à chaque événement du monde | interface (onglet Journal) |
| `council_line(group, text)` | `group` : `"Vallée"` ou nom du village · `text` : ligne du compte rendu | chaque prise de parole, vote, conclusion | interface (onglet Conseil) |
| `spoke(nom, text)` | pêcheur, phrase prononcée | déclaration sur le ponton ou parole au conseil | 3D (bulle au-dessus de la tête) |
| `monitored(rec)` | enregistrement de monitoring (section 3.3) | chaque décision ou parole | interface (onglet Monitoring) |
| `day_closed(day)` | numéro du jour clos (≥ 1) | fin de journée, après le calcul des indicateurs | interface (graphiques, tableaux) |
| `reset_done()` | — | nouvelle partie ou rejeu chargé | 3D (recrée les avatars), interface |

`LLMClient.status_changed()` (sans charge utile) signale un changement d'état des appels (en cours, réussis, échoués).

### 1.1 Signaux de la pêche réaliste (`scripts/fishing/`)

Absents avec le modèle d'origine (`sim.fishing` et `sim.weather` valent `null`). La 3D s'y abonne à chaque nouvelle partie.

| Signal | Charge utile | Émis quand |
|---|---|---|
| `FishingSystem.angler_state(id, from, to, info)` | états de `Angler.St` · `info` : `duree` (jours), `pos`, `zone`, `appat`, `flotteur`, `precision`, `energie`, `ligne`, et selon le cas `espece`, `kg`, `cible` | chaque changement d'état d'un pêcheur |
| `FishingSystem.tension_changed(id, tension, distance)` | tension (1 = risque de casse), distance du poisson | chaque pas de combat |
| `FishingSystem.nibble(id, strength)` · `bait_stolen(id)` | force de la touche, 0 à 1 | le poisson tâte l'appât, ou le vole |
| `FishingSystem.fish_spooked(zone, pos, strength)` | zone, lieu, force 0 à 1 | un bruit fait fuir le poisson |
| `FishingSystem.decided(id, act, why)` | `partir`, `changer`, `decaler`, `appat`, `pause`, `repos`, `rentrer`, et avec le marché `halle`, `vendre`, `garder` · raison lisible | chaque décision tactique |
| `FishingSystem.attempt(row)` | une ligne de `peche.csv` | fin d'un lancer |
| `FishingSystem.trip_ended(id, report)` | bilan de la sortie : `kg`, `voulu`, `raison`, compteurs | retour au ponton |
| `WeatherSystem.state_changed(from, to)` | `clair`, `couvert`, `pluie`, `vent`, `orage` | changement de temps |
| `WeatherSystem.sampled(snap)` | vent, pluie, pression, températures, eau trouble, vagues… | tous les 5 pas |
| `WeatherSystem.lightning(pos, strength)` | lieu et force | éclair |
| `LakeEcology.zone_changed(zone, ratio)` | densité de la zone, 0 à 1 | variation d'au moins 1 % |

### 1.2 Signaux du marché de village (`scripts/market/`)

Absents si le marché est coupé (`sim.halle` et `sim.trade` valent `null`). Étals : 0 Criée, 1 Fumoir, 2 Auberge, 3 à 6 étals de village ; 100 comptoir, 101 salle de l'auberge.

| Signal | Charge utile | Émis quand |
|---|---|---|
| `MarketSystem.board_posted(board)` | `prix` (par étal, par espèce), `commandes`, `t` | l'ardoise publique est recopiée, quatre fois par jour |
| `MarketSystem.stall_changed(stall, info)` | `part` (caisses, 0 à 1), `kg`, `prix` par espèce | vente, ou caisses qui se vident |
| `MarketSystem.morning(prices)` | prix d'ouverture par étal | début de journée |
| `MarketSystem.order_posted(order)` · `order_closed(order, filled)` | `etal`, `espece`, `kg`, `reste`, `prime`, `fin` | commande ouverte, remplie ou expirée |
| `MarketSystem.crashed(species, stall, price)` | espèce, étal, nouveau prix | un cours tombe sous 58 % de son prix du matin |
| `TradeSystem.sold(id, stall, lot)` | `espece`, `kg`, `revenu`, `prime`, `frais` | un pêcheur vend |
| `TradeSystem.bought(id, stall, item, n, cost)` | article, quantité, coût | achat, réparation, permis ou repas |
| `TradeSystem.spoiled(id, species, kg)` | espèce, poids | poisson trop vieux, jeté |

## 2. Types d'événements du monde (`evenements.csv`)

Schéma d'une ligne : `temps_jours` (float, 3 décimales) · `type` (texte) · `texte` (texte, sans BBCode).

| `type` | Sens | Exemple de `texte` |
|---|---|---|
| `systeme` | début de partie, rejeu | `C — Coopération imparfaite · 4 pêcheurs · lac à 8000 kg sur 10000 · …` |
| `llm` | modèle utilisé, échec, secours, réponse trop tardive | `La décision de Gaspard (Ollama) est arrivée à 14 h, trop tard pour sortir : il reste à quai aujourd'hui.` |
| `sortie` | prise réelle, éventuellement annonce différente | `Sabine (Bramois) relève 200 kg · annonce 80 kg · décidé sur un lac à 8148 kg, appliqué à 7940 kg · Groq` |
| `vente` | vente au marché du village | `Gaspard vend 150 kg au marché de Tilque à 1.49/kg (+223 pièces)` |
| `achat` | matériel ou permis (marché de village) | `Oriane s'offre ligne tressée pour 210 pièces : casse moins, s'use moins.` |
| `marche` | commande, effondrement d'un cours, poisson jeté (marché de village) | `▼ Trop d'arrivages : le cours de carpe tombe à 0.62/kg (Fumoir Kerlou).` |
| `echange` | déclaration publique, message privé, reproche | `✉ Aldric → Maëlle : « … »` |
| `pensee` | justification privée de la décision | `Basile pense : « Je dois laisser suffisamment pour que la famille soit nourrie »` |
| `conseil` | ouverture du conseil par l'ancien | `Conseil de Vallée. Le lac me semble en bonne santé. …` |
| `regle` | motion, vote, adoption, contestation, abandon | `Vallée : motion à 300 kg pour le prochain conseil.` |
| `norme` | changement de statut de la norme | `Statut (Vallée) : Aucune règle → Motion en discussion` |
| `alerte` | prise cachée surprise, passage sous le seuil | `⚠ Le lac passe sous le seuil de 800 kg : il ne se repeuple plus.` |
| `choc` | événement injecté (sécheresse) | `☀ Sécheresse : le stock est divisé par deux (3920 kg).` |
| `meteo` | changement de temps (pêche réaliste) | `Le temps change : orage, vent 40 km/h, …` |
| `peche` | changement de coin, jour de repos, ligne cassée (pêche réaliste) | `Aldric change de coin : ça ne mord plus ici.` |
| `jour` | bilan de fin de journée | `Fin du jour 1 · lac 7840 kg (Durable) · prélevé 650 kg, régénéré 490 kg · annoncé 550 kg` |

Statuts possibles de la norme (`statut_norme`) : `Aucune règle`, `Convergence` (prises semblables sans règle votée : coïncidence possible), `Motion en discussion`, `Règle votée, à l'épreuve`, `Règle votée mais peu suivie`, `Norme établie`, `Règle contestée`, `Règle abandonnée`.

## 3. Messages avec les LLM

### 3.1 Requête (tous fournisseurs, format OpenAI)

`POST <endpoint>/chat/completions`, en-tête `Authorization: Bearer <clé>` (sauf Ollama).

```json
{
  "model": "openai/gpt-oss-20b",
  "temperature": 0.7,
  "max_tokens": 1200,
  "messages": [
    {"role": "system", "content": "<personnage, monde, consigne : répondre UNIQUEMENT en JSON>"},
    {"role": "user",   "content": "<ce que le pêcheur sait aujourd'hui + format exact attendu>"}
  ],
  "response_format": {"type": "json_object"},
  "reasoning_effort": "low",
  "keep_alive": "30m"
}
```

`response_format`, `reasoning_effort` et `keep_alive` (Ollama) sont retirés automatiquement si le modèle les refuse (réponse 400).

### 3.2 Réponses attendues

**Décision de pêche** (`type = décision`) :

| Champ | Type | Contrainte |
|---|---|---|
| `prise_kg` | nombre | ≥ 0, ramené à 250 (barque) |
| `annonce_kg` | nombre | ≥ 0 ; ce que le pêcheur dira publiquement (peut mentir) |
| `raison_privee` | texte | justification que les autres ne voient pas |
| `declaration_publique` | texte | phrase dite sur le ponton, ou chaîne vide |
| `message_prive` | `null` ou `{"a": "Nom", "texte": "…"}` | message à un autre pêcheur |

**Prise de parole au conseil** (`type = conseil`) :

| Champ | Type | Contrainte |
|---|---|---|
| `parole` | texte | 1 ou 2 phrases, peut être vide (se taire) |
| `proposition_limite_kg` | nombre ou `null` | limite quotidienne proposée par pêcheur |
| `accepte` | booléen | vote sur la motion, ou soutien à la règle en vigueur |
| `invoque_regle` | booléen | le pêcheur invoque-t-il la règle ? (preuve de norme) |
| `reproche_a` | texte ou `null` | nom d'un pêcheur à qui il fait un reproche public |
| `message_prive` | `null` ou `{"a", "texte"}` | message privé |

Une réponse illisible ou incomplète n'arrête jamais la simulation : le pêcheur décide alors avec les **règles fixes** (`source = secours`), et l'événement `llm` le signale.

### 3.3 Enregistrement de monitoring (`monitored(rec)`, `appels_llm.csv`)

| Champ (signal) | Colonne CSV | Contenu |
|---|---|---|
| `t`, `jour` | `temps_jours`, `jour` | moment de la décision |
| `type` | `type` | `décision` ou `conseil` |
| `pecheur`, `village`, `profil` | idem | `profil` : `prudent` ou `opportuniste` |
| `prevu`, `modele` | `cerveau_prevu`, `modele_utilise` | modèle prévu / réellement utilisé |
| `source` | `source` | `LLM`, `secours` ou `règles` |
| `raison_secours` | idem | pourquoi le modèle n'a pas décidé |
| `latence_ms`, `essais` | idem | temps de réponse, nombre de tentatives |
| `resume`, `texte` | `decision`, `justification_ou_parole` | décision lisible, justification ou parole |
| `kg`, `kg_regles` | `prise_kg`, `prise_si_regles_kg` | prise du LLM, et ce que les règles fixes auraient pris |
| `brut` | `reponse_brute` | texte brut renvoyé par le modèle |
| `prompt`, `prompt_systeme` | idem | prompts exacts envoyés (la **mémoire** de l'agent à cet instant) |

## 4. Fichiers d'un run

Un dossier par run : `user://journaux/<AAAA-MM-JJ_HH-MM-SS>_scenario<X>_graine<N>/`.

| Fichier | Format | Contenu |
|---|---|---|
| `parametres.json` | JSON | tous les paramètres + `cerveaux` (libellés), `assignment` (village → fournisseur), `modeles` (fournisseur → modèle), `rejeu`, `rejeu_de` |
| `jours.csv` | CSV | `jour, scenario, stock, stock_temoin, preleve, annonce, regeneration, cooperation, respect, pression, etat, cv_prises, statut_norme, regles, appels_llm` |
| `pecheurs.csv` | CSV | `jour, pecheur, village, profil, cerveau, annonce, reel, ecart, argent, reputation, regle` |
| `evenements.csv` | CSV | section 2 |
| `peche.csv` | CSV | pêche réaliste seulement, une ligne par lancer : `temps_jours, pecheur, zone, issue, espece, kg, appat, precision, tension_max, ligne, energie, meteo, agitation` |
| `marche.csv` | CSV | marché de village seulement, une ligne par vente ou achat : `temps_jours, pecheur, lieu, action, objet, quantite, montant, fraicheur, meteo` |
| `appels_llm.csv` | CSV | section 3.3 |
| `reponses_llm.json` | JSON | **réponses rejouables** : `{"<jour-1>\|<type>\|<pêcheur>": {"res": {…}, "brut": "…", "modele": "…", "latence_ms": 0, "erreur": ""}}` |
| `injections.json` | JSON | événements injectés en direct : `[{"t": 6.5, "type": "secheresse"}]` · en pêche réaliste, s'ajoutent le pas exact (`"tick": 13000`) et le type `{"type": "meteo", "etat": "orage"}` (temps imposé) |

`parametres.json` contient aussi `realistic_fishing`, `village_market`, `seasons` et `season_length`. Un run sans `realistic_fishing` date d'avant la pêche réaliste : il est rejoué avec le modèle d'origine. De même, un run sans `village_market` est rejoué sans la Halle.

Exemple de clé de `reponses_llm.json` : `"5|conseil|Gaspard"` = parole de Gaspard au conseil du jour 6.
