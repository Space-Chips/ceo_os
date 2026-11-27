# L37 — La dernière app choisie pendant la config perdait son jeton

Retour de Timo (22/11/2026), capture de l'écran « Screen Time Control » :
> « Quand WakeApp bloque les apps que j'ai sélectionnées pendant la config, la première à chaque fois, nom et logo n'apparaissent pas. »

## Ce qui se passait

Sur iPhone, une app bloquée n'existe pour le système que par son jeton (la sélection opaque du sélecteur d'Apple), gardé sur l'appareil à côté de la ligne de l'app. Sans jeton, pas de nom ni de logo (le libellé natif d'Apple a besoin du jeton), et surtout **pas de blocage** : la synchro ne pousse au bouclier que les apps qui ont un jeton.

1. À l'arrivée sur l'accueil, `OnboardingBlocks.claim` crée les apps de la config une par une. Après chacune, `reportAppDataChange()` prévient le hub Temps d'écran.
2. Le hub relit la liste des apps, attend ses lectures plus lentes (journaux, rang), puis lance `syncNativeState` avec la liste qu'il a lue.
3. `syncNativeState` commençait par « nettoyer » les jetons : tout jeton dont l'app n'était pas dans cette liste était effacé. Pendant l'attente du hub, l'app suivante et son jeton avaient été créés : son jeton était effacé.
4. La liste s'affiche de la plus récente à la plus ancienne : l'app qui perd son jeton est la dernière créée, donc la première affichée. Elle garde le nom de secours « Blocked app » et n'est pas bloquée.

Le même effacement touchait l'ajout de plusieurs apps depuis l'écran Temps d'écran (le hub reste monté dessous).

Reproduit avec le vrai `ClassicBlockingCoordinator` (banc hors git, `test_visual/l37_token_race_test.dart`) : avant, `{app-1: token-1}`, le jeton 2 a disparu ; après, les deux restent.

## Correction

La synchro ne supprime plus aucun jeton : elle lit et pousse au système, sans effacer. Chaque suppression d'app retire déjà son propre jeton (les 4 chemins de suppression de l'écran Temps d'écran). Un jeton orphelin ne gêne rien : la synchro ne lit que les jetons des apps de la liste. `prune` n'a plus d'appelant et part avec son test.

## Ce que la correction ne répare pas

Un jeton effacé est perdu : la sélection n'était gardée que le temps de la réclamation. Sur l'iPhone de Timo, la ligne « Blocked app » reste sans jeton ; la supprimer et rechoisir l'app (ou refaire la config sur une installation neuve). La refonte n'étant pas sortie, aucun utilisateur en production n'est touché.

## Vérification

- Reproduction avant/après (ci-dessus).
- `flutter analyze` : aucune erreur.
- Build iOS release.
