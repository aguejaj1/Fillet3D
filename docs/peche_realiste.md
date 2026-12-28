# Pêche réaliste

Le jeu contient deux modèles de pêche. Le choix se fait dans le panneau **Réglages**, case « Pêche réaliste ».

| | Modèle réaliste (défaut du jeu) | Modèle d'origine |
|---|---|---|
| Une sortie | une suite de lancers, chacun peut échouer | une prise certaine : `min(voulu, 6 % du stock, 250 kg)` |
| Lac | 9 zones et 4 espèces, qui se vident et se repeuplent séparément | un seul stock |
| Météo | agit sur l'eau, les touches et les décisions | décorative |
| Matériel | appâts, ligne et énergie limités | aucun |
| Utilisé par | les parties jouées dans le jeu, `record_run.gd` | les résultats du [rapport](rapport_technique.md), le run livré `rendu-final-c42`, `run_headless.gd` sans option |

Les LLM (ou les règles fixes) décident toujours **combien** prendre et quoi annoncer. En mode réaliste, cette quantité devient un objectif : le pêcheur peut rentrer avec moins. Le conseil, les votes et les fichiers existants ne changent pas. La vente a son propre modèle, décrit dans [Économie du village](economie_village.md) ; il s'active avec la pêche réaliste et peut être coupé seul.

## Séparation des rôles

```mermaid
flowchart LR
    T["tuning.gd<br/>tous les réglages"]
    subgraph Moteur["Moteur (sans affichage)"]
        W["weather_system.gd<br/>météo"] --> B["bite_model.gd<br/>chances de touche"]
        E["lake_ecology.gd<br/>zones, espèces"] --> B
        B --> F["fishing_system.gd<br/>déroulé des sorties"]
        M["angler_mind.gd<br/>décisions"] --> F
        W -->|"temps observé"| M
    end
    F -. signaux .-> V["world/ : canne, ligne, gestes,<br/>eau, pluie, ombres de poissons"]
    W -. signaux .-> V
```

- La 3D écoute les signaux du moteur et ne le modifie jamais. Les tests tournent sans elle.
- Le moteur avance par pas fixes (2 000 par jour). Une même graine donne la même partie, quelles que soient la vitesse et la fluidité.
- Météo, pêche, zones et conseil ont chacun leur propre tirage au sort.

## Déroulé d'un lancer

```mermaid
stateDiagram-v2
    [*] --> Observe
    Observe --> Arme --> Lance --> Attend
    Attend --> Observe : rien, appât parfois perdu
    Attend --> Approche
    Approche --> Touche
    Approche --> Raté : poisson méfiant ou appât volé
    Touche --> Combat
    Touche --> Raté : ferrage trop tardif
    Combat --> Prise
    Combat --> Casse : tension excessive
    Combat --> Raté : poisson décroché
    Prise --> Observe
    Raté --> Observe
    Casse --> Observe
    Observe --> Repos : épuisé
    Observe --> Change_de_coin : ça ne mord plus
    Observe --> Rentre
```

La chance d'une approche dépend de la densité locale, de la profondeur, de l'heure, de la température, de la pression, de la pluie, des vagues, de l'eau trouble, de l'appât, de la précision du lancer, du bruit et du nombre de lancers au même endroit. Dans les tests, environ un lancer sur cinq rapporte un poisson.

## Ce que sait un pêcheur

`angler_mind.gd` ne reçoit jamais le lac. Il ne connaît que le temps qu'il fait, les barques à portée de vue, son matériel et ses propres souvenirs. Son estimation du stock vient de ses prises : elle peut être fausse, et elle a du retard quand le lac se vide. Il en déduit quand sortir, où aller, quel appât utiliser, quand changer de coin, quand se reposer et quand rentrer.

## Résultats

Règles fixes, 12 pêcheurs, 80 jours, graines 42 à 45 :

| Scénario | Stock final, avec le marché | Stock final, modèle d'origine |
|---|---|---|
| A — aucune coopération | 40, 38, 36, 36 % | effondrement (0 %) |
| B — conseil, prises visibles | 77, 83, 75, 75 % | 62 à 68 % |
| C — conseil, prises cachées | 60, 70, 74, 69 % | 33 à 45 % |

Le modèle d'origine a été mesuré sur les graines 42 à 44.

Sans le marché de village (case décochée), graines 42 à 44 : A 35 à 53 %, B 77 à 78 %, C 45 à 77 %.

L'ordre des extrêmes est conservé : A finit le plus bas, B le plus haut. Mais **en mode réaliste, A ne va plus jusqu'à l'effondrement** sur ces graines : quand le poisson se raréfie, il mord moins et les prises baissent d'elles-mêmes. L'écart entre B et C est aussi bien plus faible que dans le modèle d'origine. Les conclusions du rapport portent sur le modèle d'origine et ne doivent pas être citées pour le modèle réaliste.

## Régler le jeu

Tout est dans `filets3d/scripts/tuning.gd`.

| Pour… | Modifier |
|---|---|
| la fréquence et la force des temps | `WEATHER` |
| plus ou moins de touches | `BITE_RATE` (adapter `REF_RATE`, l'attente des pêcheurs, dans la même proportion) |
| la réussite d'une touche | `BITE_BASE`, `REACTION`, `SNAP_CHANCE` |
| les coins et leur poisson | `ZONES`, `SPECIES`, `MIGRATION` |
| la fatigue et l'usure | `STAMINA_…`, `LINE_…` |
| le comportement | `U_…`, `REST_…`, `FISH_…` |
| les effets visuels, sans effet sur la partie | `FX` |

La vitesse de repeuplement `r` reste dans le panneau **Réglages** (« Taux de régénération »).

## Vérifier

```bash
cd filets3d
godot --headless --path . --script res://tests/test_peche.gd                       # tous les tests
godot --headless --path . --script res://tests/test_peche.gd -- sortie             # un groupe : modele, sortie, marche, partie, rejeu
godot --headless --path . --script res://tests/run_headless.gd -- 80 3 realiste    # le tableau ci-dessus
```
