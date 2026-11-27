# L24b — Recette de code, côté Android natif : rien ne se bloque à tort

Modèle : **Haiku** · Après L24a · Exigence de Timo du 01/11/2026 : « sans bug aucun ou
fragilité, délai, esthétique ou fonctionnel ».

Source : relecture indépendante de L18 à L22 (orchestrateur, 01/11). Numéros entre
crochets = numéros de la relecture.

## Règle D11, et ce qu'elle ne couvre pas

Aucun test, aucune capture, aucun build. `flutter analyze` (0 erreur, aucun nouveau
warning). **`flutter analyze` ne compile pas le Kotlin** : relis chaque fichier Kotlin
modifié ligne à ligne (imports, nullabilité, `Build.VERSION.SDK_INT`, `minSdk = 26`).
L'orchestrateur construit l'APK après relecture.

## Corrections

1. **[2] Une app bloquée en picture-in-picture ou en fenêtre flottante verrouille le
   téléphone.** Depuis L22, toute fenêtre bloquée visible déclenche l'écran de blocage
   plein écran, qui recouvre aussi WakeApp, les essentiels et l'écran d'appel. Règle :
   - fenêtre bloquée **active** (plein écran) : écran de blocage plein écran, comme
     aujourd'hui ;
   - fenêtre bloquée **non active** (PiP, fenêtre flottante, autre moitié d'un écran
     partagé) : l'écran de blocage ne couvre **que ses limites**
     (`AccessibilityWindowInfo.getBoundsInScreen`), la fenêtre active autorisée
     (WakeApp, essentiels, toute app permise) reste visible et utilisable ;
   - plusieurs fenêtres bloquées non actives : une couverture par fenêtre, ou la plus
     simple solution correcte que tu justifies.
   `BlockingAccessibilityService.kt` (vers 309-369) et `AppBlockingOverlay.kt`.

2. **[3] Accès à l'utilisation retiré : des apps restent bloquées pour toujours.**
   `BlockPolicyRepository.kt` (vers 248-259) garde la liste des apps « au-dessus de la
   limite » sans date ni contrôle de la configuration. Dater la décision gardée (vidée
   au changement de jour, comme les sites), et la croiser avec les limites encore
   configurées : une limite supprimée débloque l'app tout de suite.

3. **[4] Le sélecteur d'apps gèle l'interface.** `MainActivity.kt` (vers 78-140, appel
   vers 194) : tout le travail (requête, icônes, PNG) sur un exécuteur en arrière-plan,
   réponse au Dart sur le fil principal ; icônes réduites à environ 96 px, avec un
   cache mémoire par paquet invalidé au changement de paquets. Côté Dart,
   `app_selection_sheet.dart` (vers 616) décode les icônes avec `cacheWidth`.

4. **[8] L'accueil Android affiche toujours « 0 min ».** `screen_time_hub_source.dart`
   lit `screen_time_logs`, que rien n'écrit. Sur Android : une méthode native qui rend
   le temps d'écran du jour (somme du temps au premier plan de toutes les apps, hors
   lanceurs, WakeApp et interface système) et la moyenne des 7 derniers jours (événements
   ou statistiques d'usage, calculés hors fil principal, en cache quelques minutes).
   Sans accès à l'utilisation : des tirets « — », jamais « 0 min ». iOS n'est pas touché.

5. **[9] Paramètres pendant Blackout (Google Play).** La politique Play sur l'API
   d'accessibilité interdit d'empêcher l'utilisateur de désactiver le service ou de
   désinstaller l'app. Et iOS ne peut pas bloquer Réglages. Décision : **Paramètres
   n'est jamais bloqué**, ni par Blackout ni par une catégorie, explicitement (pas
   par l'effet de `FallbackHome`). Si l'utilisateur coupe le service pendant un
   Blackout, la notification « protection coupée » de L20 le dit.
   - Exposer aussi au Dart la différence « coché dans les Paramètres » / « connecté »,
     pour l'aide de l'écran d'explication (L24a, point 9).

6. **[10] Le délai de 100 ms retarde la détection des sites.** Remettre
   `notificationTimeout="0"` et limiter le rythme dans le code : réagir au premier
   événement tout de suite, puis regrouper les suivants (par exemple au plus une
   évaluation de contenu toutes les 150 ms, la dernière toujours exécutée). Corriger le
   commentaire du XML.

7. **[12] Sites non lus dans la moitié basse d'un écran partagé.** `ForegroundAppDetector.kt`
   (vers 306-318) : raisonner par rapport aux limites de la fenêtre, plus avec des
   seuils absolus en pixels et une hauteur d'écran figée à la connexion.

8. **[15] Notifications natives.**
   - Petite icône monochrome dédiée (vecteur `res/drawable/ic_stat_wakeapp.xml`,
     silhouette blanche simple), utilisée par `BlockingNotifications` et par les
     notifications Dart (`lib/core/notifications/notification_center.dart`,
     `AndroidInitializationSettings` et détails Android).
   - « Plus que N min » et « Limite atteinte » d'une même limite partagent un
     identifiant : la seconde remplace la première.
   - « La protection est coupée » suit la langue de l'app (comme les limites), plus
     celle de l'appareil.

9. **[16] Écran de blocage.**
   - Filtre adulte : un message générique « Contenu adulte bloqué » / "Adult content
     blocked", sans afficher le domaine.
   - Ponctuation des titres FR et EN cohérente (aucun point final dans les titres).
   - Description du service (`res/values*/strings.xml`) : la tournure « …que tu
     choisis, et Blackout » se lit mal ; FR « WakeApp bloque les apps et les sites que
     tu choisis, et applique Blackout. » (EN équivalent), le reste inchangé.

## Avant tout

Dans `~/ceo_os-lots` : `git status` propre, puis
`git checkout -b lot/L24b-recette-android refonte/3-plans` (après la fusion de L24a),
puis `flutter pub get`. Lis ce brief, les entrées L20 à L24a de l'avancement du PLAN,
puis en entier les fichiers Kotlin de `android/app/src/main/kotlin/com/wakeapp/ceoos/`
et les fichiers Dart cités. Charge le skill `clean-build-flutter`.

## Possède

`android/app/src/main/` (Kotlin, ressources, XML), `lib/features/screen_time_manager/screen_time_hub_source.dart`,
`lib/core/services/screen_time_service.dart`, `lib/features/screen_time_manager/widgets/app_selection_sheet.dart`
(point 3 seulement), `lib/core/notifications/notification_center.dart` (icône
seulement), `lib/features/setup/setup_flow_controller.dart` (point 5 seulement). Pas de
Swift.

## Fin

`flutter analyze` propre ; commits en français sur `lot/L24b-recette-android`,
terminés par `Co-Authored-By: Claude Haiku 5.5 <noreply@anthropic.com>` ; pas de
push ; arbre propre. Rapport : commits, point par point (fichier:ligne), sortie
d'analyze, ce que tu n'as pas pu vérifier sans appareil.
