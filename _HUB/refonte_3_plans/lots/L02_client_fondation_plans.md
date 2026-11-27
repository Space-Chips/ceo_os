# L02 — Client : fondation des plans

Modèle : **Sonnet** · Vague 1b (dès que L04 est fusionné) · Dépend de : L04 ·
Bloque : L05, L06, L08, L09, L10. **C'est le lot le plus structurant du chantier.**

## Avant tout

1. `flutter pub get`, puis relève l'état de départ de `flutter analyze` et
   `LANG=en_US.UTF-8 flutter test`.
2. Lis `_HUB/refonte_3_plans/PLAN.md` en entier. Le §4.2 est ton contrat : les noms,
   les fichiers et les signatures qui y figurent sont attendus tels quels par les
   autres lots.
3. Charge le skill `clean-build-flutter`.

## Objectif

Remplacer le booléen `isPremiumUser` par un plan (`free` / `pro` / `god`) tenu par
**un seul** objet, `EntitlementController`, et faire passer tous les verrous
existants par `PaidFeature`. Les lots suivants n'auront plus qu'à appeler
`can(...)` et `showPaywall(...)`.

## État actuel (vérifié le 09/10/2026)

- Calcul : `PremiumRepository._fetchRuntime` (`lib/core/repositories/premium_repository.dart:47-86`)
  — 4 allers-retours par vérification, appel de `sync_launch_entitlements` (un
  UPDATE à chaque fois), « mode lancement » (`!paywall_enabled` ⇒ tout le monde
  premium), fenêtre de grâce 24 h en SharedPreferences **non scopée à l'utilisateur**
  (`premium_client_grace_until_v1`).
- Pas de provider ; pas d'écoute RevenueCat ; pas de rafraîchissement au retour
  dans l'app ; `home_screen` lit le statut une seule fois au démarrage.
- Verrous existants (tous via `showPremiumGateDialog`, `lib/components/premium_gate_dialog.dart`) :

| Où | Quoi | Devient |
|---|---|---|
| `lib/core/providers/habit_provider.dart:319-335` (+ `add_habit_sheet.dart:465,476`) | quota 3 habits | `PaidFeature.habits` (plus de quota) |
| `lib/core/providers/task_provider.dart:161-171`, `lib/features/tasks/tasks_screen.dart:80-83` | quota 5 tâches | `PaidFeature.tasks` |
| `lib/features/legacy/notes_screen.dart:215,312` | quota 50 notes | `PaidFeature.notes` |
| `lib/features/legacy/event_types_screen.dart:69-76` | calendrier avancé | `PaidFeature.schedule` |
| `lib/features/home/stats_screen.dart:134`, `home_screen.dart:349`, `lib/features/legacy/biannual_report_screen.dart:43` | rapports | `PaidFeature.advancedStats` |
| `lib/features/leaderboard/leaderboard_screen.dart:70`, `home_screen.dart:350` | leaderboard | **plus de verrou** (T6) |
| `lib/features/widget_configuration/widget_configuration_screen.dart:60`, `home_screen.dart:351` | widgets | `PaidFeature.godHomeWidgets` pour todo/dashboard/habits ; **le widget Blackout devient gratuit** |
| `lib/features/profile/profile_screen.dart:165`, `control_center_setup/widgets/theme_picker_screen.dart:45-48` | thèmes | `PaidFeature.advancedThemes` |
| `lib/core/providers/ceo_mode_provider.dart:227` → `canStartCeoSession` | Blackout | voir « Cas Blackout » |

## À construire

```
lib/core/access/access_tier.dart          enum AccessTier + atLeast()
lib/core/access/paid_feature.dart         enum PaidFeature (exactement §4.2)
lib/core/access/access_config.dart        config typée lue depuis app_configs
lib/core/access/access_repository.dart    RPC get_my_access + cache par uid
lib/core/access/entitlement_controller.dart
lib/core/access/package_tier.dart         tierOfPackage(Package) : préfixe god_/pro_, repli product id
lib/core/access/paywall_launcher.dart     showPaywall(context, {PaidFeature? feature})
```

- **`AccessConfig`** lit les lignes `global` + `premium` d'`app_configs` (premium
  gagne), avec les clés du §4.2 : `blackout_free_daily_sessions`,
  `blackout_free_max_minutes`, `pro_themes`, `revenuecat_*` (dont
  `revenuecat_tiers_offering_id`). **Supprime** les champs `focus_free_*`,
  `habits_free_limit`, `tasks_free_limit`, `notes_free_limit`, `premium_themes`
  (remplacé par `pro_themes`), `launch_premium_labels_enabled`, et le mode lancement.
  Garde `ceo_free_weekly_limit` / `ceo_free_max_duration_minutes` **uniquement**
  tant que `canStartCeoSession` existe (L06 les supprime).
- **`AccessRepository.fetch()`** appelle la RPC `get_my_access` (contrat §4.1).
  Pas de repli sur l'ancien calcul : si la RPC n'existe pas encore en prod, c'est
  L01 qui la livre. Cache SharedPreferences `access_tier_v1::<uid>` lu au
  démarrage à froid pour que la forme de l'accueil ne clignote pas.
- **`EntitlementController`** (ChangeNotifier, enregistré dans `lib/main.dart`,
  `lazy: false`) :
  - `AccessTier tier`, `bool isResolved`, `bool can(PaidFeature f)`, `Future<void> refresh()` ;
  - rafraîchit au démarrage, au changement d'utilisateur (remise à `free` + cache
    du nouvel uid), au retour au premier plan, et sur
    `Purchases.addCustomerInfoUpdateListener` ;
  - juste après un achat ou une restauration, prend le plan des entitlements
    RevenueCat actifs (`premium` ⇒ god, `pro` ⇒ pro) pendant une fenêtre de grâce
    **scopée à l'uid**, le temps que le webhook écrive en base ;
  - remplace le polling 2 s × 30 s de l'ancien code par cette écoute + refresh.
- **`showPaywall`** : pour l'instant, appelle le paywall existant
  (`showPremiumPaywallSheet`) avec la raison la plus proche. L08 réécrit le paywall
  derrière cette signature, sans toucher aux appelants.

## Écrans morts gardés (décision Timo, lot L04)

`lib/features/legacy/app_modules_screen.dart`, `biannual_report_screen.dart`,
`rewards_screen.dart` et `lib/features/habits/habit_stats_page.dart` ne sont atteints
par rien mais restent dans le code. Ne les supprime pas. S'ils appellent l'ancienne
API premium, migre-les comme les autres pour que tout compile.

## Cas Blackout

Ne réécris pas la limite Blackout (c'est L06). Dans `canStartCeoSession`, remplace
seulement la vérification premium par `can(PaidFeature.blackoutUnlimited)` et
laisse le reste tel quel. Tout le reste de `PremiumRepository` disparaît ; s'il ne
reste que `canStartCeoSession`, laisse ce seul membre et dis-le dans le rapport.

## Comportements à corriger au passage

Le quota serveur est **actif en prod** (`server_free_limits_enforced = true`, PLAN
T5) : tout insert habits / tâches / notes d'un compte non-God au-delà de 3 / 5 / 50
est refusé avec `P0001` (`Free tier limit reached`).

1. `habit_provider.dart:371-377` renvoie « bloqué » (donc paywall) pour **n'importe
   quelle** exception. Seule l'erreur `P0001` doit mener au paywall ; une erreur
   réseau ne le doit pas.
2. Tâches (`lib/core/providers/task_provider.dart`, `catch` de l'ajout ≈ l. 185) et
   notes (`lib/core/repositories/feature_repository.dart`, `catch` de l'insert ≈
   l. 170) mettent **toute** erreur dans la file hors ligne, `P0001` compris : l'insert
   refusé est rejoué à l'infini et la donnée apparaît localement alors qu'elle
   n'existera jamais en base. Même règle que les habits : `P0001` ⇒ pas de file,
   pas d'élément local, paywall `PaidFeature.tasks` / `PaidFeature.notes` ; erreur
   réseau ⇒ file hors ligne comme aujourd'hui.
3. Un test par cas (habits, tâches, notes) : `P0001` ⇒ paywall, rien en file ;
   erreur réseau ⇒ en file, pas de paywall.

## Possède

`lib/core/access/**` (nouveau), `lib/core/models/premium_models.dart`,
`lib/core/repositories/premium_repository.dart`, `lib/core/services/billing_service.dart`
(détection du plan et fenêtre de grâce seulement — pas l'achat),
`lib/components/premium_gate_dialog.dart`,
`lib/core/services/premium_onboarding_prompt_service.dart`, `lib/main.dart`
(enregistrement du controller), et les fichiers d'appel du tableau ci-dessus
(uniquement les lignes du verrou), le `catch` d'insert des notes dans
`lib/core/repositories/feature_repository.dart`, `test/access/**` (nouveau), bloc de traduction `L02`.

## Ne touche pas

L'UI du paywall (`lib/components/premium_paywall.dart`, `lib/features/premium/**` :
L08), la forme de l'accueil et la pastille « WakeApp Pro » (L05), le routeur (L11),
la logique Blackout (L06), l'onboarding (L12). Si un autre endroit affiche encore un
statut « Premium », liste-le dans ton rapport sans le modifier.

## Gates de fin

- [ ] `grep -rn "isPremiumUser\|PremiumResolvedAccess\|getRuntime()\|sync_launch_entitlements\|premium_client_grace_until_v1" lib/` → aucun résultat.
- [ ] `grep -rn "PaidFeature\." lib/ | wc -l` ≥ 10.
- [ ] Tests nouveaux dans `test/access/`, au minimum :
  - matrice `PaidFeature` × `AccessTier` (chaque cellule du tableau §1 du PLAN) ;
  - le cache est par uid : changer d'utilisateur ne transporte pas le plan ;
  - entitlement RevenueCat actif pendant la grâce ⇒ plan provisoire ; grâce expirée ⇒ plan serveur ;
  - `tierOfPackage` : `god_monthly` ⇒ god, `pro_weekly` ⇒ pro, product id inconnu ⇒ null.
- [ ] `flutter analyze` : 0 erreur, aucun nouveau warning sur les fichiers touchés.
- [ ] `LANG=en_US.UTF-8 flutter test` : tout vert (dont `paywall_trial_test`, `trial_offer_test`).
- [ ] Commit sur ta branche, message en français.

## Rapport final

Fichiers touchés, API finale de `lib/core/access/` (signatures publiques), ce qui
reste dans `PremiumRepository`, endroits qui affichent encore « Premium », sorties des gates.
