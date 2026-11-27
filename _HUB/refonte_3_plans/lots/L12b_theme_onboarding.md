# L12b — Remettre le choix du thème dans l'onboarding de base

Modèle : **Haiku** · Après L12 · Retour de Timo du 16/10/2026 (décision D14).

## Règle D11

Aucun test : n'en écris pas, n'en lance pas, pas de capture ni de build. Seule
vérification : `flutter analyze` (0 erreur, aucun nouveau warning).

## Ce que veut Timo

L'écran où l'utilisateur choisit son thème reste dans l'onboarding. Le lot L12 l'a
retiré du parcours de base (commit `55177c6e`) : on le remet, à l'identique.

Parcours de base visé, pour ce lot :
`intro → screenTimeDemo → themePicker → permissions (Android) → fin (compte)`.
(Le lot suivant, L12c, insérera une démo Blackout entre `screenTimeDemo` et
`themePicker` : prévois que l'étape précédant `themePicker` puisse changer.)

Le parcours d'activation God (choix des modules) ne contient pas le thème.

## Ce que L12 a retiré (à rétablir, voir `git show 55177c6e`)

Dans `lib/features/control_center_setup/` :
1. l'import de `widgets/theme_picker_screen.dart` dans `control_center_setup_screen.dart` ;
2. la valeur `SetupStep.themePicker` dans l'énumération et dans la liste des étapes
   du parcours / de la progression (`control_center_setup_models.dart`) ;
3. son rendu : `ThemePickerScreen(onContinue: viewModel.goNext)` ;
4. ses transitions dans `control_center_setup_view_model.dart` (`_nextStep`,
   `_previousStep`, et la reprise `reached_step`) : `screenTimeDemo → themePicker →
   permissions` pour le parcours de base ; retour de `themePicker` vers
   `screenTimeDemo` ; retour de `permissions` (base) vers `themePicker` ;
5. l'enregistrement du thème choisi à la fin du parcours
   (`theme.saveThemeForCurrentUser(theme.currentPreset.id)`), au même endroit
   qu'avant.

Le sélecteur garde le comportement de L09 : badge « Pro » sur les thèmes avancés,
tap sans effet sur un thème verrouillé pendant l'onboarding.

## Avant tout

Mise en place (PLAN §4.6) dans `~/ceo_os-lots` : arbre propre, puis
`git checkout -b lot/L12b-theme-onboarding refonte/3-plans`. `flutter pub get`.
Lis ce brief, le PLAN (§3.2, §4.5, §6), et `git show 55177c6e` pour les parties de
`control_center_setup_screen.dart`, `control_center_setup_view_model.dart` et
`control_center_setup_models.dart` qui concernent `themePicker`. Charge le skill
`clean-build-flutter`.

## Possède

`lib/features/control_center_setup/control_center_setup_models.dart`,
`control_center_setup_view_model.dart`, `control_center_setup_screen.dart`,
`widgets/theme_picker_screen.dart` (seulement si nécessaire), et un bloc
`// >>> L12b` … `// <<< L12b` dans `language_overrides.dart` si un texte est requis.

## Fin

`flutter analyze` propre ; commit en français sur `lot/L12b-theme-onboarding` ; pas
de push ; arbre propre. Rapport : commit, parcours de base final écran par écran,
où le thème est enregistré, sortie d'analyze.
