# L21 — Android : tout ce qu'on choisit se bloque, comme sur iPhone

Modèle : **Haiku** · Après L20 · Demande de Timo du 01/11/2026 (« apps se bloquent
bien […] exactement comme Apple »).

Référence obligatoire : `_HUB/refonte_3_plans/AUDIT_ANDROID_2026-11-01.md`, écarts
**B1, B5, D1, D2, D3**. L20 est fusionné : lis son entrée dans le PLAN (avancement)
avant de commencer, en particulier `SystemPackages.kt` et son receveur, que tu
réutilises.

## Règle D11, et ce qu'elle ne couvre pas

Aucun test, aucune capture, aucun build (disque presque plein). `flutter analyze`
(0 erreur, aucun nouveau warning). **`flutter analyze` ne compile pas le Kotlin** :
relis chaque fichier Kotlin modifié ligne à ligne (imports, nullabilité, API
protégées par `Build.VERSION.SDK_INT`, `minSdk = 26`). L'orchestrateur construit
l'APK après relecture ; une erreur Kotlin fait échouer le lot.

## 1. Toutes les apps se choisissent, et les catégories aussi (B1)

- `listLaunchableApps` (`K/MainActivity.kt`) : garder **toute app qui a une activité
  de lancement**, préinstallée ou non (YouTube, Chrome, Gmail, Play Store, apps
  Samsung…). Seules exclusions : WakeApp, les lanceurs, les Paramètres
  (`com.android.settings`) et le composeur par défaut (comme le Téléphone sur iPhone).
  Lis les rôles dans `SystemPackages`, pas de liste en dur en double.
- **Catégories**, comme le sélecteur d'Apple : `ApplicationInfo.category` (API 26)
  donne la catégorie de chaque app. Correspondance avec les catégories existantes
  de `AppSelectionSheet` (clés `l16_category_*`) : `CATEGORY_SOCIAL` → réseaux
  sociaux, `CATEGORY_GAME` (et `FLAG_IS_GAME`) → jeux, `CATEGORY_VIDEO` → vidéo,
  `CATEGORY_NEWS` → actualités, `CATEGORY_AUDIO` → audio, etc. ; ajoute les clés qui
  manquent. Ouvre les catégories dans l'éditeur Android
  (`LIB/features/legacy/screen_time_screen.dart`, `_openAndroidBlockedAppsEditor`,
  aujourd'hui `allowCategories: false`).
- Une catégorie choisie est **dynamique**, comme sur iPhone : elle est envoyée au
  natif comme une entrée de catégorie (par exemple `category:social`), et le moteur
  bloque toute app de cette catégorie, **y compris une app installée plus tard**.
  La catégorie de chaque paquet est gardée en cache et invalidée par le receveur de
  `SystemPackages` (changement de paquets). Les essentiels du Blackout et les
  exclusions ci-dessus ne sont jamais bloqués par une catégorie.
- Côté Dart, la catégorie bloquée s'affiche dans la liste des apps bloquées avec son
  nom (« Réseaux sociaux », etc.), se retire comme une app, et accepte une limite
  quotidienne comme une app.

## 2. Les limites des sites s'appliquent (D1)

`LIB/core/services/classic_blocking_coordinator.dart` envoie apps et sites dans une
seule liste ; `K/ClassicDailyLimitTracker.kt` écrit tout sous `package_limits` ; le
moteur lit les sites sous `website_limits`. Lis le contenu réel de chaque entrée
envoyée par le Dart, puis range chaque entrée sous la bonne clé selon son type (app,
site, catégorie). Vérifie que le temps passé sur un site est bien compté par le code
existant (`refreshDailyLimitState`, domaine du navigateur au premier plan) et que le
site est bloqué une fois la limite atteinte.

## 3. Le bloqueur porno bloque (D2)

L'interrupteur existe (`screen_time_screen.dart`) et le Dart envoie le réglage, mais
`K/MainActivity.kt` l'ignore et `K/BrowserBlockCoordinator.kt` écarte le marqueur.
- Garder le réglage côté natif.
- Quand il est actif, bloquer dans les navigateurs tout domaine adulte : une **liste
  embarquée** (fichier dans `android/app/src/main/assets/`, au moins 300 des
  principaux domaines adultes, un par ligne), qui couvre aussi leurs sous-domaines.
  Aucun téléchargement au lancement, aucune nouvelle dépendance. Pas de recherche de
  mots dans les adresses (faux positifs) en dehors de quelques termes sans ambiguïté
  (`porn`, `xxx`, `xvideos`, `xnxx`, `xhamster`).
- Chargée une fois, gardée en mémoire.

## 4. Les limites des apps comptent en direct, et préviennent (B5)

- Compter le temps du jour à partir des **événements d'utilisation**
  (`UsageStatsManager.queryEvents` depuis minuit local : `ACTIVITY_RESUMED` /
  `ACTIVITY_PAUSED`, ou `MOVE_TO_FOREGROUND` / `MOVE_TO_BACKGROUND` selon l'API), **en
  comptant la séance en cours jusqu'à maintenant**. `totalTimeInForeground` par
  tranche journalière n'est plus utilisé.
- Ne recalculer que pour l'app au premier plan, au plus toutes les 15 s ; garder les
  totaux des autres en mémoire. Remise à zéro au changement de jour.
- Une app ou une catégorie qui atteint sa limite est bloquée tout de suite, même au
  milieu d'une séance.
- Notifications natives, une fois par app et par jour : « Plus que 5 min sur {app}. »
  et « Limite atteinte sur {app}. » (EN : "5 min left on {app}." / "Limit reached on
  {app}."), sur le canal `blocking` créé par L20.
- **Langue** : le Dart appelle déjà `syncScreenTimeLanguage` (utilisé par iOS) ;
  implémente-le côté Android (stocke la langue de l'app) et choisis le texte des
  notifications selon cette langue, pas selon celle de l'appareil.
- Si l'accès à l'utilisation est retiré alors qu'une limite existe : plus de calcul
  silencieux à zéro ; l'éditeur l'indique à la prochaine ouverture et propose de le
  réactiver (avec l'explication existante de L20).

## 5. Les sites sont détectés dans tous les navigateurs courants (D3)

Dans `K/ForegroundAppDetector.kt` :
- Ajouter les navigateurs absents : Vivaldi (`com.vivaldi.browser`), Chrome
  Bêta/Dev/Canary (`com.chrome.beta`, `com.chrome.dev`, `com.chrome.canary`), Firefox
  Bêta/Nightly (`org.mozilla.firefox_beta`, `org.mozilla.fenix`), Tor
  (`org.torproject.torbrowser`), Opera GX (`com.opera.gx`), Yandex
  (`com.yandex.browser`), Ecosia (`com.ecosia.android`).
- Trouver la barre d'adresse par son **identifiant de vue** quand le navigateur en a
  un connu, et accepter une barre **en bas de l'écran** : plus d'exigence de
  position en haut.
- Pendant un Blackout, rien ne change : tout le web reste coupé.

## Avant tout

Mise en place dans `~/ceo_os-lots` : `git status` propre, puis
`git checkout -b lot/L21-android-ce-qui-se-bloque refonte/3-plans`, puis
`flutter pub get`. Lis ce brief, l'audit, l'entrée L20 du PLAN, puis en entier les
fichiers Kotlin de `K/`, et côté Dart `classic_blocking_coordinator.dart`,
`screen_time_service.dart`, `LIB/features/screen_time_manager/widgets/app_selection_sheet.dart`
et les branches Android de `screen_time_screen.dart`. Charge le skill
`clean-build-flutter`.

## Possède

`android/app/src/main/` (Kotlin, assets, ressources), `lib/core/services/classic_blocking_coordinator.dart`,
`lib/core/services/screen_time_service.dart`, `lib/features/screen_time_manager/widgets/app_selection_sheet.dart`,
`lib/features/legacy/screen_time_screen.dart` (branches Android seulement), un bloc
`// >>> L21` dans `language_overrides.dart`. **Ne touche pas** : le code iOS, la
performance générale de la détection et le multi-fenêtres (L22), les restes de Focus
hors des lignes que tu modifies déjà (L22).

## Fin

`flutter analyze` propre ; commits en français sur `lot/L21-android-ce-qui-se-bloque` ;
pas de push ; arbre propre. Rapport : commits ; pour chaque point (B1, D1, D2, B5, D3)
ce qui a été fait, où (fichier:ligne) et ce qui reste ; la correspondance des
catégories ; le nombre de domaines de la liste adulte ; la sortie d'analyze ; ce que
tu n'as pas pu vérifier sans appareil.
