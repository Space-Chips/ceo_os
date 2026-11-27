# L12c — Démo animée de Blackout dans l'onboarding

Modèle : **Haiku** · Après L12b · Retour de Timo du 16/10/2026 (décision D14).

## Règle D11

Aucun test : n'en écris pas, n'en lance pas, pas de capture ni de build. Seule
vérification : `flutter analyze` (0 erreur, aucun nouveau warning).

## Ce que veut Timo

L'onboarding de base ne montre aujourd'hui que la démo Temps d'écran. Il faut aussi
une démo animée de **Blackout**, juste après.

Parcours de base visé :
`intro → screenTimeDemo → blackoutDemo → themePicker → permissions (Android) → fin`.

## Les règles des démos (non négociables — `HANDOFF_onboarding_narrator.md`)

Les 4 démos existantes (`TasksDemo`, `HabitsDemo`, `ScheduleDemo`,
`ScreenTimeDemo` dans `lib/features/control_center_setup/widgets/module_demos.dart`)
suivent toutes la même règle, devenue structurelle après une remarque de Timo :
**une démo reproduit fidèlement l'écran réel, métrique par métrique**. Pas
d'écran « stylisé ».
- Construite sur `DemoStage` : canvas de 390 pt de large (largeur logique d'iPhone),
  mis à l'échelle par `FittedBox`. Recopie donc telles quelles les tailles,
  marges, rayons et couleurs de l'écran réel.
- Elle rejoue le **vrai parcours** en phases (`phaseCount`, `phaseWeights` via
  `demoPhaseWeights(...)`), avec curseur et halo comme les autres démos.
- **3 lignes de narration au maximum** (`lines`, il y a un assert) : l'animation
  explique, une ligne ne dit que ce que l'œil ne voit pas.
- Paramètre `isFr`, textes FR et EN.

## Ce que la démo montre (l'écran réel : `lib/features/ceo_mode/ceo_mode_screen.dart`)

Lis l'écran réel en entier avant de dessiner : `BlackoutDurationPicker` (roue de
durées, 30 min par défaut), le bouton de démarrage, la feuille de confirmation, la
séance en cours (écran noir, compte à rebours, apps essentielles Téléphone /
Messages / Agenda laissées ouvertes), la demande de sortie (compte à rebours de
10 minutes). Parcours proposé, en 5 à 7 phases :
1. l'écran Blackout, roue sur 30 min ;
2. tap sur Démarrer ;
3. la confirmation, tap ;
4. tout passe au noir, le compte à rebours tourne, seuls Téléphone, Messages et
   Agenda restent accessibles ;
5. tentative de sortie : le compte à rebours de 10 minutes apparaît.

Lignes proposées (à garder courtes, 3 au plus) :
- FR : « Tout passe au noir, sauf l'essentiel. » · « Pour en sortir : attendre. »
- EN : « Everything goes dark, except the essentials. » · « The only way out: wait. »

## Branchement dans l'onboarding

- Nouvelle étape `SetupStep.blackoutDemo` entre `screenTimeDemo` et `themePicker`
  (transitions `_nextStep` / `_previousStep` / reprise `reached_step` dans
  `control_center_setup_view_model.dart`).
- Son écran suit exactement le modèle de `widgets/screen_time_intro_step.dart`
  (créé par L12 : ligne du narrateur + démo + Continuer). Crée
  `widgets/blackout_intro_step.dart` sur ce modèle, sans dupliquer de logique.
- La ligne du narrateur de cette étape reste dans le ton de l'intro existante.

## Avant tout

Mise en place (PLAN §4.6) dans `~/ceo_os-lots` : arbre propre, puis
`git checkout -b lot/L12c-demo-blackout refonte/3-plans`. `flutter pub get`.
Lis ce brief, `HANDOFF_onboarding_narrator.md`, le PLAN (§4.5, §6), puis en entier
`ScreenTimeDemo` et `DemoStage` dans `module_demos.dart`, `screen_time_intro_step.dart`
et `lib/features/ceo_mode/ceo_mode_screen.dart`. Charge le skill `clean-build-flutter`.

## Possède

`lib/features/control_center_setup/widgets/module_demos.dart` (ajout de
`BlackoutDemo` et de ses widgets privés seulement), `widgets/blackout_intro_step.dart`
(nouveau), `control_center_setup_models.dart`, `control_center_setup_view_model.dart`,
`control_center_setup_screen.dart`, un bloc `// >>> L12c` … `// <<< L12c` dans
`language_overrides.dart` (en ET fr).

## Fin

`flutter analyze` propre ; commit en français sur `lot/L12c-demo-blackout` ; pas
de push ; arbre propre. Rapport : commit, phases de la démo et ce que chacune
montre, ce qui est recopié de l'écran réel (tailles, couleurs), lignes de
narration, parcours final, sortie d'analyze.
