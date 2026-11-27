# L14 — Recette intégrale + build TestFlight

Modèle : **Sonnet** (+ Timo pour l'appareil et la sandbox) · Vague 4 ·
Dépend de : tous les lots fusionnés, L01 appliqué en prod, L03 exécuté par Timo.

## Avant tout

1. `flutter clean && flutter pub get`, puis `cd ios && LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 pod install`.
2. Lis `_HUB/refonte_3_plans/PLAN.md` en entier et les rapports de chaque lot.

## Objectif

Prouver, plan par plan et transition par transition, que l'app fait ce que le
tableau §1 du PLAN promet. Tu ne développes rien de nouveau : un défaut trouvé est
corrigé ici s'il est petit et local, sinon il devient un ticket pour Timo.

## Matrice à dérouler

Simulateur iOS (outil simulateur) pour l'UI ; TestFlight sandbox avec Timo pour les
achats ; requêtes SQL fournies à Timo pour vérifier la base.

| # | Situation | Attendu |
|---|---|---|
| 1 | Nouvel utilisateur | onboarding de base, permission Temps d'écran, paywall, accueil de base |
| 2 | Gratuit, 1ʳᵉ Blackout du jour | 15 et 30 min choisissables, au-delà cadenas |
| 3 | Gratuit, 2ᵉ Blackout le même jour | refusé, « prochaine session demain » |
| 4 | Gratuit, lien `/habits` ou notification agenda | accueil + paywall God |
| 5 | Gratuit, stats | base visible, avancé verrouillé |
| 6 | Achat Pro (sandbox) | `billing_subscriptions.tier = 'pro'`, Blackout illimité, stats et thèmes avancés, accueil de base inchangé |
| 7 | Pro → God (sandbox) | upgrade immédiat, setup God (choix des modules), Control Center |
| 8 | God, expiration | retour accueil de base, notifications God annulées, données intactes, thème avancé conservé seulement si Pro |
| 9 | Restaurer les achats sur un autre compte WakeApp | règles RevenueCat respectées, pas de double plan |
| 10 | Annulation avec période restante | accès conservé jusqu'à la fin |
| 11 | Blackout, app tuée | bouclier levé à l'heure (L07), session terminée à la réouverture |
| 12 | Ancien compte fondateur (`premium_override`) | God |
| 13 | iPad | mise en page correcte, device family `"1,2"` intacte |
| 14 | Remboursement sandbox | consigner ce que RevenueCat envoie (`expiration_at_ms`) et quand l'accès se coupe ; décision Timo si l'accès dure trop |
| 15 | Échec de paiement (`BILLING_ISSUE`) | consigner le comportement (aujourd'hui : accès coupé) ; décision Timo sur la période de grâce Apple |
| 16 | Achat God avec essai (sandbox) | le rappel de fin d'essai est programmé (notification en attente visible, date = fin d'essai − 2 jours) : c'est la preuve de la correction L08 (`BillingService.initialize()` enfin appelé au démarrage) |

## Gates de fin

- [ ] `flutter analyze` : 0 erreur sur tout le projet.
- [ ] `LANG=en_US.UTF-8 flutter test` : tout vert.
- [ ] Chaque ligne de la matrice : résultat consigné dans `_HUB/refonte_3_plans/RECETTE.md`, avec capture ou sortie SQL.
- [ ] Version incrémentée dans `pubspec.yaml`.
- [ ] Archive Xcode prête à être uploadée par Timo (il fait l'upload).

## Rapport final

`RECETTE.md`, défauts corrigés, tickets ouverts, version.
