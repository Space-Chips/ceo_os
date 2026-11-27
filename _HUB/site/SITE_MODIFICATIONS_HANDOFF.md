# WakeApp — Toutes les modifications du site (hand-off complet)

> **Pour le Claude qui édite the-wakeapp.com.** Ce document est **auto-suffisant** : tout le contenu à publier est inclus verbatim. Applique-le intégralement, adapte-le à la stack réelle du site, et **ne casse rien d'existant** d'utile.

---

## 0. CONTEXTE & RÈGLES GLOBALES (à respecter partout)
- **Domaine :** `the-wakeapp.com` (domaine officiel, utilisé dans l'app + les pages légales + les réseaux sociaux). Si le site vit sur un autre domaine, adapte les liens **mais garde `the-wakeapp.com` comme référence**.
- **Marque :** **WakeApp**. ⚠️ **Remplace TOUTE trace d'ancienne marque « CEO OS » / « The CEO Company »** par WakeApp. Aucune mention de CEO OS ne doit subsister.
- **Entité / éditeur :** **Indy François** (entreprise individuelle), 222 chemin de la Brague, 06410 Biot, France.
- **Contact unique :** **contact@the-wakeapp.com** (partout).
- **Pages responsive**, propres, rapides, **mobile-first**, aucun lien mort. Style sobre, cohérent (accent orange possible, fond clair ou sombre selon l'existant).
- **Footer sur CHAQUE page** avec liens : **Privacy · Terms · Account Deletion · Support · Contact (mailto:contact@the-wakeapp.com)**.
- ⚠️ **CRITIQUE (App Store)** : les pages **/privacy**, **/support** et **/account-deletion** doivent être **publiques et accessibles sans connexion** — Apple **rejette** l'app si ces URL ne répondent pas. Vérifier qu'elles s'ouvrent en navigation privée.

## RÉCAP DES PAGES À CRÉER / METTRE À JOUR
| Route | Action | Rôle |
|---|---|---|
| `/privacy` | créer/remplacer | Politique de confidentialité (obligatoire App Store) |
| `/terms` | créer/remplacer | Conditions d'utilisation |
| `/account-deletion` | créer/remplacer | Suppression de compte (obligatoire App Store) |
| `/support` | créer | Page de support (obligatoire App Store) |
| `/waitlist` | créer | Capture d'emails (CTA des 4 comptes réseaux + lien-in-bio) |
| `/` (accueil) | mettre à jour | Hero + CTA waitlist (destination du lien-in-bio) |

---

## 1. PAGE `/privacy` — Politique de confidentialité
> Publier **verbatim** le contenu ci-dessous (titre H1 « Privacy Policy »). Remplace toute ancienne politique.

# Privacy Policy

Last updated: June 2026

## Summary
WakeApp uses personal data only as needed to operate the app, manage accounts, sync your settings and productivity data, provide focus and restriction features, and manage subscriptions. WakeApp does not sell personal data and does not use app data for targeted advertising.

WakeApp is operated by **Indy François** (individual developer), 222 chemin de la Brague, 06410 Biot, France. For any privacy question or request, contact **contact@the-wakeapp.com**.

## 1. What WakeApp Does
WakeApp helps users manage tasks, habits, notes, calendars, and focus sessions; configure focus routines, schedules, and restrictions; on iPhone, use Apple's Screen Time / Family Controls frameworks to select apps and websites for restriction; and manage Premium access and subscriptions where applicable.

## 2. Information We Process
- **Account Information:** email address, display name, internal account identifier, authentication status.
- **Authentication Information:** login credentials, Sign in with Apple data if you choose it, tokens and session information.
- **App Settings and Preferences:** language, theme, notification preferences, onboarding selections, focus and productivity settings.
- **Productivity and App Content:** tasks, habits and completions, notes, calendar records, focus sessions, goals and personal productivity records.
- **Blocking and Digital Wellbeing Configuration:** selected apps or categories to restrict, selected websites or domains, schedules, planned pauses, time windows, and daily limits.
- **Subscription and Billing Information:** Premium entitlement status, subscription state, product identifiers, purchase and restoration status.
- **Friend Connections (if used):** connections you create with other users, and the display name, rank, streaks and scores shared through the leaderboard.
- **Profile Media (optional):** a profile picture or images you add to notes, if you choose to add them.
- **Technical and Security Information:** service logs, error and diagnostics information, metadata for synchronization, fraud prevention, and service reliability.

## 3. How We Use Information
We use information only for legitimate product and operational purposes, including to: create and manage your account; authenticate you and maintain secure sessions; provide app functionality you request; sync your settings and records; provide focus, planning, and restriction features; calculate or display progress, history, and insights; activate, restore, and verify Premium access; maintain platform security; diagnose failures and prevent abuse; comply with legal obligations; and respond to support requests.

We do not use your data for targeted advertising in WakeApp.

## 4. Apple Screen Time / Family Controls on iPhone
On iPhone, WakeApp may use Apple's official Family Controls, ManagedSettings, and DeviceActivity frameworks to support app and website restriction features. These features are initiated by the user, limited to the app's focus and digital wellbeing use cases, and implemented using Apple's intended system frameworks. Screen Time data stays on your device through Apple's frameworks; it is not collected by us, transmitted to our servers, or used for hidden monitoring or to obtain device control beyond what is necessary for the feature set.

## 5. Legal Bases for Processing
Where applicable law requires a legal basis, we rely on: performance of a contract (providing the app and requested features); legitimate interests (service security, fraud prevention, debugging, and product reliability); your consent (where a feature depends on your optional choice); and compliance with legal obligations.

## 6. Third Parties and Service Providers
- **Supabase** — account infrastructure, authentication, database services, and cloud synchronization. Data is hosted in the European Union (Frankfurt).
- **RevenueCat** — subscription infrastructure and entitlement management.
- **Apple** — App Store purchases, platform billing, Sign in with Apple, system APIs, Screen Time / Family Controls, notifications, widgets, and related system-level capabilities.
- **Resend** — transactional email delivery (for example, account confirmation and security emails).

## 7. Friends and Leaderboard
If you choose to connect with other users or appear on a leaderboard, your display name, rank, streaks and scores may be visible to the people you are connected with. Connections are created by invitation inside the app — WakeApp does **not** access your device's address book or contacts. You can remove a connection at any time in the app.

## 8. How Information May Be Shared
We may share information with service providers that help us operate the app; with platform providers such as Apple when necessary for purchases and platform functionality; with authentication providers if you choose a third-party sign-in method; if required by law or legal process; to protect the rights, security, safety, or integrity of WakeApp; or as part of a merger, acquisition, or similar business transaction.

We do not sell personal information to data brokers.

## 9. Data Retention
We retain information for as long as reasonably necessary to provide the service, maintain your account, preserve security and service integrity, resolve disputes, and comply with legal, tax, accounting, or regulatory obligations. Retention periods may vary depending on the type of data and the reason it is processed.

## 10. Account Deletion
You can initiate account deletion from within the app (Profile → Settings → Delete Account) or by emailing contact@the-wakeapp.com. When your account is deleted, your account record is removed from our systems and associated app data is permanently erased, normally within 7 days, unless we are legally required to retain certain information.

If you have an auto-renewable subscription purchased through Apple, deleting your WakeApp account does not automatically cancel Apple billing. You must manage or cancel your subscription through your Apple account.

## 11. Security
We use reasonable technical and organizational safeguards designed to protect information against unauthorized access, disclosure, alteration, misuse, and destruction. These safeguards include authentication controls, access restrictions, database-level protections, logging and monitoring, secure service configuration practices, and least-privilege access where appropriate.

No method of transmission or storage is completely secure, and we cannot guarantee absolute security.

## 12. International Transfers
Your information may be processed in countries other than the one in which you live, including countries where our service providers operate. Where required by law, we rely on appropriate safeguards for international transfers.

## 13. Children
WakeApp is intended for users aged 13 and older. We do not knowingly collect personal data from children under 13. If you believe a child under 13 has provided personal data, contact contact@the-wakeapp.com and we will review and delete it.

## 14. Your Rights and Choices
Depending on your location and applicable law, you may have rights to: access your personal data; correct inaccurate data; request deletion; request restriction of certain processing; object to certain processing; and request data portability where applicable.

You can manage many privacy choices directly through WakeApp settings, in-app deletion controls, device permission settings, and Apple subscription management tools.

If you are in the EU/EEA, you also have the right to lodge a complaint with your local data protection authority — in France, the Commission Nationale de l'Informatique et des Libertés (CNIL).

## 15. Changes to This Policy
We may update this Privacy Policy from time to time. When we make material changes, we will update the "Last updated" date and may provide additional notice where appropriate.

## 16. Contact Us
For privacy questions, requests, or concerns, contact: **contact@the-wakeapp.com**

Indy François — 222 chemin de la Brague, 06410 Biot, France.

---

## 2. PAGE `/terms` — Conditions d'utilisation
> Publier **verbatim** (H1 « Terms of Use »).

# Terms of Use

Last updated: June 2026

These Terms of Use govern your access to and use of WakeApp, operated by **Indy François** (individual developer), 222 chemin de la Brague, 06410 Biot, France ("we", "our", or "us"). For any question, contact **contact@the-wakeapp.com**.

## 1. Acceptance of Terms
By downloading, installing, or using WakeApp, you agree to be bound by these Terms of Use and by our Privacy Policy. If you do not agree, please do not use the app.

## 2. Eligibility
WakeApp is intended for users aged 13 and older. By using the app, you confirm that you are at least 13 years old.

## 3. Use of the App
WakeApp is intended for personal productivity, focus, and digital wellbeing use. You agree to use the app only for lawful purposes and in a manner consistent with these Terms. You may not use the app to harm others, violate applicable laws, or misuse the app's features.

## 4. Accounts
You are responsible for maintaining the confidentiality of your account credentials. You agree to notify us immediately of any unauthorized use of your account. We reserve the right to suspend or terminate accounts that violate these Terms.

## 5. Premium Subscriptions
Some features of WakeApp require an optional auto-renewable Premium subscription:
- The subscription price is the amount displayed in the app at the time of purchase (a monthly plan, with an annual plan where available).
- Payment is charged to your Apple ID account upon confirmation of purchase.
- The subscription automatically renews at the same price unless it is cancelled at least 24 hours before the end of the current period.
- You can manage or cancel your subscription at any time in your Apple account settings.
- Deleting the app or your WakeApp account does not automatically cancel your subscription; you must cancel it through your Apple account.

## 6. Screen Time and Focus Features
On iPhone, WakeApp may use Apple's Screen Time, Family Controls, and related system frameworks to provide focus and digital wellbeing features. These features are entirely user-initiated and are not used for surveillance or monitoring beyond what you explicitly configure.

## 7. Intellectual Property
All content, design, and functionality within WakeApp are the property of WakeApp and its operator, or of their respective owners. You may not copy, reproduce, modify, or distribute any part of the app without prior written permission.

## 8. Disclaimer of Warranties
WakeApp is provided "as is" and "as available" without warranties of any kind. We do not warrant that the app will be uninterrupted, error-free, or free of harmful components. Use of the app is at your own risk.

## 9. Limitation of Liability
To the fullest extent permitted by applicable law, WakeApp and its operator shall not be liable for any indirect, incidental, special, consequential, or punitive damages arising from your use of, or inability to use, the app. Nothing in these Terms limits any rights you may have as a consumer under mandatory applicable law.

## 10. Governing Law
These Terms are governed by the laws of France, without regard to its conflict-of-laws principles. Mandatory consumer-protection rights in your country of residence continue to apply.

## 11. Changes to These Terms
We may update these Terms from time to time. Continued use of the app after changes constitutes your acceptance of the updated Terms. We will update the "Last updated" date when changes are made.

## 12. Contact
For questions about these Terms, contact: **contact@the-wakeapp.com**

Indy François — 222 chemin de la Brague, 06410 Biot, France.

---

## 3. PAGE `/account-deletion` — Suppression de compte
> Publier **verbatim** (H1 « WakeApp Account Deletion »). **C'est l'URL de suppression de compte à fournir à Apple.**

# WakeApp Account Deletion

Last updated: June 27, 2026

This page explains how to request deletion of your WakeApp account and associated data.

## 1. Delete your account inside the app
If you still have access to WakeApp, the fastest method is to delete your account directly inside the app.
Go to: Profile → Settings → Delete Account. This in-app path is the primary account deletion flow.

## 2. Request deletion without using the app
If you no longer have access to the app, you can request account deletion by contacting: `contact@the-wakeapp.com`
Recommended subject line: `WakeApp account deletion request`
To help identify your account, include: the email address used for WakeApp; your display name, if relevant; any other information necessary to verify the request safely.

## 3. What happens when your account is deleted
- your WakeApp account is deleted from our systems
- associated app data — including tasks, habits, notes, focus sessions, stats, streaks, and friend connections — is permanently deleted from our systems within 7 days, unless we are legally required to retain certain information
- once your account is deleted, your data is no longer shared with friends through the leaderboard
- some data may be retained for security, fraud prevention, accounting, or legal compliance where applicable

This reflects your right to erasure ("right to be forgotten") under Article 17 of the EU General Data Protection Regulation (GDPR), where applicable.

## 4. Store subscriptions are not canceled automatically
If you purchased a subscription through Apple or Google Play, deleting your WakeApp account does not automatically cancel store billing. You must also manage or cancel your subscription through the relevant store (Apple App Store subscription settings / Google Play subscription settings). For help, contact `contact@the-wakeapp.com`.

## 5. Response timing
We process deletion requests promptly. Account deletions initiated in the app are completed, and associated data permanently removed from our systems, within 7 days. Email requests are subject to verification and any applicable legal or operational requirements.

## 6. Contact
For account deletion and privacy requests, contact:
Indy François (sole proprietor / entreprise individuelle, France) — `contact@the-wakeapp.com` — https://the-wakeapp.com

---

## 4. PAGE `/support` — Support (obligatoire App Store)
> Créer cette page (H1 « WakeApp Support »). Contenu :

# WakeApp Support

Need a hand? We're here.

For any question, bug report, feedback, or request — account, subscription, privacy, or deletion — email us at **contact@the-wakeapp.com**. We aim to reply within a few business days.

**Quick answers**
- **Manage or cancel your subscription:** open the Settings app on your iPhone → tap your name → Subscriptions → WakeApp. Deleting the app does not cancel a subscription.
- **Delete your account:** in the app, Profile → Settings → Delete Account. Or see our [Account Deletion page](/account-deletion).
- **Privacy questions:** see our [Privacy Policy](/privacy), or email us.

WakeApp is operated by Indy François (entreprise individuelle), France. Contact: **contact@the-wakeapp.com**.

---

## 5. PAGE `/waitlist` — Capture d'emails (CTA marketing)
> **Nouvelle page clé.** C'est la **destination du lien-in-bio** des 4 comptes réseaux (@the.dopamine.lab, @the.focus.lab, @the.consistency.lab, @the.grit.lab) et du CTA « Join the waitlist » des carrousels. But : **capturer des emails avant le lancement.**

**Contenu / structure :**
- **Hero (H1) :** *Take back your focus.*
- **Sous-titre :** *WakeApp blocks the apps that steal your time, runs deep-focus sessions, and turns discipline into a game. Launching soon on iPhone.*
- **Formulaire de capture d'email :** un champ email + bouton **« Join the waitlist »**.
  - Micro-copy sous le bouton : *Be first to get it at launch. No spam, ever.*
  - **Message de succès :** *You're in. We'll email you the moment WakeApp goes live.*
- **3 bénéfices (icônes + 1 ligne)** : *Block distracting apps* · *Deep-focus sessions* · *Discipline, gamified.*
- **Footer** : liens Privacy / Terms / Support / Contact.

**Technique — la capture d'emails DOIT stocker les adresses quelque part :**
- Option A (recommandée, cohérent avec l'app) : **Resend** (déjà utilisé) ou **Supabase** (déjà utilisé) → table `waitlist(email, created_at, source)`. `source` = le compte/UTM d'origine si possible.
- Option B (rapide) : un service no-code (Tally / Google Form / Mailchimp / Beehiiv) intégré.
- **Exigence :** l'email doit être **réellement enregistré** (pas un `mailto`) + une **confirmation visuelle** au visiteur. Prévois l'export de la liste pour le jour du lancement.
- (Optionnel) capter un **paramètre `?ref=` / UTM** pour savoir de quel compte/plateforme vient l'inscrit.

---

## 6. PAGE `/` (accueil) — Hero + CTA waitlist
- L'accueil doit présenter WakeApp en 1 phrase + un **CTA principal vers la waitlist** (même formulaire ou lien vers `/waitlist`). C'est là qu'atterrissent les visiteurs des réseaux.
- Reprendre le hero de la waitlist (*Take back your focus.* + sous-titre) + le formulaire email.
- Footer complet (Privacy / Terms / Account Deletion / Support / Contact).
- ⚠️ Retirer tout ancien contenu « CEO OS ».

---

## 7. CHECKLIST DE VÉRIFICATION (avant de dire « terminé »)
- [ ] `/privacy`, `/terms`, `/account-deletion`, `/support`, `/waitlist` **existent et s'ouvrent en navigation privée** (non connecté).
- [ ] Aucune mention « CEO OS » / « The CEO Company » nulle part.
- [ ] Partout : marque **WakeApp**, éditeur **Indy François**, contact **contact@the-wakeapp.com**, domaine **the-wakeapp.com**.
- [ ] Footer présent sur chaque page avec les 5 liens.
- [ ] Le **formulaire waitlist enregistre vraiment** les emails (testé) + message de succès.
- [ ] Pages **responsive mobile** et rapides.
- [ ] Les URL exactes à donner à l'App Store : Privacy = `https://the-wakeapp.com/privacy` · Support = `https://the-wakeapp.com/support` · Account deletion = `https://the-wakeapp.com/account-deletion`.
