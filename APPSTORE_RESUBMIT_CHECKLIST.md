# WakeApp — Checklist de resoumission App Store (zéro refus)

Refus 1.0.2 (23) — 3 reproches : (2.1a) langue EN↔FR onboarding+Focus, (2.1a) bouton OK achat mort, (1.5) Support URL. Statut ci-dessous + tout ce qui doit être testé/vérifié avant de resoumettre.

## ✅ Résolu en code + vérifié (ne peut plus revenir)
- **Langue onboarding + Focus** : tout en ternaire `isFr ? FR : EN` (onboarding `control_center_setup` via `localizedSubtitle(isFr)`, `focus_preparation` intro/demo/animation, screen-time, blackout). Table `.t('en')` 100% anglaise. Langues réduites à EN/FR partout. → reviewer anglais voit tout en anglais.
- **Bouton OK achat** : sur achat réussi, plus AUCUN dialog — la page évolue en "Premium activé ✓". Plus de bouton qui puisse être mort. Le dialog restant (sync) pope via son propre `dialogContext`.
- **Tous les dialogs de l'app** : 33 balayés, tous dismiss via builder context.
- **Cron suppression de compte** : `purge_scheduled_deletions()` (cron quotidien 3h15) efface après 3j : toutes les tables user + storage avatars + profil + **`auth.users`** (le compte). 5.1.1(v) réellement satisfait.
- **PrivacyManifest** créé (`ios/Runner/PrivacyInfo.xcprivacy`).
- **Permissions inutilisées** (Camera, PhotoLibraryAdd) retirées.
- **Paywall** : auto-renouvellement + essai affichés par offre + disclosure près du CTA ; restore visible aussi en onboarding.
- **LiveActivity** deployment target 26.2 → 16.1.
- **Lien App Store** réel (id6760942950) + "CEO Compass" → "WakeApp".

## 📱 À TESTER sur device — priorité iPad Air (Apple teste sur iPad)
- [ ] Onboarding complet en **anglais** (device en anglais) : aucun mot français, nulle part.
- [ ] Onboarding complet en **français** : aucun mot anglais.
- [ ] **Activer Focus** depuis le raccourci ⚡ ET depuis Screen Time Manager, en EN puis FR : pas de bascule de langue, blocage OK.
- [ ] **Acheter le premium** depuis : (a) pop-up d'entrée onboarding, (b) pop-up déclenchée par une action premium-gated, (c) onglet /upgrade → à chaque fois la page passe à "Premium activé ✓", bouton réactif.
- [ ] **Restaurer les achats** (bouton visible partout, y compris onboarding) → réactive le premium.
- [ ] Paywall affiche bien **prix + durée + auto-renouvellement (+ essai s'il existe)**.
- [ ] **Gérer l'abonnement** ouvre la feuille système (pas de dead-end).
- [ ] **Supprimer le compte** (Profil → Réglages) : passe le gate "DELETE", programme la suppression.
- [ ] **Notes** : taille de texte façon Apple Notes + sidebar repliable (plus de place en écrivant).
- [ ] **Limite quotidienne d'un site** : l'atteindre, la monter puis la baisser → tient compte du temps déjà passé.
- [ ] **Sélecteur de langue** (onboarding + Réglages) : uniquement English / Français.
- [ ] Rotation iPad (portrait + paysage) : pas de layout cassé.

## 🔨 Build (Xcode) avant archive
- [ ] **Rattacher `PrivacyInfo.xcprivacy` à la cible Runner** : glisser le fichier `ios/Runner/PrivacyInfo.xcprivacy` dans le groupe *Runner* dans Xcode → cocher **Target Membership = Runner**. (Sinon il ne part pas dans le bundle.)
- [ ] **Bump build number** (Apple refuse un build au même numéro).
- [ ] `pod install` OK, build Release sans erreur.
- [ ] Archive + upload réussit (confirme que l'entitlement Family Controls distribution est bon).

## 🏬 App Store Connect (clics dans ASC)
- [ ] **Support URL** = `https://the-wakeapp.com/support/` (remplacer la racine `the-wakeapp.com`). ← lève le reproche 1.5.
- [ ] **Abonnements** : chaque produit a nom + durée + prix, en état "prêt à soumettre", **rattaché à cette version**.
- [ ] **Description** de l'app contient des liens cliquables **Terms** (`the-wakeapp.com/terms/`) + **Privacy** (`the-wakeapp.com/privacy/`). ← exigence 3.1.2.
- [ ] **App Privacy** (questionnaire) déclare : Email, Nom, Identifiant utilisateur, Achats, Photo → collectés, envoyés à Supabase + RevenueCat.

## 🌐 Site the-wakeapp.com (nécessite l'accès au repo — pas sur ce Mac)
- [ ] **Liens de la page /support/** : `#features/#themes/#focus/#blackout/#ranks/#manifesto/#faq` → `/#features` etc. (sinon clic mort sur la page support).
- [ ] **Logo** : remplacer la flèche "↑" par l'icône réelle de l'app partout où le logo de l'app est affiché.

## 🔁 Après upload
- [ ] Répondre au message Apple dans ASC : soit resoumettre ce build, soit demander l'approbation en l'état si ce sont des bug fixes.
