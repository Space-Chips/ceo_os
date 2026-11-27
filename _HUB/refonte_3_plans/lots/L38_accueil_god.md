# L38 — Accueil God : la carte Blackout de Gratuit/Pro, et les mini-apps de la config

Retours de Timo (22/11/2026), capture de l'accueil God juste après la config :
> « Pour God : il faut que la carte Blackout soit la même avec les mêmes mécaniques que celle dans normal et pro. »
> « Après la config, l'écran apparaît sans aucune mini app (je dois aller les activer) alors que dans la config je les avais activées. »

## Les mini-apps absentes

**Ce qui se passait.** À l'arrivée sur God, l'accueil lit le menu une première fois : la config God n'a pas encore eu lieu, le centre est vide (« Aucune mini-app activée »). Le guide ouvre alors la config God par-dessus l'accueil (`push('/control-center-setup?edit=true')`). Elle enregistre bien les modules, puis se ferme (`pop`). L'accueil ne relisait le menu qu'en entendant « retour sur /home » sur le `routeInformationProvider` de go_router. Or go_router 14 ne prévient personne quand une page poussée se ferme (`routerReportsNewRouteInformation` met la valeur à jour sans `notifyListeners`). L'accueil gardait donc le menu vide. Le guide, lui, relisait après son `await push` : il montrait les bons modules à côté d'un accueil vide.

**Correction.** Le menu est une vue de la configuration du centre, il se relit quand elle est écrite. `ControlCenterSetupStore.save` signale chaque écriture (`centreConfigurationChanged`, dans `core/app_events.dart`, sur le modèle de `appDataChanged`). L'accueil God l'écoute, regroupe les écritures d'une config (une par choix) en une lecture, et seule la lecture la plus récente répond : une lecture lente commencée avant ne peut pas remettre le menu vide par-dessus. L'écoute des routes est retirée.

Vérifié au banc : accueil chargé sur un centre vide, puis la config enregistre trois modules ; l'accueil se relit et les affiche.

## La carte Blackout

L'accueil God avait deux cartes à lui (`BlackoutEntryCard`, ou `_BlackoutGridCard` quand une seule app était active). Il prend maintenant `BlackoutHeroCard`, celle de Gratuit/Pro, avec ses gestes : un toucher ouvre Blackout, un appui d'une seconde sur la touche lance la session. Dans la page qui défile, un glissé parti de la touche annule la charge.

Mise en page : la page devient une `CustomScrollView`. La carte vient après les mini-apps et prend le reste de l'écran, comme sur l'accueil de base, dès que ce reste fait au moins 222 pt : sa face compacte, celle de l'accueil de base sur un SE. En dessous, la page défile jusqu'à une carte entière de 346 pt (sa face « regular », à la hauteur que lui donne l'accueil de base sur un iPhone 15). Jamais de carte coupée par le pli. La page défile jusqu'au bord bas de l'écran, sous l'indicateur d'accueil, et la dernière carte garde 12 pt plus cette marge (avant, la page s'arrêtait net au-dessus de l'indicateur). 14 pt au-dessus de la carte, 12 pt en dessous, comme sur l'accueil de base. Le réglage « Blackout » des widgets God la montre ou la cache, comme avant.

Défaut antérieur trouvé au rendu : une mini-app seule demandait une hauteur infinie et n'était pas dessinée. Elle passe maintenant par la règle que la grille avait déjà pour une carte seule sur sa rangée (la 3e sur trois) : pleine largeur, à la hauteur des carrés.

Relecture design (deux passages) : premier passage, 2 bloquants (coupure nette au-dessus de l'indicateur, carte amputée de son bas quand elle tenait presque) et l'écart de 16 pt, corrigés ; second passage : bon pour livrer. Laissés hors du lot, antérieurs et non pointés : l'encart « Aucune mini-app activée » (texte seul, rien à toucher), la carte seule pleine largeur qui reste une grande surface vide, les marges de texte différentes entre cartes.

`BlackoutEntryCard` et `_BlackoutGridCard` n'ont plus d'utilisateur et sont supprimées. L'ancien test de l'accueil de base cite `BlackoutHeroCard` à la place.

## Vérification

- Rendus SE / 15 / Pro Max, Carbon / Cloud / Ember, centres de 4, 2, 1 et 0 app (`test_visual/l38_godhome_test.dart`, hors git).
- Relecture design indépendante.
- `flutter analyze` : aucune erreur.
- Build iOS release.
