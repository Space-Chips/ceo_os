# WakeApp — Changelog build 1.2.0 (+22)

Tous les changements depuis la validation de la **version 1.1** (live App Store le 29/07/2026).
`flutter analyze` : 0 erreur · `flutter test` : 11/11 · à **tester sur appareil réel** avant soumission.

---

## 🔐 Sécurité (déjà appliqué en prod, hors build)
- [x] **Fuite d'emails fermée** : `REVOKE` sur `public.profiles` appliqué en prod le 30/07 (via API Management Supabase). Vérifié : dump anonyme des emails → **401**, colonnes légitimes (id/full_name/avatar_url) → 200. Migration renommée `20260730_revoke_profiles_email_APPLIED.sql`.

## 🐛 Bugs corrigés (app)
- [x] **Bouton « Create goal »** ouvrait la création d'habit → ouvre désormais un vrai formulaire de goal (`create_goal_sheet.dart`). Un goal vide est visible immédiatement ; la suppression archive bien l'objectif.
- [x] **Impossible d'ajouter une 2ᵉ habit à un goal** (le bouton se désactivait en silence) → le bouton répond toujours + message précis sur le champ manquant + présélection du goal + ligne « + Add habit » par goal.
- [x] **Cartes Screen Time (TODAY / 7D AVG) figées en sombre** → cause = passage de données Flutter→natif cassé (`args["tokens"]` jamais rempli). Corrigé ; les cartes suivent le thème. *(changement natif → rebuild requis)*
- [x] **« Types d'events » sans abonnement = écran verrouillé sans sortie** → aligné sur widget config : paywall avec croix → premium ou retour.

## 🔑 Connexion Google (nouveau)
- [x] Clients OAuth iOS + Web créés ; provider Google activé dans Supabase ; **`skip_nonce_check` activé** (indispensable au flux natif iOS).
- [x] Client IDs embarqués en dur (identifiants publics) → marche aussi en build Xcode Archive. Secret Web uniquement côté Supabase.
- [x] URL scheme iOS inversé dans `Info.plist` ; bouton « Sign in with Google » (`google_sign_in_button.dart`) sur login + signup.
- [x] **Fix double-tap** : la barrière d'âge est un pré-contrôle du bouton → un seul tap enchaîne âge → connexion (Apple aussi).

## ⏱️ Écran de sortie du Blackout
- [x] Cercle descendu, labels « blackout exit countdown » / « exit hint » retirés, bouton renommé **« Return to session »**.
- [x] Bouton « WAIT FOR COUNTDOWN » masqué pendant l'attente ; « Quit now » n'apparaît qu'à 0:00 (il reste indispensable — la sortie n'est pas automatique).
- [x] Message bas thémé : verrouiller le téléphone / quitter l'app **réinitialise le décompte à 10:00**.

## 📝 Notes
- [x] Caractère de classement **`#` → `'`** (apostrophe, plus accessible). Rôle identique, hiérarchie `/` conservée. *(les notes déjà taguées `#` sont à re-taguer)*

## 🎯 Week Contract
- [x] **Faille offline corrigée** : `_load()` sans try/catch causait un spinner infini hors-ligne.
- [x] **Modèle 7 jours glissants** : un contrat validé dure 7 jours pleins à partir de la validation (plus la semaine calendaire), verrouillé (« X days left »), puis expire → nouveau contrat possible. Minimum 1 semaine garanti. Sans migration DB.

## 📅 Calendrier
- [x] **Événements « all day » visibles en vue quotidienne** (section dédiée en haut ; ils étaient invisibles).
- [x] **Notifications d'événements (nouveau)** : (1) la veille à 20h, un résumé haute priorité de tous les events du lendemain ; (2) 1h avant chaque event à heure fixe. Reprogrammation auto à chaque ajout/modif/suppression. Permission demandée à l'ouverture du calendrier.
  - Deps ajoutées : `flutter_timezone`, `timezone`.
  - Plafond iOS 64 notifs géré (60 plus proches, horizon 30j).

## 💳 Abonnement
- [x] **Feuille native « Manage Subscriptions » (StoreKit 2, iOS 15+)** : gérer/annuler dans une feuille système intégrée, sans quitter l'app. Fallback vers l'URL App Store si indisponible. *(changement natif → rebuild requis)*

## 🔢 Version
- [x] `1.0.1+21` → **`1.2.0+22`** (pubspec + 15 occurrences Xcode). Correction : le store étant en 1.1, la marketing version DOIT être > 1.1.

---

## ⚠️ À faire / en attente
- [ ] **Tester sur device réel** : notifications, Google sign-in, cartes Screen Time (natif), écran blackout, feuille abonnement.
- [ ] **Décision en attente** : perte de données si déconnexion manuelle hors-ligne avec écritures en file (`WriteQueue.clear()` au logout). Fix proposé, non appliqué.
- [ ] **Android (quand le build arrivera)** : receivers notifications dans AndroidManifest (ScheduledNotificationReceiver + boot). Mode `inexactAllowWhileIdle` choisi pour éviter SCHEDULE_EXACT_ALARM.
- [ ] Optionnel : entitlement `usernotifications.time-sensitive` pour rendre le résumé encore plus proéminent sur iOS.
