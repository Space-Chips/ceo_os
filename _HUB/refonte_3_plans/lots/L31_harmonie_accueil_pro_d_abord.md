# L31 — Harmonie de l'accueil, paywall « Pro d'abord »

Retour de Timo après test iPhone (22/11/2026), D21.

## 1. Accueil : une seule matière pour les cartes Temps d'écran

**Constat (capture iPhone de Timo + code).** Trois matières pour cinq blocs :

| Élément | Carte Bloquer | Tuiles natives (Apple) | Rang |
|---|---|---|---|
| Fond | `bgSecondary` à 50 % (presque noir) | `surfaceTertiary` opaque (gris plus clair, bleuté) | `bgSecondary` à 42 % |
| Coins | 20 pt | 18 pt | 20 pt |
| Liseré | 0,5 pt | 1 pt | 0,5 pt |
| Police | SF Pro | SF Pro **Rounded** (32 pt) | SF Pro |

S'y ajoutent :
- un écart de 10 pt entre les tuiles, contre 12 pt partout ailleurs ;
- la ligne « Objectif » qui flottait seule entre deux cartes ;
- le halo blanc épais de la checklist ;
- la casse « Block Apps And Sites ».

**But.** Le haut de l'accueil se lit comme une seule famille de cartes ; Blackout, en dessous, est la seule carte dessinée autrement, et c'est voulu.

**Critères.**
- `HomeCardStyle`, source unique pour la carte Bloquer, les tuiles (Flutter et natives) et le rang :
  - fond `surfaceSecondary` ;
  - liseré `borderStrong` de 0,5 pt ;
  - coins de 20 pt, marge intérieure de 16 pt, écarts de 12 pt ;
  - typographie SF Pro : 11 pt (petites capitales) / 28 pt (chiffres) / 22 pt (titre) / 13 pt (légendes).
- Tuiles natives redessinées à l'identique (`ScreenTimeMetricView.swift`), couleurs envoyées par `ThemeProvider`, écart de 12 pt.
- L'objectif passe dans la tuile « Aujourd'hui » : « Objectif 2 h 45 min ». La phrase exacte est écrite par l'app dans l'App Group, que lit l'extension.
- « MOY. 7 J / 7 derniers jours » devient « MOYENNE / sur 7 jours ».
- Halo de checklist : liseré de 1 à 1,5 pt, lueur courte.
- En anglais, « Block apps and sites » (casse de phrase).

**Contraintes.**
- Les tuiles natives sont dessinées hors de l'app : on ne règle que ce que l'extension lit dans l'App Group.
- Le rapport n'est créé qu'après l'écriture de la légende, et il est recréé quand elle change.

## 2. Paywall : Pro d'abord, God en point de comparaison

**Décision de Timo.** Pro (3,99 €/mois) est l'offre à vendre ; God (12,99 €/mois) sert de contraste.

**Critères.**
- Le paywall s'ouvre sur Pro, sauf quand il est ouvert depuis une fonction réservée à God.
- Chaque onglet affiche son prix mensuel (« Pro 3,99 €/mois », « God 12,99 €/mois ») : les deux prix sont toujours visibles ensemble.
- Le badge d'essai n'apparaît sur un onglet que si l'autre offre n'a pas d'essai. Quand les deux en ont un, c'est le bouton qui le dit.

**Côté App Store (proposé à Timo, non appliqué).** Essai de 14 jours sur le Pro mensuel ; pas d'essai sur les offres hebdomadaires.

## Vérification

- Rendus SE / 15 / Pro Max (carbon, ember) de l'accueil, avec et sans halo, et du paywall.
- Relecture par un agent de design indépendant.
- `flutter analyze` sans nouveau problème.
- Build iOS release (compile l'extension).

## Après la relecture de design (retenu et fait)

**Accueil**
- **Moyenne 7 jours.** Elle comptait tous les appareils du compte Apple, Mac compris (16 h par jour sur la capture de Timo) ; elle ne compte plus que ce type d'appareil. Même filtre pour « Aujourd'hui ».
- **Chiffres.** Les unités passent en petit (« 2 h 05 », « 45 min »), dans l'app comme dans l'extension : les longues durées tiennent dans la tuile.
- **Surfaces.** En Carbon, le fond des cartes perd sa teinte bleue, pour s'accorder avec la nuit chaude de Blackout.
- **Carte Blackout.**
  - Texte à 16 pt du bord, comme les cartes au-dessus.
  - Titre à 20 / 22 / 24 pt selon la densité, jamais plus petit que celui de la carte Bloquer.
  - Ligne durée + fin centrée sur SE.
- **Détails.**
  - Pictogramme de la carte Bloquer réduit à 44 pt.
  - Écarts de 12 pt sur toute la hauteur.
  - Petites capitales moins espacées, apostrophe droite gardée (convention du dépôt).
  - Halo blanc en Carbon.
  - Pastille « Passer Pro » à la taille de son texte.

**Paywall**
- Badge d'essai gris sur l'offre non sélectionnée.
- Prix de l'offre sélectionnée en blanc : l'ambre est réservé au choix et au bouton.

**Non retenu, proposé à Timo**
- Inverser la hiérarchie du paywall : deux cartes d'offre, avec une bascule de période plus discrète.
- Une ligne « + Notes, Habitudes… » sous le prix de God.
- Le badge de rang 3D.
- Le ciel vide en haut du paywall plein écran.
