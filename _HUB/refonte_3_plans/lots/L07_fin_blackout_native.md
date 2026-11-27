# L07 — Fin de Blackout garantie côté natif

Modèle : **Sonnet** · Vague 3 · Dépend de : L06.

## Avant tout

1. `flutter pub get`, état de départ `flutter analyze` + `LANG=en_US.UTF-8 flutter test`.
2. Lis `_HUB/refonte_3_plans/PLAN.md` (§2.5, §3.1 T7, §7 pièges 1, 2, 9).
3. Lis `NATIVE_PLUGIN_INFO.md` et `docs/real_device_test_plan_blocking_stack.md`.

## Objectif

Une session Blackout se termine à l'heure prévue **même si l'utilisateur ne
rouvre jamais l'app** : le bouclier est levé, et la session est enregistrée comme
terminée à la prochaine ouverture.

## État actuel (vérifié le 09/10/2026)

- **iOS** : le bouclier est posé depuis l'app via `ManagedSettingsStore`
  (`ios/Runner/AppDelegate.swift`, drapeau `ceo_shield_enabled_v1` ≈ l. 187, 764-833),
  sans `DeviceActivitySchedule`. Il n'est levé que par `stopShield` appelé depuis
  Dart (minuterie, retour au premier plan, restauration).
- L'extension `FocusActivityMonitorExtension` existe déjà (périodes de repos et
  limites quotidiennes) mais ignore Blackout.
- **Android** : `MainActivity.kt:327-336` (`startCeoShield`, `ceo_shield_active`),
  `BlockPolicyRepository.kt:301-313`, `AppBlockEngine.kt:48`.
- Côté Dart : canal `com.ceoos.app/focus`, `startCeoShield` dans
  `lib/core/services/screen_time_service.dart:478`, appelé depuis
  `lib/core/providers/ceo_mode_provider.dart`.
- Si l'app est tuée puis rouverte après la fin prévue, la session est enregistrée
  `completed: true` (`ceo_mode_provider.dart:451-460`) : ce comportement est bon et doit rester.

## À faire

1. `startCeoShield` reçoit l'heure de fin prévue (`endsAt`).
2. **iOS** : au démarrage, planifier une activité `DeviceActivity` nommée pour
   Blackout, de maintenant à `endsAt` (durée minimale Apple : 15 min, c'est aussi le
   minimum du sélecteur). Dans l'extension, à `intervalDidEnd` de cette activité :
   lever le bouclier du **même** `ManagedSettingsStore` et écrire dans l'App Group
   que la session est finie. Une sortie anticipée côté app annule l'activité planifiée.
3. **Android** : stocker `endsAt` ; le moteur de blocage ignore le bouclier
   Blackout après cette heure, et une alarme le désactive proprement.
4. Ne change rien d'autre au comportement des sessions.

## Possède

`ios/Runner/AppDelegate.swift` (partie Blackout), `ios/FocusActivityMonitorExtension/**`,
les fichiers Kotlin Blackout cités ci-dessus, `lib/core/services/screen_time_service.dart`
(`startCeoShield`), `lib/core/providers/ceo_mode_provider.dart` (l'appel à
`startCeoShield` seulement).

## Gates de fin

- [ ] `flutter analyze` : 0 erreur, aucun nouveau warning sur les fichiers touchés.
- [ ] `LANG=en_US.UTF-8 flutter test` : tout vert.
- [ ] Build iOS simulateur OK : `flutter build ios --simulator --debug` (après `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 pod install` dans `ios/` si besoin).
- [ ] Build Android debug OK : `flutter build apk --debug`.
- [ ] **Test sur appareil réel, à faire avec Timo** (le bouclier ne marche pas en
  simulateur) — protocole écrit dans le rapport, résultat consigné :
  Blackout de 15 min → tuer l'app → attendre 16 min → les apps sont débloquées →
  rouvrir l'app → la session apparaît terminée, streak à jour.
- [ ] Commit sur ta branche, message en français.

## Rapport final

Fichiers touchés, protocole de test appareil et résultat, limites connues.
