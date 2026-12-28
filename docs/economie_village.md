# Économie du village

Avec la pêche réaliste, le poisson se vend sur un vrai marché : la **Halle de Vellmor**, au bord du lac, à l'écart des villages. Le choix se fait dans **Réglages**, case « Marché de village ». Décochée, chaque prise est vendue dès le retour au ponton, comme avant.

## Une journée de pêcheur

```mermaid
stateDiagram-v2
    [*] --> Peche
    Peche --> Halle : bons prix, commande ou matériel à acheter
    Peche --> Village : petite prise ou Halle trop loin
    Peche --> Garde : cours trop bas
    Halle --> Etals : il marche d'un étal à l'autre
    Etals --> Comptoir : appâts, réparation, matériel, permis
    Comptoir --> Auberge : fatigué
    Etals --> Retour
    Comptoir --> Retour
    Auberge --> Retour
    Village --> [*]
    Garde --> [*]
    Retour --> [*]
```

La Halle demande un détour en barque : on y vend mieux, mais ce temps n'est pas passé à pêcher.

| Où | Ce qu'on y fait |
|---|---|
| Criée d'Odile | prend tout, grande capacité |
| Fumoir Kerlou | paie mieux la carpe et la perche, accepte le poisson fatigué |
| Auberge du Héron | paie très bien la truite et le brochet, mais seulement frais et en petite quantité |
| Étal de chaque village | tout près, moins cher |
| Comptoir | appâts en stock limité, réparations, ligne tressée, caisse à glace, rames, permis de la Grande Fosse |
| Salle de l'auberge | un repas chaud rend de l'énergie |

## Le prix

```
cours = base × rareté × (1 + 0,34 · tempête) × humeur
rareté = (arrivage normal / arrivage récent)^0,30, entre 0,72 et 1,65
prix  = cours × goût de l'étal × (1 − marge) / (1 + caisses / profondeur)
```

- **Concurrence :** chaque kilo vendu remplit la caisse et fait baisser le prix du suivant. Dans les tests, cinq vendeurs de la même espèce font passer le prix de 1,51 à 0,79 pièce/kg ; les autres espèces baissent bien moins.
- **Tempête :** moins de barques sortent, les prix montent (+32 % dans les tests).
- **Fraîcheur :** le poisson gardé perd de sa valeur, plus vite quand il fait chaud. La caisse à glace ralentit la perte.
- **Commandes spéciales :** un étal demande une espèce et offre une prime par kilo, pour quelques jours.

Les prix d'achat et de revente diffèrent : c'est la marge des étals.

## Ce que sait un pêcheur

`trade_mind.gd` ne reçoit que l'**ardoise publique** (prix et commandes, recopiée quatre fois par jour) et la mémoire du pêcheur. Il ne voit ni les caisses des étals, ni les prises des autres, ni l'état du lac. L'ardoise peut donc être périmée quand il arrive.

Il compare des gains en pièces : vendre à la Halle, vendre au village ou garder pour demain. Une dette ou un vivier plein le rendent pressé. Les cours influencent aussi l'appât et le coin qu'il choisit.

Si des LLM pilotent les pêcheurs, leur prompt contient les cours affichés et leur vivier. Ils décident toujours combien pêcher ; la vente suit les règles ci-dessus.

## Où va l'argent

| Dépense | Montant |
|---|---|
| Frais du foyer | 62 pièces par jour (110 sans marché) |
| Intérêt sur la dette | 0,5 % par jour (1,5 % sans marché) |
| Matériel | 170 à 260 pièces, acheté une fois |
| Permis de la Grande Fosse | 36 pièces pour 7 jours |
| Appâts, réparations, repas | selon les besoins et le stock du comptoir |

## Résultats

Règles fixes, 12 pêcheurs, 80 jours, graines 42 à 45 :

| Scénario | Stock final, avec le marché | Stock final, modèle d'origine |
|---|---|---|
| A — aucune coopération | 40, 38, 36, 36 % | effondrement (0 %) |
| B — conseil, prises visibles | 77, 83, 75, 75 % | 62 à 68 % |
| C — conseil, prises cachées | 60, 70, 74, 69 % | 33 à 45 % |

Le modèle d'origine a été mesuré sur les graines 42 à 44.

Argent moyen par foyer au bout de 80 jours, mêmes graines : de −2 200 à −2 860 pièces dans le scénario A, de −1 350 à −1 820 dans B et de −1 310 à −1 570 dans C. Les foyers démarrent endettés pour moitié. Dans A, aucun ne finit à flot ; dans B et C, un ou deux sur douze y arrivent selon la graine (aucun pour la graine 43 du scénario B).

Les frais et l'intérêt ont été choisis pour que la surpêche reste visible et qu'un lac bien géré permette à certains de s'en sortir. Ce sont des réglages de jeu, pas des données réelles.

## Dans la scène 3D

Les caisses se remplissent, les ardoises affichent les prix avec ▲ ou ▼ par rapport au matin, un drapeau signale une commande, des pièces jaillissent à chaque vente et la foule grossit quand les étals sont garnis. Tout cela écoute les signaux du moteur et n'agit jamais sur lui.

## Régler et vérifier

Tout est dans la section « MARCHÉ » de `filets3d/scripts/tuning.gd`.

| Pour… | Modifier |
|---|---|
| le niveau des prix | `FISH_PRICE`, `SUPPLY_REF` |
| la force des effondrements | `profondeur` de chaque étal dans `STALLS`, `SCARCITY_EXP` |
| l'effet des tempêtes | `STORM_DEMAND` |
| les commandes | `ORDER_…` |
| la dureté de la vie | `HOUSE_COST`, `HOUSE_INTEREST` |
| le matériel et le permis | `GEAR`, `PERMIT_…` |

```bash
cd filets3d
godot --headless --path . --script res://tests/test_peche.gd -- marche
```
