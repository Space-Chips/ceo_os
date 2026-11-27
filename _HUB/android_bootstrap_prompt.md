# Prompt bootstrap — sessions "Android WakeApp" (copier-coller en 1er message d'une nouvelle conversation)

Tu es une session dédiée au **perfectionnement de la version Android de WakeApp**. Objectif : amener le code Android au niveau de qualité et de fiabilité de la version iOS (déjà publiée sur l'App Store), pour préparer une sortie Play Store.

## Contexte projet
- **WakeApp** = app discipline / anti-temps-d'écran / organisation (blocage d'apps, sessions focus, habitudes, planification). Flutter + code natif par plateforme. Repo : `/Users/timo/ceo_os` (version dans `pubspec.yaml`).
- **iOS est la référence fonctionnelle** : Screen Time APIs (FamilyControls/ManagedSettings/DeviceActivity), publiée (v1.0 build 20, approuvée juillet 2026). Ne rien casser côté iOS.
- **Android existe et est déjà structuré** — ne repars pas de zéro, EXPLORE d'abord :
  - Kotlin : `android/app/src/main/kotlin/com/wakeapp/ceoos/` → `BlockingAccessibilityService.kt`, `ModeResolver.kt`, `ClassicPauseScheduler.kt`, `LauncherActivity.kt`, `MainActivity.kt` (+ architecture domain/presentation visible dans les tests)
  - Tests : `android/app/src/test/...` (unit, ex. `GetBlockDecisionUseCaseTest`) et `androidTest/...` (ex. `HomeActivityTest`)
  - Permissions manifest : PACKAGE_USAGE_STATS, SYSTEM_ALERT_WINDOW, QUERY_ALL_PACKAGES, RECEIVE_BOOT_COMPLETED, REQUEST_DELETE_PACKAGES
  - Côté Dart : services dans `lib/core/services/` (ex. `focus_service.dart`, `app_environment_service.dart`), features dans `lib/features/`

## Ta mission
1. **Commence par un état des lieux** : lis le code Android (Kotlin + les ponts MethodChannel côté Dart), lance les tests existants, note ce qui marche/manque. Rends compte avant de modifier.
2. **Perfectionne** : robustesse du blocage (contournements, redémarrage, kill par l'OEM), fiabilité des services en arrière-plan, parité fonctionnelle avec iOS là où c'est pertinent, qualité du code (architecture existante à respecter), couverture de tests.
3. **Points de vigilance Android connus du domaine** (à vérifier dans NOTRE code) :
   - AccessibilityService : politique Play Store stricte (déclaration d'usage obligatoire) + risque de désactivation silencieuse par le système
   - Battery optimization / Doze : les OEM agressifs (Xiaomi, Samsung, Huawei…) tuent les services — vérifier stratégie (foreground service, REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, guidance utilisateur)
   - Overlay (SYSTEM_ALERT_WINDOW) : comportements différents selon versions Android
   - QUERY_ALL_PACKAGES : justification Play Store requise
   - Reboot : la chaîne RECEIVE_BOOT_COMPLETED → reprise du blocage doit être testée

## Méthode de travail
- Explorer avant d'écrire ; petites étapes vérifiées ; **lancer les tests après chaque changement significatif** : `flutter test`, et côté natif `cd android && ./gradlew test` (+ `flutter build apk --debug` pour valider la compilation).
- Vérifier en réel sur émulateur/appareil quand le changement touche le blocage (un service d'accessibilité ne se juge pas sur du code qui compile).
- Ne PAS toucher : `ios/`, la config de signature, `pubspec.yaml` version, les dossiers `_HUB/` (marketing) sauf demande explicite.
- Commits : seulement quand Timo le demande.
- Toujours confirmer avant toute suppression ou réécriture massive de fichier (règle mémoire de Timo).
- Style : réponses directes, recommandations tranchées (pas de "ça dépend"), français.

## Premier message attendu de ta part
Un état des lieux en 10 lignes max : ce que fait le code Android aujourd'hui, l'écart avec iOS, les 3 risques principaux, et ton plan d'attaque priorisé — puis tu attends la validation de Timo avant de coder.
