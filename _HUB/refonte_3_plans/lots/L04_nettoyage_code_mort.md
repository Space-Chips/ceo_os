# L04 — Nettoyage du code mort

Modèle : **Haiku** · Vague 1 · Dépend de : rien · Bloque : L02.

## Avant tout

1. `flutter pub get`, puis `flutter analyze` et `LANG=en_US.UTF-8 flutter test` pour
   avoir l'état de départ (garde les deux sorties).
2. Lis `_HUB/refonte_3_plans/PLAN.md` §6 et §7. Charge le skill `clean-build-flutter`.

## Objectif

Retirer des écrans et du code que plus rien n'atteint, pour que les lots suivants
travaillent sur une base plus petite. **Aucun changement de comportement visible.**

## Liste des candidats (vérifiés le 09/10/2026 — revérifie chacun)

| Cible | Pourquoi c'est mort |
|---|---|
| `lib/features/legacy/app_modules_screen.dart` + route `/app-modules` | aucun lien dans l'app ; en plus il écrit d'anciens ids (`Focus`, `Insights`) dans `active_apps` |
| `lib/features/legacy/biannual_report_screen.dart` + route `/biannual-report` | aucun lien dans l'app |
| `lib/features/legacy/rewards_screen.dart` + route `/rewards` | aucun lien dans l'app |
| `lib/features/launcher/` + `lib/core/providers/launcher_provider.dart` + son enregistrement dans `lib/main.dart` + routes `/launcher`, `/launcher/block` | rien n'y navigue, pas d'intent HOME dans le manifest |
| `lib/features/habits/habit_stats_page.dart` | référencé nulle part |
| Ancienne mise en page de `lib/features/legacy/screen_time_screen.dart` (≈ lignes 1563-2160) et le booléen `_usesModernBlockingLayout => true` | la branche moderne est toujours prise ; ⚠️ le reste du fichier est **vivant** (éditeur de blocage réel) |
| Libellé `focus_sessions` dans `lib/features/profile/profile_screen.dart:669` | reste du mode Focus supprimé : remplacer par une clé de traduction Blackout existante, ou en créer une dans ton bloc |

Retire aussi ces chemins de la liste `_allowedExternalNavPaths` de `lib/main.dart`
s'ils y figurent.

## Méthode imposée

1. Pour **chaque** cible : liste ses appelants (`grep -rn` sur le nom de fichier, la
   classe, la route, le provider), dans `lib/`, `test/`, `ios/`, `android/`.
2. Montre le tableau complet à Timo (cible → appelants → verdict « mort » ou
   « vivant, je n'y touche pas »). **Attends son accord avant de supprimer quoi que
   ce soit.**
3. Supprime, puis corrige les imports et routes orphelins.
4. Si une cible se révèle vivante : ne la touche pas, signale-la.

## Possède

Les fichiers de la liste ci-dessus, `lib/core/router/app_router.dart` (retrait des
routes listées seulement), `lib/main.dart` (retrait du `LauncherProvider` et des
chemins listés seulement), `lib/features/profile/profile_screen.dart` (le libellé
seulement), le bloc de traduction `L04` si besoin.

## Ne touche pas

`lib/core/models/premium_models.dart`, `lib/core/repositories/premium_repository.dart`,
`lib/components/premium_paywall.dart` (restes Focus dedans : traités par L02 et L08),
le code natif iOS/Android, `home_screen.dart`, l'onboarding.

## Gates de fin

- [ ] Les fichiers supprimés n'existent plus : `ls` renvoie une erreur pour chacun.
- [ ] `grep -rn "app-modules\|biannual-report\|'/rewards'\|/launcher\|LauncherProvider\|habit_stats_page\|_usesModernBlockingLayout" lib/ test/` → aucun résultat.
- [ ] `flutter analyze` : pas plus d'erreurs ni de warnings qu'au départ.
- [ ] `LANG=en_US.UTF-8 flutter test` : même nombre de tests verts qu'au départ (moins ceux des fichiers supprimés, à lister).
- [ ] Commit sur ta branche, message en français.

## Rapport final

Tableau des cibles avec verdict, nombre de lignes retirées, sorties analyze/test avant et après.
