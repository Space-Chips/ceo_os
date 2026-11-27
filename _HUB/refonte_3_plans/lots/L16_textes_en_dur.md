# L16 — Plus aucun texte visible écrit en dur

Modèle : **Haiku** · Après L13 · Ajouté par l'orchestrateur le 10/10/2026.

## Pourquoi

Apple a refusé WakeApp en août (guideline 2.1a) parce que des textes anglais
s'affichaient à un utilisateur français. Le passage `grep` de L13 a trouvé environ
120 textes visibles encore écrits en dur dans `lib/features/`, dont l'écran de
connexion (anglais pour tout le monde) et l'éditeur de blocage Temps d'écran,
accessible en Gratuit, qui affiche des titres comme `BLOCKED_APPS` avec les
tirets bas.

## Règle D11

Aucun test : n'en écris pas, n'en lance pas, pas de capture ni de build. Seule
vérification : `flutter analyze` (0 erreur, aucun nouveau warning).

## Avant tout

1. Mise en place (PLAN §4.6) dans `~/ceo_os-lots` : arbre propre, puis
   `git checkout -b lot/L16-textes-en-dur refonte/3-plans`. `flutter pub get`.
2. Lis `_HUB/refonte_3_plans/PLAN.md` (§4.5, §6) et ce brief. Charge le skill
   `clean-build-flutter`. Regarde comment un écran déjà traduit lit ses textes
   (`context.read<LanguageProvider>().t('cle')` ou `language.t(...)`) et fais pareil.

## À faire

Remplace chaque texte **visible par l'utilisateur** écrit en dur par une clé de
traduction, en `'en'` ET en `'fr'` (vrai français, tutoiement, comme le reste de
l'app). Réutilise une clé existante quand elle dit exactement la même chose
(vérifie son texte français) ; sinon crée-la dans le bloc
`// >>> L16 textes-en-dur` … `// <<< L16` de `lib/core/providers/language_overrides.dart`.
Ce bloc n'existe pas encore : crée-le en `'en'` et en `'fr'`, juste après le bloc
`// <<< L13` de chaque langue (jamais en fin de fichier : on tomberait dans `'zh'`).

Fichiers relevés par L13 (nombre approximatif de textes) :

| Fichier | Textes |
|---|---|
| `lib/features/auth/login_screen.dart` | 10 |
| `lib/features/legacy/screen_time_screen.dart` | 54 (titres `BLOCKED_APPS`, `ADD_APP`… : un vrai titre lisible, pas l'identifiant) |
| `lib/features/screen_time_manager/family_time_screen.dart` | 18 |
| `lib/features/control_center_setup/control_center_setup_models.dart` | 8 (sous-titres des modules, français fixe) |
| `lib/features/legacy/win_streak_screen.dart` | 4 (`RECORD`, `Best Streak:`…) |
| `lib/features/control_center_setup/widgets/module_demos.dart` | 4 + le `const SoonTag()` (passe-lui `label:` traduit) |
| `lib/features/tasks/add_task_sheet.dart` | 3 |
| `lib/features/habits/create_goal_sheet.dart` | 3 |
| `lib/features/home/home_screen.dart` | 3 (« Tasks », « Habits », « Events » si encore affichés) |
| `lib/features/control_center_setup/widgets/control_center_preview.dart` | 3 |
| `lib/features/calendar/add_event_sheet.dart` | 2 |
| `lib/features/habits/habit_stats_page.dart` | 2 |
| `lib/features/screen_time_manager/widgets/app_selection_sheet.dart` | 2 |
| `lib/features/legacy/rewards_screen.dart` | 2 |
| `lib/features/control_center_setup/widgets/dashboard_widgets_screen.dart` | 2 |
| `lib/features/habits/add_habit_sheet.dart` | 1 |
| `lib/features/legacy/event_types_screen.dart` | 1 |
| `lib/features/leaderboard/leaderboard_screen.dart` | 1 |

Puis refais toi-même la passe `grep` sur `lib/features` et `lib/components` (hors
`lib/features/debug/`) pour attraper ce que la liste a manqué : littéraux dans
`Text(...)`, `title:`, `label:`, `placeholder:`, `hintText:`, `message:`, dialogues.

Ne traduis pas : les noms de marque (WakeApp, Blackout, Pro, God, App Store, noms
d'apps), les identifiants techniques jamais affichés, les logs, `lib/features/debug/`.
Une fois tous les appelants de `SoonTag` traduits, rends `label` obligatoire et
retire le défaut `'SOON'`.

## Possède

Les fichiers de la liste, ceux que ta passe `grep` trouve (textes seulement, aucun
changement de comportement), `lib/components/soon_tag.dart`, le bloc `L16` de
`language_overrides.dart`. Dans `legacy/screen_time_screen.dart`, ne touche qu'aux
textes : Timo a choisi de garder son ancienne présentation telle quelle.

## Fin

`flutter analyze` propre ; commit en français sur `lot/L16-textes-en-dur` ; pas de
push ; arbre propre. Rapport : commit, nombre de textes traduits par fichier, clés
créées et réutilisées, ce qui reste en dur et pourquoi, sortie d'analyze.
