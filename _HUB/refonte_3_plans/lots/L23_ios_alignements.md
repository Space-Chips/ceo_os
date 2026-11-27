# L23 — Le bloqueur porno reste actif, et les pauses iPhone tiennent app fermée

Modèle : **Haiku** · Après L22 · Demande de Timo du 01/11/2026 (« exactement comme
Apple », « sans bug aucun ou fragilité, délai, esthétique ou fonctionnel »).

Référence : `_HUB/refonte_3_plans/AUDIT_ANDROID_2026-11-01.md`, section « iOS,
trouvés en passant », et l'avancement L20 à L22 du PLAN.

## Règle D11, et ce qu'elle ne couvre pas

Aucun test, aucune capture, aucun build. `flutter analyze` (0 erreur, aucun nouveau
warning). **`flutter analyze` ne compile pas le Swift** : relis chaque fichier Swift
modifié ligne à ligne (imports, optionnels, disponibilité iOS 16+, cible de
l'extension : seul ce qui est dans la cible `FocusActivityMonitor` y est visible).
L'orchestrateur compile l'app iOS après relecture ; une erreur Swift fait échouer le
lot.

## 1. L'accueil ne coupe plus le bloqueur porno (iOS ET Android)

`LIB/features/screen_time_manager/screen_time_hub_source.dart` (`load()`, vers les
lignes 162-185) calcule `adultShieldEnabled` puis appelle `_syncNativeState` **sans**
le lui passer ; `LIB/core/services/classic_blocking_coordinator.dart` (vers 68-74,
169-172) le synchronise alors à faux. Résultat : à chaque chargement de l'accueil, le
bloqueur porno est coupé côté natif, sur iPhone comme sur Android (où L21 vient de le
rendre effectif), jusqu'au prochain passage par l'éditeur.
- Passer le réglage réel à chaque synchronisation partie de l'accueil.
- Chercher **tous** les autres appels de synchronisation (hub, éditeur, reprise au
  premier plan, inscription, etc.) et vérifier qu'aucun ne peut remettre le réglage
  à faux par omission. Si le paramètre est optionnel avec une valeur par défaut à
  faux, c'est la cause : rends-le obligatoire pour que le compilateur trouve les
  oublis.

## 2. Les pauses iPhone démarrent et finissent app fermée

Aujourd'hui `IOS/Runner/AppDelegate.swift` programme des activités
`classic_rest_activity_*` (vers 973-992), mais l'extension
`IOS/FocusActivityMonitor/FocusActivityMonitorExtension.swift` les ignore
(`intervalDidStart` vers 188, `intervalDidEnd` vers 233) : le blocage d'une pause
n'est recalculé que quand l'app synchronise (`AppDelegate.swift` vers 1401-1425).
Android, lui, a de vraies alarmes (L20 à L22).
- Lis en entier comment l'app applique le blocage d'une pause (`applyEffectiveShield`
  vers 742, et la logique de pause) et ce que l'App Group contient déjà.
- Dans l'extension : au début d'une activité `classic_rest_activity_*`, appliquer le
  blocage de la pause ; à sa fin, le retirer, en laissant intacts le blocage
  classique permanent, les limites quotidiennes et un Blackout en cours (stores
  distincts : `ceo_blackout`, store par défaut, etc. — respecte la séparation
  existante).
- Ce dont l'extension a besoin (sélection de la pause, jetons) doit être écrit dans
  l'App Group par l'app au moment où elle programme la pause, si ce n'est pas déjà le
  cas. Une seule source pour les noms de clés partagés entre app et extension.
- Une pause supprimée ou modifiée dans l'app annule ou reprogramme son activité.

## Avant tout

Mise en place dans `~/ceo_os-lots` : `git status` propre, puis
`git checkout -b lot/L23-ios-alignements refonte/3-plans`, puis `flutter pub get`.
Lis ce brief, la section iOS de l'audit, puis en entier
`screen_time_hub_source.dart`, `classic_blocking_coordinator.dart`,
`IOS/Runner/AppDelegate.swift` (parties Temps d'écran, pauses, App Group) et
`IOS/FocusActivityMonitor/FocusActivityMonitorExtension.swift`. Charge le skill
`clean-build-flutter`.

## Possède

`lib/features/screen_time_manager/screen_time_hub_source.dart`,
`lib/core/services/classic_blocking_coordinator.dart` (et ses appelants, pour la
seule correction du §1), `ios/Runner/AppDelegate.swift`,
`ios/FocusActivityMonitor/`. **Ne touche pas** au code Android natif, ni au projet
Xcode (`project.pbxproj`) : si un fichier Swift doit être partagé avec l'extension et
n'est pas déjà dans sa cible, dis-le dans le rapport au lieu de modifier le projet.

## Fin

`flutter analyze` propre ; commits en français sur `lot/L23-ios-alignements` ; pas de
push ; arbre propre. Rapport : commits ; pour chaque point ce qui a été fait, où
(fichier:ligne) ; la liste des appels de synchronisation vérifiés ; les clés de
l'App Group ajoutées ; la sortie d'analyze ; ce que tu n'as pas pu vérifier sans
appareil.
