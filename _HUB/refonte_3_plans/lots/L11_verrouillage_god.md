# L11 — Verrouillage des surfaces God

Modèle : **Sonnet** · Vague 3 · Dépend de : L05 (et L02).

## Avant tout

1. `flutter pub get`, état de départ `flutter analyze` + `LANG=en_US.UTF-8 flutter test`.
2. Lis `_HUB/refonte_3_plans/PLAN.md` (§1, §2.11, §3.1 T8, §3.2 D2, §4.3).
3. Charge le skill `clean-build-flutter`.

## Objectif

Sous God, aucun chemin ne mène à Notes, To-Do, Habits, Schedule ou Dashboard :
ni l'accueil, ni un lien, ni une notification, ni un widget. Quand un utilisateur
perd God, tout ce qui en dépend s'éteint proprement, et **aucune donnée n'est
supprimée**. Pas d'écran d'explication (décision D2).

## État actuel (vérifié le 09/10/2026)

- Routeur sans garde de plan (`lib/core/router/app_router.dart`).
- `_allowedExternalNavPaths` (`lib/main.dart:147-170`) inclut les routes God.
- `TaskProvider` et `HabitProvider` sont créés au démarrage pour tout le monde
  (`lib/main.dart:94-95`) et enregistrent les notifications agenda / tâches / habits
  (`task_provider.dart:37-48`, `habit_provider.dart:36`).
- Les types de notification agenda routent vers `/calendar`, `/habits`, `/tasks`,
  `/dashboard` (`lib/core/notifications/notification_catalog.dart:100-190`).
- Réglages de notification : canal agenda listé (`notification_settings_screen.dart:182`).
- Widgets d'écran d'accueil : modes `todo`, `dashboard`, `habits`, `blackout`
  (`lib/core/services/home_widget_service.dart`, `ios/CeoWidgets/CeoHomeWidget.swift`).
- Profil : les POINTS incluent tâches et habits (`profile_screen.dart:643-646`).

## À faire

1. **Garde de route** : une seule table `requiredTierForPath` dans le routeur
   (§4.3). Route God sans le plan ⇒ redirection `/home`, puis paywall ouvert sur la
   bonne `PaidFeature`. Couvre aussi les deep links et les taps de notification.
2. **Notifications God** : les sources agenda / tâches / habits ne sont
   enregistrées et planifiées **que si** `tier == god`. À la perte de God, leurs
   notifications planifiées sont annulées ; au retour en God, replanifiées. Les
   réglages de notification masquent ces canaux hors God.
   Les providers peuvent rester créés au démarrage, mais ne chargent rien et ne
   planifient rien hors God.
3. **Widgets** : Blackout reste disponible pour tous. `todo` / `dashboard` /
   `habits` : choix verrouillé dans `widget_configuration_screen.dart` hors God ;
   un widget God déjà posé sur l'écran d'accueil affiche « Disponible avec God »
   et ouvre l'app (on ne peut pas le retirer depuis l'app).
4. **Profil** : les points tâches/habits ne s'affichent qu'en God.
5. **Retours vers la mini-app (constat L05)** : rank, win-streak, family-time,
   leaderboard, `legacy/screen_time_screen.dart` (ligne du retour seulement : Timo a
   gardé son ancienne présentation, on n'y touche pas) et
   `screen_time_setup_screen.dart:130` renvoient vers `/screen-time-manager`. Pour
   Gratuit et Pro, la mini-app **est** l'accueil : le retour doit mener à `/home`.
   En God, `/screen-time-manager` reste la bonne cible. Une seule fonction de
   retour, pas six conditions recopiées.
6. **Plan jamais résolu (constat L05)** : à la première connexion sur un appareil,
   sans cache et sans réseau, `EntitlementController` ne passe `isResolved` qu'à
   l'échec de la requête, sans délai maximal : l'écran neutre de `/home` peut
   durer. Ajoute un délai maximal à la première résolution (6 s), au-delà duquel
   le plan est résolu à `free` puis corrigé dès que le serveur répond. Test avec
   horloge ou `fakeAsync`.
7. **Code mort de `home_screen.dart` (constat L05)** : `_normalizeControlCenterSlots`,
   `onOpenAdvancedStats` / `showAdvancedStats` de `_SecondaryMenuSheet`,
   `_TopShortcutsBar.rankName`, et `_ensurePlanAccessForRoute` (sans objet : le
   Control Center n'est montré qu'à God, et la garde de route du point 1 le remplace).
8. **D6 aussi en God (constat L05b)** : sur `/screen-time-manager` (Control
   Center), le résumé natif `PrivateScreenTimeSummary` est encore affiché quand
   l'accès n'est pas accordé, et la vue native d'Apple peut alors montrer sa propre
   invitation à autoriser. Même règle que l'accueil de base : sans accès, il n'est
   pas construit (réutilise la logique de `screen_time_hub.dart`, pas de copie).
9. **Rétrogradation** : un test d'intégration qui fait passer le controller de
   `god` à `free` et vérifie : accueil de base, notifications God annulées, widgets
   God en mode verrouillé, données intactes en base locale.

## Possède

`lib/core/router/app_router.dart` (garde), `lib/main.dart` (liste blanche si
besoin), `lib/core/providers/task_provider.dart`, `lib/core/providers/habit_provider.dart`
(enregistrement des sources seulement), `lib/core/notifications/**`,
`lib/features/notifications/notification_settings_screen.dart`,
`lib/core/services/home_widget_service.dart`, `lib/core/widgets/home_widgets/**`,
`lib/features/widget_configuration/**`, `ios/CeoWidgets/**`,
`lib/features/profile/profile_screen.dart` (points seulement),
`lib/core/access/entitlement_controller.dart` (délai maximal seulement),
`lib/features/home/home_screen.dart` (code mort du point 7 seulement),
`lib/features/screen_time_manager/screen_time_hub.dart` (point 8 seulement), les lignes
de retour des écrans du point 5,
`test/god_gating_test.dart` (nouveau), bloc de traduction `L11`.

## Ne touche pas

La checklist first-run et l'onboarding (L12), le paywall (L08), l'accueil (L05).

## Gates de fin

- [ ] `test/god_gating_test.dart` : chaque route God refusée en `free` et `pro`, acceptée en `god` ; deep link God en `free` ⇒ `/home` + paywall avec la bonne feature ; test de rétrogradation (point 5).
- [ ] Tests existants des notifications (`notification_scheduler_test`, `notification_copy_test`, `agenda_digest_test`…) verts, adaptés si le plan doit y être injecté.
- [ ] `flutter analyze` : 0 erreur, aucun nouveau warning sur les fichiers touchés.
- [ ] `LANG=en_US.UTF-8 flutter test` : tout vert.
- [ ] Commit sur ta branche, message en français.

## Rapport final

Fichiers touchés, table `requiredTierForPath` finale, sorties des gates.
