# L26 — Les pièges choisis dans la config sont bloqués 15 min par jour dès le compte créé

Modèle : **Haiku** · Après L25 · Retour de Timo du 20/11/2026 (décision **D16**).

> « Le fait de choisir déjà dans la config les apps qui gênent donne l'occasion de
> demander le temps d'écran direct. Et quand l'utilisateur a créé son compte, les
> apps sélectionnées sont bloquées à 15 min chacune. »

**D16 remplace D6 pour l'onboarding** : l'autorisation Temps d'écran (iOS) / la
protection (Android) est demandée pendant la config, juste après l'étape des pièges.
Hors onboarding, D6 reste : aucune carte ni tuile qui invite à autoriser.

## Règle D11

Aucun test, aucune capture, aucun build. `flutter analyze` : 0 erreur, aucun nouveau
warning (15 `duplicate_import` préexistants). **Ne contourne jamais le hook git**
(guillemets typographiques interdits dans les `.dart`). `flutter analyze` ne compile
ni le Swift ni le Kotlin : relis ligne à ligne tout fichier natif modifié ;
l'orchestrateur compile ensuite.

## Le parcours

Parcours de base : `intro → goal → traps → access → themePicker → reveal`.

### Étape `access` (nouvelle, seulement si au moins un piège est choisi)

Si aucun piège n'est choisi (« Passer »), l'étape est sautée.

- Narrateur, FR : « Pour bloquer {apps}, WakeApp a besoin de l'accès Temps
  d'écran. » (Android : « …a besoin de la protection. ») · EN équivalent. `{apps}` =
  noms des pièges joints (« TikTok et Instagram », « TikTok, Instagram et YouTube »).
- Deux boutons : « Autoriser » (principal) et « Plus tard ».
- **iOS** :
  1. « Autoriser » déclenche la demande d'autorisation Apple (le chemin existant de
     `ScreenTimeSetupController` / `ScreenTimeService`, ne le duplique pas).
  2. Accordée : le sélecteur d'Apple s'ouvre (`openFamilyActivityPickerWithMetadata`).
     Apple ne permet pas de pré-cocher des apps : une ligne du narrateur juste avant
     dit « Coche {apps} dans la liste. ». Si le sélecteur natif accepte un texte
     d'en-tête (`FamilyActivityPicker(headerText:footerText:selection:)`, iOS 16+),
     passe-lui ce texte depuis le Dart (modification Swift minimale dans
     `presentFamilyActivityPicker`, à relire ligne à ligne).
  3. La sélection (payloads + identifiants) est gardée comme **blocages en attente**
     (voir Persistance). Réaction du narrateur : « {n} apps bloquées 15 min par jour.
     Le compteur démarre dès ton compte créé. » (n = nombre d'éléments choisis).
  4. Refus, annulation du sélecteur ou sélection vide : on continue sans rien bloquer,
     ligne « Pas de souci, tu pourras le faire depuis l'accueil. »
- **Android** :
  1. « Autoriser » ouvre l'écran d'explication existant (`/setup`, L20). Le routeur
     le refuse aujourd'hui sans compte (cause de la boucle corrigée par L18) :
     autorise `origin=onboarding` avant compte dans `app_router.dart`, sans rouvrir la
     boucle (le retour de `/setup` revient à la config, jamais à `/welcome`).
  2. Puis l'accès à l'utilisation (indispensable aux limites), avec la phrase
     d'explication existante (`l20_usage_reason`) avant d'ouvrir les Paramètres.
  3. Les blocages en attente sont les paquets **installés** des pièges
     (`OnboardingTraps.androidPackagesFor`, filtrés sur les apps lançables) ; même
     réaction du narrateur.
  4. Refus ou abandon : on continue, même ligne qu'iOS.

### Aperçu

Pendant `access` l'aperçu reste visible (comme `traps`). Une fois les blocages en
attente connus, la carte de blocage de l'aperçu montre les pièges avec « 15 min »
au lieu de « À bloquer » (état de `ScreenTimeBlockCard`, sans compteur trompeur :
rien n'est encore appliqué sur l'appareil).

## Création du compte : les limites s'appliquent

À la première arrivée sur l'accueil avec un compte (dans `HomeLandingDuties` ou un
service dédié appelé une fois, après l'adoption des clés invité) :
- si des blocages en attente existent **et** que le compte n'a encore aucune app
  bloquée : créer une ligne par élément (`createBlockedAppRecord` + liaison locale
  comme le fait `_addBlockedApp` / `_openAndroidBlockedAppsEditor`), avec
  `setBlockedAppTime(id, 15)`, puis synchroniser le natif (le chemin existant du
  coordinateur classique, avec le vrai réglage du filtre adulte : L23) ;
- vider les blocages en attente, une seule fois (idempotent, rejouable sans doublon) ;
- **factorise** avec l'éditeur : la création « une app bloquée + sa liaison + sa
  limite » existe déjà dans `screen_time_screen.dart` ; extrais-la dans un service
  partagé plutôt que de la recopier ;
- ne jamais bloquer l'arrivée sur l'accueil : toute erreur est journalisée ;
- vérifie que la checklist d'entrée (`first_run`) compte « Bloquer une app » comme
  fait quand ces blocages sont créés (elle lit sans doute le nombre d'apps
  bloquées : vérifie, ne duplique pas).

Le compte existe déjà (connexion au lieu d'inscription) et a déjà des apps bloquées :
on ne touche à rien, on vide simplement l'attente.

## Persistance

Dans `ControlCenterSetupStore` : une clé versionnée pour les blocages en attente
(liste de { plateforme, payload ou paquet, nom }), ajoutée à `scopedKeys` pour passer
de l'invité au compte. Une seule API de lecture/écriture.

## Avant tout

Travaille dans `/Users/timo/ceo_os-lots` (branche `lot/L26-pieges-15min` déjà créée
depuis `refonte/3-plans`, ne la recrée pas) ; `flutter pub get`. Lis ce brief, le PLAN
(D6, D15, D16, avancement L18 à L25), puis en entier
`control_center_setup_screen.dart`, `control_center_setup_view_model.dart`,
`control_center_setup_models.dart`, `control_center_setup_store.dart`,
`widgets/traps_step.dart`, `widgets/your_app_preview.dart`, `onboarding_traps.dart`,
`lib/features/screen_time_setup/screen_time_setup_controller.dart`,
`lib/core/services/screen_time_service.dart`, les fonctions d'ajout d'apps de
`lib/features/legacy/screen_time_screen.dart`, `lib/features/home/home_landing_duties.dart`,
`lib/core/router/app_router.dart`, `lib/features/setup/`. Charge le skill
`clean-build-flutter`.

## Possède

`lib/features/control_center_setup/`, `lib/features/screen_time_manager/screen_time_hub.dart`
(état « 15 min » de la carte), un nouveau service partagé de blocage (par ex.
`lib/core/services/blocked_apps_service.dart`), `lib/features/legacy/screen_time_screen.dart`
(seulement pour utiliser ce service), `lib/features/home/home_landing_duties.dart`,
`lib/core/router/app_router.dart` (origine `onboarding`), `lib/features/setup/`,
`ios/Runner/AppDelegate.swift` (texte d'en-tête du sélecteur seulement), un bloc
`// >>> L26` dans `language_overrides.dart` (en ET fr). **Ne touche pas** au paywall
ni à l'accueil de base (lots L27, L28 en parallèle).

## Fin

`flutter analyze` propre ; commits en français sur `lot/L26-pieges-15min`, terminés par
`Co-Authored-By: Claude Haiku 5.5 <noreply@anthropic.com>` ; pas de push ; arbre
propre. Rapport : commits, parcours final (lignes FR/EN), ce qui est fait sur iOS et
sur Android, le service factorisé, la persistance, sortie d'analyze, ce qui n'a pas pu
être vérifié sans appareil.
