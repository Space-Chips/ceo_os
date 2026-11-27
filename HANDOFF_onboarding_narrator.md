# Handoff — Onboarding narré + démos réalistes (Control Center setup)

> Bootstrap pour reprendre ce chantier dans une nouvelle session. Lis ce fichier
> en entier avant de coder. Objectif : le faire **méthodiquement, complètement,
> sans économie** (mots de Timo).

## 1. La vision (exigences de Timo — exhaustives)

Un **assistant/narrateur** guide l'utilisateur en temps réel, comme UNE conversation
continue, du tout début jusqu'à la fin de la config du Control Center. Règles :

1. **Continuité** : le narrateur du welcome (`welcome_intro_screen.dart`) **continue**
   pendant toute la config. Après l'inscription, la **conversation reprend** : il
   explique brièvement qu'on va construire le control center, **puis les slots
   apparaissent en grossissant**, puis les démos guident le choix. Créatif.
   L'utilisateur doit **tout comprendre et se sentir accompagné**.
2. **Conversation qui s'accumule et RESTE** (comme la 1ʳᵉ conv) : les lignes se
   posent et **la conversation descend** (scroll). Le **texte peut être plus gros**.
3. **AUCUN texte statique** nulle part — **QUE l'assistant** + les **noms/titres**
   d'options. L'assistant **ne commente pas : il GUIDE**. Toute l'info utile émane
   de lui. « Ce n'est pas une fioriture. »
4. **Narration à l'action la 1ʳᵉ fois seulement** (ex : ajout d'une app) — jamais
   répétée bêtement.
5. **Slots vides** : apparaissent **en grossissant progressivement**, pas d'un coup.
6. **VRAIES animations, vraiment réalistes** dans la ℹ️ de chaque app : montrer
   **tout le processus**, **fenêtre plus grande**, **reproduire l'UI réelle** de
   l'app (pas une version stylisée vague).
7. Faire les **4 apps** : Tâches (gabarit fait), **Habitudes, Calendrier, Screen Time**.

## 2. Ce qui est DÉJÀ fait (cette session) — vérifié `flutter analyze lib/` = 0 erreur, `flutter test` = 11/11

- **`lib/components/typing_narrator.dart`** (créé) :
  - `TypingNarrator` : tape une ligne caractère par caractère (rythme humain, pause
    après ponctuation, curseur), **re-tape** quand `text` change, tap = complète.
    Extraction propre du moteur du welcome.
  - `NarratorConversation` : **conversation accumulée** — lignes précédentes posées
    (dim), dernière tapée, **scroll auto** vers le bas, `maxHeight` cap (128), police
    active ~21px. C'est ce qui donne « la conv reste et descend ».
  - `NarratorOrb` : orbe orange qui « respire » (présence).
- **`control_center_setup_screen.dart`** :
  - Narrateur persistant **en haut**, hors de l'`AnimatedSwitcher` (reste pendant
    que le contenu slide).
  - État : `_narration` (List<String> qui grandit) + `_narratedSteps` (Set) →
    une ligne ajoutée **1ʳᵉ fois par étape** (jamais répétée).
  - `_narrationForStep(step, isFr)` : script FR/EN pour **toutes** les étapes
    (emptyCenter reprend après signup ; picker encourage à toucher ⓘ ; etc.).
  - `_ModuleConfirmationScreen` : title/subtitle/phaseBadge **supprimés** (champs +
    appels).
- **Texte statique supprimé** (→ tout passe par l'assistant) :
  - `module_picker_screen.dart` (titre + sous-titre), `control_center_empty_state.dart`
    (titre + sous-titre + ligne du bas), `module_card.dart` (sous-titre des cartes),
    `module_info_sheet.dart` (sous-titre du module), `theme_picker_screen.dart`
    (titre + sous-titre + **sous-titres de chaque thème**), `dashboard_intro_screen.dart`,
    `dashboard_widgets_screen.dart`, `final_preview_screen.dart` (titres + sous-titres).
  - Restent : **noms/titres** d'options + tags (PREMIUM) + labels des **maquettes**
    (ex mini-dashboard). Les infos utiles ont été basculées dans les lignes du narrateur.
- **Slots qui grossissent** : `control_center_slot.dart` → `scale = lerpDouble(0.55, 1,
  Curves.easeOutBack…)` (avant 0.92→1, imperceptible). `control_center_empty_state.dart`
  controller 900 ms.
- **`lib/features/control_center_setup/widgets/module_demos.dart`** (créé) :
  - `TasksDemo` = **gabarit** de démo réaliste. Board 300px, **6 phases narrées** en
    boucle : (0) la journée + « + » qui pulse, (1) composer qui monte + titre qui se
    tape, (2) sélecteur d'impact qui balaie → **CRUCIAL** (le Pareto), (3) la tâche se
    pose en haut (drop + glow), (4) complétion (case ✓ + barré + compteur 0/3→1/3),
    (5) récap. **Réutilise `TaskImportanceTheme`** → cartes/badges identiques aux vrais.
    Ligne narrée synchronisée (`_NarratedLine`).
  - Branché dans `module_info_sheet.dart` : `if (module.module == MainModule.todo)
    TasksDemo(...) else …ancienne mini-anim`.

## 3. Ce qui RESTE (les vrais manques — Timo : « tu n'as pas fait méthodiquement tout ce que je voulais »)

1. **Vraies animations réalistes** (#6) : la démo Tâches est *stylisée*-réaliste, pas
   une repro fidèle de l'écran réel. **Refaire une passe de réalisme** : s'inspirer
   pixel-près de l'UI réelle des Tâches (`lib/features/tasks/tasks_screen.dart`,
   `add_task_sheet.dart`, `task_importance_theme.dart`).
2. **3 démos manquantes** (#7) : **Habitudes**, **Calendrier**, **Screen Time**.
   Écrans réels à reproduire :
   - Habits : `lib/features/habits/habits_screen.dart` (anneau/ring, check du jour,
     streak, calendrier de coches).
   - Calendrier : chercher `calendar_screen.dart` (vue jour, events, plages).
   - Screen Time : `screen_time_manager_screen.dart` (app → limite → bouclier de
     blocage).
   Chaque démo = même pattern que `TasksDemo` (StatefulWidget + AnimationController +
   phases + `_NarratedLine`), routée dans `module_info_sheet.dart` par `MainModule`.
3. **Narration à l'ajout (1ʳᵉ fois)** (#4) : aujourd'hui c'est *au niveau étape*.
   Ajouter une **ligne dédiée au 1ᵉʳ ajout d'app** (hook dans `ModulePickerScreen.onAdd`
   → pousser une ligne dans `_narration` une seule fois). Idéalement contextualisée à
   l'app ajoutée.
4. **Continuité welcome→config** (#1) : le narrateur de la config **démarre à neuf**
   (il ne reprend pas les dernières lignes du welcome). Décider si on veut vraiment
   « la même conversation qui continue » (passer les dernières lignes / un état
   partagé) ou si le pont textuel actuel (« Ça y est, tu es là… ») suffit. À valider
   avec Timo.
5. **Validation visuelle** de `NarratorConversation` (hauteur 128, scroll, police 21) —
   pas encore vue sur device ; ajuster si ça écrase le contenu interactif.

## 4. Fichiers clés / points d'ancrage

| Rôle | Fichier |
|---|---|
| Moteur narrateur (réutilisable) | `lib/components/typing_narrator.dart` |
| Démos (gabarit = TasksDemo) | `lib/features/control_center_setup/widgets/module_demos.dart` |
| Sheet ℹ️ (routage démo par app) | `lib/features/control_center_setup/widgets/module_info_sheet.dart` |
| Flow setup + script narrateur | `lib/features/control_center_setup/control_center_setup_screen.dart` |
| Machine à états du flow | `lib/features/control_center_setup/control_center_setup_view_model.dart` |
| Slots (grossissement) | `widgets/control_center_slot.dart`, `control_center_slot_grid.dart` |
| UI réelle à reproduire | `features/tasks/…`, `features/habits/habits_screen.dart`, `calendar_screen.dart`, `screen_time_manager_screen.dart` |

- Pas de package Lottie/Rive : **animations custom** (AnimationController). Rester dans
  ce style.
- Thèmes/couleurs : `core/theme/app_colors.dart`, `app_typography.dart`. Impact tasks :
  `features/tasks/task_importance_theme.dart` (CRUCIAL rouge / ESSENTIAL orange /
  AVERAGE jaune / LOW gris).

## 5. Méthode imposée par Timo
- **Clean-build** (skill `clean-build-flutter`) : reconstruire propre, pas de patch
  empilé. Zéro texte statique. Vérifier à chaque palier : `flutter analyze lib/`
  (0 erreur **et** 0 warning) + `flutter test`.
- **Un palier = une app / un morceau vérifiable**, montré à Timo pour valider le
  réalisme AVANT de répliquer.
- Reproduire **fidèlement** l'UI réelle (Timo insiste : « VRAIES animations, vraiment
  réalistes », « tout le processus », « fenêtre plus grande »).

## 6. Ordre de reprise suggéré
1. Regarder l'état sur device (narrateur qui s'accumule, slots qui grossissent, démo
   Tâches) → caler le **niveau de réalisme** cible avec Timo.
2. Passe de réalisme sur **TasksDemo** (repro fidèle de l'écran Tâches réel).
3. Répliquer : **Habitudes** → valider → **Calendrier** → valider → **Screen Time**.
4. Ligne d'assistant au 1ᵉʳ ajout d'app.
5. Trancher la continuité welcome→config avec Timo.

---

# MISE À JOUR — 11/08/2026 (palier 1 livré)

## Ce qui a changé

**Le principe de réalisme est maintenant structurel, plus « au feeling ».**
`module_demos.dart` a été reconstruit autour de `DemoStage` : la démo est dessinée
sur un canvas de **390 pt de large** (= largeur logique d'un iPhone), donc *chaque*
padding, radius et taille de police est recopié tel quel depuis l'écran réel.
`DemoStage` scale ensuite ce canvas via **`FittedBox`** (surtout pas
`Transform.scale`, qui contraint la mise en page et fausse toutes les métriques).
Conséquence : pour ajouter une démo, on recopie l'écran réel à l'identique, on ne
« style » plus rien.

- `DemoClock` : `at(phase)` / `slice(phase, from, to)` / `beat(phase, from, to)`
  (le bump 0→1→0 pour un tap ou un flash). C'est l'API à réutiliser.
- `TasksDemo` rejoue le **vrai parcours** en 6 phases : liste au repos → sheet
  `AddTaskSheet` qui monte (grabber, « New Task » 38pt, champ 64pt, ligne deadline,
  switch calendrier, **les deux molettes CupertinoPicker**) → les molettes se posent
  sur Crucial / 1 hour → « Create task » → la carte se range au rang 1 (les autres
  se re-numérotent) → tap sur la carte = complétée, elle quitte la liste → reste
  l'essentiel. Anneaux de tap visibles à chaque interaction.
- La complétion suit le **vrai** comportement du code (`_showTaskDetail` :
  tap = complete immédiat, pas de sheet de détail).
- `ModuleInfoSheet` fait maintenant **90 % de la hauteur d'écran**, démo dans un
  `Expanded` (la « fenêtre plus grande » demandée).
- Narration au **1ᵉʳ ajout d'app** : `_narrate(key, line)` + `Set<String> _narrated`
  remplacent `Set<SetupStep> _narratedSteps`. La ligne contextuelle (nommant l'app)
  **remplace** la ligne générique de `moduleConfirmation` au lieu de s'empiler.

## Vérifs

- `flutter analyze` : 0 issue sur `lib/features/control_center_setup/`,
  `lib/components/typing_narrator.dart`, `lib/demo_preview.dart`.
- `flutter test` : **14/14**. Nouveau `test/module_demos_test.dart` : joue une boucle
  complète image par image (fr, en, et viewport étroit) et échoue au moindre
  overflow — c'est le filet pour les 3 démos suivantes.
- ⚠️ warnings **préexistants** ailleurs (pas touchés) :
  `insights_repository.dart` (duplicate import), `profile_screen.dart` (3 imports
  inutilisés).

## Pour regarder sur device

`lib/demo_preview.dart` = entrypoint jetable qui n'affiche que la démo, sans passer
par l'onboarding :

```bash
flutter run -t lib/demo_preview.dart
```

(Aucun simulateur iOS n'est installé sur ce Mac — seul l'iPhone de Timo est visible
comme device.)

## Reste à faire

1. Continuité welcome→config (#1) : toujours un pont textuel, pas la même
   conversation. À trancher avec Timo.
2. Supprimer `lib/demo_preview.dart` quand il n'est plus utile.

---

# MISE À JOUR — 11/08/2026 (paliers 2, 3, 4 — les 4 démos existent)

TasksDemo validée par Timo → les trois autres construites sur la même recette,
une par une, chacune vérifiée avant de passer à la suivante.

## Les trois démos ajoutées (toutes dans `module_demos.dart`)

**`HabitsDemo`** — grille de la semaine (`habits_screen.dart`, `_GridTab`) puis
`habit_completion_page.dart` poussée par-dessus avec la parallaxe Cupertino (1/3).
6 phases : grille au repos → tap sur la ligne du jour → la page (série, régularité,
statut) → le **slide-to-commit** qui voyage → verrouillé (pouce vert, série 5→6,
statut B→A+) → retour grille, case du jour verte, Week Score 58 %→67 %.

**`ScheduleDemo`** — vue journalière (`calendar_screen.dart`, `_buildDailyView`) +
`add_event_sheet.dart`. 6 phases : la journée heure par heure → « + » → titre tapé
et type choisi (le type colore le bloc) → durée par paliers de 15 min → « Create » →
le bloc se pose à 11:00 dans son créneau.

**`ScreenTimeDemo`** — `screen_time_screen.dart` (`_modernBlockingScaffold`) +
`manage_blocked_item_sheet.dart`. 6 phases : la liste des applis/sites bloqués →
tap sur une ligne → le vrai `CupertinoSlider` parcourt les paliers non-linéaires
(`_limitStops`) jusqu'à 30 min → « Save daily limit » → la ligne porte « 30 min ».

> ⚠️ Pas de « bouclier de blocage » dans la démo : côté iOS c'est le **shield
> système** (Family Controls), et le seul écran Flutter existant
> (`screen_time_manager/blocking_screen.dart`) est un placeholder d'une phrase.
> Inventer un écran aurait cassé la règle de fidélité. Si Timo veut ce beat, il faut
> d'abord dessiner le vrai écran de blocage — la démo suivra.

## Changements structurels

- `DemoStage` ne réserve plus une hauteur fixe pour la ligne du narrateur : la ligne
  est mesurée d'abord, le cadre prend le reste (`Flexible` + `AspectRatio`). Plus de
  constante à garder en phase avec la longueur des textes.
- `module_info_sheet.dart` : `switch` exhaustif sur `MainModule` → chaque app a sa
  démo. `_ModuleMiniAnimation` et le bloc « En bref » / `localizedSubtitle`
  **supprimés** (dernier texte statique du sheet). Le sheet n'a plus d'AnimationController.
- `lib/demo_preview.dart` : segmented control 4 démos + bascule FR/EN.

## Vérifs

- `flutter analyze lib/` : **0 issue** sur `control_center_setup/` et `demo_preview.dart`.
  Les 14 issues restantes sont préexistantes et ailleurs (`insights_repository`,
  `profile_screen`, `premium_paywall`, `signup_screen`, `stats_screen`,
  `screen_time_setup_screen`).
- `flutter test` : **23/23**. `module_demos_test.dart` couvre les 4 démos × (fr, en,
  viewport étroit) et rejoue chaque boucle image par image.

## Piège rencontré (à retenir)

Les tests widget rendent avec la police **Ahem** (glyphes carrés, avance = 1 em),
donc les textes y sont ~2× plus larges qu'avec la vraie police. Un `Row` juste au
millimètre passe sur device mais casse en test. C'est un **bon** filet (worst-case),
mais quand un overflow de 2 px apparaît, vérifier d'abord s'il est réel avant de
changer le design : ici la bonne réponse était `Flexible` + ellipsis sur le champ
Date de `add_event_sheet` (jamais tronqué sur device).

Pour attribuer un overflow à un widget précis, `tester.takeException()` avale le
rapport détaillé — hooker `FlutterError.onError` dans un test jetable et imprimer
`details.toString()` donne la ligne exacte.

---

# MISE À JOUR — 11/08/2026 (config Temps d'écran = un seul beat narré)

Le wizard 5 étapes (`intro → value → overview → permission → success`) est **supprimé**.
Demander l'autorisation Apple est une seule action, donc c'est un seul écran.

- `screen_time_setup_screen.dart` : 925 → ~215 lignes. `NarratorConversation` +
  `LiquidButton`. Le narrateur dit « Oups — il me manque une dernière chose. » puis
  « L'accès Temps d'écran d'Apple. Sans lui, je ne peux rien bloquer pour toi. », le
  bouton apparaît **quand la ligne a fini de se taper**, on donne, une dernière ligne
  (« C'est bon. Tout est en place. ») et on part vers `/screen-time-manager`.
- Cas gérés, tous en lignes de narrateur (jamais un nouvel écran) : refus →
  « Ouvre les Réglages : Temps d'écran → WakeApp » + bouton *Ouvrir les Réglages*
  (le retour d'app est capté par `didChangeAppLifecycleState`) ; appareil non
  supporté → une ligne + *Continuer* ; déjà autorisé au boot → on ne montre rien.
- `screen_time_setup_controller.dart` : 187 → ~92 lignes. `ScreenTimeSetupStep`,
  `advance`, `jumpTo`, `valueSelection`, `hasRunBefore` et la persistance d'étape
  **supprimés** (aucun appelant hors de la feature). Restent `isSetupRequired` /
  `isSetupComplete`, utilisés par `home_screen.dart`.
- `NarratorConversation` gagne `onLineComplete` — c'est ce qui permet d'enchaîner
  une ligne après l'autre et de ne révéler le bouton qu'après la parole.
- Clés SharedPreferences orphelines (inoffensives) :
  `ios_screen_time_setup_has_run`, `..._step`, `..._value_selection`.

⚠️ **Pas de test automatisé sur cet écran** : le controller court-circuite tout hors
iOS (`Platform.isIOS` est faux en test), donc le chemin « pas encore autorisé » est
inatteignable dans le harness. À vérifier sur device.

---

# MISE À JOUR — 11/08/2026 (rythme, slots, habitudes, dashboard)

Retours device de Timo, traités un par un.

## 1. Un seul slot à la fois
`ControlCenterSlotGrid` devient stateful et gagne `revealProgressively` : il n'affiche
que **les slots remplis + un vide**, en grille 2 colonnes (taille de tuile constante),
et chaque nouveau slot vide se **zoome** en place (`ControlCenterSlot.appearProgress`,
échelle de départ 0.55 → **0.28**, contrôleur 820 ms). Activé dans
`ControlCenterEmptyState` (1 slot au départ) et dans `_ModuleConfirmationScreen` via
`ControlCenterPreview.revealSlotsProgressively`. Le `final_preview_screen` garde les 4.

## 2 & 5. Rythme et scroll du texte
- `TypingNarrator` : 20–46 ms/caractère → **38–82 ms**, pause après `.` 260 → **460 ms**,
  après `,` `:` `—` **260 ms**.
- **Nouveau `onProgress`** appelé à chaque caractère. `NarratorConversation` s'en sert
  pour **coller le bas du scroll au texte pendant qu'il s'écrit** (`jumpTo`, pas
  `animateTo` : animer prenait du retard et la fin d'une longue phrase arrivait en
  bloc). C'était exactement le symptôme décrit.
- `NarratorConversation.maxHeight` 128 → **210** (≈ 6 lignes) : la phrase s'écrit dans
  la zone visible au lieu d'être rattrapée par le scroll.
- Les démos ne bouclent plus. `DemoPlayback` (extrait de `DemoStage`) joue **une fois**,
  5,4 s par phase, puis affiche **« Revoir »**. `DemoClock` tient la dernière phase à
  `t = 1` au lieu de retomber à 0.

## 3. Habitudes — plus de validation par slide
- `lib/features/habits/habit_completion_page.dart` **supprimé** (page morte : plus
  aucune route n'y menait), avec sa `GoRoute /habits/complete` et l'entrée
  correspondante dans l'allowlist de `main.dart`. La validation se fait au tap dans
  `habits_screen` et dans le dashboard.
- ⚠️ `lib/features/habits/habit_stats_page.dart` n'a plus d'appelant (seule la page
  supprimée l'ouvrait). **Laissé en place volontairement** — à recâbler ou supprimer
  selon ce que Timo veut en faire.
- `HabitsDemo` refaite : **création d'objectif puis création d'habitude**, 7 phases —
  onglet Objectifs vide → `create_goal_sheet.dart` → nom + icône → l'objectif existe
  (vide) → `add_habit_sheet.dart` (objectif sélectionné, nom, Quotidien) → l'habitude
  se range sous son objectif → « tu la coches dans le dashboard ».

## 4. Dashboard — les deux écrans sont animés et narrés
- `DemoPlayback` gagne `onPhaseChanged` : un écran de setup peut **narrer chaque phase
  dans la conversation du haut** au lieu d'avoir une ligne d'étape figée.
  `_narrationForStep` renvoie `''` pour ces deux étapes (`_narrate` ignore le vide).
- `DashboardIntroScreen` : même chorégraphie (menu latéral, interrupteurs) mais en
  5 phases lentes, jouée une fois, narrée phase par phase.
- `DashboardWidgetsScreen` : ce n'était **aucune animation**, juste un aperçu statique.
  Maintenant les cartes arrivent une par une (hero → priorités → habitudes → agenda),
  chacune annoncée par le narrateur.
- Correctifs de robustesse au passage : les trois mini-stats de `_DashboardHeroCard`
  se partagent la ligne (`Expanded` × 3), et le label de `LiquidButton` est `Flexible`
  + ellipsis (un libellé FR long sur un écran étroit débordait).

## Vérifs

- `flutter analyze lib/ test/` : 0 issue sur les fichiers touchés (10 restantes,
  toutes préexistantes et ailleurs).
- `flutter test` : **40/40**. Nouveau `test/setup_dashboard_screens_test.dart` qui
  rejoue les deux walkthroughs image par image et vérifie que **chaque phase narre
  une ligne, sans répétition**. `module_demos_test.dart` étendu à 35 s de lecture pour
  couvrir le nouveau rythme.
- Gotcha test : `ThemeProvider` porte un état global — le disposer dans un test
  empoisonne le suivant. Une seule instance partagée, jamais disposée.

---

# MISE À JOUR — 11/08/2026 (dashboard : vraie repro, plus de maquette)

Timo : « je suis déjà sûr qu'elle n'est pas aboutie et assez réaliste ». Vérifié :
il avait raison, et la cause était nette.

## Ce qui n'allait pas

`DashboardWidgetsScreen` animait des **maquettes faites à la main**
(`_DashboardHeroCard` avec un `_ScoreRing` + trois mini-stats, `_TasksCard`,
`_HabitsTodayCard`, `_ScheduleCard`). Or le vrai
`lib/features/dashboard/dashboard_screen.dart` n'a **ni anneau de score ni rangée de
mini-stats** : le Wake Score est un chiffre 64 px, et les cartes ont d'autres
métriques. J'avais animé un écran qui n'existe pas. La règle appliquée aux quatre
démos d'app (canvas 390 pt, métriques recopiées) n'avait jamais été appliquée ici.

## Ce qui a été fait

`dashboard_widgets_screen.dart` réécrit : `DemoPlayback` + **`DemoFrame`** (le cadre
téléphone extrait de `DemoStage`, désormais public) + `_DashboardCanvas`, repro
fidèle du vrai écran sur un canvas **390 × 820** — wash radial bleu du coin haut
droit, top bar flottante, titre « Control Center » 42 px / height 0.95 / ls −1.4,
`_panelDecoration`, `_priorityRow` (pastille 34, titre 19, badge d'importance via
`TaskImportanceTheme`), `_todayHabitsCard`, `_todayScheduleCard`, `_sectionHeader`.

4 phases, narrées dans la conversation du haut : priorités → un tap termine une tâche
(elle quitte la liste, comme `_completeTask`) → habitudes du jour + un tap qui grise
la ligne (comme `_toggleTodayHabitMark`) → agenda.

Choix assumé : **pas de carte Wake Score et pas d'en-tête sur les priorités**, parce
que ces deux éléments ne s'affichent que si `_yesterdayHabits` n'est pas vide — au
jour 1, l'utilisateur ne les voit pas. La démo montre ce qu'il verra vraiment.

Nettoyage : `state` et `onToggle` étaient des paramètres morts (jamais lus, même
avant) — supprimés, ainsi que les huit widgets de maquette.

## ⚠️ Le même défaut existe encore sur `dashboard_intro_screen.dart`

Vérifié aussi : `_TopBarMock`, `_HomeGridPeek` et `_SideMenuSheet` sont des
**miniatures dessinées à la main** (`fontSize: 9`, `width: 90` en dur), pas le vrai
écran d'accueil mis à l'échelle. Chorégraphie et rythme sont bons, le contenu ne l'est
pas.

À refaire sur le même modèle (`DemoFrame` 390 pt + repro de
`lib/features/home/home_screen.dart`) : `_TopShortcutsBar`, `_PrimaryAppsGrid` /
`_PrimaryAppCard`, `_SecondaryMenuSheet` et `_ModuleToggleCard`. C'est un palier
entier, pas un patch — l'écran d'accueil fait 2944 lignes.

---

# MISE À JOUR — 11/08/2026 (dashboard plein + accueil refait)

## Dashboard plein

`_DashboardCanvas` montre désormais le dashboard **complet**, dans l'état où le voit
un utilisateur qui revient : carte **Wake Score** (chiffre 64 px qui se compte),
carte **validation d'hier** (deux coches + bouton Confirm bleu `#3C82FF`), priorités
**avec en-tête**, habitudes du jour, planning.

Le dashboard complet fait ~1360 pt de haut, donc le canvas **se scrolle tout seul**
vers la carte dont parle le narrateur (`_scrollByPhase`, interpolé sur le premier
tiers de chaque phase). C'est ce que fait un pouce — et ça garde le texte lisible au
lieu de tout écraser dans 690 pt.

6 phases, `phaseDuration` porté à **8,6 s** : les lignes du narrateur sont plus
longues qu'avant (~95 caractères) et doivent finir de s'écrire avant que quoi que ce
soit d'autre bouge.

## Écran d'accueil refait (`dashboard_intro_screen.dart`)

Les maquettes `_TopBarMock` / `_HomeGridPeek` / `_SideMenuSheet` sont **supprimées**.
`_HomeCanvas` reproduit le vrai `home_screen.dart` sur canvas 390 × 820 :
`_TopShortcutsBar` (rond profil 44, pill « WakeApp Pro » 126, deux ronds 44, streak
pill), `_DashboardMainCard` (titre 30, trois métriques, cercle 104/92 avec score
60 px), grille 2×2 de `_PrimaryAppCard` (icône 62 dans un carré radius 18, bouton
quick-add 36, titre mono 18 + badge). Le menu latéral est le vrai
`_SecondaryMenuSheet` : largeur `(390 × 0.81).clamp(286, 352)`, en-tête « WakeApp »
36 px + croix 54, trois `_SheetActionButton`, « System Modules », puis les
`_ModuleToggleCard` avec de vrais `CupertinoSwitch`.

6 phases : accueil au repos (le rond profil respire) → tap → le menu entre en
poussant un voile noir → les interrupteurs s'allument en cascade → deux se coupent →
le menu sort et **la grille se réorganise** (`AnimatedSize`) → tenue finale.

## Texte du narrateur

Timo : « ne sous-estime pas l'importance de la qualité du texte ». Les lignes ne
nomment plus les éléments, elles disent **ce que ça change** : « Rien n'est supprimé —
l'app est juste rangée hors de ta vue », « une seule note, pas dix métriques »,
« c'est ce qui rend le score honnête ». Toutes calibrées ~85-110 caractères pour
tenir dans une phase de 8,6 s.

## Vérifs

- `flutter analyze lib/ test/` : 0 issue sur les fichiers touchés (10 préexistantes
  ailleurs).
- `flutter test` : **40/40**. `setup_dashboard_screens_test.dart` rejoue les deux
  walkthroughs (6 × 8,6 s) image par image et vérifie 6 lignes narrées, sans
  répétition.
- Deux débordements attrapés par le harnais, tous deux dus à la police Ahem : le
  `Flexible` autour du pill de `_TopShortcutsBar` (que j'avais oublié de recopier —
  il existe dans le vrai code) et le titre « WakeApp » du menu.

## Détail assumé

`DemoTapRing` (ex-`_TapPulse`) est passé public dans `module_demos.dart` pour être
partagé par les deux walkthroughs.

---

# MISE À JOUR — 11/08/2026 (narration retravaillée + vraies conséquences)

Timo : « ce n'est pas une bonne animation, c'est juste une vue d'écran moche » et
« il faut VRAIMENT travailler le texte du narrateur […] tu dois avoir un vrai but ».

## Le texte, repris à part

Un **but écrit par écran**, puis le script :
- Accueil/menu → « je sais où allumer et éteindre mes apps ».
- Dashboard → « je sais quoi faire de cet écran chaque matin ».

Règle appliquée : **une idée par ligne, ~50 caractères, zéro commentaire**. Les lignes
ne vendent plus rien et n'expliquent plus la philosophie — elles annoncent la prochaine
chose qui se passe à l'écran. Avant : « D'abord je te demande ce que tu as tenu hier.
Tu coches, tu confirmes — c'est ce qui rend le score honnête. » (106 c.) Après :
« Il commence par hier : ce que tu devais tenir. » puis « Tu coches ce qui est fait,
tu confirmes. Le score suit. »

`phaseDuration` redescendu de 8,6 s à **5,6 s** : les lignes étant courtes, tenir plus
longtemps était du temps mort. Un test garde la règle : **aucune ligne > 60 caractères**.

## Deux beats inventés, supprimés

- **Menu latéral** : les interrupteurs s'allumaient en cascade à l'ouverture du menu.
  Ça n'arrive jamais dans l'app — les apps choisies sont déjà allumées. Supprimé. La
  seule interaction est maintenant réelle : deux interrupteurs qu'on coupe.
- **Grille d'accueil** : elle se réorganisait *derrière* le menu, donc la conséquence
  était invisible. Elle réagit maintenant quand le menu sort — c'est exactement ce
  qu'annonce la ligne « Elles quittent l'accueil aussitôt ».

## Vraies conséquences ajoutées (dashboard)

7 phases, chacune avec une action et son effet :
coche, coche, **Confirm** → la carte de validation **disparaît** et tout remonte à sa
place, **le Wake Score bouge** (82 → 87) → tap sur une priorité → elle quitte la liste
→ tap sur une habitude → la ligne se grise. Plus de cartes qui « arrivent » en fondu :
l'écran est là dès la première image, on s'en **sert**.

## Vérifs

- `flutter analyze` : 0 issue sur les fichiers touchés.
- `flutter test` : **41/41**, dont le nouveau garde-fou sur la longueur des lignes.

---

# MISE À JOUR — 11/08/2026 (menu faux + slot qui attend le texte)

## Le menu latéral affichait n'importe quoi

Deux erreurs, les deux relevées par Timo :
1. Les apps choisies apparaissaient **éteintes** alors qu'elles sont allumées.
2. Les apps **non choisies n'apparaissaient pas du tout**.

Le vrai `_SecondaryMenuSheet` liste **toujours les 4 modules système**
(`_moduleOptions` : Pareto / Habits / Calendar / ScreenTimeManager), l'interrupteur
reflétant l'état. Je construisais les lignes à partir des cartes d'accueil, donc
seulement les apps choisies.

Corrigé : `_MenuRow` porte le module, son libellé, **son icône de menu et son icône
de carte** (le vrai code utilise deux jeux d'icônes différents), et son état. Le menu
rend les 4 lignes, l'accueil rend les lignes allumées. Le nombre d'apps coupées
s'adapte (`_offCount` : jamais la dernière) et **la narration s'accorde** en nombre.

## Le slot vide attend maintenant la fin du texte

`ControlCenterSlotGrid.revealEnabled` : tant que la ligne du narrateur n'est pas
terminée, seuls les slots **déjà remplis** sont rendus — l'invitation vide n'existe
pas encore. Quand la ligne se termine, elle **zoome** : 1250 ms, échelle 0.08 → 1 en
`easeOutCubic` (avant : 820 ms, 0.28 → 1 en `easeOutBack`, ce qui « poppait » au lieu
de zoomer), opacité montée tôt pour qu'on regarde la croissance et pas le fondu.

Plomberie : `control_center_setup_screen.dart` tient un `_lineSettled`, remis à faux
à chaque ligne ajoutée et repassé à vrai par `NarratorConversation.onLineComplete`.
Passé à `ControlCenterEmptyState` et à `_ModuleConfirmationScreen` (via
`ControlCenterPreview.revealSlot`).

## Vérifs

- `flutter test` : **44/44**. Nouveau `test/control_center_slot_grid_test.dart` :
  aucun slot pendant l'écriture, un seul qui apparaît ensuite en grandissant
  (`appearProgress < 1` puis `== 1`), et les slots déjà remplis jamais masqués.

---

# MISE À JOUR — 11/08/2026 (Temps d'écran ≠ blocage)

Timo : « Block apps & sites est différent de screen time, là dans l'animation tu ne
montres que ça ». Vérifié, exact : `ScreenTimeDemo` reproduisait
`legacy/screen_time_screen.dart`, qui est la **sous-page** « Block Apps And Sites ».
Le vrai module est `screen_time_manager_screen.dart` : carte **Mode Focus** en hero,
bloc de stats (aujourd'hui / moyenne 7 j / accès / rang), puis **trois** lignes
d'action dont le blocage n'est qu'une.

## Refait

La démo part maintenant de l'écran du module et **navigue** dedans (push Cupertino
avec parallaxe 1/3), 7 phases × 5,6 s :
module → tap « Block Apps And Sites » → la liste des bloqués → tap sur une appli →
le slider donne 30 min/jour → Save → la ligne porte sa limite.

`_managerScreen()` reproduit l'écran réel : header flottant, `_focusEntryCard`
(gradient, titre 42, cercle 84), `_statsCluster` (tuiles 100/96, valeur 30 et 24),
et les trois `_managerAction` avec leurs cadenas sur les deux verrouillées. Le tout
tient en 722 pt : aucun scroll nécessaire.

## Décision produit prise avec Timo

Mode Focus : **gardé dans l'app, sorti du récit**. La carte est à l'écran parce
qu'elle y est réellement — la narration ne raconte simplement pas son histoire.
Un module, une histoire. Si Focus est supprimé un jour, c'est `_focusEntryCard` et
son `SizedBox(height: 14)` à retirer, rien d'autre côté démo.

> ⚠️ La suppression de Mode Focus reste un chantier à part et irréversible (route
> `/focus`, écran, carte hero, entrées de menu, providers, colonnes de stats) — à
> faire dans une session dédiée avec un audit des dépendances d'abord.

## Vérifs

- `flutter analyze` : 0 issue sur les fichiers touchés.
- `flutter test` : **44/44**. Un débordement Ahem attrapé au passage sur le header
  du manager (deux libellés + Spacer) — `Flexible` + ellipsis.
