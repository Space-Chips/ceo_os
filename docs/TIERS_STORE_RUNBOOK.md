# Runbook boutiques — 3 plans (Gratuit, Pro, God)

> À suivre pas à pas, dans l'ordre, par Timo : App Store Connect, RevenueCat, Supabase, et Google Play si l'Android est publié.
> Ce document n'a encore rien appliqué. Claude n'a accès à aucune de ces consoles.
> Source : `_HUB/refonte_3_plans/PLAN.md` (§3.1 T1, T2, T10 ; §3.2 D1 ; §4.4 ; §7). Il remplace `docs/PAYWALL_TRIAL_RUNBOOK.md`. Écrit le 10/10/2026.
> Les menus sont écrits en français. Le libellé anglais est donné entre parenthèses quand il existe.

## Avant de commencer

### Ce qu'on met en place

| Plan | Période | Prix | Identifiant produit | Essai gratuit | Entitlements RevenueCat |
|---|---|---|---|---|---|
| God | mois | 12,99 € | `com.wakeapp.pro.monthly` (existant) | 14 jours | `premium` + `pro` |
| God | semaine | 3,99 € | `com.wakeapp.pro.weekly` (existant ou à créer : voir étape 2.5) | 14 jours | `premium` + `pro` |
| Pro | mois | 5,99 € | `com.wakeapp.tier.pro.monthly` (nouveau) | aucun | `pro` |
| Pro | semaine | 1,99 € | `com.wakeapp.tier.pro.weekly` (nouveau) | aucun | `pro` |

Décision : pas d'annuel. Le produit annuel `com.wakeapp.pro.yearly` est **retiré de la vente**. On ne le supprime pas (étape 2.6).

### Lexique

- **Groupe d'abonnement** : un seul abonnement du groupe est actif à la fois. C'est à l'intérieur du groupe qu'on passe d'un plan à l'autre.
- **Upgrade / downgrade** : passer à un plan plus cher / moins cher.
- **Prorata** : le changement est calculé sur le temps restant de la période déjà payée.
- **Entitlement** : un droit d'accès dans RevenueCat (`premium`, `pro`). L'app regarde lesquels sont actifs.
- **Offering** et **package** : une offering est la liste d'offres du paywall. Chaque offre est un package, avec un identifiant (par exemple `god_monthly`).
- **Sandbox** : environnement de test d'Apple. Les achats y sont faux.

### Règles qui évitent les dégâts

1. Ne change jamais un identifiant de produit, de package ou d'offering. Seul le nom affiché change.
2. Ne supprime aucun produit. On le retire de la vente. Un identifiant supprimé ne peut plus jamais être réutilisé.
3. Ne renomme pas l'entitlement `premium` : les versions déjà installées le lisent.
4. Aucun produit Pro dans l'offering `default` : les versions installées la lisent, et elles vendraient Pro.
5. Ne change aucun prix God avant d'avoir fait l'étape 2.1.

### Quatre points à trancher avant de commencer

- **Nom du groupe.** Les documents ne sont pas d'accord : « WakeApp Premium » (`_HUB/store/subscription_metadata.md`) ou « WakeApp Pro » (`docs/PAYWALL_TRIAL_RUNBOOK.md`). Le bon groupe est celui qui contient `com.wakeapp.pro.monthly`. Nom réel dans la console : ______
  À VÉRIFIER : le nom exact dans App Store Connect.
- **Prix actuel du mensuel.** `subscription_metadata.md` dit 2,99 €. `PAYWALL_TRIAL_RUNBOOK.md` et le PLAN disent 7,99 €. Prix réellement affiché : ______ €
- **Produit hebdo.** Le PLAN dit que `com.wakeapp.pro.weekly` existe. Le runbook paywall dit « à créer ». Il existe ? Oui / Non → étape 2.5.
- **Annuel.** `com.wakeapp.pro.yearly` existe dans la console (`subscription_metadata.md`). Nombre d'abonnés annuels actifs : ______ (à relever à l'étape 2.1).

## 1. App Store Connect — le groupe d'abonnement

Chemin : **App Store Connect › Monétisation (Monetization) › Abonnements (Subscriptions)**, puis ouvre le groupe existant.

1. Ouvre le groupe qui contient `com.wakeapp.pro.monthly`.
   **Ne crée pas de deuxième groupe.** Les 4 produits doivent être dans le même groupe : c'est là qu'Apple gère l'upgrade et le downgrade.
2. Règle les niveaux : **God = niveau 1 (le plus haut), Pro = niveau 2.**
   En une phrase : passer de Pro à God prend effet tout de suite, au prorata. Passer de God à Pro prend effet au renouvellement.
   À VÉRIFIER : dans l'écran de classement, God doit apparaître au-dessus de Pro. Si ce n'est pas le cas, arrête-toi.
3. Ne touche pas au niveau de l'annuel `com.wakeapp.pro.yearly`. Il reste dans le groupe, retiré de la vente (étape 2.6).

- [ ] Fait

## 2. Produits God existants

### Étape 2.1 — Vérifier qu'aucun abonné réel n'est touché

Chemin : **App Store Connect › Analytics**, ou **RevenueCat › Customers**.

1. Compte les abonnés actifs de `com.wakeapp.pro.monthly`, `com.wakeapp.pro.weekly` et `com.wakeapp.pro.yearly`. Exclus tes comptes de test.
2. S'il reste au moins un abonné réel actif : **arrête-toi**. Ne change aucun prix. Reviens voir la décision avec Claude (session L03).
3. Relève le prix affiché actuellement (voir « Quatre points à trancher »).

Abonnés réels actifs : ______

Une hausse de prix demande le consentement des abonnés existants. Sans leur accord, leur abonnement s'arrête : c'est Apple qui gère ce consentement.
À VÉRIFIER : le délai que Apple laisse aux abonnés pour répondre. Il n'est pas dans les documents. Ne promets aucune date.

- [ ] Fait

### Étape 2.2 — Renommer l'affichage (FR et EN)

Chemin : **Monétisation › Abonnements › groupe › `com.wakeapp.pro.monthly` › section Localisation (Subscription Localization)**.

1. Mensuel : FR « WakeApp God — Mensuel » · EN « WakeApp God — Monthly ».
2. Hebdo : FR « WakeApp God — Hebdomadaire » · EN « WakeApp God — Weekly ». (Le produit hebdo doit exister : voir étape 2.5.)
3. Relis la description. Elle doit rester vraie pour God, qui donne accès à tout WakeApp.

Seul le nom affiché change. L'identifiant ne change jamais.

- [ ] Fait

### Étape 2.3 — Mettre les prix God

Chemin : **produit › Prix (Subscription Prices)**.

1. Mensuel `com.wakeapp.pro.monthly` : **12,99 €** (EUR).
2. Hebdo `com.wakeapp.pro.weekly` : **3,99 €** (EUR).
3. Laisse les autres pays en automatique.

- [ ] Fait pour le mensuel
- [ ] Fait pour l'hebdo

### Étape 2.4 — Essai gratuit de 14 jours, sur God seulement

Chemin : **produit › Offres d'introduction (Introductory Offers)**.

1. Sur `com.wakeapp.pro.monthly` : ajoute une offre **Gratuit**, durée **2 semaines** (soit 14 jours), pour les **nouveaux abonnés**, dans tous les pays. Si une offre existe déjà, vérifie qu'elle dure bien 2 semaines.
2. Fais la même chose sur `com.wakeapp.pro.weekly`.
3. Vérifie qu'**aucun** produit Pro n'a d'offre (étape 3.5).

Pourquoi un seul essai : Apple n'accorde l'essai qu'une fois par personne et par groupe d'abonnement. On le donne donc une seule fois, sur God.

- [ ] Fait pour le mensuel
- [ ] Fait pour l'hebdo

### Étape 2.5 — Créer le produit hebdo God, s'il n'existe pas

1. Si `com.wakeapp.pro.weekly` existe déjà, passe aux étapes 2.2 à 2.4.
2. Sinon, dans le groupe, crée un abonnement :
   - Identifiant : `com.wakeapp.pro.weekly` (tout en minuscules)
   - Nom de référence (interne) : `WakeApp God Hebdomadaire`
   - Durée : **1 semaine**
   - Niveau : **1**
   - Prix : **3,99 €**. Offre d'essai de 2 semaines (étape 2.4). Noms FR et EN (étape 2.2).
3. La capture de revue se fait à l'étape 3.6, comme pour les autres produits.

Attention : ne crée jamais un produit de test avec cet identifiant pour le supprimer ensuite. Un identifiant supprimé ne peut plus servir.

- [ ] Fait (produit existant ou créé)

### Étape 2.6 — Retirer l'annuel de la vente

Chemin : **produit `com.wakeapp.pro.yearly` › Retirer de la vente (Remove from Sale)**.

1. Ne supprime **pas** le produit.
2. Ne le détache **pas** de l'entitlement `premium` (étape 5.2) : les abonnés annuels qui existent doivent garder God.
3. Il reste aussi dans l'entitlement `pro` (étape 5.3).

À VÉRIFIER : le nombre d'abonnés annuels actifs (étape 2.1).

- [ ] Fait

## 3. Produits Pro (nouveaux)

Chemin : **Monétisation › Abonnements › le même groupe que God › Créer un abonnement (bouton +)**.

### Étape 3.1 — Créer `com.wakeapp.tier.pro.monthly`

- Identifiant : `com.wakeapp.tier.pro.monthly`
- Nom de référence : `WakeApp Pro Mensuel`
- Durée : **1 mois**. Niveau : **2**.
- Prix : **5,99 €** (EUR)

- [ ] Fait

### Étape 3.2 — Créer `com.wakeapp.tier.pro.weekly`

- Identifiant : `com.wakeapp.tier.pro.weekly`
- Nom de référence : `WakeApp Pro Hebdomadaire`
- Durée : **1 semaine**. Niveau : **2**.
- Prix : **1,99 €** (EUR)

- [ ] Fait

### Étape 3.3 — Noms affichés (FR et EN)

- Mensuel : FR « WakeApp Pro — Mensuel » · EN « WakeApp Pro — Monthly »
- Hebdo : FR « WakeApp Pro — Hebdomadaire » · EN « WakeApp Pro — Weekly »

- [ ] Fait pour le mensuel
- [ ] Fait pour l'hebdo

### Étape 3.4 — Descriptions courtes (FR et EN)

- FR : « Blackout illimité, stats avancées et thèmes avancés. Temps d'écran complet. »
- EN : « Unlimited Blackout, advanced stats and advanced themes. Full Screen Time. »

Ne promets que ce qui est dans le build soumis. Les stats avancées (lot L10) et les thèmes avancés (lot L09) doivent être dans ce build. Sinon, la revue Apple peut refuser la description.

- [ ] Fait

### Étape 3.5 — Aucune offre d'introduction sur Pro

1. Ouvre chaque produit Pro, section **Offres d'introduction (Introductory Offers)**.
2. Elle doit être vide.

- [ ] Fait

### Étape 3.6 — Capture de revue, obligatoire pour chaque abonnement

Apple demande une capture du paywall pour chaque abonnement (`_HUB/store/subscription_metadata.md`, section 5). La capture doit montrer les 3 plans et les 4 prix, dans le build de la refonte.

**Pas encore faisable.** La capture existe seulement après le lot L08 (paywall à 3 plans). Prends-la à ce moment-là, pour les 4 produits.

- [ ] Fait (à faire après le lot L08)

## 4. Soumission

### Étape 4.1 — Vérifier les 4 produits

Chaque produit doit être complet : prix, nom FR et EN, description, capture de revue, durée, niveau.

À VÉRIFIER : le libellé exact du statut dans ta console (« Prêt à soumettre » ou équivalent).

- [ ] Fait

### Étape 4.2 — Tester en sandbox avant soumission

1. Installe le build TestFlight de la refonte.
2. Connecte-toi avec un compte testeur sandbox Apple. Chemin : **App Store Connect › Utilisateurs et accès › Sandbox › Testeurs**. À VÉRIFIER : le chemin exact.
3. Les pièges du sandbox sont à la section 9.

- [ ] Fait

### Étape 4.3 — Soumettre les 4 produits avec la version de la refonte

Chemin : **App Store Connect › WakeApp › version du build de la refonte › section des abonnements (In-App Purchases and Subscriptions)**.

1. Ajoute les 4 produits à cette version.
2. Soumets la version pour revue.

Tant que cette version n'est pas approuvée, les 4 produits ne se chargent pas en production.
À VÉRIFIER : les libellés exacts de la section et des boutons.

- [ ] Fait

### Étape 4.4 — Délai de revue

Aucun délai Apple n'est écrit dans les documents. Ne promets aucune date de mise en ligne avant que la revue ait répondu.

## 5. RevenueCat — produits et entitlements

Chemin : **RevenueCat (projet WakeApp) › Product catalog › Products**.
À VÉRIFIER : les libellés exacts dans RevenueCat.

### Étape 5.1 — Vérifier et ajouter les produits

1. Vérifie que `com.wakeapp.pro.monthly` et `com.wakeapp.pro.weekly` sont présents.
2. Ajoute `com.wakeapp.tier.pro.monthly` et `com.wakeapp.tier.pro.weekly` (New product, produits App Store, identifiant exact).
3. Si le produit hebdo God a été créé à l'étape 2.5, il doit aussi apparaître ici.

- [ ] Fait

### Étape 5.2 — Entitlement `premium` = God

Chemin : **Product catalog › Entitlements › `premium`**.

1. Il doit contenir **exactement** : `com.wakeapp.pro.monthly`, `com.wakeapp.pro.weekly`, `com.wakeapp.pro.yearly`.
2. Ne mets aucun produit Pro dedans.

Pourquoi : `premium` signifie God. Les versions installées le lisent. Ne le renomme pas et ne le supprime pas.

- [ ] Fait

### Étape 5.3 — Créer l'entitlement `pro`

1. Crée un entitlement, identifiant exact `pro`.
2. Attache : `com.wakeapp.tier.pro.monthly`, `com.wakeapp.tier.pro.weekly`, `com.wakeapp.pro.monthly`, `com.wakeapp.pro.weekly`, `com.wakeapp.pro.yearly`.

Pourquoi : un abonné God a tout ce que Pro débloque. Il doit donc aussi avoir `pro`.

Décision proposée, qui n'est pas dans le PLAN : l'annuel est dans `premium` **et** dans `pro`, pour que les abonnés annuels existants gardent God. À CONFIRMER par Timo.

- [ ] Fait

## 6. RevenueCat — offerings

Chemin : **RevenueCat › Product catalog › Offerings**.

### Étape 6.1 — Garder `default` pour les versions installées

1. `default` reste l'offering **courant** (« Current »). Ne change pas l'offering courant.
2. Ne garde dans `default` que les packages God. Garde leurs identifiants actuels (par exemple `$rc_monthly` et `$rc_weekly`) : ne les renomme pas.
3. Retire de `default` le package annuel (`$rc_annual`). Le produit annuel reste dans RevenueCat.
4. Aucun produit Pro dans `default`.

Pourquoi : les versions déjà installées lisent `default`. Si un produit Pro y apparaît, elles le vendent.
À VÉRIFIER : les identifiants exacts des packages actuels de `default`.

- [ ] Fait

### Étape 6.2 — Créer l'offering `tiers`

1. Crée une offering, identifiant exact `tiers`.
2. Ne la mets **pas** en « Current ».

- [ ] Fait

### Étape 6.3 — Ajouter les 4 packages dans `tiers`

| Identifiant du package | Produit |
|---|---|
| `god_monthly` | `com.wakeapp.pro.monthly` |
| `god_weekly` | `com.wakeapp.pro.weekly` |
| `pro_monthly` | `com.wakeapp.tier.pro.monthly` |
| `pro_weekly` | `com.wakeapp.tier.pro.weekly` |

Pourquoi : l'app lit le plan dans le début de l'identifiant (`god_` ou `pro_`). Une faute de frappe, et le plan est mal compris. Tout en minuscules, sans espace.

À VÉRIFIER : le type de chaque package (Mensuel, Hebdomadaire ou Personnalisé). Si RevenueCat refuse deux packages du même type dans une même offering, choisis « Personnalisé » pour ces packages et signale-le au lot L08.

- [ ] Fait

## 7. Supabase — vérifier la clé `revenuecat_tiers_offering_id`

Chemin : **Supabase (projet WakeApp) › SQL Editor**. Requête en lecture seule : elle ne modifie rien.

```sql
select
  config_key,
  config_value->>'revenuecat_tiers_offering_id' as offering_tiers,
  config_value->>'revenuecat_offering_id'        as offering_default
from public.app_configs
where config_key = 'premium';
```

Résultat attendu : une ligne, avec `offering_tiers` = `tiers` et `offering_default` = `default`.

- Aucune ligne : arrête-toi. La configuration `premium` n'existe pas dans cette base.
- `offering_tiers` vide : la migration du lot L01 n'est pas appliquée. **Ne l'ajoute pas à la main.** Demande à Claude (session L01).

- [ ] Fait

## 8. Google Play — seulement si l'app Android est publiée

Statut : d'après `docs/google_play_submission_packet.md`, l'Android n'est pas encore publié. Si c'est toujours le cas, coche « non concerné » et passe à la section 9.

- [ ] Non concerné (Android non publié)

**Si l'Android est publié :**

Chemin : **Play Console › Monétisation › Produits › Abonnements**. À VÉRIFIER : les libellés français exacts.

1. Crée le produit **God** avec deux base plans (formules) : **mensuel** à 12,99 € et **hebdomadaire** à 3,99 € (durée 1 semaine). Ajoute une offre d'essai gratuit de **14 jours**, pour les nouveaux clients, sur les deux base plans God.
2. Crée le produit **Pro** avec deux base plans : **mensuel** à 5,99 € et **hebdomadaire** à 1,99 €. Aucune offre d'essai.
3. Identifiants des produits Play : **À VÉRIFIER**. Le PLAN ne les fixe pas. Ne les invente pas.
4. S'il existe un annuel côté Play, retire-le de la vente. À VÉRIFIER.
5. Réglage d'upgrade / downgrade entre God et Pro : À VÉRIFIER (libellé exact dans Play Console).
6. Importe les produits dans RevenueCat, avec les mêmes entitlements qu'à la section 5 (`premium` = God, `pro` = Pro et God) et les mêmes packages qu'à la section 6 (`tiers` : 4 packages ; `default` : God seulement). Format de l'identifiant Play dans RevenueCat (souvent `produit:base_plan`) : À VÉRIFIER.

- [ ] Fait

## 9. Vérifications finales

Pièges du sandbox (PLAN §7.3 et §7.4) :

- Un abonnement mensuel sandbox dure quelques minutes seulement, puis il se renouvelle et s'arrête. Ce n'est pas un bug.
- L'essai ne se donne qu'une fois par groupe. Pour retester l'essai, il faut un autre compte sandbox.
- L'Apple ID qui paie n'est pas forcément le compte WakeApp qui reçoit l'accès. Vérifie le compte WakeApp connecté dans l'app.
- Les 4 comptes de test de Timo ont `premium_override` : le paywall y est masqué et ils sont God. Pour tester le gratuit ou Pro, utilise un autre compte, ou donne un `tier_override` à ce compte.

Checklist :

- [ ] Un build TestFlight de la refonte est installé.
- [ ] Le paywall affiche les bons prix pour chaque plan (sélecteur Pro / God) : Pro 5,99 € (mois) et 1,99 € (semaine), God 12,99 € (mois) et 3,99 € (semaine).
- [ ] Achat Pro mensuel en sandbox, avec un compte sans override : l'app affiche Pro.
- [ ] Upgrade Pro → God : l'app affiche God.
- [ ] Downgrade God → Pro : le changement prend effet au renouvellement, pas tout de suite.
- [ ] Annulation : l'accès reste ouvert jusqu'à la fin de la période déjà payée.
- [ ] Le webhook a bien écrit le plan. Requête en lecture seule :

```sql
select created_by, provider, product_id, status, tier, period_ends_at, updated_at
from public.billing_subscriptions
order by updated_at desc
limit 5;
```

  Attendu : `tier` = `pro` après un achat Pro, `god` après un achat God. Jamais vide. La colonne `tier` n'existe qu'après le lot L01.

- [ ] RevenueCat (Customers) : l'utilisateur sandbox a les bons entitlements actifs. Pro seul : `pro`. God : `premium` et `pro`.

## Annexe — points à vérifier

- Nom réel du groupe d'abonnement : « WakeApp Premium » ou « WakeApp Pro ».
- Prix actuel de `com.wakeapp.pro.monthly` : 2,99 € ou 7,99 €.
- Existence de `com.wakeapp.pro.weekly`.
- Nombre d'abonnés actifs par produit God et annuel. S'il reste un abonné réel, on s'arrête (étape 2.1).
- Sens des niveaux dans l'écran de classement : God au-dessus de Pro.
- Offre d'essai déjà en place sur le mensuel, et sa durée.
- Libellés exacts dans App Store Connect : sections, statuts, boutons, chemin du testeur sandbox.
- Délai de revue Apple : non indiqué dans les documents.
- Délai laissé aux abonnés pour accepter une hausse de prix : fixé par Apple, non indiqué dans les documents.
- Type de chaque package RevenueCat : Mensuel, Hebdomadaire ou Personnalisé.
- Identifiants exacts des packages actuels de `default`.
- Libellés exacts dans RevenueCat.
- État de la migration du lot L01 (`revenuecat_tiers_offering_id` dans `app_configs`).
- Android publié ou non. Identifiants des produits Play. Format de l'identifiant Play dans RevenueCat. Réglage d'upgrade / downgrade dans Play.
- Annuel rattaché à `premium` **et** à `pro` : décision proposée, à confirmer par Timo.
