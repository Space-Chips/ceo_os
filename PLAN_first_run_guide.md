# Plan — accompagner les premières actions (style Stripe)

But : après le setup du control center, l'utilisateur ne tombe pas sur un écran vide.
Il est accompagné pour faire **ses premières vraies actions** dans les apps qu'il a
choisies, puis il arrive sur un dashboard qui a du contenu.

Ce document est le plan. **Aucun code n'est écrit avant validation des décisions en
section 6.**

---

## 1. Le principe (et ce qu'on copie à Stripe)

Ce qui fait que l'onboarding Stripe marche :

1. **On fait la vraie action, pas une simulation.** À la fin, la donnée existe.
2. **C'est une checklist, pas un tunnel.** On voit tout ce qui reste, on choisit
   l'ordre, on peut partir et revenir.
3. **La progression est persistante et visible.** « 2 sur 4 ».
4. **Chaque étape est sautable** — mais elle reste dans la liste, elle ne disparaît
   pas silencieusement.
5. **L'état de fin est un vrai état d'arrivée** : le produit rempli, pas un écran de
   félicitations.

Différence avec les démos qu'on vient de faire : les démos **montrent**, ce guide
**fait faire**. Les démos vivent dans le sheet ⓘ du picker ; le guide vit après le
setup.

---

## 2. Les étapes, dérivées de ce que l'utilisateur a choisi

Le control center connaît déjà `state.selectedModules`. Une étape est proposée
uniquement si le module correspondant est activé.

| Module choisi | Étape | Action réelle | Écran/sheet réel réutilisé |
|---|---|---|---|
| Habitudes | **Créer un objectif puis une habitude** | `FeatureRepository.createObjective` puis `HabitProvider.addHabit` | `create_goal_sheet.dart` → `add_habit_sheet.dart` |
| To-Do | **Créer une tâche** | `TaskProvider.addTask` | `add_task_sheet.dart` |
| Planning | **Poser un événement** | `TaskProvider` (events) | `add_event_sheet.dart` |
| Temps d'écran | **Bloquer une app** | `screen_time_screen.dart` → picker natif | `_addBlockedApp` + `ManageBlockedItemSheet` |
| — (toujours) | **Ouvrir ton dashboard** | navigation `/dashboard` | — |

L'étape Habitudes est **une seule étape en deux temps** (objectif → habitude), parce
que l'app impose l'objectif d'abord : `add_habit_sheet` affiche « Crée d'abord un
objectif pour y associer cette habitude » s'il n'y en a aucun. C'est exactement ce
que raconte déjà `HabitsDemo`.

Ordre proposé : Habitudes → To-Do → Planning → Temps d'écran → Dashboard.
(Le plus structurant d'abord, le plus friction-lourd — la permission écran — en
dernier, pour ne pas bloquer quelqu'un dès la première étape.)

---

## 3. Architecture

```
lib/features/first_run/
├── first_run_models.dart        # FirstRunStep (enum), FirstRunState
├── first_run_controller.dart    # ChangeNotifier : étapes applicables, faites,
│                                # sautées ; persistance ; complétion
├── first_run_screen.dart        # la checklist + le narrateur
└── widgets/
    └── first_run_step_card.dart # une ligne de checklist
```

- **Réutilisation** : `TypingNarrator` / `NarratorOrb` / `NarratorConversation`
  (`lib/components/typing_narrator.dart`) — même voix que le welcome et le setup.
- **Aucun écran d'action n'est réécrit.** On ouvre les vrais sheets. C'est la règle
  qu'on a payée cher sur les démos : ne jamais reconstruire un écran qui existe.

### Détection de complétion — le point qui doit être solide

Ne **pas** se fier au retour du sheet (l'utilisateur peut annuler, ou créer puis
supprimer). Chaque étape définit un **prédicat vérifié sur les données** :

| Étape | Prédicat |
|---|---|
| Habitude | `HabitProvider.habits.isNotEmpty` |
| Tâche | `TaskProvider.tasks.isNotEmpty` |
| Événement | `TaskProvider.events.isNotEmpty` |
| App bloquée | `blockedApps.isNotEmpty` (repo screen time) |

Conséquence utile : une étape déjà satisfaite (utilisateur qui avait déjà des
données) est **cochée d'emblée**, pas re-demandée.

### Persistance

`SharedPreferences` (clé `first_run_*`) : quelles étapes sautées, guide terminé.
Les étapes faites ne sont pas stockées — elles sont **recalculées** par le prédicat,
donc jamais désynchronisées de la réalité.

### Point d'entrée

`control_center_setup_screen.dart` → `_finish()` (ligne 163) route aujourd'hui vers
home. Le guide s'insère là : `/first-run` au lieu de home, et le guide route vers
`/dashboard` à la fin. Si le guide est déjà terminé, `_finish()` garde le
comportement actuel.

---

## 4. Ce qui va poser problème (identifié maintenant, pas à la livraison)

1. **Bloquer une app dépend d'une permission iOS.** Si l'accès Temps d'écran n'est
   pas accordé, le picker natif ne s'ouvre pas. L'étape doit détecter ce cas et
   proposer d'abord l'écran d'autorisation (celui qu'on vient de refaire), sinon
   l'utilisateur clique dans le vide. **À tester sur device — intestable en widget
   test.**
2. **`add_habit_sheet` a une limite d'habitudes en gratuit** (trigger serveur, cf.
   l'historique du projet). Si l'utilisateur est bloqué par le paywall pendant le
   guide, l'étape doit se comporter proprement : paywall, puis retour au guide, pas
   un échec silencieux.
3. **Les sheets sont ouverts hors de leur écran d'origine.** Certains lisent des
   providers présents seulement sur leur écran. À vérifier un par un — c'est le vrai
   risque technique du chantier.
4. **L'étape Planning crée un événement daté.** Il doit être daté d'aujourd'hui,
   sinon le dashboard final est vide et l'arrivée tombe à plat.

---

## 4bis. État d'avancement

- **P1 — FAIT** (11/08/2026). `lib/features/first_run/first_run_models.dart` +
  `first_run_controller.dart`, avec `test/first_run_controller_test.dart` (12 tests).
  Le controller ne connaît ni widget, ni provider, ni base : il prend les modules
  activés et un `FirstRunProbe`, et répond ce qu'il reste à faire.
  Un test a déjà attrapé une ambiguïté d'API : `outstandingCount` comptait
  l'ouverture du dashboard comme une corvée. Corrigé — les compteurs portent
  uniquement sur les actions (`actionItems`), l'arrivée est exclue.
- **P2 — FAIT** (11/08/2026). `first_run_screen.dart` + `widgets/first_run_step_card.dart`,
  avec `test/first_run_screen_test.dart` (7 tests). La checklist ne contient aucune
  logique : le controller dit ce qu'il reste, l'hôte dit ce qu'ouvrir une étape veut
  dire (`onOpenStep`). C'est ce découpage qui permettra de câbler les sheets une par
  une en P3 sans retoucher l'écran.
  - Les cartes reprennent **l'idiome de ligne existant** (`GlassCard` 12/9 radius 18,
    tuile d'icône 38, titre callout 15) — celui du menu latéral et du manager
    Temps d'écran. Rien de nouveau à apprendre.
  - Titre uniquement, pas de sous-titre : les démos ont déjà expliqué chaque app.
  - Une étape passée **reste listée** et se rattrape d'un tap. L'arrivée dashboard
    n'est pas sautable.
  - Visible sur device : `flutter run -t lib/demo_preview.dart`, onglet **Guide**.
  - Piège rencontré : `pumpAndSettle` ne converge jamais sur cet écran (l'orbe du
    narrateur respire en boucle) — pomper des frames explicitement.
- **P3a — Habitude : FAIT** (11/08/2026).
  - `first_run_probe.dart` : `ProviderFirstRunProbe` lit `HabitProvider` et
    `TaskProvider`. `hasBlockedApp` reste `false` tant que son palier n'est pas fait —
    se tromper dans ce sens redemande une action déjà faite, jamais l'inverse.
  - `first_run_page.dart` : possède le controller, écoute les providers, et implémente
    `onOpenStep`. L'écran de checklist n'a rien appris de tout ça.
  - Étape habitude : si aucun objectif n'existe, le guide ouvre **d'abord**
    `showCreateGoalSheet` — sinon l'utilisateur se heurte au mur « Crée d'abord un
    objectif » de `AddHabitSheet`. S'il annule l'objectif, on n'enchaîne pas.
  - `enabledModulesFromSlotIds()` traduit les ids stockés en `MainModule` (+ 2 tests).
  - Route `/first-run` (les modules passent par `state.extra`) et sortie de setup :
    `_finish()` route vers le guide **sauf en ré-édition** — quelqu'un qui repasse
    dans le customizer a déjà fait ses premiers pas.
  - **Risque n°1 du plan levé** : `AddHabitSheet` ne dépend que de `LanguageProvider`
    et `HabitProvider`, tous deux au niveau app. `CreateGoalSheet` n'utilise aucun
    provider. Les deux s'ouvrent donc sans danger hors de l'écran Habitudes.
  - **Risque n°2 levé aussi** : `AddHabitSheet` gère lui-même le paywall
    (`showPremiumGateDialog`) et ne se ferme pas si la création est refusée. Comme
    « fait » se lit dans les données, un refus laisse simplement l'étape en attente.
  - ⚠️ Non couvert par des tests : le câblage lui-même (sheets réels, réseau,
    navigation). Les *règles* le sont (P1). **À vérifier sur device.**
- **P3b — To-Do : FAIT** (11/08/2026).
  - **Défaut évité, et c'est le point important du palier.** Les deux sheets ne se
    protègent pas de la même façon :
    - `AddHabitSheet` vérifie **lui-même** la limite gratuite (`createHabit` renvoie
      un `PremiumCheckResult`, le sheet affiche la gate et ne se ferme pas).
    - `AddTaskSheet` **ne vérifie rien**. C'est `tasks_screen._showAddTask` qui
      appelle `canCreateTask()` **avant** d'ouvrir le sheet.

    Ouvrir `AddTaskSheet` directement depuis le guide aurait donc laissé un
    utilisateur gratuit dépasser son quota. `_runTaskStep` reprend la garde de
    l'appelant : `canCreateTask()` puis `showPremiumGateDialog`, sinon le sheet.

    **Règle pour les paliers suivants : toujours regarder qui porte la garde
    premium — le sheet ou son appelant — avant de réutiliser un sheet.**
  - Dépendances de `AddTaskSheet` : `ThemeProvider` + `TaskProvider`, niveau app.
    Sûr hors de l'écran Tâches.
- **Pré-vérification pour P3c (Planning)** : `AddEventSheet` n'a **aucune** garde
  premium, ni dans le sheet ni chez son appelant (`calendar_screen._showAddEvent`) —
  donc rien à reprendre. Il prend un `selectedDate` : le guide devra passer
  **aujourd'hui**, sinon l'événement créé n'apparaît pas sur le dashboard d'arrivée
  (risque n°4 du plan). Dépendances : `TaskProvider` + `LanguageProvider`, niveau app.
- **P3c — Planning : FAIT** (11/08/2026).
  - Aucune garde premium à reprendre (vérifié au palier précédent). Le sheet s'ouvre
    directement.
  - `AddEventSheet(selectedDate: DateTime.now())` : `_selectedDate` alimente
    `dateStr`, donc l'événement est daté d'aujourd'hui et apparaît sur le dashboard
    d'arrivée. Le défaut du sheet était déjà `DateTime.now()`, mais on le passe
    explicitement pour que l'intention soit lisible. **Risque n°4 du plan traité.**
  - **Nuance assumée** : l'utilisateur peut changer la date dans le sheet. L'étape
    compte alors quand même comme faite (`hasEvent` = *un* événement, pas *un
    aujourd'hui*), et le dashboard d'arrivée ne le montrera pas. C'est le bon
    arbitrage : l'étape mesure « tu t'es servi du calendrier une fois », pas « tu as
    quelque chose aujourd'hui ». Harceler quelqu'un qui a légitimement calé un
    rendez-vous demain serait pire.
- **P3d — Temps d'écran : FAIT** (11/08/2026). Le palier à risque, et il a
  effectivement demandé des arbitrages.
  - **La permission est demandée en place, pas en naviguant.** `ScreenTimeSetupScreen`
    finit par un `context.go('/screen-time-manager')` : le pousser depuis le guide
    aurait éjecté l'utilisateur du guide sans retour possible. `_runBlockAppStep`
    appelle donc `requestScreenTimeAccess()` directement — la feuille Apple s'affiche
    sans quitter l'app.
  - **Trois issues, aucune impasse** : appareil non supporté → on l'explique et on
    laisse passer ; refus → on dit où l'accorder et l'étape **reste ouverte** ;
    accordé → `push('/screen-time?section=apps')`, qui déroule jusqu'à la section
    des applis bloquées.
  - `hasBlockedApp` vient de `FeatureRepository.getBlockedApps()`, relu au boot et
    après l'étape. En cas d'échec (hors ligne), on retombe sur `false` : redemander
    une action déjà faite est rattrapable, la cocher à tort ne l'est pas.
  - **Bug d'ordonnancement corrigé au passage** : `_boot()` partait d'`initState` et
    ne marchait que parce qu'un `await` laissait `didChangeDependencies` s'exécuter
    d'abord. Déplacé dans `didChangeDependencies`, avec un garde-fou.
  - ⚠️ **Dépendance sur P5** : si l'utilisateur refuse l'accès puis l'accorde plus
    tard, il n'a aujourd'hui aucun moyen de revenir dans le guide. Il faut un point
    d'entrée « reprendre le guide » — c'est P5, et ce n'est plus optionnel.
- **P4 — Arrivée : FAIT** (11/08/2026). `markArrived()` ne clôt le guide **que si**
  toutes les actions sont faites ou passées. Arriver sur le dashboard en laissant des
  étapes ouvertes le garde reprenable — quelqu'un qui va jeter un œil au dashboard ne
  renonce pas au reste.
- **P5 — Reprise : FAIT** (11/08/2026).
  - **Défaut corrigé, introduit par moi en P3a** : `/first-run` exigeait les modules
    via `state.extra`. Ouvert depuis ailleurs (le menu), l'ensemble était vide et le
    guide disait à un utilisateur entièrement configuré « Choisir une app ».
    `enabledModules` devient optionnel : à défaut, la page relit la configuration
    sauvegardée (`ControlCenterSetupStore` + `enabledModulesFromSlotIds`).
  - Point d'entrée : ligne **« Reprendre le guide »** dans le menu latéral, au-dessus
    de « Profile & Settings », affichée tant que `FirstRunController.shouldOfferResume()`
    est vrai. Volontairement statique et prefs-only : le menu doit pouvoir demander
    sans construire de controller ni lire toutes les données de l'utilisateur.
  - La reprise ne restaure rien : les « fait » sont **recalculés** depuis les données,
    donc une tâche créée entre-temps hors du guide apparaît cochée. Testé.
  - **La dépendance signalée en P3d est levée** : après un refus d'accès Temps
    d'écran, l'utilisateur a maintenant un chemin de retour.

## 6bis. REFONTE — le guide en encadré, pas en plein écran (11/08/2026)

Verdict de Timo sur P2-P5 : « c'est nul, à jeter ». Le défaut est de **présentation**,
pas de règles — le controller et ses 18 tests restent, c'est la couche visible qui
est fausse.

### Ce qui ne va pas

L'écran plein masque l'app. Or tout l'intérêt du modèle Stripe est **inverse** :
l'utilisateur voit le produit, garde le menu sous les yeux, et **fait les clics
lui-même**. Un écran qui prend toute la place transforme un accompagnement en tunnel.

### Le modèle à copier (Stripe, desktop)

1. Un **encadré compact** posé par-dessus le produit, jamais une page. Le reste de
   l'écran reste visible **et utilisable**.
2. Un **titre + une progression** (« 2 sur 4 ») et un **repli** : l'encadré se réduit
   à une pastille et se rouvre.
3. Une **liste de cases à cocher**. Chaque ligne : libellé, état (faite / en cours /
   à faire). **Un seul bouton d'action, sur l'étape en cours** — pas un bouton par
   ligne.
4. Cliquer une étape **ne fait pas l'action** : elle amène l'utilisateur au bon
   endroit et le laisse cliquer.
5. La progression se lit dans les données, pas dans le parcours (déjà le cas ici).

### Ce que Timo ajoute

6. **Des flèches** qui désignent l'élément réel à cliquer. C'est le narrateur qui
   accompagne, pas un tutoriel qui joue à la place.
7. Le **menu doit rester visible**.

### Conséquence d'architecture

Le guide cesse d'être une **route** (`/first-run`) pour devenir un **overlay** posé
au-dessus du shell de l'app. Il vit là où l'utilisateur travaille.

- `FirstRunOverlay` — encadré compact, repliable, ancré en bas (mobile) au-dessus de
  la barre de navigation. Ne masque jamais le menu ni le contenu principal.
- `FirstRunCoachMark` — flèche + halo pointant un widget réel, ciblé par `GlobalKey`.
  Réutilise la grammaire visuelle de `DemoSpotlight` (halo orange) déjà validée sur
  les démos.
- L'overlay s'insère dans `_AppShell` (`lib/core/router/app_router.dart`), pas dans
  une page. Il lit `FirstRunController` — **inchangé**.
- `FirstRunPage` et `FirstRunScreen` sont supprimés ; `first_run_step_card.dart` est
  réduit à une ligne de checklist compacte.

### Paliers

- **R1 — FAIT** (11/08/2026). `widgets/first_run_overlay.dart` + 6 tests. Encadré
  compact ancré en bas, repli en pastille, progression « 2 sur 4 », une ligne par
  étape, **un seul bouton d'action sur l'étape courante**. Un test mesure que le
  panneau fait moins de la moitié de l'écran, un autre qu'un tap sur une étape
  **navigue seulement** et ne crée rien.
- **R2 — FAIT** (11/08/2026). Le panneau est monté dans `_AppShell`, au-dessus du
  produit. Supprimés : `first_run_screen.dart`, `widgets/first_run_step_card.dart`,
  `test/first_run_screen_test.dart`, la route `/first-run`, et le `go('/first-run')`
  en sortie de setup — le guide n'est plus une destination, il est là quand
  l'utilisateur arrive.
  - **Simplification trouvée en chemin** : « Plus tard » n'existe plus. Le panneau se
    replie en pastille au lieu de disparaître, donc il n'y a plus rien à « reprendre ».
    L'entrée « Reprendre le guide » du menu latéral est retirée — elle pointait vers
    une route supprimée, et surtout elle ne servait plus à rien. Un guide qu'il faut
    aller rechercher est un guide que personne ne finit.
- **R3 — FAIT** (11/08/2026), sous une forme meilleure que la flèche prévue.
  Timo : « plutôt qu'un bouton raccourci (pas le but ici), plutôt les endroits
  concernés qui clignotent ».
  - `widgets/first_run_beacon.dart` : `FirstRunBeacon` entoure un **vrai** contrôle
    et le fait pulser tant que le guide le demande. Piloté par un
    `ValueNotifier<FirstRunStep?>` global (`firstRunTarget`) que le panneau publie
    après la frame.
  - **Les cinq cibles sont toutes sur l'accueil**, ce qui rend le câblage contenu :
    les quatre cartes d'app (`_cardWidget`, via `moduleId`) et la carte Dashboard.
  - Le panneau est **rétréci** (288 pt max) et son **bouton raccourci est supprimé**.
    Le panneau dit *quoi*, le contrôle qui clignote dit *où*, et l'utilisateur clique.
  - Les lignes ne sont plus cliquables : ce sont des états, pas des raccourcis.
  - **Grosse simplification qui en découle** : le guide n'ouvre plus aucun sheet.
    Tout `_runHabitStep` / `_runTaskStep` / `_runEventStep` / `_runBlockAppStep` est
    supprimé de `first_run_page.dart`, qui se réduit à : tenir le controller, relire
    les données, publier la cible.
    → disparaissent avec : la duplication de la garde premium des tâches, la gestion
    de la permission Temps d'écran dans le guide, et le risque « sheet ouvert hors de
    son écran ». Le savoir reste consigné plus haut dans ce document.
- **R4 — FAIT** (11/08/2026). L'étape `addApp` pointe le **rond profil** de la barre
  de raccourcis, qui ouvre le menu où l'on ajoute une app. Rayon 22 sur un cercle de
  44 pt pour que le halo se pose en anneau et pas en carré.
  - Garde-fou ajouté dans `first_run_controller_test.dart` : un test vérifie que
    **toute étape a une balise**. Ajouter une étape sans lui donner de cible casse
    le test au lieu de livrer une ligne de checklist qui ne désigne rien.

### Ce qui est conservé tel quel

`first_run_controller.dart`, `first_run_models.dart`, `first_run_probe.dart` et leurs
18 tests. Les règles étaient bonnes : ce sont elles qui garantissent qu'une étape
déjà faite apparaît cochée et qu'un « passé » ne se perd pas.

## 7. Reste à faire

- **Vérification sur device de bout en bout** — c'est ce qui manque, et aucun test ne
  peut le remplacer : les quatre sheets réels, la feuille d'autorisation Apple, la
  navigation, et le dashboard d'arrivée effectivement rempli.
- Le guide n'a **pas** de tests d'intégration sur le câblage (sheets, réseau,
  navigation). Les règles, elles, sont couvertes : 18 tests sur le controller,
  7 sur l'écran.

## 5. Découpage en paliers vérifiables

Un palier = quelque chose de montrable, `flutter analyze` + `flutter test` verts.

- **P1** — `first_run_controller` + modèles + tests unitaires des prédicats et du
  filtrage par modules choisis. Aucun écran. *C'est le palier qui garantit que la
  logique est juste avant qu'on dessine quoi que ce soit.*
- **P2** — la checklist (écran + cartes d'étape + narrateur), branchée sur un
  controller stubé. Montrable.
- **P3** — câblage réel étape par étape, une à la fois : Habitude → To-Do →
  Planning → Temps d'écran. Chacune validée avant la suivante (règle habituelle).
- **P4** — l'arrivée : dashboard rempli + le guide se marque terminé.
- **P5** — reprise : quitter en cours et revenir, étapes déjà satisfaites cochées.

---

## 6. Décisions tranchées (11/08/2026)

1. **Checklist sautable**, pas un tunnel. On voit les étapes, on choisit l'ordre, on
   peut partir et revenir. Chaque étape est sautable mais reste listée.
2. **Le guide finit sur le dashboard rempli.** La dernière étape ouvre `/dashboard`,
   qui contient alors la tâche, l'habitude et l'événement que l'utilisateur vient de
   créer. L'arrivée est le produit rempli, pas un écran de félicitations.
3. **Un seul item par étape** (une habitude, une tâche, un événement, une app). Le
   but est le premier pas, pas de remplir l'app.
4. **Si aucun module n'est activé**, le guide commence par une étape
   « ajouter une app » qui renvoie au picker, puis recalcule ses étapes.
