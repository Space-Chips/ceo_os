# L20 — Android : Blackout sûr, service fiable, une seule permission expliquée

Modèle : **Haiku** · Après L19 · Demande de Timo du 01/11/2026 : « toute la partie
Android native sur le temps d'écran actualisée et qui fonctionne au poil […] Blackout
fonctionne partout. Exactement comme Apple. »

Référence obligatoire : `_HUB/refonte_3_plans/AUDIT_ANDROID_2026-11-01.md` (écarts
C1, C2, C3, C6, F1, F2, F3, F4, F5, G1). Ce lot est le premier de la série Android
(L20 → L21 ce qui se bloque → L22 détection et plus de Focus → L23 alignements iOS).

## Règle D11, et ce qu'elle ne couvre pas

Aucun test, aucune capture. `flutter analyze` (0 erreur, aucun nouveau warning).
**`flutter analyze` ne compile pas le Kotlin** : relis chaque fichier Kotlin modifié
ligne à ligne (imports, types nullables, API minimales — `minSdk = 26`, cible 36). Ne
lance pas de build (disque presque plein) : l'orchestrateur construit l'APK après
relecture, et une erreur Kotlin fera échouer le lot.

## 1. Blackout : l'essentiel ne bloque jamais un appel ni un réveil (C1, C6)

Dans `K/BlockPolicyRepository.kt` (`getBlackoutEssentialPackages`, `findCalendarPackages`,
la recherche des lanceurs) et `K/ModeResolver.kt` :
- Identifier les apps par les **intentions système**, plus par des noms :
  - composeur par défaut (`TelecomManager.defaultDialerPackage`), composeur système
    (`TelecomManager.systemDialerPackage`, API 29+, protégé par un test de version),
    les apps qui répondent à `Intent.ACTION_DIAL`, et `com.android.phone` /
    `com.android.server.telecom` (appel d'urgence et Telecom, présents ou non) ;
  - les écrans d'appel : services qui répondent à `android.telecom.InCallService`
    (couvre `com.samsung.android.incallui` et équivalents) ;
  - l'horloge et sa sonnerie : apps qui répondent à `AlarmClock.ACTION_SHOW_ALARMS`
    ou `AlarmClock.ACTION_SET_ALARM` ;
  - SMS par défaut (déjà là) ;
  - calendrier : apps qui répondent à `Intent.ACTION_INSERT` sur
    `CalendarContract.Events.CONTENT_URI` (remplace la recherche par nom
    calendar/agenda/calendrier) ;
  - lanceurs : `Intent.ACTION_MAIN` + `Intent.CATEGORY_HOME`.
- Déclarer chacune de ces intentions dans `<queries>` de `RES/AndroidManifest.xml`
  (HOME, DIAL, InCallService, SHOW_ALARMS / SET_ALARM, INSERT calendrier, SENDTO
  smsto), sinon Android 11+ les cache à l'app (C6).
- **Calculer cet ensemble une fois et le garder en mémoire** ; le recalculer quand une
  app est installée ou désinstallée (`ACTION_PACKAGE_ADDED` / `REMOVED` /
  `REPLACED`, receveur déclaré ou enregistré par le service). Plus aucune recherche
  à chaque événement d'accessibilité.

## 2. Le service est vivant, ou on le dit (C2, C3)

- « Autorisé » = service **coché dans les Réglages ET connecté** (drapeau mis à vrai
  dans `onServiceConnected`, à faux dans `onUnbind` / `onDestroy` ; même processus,
  un champ statique suffit). `MainActivity.kt:28-35` et l'état renvoyé au Dart
  suivent cette règle.
- `startCeoShield` **refuse** de démarrer si le service n'est pas connecté (erreur
  claire renvoyée au Dart), comme iOS refuse quand la fin ne peut pas être garantie.
  Le Dart (`LIB/core/providers/ceo_mode_provider.dart`) ne consomme pas la session
  gratuite dans ce cas et ouvre l'écran des permissions (§3).
- Si le service est coupé pendant un Blackout actif (`onUnbind` / `onDestroy` avec
  une session en cours) : notification locale « La protection est coupée : Blackout
  ne bloque plus rien. » (FR/EN, canal de notification existant de l'app si
  possible). Au retour dans l'app pendant une session, l'écran Blackout vérifie le
  service et, s'il est coupé, l'affiche avec un bouton vers les Réglages.

## 3. Une seule permission, expliquée avant d'ouvrir les Réglages (F1, F2, F5, G1)

- **Superposition supprimée** : l'écran de blocage est une fenêtre d'accessibilité
  (`K/AppBlockingOverlay.kt:263-264`, vérifie-le) ; retire `SYSTEM_ALERT_WINDOW` du
  manifeste, la vérification et l'ouverture des réglages de superposition (Kotlin,
  `LIB/core/services/screen_time_service.dart`, `LIB/features/setup/setup_flow_controller.dart`,
  `AndroidProtectionStep.overlay`).
- **Accès à l'utilisation** demandé seulement quand l'utilisateur pose sa première
  limite quotidienne d'app (dans l'éditeur de limite de
  `LIB/features/legacy/screen_time_screen.dart`), avec une explication d'une phrase
  avant d'ouvrir les Réglages. Il ne fait plus partie de « autorisé ».
- **L'écran des permissions** (`LIB/features/setup/setup_flow_screen.dart`) est
  reconstruit en **écran d'explication** conforme à Google Play, affiché avant toute
  ouverture des Réglages d'accessibilité :
  - ce que WakeApp lit : l'app au premier plan, et l'adresse affichée dans les
    navigateurs pour bloquer les sites ; à quoi ça sert : appliquer les blocages, les
    limites et Blackout ; que tout reste sur l'appareil ; que WakeApp ne lit ni les
    messages ni ce que tu tapes ;
  - deux boutons : « Accepter et ouvrir les réglages » / « Pas maintenant » ;
  - une aide toujours visible pour l'APK installé hors Play (Android 13+ grise
    l'interrupteur) : FR « Interrupteur grisé ? Réglages › Applications › WakeApp ›
    ⋮ › Autoriser les paramètres restreints. » (EN équivalent) — la clé
    `setup_if_switch_disabled` existe, réutilise-la si elle convient ;
  - au retour des Réglages, l'écran revérifie et se ferme tout seul si le service
    est actif ; sinon il reste, sans dialogue d'erreur.
  - Textes FR/EN dans un bloc `// >>> L20` de `language_overrides.dart`, tutoiement.
- Cet écran devient **le seul chemin** : le premier blocage (déjà branché par L18) et
  le démarrage d'un Blackout l'ouvrent (route `/setup`, paramètre `origin` accepté
  pour les deux — adapte la redirection de `LIB/core/router/app_router.dart` qui
  n'accepte aujourd'hui que `screen-time`). `LIB/core/utils/android_protection_disclosure.dart`
  et ses appels (`ceo_mode_screen.dart:174, 227, 251`, `screen_time_screen.dart:405,
  460, 478`) disparaissent, remplacés par ce chemin.
- **Plus de refus imaginaire (F2)** : après un passage dans les Réglages, on
  revérifie l'état au lieu de conclure au refus ; aucun dialogue d'erreur au retour.

## 4. Les notifications ne tombent plus en bloc (F4)

Dans `LIB/core/notifications/notification_scheduler.dart` : sur Android, si
`canScheduleExactNotifications()` répond non, programmer en
`AndroidScheduleMode.inexactAllowWhileIdle` au lieu de l'exact ; protéger **chaque**
notification de la boucle séparément, pour qu'une erreur n'emporte plus les
suivantes. Ne demande pas la permission d'alarme exacte dans ce lot (à noter dans le
rapport).

## Avant tout

Mise en place dans `~/ceo_os-lots` : `git status` propre, puis
`git checkout -b lot/L20-android-blackout-permissions refonte/3-plans`, puis
`flutter pub get`. Lis ce brief, l'audit en entier, puis en entier les fichiers
Kotlin de `K/`, `RES/AndroidManifest.xml`, `RES/res/xml/accessibility_service_config.xml`,
et côté Dart `screen_time_service.dart`, `setup_flow_controller.dart`,
`setup_flow_screen.dart`, `ceo_mode_provider.dart`, `ceo_mode_screen.dart`,
`app_router.dart`, `notification_scheduler.dart`, et les branches Android de
`screen_time_screen.dart`. Charge le skill `clean-build-flutter`.

## Possède

`android/app/src/main/` (Kotlin, manifeste, ressources), `lib/core/services/screen_time_service.dart`,
`lib/features/setup/`, `lib/core/utils/android_protection_disclosure.dart` (suppression),
`lib/core/providers/ceo_mode_provider.dart` et `lib/features/ceo_mode/ceo_mode_screen.dart`
(branches Android seulement), `lib/features/legacy/screen_time_screen.dart` (branches
Android et éditeur de limite seulement), `lib/core/router/app_router.dart` (redirection
`/setup`), `lib/core/notifications/notification_scheduler.dart`, un bloc `// >>> L20`
dans `language_overrides.dart`. **Ne touche pas** au code iOS ni aux écarts réservés
aux lots suivants (sélecteur d'apps, limites des sites, filtre adulte, performance de
détection, multi-fenêtres, restes de Focus hors des fichiers que tu modifies déjà).

## Fin

`flutter analyze` propre ; commits en français sur `lot/L20-android-blackout-permissions` ;
pas de push ; arbre propre. Rapport : commits ; pour chaque point (C1, C2, C3, C6, F1,
F2, F5, G1, F4) ce qui a été fait, où (fichier:ligne) et ce qui reste ; la liste des
intentions déclarées dans `<queries>` ; les textes FR/EN de l'écran d'explication ;
la sortie d'analyze ; ce que tu n'as pas pu vérifier sans appareil.
