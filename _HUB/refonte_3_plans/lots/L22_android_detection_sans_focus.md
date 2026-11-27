# L22 — Android : détection instantanée, sans faille, et plus aucune trace de Focus

Modèle : **Haiku** · Après L21 · Demande de Timo du 01/11/2026 (« plus de focus.
Apps se bloquent bien […] exactement comme Apple »).

Référence obligatoire : `_HUB/refonte_3_plans/AUDIT_ANDROID_2026-11-01.md`, écarts
**A1, A2, B2, B3, B4, G2, H**, et les entrées L20 et L21 de l'avancement du PLAN.

## Règle D11, et ce qu'elle ne couvre pas

Aucun test, aucune capture, aucun build. `flutter analyze` (0 erreur, aucun nouveau
warning). **`flutter analyze` ne compile pas le Kotlin** : relis chaque fichier
Kotlin modifié ligne à ligne (imports, nullabilité, API protégées par
`Build.VERSION.SDK_INT`, `minSdk = 26`). L'orchestrateur construit l'APK après
relecture ; une erreur Kotlin fait échouer le lot.

## 1. Toutes les fenêtres visibles sont vérifiées (B2)

Aujourd'hui seule la fenêtre active est lue (`rootInActiveWindow`). Avec
`flagRetrieveInteractiveWindows` (déjà demandé), lire **toutes les fenêtres d'app
visibles** (`windows`, type `TYPE_APPLICATION`, y compris picture-in-picture et
fenêtres flottantes) : si l'une appartient à une app bloquée, l'écran de blocage
s'affiche. Écran partagé : l'app bloquée ne reste jamais visible ni utilisable, même
quand l'autre moitié a le focus. L'écran de blocage couvre tout l'écran, comme
aujourd'hui.

## 2. Rapide et sobre (B3)

- Plus de relecture complète de l'état à chaque événement
  (`BlockingAccessibilityService.kt`, la relecture forcée relevée par l'audit) :
  l'état n'est relu que quand les préférences observées changent (l'écouteur existe
  déjà) ou quand le jour change.
- `ForegroundAppDetector.kt` : supprimer les parcours de l'arbre dont le résultat
  n'est jamais utilisé ; un seul parcours par événement dans un navigateur, et
  seulement dans un navigateur.
- `notificationTimeout` raisonnable dans `accessibility_service_config.xml` (de
  l'ordre de 100 ms) pour regrouper les rafales d'événements, sans retarder le
  premier blocage.
- Le travail lourd (requêtes de paquets, lecture d'usage) hors du fil principal ;
  seuls l'affichage et le masquage de l'écran de blocage restent sur le fil principal.

## 3. L'écran de blocage (B4)

- Textes en FR et EN selon la langue de l'app (celle que `syncScreenTimeLanguage`
  stocke depuis L21, lue comme le fait `BlockingNotifications`), plus aucun texte
  anglais en dur. Mêmes formulations que l'écran de blocage iOS quand elles existent.
- Supprimer la branche « FOCUS MODE » (`AppBlockingOverlay.kt`).
- À l'affichage, mettre en pause le son de l'app recouverte : demander le focus
  audio (`AudioManager`, `AUDIOFOCUS_GAIN_TRANSIENT`, avec `AudioFocusRequest`) et le
  rendre au masquage. Une vidéo bloquée ne continue plus de jouer sous l'écran.

## 4. Plus aucune trace de Focus (A1, A2)

- Textes visibles : « Focus Protection » / « Protection Focus » remplacé par
  « Temps d'écran » / "Screen Time" partout où Android l'affiche
  (`LIB/features/screen_time_manager/screen_time_manager_screen.dart`, les lignes
  relevées dans `LIB/features/legacy/screen_time_screen.dart`) ; clé `focus_protection`
  supprimée si elle n'a plus d'appelant.
- Code Focus mort côté natif et Dart listé par l'audit (A2) : drapeaux, modes,
  méthodes et chaînes (`setup_unlock_focus_blackout`, « Hors Focus », etc.) qui n'ont
  plus d'appelant. Garde le nom du canal `com.ceoos.app/focus` (partagé avec iOS,
  invisible) et les types Dart partagés avec iOS.

## 5. Le service n'écoute plus la saisie (G2)

`accessibility_service_config.xml` : ne garder que les types d'événements utiles au
blocage (changement de fenêtre, de fenêtres, de contenu de fenêtre pour la barre
d'adresse). Retirer texte modifié, sélection de texte et focus de vue. Vérifie que la
lecture de l'adresse des navigateurs (L21) marche toujours avec les événements
gardés. Puis relis les textes de l'écran d'explication (bloc `// >>> L20`) et la
description du service (`res/values*/strings.xml`) : ils doivent rester exacts.

## 6. Code Android mort (H)

Supprimer ce que l'audit liste et qui n'a toujours aucun appelant après L20 et L21 :
`BlockingLogger.record` (et l'écran de débogage vide s'il ne sert plus),
`ForegroundAppDetector.clearRecentDomain`, `hideIfShowingForOtherPackage`, méthodes
du canal sans appelant Dart, layouts orphelins `activity_home.xml`,
`fragment_app_drawer.xml`, `item_app_icon.xml`. Vérifie chaque appelant avant de
supprimer (Kotlin, Dart, manifeste, ressources).

## 7. Le temps restant affiché est le vrai

L'éditeur (`_blockedItemHint` dans `screen_time_screen.dart`) lit le temps passé dans
les journaux Dart, pas le compteur natif de L21. Sur Android, exposer le temps du
jour par app, catégorie et site depuis le natif (une méthode du canal qui lit
`AppUsageClock` et le suivi des sites) et l'afficher dans l'éditeur.

## Avant tout

Mise en place dans `~/ceo_os-lots` : `git status` propre, puis
`git checkout -b lot/L22-android-detection-sans-focus refonte/3-plans`, puis
`flutter pub get`. Lis ce brief, l'audit, les entrées L20 et L21 du PLAN, puis en
entier les fichiers Kotlin de `K/`, `accessibility_service_config.xml`, et côté Dart
`screen_time_service.dart`, `screen_time_manager_screen.dart` et les branches Android
de `screen_time_screen.dart`. Charge le skill `clean-build-flutter`.

## Possède

`android/app/src/main/` (Kotlin, ressources, manifeste), `lib/core/services/screen_time_service.dart`,
`lib/features/screen_time_manager/screen_time_manager_screen.dart`,
`lib/features/legacy/screen_time_screen.dart` (branches Android et éditeur),
`lib/core/providers/language_provider.dart` et `language_overrides.dart` (textes
Focus et bloc `// >>> L22`), le Dart Focus mort que l'audit liste. **Ne touche pas**
au code iOS (Swift) ni aux chemins Dart iOS (L23).

## Fin

`flutter analyze` propre ; commits en français sur `lot/L22-android-detection-sans-focus` ;
pas de push ; arbre propre. Rapport : commits ; pour chaque point (B2, B3, B4, A1,
A2, G2, H, temps restant) ce qui a été fait, où (fichier:ligne) et ce qui reste ; la
liste de ce qui a été supprimé ; la sortie d'analyze ; ce que tu n'as pas pu vérifier
sans appareil.
