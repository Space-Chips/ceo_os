# L24a — Recette de code, côté Flutter : la config et l'accueil sans accroc

Modèle : **Haiku** · Après L23 · Exigence de Timo du 01/11/2026 : « la version qui
fonctionne nickel sans bug aucun ou fragilité, délai, esthétique ou fonctionnel ».

Source : relecture indépendante de L18 à L22 (orchestrateur, 01/11). Numéros entre
crochets = numéros de la relecture. Les numéros [2] [3] [4] [8] [9] [10] [12] [15]
[16] sont pour **L24b** (natif Android) : n'y touche pas.

## Règle D11

Aucun test, aucune capture, aucun build. `flutter analyze` (0 erreur, aucun nouveau
warning ; 15 `duplicate_import` préexistants).

## Corrections

1. **[1] Le vol des pièges fait clignoter tout l'écran.**
   `lib/features/control_center_setup/widgets/fly_to_slot_overlay.dart` (vers 59-70) :
   `IgnorePointer(child: Positioned(...))` — un `Positioned` doit être l'enfant direct
   de la pile de l'`Overlay`. Mettre `Positioned` à la racine de l'entrée et
   `IgnorePointer` dedans. Vaut pour `flyWidget` et `flyItem` (parcours God).

2. **[5] Onboarding interrompu : « Tu passes 0 min » et « Objectif : 0 min ».**
   Garder le prénom et les heures déclarées dans `ControlCenterSetupStore` (clés
   versionnées, ajoutées à `scopedKeys`), relus à la reprise. La reprise à l'étape
   `goal` redevient possible si les heures sont connues. Jamais d'objectif calculé
   depuis 0 heure : sans heures connues, revenir à l'intro au lieu de proposer
   « 15 min ».

3. **[6] Le retour système Android ferme l'app pendant l'onboarding.**
   `control_center_setup_screen.dart` : `PopScope(canPop: !viewModel.canGoBack)`, et
   le retour système appelle `goBack()` comme le bouton de l'en-tête.

4. **[7] L'aperçu promet « 3 protégés » alors que rien n'est bloqué.**
   L'aperçu doit rester fidèle à l'accueil, et l'accueil doit dire la vérité. Donner
   à `ScreenTimeBlockCard` (`lib/features/screen_time_manager/screen_time_hub.dart`)
   un état « pièges à bloquer » : tant que rien n'est bloqué et que des pièges ont été
   choisis, la carte montre leurs tuiles (couleurs et initiales de
   `onboarding_traps.dart`) avec « À bloquer » / "To block", sans compteur. Dès qu'un
   blocage réel existe, elle redevient la carte actuelle avec son compteur.
   L'aperçu (`your_app_preview.dart`) et l'accueil utilisent ce même état : après le
   dévoilement, l'utilisateur retrouve sur l'accueil exactement ce qu'il a construit,
   et la carte l'invite à bloquer ses pièges.

5. **[11] Compteur du sélecteur faux juste après l'onboarding.**
   La présélection des pièges (`screen_time_screen.dart`, vers 806-815 ;
   `app_selection_sheet.dart`, vers 72 et 174-191) ne garde que les paquets installés,
   une fois la liste chargée.

6. **[13] Tuiles des pièges.** `traps_step.dart` : aucune tuile ne déborde de sa cellule
   (calcule la hauteur réelle : carré + espace + libellé), y compris avec une police
   agrandie (borne le facteur de texte de ces libellés si besoin). En thème sombre,
   TikTok et X (noir) gardent un contour lisible.

7. **[14] Démarrer un Blackout sur Android.** `ceo_mode_screen.dart` (vers 151-176,
   247-251) : vérifier l'accès **avant** la confirmation et le briefing ; quand
   l'écran d'explication revient avec `true`, reprendre le démarrage là où il en était
   (confirmation), sans faire retaper « Démarrer ».

8. **[17] Textes.**
   - Sur Android, le français dit « Paramètres », pas « Réglages » : `setup_if_switch_disabled`
     et `l20_setup_accept` (ou une variante Android si iOS les utilise aussi).
   - `l21_usage_lost_body` : juste aussi quand l'accès n'a jamais été donné (« WakeApp
     a besoin de l'accès à l'utilisation pour appliquer tes limites. »).
   - Intro (`onboarding_intro_step.dart`) : le calcul « 3h par jour × 365 » suit le
     format des durées de l'app (`durationLabel`, « 3 h » en FR), comme la ligne de
     l'objectif qui le suit.
   - `welcome_line_5` FR et EN : la figure « Pas X. Avec Y » est interdite par Timo.
     Remplacer par une affirmation directe, par exemple FR « Avec des blocages qui
     marchent vraiment. » / EN "With blocks that actually work."
   - `l20_setup_reads` : depuis L22 le service lit toutes les fenêtres visibles ; FR
     « WakeApp lit les apps affichées à l'écran, et l'adresse affichée dans les
     navigateurs. » (EN équivalent), comme la description du service.

9. **[18] Attentes et cas limites.**
   - Un toucher sur la conversation termine tout de suite la ligne en cours (si
     `TypingNarrator` ne le permet pas, ajoute-le proprement) : la réaction à
     l'objectif ne fait plus attendre 3 s.
   - Écran d'explication (`lib/features/setup/setup_flow_screen.dart`) : si
     l'interrupteur est déjà activé mais le service pas connecté, une ligne d'aide
     « Déjà activé ? Désactive puis réactive WakeApp dans Accessibilité. » (EN
     équivalent). Utilise l'état natif existant ; s'il ne distingue pas « coché » de
     « connecté », dis-le dans le rapport (L24b l'exposera).

## Avant tout

Dans `~/ceo_os-lots` : `git status` propre, puis
`git checkout -b lot/L24a-recette-flutter refonte/3-plans`, puis `flutter pub get`.
Lis ce brief, les entrées L18 à L23 de l'avancement du PLAN, puis en entier les
fichiers cités. Charge le skill `clean-build-flutter`.

## Possède

`lib/features/control_center_setup/`, `lib/features/screen_time_manager/screen_time_hub.dart`,
`lib/features/legacy/screen_time_screen.dart` (point 5 seulement),
`lib/features/screen_time_manager/widgets/app_selection_sheet.dart` (point 5
seulement), `lib/features/ceo_mode/ceo_mode_screen.dart`, `lib/features/setup/setup_flow_screen.dart`,
`lib/components/typing_narrator.dart`, `language_overrides.dart` (bloc
`// >>> L24a` et les clés citées). Pas de Kotlin, pas de Swift.

## Fin

`flutter analyze` propre ; commits en français sur `lot/L24a-recette-flutter`,
terminés par `Co-Authored-By: Claude Haiku 5.5 <noreply@anthropic.com>` ; pas de
push ; arbre propre. Rapport : commits, point par point ce qui a été fait (fichier:ligne),
textes FR/EN modifiés, sortie d'analyze, ce que tu n'as pas pu vérifier.
