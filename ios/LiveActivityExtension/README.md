# Live Activity — session Blackout sur l'écran verrouillé

Ce dossier est le **target `LiveActivityExtensionExtension`** (bundle id
`com.wakeapp.ceoos.LiveActivityExtension`, deployment target iOS 16.1). Il est
déjà créé, déjà lié, déjà embarqué : le groupe Xcode est un
`PBXFileSystemSynchronizedRootGroup`, donc **tout fichier `.swift` déposé ici
est compilé automatiquement** (seul `Info.plist` est exclu). Rien à refaire dans
l'UI Xcode.

> ⚠️ **CocoaPods + Xcode 16**
> `ios/Runner.xcodeproj/project.pbxproj` doit garder `objectVersion = 60;`
> (pas 70). CocoaPods 1.16.x utilise `xcodeproj 1.27.0` qui ne supporte pas v70 :
> `pod install` échoue sur `Unable to find compatibility version string for
> object version '70'`. Si Xcode bump la valeur, la remettre à 60 à la main.

## Ce qui s'affiche

Tant qu'une session Blackout tourne, iOS montre — écran verrouillé, bannière,
Dynamic Island — le nom de l'app, le nom de la session, une barre de
progression et un compte à rebours. Exactement le rôle que joue Spotify pendant
une lecture : téléphone verrouillé, on voit que quelque chose tourne.

Blackout est le **seul** type de session : les sessions Focus ont été
supprimées de l'app. Rien ici ne doit reparamétrer un « type de session ».

## Le contrat avec le plugin `live_activities`

C'est le point qui a coûté le plus cher, à écrire noir sur blanc :

1. **Le nom du type fait foi.** Côté app, le plugin demande un
   `Activity<LiveActivitiesAppAttributes>` — ce nom est en dur dans le plugin.
   ActivityKit apparie une activité et son widget par le nom de ce type. Un
   widget déclarant `CeoOsSessionAttributes` (ce qu'il y avait avant) ne
   correspond à rien : l'activité démarre côté Dart, et **rien** ne s'affiche.
2. **Le ContentState est vide.** Le plugin ne fait pas transiter les données par
   l'état de l'activité : il recopie chaque entrée du payload Dart dans les
   UserDefaults de l'App Group, sous la clé `"<uuid de l'activité>_<clé>"`.
   `SessionSnapshot` (dans `LiveActivityAttributes.swift`) relit ces clés.
3. **App Group partagé** : `group.com.wakeapp.ceoos.liveactivity`, présent dans
   `Runner.entitlements` **et** `LiveActivityExtensionExtension.entitlements`.
   Il doit rester identique à `_appGroupId` dans
   `lib/core/services/live_activity_service.dart`.
4. **Aucun push.** Le compte à rebours vient de `Text(timerInterval:)`, rendu
   par le système seconde par seconde. `createActivity` est donc appelé avec
   `iOSEnableRemoteUpdates: false` : sans entitlement APNs, demander un token de
   push peut faire échouer la requête d'activité entière.

## Fichiers

| Fichier | Rôle |
|---|---|
| `LiveActivityAttributes.swift` | Le type `LiveActivitiesAppAttributes` (nom imposé), la lecture de l'App Group, et `SessionSnapshot` |
| `CeoOsSessionLiveActivity.swift` | Le rendu SwiftUI : écran verrouillé + Dynamic Island |
| `LiveActivityExtensionBundle.swift` | `@main` du target |
| `Info.plist` | `NSExtensionPointIdentifier = com.apple.widgetkit-extension` |

Côté app, `NSSupportsLiveActivities` est déjà à `true` dans
`ios/Runner/Info.plist`.

## Cycle de vie

`CeoModeProvider` pilote tout :

- démarrage de session → `LiveActivityService.start(blackout)` ;
- fin de session (naturelle ou anticipée) → `end(blackout)` ;
- app relancée avec une session encore en cours → `_restoreFromPrefs` relance
  l'activité ;
- app relancée **sans** session à restaurer → `endOrphans()`.

Ces deux derniers points existent parce qu'une activité ActivityKit **survit à
la mort du process**. Les identifiants suivis en mémoire, non. Donc : le premier
`start()` de chaque process purge d'abord ce que le système affiche encore, et
un démarrage à vide balaie l'orphelin. Sans ça, on se retrouve soit avec deux
bannières pour une session, soit avec une bannière éternelle pour une session
terminée pendant que l'app était fermée.

## Vérifier

```bash
flutter build ios --no-codesign --debug
```

L'extension est bien embarquée si :

```bash
ls build/ios/iphoneos/Runner.app/PlugIns/
# … LiveActivityExtensionExtension.appex
```

**Sur device réel obligatoire** (iOS 16.1+ ; les Live Activities ne sont pas
fiables au simulateur) :

1. Réglages → WakeApp → **Activités en direct** activées.
2. Lancer une session Blackout.
3. Verrouiller le téléphone → la bannière est là, le compte à rebours descend.
4. Sur iPhone 14 Pro et +, la Dynamic Island montre l'icône et le temps restant.
5. Terminer la session → la bannière disparaît.
6. Tuer l'app pendant une session, la rouvrir → **une seule** bannière.
7. Tuer l'app pendant une session, attendre la fin planifiée, rouvrir l'app →
   la bannière disparaît.
