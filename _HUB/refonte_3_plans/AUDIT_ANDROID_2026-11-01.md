# Audit du blocage Android, comparé à iOS (01/11/2026)

Lecture seule de `refonte/3-plans` après L18. Chemins : `K/` =
`android/app/src/main/kotlin/com/wakeapp/ceoos/`, `RES/` = `android/app/src/main/`,
`IOS/` = `ios/`, `LIB/` = `lib/`. Points vérifiés par l'orchestrateur : B1, C1, D1.
Ce que le code ne permet pas d'établir est listé au §4 : à tester sur appareil.

## 1. iOS, la référence

- **Blackout** : toutes les catégories bloquées sauf WakeApp, Téléphone, Messages,
  Calendrier (`IOS/Runner/AppDelegate.swift:200-204, 593-597, 732-734`) ; apps Apple
  hors catégories bloquées une à une (`:205-216, 599-603, 731`) ; tout le web bloqué
  (`:735-739`) ; store `ceo_blackout` (`:193, :722-740`). Démarrage refusé si la fin
  ne peut pas être programmée ou si la session dure moins de 15 min (`:867-906`). Fin
  garantie sans l'app par l'extension (`IOS/FocusActivityMonitor/FocusActivityMonitorExtension.swift:233-249`).
  Bouclier Apple par défaut.
- **Temps d'écran** : apps et sites toujours bloqués (`:742-844, 932-948`) ; filtre
  adulte `.auto` (`:833-838`) ; limites quotidiennes comptées par le système, seuil =
  limite − déjà consommé (`:1028-1132`), notifications 5 min restantes / limite
  atteinte par l'extension (`:49-136`), remise à zéro à minuit (`:188-228`).
- **Défaut iOS** : les pauses ne commencent et ne finissent qu'à l'ouverture de l'app
  (l'extension ignore `classic_rest_activity_*`, Extension `:193, :235`).

## 2. Android, l'existant

Un service d'accessibilité dans le processus de l'app (`K/BlockingAccessibilityService.kt`) :
à chaque événement et toutes les 4 s (`:118-136`), il lit l'app de la fenêtre active
(`:166-170, 258-266`), relit tout l'état (`K/BlockPolicyRepository.kt:161-230`),
décide (`K/AppBlockEngine.kt:13-69`), affiche ou masque une fenêtre d'accessibilité
opaque (`K/AppBlockingOverlay.kt:262-293`). **Sans ce service, rien n'est bloqué.**
Blackout : `startCeoShield` (`K/MainActivity.kt:327-341`) ; essentiel = WakeApp,
lanceurs, composeur et SMS par défaut, apps dont le nom contient
calendar/agenda/calendrier (`BlockPolicyRepository.kt:318-357`) + exemptions système
(`K/ModeResolver.kt:13-40`). Fin passive à `endsAt` (`:164-168`). Paramètres et web
bloqués pendant la session. Pauses : vraies alarmes, reprogrammées au démarrage
(`K/ClassicPauseScheduler.kt`, `K/ClassicPauseBootReceiver.kt`). Autorisé =
superposition + accessibilité + accès à l'utilisation (`MainActivity.kt:64-77`).

## 3. Écarts

### A. Focus
- **A1 (important)** Textes visibles : « Focus Protection » sur Android
  (`LIB/features/screen_time_manager/screen_time_manager_screen.dart:77-79`,
  `LIB/features/legacy/screen_time_screen.dart:1562, 1645, 2201`, clé dans
  `LIB/core/providers/language_provider.dart:472, 859`) ; description du service
  « WakeApp Focus Mode Blocker » (`RES/res/values/strings.xml:3`) ; dialogue
  d'explication « Focus Mode » (`LIB/core/utils/android_protection_disclosure.dart:23, 29, 46`) ;
  branche « FOCUS MODE » de l'écran de blocage (`AppBlockingOverlay.kt:310-315`).
- **A2 (mineur)** Code Focus mort : `AppBlockEngine.kt:52-54`, `ModeResolver.kt:5, 25`,
  `BlockPolicyRepository.kt:16-21, 37, 73-85, 126-128, 155, 163, 172-175`,
  `BlockingAccessibilityService.kt:54, 60`, `MainActivity.kt:273-292` (`cacheSelection`,
  `startShield` sans appelant), `:353` ; canal `com.ceoos.app/focus`, types Dart
  `Focus*`, chaînes `setup_unlock_focus_blackout`, « Hors Focus ».

### B. Blocage des apps
- **B1 (bloquant)** Le sélecteur exclut toute app système ou mise à jour système
  (`MainActivity.kt:156-160, 198`) et n'a pas de catégories (`screen_time_screen.dart:701`) :
  YouTube, Chrome, Gmail, Play Store, souvent Facebook/Instagram/Netflix chez Samsung,
  ne peuvent être ni bloqués ni limités.
- **B2 (important)** Seule la fenêtre active est lue ; `getWindows()` jamais utilisé
  malgré `flagRetrieveInteractiveWindows` (`RES/res/xml/accessibility_service_config.xml:5`) :
  écran partagé, picture-in-picture, fenêtres flottantes échappent au blocage.
- **B3 (important)** Chaque événement relit tout l'état (`BlockingAccessibilityService.kt:209`),
  dont la recherche des apps calendrier (`BlockPolicyRepository.kt:225, 333-346`), une
  requête d'usage par app limitée (`:281-286`), quatre parcours de l'arbre dans un
  navigateur dont deux inutiles (`K/ForegroundAppDetector.kt:188-191`), sur le fil
  principal, `notificationTimeout=0` : flash de l'app bloquée, batterie.
- **B4 (important)** Écran de blocage opaque et absorbant (`AppBlockingOverlay.kt:66-88`),
  mais l'app dessous continue (son d'une vidéo) ; le passage par les Récents le masque
  un instant ; textes anglais en dur (`:126-166, 295-346`).
- **B5 (important)** Limites : `totalTimeInForeground` par tranche journalière
  (`BlockPolicyRepository.kt:525-548`) — séance en cours souvent comptée à la sortie
  seulement, tranches pas forcément calées sur minuit local (à confirmer sur
  appareil) ; aucune notification 5 min restantes / limite atteinte. Recalcul depuis
  minuit à chaque événement : juste par construction pour minuit et le changement
  de limite.

### C. Blackout
- **C1 (bloquant, sécurité)** L'essentiel ne couvre ni l'appel d'urgence
  (`com.android.phone` selon appareils), ni l'écran d'appel Samsung
  (`com.samsung.android.incallui`), ni la sonnerie du réveil (Horloge), ni les
  dialogues d'appel système (`BlockPolicyRepository.kt:318-331`, `ModeResolver.kt:13-20`).
- **C2 (important)** `startCeoShield` réussit sans service connecté
  (`MainActivity.kt:327-341`, `BlockingAccessibilityService.kt:93-95`) ; « autorisé »
  ne vérifie que la case cochée (`MainActivity.kt:28-35`) : session gratuite consommée,
  rien de bloqué. iOS refuse (`AppDelegate.swift:873-885`).
- **C3 (important)** Accessibilité coupée ou app forcée à l'arrêt en cours de
  session : aucun signal, l'écran Blackout affiche toujours une session active.
- **C4 (déjà bien)** Paramètres bloqués (plus strict qu'iOS), web coupé, barre de
  notifications accessible, fin à l'heure app tuée, reprise après redémarrage, sortie
  anticipée et quota en Dart commun.
- **C5 (mineur)** Désinstallation possible pendant un Blackout (comme iOS) ; calendrier
  deviné au nom.
- **C6 (à vérifier en premier)** Lanceur exempté seulement s'il est trouvé par une
  requête HOME faite à la connexion du service (`BlockPolicyRepository.kt:304-316`,
  `BlockingAccessibilityService.kt:106`), non déclarée dans `<queries>`
  (`RES/AndroidManifest.xml:112-121`) : liste possiblement vide sur Android 11+,
  lanceur recouvert pendant un Blackout.

### D. Sites et filtre adulte
- **D1 (bloquant)** Le Dart envoie apps et sites dans une seule liste
  (`LIB/core/services/classic_blocking_coordinator.dart:424-441`), le natif écrit tout
  sous `package_limits` (`K/ClassicDailyLimitTracker.kt:26`), le moteur lit les sites
  sous `website_limits` que personne n'écrit (`BlockPolicyRepository.kt:238`) : une
  limite de site n'est jamais appliquée.
- **D2 (bloquant)** Bloqueur porno affiché (`screen_time_screen.dart:2284, 2430-2463`)
  mais ignoré par le natif (`MainActivity.kt:293-299`, `K/BrowserBlockCoordinator.kt:9`).
- **D3 (important)** Navigateurs absents (Vivaldi, Chrome Bêta/Dev/Canary, Firefox
  Bêta/Nightly, Tor, Opera GX, Yandex, Ecosia) ; navigateurs intégrés aux apps jamais
  couverts ; barre d'adresse exigée en haut (`ForegroundAppDetector.kt:384-392`).

### E. Persistance
OK : état dans les préférences, alarmes de pause reprogrammées au démarrage.
Faiblesses : tout dépend du service vivant ; « forcer l'arrêt » efface les alarmes
jusqu'à la prochaine synchronisation ; rien face aux réglages batterie des fabricants.

### F. Permissions
- **F1 (important)** Superposition exigée alors que l'écran de blocage est une
  fenêtre d'accessibilité (`AppBlockingOverlay.kt:263-264`) ; accès à l'utilisation
  exigé même sans limite (`MainActivity.kt:64-68`, `LIB/features/setup/setup_flow_controller.dart:29-30`).
  Android Go n'a pas de superposition : blocage impossible.
- **F2 (important)** Pas d'état « pas encore demandé » (`MainActivity.kt:98-100`) :
  après chaque passage dans les Réglages, `startSession` conclut au refus
  (`LIB/core/providers/ceo_mode_provider.dart:338-349`) ; trois relances pour trois réglages.
- **F3** Accessibilité retirée → plus rien, sans prévenir ; accès à l'utilisation
  retiré → limites à 0 en silence (`BlockPolicyRepository.kt:545-547`) ; superposition
  retirée → Blackout refusé à tort ; notifications retirées → plus de notifications.
- **F4 (important)** `SCHEDULE_EXACT_ALARM` déclarée (`AndroidManifest.xml:16`) mais
  jamais demandée (refusée par défaut sur Android 14+) : pauses en alarmes
  approximatives (`ClassicPauseScheduler.kt:111-116`) ; notifications Blackout en
  alarme exacte (`LIB/core/notifications/notification_scheduler.dart:292-294`) qui
  lèvent sans la permission, et une seule protection autour de la boucle (`:140-162`)
  fait tomber les suivantes (à confirmer sur Android 14+).
- **F5 (mineur)** Android 13+ grise l'interrupteur d'accessibilité des APK hors Play ;
  l'aide `setup_if_switch_disabled` n'est affichée nulle part.

### G. Google Play
- **G1 (bloquant)** « Bloquer apps et sites » ouvre `/setup`
  (`LIB/features/screen_time_manager/screen_time_hub.dart`) : trois cartes à titre seul,
  le bouton ouvre directement les Réglages d'accessibilité
  (`LIB/features/setup/setup_flow_screen.dart:157-171`). Les textes d'explication
  existent mais ne sont plus affichés (`LIB/core/providers/language_overrides.dart:134-138`).
  Le dialogue du Blackout est en anglais en dur, cite Focus et ne dit pas que l'adresse
  des sites est lue (`android_protection_disclosure.dart:25-30, 54-55`). Google exige
  une explication visible avant l'envoi vers les Réglages, une acceptation explicite,
  et le formulaire Accessibilité avec vidéo dans la Play Console.
- **G2 (important)** Description du service « Focus Mode Blocker » ; types
  d'événements trop larges (texte modifié, sélection, focus : `accessibility_service_config.xml:3`)
  alors que le texte promet « nous ne lisons pas tes messages » (`language_overrides.dart:137`).
- **G3** Déclaration Play pour `SCHEDULE_EXACT_ALARM` à vérifier, ou retirer la permission.
- **G4 (en ordre)** `QUERY_ALL_PACKAGES` retiré ; pas de service au premier plan.

### H. Code Android mort
`BlockingLogger.record` jamais appelé ; `PermissionReturnCoordinator.getPendingStep`
jamais lu ; `hideIfShowingForOtherPackage`, `clearRecentDomain`, `onBlockGateHidden`,
`navigate*FromBlockGate` sans appelant ; méthodes du canal `updateBlackoutAllowlist`,
`isShieldActive`, `launchExternalApp`, `cacheSelection`, `startShield` sans appelant ;
layouts orphelins `RES/res/layout/activity_home.xml`, `fragment_app_drawer.xml`,
`item_app_icon.xml`.

### iOS, trouvés en passant
- Le hub désactive le bloqueur porno iOS à chaque chargement : `load()` retire le
  marqueur et n'envoie pas le réglage (`LIB/features/screen_time_manager/screen_time_hub_source.dart:162-185`),
  la synchronisation le met à faux (`classic_blocking_coordinator.dart:68-74, 169-172`).
- Les pauses iOS ne démarrent et ne finissent qu'à l'ouverture de l'app.

## 4. Non établi depuis le code (à tester sur appareil)
Si la fenêtre active pendant le blocage est l'écran de blocage lui-même ; si le
lanceur est visible par l'app (C6) ; le comptage réel d'usage (B5) ; la relance du
service après mise à jour et les réglages batterie des fabricants ; l'erreur réelle de
la bibliothèque de notifications sur Android 14+ (F4) ; côté iOS, le retrait de
l'autorisation Temps d'écran pendant un Blackout.

## 5. Corrections, par priorité (proposées par l'audit)
1. Écran d'explication accessibilité (Play), description du service, plus de Focus.
2. Blackout sûr : composeur d'urgence, écrans d'appel et Telecom, Horloge et sonnerie,
   identifiés par les intentions système, pas par des noms en dur.
3. Sélecteur : toute app avec une icône de lancement, préinstallée ou non ; catégories
   depuis `ApplicationInfo.category`.
4. Limites des sites rangées sous la bonne clé.
5. Bloqueur porno implémenté (liste de domaines embarquée) ou caché.
6. Performance : liste essentielle mise en cache, relecture seulement si nécessaire,
   usage interrogé pour l'app au premier plan seulement, parcours inutiles supprimés.
7. Détection sur toutes les fenêtres visibles.
8. Limites des apps comptées par événements depuis minuit, séance en cours comprise ;
   notifications natives 5 min restantes / limite atteinte.
9. Permissions : plus de superposition ; accès à l'utilisation seulement si une limite
   existe ; état « pas encore demandé ».
10. Service vivant : autorisé = coché ET connecté ; Blackout refusé sinon ;
    notification « Protection désactivée » ; avertissement au retour pendant une session.
11. Écran de blocage FR/EN, sans branche Focus.
12. Restes de Focus supprimés, types d'événements d'accessibilité réduits.
13. Alarmes exactes : demander la permission ou repli approximatif ; protection par
    notification dans la boucle.
14. Navigateurs : barre d'adresse en bas acceptée, liste complétée.
15. Lanceur : requête HOME déclarée dans `<queries>`, refaite quand les apps changent.
16. iOS : envoyer `adultShieldEnabled` depuis le hub ; gérer les pauses dans l'extension.
