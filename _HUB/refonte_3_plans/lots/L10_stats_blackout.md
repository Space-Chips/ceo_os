# L10 — Stats de base + stats avancées (Pro)

Modèle : **Sonnet** · Vague 2 · Dépend de : L02.

## Avant tout

1. `flutter pub get`, état de départ `flutter analyze` + `LANG=en_US.UTF-8 flutter test`.
2. Lis `_HUB/refonte_3_plans/PLAN.md` (§1, §2.8, §2.10, §3.2 D3, §7 piège 11).
3. Lis `UI_DESIGN_RULES.md`. Charge le skill `clean-build-flutter`.

## Objectif

Un écran `/insights` qui marche sur iOS et Android, construit **uniquement sur nos
propres données Blackout** (`ceo_mode_sessions`) et sur le résumé natif déjà
affiché. Une partie de base pour tous, une partie avancée réservée à Pro et God.

## État actuel (vérifié le 09/10/2026)

- iOS n'a aucun écran de stats (`/stats` non construit, `lib/core/config/apple_review_compliance.dart:17-18`).
- `lib/features/home/stats_screen.dart` (Android) mélange habits et tâches, et le
  pipeline `StatsEngine` / `AdvancedStatsRepository` ne persiste presque rien.
  **N'en réutilise rien.**
- Données disponibles : `ceo_mode_sessions` (`created_by`, `start_time`,
  `end_time`, `duration_minutes` = durée **prévue**, `completed`, `active`),
  `win_streaks`, rang (`user_ranks`), `PrivateScreenTimeSummary`
  (`lib/components/private_screen_time_summary.dart`, aujourd'hui + moyenne 7 j natifs).
- Seuils d'heures du rang (SQL `20260817_rank_criteria_blackout.sql`) : 60 / 200 / 300 / 500 h.

## À construire

`lib/features/insights/` en trois couches (`data/`, `state/`, `ui/`) :

- **Base (tous)** : temps d'écran aujourd'hui + moyenne 7 j (widget existant),
  sessions Blackout sur 7 jours (nombre, minutes réelles, terminées vs
  abandonnées), streak actuelle et record, rang actuel.
- **Avancé (Pro / God)** : historique semaine / mois / depuis le début, heatmap des
  12 dernières semaines, taux de sorties anticipées, heure de la journée où les
  sessions tiennent le mieux, heures cumulées et heures restantes avant le
  prochain rang.
- **Verrouillé (gratuit)** : la section avancée est visible floutée avec un bouton
  qui ouvre `showPaywall(context, feature: PaidFeature.advancedStats)`. Aucune
  donnée avancée n'est calculée pour un compte gratuit.
- Route `/insights` dans `lib/core/router/app_router.dart` et dans
  `_allowedExternalNavPaths` de `lib/main.dart` (l'entrée depuis l'accueil est
  posée par L05).

**Sessions abandonnées (décision D5 de Timo)** : elles comptent pour rien. Elles
sont exclues de toutes les heures, de tous les totaux et de « heures avant le
prochain rang », qui somme `duration_minutes` des sessions `completed = true`,
exactement comme la fonction du rang. Seule la tuile « sorties anticipées »
(avancé) les mentionne, en nombre. Une session encore active n'apparaît nulle part.

## Fin de l'ancien écran Stats

À la fin, propose à Timo la liste de ce qui peut disparaître (`stats_screen.dart`,
`stats_engine.dart`, `advanced_stats_repository.dart`, `stats_insight_generator.dart`,
route `/stats`…), avec les appelants de chaque élément. Ne supprime rien sans son
accord ; si un élément sert encore ailleurs (dashboard God, score), il reste.

## Possède

`lib/features/insights/**` (nouveau), `lib/core/router/app_router.dart`
(ajout de `/insights` seulement), `lib/main.dart` (ajout de `/insights` à la liste
blanche seulement), `test/insights_*.dart` (nouveaux), bloc de traduction `L10`.
Après accord de Timo : les fichiers de l'ancien écran Stats.

## Gates de fin

- [ ] Tests sur les calculs purs, avec des sessions factices : minutes réelles
  (session abandonnée à mi-parcours, session terminée, session encore active
  exclue), agrégats 7 j / mois, heatmap (jour sans session = 0), taux d'abandon.
- [ ] Test widget : tier `free` ⇒ section avancée verrouillée et aucun appel au
  calcul avancé ; tier `pro` ⇒ section avancée visible.
- [ ] `grep -rn "habit\|task\|pareto" lib/features/insights/ -i` → aucun résultat.
- [ ] `flutter analyze` : 0 erreur, aucun nouveau warning sur les fichiers touchés.
- [ ] `LANG=en_US.UTF-8 flutter test` : tout vert.
- [ ] Captures simulateur (gratuit et Pro) jointes au rapport.
- [ ] Commit sur ta branche, message en français.

## Rapport final

Fichiers touchés, réponse de Timo sur les heures du rang, liste de suppression
proposée et décision, captures, sorties des gates.
