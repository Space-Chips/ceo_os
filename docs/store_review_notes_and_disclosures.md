# Notes de revue App Store et mentions — The WakeApp (3 plans)

> **Partie 1** : à coller dans App Store Connect → App Review Information → Notes.
> **Partie 2** : pour Timo uniquement, à ne pas coller.
> Version 1.3.0 (build 25). iPhone uniquement.

---

## Partie 1 — À coller dans App Store Connect

### 1. Overview

WakeApp is a personal focus app with three plans: Free, Pro and God. On iPhone it uses Apple's Screen Time framework (Family Controls, Managed Settings and Device Activity). The user chooses the apps and websites to restrict, starts a Blackout session, and sees their daily Screen Time. Every restriction is started by the user. The app does not use private APIs and does not manage the device remotely.

### 2. What each plan includes

- **Free:** Screen Time in full (block apps and websites, limits, pauses), rank and win streak, basic stats, and one Blackout session per day of up to 30 minutes.
- **Pro** (auto-renewable subscription): unlimited Blackout, advanced stats based on the user's Blackout sessions, and advanced themes.
- **God** (auto-renewable subscription, 14-day free trial for new subscribers): everything in Pro, plus Notes, To-Do, Habits, Schedule, Dashboard and all home screen widgets. On God, the home screen becomes a Control Center where the user chooses modules at first activation. Screen Time stays on the Control Center.

### 3. Screen Time data stays on the device

Apple gives the app the selected apps and websites as opaque tokens that cannot be read. These tokens and the Screen Time usage data stay on the device. They are never sent to our servers, logged, exported or shared with third parties.

### 4. When the Screen Time permission is requested

The Screen Time (Family Controls) authorization is requested the first time the user tries to block an app or website, from "Block apps and sites" or from Blackout. It is not requested during onboarding.

### 5. Where the paywall is

1. **Free plan:** the top bar of the home screen shows a "Go Pro" button that opens the paywall.
2. **Locked features:** tapping a Pro or God feature (advanced stats, advanced themes, Notes, To-Do, Habits, Schedule, Dashboard, home screen widgets) opens the paywall with the plan that includes it preselected.
3. **End of onboarding:** a full-screen paywall is shown when onboarding is complete.

The paywall shows the Pro and God plans, the monthly and weekly options with store prices, the trial for God, and the links Restore Purchases, Manage Subscription, Terms of Use and Privacy Policy.

### 6. How to test Pro and God in sandbox

Use a sandbox tester Apple ID. When the purchase sheet appears, sign in with the sandbox tester account.

- **Free:** create a new WakeApp account. No purchase is needed.
- **Pro:** from Free, tap "Go Pro", choose Pro (monthly or weekly) and buy it in sandbox. Expected: Pro features unlock (unlimited Blackout, advanced stats, advanced themes). God features stay locked.
- **God trial:** choose God and start the 14-day free trial. Expected: all God features unlock. The trial is offered once per Apple ID; use another sandbox tester to repeat it.
- **Upgrade Pro to God:** while on Pro, buy God from the paywall. Expected: God features unlock immediately.
- **Downgrade God to Pro:** change the plan in the Apple subscription settings. Expected: God features stay until the next renewal, then Pro applies.
- **Restore purchases:** "Restore purchases" on the paywall restores the active subscription on the account.
- **Cancellation:** cancelling stops renewal. Access stays until the end of the period already paid.

Sandbox subscriptions renew at accelerated intervals (a monthly subscription lasts a few minutes) and stop after a few renewals. This is normal sandbox behaviour.

### 7. Demo account

- **Email:** `REPLACE_ME`
- **Password:** `REPLACE_ME`
- **Plan:** God, set on the server so that every God feature can be reviewed without a purchase.
- **Two-factor authentication:** not enabled.
- Please do not delete or modify this account during review.

### 8. Test steps on a real iPhone

Family Controls does not work in the Simulator, so please test on a real iPhone.

1. Install the build and sign in with the demo account.
2. Open "Block apps and sites". When iOS asks, allow Screen Time.
3. Select at least one app or one website.
4. Start a Blackout session and try to open a selected app. The selected app should be restricted while the session runs.
5. Create a daily limit on a selected app and check that it applies.

### 9. Disclosures

**Subscriptions.** Pro and God are auto-renewable subscriptions in one subscription group. Payment is charged to the Apple Account at confirmation of purchase. Each subscription renews automatically unless cancelled at least 24 hours before the end of the current period. Subscriptions are managed in the Apple Account subscription settings. God includes a 14-day free trial for new subscribers. If it is not cancelled at least 24 hours before it ends, it becomes a paid subscription. Pro has no trial. Changing from Pro to God takes effect immediately, with the price difference prorated by Apple. Changing from God to Pro takes effect at the next renewal. No annual plan is offered.

**Privacy.** The account, the Blackout session records, and the subscription status and plan are stored on our backend. The apps and websites selected for blocking, and Screen Time usage data, stay on the device. They are not used for advertising or unrelated analytics.

**Links.** Terms of Use: https://the-wakeapp.com/terms/ · Privacy Policy: https://the-wakeapp.com/privacy/ · Support: https://the-wakeapp.com/support/

---

## Partie 2 — Pour Timo uniquement (ne pas coller)

1. **Compte de démonstration** (§7) : le créer, puis lui donner le plan God côté serveur. Le `premium_override` masque le paywall : utiliser `tier_override` (voir `docs/TIERS_STORE_RUNBOOK.md`, §9). Coller ensuite l'email et le mot de passe à la place de `REPLACE_ME`.
2. **Vérifier la build finale** contre les §2 et §5 : Pro 5,99 € (mois) et 1,99 € (semaine), God 12,99 € (mois) et 3,99 € (semaine), essai de 14 jours sur God seulement, « Go Pro » visible au gratuit.
3. **Annonce « annulation = accès jusqu'à la fin de la période »** (§6 et §9) : c'est le comportement visé. Le valider en recette (L14) avant soumission.
4. **Étiquettes de confidentialité** (`_HUB/store/app_privacy_labels.md`) : non mises à jour dans ce lot. Les aligner sur le §9 (données de compte, sessions Blackout, statut d'abonnement sur le serveur ; Temps d'écran sur l'appareil).
5. **Test sur iPhone réel** avant de coller : autorisation au premier blocage, Blackout, limites.
6. **URL** : `the-wakeapp.com/support/`, `/privacy/`, `/terms/` doivent répondre.
7. **Ancien fichier** `_HUB/store/review_notes.md` : il décrit encore Focus Mode, Premium et l'annuel. Ne pas le coller. À archiver ou remplacer par ce fichier.
