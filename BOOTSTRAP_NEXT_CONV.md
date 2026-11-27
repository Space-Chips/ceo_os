# WakeApp — Bootstrap conversation suivante

**App** : WakeApp - Control center (Flutter, `/Users/timo/ceo_os`, bundle `com.wakeapp.ceoos`, live App Store).
**Objectif** : faire passer la resoumission **1.2.0 (24)** sans refus.

## Où on en est (état EXACT du code, 08/08)
- Version : `pubspec.yaml` = `1.2.0+24` (build refusé était 23).
- Device family : **universel `"1,2"`** (iPhone+iPad) — 15 cibles. ⚠️ NE PAS repasser en iPhone-only : Apple refuse à l'upload qu'une MAJ retire un device déjà supporté (QA1623). Erreur commise puis corrigée cette session.
- `flutter analyze` : **0 erreur** projet entier.

## Les 3 reproches Apple (build 1.0.2 (23)) + correctifs faits
1. **2.1a Langue** (textes FR affichés en anglais, onboarding+Focus) → tout passé au système de trad, langues réduites à en/fr, **0** texte FR en dur dans `lib/features`. ✅ code
2. **2.1a Bouton OK achat mort** → page évolue via `_justPurchased` (`lib/components/premium_paywall.dart`), dialogs via `dialogContext.pop()`. ✅ code
3. **1.5 Support URL** → `https://the-wakeapp.com/support/` vérifié en ligne (200). ✅ à mettre dans ASC

## Bug config menu / setup (cause racine PROUVÉE DB) — corrigé
Régression : migration `20260629_profiles_setup_completed.sql` a mis le gating serveur `setup_completed` SANS trigger de création `profiles` → ligne jamais créée, flag jamais persisté, menu retombait sur 4 défauts.
- Fix DB **appliqué live** : `supabase/migrations/20260808_profiles_auto_create_trigger.sql` (trigger `on_auth_user_created` + backfill 53 users). Vérifié : 0 orphelin.
- Fix client : `feature_repository.getAppSettings` (garde null-user, plus de poison cache), `home_screen._loadActiveApps` (préfère slot local, jamais clobber défauts), `auth_provider.markSetupCompletedLocally()` appelé dans `control_center_setup_screen._finish`.
- Bouton **Delete account** : existe (`profile_screen.dart`), label renommé `data_deletion` → "DELETE ACCOUNT"/"SUPPRIMER LE COMPTE" (Apple 5.1.1(v)).

## ⚠️ PIÈGE RÉCURRENT n°1
Les builds device testés étaient **PÉRIMÉS** (Xcode ne recompilait pas le Dart) → les fixes semblaient échouer. TOUJOURS rebuild propre avant de tester/juger.

## À FAIRE (côté Timo)
1. **Rebuild + ré-archiver** (l'archive uploadée était en iPhone-only) :
   `flutter clean && flutter pub get && cd ios && LANG=en_US.UTF-8 pod install` puis Xcode → Product → Archive → Upload.
2. **ASC** : Support URL = `https://the-wakeapp.com/support/` ; build 1.2.0 (24) ; Description avec liens Terms (`/terms/`) + Privacy (`/privacy/`) ; App Privacy (Email, Nom, ID, Achats, Photo → Supabase + RevenueCat) ; abonnements rattachés + EULA.
3. Optionnel non-bloquant : rattacher `ios/Runner/PrivacyInfo.xcprivacy` au target Runner (n'a jamais bloqué l'upload).

## Refs
- Supabase ref `fyjojdynapdaoinpooyd`, management API token dans l'historique (sensible).
- Checklists : `APPSTORE_RESUBMIT_CHECKLIST.md`, `APPSTORE_PRESUBMIT_AUDIT.md`.
- Site : repo `indysignerr/wakeapp` (Cloudflare), PR #1.
- Mémoire : `project_wakeapp_setup_config_rootcause.md`.
