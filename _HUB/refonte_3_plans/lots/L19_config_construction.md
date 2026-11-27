# L19 — La config : l'utilisateur construit son app

Modèle : **Haiku** · Après L18 · Retour de Timo du 01/11/2026 (décision D15).

## Règle D11

Aucun test : n'en écris pas, n'en lance pas, pas de capture ni de build. Seule
vérification : `flutter analyze` (0 erreur, aucun nouveau warning).

## Ce que veut Timo

> « Dans la config maintenant c'est trop un tuto et pas l'utilisateur qui construit
> son app. Il faut lui donner l'impression qu'il construit son app pour lui. »
> « Ce qui dérange c'est le monologue qui présente le menu et Blackout. »

Proposition validée, **sauf l'étape « Ton Blackout »** (« oui vas y sauf 3 ») : on ne
demande ni moment ni durée de Blackout. Le paywall d'onboarding ne bouge pas (il
s'ouvre à la première arrivée sur l'accueil, une fois par compte).

## Le principe

Plus rien à regarder, seulement des choses à décider. Chaque choix atterrit tout de
suite dans un **aperçu de son app**, qui se monte sous ses yeux. Le narrateur réagit
à ses choix en une ligne courte ; il n'explique plus l'app.

Parcours de base visé :
`intro → goal → traps → themePicker → reveal → fin` (`_finish()` inchangé :
invité → `/signup`, connecté → accueil).

Le parcours God (`modulePicker → … → dashboardWidgets`) n'est **pas** touché.

## 1. L'intro (on garde la conversation)

`widgets/onboarding_intro_step.dart` garde son script (lignes d'ouverture, prénom,
heures par jour, petit calcul) **sauf les deux derniers temps** : `welcome_transition`
(« Assez parlé, on commence. ») et `l12_intro_last` (« Celui qui compte : le temps
d'écran. Regarde. ») avec le bouton `l12_intro_next` (« Montre-moi »). À la place,
une seule ligne puis un bouton :
- FR : « Assez parlé. On construit ton app, {prénom}. » (sans prénom : « Assez
  parlé. On construit ton app. ») · bouton « C'est parti »
- EN : "Enough talking. Let's build your app, {name}." (sans prénom : "Enough
  talking. Let's build your app.") · bouton "Let's go"

Le prénom et les heures ne servent aujourd'hui qu'à l'intro. Ils remontent
maintenant au view model (une seule source de vérité, dans l'état du parcours) :
les étapes suivantes et l'aperçu les lisent.

## 2. L'aperçu « ton app » (nouveau `widgets/your_app_preview.dart`)

- **Réplique fidèle de l'accueil de base réel** (`lib/features/base_home/base_home_screen.dart`
  et la disposition compacte de `lib/features/screen_time_manager/screen_time_hub.dart` :
  carte « Bloquer apps et sites », résumé, Blackout en bas). Mêmes règles que les
  démos (`HANDOFF_onboarding_narrator.md`) : canevas de 390 pt mis à l'échelle par
  `FittedBox` (comme `DemoStage` dans `module_demos.dart`), tailles, marges, rayons
  et couleurs recopiés de l'écran réel. Couleurs lues en direct sur le thème courant
  (`ThemeProvider` / `AppColors`) : changer de thème recolore l'aperçu instantanément.
- **En construction** : au départ les emplacements sont vides (contour discret en
  pointillé, aucun texte « à venir »). Chaque élément se pose quand l'utilisateur le
  décide :
  - à l'étape goal : l'en-tête prend son prénom, le résumé prend son objectif ;
  - à l'étape traps : chaque app touchée **vole** jusque dans la carte de blocage
    (réutilise `widgets/fly_to_slot_overlay.dart`), la retirer l'enlève ;
  - à l'entrée de l'étape thème : la carte Blackout se pose, avec une micro-animation
    d'environ 2 s (la carte s'assombrit puis revient), **sans ligne du narrateur**.
- Visible en haut de la zone d'étape de goal jusqu'à reveal, **toujours au même
  endroit** (il ne saute pas d'une étape à l'autre). Il doit tenir sans faire défiler
  l'écran sur un iPhone SE (667 pt de haut) comme sur une tablette Android
  1200×1920 (l'appareil de test de Timo).
- Rien de ce qui n'existe pas sur l'accueil réel n'apparaît dans l'aperçu.
  L'accueil réel gagne exactement un élément : l'objectif (§7).

## 3. Étape `goal`

- Narrateur : FR « Tu passes {h} par jour dessus. Tu veux en récupérer combien ? »
  · EN "You spend {h} a day on it. How much do you want back?"
- Trois choix : 30 min, 1 h, 2 h — seulement ceux strictement inférieurs au temps
  déclaré ; s'il n'en reste aucun, proposer 15 min seul.
- Au choix : la réponse s'affiche comme une bulle de l'utilisateur (`fromUser`),
  puis une ligne de réaction : FR « {x} par jour, c'est {n} jours entiers récupérés
  par an. » · EN "{x} a day is {n} full days back every year." Même journée éveillée
  de 16 h que l'intro : déplace la constante dans un endroit partagé, ne la recopie
  pas.
- Aperçu : l'en-tête affiche le prénom, le résumé « Objectif : {temps déclaré − x}
  par jour », formaté comme les autres durées de l'app.
- On retient l'objectif quotidien en minutes (temps déclaré − x).

## 4. Étape `traps`

- Narrateur : FR « Qu'est-ce qui te vole ce temps ? » · EN "What steals that time?"
- Grille de 8 apps : TikTok, Instagram, YouTube, Snapchat, X, Reddit, Netflix,
  Facebook. Chacune en carré arrondi aux couleurs de la marque, avec son initiale ou
  un glyphe, et son nom dessous. **Aucun logo en asset, aucune nouvelle dépendance.**
- Sélection multiple. Chaque sélection vole jusque dans la carte de blocage de
  l'aperçu. À la toute première seulement, une ligne : FR « {App}, noté. » · EN
  "{App}, noted."
- Bouton : « Continuer » dès qu'une app est choisie, « Passer » sinon.
- Catalogue dans un seul fichier (`control_center_setup/onboarding_traps.dart`) :
  identifiant, nom, couleur, paquets Android — `tiktok` →
  `com.zhiliaoapp.musically`, `com.ss.android.ugc.trill` ; `instagram` →
  `com.instagram.android` ; `youtube` → `com.google.android.youtube` ; `snapchat` →
  `com.snapchat.android` ; `x` → `com.twitter.android` ; `reddit` →
  `com.reddit.frontpage` ; `netflix` → `com.netflix.mediaclient` ; `facebook` →
  `com.facebook.katana`.

## 5. Étape thème

`widgets/theme_picker_screen.dart` reste l'écran du choix, mais sous l'aperçu :
l'aperçu en haut, la liste des thèmes défile dessous. Ligne du narrateur inchangée.
Les thèmes Pro restent verrouillés comme aujourd'hui.

## 6. Étape `reveal`

- Narrateur : FR « Voilà ton app, {prénom}. » (sans prénom : « Voilà ton app. »)
  · EN "Here's your app, {name}." / "Here's your app."
- L'aperçu grandit (animé) jusqu'à occuper la zone d'étape. Un seul bouton : FR « La
  garder » · EN "Keep it" → `_finish()`.

## 7. Après l'onboarding : les choix servent

- **Objectif sur l'accueil réel** : dans `ScreenTimeSummary`
  (`screen_time_hub.dart`), quand un objectif existe, une légende « Objectif : 3 h »
  (EN "Goal: 3h"). Sur iPhone le résumé est le rapport natif d'Apple dans un cadre
  Flutter : la légende va dans le cadre Flutter, sous la vue native.
- **Pièges dans l'écran de blocage** (`lib/features/legacy/screen_time_screen.dart`) :
  tant qu'aucune app n'est bloquée, une ligne dans la section des apps bloquées :
  FR « Tes pièges : TikTok, Instagram. » · EN "Your traps: TikTok, Instagram."
  Sur Android, `_openAndroidBlockedAppsEditor` passe les paquets des pièges en
  `initialSelectedPackages` quand aucune app n'est encore bloquée (seules les apps
  installées s'affichent de toute façon).

## Persistance

Dans `ControlCenterSetupStore`, deux nouvelles clés versionnées :
`onboarding.daily_target_minutes.v1` (int) et `onboarding.traps.v1` (liste
d'identifiants), ajoutées à `scopedKeys` pour passer de l'invité au compte à
l'inscription. Une seule API de lecture, utilisée par l'accueil et l'écran de
blocage : aucune chaîne de clé recopiée ailleurs. Local seulement dans cette
version, comme le reste des choix de l'onboarding invité (à dire dans le rapport).

## À supprimer (règle « remplacé = parti »)

- `SetupStep.screenTimeDemo` et `SetupStep.blackoutDemo` (ajout de `goal`, `traps`,
  `reveal`). Une étape enregistrée qui n'existe plus redonne déjà l'intro
  (`_stepFromName` → null) : rien à ajouter.
- `widgets/demo_intro_step.dart`, `ScreenTimeDemo`, `BlackoutDemo` et leurs widgets
  privés **s'ils n'ont plus aucun appelant** (vérifie le parcours God et
  `module_info_sheet.dart` avant). Les clés de texte devenues mortes
  (`l12_screen_time_line`, `l12c_blackout_line`, `l12_intro_last`,
  `l12_intro_next`…) partent aussi, en EN et en FR.

## Le ton

Tutoiement. Lignes courtes. Jamais « control center ». Jamais la figure
« Ce n'est pas X, c'est Y » (ni « Pas parce que X — parce que Y ») : Timo l'a
interdite. Affirmer directement.

## Avant tout

Mise en place (PLAN §4.6) dans `~/ceo_os-lots` : arbre propre, puis
`git checkout -b lot/L19-config-construction refonte/3-plans`, puis `flutter pub get`.
Lis ce brief, `HANDOFF_onboarding_narrator.md`, le PLAN (§3 D14 et D15, §4.5, §6),
puis en entier `control_center_setup_screen.dart`, `control_center_setup_view_model.dart`,
`control_center_setup_models.dart`, `control_center_setup_store.dart`,
`widgets/onboarding_intro_step.dart`, `widgets/theme_picker_screen.dart`,
`widgets/fly_to_slot_overlay.dart`, `DemoStage` dans `module_demos.dart`,
`base_home_screen.dart` et `screen_time_hub.dart`. Charge le skill
`clean-build-flutter`.

## Possède

`lib/features/control_center_setup/` (modèles, view model, écran, store, nouveau
`onboarding_traps.dart`, `widgets/onboarding_intro_step.dart`,
`widgets/theme_picker_screen.dart`, nouveaux `widgets/your_app_preview.dart`,
`widgets/goal_step.dart`, `widgets/traps_step.dart`, `widgets/reveal_step.dart`,
suppressions dans `module_demos.dart` et `demo_intro_step.dart`),
`lib/features/screen_time_manager/screen_time_hub.dart` (légende d'objectif),
`lib/features/legacy/screen_time_screen.dart` (ligne des pièges, présélection
Android), un bloc `// >>> L19` … `// <<< L19` dans `language_overrides.dart`
(en ET fr) et la suppression des clés mortes.

## Fin

`flutter analyze` propre (0 erreur, aucun nouveau warning) ; commit(s) en français
sur `lot/L19-config-construction` ; pas de push ; arbre propre. Rapport : commits,
parcours final étape par étape avec les lignes du narrateur FR et EN, ce que
l'aperçu recopie de l'accueil réel (tailles, couleurs), comment il tient sur iPhone
SE et sur tablette, ce qui a été supprimé, sortie d'analyze.
