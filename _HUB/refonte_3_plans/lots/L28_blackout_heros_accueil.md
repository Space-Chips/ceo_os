# L28 — Blackout, le héros de l'accueil, qu'on lance d'un geste

Modèle : **Haiku** · Après L25 · Retour de Timo du 20/11/2026 (décision **D18**).

> « Le menu : il y a un trou au milieu. Blackout doit prendre toute la place laissée
> vide, et avoir une texture bien différente pour vraiment être le héros. Voire
> pouvoir déclencher Blackout direct depuis le menu (régler le temps et appuyer sur le
> bouton lancer : l'utilisateur a juste à ouvrir l'app et appuyer lancer). »

## Règle D11

Aucun test, aucune capture, aucun build. `flutter analyze` : 0 erreur, aucun nouveau
warning. **Ne contourne jamais le hook git** (guillemets typographiques interdits).

## 1. Blackout prend toute la place libre

`lib/features/base_home/base_home_screen.dart` : aujourd'hui un `Spacer` laisse un
trou entre la tuile Rang et la carte Blackout. La carte Blackout devient
**extensible** et occupe toute la hauteur restante (avec une hauteur minimale qui
garde tout son contenu visible sur un iPhone SE). L'accueil tient toujours sur un
seul écran sans défilement (D9), sur SE comme sur tablette.

## 2. Une texture de héros

La carte Blackout ne ressemble plus aux autres cartes en verre : fond profond et
dense (dégradé sombre, halo radial lumineux, grain fin), bord lumineux, typographie
plus grande. Elle doit se distinguer au premier regard, dans tous les thèmes (lis les
couleurs dans `AppColors`, ajoute-y les teintes de Blackout plutôt que des valeurs en
dur), en clair comme en sombre, avec un contraste de texte d'au moins 4,5:1.
`prefers-reduced-motion` / « Réduire les animations » : toute animation (halo qui
respire, etc.) s'arrête.

## 3. Lancer Blackout depuis l'accueil

Dans la carte :
- **la durée** : un sélecteur compact (pastilles 15 min · 30 min · 1 h · 2 h, ou une
  petite roue) ; les durées que le plan ne permet pas (gratuit : 1 × 30 min par jour,
  `allowance` du provider) portent un cadenas et ouvrent le paywall au toucher ;
- **le bouton « Lancer »** grand, avec un **appui long d'environ une seconde** et un
  anneau de progression : un toucher accidentel ne verrouille jamais le téléphone.
  Libellé « Maintiens pour lancer » / "Hold to start". Retour haptique à la fin ;
- au lancement, la session démarre (`setDuration` puis `startSession` du
  `CeoModeProvider`) et l'app montre l'écran Blackout en cours.

Les règles du démarrage sont **celles de l'écran Blackout**, pas une copie : accès
Temps d'écran (iOS) / protection (Android, écran d'explication de L20, reprise après
`true` de L24a), refus du plan (`daily_limit`, `too_long` → paywall), erreurs.
Extrais la logique de démarrage de `lib/features/ceo_mode/ceo_mode_screen.dart` dans un
endroit partagé (une fonction ou un petit contrôleur) que l'écran Blackout et la carte
de l'accueil appellent tous les deux. Le briefing de la première session reste : tant
qu'il n'a pas été vu, « Lancer » ouvre l'écran Blackout complet au lieu de lancer
direct.

Un toucher ailleurs sur la carte ouvre toujours l'écran Blackout complet. Pendant une
session en cours, la carte affiche le temps restant et ouvre la session.

## 4. L'aperçu de l'onboarding suit

`lib/features/control_center_setup/widgets/your_app_preview.dart` utilise
`BlackoutEntryCard` : l'aperçu doit montrer la nouvelle carte héros (non interactive,
sans déclencher de session). Ne modifie que ce qu'il faut dans l'aperçu.

## Avant tout

Travaille dans `/Users/timo/ceo_os-lots-c` (branche `lot/L28-blackout-heros` déjà créée
depuis `refonte/3-plans`, ne la recrée pas) ; `flutter pub get`. Lis ce brief, le PLAN
(D5, D9, D18, avancement L20 à L25), puis en entier `base_home_screen.dart`,
`lib/features/ceo_mode/widgets/blackout_entry_card.dart`, `ceo_mode_screen.dart`,
`lib/core/providers/ceo_mode_provider.dart`, `lib/features/screen_time_manager/screen_time_hub.dart`
(disposition `oneScreen`), `lib/core/theme/app_colors.dart`. Charge le skill
`clean-build-flutter`.

## Possède

`lib/features/base_home/`, `lib/features/ceo_mode/` (carte, écran, logique de démarrage
partagée), `lib/core/theme/app_colors.dart` (teintes de Blackout seulement),
`lib/features/control_center_setup/widgets/your_app_preview.dart` (adaptation à la
carte seulement), un bloc `// >>> L28` dans `language_overrides.dart` (en ET fr).
**Ne touche pas** au paywall ni aux étapes de l'onboarding (lots L26, L27 en
parallèle).

## Fin

`flutter analyze` propre ; commits en français sur `lot/L28-blackout-heros`, terminés
par `Co-Authored-By: Claude Haiku 5.5 <noreply@anthropic.com>` ; pas de push ; arbre
propre. Rapport : commits, ce qui a changé dans l'accueil (hauteurs sur SE), la
texture (couleurs ajoutées), le geste de lancement et la logique partagée, sortie
d'analyze, ce qui n'a pas pu être vérifié sans appareil.
