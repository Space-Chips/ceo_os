# L12a — Checklist d'entrée par plan

Modèle : **Haiku** · Après L05b · Dépend de : L02, L05 · Retire ce point de L12.

Retour de Timo du 10/10/2026 (décision D8 du PLAN).

## Avant tout

1. Mise en place (PLAN §4.6) dans `~/ceo_os-lots` : arbre propre, puis
   `git checkout -b lot/L12a-checklist-par-plan refonte/3-plans`.
2. `flutter pub get`, état de départ `flutter analyze` + `LANG=en_US.UTF-8 flutter test`
   (sortie complète dans un fichier). Note les nombres exacts.
3. Lis `_HUB/refonte_3_plans/PLAN.md` (§1, §3.2, §4.5, §6, §7), puis ce brief.
   Charge le skill `clean-build-flutter`.

## La règle (D8)

- **Checklist de base** (tout nouvel utilisateur, quel que soit son plan) :
  uniquement les étapes de la mini-app Temps d'écran, puis **une session Blackout
  pour finir**. Aucune étape habits, tâches, événements, notes ou dashboard.
- **Checklist God** : elle s'active quand l'utilisateur **passe God** (achat,
  restauration ou override), et ne contient **que** les étapes des modules God
  (habits, tâches, événements… celles qui existent aujourd'hui). Les étapes Temps
  d'écran et Blackout n'y figurent pas, qu'elles aient été faites ou non.
- Un utilisateur God qui n'a jamais fait la checklist de base la voit quand même
  (c'est la checklist d'entrée de l'app), puis la checklist God.
- Une étape déjà cochée reste cochée. Un utilisateur qui redescend sous God ne
  voit plus la checklist God ; s'il redevient God, elle reprend où il l'avait
  laissée.

## Fichiers à lire d'abord

`lib/features/first_run/` (en particulier `first_run_models.dart` ≈ l. 19-32 pour
les étapes, `first_run_controller`, `first_run_page.dart` ≈ l. 167-172 et ≈ l. 231
pour l'étape `screenTimeUsage`), `lib/core/access/entitlement_controller.dart`
(`tier`, à écouter pour l'activation God), et les tests `test/first_run_*_test.dart`.

## Points connus

- L'étape `FirstRunStep.screenTimeUsage` se coche aujourd'hui en passant par
  `/screen-time-manager` (`first_run_page.dart` ≈ l. 231). Dans l'accueil de base,
  la mini-app **est** l'accueil : l'étape doit se cocher depuis l'accueil de base
  (`lib/features/base_home/` ou `ScreenTimeHub`, que tu peux toucher pour ce seul
  point).
- Les étapes et leur ordre aujourd'hui dépendent des slots du Control Center
  (`control_center.slot_items.v1`). La checklist de base n'en dépend plus ; la
  checklist God peut continuer à suivre les modules choisis.

## Possède

`lib/features/first_run/**`, le point de cochage de `screenTimeUsage` dans
`lib/features/base_home/**` ou `lib/features/screen_time_manager/screen_time_hub.dart`,
`test/first_run_*_test.dart`, `test/first_run_tiers_test.dart` (nouveau), bloc de
traduction `L12`.

## Ne touche pas

L'onboarding (`control_center_setup/`, reste du lot L12), le paywall, l'accueil en
dehors du point de cochage, le Control Center.

## Gates de fin

- [ ] `test/first_run_tiers_test.dart` :
  - tier `free` (et `pro`) ⇒ étapes = Temps d'écran + Blackout, et rien d'autre ;
  - passage `free → god` ⇒ la checklist God apparaît, sans étape Temps d'écran ni
    Blackout ;
  - `god → free` ⇒ la checklist God disparaît ; `free → god` à nouveau ⇒ elle
    reprend avec les étapes déjà cochées ;
  - l'étape `screenTimeUsage` se coche depuis l'accueil de base.
- [ ] Les tests first-run existants restent verts (adaptés au strict nécessaire,
  listés dans le rapport).
- [ ] Aucun texte visible en dur ; clés en `'en'` ET `'fr'`.
- [ ] `flutter analyze` : 0 erreur, aucun nouveau warning.
- [ ] `LANG=en_US.UTF-8 flutter test` : tout vert (ligne `All tests passed!`).
- [ ] Commit sur `lot/L12a-checklist-par-plan`, message en français, pas de push.

## Rapport final

Hash du commit, fichiers touchés, liste des étapes de chaque checklist, sens des
drapeaux de progression (où c'est stocké), sorties exactes des gates, questions
pour Timo.
