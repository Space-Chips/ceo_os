> Remplacé par TIERS_STORE_RUNBOOK.md (refonte en 3 plans) : ne plus suivre ce document pour les prix, les essais et les produits.
# Paywall — essai gratuit 2 semaines, mensuel + hebdo, sans annuel

Le code lit tout dans le store (prix, offre d'essai, éligibilité). **Rien n'est
écrit en dur dans l'app** : ce document liste donc ce qu'il faut configurer côté
App Store Connect / RevenueCat / Google Play pour que le paywall affiche ce qui
a été décidé.

## Cible

| Plan | Prix | Essai gratuit | Produit |
|---|---|---|---|
| Mensuel | **7,99 €** / mois | **2 semaines** (nouveaux abonnés) | `com.wakeapp.pro.monthly` (existe) |
| Hebdomadaire | **2,99 €** / semaine | **2 semaines** (nouveaux abonnés) | à créer, ex. `com.wakeapp.pro.weekly` |
| Annuel | — retiré — | — | `com.wakeapp.pro.yearly` : retirer de la vente |

## 1. App Store Connect (groupe « WakeApp Pro »)

1. **Mensuel** → Prix de l'abonnement : 7,99 € (EUR) ; laisse Apple propager les
   autres territoires. Vérifie d'abord le prix actuel : une hausse pour les
   abonnés existants demande leur consentement (Apple le gère, mais ils doivent
   accepter ou l'abonnement s'arrête).
2. **Mensuel** → Offres promotionnelles / **Offres de lancement (Introductory
   Offers)** → Gratuit, **2 semaines**, « Nouveaux abonnés », tous territoires.
3. **Créer l'abonnement hebdomadaire** dans le même groupe : durée *1 semaine*,
   prix 2,99 €, mêmes localisations (FR + EN), même capture d'écran de review.
   Puis la même offre d'introduction : gratuit, 2 semaines, nouveaux abonnés.
4. **Annuel** → *Retirer de la vente* (« Remove from Sale »). Ne pas supprimer :
   les abonnés annuels existants continuent d'être renouvelés et gardent leur
   accès (le webhook RevenueCat et l'entitlement `premium` ne changent pas).
5. L'essai est **une fois par Apple ID et par groupe d'abonnements** : un
   utilisateur qui a déjà eu l'essai sur le mensuel ne l'aura pas sur
   l'hebdo. L'app le sait (éligibilité interrogée au store) et n'affiche alors
   ni chronologie ni promesse d'essai.
6. Soumettre le nouveau produit hebdo avec le prochain build (un nouvel
   abonnement part en review avec une version de l'app).

## 2. RevenueCat

1. Produits : ajouter `…weekly` et l'attacher à l'**entitlement `premium`**
   (celui que lit l'app — cf. `app_configs.premium.revenuecat_entitlement_id`).
2. Offering **`default`** : packages `$rc_monthly` (mensuel) et `$rc_weekly`
   (hebdo). **Retirer `$rc_annual`**. L'app ignore de toute façon tout package
   annuel (`sellablePackages`), mais l'offering doit refléter la réalité.
3. Ne pas toucher au webhook (`super-processor`) : il gère déjà
   `period_type = trial` → statut `trialing`.

## 3. Google Play (si Android est publié)

Abonnements mensuel et hebdo avec une **offre « essai gratuit 14 jours »**
(nouveaux clients) sur le plan de base ; désactiver l'annuel. Play ne permet
pas à RevenueCat de connaître l'éligibilité : l'app montre l'essai dès que le
produit en porte un, et la fenêtre d'achat Google affiche les conditions réelles.

## 4. Ce que l'app fait (et ne fait pas)

- Affiche la chronologie **Aujourd'hui → Jour 12 (rappel) → Jour 14 (1er
  prélèvement)** avec les vraies dates et le prix du store, uniquement si le
  produit porte un essai gratuit **et** que le store dit l'utilisateur éligible.
- Programme un **rappel local à J-2** (notification « Ton essai gratuit se
  termine dans 2 jours… »), lu depuis l'entitlement RevenueCat — donc valable
  après réinstall ou sur un autre appareil. Aucun rappel si l'utilisateur a déjà
  annulé (`willRenew = false`). Il demande l'autorisation de notifier juste
  après l'achat de l'essai ; si elle est refusée, le rappel ne peut pas partir
  (le paywall le dit : « rappel par notification »).
- Apple **n'envoie pas** de rappel avant le prélèvement : c'est ce rappel local
  qui tient la promesse.

## 5. Test sandbox (TestFlight)

En sandbox, **1 semaine d'essai = 3 minutes** donc 2 semaines = 6 minutes, et un mois = 5 minutes : le jour 12
arrive après ~5 min. Parcours : acheter le mensuel → refuser / accepter les
notifications → vérifier la chronologie sur le paywall avant achat → attendre le
rappel → laisser convertir (prélèvement sandbox) ou annuler avant.
Retirer tout `premium_override` du compte de test (il masque le paywall).
