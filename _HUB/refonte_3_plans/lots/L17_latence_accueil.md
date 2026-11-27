# L17 — Accueil de base : Temps d'écran affiché sans attente

Modèle : **Haiku** · Après L12c · Retour de Timo du 16/10/2026 (iPhone) : « pour
l'affichage du temps d'écran d'aujourd'hui et average 7d, il y a de la latence, il
faut trouver pourquoi, et corriger ».

## Règle D11

Aucun test : n'en écris pas, n'en lance pas, pas de capture ni de build (ni
simulateur, ni appareil, ni `xcodebuild`). Seule vérification : `flutter analyze`
(0 erreur, aucun nouveau warning). Le Swift n'est pas compilé par l'analyse : écris-le
avec un soin particulier, en reprenant uniquement des API déjà utilisées dans les
mêmes fichiers. Le coordinateur le relit ligne à ligne.

## Diagnostic (lu dans le code par le coordinateur)

Le résumé Aujourd'hui / Moy. 7 j est le `DeviceActivityReport` d'Apple, rendu par
l'extension `ios/ScreenTimeReport` et hébergé par `PrivateScreenTimeSummary`
(`lib/components/private_screen_time_summary.dart`, vue native
`PrivateScreenTimeSummaryView` dans `ios/Runner/AppDelegate.swift` ≈ l. 1941-2080).
Quatre causes s'additionnent :

1. **Le hub attend le réseau avant d'afficher quoi que ce soit.** `ScreenTimeHub`
   (`lib/features/screen_time_manager/screen_time_hub.dart`) montre un indicateur
   tant que `_source.load()` n'a pas répondu. `RepositoryScreenTimeHubSource.load()`
   (`screen_time_hub_source.dart`) fait trois choses à la suite :
   - attend `refreshLeaderboardForMe()` (recalcul serveur) ;
   - puis cinq lectures ;
   - puis `syncNativeState`.

   Sur iPhone, le résumé n'a besoin d'aucune de ces données. La vue native n'est
   pourtant créée qu'après, et l'extension d'Apple ne commence son calcul qu'à ce
   moment-là.
2. **L'autorisation est relue à froid.** Le résumé n'est inclus que si
   `ScreenTimeSetupController.isAuthorized` est vrai. Au lancement,
   `AuthorizationCenter.shared.authorizationStatus` peut répondre « non déterminé »
   un court instant avant de passer à « accordé ». Le résumé apparaît alors plus
   tard et l'écran saute. La vue SwiftUI teste aussi ce statut une seule fois, sans
   l'observer.
3. **L'extension rend dans un autre processus.** La vue reste transparente jusqu'à
   son premier rendu : il n'y a rien à cet endroit pendant ce temps, pas même le
   cadre des tuiles.
4. **Coûts inutiles côté extension.** Aujourd'hui est filtré en segments `.hourly`
   (jusqu'à 24 segments à sommer) alors qu'un segment `.daily` donne le même total.

Constats voisins, à corriger dans le même lot puisque ce sont les mêmes fichiers :
- les textes natifs sont en anglais (« TODAY », « 7D AVG », « private on-device »,
  « last 7 days », « grant access ») et la durée s'écrit « 2h 14m » même en
  français ;
- la moyenne 7 jours divise toujours par 7. Elle est donc sous-estimée tant qu'il y
  a moins de 7 jours de données (les données ne comptent qu'à partir de
  l'autorisation). La tuile de repli Flutter (`averageDailyMinutes`) divise, elle,
  par le nombre de jours qui ont des données : aligne le natif sur cette règle.

## À faire

1. **Plus d'attente réseau pour afficher l'accueil.**
   - `ScreenTimeHub` s'affiche tout de suite : carte Bloquer, résumé, rang.
   - Les valeurs qui viennent du réseau (nombre de cibles protégées, nom du rang)
     prennent la dernière valeur connue, gardée en local (SharedPreferences, une clé
     par compte). Sans valeur connue, un tiret « — ».
   - Le résultat frais remplace ensuite ces valeurs, sans décaler la mise en page.
   - Plus d'indicateur de chargement plein écran dans la disposition `oneScreen`.
     Vérifie aussi la disposition `scrolling` (God) : même règle.
2. **Source plus rapide.**
   - Dans `load()`, `refreshLeaderboardForMe()` ne bloque plus les lectures : lance
     tout en parallèle.
   - Si le recalcul du classement peut changer le rang, relis le rang une fois
     après le recalcul et mets à jour l'affichage.
   - `syncNativeState` part après l'affichage. Ses erreurs sont journalisées, comme
     aujourd'hui.
   - Garde une seule source de vérité : pas de second chemin de chargement.
3. **Autorisation sans saut.**
   - Le contrôleur garde en local le dernier statut « accordé » connu. Sur iPhone,
     l'emplacement du résumé est réservé dès le lancement si ce dernier statut
     était accordé.
   - Il n'est retiré que si une lecture fraîche dit clairement « refusé ».
     « Non déterminé » au lancement ne retire rien : relis une fois peu après.
   - Côté SwiftUI, `PrivateScreenTimeSummaryView` **observe** le statut
     d'autorisation au lieu de le lire une seule fois.
   - D6 tient toujours : aucune invitation à autoriser. Si l'accès n'a jamais été
     accordé, le résumé reste absent, comme aujourd'hui.
4. **Cadre immédiat.**
   - Sous la vue native transparente, Flutter dessine les deux tuiles à l'identique
     des tuiles natives : même rayon, mêmes couleurs de thème, mêmes libellés, valeur
     « — ».
   - Le cadre est là tout de suite. L'extension recouvre ces tuiles en rendant ses
     chiffres.
   - Sur les autres plateformes, rien ne change (tuiles de repli).
5. **Extension.**
   - Aujourd'hui en segment `.daily`.
   - Moyenne 7 j = total ÷ nombre de jours qui ont de l'activité (au moins 1).
   - Libellés et durées dans la langue de l'app : « Aujourd'hui », « Moy. 7 j »,
     « Privé, sur l'appareil », « 7 derniers jours », et « 2 h 14 » en français ;
     l'anglais garde les libellés actuels et « 2h 14m ».
   - La langue arrive à l'extension par l'App Group, comme les couleurs du thème
     (`syncScreenTimeTheme`, clés `screen_time_theme_*` dans `AppDelegate.swift` et
     `ScreenTimeMetricView.swift`).
   - La vue native est recréée quand la langue change, comme elle l'est déjà quand
     le thème change (clé de `PrivateScreenTimeSummary`).

## Avant tout

Mise en place (PLAN §4.6) dans `~/ceo_os-lots` : arbre propre, puis
`git checkout -b lot/L17-latence-accueil refonte/3-plans`. `flutter pub get`.

Lis :
- ce brief et le PLAN (§4.5, §6, D6, D9) ;
- en entier : `screen_time_hub.dart`, `screen_time_hub_source.dart`,
  `private_screen_time_summary.dart`, `screen_time_setup_controller.dart`,
  `ios/ScreenTimeReport/*.swift` ;
- dans `ios/Runner/AppDelegate.swift`, la partie résumé et le traitement de
  `syncScreenTimeTheme`.

Charge le skill `clean-build-flutter`.

## Possède

- `lib/features/screen_time_manager/screen_time_hub.dart` et
  `screen_time_hub_source.dart` ;
- `lib/components/private_screen_time_summary.dart` ;
- `lib/features/screen_time_setup/screen_time_setup_controller.dart` ;
- `lib/core/services/screen_time_service.dart` (pont de langue seulement) ;
- `lib/core/providers/language_provider.dart` (appel du pont quand la langue change,
  seulement) ;
- `ios/Runner/AppDelegate.swift` (résumé et pont de langue seulement) ;
- `ios/ScreenTimeReport/*.swift` ;
- un bloc `// >>> L17` … `// <<< L17` dans `language_overrides.dart`, juste après le
  dernier bloc de lot, en `'en'` ET `'fr'` (jamais en fin de fichier).

## Fin

`flutter analyze` propre ; commit en français sur `lot/L17-latence-accueil` ; pas de
push ; arbre propre.

Rapport :
- le commit ;
- pour chacune des 4 causes : ce qui a changé, fichier et lignes ;
- ce qui reste hors de notre main (le temps de calcul de l'extension d'Apple) ;
- le diff Swift complet, recopié dans le rapport ;
- la sortie d'analyze.
