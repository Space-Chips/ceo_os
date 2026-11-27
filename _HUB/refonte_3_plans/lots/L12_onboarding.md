# L12 — Onboarding refondu

Modèle : **Sonnet** · Vague 3 · Dépend de : L05, L08 (et L02).

## Avant tout

1. `flutter pub get`, état de départ `flutter analyze` + `LANG=en_US.UTF-8 flutter test`.
2. Lis `_HUB/refonte_3_plans/PLAN.md` (§1, §2.12, §3.2 D4, §7 piège 8).
3. Lis `HANDOFF_onboarding_narrator.md` et `PLAN_first_run_guide.md` : règles des
   démos (canvas 390 pt, repro fidèle de l'écran réel, narration ≤ 3 lignes).
4. Charge le skill `clean-build-flutter`.

## Objectif

Deux parcours distincts :
- **Onboarding de base** (tout nouvel utilisateur) : court, centré sur Temps
  d'écran et Blackout. **Aucune demande d'autorisation Temps d'écran** (décision
  D6 : elle arrive au premier blocage, voir L05b).
- **Setup God** : lancé à la **première** activation de God (achat ou
  restauration), il fait choisir les modules du Control Center avec l'écran et les
  démos qui existent déjà (décision D4).

## État actuel (vérifié le 09/10/2026)

- `lib/features/control_center_setup/` : étapes intro → emptyCenter →
  **modulePicker** → moduleConfirmation → dashboardIntro → themePicker →
  dashboardWidgets → (Android) permissions → `_finish`
  (`control_center_setup_screen.dart:101-111`, `control_center_setup_view_model.dart:229-250`).
- Étapes mortes : shortcutPicker, shortcutConfirmation, finalPreview ;
  `toggleDashboardWidget` jamais appelé.
- `_finish` (l. 208-253) : sauve les slots, pose `profiles.setup_completed`, active
  la checklist first-run, envoie le visiteur vers `/signup` ; à la création du
  compte, `AuthProvider._claimGuestSetupIfUnconfigured` lui transfère la config.
- iOS : la permission Temps d'écran n'est **pas** demandée dans l'onboarding.
- Paywall : affiché une fois par compte depuis `HomeScreen._bootstrap`
  (`PremiumOnboardingPromptService`).
- Checklist first-run : étapes habits / tasks / events (`first_run/first_run_models.dart:19-32`).

## À faire

1. **Onboarding de base** : intro narrée → démo Temps d'écran (existante) →
   compte → paywall (`showPaywall(context)`, God présélectionné) → accueil de base.
   Pas de demande d'autorisation Temps d'écran sur iOS (D6). Android garde sa
   séquence de permissions tant que son blocage en dépend : signale-le dans le
   rapport si tu penses qu'elle devrait aussi être déplacée.
   Retire du parcours de base : choix des modules, démos dashboard, choix des
   widgets. Le choix du thème peut rester s'il ne coûte rien ; sinon il passe dans
   le profil.
2. **Setup God** : quand `EntitlementController` passe à `god` et que le Control
   Center n'a jamais été configuré, ouvrir le parcours modulePicker →
   moduleConfirmation → dashboardIntro → dashboardWidgets, puis le Control Center.
   Un utilisateur qui a déjà configuré son Control Center (ancien flux,
   `setup_completed`) ne le revoit pas. Documente quel drapeau signifie quoi
   (`setup_completed`, `first_run_completed`, flags locaux) dans le rapport.
3. **Checklist first-run** : faite par L12a (D8). Ne la retouche pas, vérifie
   seulement que ton parcours la déclenche toujours.
4. **Supprimer** les étapes mortes (shortcutPicker, shortcutConfirmation,
   finalPreview) et ce qui ne sert qu'à elles.
5. **Constats L05** : `control_center_setup_screen.dart` (≈ l. 196) écrit encore
   `home::<uid>::enabled_shortcuts_v2`, que plus personne ne lit : retire cette
   écriture. Et l'étape first-run `FirstRunStep.screenTimeUsage` se coche en
   passant par `/screen-time-manager` (`first_run_page.dart` ≈ l. 231), ce que
   l'accueil de base ne fait plus : elle doit se cocher depuis l'accueil de base
   (`BaseHomeScreen` / `ScreenTimeHub`, que tu peux toucher pour ce seul point).
6. Le transfert de config visiteur → compte ne concerne plus que ce qui existe
   dans le parcours de base.

## Décision D12 de Timo (10/10)

Temps d'écran est **toujours présent et non retirable** dans le Control Center God
(comme la carte Blackout). Dans le parcours d'activation God (choix des modules),
Temps d'écran est déjà placé et ne peut pas être décoché ; l'utilisateur choisit ses
autres modules autour. Les configurations existantes sans Temps d'écran le
récupèrent automatiquement à la prochaine ouverture. La checklist God ne contient
pas la partie Temps d'écran (déjà faite dans la checklist de base, L12a).
Supprime la logique devenue sans objet qui supposait Temps d'écran absent en God
(par exemple `_screenTimeOnHome` dans `lib/features/first_run/`).

## Possède

`lib/features/control_center_setup/**`, `lib/features/setup/**`,
`lib/features/screen_time_setup/**`, `lib/features/first_run/**`,
`lib/features/auth/**` (transfert de config seulement), `lib/core/providers/auth_provider.dart`
(transfert de config seulement), `lib/core/services/premium_onboarding_prompt_service.dart`,
`test/module_demos_test.dart`, `test/setup_*_test.dart`, `test/first_run_*_test.dart`,
`test/control_center_*_test.dart`, `test/guest_adoption_test.dart`,
`test/onboarding_tiers_test.dart` (nouveau), bloc de traduction `L12`.

## Gates de fin

- [ ] `test/onboarding_tiers_test.dart` : nouvel utilisateur ⇒ aucun écran de choix
  de modules ; passage à `god` sans config ⇒ setup God ouvert ; passage à `god`
  avec config existante ⇒ pas de setup ; checklist sans habits/tâches en gratuit.
- [ ] `test/module_demos_test.dart` vert (aucun débordement).
- [ ] `grep -rn "shortcutPicker\|shortcutConfirmation\|finalPreview" lib/` → aucun résultat.
- [ ] `flutter analyze` : 0 erreur, aucun nouveau warning sur les fichiers touchés.
- [ ] `LANG=en_US.UTF-8 flutter test` : tout vert.
- [ ] Captures simulateur du parcours de base (chaque écran) jointes au rapport.
- [ ] Commit sur ta branche, message en français.

## Rapport final

Fichiers touchés, parcours final écran par écran, sens de chaque drapeau, captures,
sorties des gates.
