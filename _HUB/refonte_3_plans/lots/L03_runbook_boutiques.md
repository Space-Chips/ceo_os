# L03 — Runbook boutiques (App Store Connect + RevenueCat + Play)

Modèle : **Haiku** · Vague 1 · Dépend de : D1 (tranchée) · Exécuté ensuite par Timo.

## Avant tout

Lis `_HUB/refonte_3_plans/PLAN.md` : §1, §3.1 (T1, T2, T10), §3.2 (réponses D1),
§4.4, §7 (pièges 3 et 4). Lis aussi `docs/PAYWALL_TRIAL_RUNBOOK.md` et
`_HUB/store/subscription_metadata.md` : ils décrivent la configuration actuelle,
ton runbook la remplace.

## Objectif

Un seul document, `docs/TIERS_STORE_RUNBOOK.md`, que Timo suit pas à pas, en
cliquant, sans avoir à réfléchir, pour configurer les 4 abonnements. Tu n'as
**aucun accès** aux consoles : tu écris le document, c'est tout.

## Possède

- `docs/TIERS_STORE_RUNBOOK.md` (nouveau)
- `docs/PAYWALL_TRIAL_RUNBOOK.md` : ajoute seulement, tout en haut, une ligne
  « Remplacé par TIERS_STORE_RUNBOOK.md ».

## Contenu exigé

Chiffres et identifiants **exactement** ceux du PLAN (§3.2 D1 et §4.4) :

| Plan | Période | Prix | Product id | Essai |
|---|---|---|---|---|
| God | mois | 12,99 € | `com.wakeapp.pro.monthly` (existant) | 14 jours |
| God | semaine | 3,99 € | `com.wakeapp.pro.weekly` (existant ou à créer — vérifier) | 14 jours |
| Pro | mois | 5,99 € | `com.wakeapp.tier.pro.monthly` (nouveau) | aucun |
| Pro | semaine | 1,99 € | `com.wakeapp.tier.pro.weekly` (nouveau) | aucun |

Sections, dans cet ordre, chacune en étapes numérotées avec le chemin exact dans la
console (« Monétisation › Abonnements › … ») et une case « fait » à cocher :

1. **App Store Connect — groupe d'abonnement.** Un seul groupe. Niveaux : God = 1
   (le plus haut), Pro = 2. Expliquer en une phrase pourquoi : upgrade immédiat et
   proratisé, downgrade au renouvellement.
2. **Produits God existants.** Renommer l'affichage (« WakeApp God — Mensuel » /
   « — Hebdomadaire ») en FR et EN ; changer le prix ; vérifier qu'aucun abonné réel
   n'est concerné avant de changer un prix (sinon s'arrêter et en parler) ; offre
   d'introduction « essai gratuit 14 jours ». Si le produit hebdo n'existe pas
   encore, le créer.
3. **Produits Pro.** Création, prix, noms et descriptions FR/EN (descriptions
   courtes : ce que Pro débloque, selon le tableau §1 du PLAN), capture d'écran de
   revue, pas d'offre d'introduction.
4. **Soumission.** Les 4 produits se soumettent avec la version de l'app qui
   contient la refonte (ils ne se chargent pas en production avant). Test possible
   avant en sandbox via TestFlight.
5. **RevenueCat — produits et entitlements.** Importer les 2 nouveaux produits.
   Entitlement `premium` = les 2 produits God. Nouvel entitlement `pro` = les 4
   produits. Ne pas renommer `premium` (expliquer : les versions installées le lisent).
6. **RevenueCat — offerings.** Nouvelle offering `tiers` avec 4 packages à
   identifiant personnalisé `god_monthly`, `god_weekly`, `pro_monthly`, `pro_weekly`.
   L'offering `default` ne garde que les packages God (expliquer : les versions
   installées ne doivent jamais vendre Pro).
7. **Supabase.** Vérifier (requête SQL fournie) que `app_configs.premium` contient
   `revenuecat_tiers_offering_id = 'tiers'` (posé par le lot L01).
8. **Google Play** — section marquée « seulement si l'app Android est publiée » :
   abonnements équivalents (un abonnement par plan, deux base plans mensuel /
   hebdo), essai sur God, import dans RevenueCat, mêmes entitlements, mêmes
   packages dans `tiers`.
9. **Vérifications finales**, sous forme de checklist : les 4 prix s'affichent dans
   le paywall d'un build TestFlight ; un achat Pro sandbox donne `pro` ; un upgrade
   God donne `god` ; le webhook a bien écrit `billing_subscriptions.tier`.

## Règles

- N'invente aucun prix, aucun id, aucun délai Apple. Si une information manque,
  écris « À VÉRIFIER : … » dans le document.
- Langue : français, phrases courtes, pas de jargon non expliqué.

## Gates de fin

- [ ] `grep -c "com.wakeapp.tier.pro.monthly\|god_monthly\|pro_weekly\|12,99\|5,99\|3,99\|1,99" docs/TIERS_STORE_RUNBOOK.md` ≥ 7
- [ ] Les 9 sections existent, dans l'ordre.
- [ ] Aucun fichier hors « Possède » modifié (`git status`).

## Rapport final

Chemin du document, liste des « À VÉRIFIER » laissés.
