# L16c — Derniers textes anglais visibles

Modèle : **Haiku** · Après L16b · Ajouté par l'orchestrateur le 16/10/2026.

Reste relevé par L16b (voir son rapport dans le PLAN, avancement L16b). Même
méthode que L16 / L16b : brief de référence `lots/L16_textes_en_dur.md`.

## Règle D11

Aucun test : n'en écris pas, n'en lance pas, pas de capture ni de build. Seule
vérification : `flutter analyze` (0 erreur, aucun nouveau warning).

## À faire

1. **Importance des tâches** (`Crucial` / `Critical`…) : `TaskImportanceTheme`
   accepte `isFr` depuis L16b. Passe-lui la langue réelle dans
   `lib/core/widgets/home_widgets/widget_views.dart` (≈ l. 105, et le titre
   « YOUR PRIORITIES » ≈ l. 60), `lib/features/control_center_setup/widgets/module_demos.dart`
   (≈ l. 1261) et `lib/features/control_center_setup/widgets/dashboard_widgets_screen.dart`
   (≈ l. 591). Les vues de widgets iOS ne reçoivent pas de `BuildContext` de
   langue : utilise ce que `home_widget_service.dart` sait déjà de la langue (ou
   passe-la en paramètre au rendu), sans dupliquer la règle.
2. **« To-Do » affiché en français** : la clé `tasks` vaut « To-Do » en `fr`, et
   L16b a introduit « À faire » ailleurs. Rends l'affichage cohérent (« À faire »)
   dans `lib/features/home/home_screen.dart` (≈ l. 572) et
   `lib/core/services/home_widget_service.dart`, sans casser les autres lecteurs
   de la clé `tasks` (vérifie-les par grep ; si changer la valeur FR de `tasks`
   suffit et ne touche que des libellés, fais-le).
3. **Dates sans locale** : `lib/features/habits/habit_stats_page.dart` (≈ l. 173,
   `MMM dd, yyyy`) et `lib/features/screen_time_manager/family_time_screen.dart`
   (≈ l. 1114 et 1245) : formate avec la locale de l'app, comme L16b l'a fait pour
   les habitudes et les notes.
4. **Durées Blackout** : `_durationLabel` de `lib/features/ceo_mode/ceo_mode_screen.dart`
   affiche « 15m » / « 1h 30 ». En français : « 15 min » / « 1 h 30 ». En anglais,
   garde « 15m » / « 1h 30 ». Ne change pas les valeurs, seulement l'affichage.
5. **Note sans titre** (`lib/features/legacy/notes_screen.dart`, ≈ l. 324 et 487) :
   ne change PAS ce qui est enregistré en base. À l'affichage seulement, un titre
   vide ou égal à `Untitled` s'affiche « Sans titre » en français (« Untitled » en
   anglais).

## Avant tout

Mise en place (PLAN §4.6) dans `~/ceo_os-lots` : arbre propre, puis
`git checkout -b lot/L16c-derniers-textes refonte/3-plans`. `flutter pub get`.
Lis ce brief, `lots/L16_textes_en_dur.md`, le PLAN §4.5 et §6. Charge le skill
`clean-build-flutter`. Clés nouvelles dans un bloc `// >>> L16c` … `// <<< L16c`
juste après `// <<< L16b`, en `'en'` ET `'fr'` (jamais en fin de fichier).

## Possède

Les fichiers cités ci-dessus (affichage seulement), le bloc `L16c` de
`language_overrides.dart`.

## Fin

`flutter analyze` propre ; commit en français sur `lot/L16c-derniers-textes` ; pas
de push ; arbre propre. Rapport : commit, ce qui a changé point par point, sortie
d'analyze, ce qui reste en anglais et pourquoi.
