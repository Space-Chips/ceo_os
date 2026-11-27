# L08 — Paywall 3 plans

Modèle : **Haiku** (D10) · Après L12a · Dépend de : L02 (test réel : L01 en prod + L03
exécuté) · Bloque : L12, L13.

## Avant tout

0. Mise en place (PLAN §4.6) dans `~/ceo_os-lots` : arbre propre, puis
   `git checkout -b lot/L08-paywall-plans refonte/3-plans`.
1. `flutter pub get`, état de départ `flutter analyze` + `LANG=en_US.UTF-8 flutter test`
   (sortie complète dans un fichier ; note les nombres exacts).
2. Lis `_HUB/refonte_3_plans/PLAN.md` (§1, §3.2 D1, §4.2, §4.4, §7 pièges 3-4).
3. Lis `GATES.md` à la racine : c'est le contrat du paywall actuel (essai 14 jours,
   pas d'annuel, mentions légales). Ce qui y est vrai doit le rester, sauf ce que
   ce brief change explicitement.
4. Charge le skill `clean-build-flutter`.

## Objectif

Un paywall qui vend **deux plans**. L'utilisateur voit ce que chaque plan
débloque, choisit Pro ou God, puis mensuel ou hebdomadaire. Il s'ouvre sur le plan
qui débloque ce que l'utilisateur vient de toucher.

## État actuel (vérifié le 09/10/2026)

- `lib/components/premium_paywall.dart` (1110 lignes) : liste plate de packages,
  surtitre fixe « WakeApp Premium », 4 puces, carte « usage actuel » pilotée par
  `limit`/`current`, chronologie d'essai (`TrialTimelineCard`), Restaurer, liens
  CGU/confidentialité, texte de renouvellement automatique.
- Packages : offering de config, filtrés par `sellablePackages`
  (`lib/core/services/trial_offer.dart:166-185`, retire l'annuel).
- `lib/features/premium/premium_comparison_table.dart` : 2 colonnes en dur.
- Les `reason` des verrous ne correspondent pas aux messages (`premiumMessageForReason`).

## À construire

1. **Entrée unique** : `showPaywall(context, {PaidFeature? feature, bool fullScreen = false})`
   (`lib/core/access/paywall_launcher.dart`, posé par L02 ; ajoute `fullScreen`).
   Présélection : `feature?.requiredTier ?? AccessTier.god`. Plus aucune `reason`
   texte. Le paywall d'onboarding (`lib/core/services/premium_onboarding_prompt_service.dart`,
   qui appelle aujourd'hui le paywall en plein écran avec une raison `'onboarding'`)
   passe par `showPaywall(context, fullScreen: true)`. L'accueil de base appelle
   déjà `showPaywall(context, feature: PaidFeature.blackoutUnlimited)` pour « Passer
   Pro » : ce doit présélectionner Pro.
2. **Offering `tiers`** (clé `revenuecat_tiers_offering_id`), packages répartis par
   plan via `tierOfPackage` (L02). Toujours aucun annuel.
3. **UI** :
   - sélecteur Pro | God en haut ;
   - pour le plan choisi : ce qu'il débloque (Pro : Blackout illimité, stats
     avancées, thèmes avancés ; God : tout Pro + Notes, To-Do, Habits, Schedule,
     Dashboard, widgets) ; si une `feature` a ouvert le paywall, elle apparaît en
     premier avec une phrase qui dit pourquoi on est là ;
   - mensuel puis hebdomadaire, prix du store ;
   - chronologie d'essai **seulement** si le store dit le produit éligible (God) ;
   - tableau comparatif 3 colonnes Gratuit / Pro / God, lignes = tableau §1 du PLAN.
4. **Plan actuel** : si l'utilisateur a déjà le plan sélectionné, le bouton devient
   « Ton plan actuel » + « Gérer l'abonnement ». Un Pro qui choisit God achète le
   produit God (Apple gère l'upgrade dans le groupe). Après achat : `EntitlementController.refresh()`.
5. **Conformité Apple 3.1.2** (inchangée) : Restaurer, CGU, confidentialité,
   renouvellement automatique, annulation 24 h avant — visibles sur les deux plans.
6. **`BillingService.initialize()` n'est appelé nulle part** (constat L02, vrai
   depuis toujours). Conséquences : le rappel de fin d'essai n'est jamais
   programmé alors que le paywall l'annonce, l'identité RevenueCat n'est pas
   resynchronisée au changement de compte, et l'écoute `addCustomerInfoUpdateListener`
   ne démarre qu'à la première ouverture du paywall. Appelle-le au démarrage, une
   seule fois, depuis l'endroit où `main.dart` crée `EntitlementController` (L02 y
   appelle déjà `BillingService().bindEntitlements`). Ajoute un test qui prouve
   qu'après un achat avec essai le rappel est programmé, et vérifie qu'aucun
   appel réseau RevenueCat ne bloque le premier écran.
7. **Nettoyage** : `premiumMessageForReason`, les cas `focus_*`, `ceo_weekly`,
   `ceo_duration`, la carte « usage actuel » (il n'y a plus de quotas affichés) et
   `showPremiumGateDialog` s'ils n'ont plus d'appelants.

## Possède

`lib/components/premium_paywall.dart`, `lib/components/trial_timeline_card.dart`,
`lib/features/premium/**`, `lib/core/services/trial_offer.dart`,
`lib/core/services/billing_service.dart` (achat et chargement d'offering),
`lib/core/access/paywall_launcher.dart`, `lib/components/premium_gate_dialog.dart`,
`lib/core/models/premium_models.dart` (messages seulement),
`lib/core/services/premium_onboarding_prompt_service.dart` (appel du paywall seulement),
`lib/components/components.dart` (export de `premium_gate_dialog.dart` seulement), `lib/main.dart` (appel
d'`initialize()` seulement), `test/paywall_trial_test.dart`,
`test/trial_offer_test.dart`, `test/paywall_tiers_test.dart` (nouveau), `GATES.md`,
bloc de traduction `L08`.

## Ne touche pas

Les appelants de `showPaywall` (ils ne doivent pas avoir besoin de changer), la
logique de plan (`EntitlementController`), l'onboarding (L12).

## Gates de fin

- [ ] `test/paywall_tiers_test.dart`, au minimum :
  - `feature: PaidFeature.blackoutUnlimited` ⇒ Pro présélectionné ; `PaidFeature.habits` ⇒ God ; aucune ⇒ God ;
  - en God, seuls les packages `god_*` sont proposés ; en Pro, seuls les `pro_*` ;
  - utilisateur `pro` qui sélectionne Pro ⇒ « Ton plan actuel » ; qui sélectionne God ⇒ bouton d'achat ;
  - chronologie d'essai affichée sur God éligible, jamais sur Pro ;
  - Restaurer + CGU + confidentialité + renouvellement présents sur les deux plans, FR et EN.
- [ ] `grep -rn "premiumMessageForReason\|showPremiumGateDialog" lib/` → aucun résultat.
- [ ] `grep -rn "reason:" lib/components/premium_paywall.dart lib/core/access/paywall_launcher.dart lib/features/premium/ lib/core/services/premium_onboarding_prompt_service.dart` → aucun résultat
  (les `reason:` du calendrier n'ont rien à voir avec le paywall : n'y touche pas).
- [ ] Un test prouve que `BillingService.initialize()` est appelé une seule fois au
  démarrage et que le rappel de fin d'essai est programmé après un achat avec essai.
- [ ] Les gates G1 à G8 de `GATES.md` repassent (mets à jour leur texte si une
  règle a changé, et dis lesquelles).
- [ ] `flutter analyze` : 0 erreur, aucun nouveau warning sur les fichiers touchés.
- [ ] `LANG=en_US.UTF-8 flutter test` : tout vert.
- [ ] Captures simulateur en français dans `_HUB/refonte_3_plans/captures/` (préfixe
  `L08_`) : paywall ouvert sur Pro, sur God, et en plein écran (onboarding). Les
  produits ne se chargent pas sans store : un harnais jetable avec des packages
  factices est autorisé, supprimé ensuite ; si impossible, dis-le.
- [ ] Aucun texte visible en dur : clés en `'en'` ET `'fr'` dans le bloc `L08`.
- [ ] Commit sur ta branche, message en français.

## Rapport final

Fichiers touchés, captures, gates `GATES.md` modifiées, sorties des gates.
