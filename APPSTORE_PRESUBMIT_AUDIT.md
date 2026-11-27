# WakeApp — Audit pré-soumission App Store (07/08/2026)

Objectif : **zéro refus**. Synthèse de 4 audits (IAP, Privacy/Auth, iPad/Design, Entitlements) contre les guidelines Apple exactes. Reviewer teste sur **iPad** (`TARGETED_DEVICE_FAMILY = 1,2` → app iPad complète, layouts + paysage notés).

Légende : 🔴 refus/échec upload quasi-certain · 🟠 risque réel · 🟡 à vérifier · ✅ OK.

---

## 🔴 CRITIQUE

### A. Entitlement Family Controls **distribution** non confirmé — *(portail Apple — TOI)*
`com.apple.developer.family-controls = true` déclaré sur 3 cibles : `com.wakeapp.ceoos`, `.FocusActivityMonitor`, `.screentimereport` (team `CGXFXXRW4Q`). La valeur du fichier est identique dev/distrib — l'approbation est vérifiée à l'upload. **Sans l'approbation Apple de la demande "Family Controls (Distribution)", l'archive n'a PAS de profil de distribution valide → upload rejeté.** C'est le plus gros risque.
→ Vérifier : developer.apple.com → Certificates, Identifiers & Profiles → chaque App ID ci-dessus → capability Family Controls activée + la demande de distribution approuvée.

### B. PrivacyManifest manquant (`PrivacyInfo.xcprivacy`) — *(code — MOI)* — 5.1.1/5.1.2
Absent pour Runner. `shared_preferences` (UserDefaults `CA92.1`) + APIs moteur Flutter (file-timestamp `C617.1`, boot-time `35F9.1`, disk-space `E174.1`) → email **ITMS-91053** + refus. À créer avec `NSPrivacyAccessedAPITypes` + `NSPrivacyCollectedDataTypes` (email, nom, user ID, achats).

### C. 2 permissions déclarées mais **inutilisées** — *(code — MOI)* — 5.1.1(vii)
`NSCameraUsageDescription` et `NSPhotoLibraryAddUsageDescription` : l'app ne fait que **lire** la galerie (`notes_screen.dart:535`, `ImageSource.gallery`). Permissions inutilisées = refus. → les retirer d'`Info.plist`. (Garder `NSPhotoLibraryUsageDescription`, justifié.)

### D. Auto-renouvellement + essai gratuit **non affichés** sur le paywall — *(code — MOI)* — 3.1.2
`renewalLabel` et `introOfferLabel` sont **calculés** (`billing_service.dart:462-511`) mais **jamais rendus**. Apple exige que l'auto-renouvellement (et les conditions d'essai s'il y en a) soient affichés **sur l'écran d'achat**, pas seulement dans les Terms. → rendre ces labels dans chaque carte + ligne de disclosure au-dessus du CTA.

### E. Langue mixte — ~37 strings **anglais en dur** vus en mode français — *(code — MOI)* — 2.1/4.0
Même classe que le refus précédent, sens inverse. Ex. : `habits_screen.dart:850,859,864,884,898,903` ("Delete habit?", "Cancel"…), `add_habit_sheet.dart:426`, `leaderboard_screen.dart:153,154`, `stats_screen.dart:1010,1265,1321,1380,1831`, `notes_screen.dart:349,359,364`, `screen_time_screen.dart:3357-3394`, `manage_blocked_item_sheet.dart:204,659`, `launcher_screen.dart:276`, `blocking_screen.dart:16`. → tout router via `isFr ? … : …`.

---

## 🟠 HIGH

### F. LiveActivity ciblée iOS **26.2** au lieu de 16.1 — *(code — MOI)*
`project.pbxproj:953,1000,1044` — bump accidentel. Live Activity non-fonctionnelle + warning validation. → remettre `com.wakeapp.ceoos.LiveActivity` à **16.1**.

### G. Lien App Store bidon + nom de marque incohérent — *(code — besoin de l'App ID réel)* — 2.1/2.3
`leaderboard_screen.dart:154` : `apps.apple.com/app/id123456789` (lien mort copié au partage) **et** texte "CEO Compass" alors que l'app = **WakeApp**. → mettre le vrai App ID + aligner le nom.

### H. Restore Purchases caché sur le paywall onboarding — *(code — MOI)* — 3.1.1
Gated par `!widget.compact` (`premium_paywall.dart:651-653`). Un reviewer iPad qui voit l'upsell onboarding n'a pas de bouton restore. → toujours l'afficher.

---

## 🟡 À VÉRIFIER (toi)
- **Cron de suppression de compte** : le code met juste `deletion_scheduled_at`. Confirmer que le cron purge réellement `auth.users`, le storage et RevenueCat.
- **`isTestFlight`** (`AppDelegate.swift:2289`) : confirmer que le Dart ne débloque PAS le premium / d'UI debug via ce flag.
- **Domaine invite** `wakeapp.family/join/...` (`family_time_repository.dart:88`) : confirmer qu'il résout (pas de 404).
- Extensions **ShieldConfiguration/ShieldAction** absentes du projet Xcode → shield par défaut affiché (pas un refus, mais feature manquante).

## ✅ À VÉRIFIER dans App Store Connect
- Chaque abonnement : nom localisé + durée + prix renseignés.
- **Description de l'app** contient des liens EULA + Privacy fonctionnels (exigence abo auto-renouvelable, distinct des sheets in-app).
- Support URL = `https://the-wakeapp.com/support/` (déjà identifié).
- Questionnaire **App Privacy** déclare : Email, Nom, User ID, Achats, Photo de profil → vers Supabase + RevenueCat ; nommés dans la privacy policy.
- N'activer l'essai gratuit qu'une fois le point **D** corrigé.

## ✅ DÉJÀ BON (vérifié)
- **Boutons de dialog morts : tous propres** (33 dialogs balayés, tous popent via leur builder context). Le bug qui t'a fait refuser n'existe plus ailleurs.
- **Layout iPad : risque faible** (largeurs proportionnelles / max-widths centrés, pas d'overflow).
- **Aucun contenu placeholder/lorem.**
- Prix depuis StoreKit (plus de hardcode). Pas de paiement externe. Terms/Privacy in-app OK.
- Sign in with Apple présent à côté de Google (4.8). Suppression de compte atteignable. Pas de tracking/ATT.
- Pas de background mode injustifié, pas d'UIWebView, `ITSAppUsesNonExemptEncryption=false`, versions cohérentes (1.2.0+23), pas d'API privée.

---

## Ordre d'exécution recommandé
1. **MOI (code, maintenant)** : B, C, D, E, F, H (+ G dès que tu me donnes le vrai App ID).
2. **TOI (bloquant upload)** : A — confirmer l'approbation Family Controls distribution.
3. **TOI (ASC)** : les 5 points App Store Connect.
4. Rebuild + tester sur iPad (onboarding + Focus + achat, en anglais ET français).
