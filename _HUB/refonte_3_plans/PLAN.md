# Refonte WakeApp — 3 plans (Gratuit / Pro / God)

> Fichier maître. Toute session qui travaille sur ce chantier le lit EN ENTIER avant
> son brief (`lots/Lxx_*.md`). Le **contrat technique (§4)** est figé : on ne le
> change pas dans un lot, on le change ici, et on prévient toutes les sessions.
> Inventaire vérifié dans le code le 09/10/2026. Le code fait foi : si un fait
> ci-dessous est faux, la session s'arrête et le signale.

---

## 1. La cible

L'app de base n'a plus que deux choses : **Temps d'écran** et **Blackout**. Tout le
reste n'est plus vendu comme limité, il est réservé au plan God.

| | Gratuit (défaut) | Pro | God (= premium actuel) |
|---|---|---|---|
| Temps d'écran (blocage d'apps et de sites, limites, pauses) | complet | complet | complet |
| Blackout | **1 session / jour, 30 min max** | illimité (fréquence et durée) | illimité |
| Rang + win streak | oui | oui | oui |
| Stats de base | oui | oui | oui |
| Stats avancées | — | **oui** | oui |
| Thèmes | thèmes de base | **+ thèmes avancés** | + thèmes avancés |
| Notes, To-Do, Habits, Schedule, Dashboard | — | — | **oui** |
| Widgets d'écran d'accueil | Blackout | Blackout | tous |
| Forme du menu | **menu de la mini-app Temps d'écran, Blackout en bas** | idem | **Control Center actuel** |

Passer God change la forme de l'app. Repasser en dessous de God la ramène au menu
Temps d'écran. **Les données des modules God ne sont jamais supprimées** : elles
sont masquées, et réapparaissent si l'utilisateur revient en God.

---

## 2. Ce que le code dit (faits qui changent le plan)

1. **Il n'y a pas de notion de plan.** Tout repose sur un seul booléen,
   `PremiumResolvedAccess.isPremiumUser` (`lib/core/models/premium_models.dart:53-57`).
   Pas de provider : chaque écran appelle `PremiumRepository().getRuntime()` ; chaque
   vérification fait 4 allers-retours réseau ; pas d'écoute RevenueCat, pas de
   rafraîchissement au retour dans l'app.
2. **Le serveur ignore les entitlements.** Le webhook RevenueCat
   (`supabase/functions/revenuecat-webhook/index.ts`, slug déployé `super-processor`)
   déduit `status` du seul type d'événement ; `entitlement_ids` est ignoré,
   `product_id` stocké mais jamais lu. **`CANCELLATION` coupe l'accès
   immédiatement** alors que la période payée court encore.
3. **Les tables billing ne sont pas dans les migrations.** `billing_subscriptions`,
   `user_entitlements`, `sync_launch_entitlements()` vivent dans des `.sql` à la
   racine (`supabase_p1_premium_constraints.sql`, `supabase_premium_foundation_v2.sql`,
   `supabase_premium_launch_controls_v3.sql`, `supabase_billing_revenuecat_v4.sql`).
4. **La limite gratuite Blackout n'a jamais été faite** (palier 2 de l'ancien plan).
   `canStartCeoSession` (`premium_repository.dart:191-218`) est encore
   **hebdomadaire**, durée max `0` = illimitée, et filtre sur `started_at` alors que
   la colonne s'appelle `start_time` → la requête échoue, `_countRows` renvoie 0,
   **la limite ne se déclenche jamais**. Le sélecteur de durée (15→240 min,
   `ceo_mode_screen.dart:63-75`) ne verrouille rien. Aucun test.
5. **Sur iOS, un Blackout ne se termine que si l'app est rouverte.** Le bouclier est
   posé par `ManagedSettingsStore` depuis l'app (`ios/Runner/AppDelegate.swift`),
   sans `DeviceActivitySchedule`. Une session gratuite de 30 min reste donc active
   indéfiniment si l'utilisateur ne rouvre pas l'app.
6. **Le menu actuel** = `lib/features/home/home_screen.dart` (2838 lignes) : grille de
   4 slots max parmi `Pareto`/`Habits`/`Calendar`/`ScreenTimeManager`, carte Dashboard
   toujours affichée, carte Blackout en dessous, tiroir à gauche, barre du haut
   (profil, pastille Pro, notes, streak). **Pas de barre d'onglets.**
7. **La mini-app Temps d'écran** = `lib/features/screen_time_manager/screen_time_manager_screen.dart` :
   en-tête « ‹ Screen Time » + bouton Home, carte « Bloquer apps et sites »
   (→ `/screen-time`, éditeur réel dans `lib/features/legacy/screen_time_screen.dart`),
   stats aujourd'hui / moyenne 7 j, tuiles Accès et Rang, deux cartes « bientôt »
   (Offline Together, Friends & Leaderboard). **Blackout n'y est pas accessible.**
8. **iOS n'a aucun écran de stats** (`/stats` non construit sur iOS,
   `lib/core/config/apple_review_compliance.dart:17-18`), et le pipeline de stats est
   largement mort : `AdvancedStatsRepository` ne garde rien en mémoire durable, les
   scores mélangent habits et tâches. Les « stats avancées » Pro sont donc **à
   construire**, pas à déverrouiller.
9. **Thèmes** : 5 presets (`lib/core/theme/theme_catalog.dart:138-260`), dont
   `modern_desert` et `royal_violet` payants via `app_configs.premium_themes`.
   Persistés dans `app_settings.theme_preset`. Risque : la contrainte
   `app_settings_theme_preset_check` n'autorise peut-être que les anciens ids.
10. **Rang et streak ne dépendent que de Blackout** (`refresh_user_gamification`,
    `supabase/migrations/20260817_rank_criteria_blackout.sql`). Ils restent dans la base.
11. **Couplages God → base à couper** : `TaskProvider` et `HabitProvider` sont créés
    au démarrage pour tout le monde (`lib/main.dart:94-95`) et enregistrent les
    notifications agenda/habits/tâches ; la liste blanche des deep links inclut les
    routes God (`lib/main.dart:147-170`) ; les widgets iOS todo/dashboard/habits ;
    la checklist first-run ; les points du profil.
12. **Onboarding** : `control_center_setup` (choix des modules, démos dashboard,
    thème) n'a plus de sens pour le plan de base. Sur iOS, la permission Temps
    d'écran n'est **pas** demandée pendant l'onboarding.

---

## 3. Décisions

### 3.1 Tranchées (techniques — Timo peut opposer un veto)

- **T1. L'entitlement RevenueCat `premium` reste et signifie God.** Les abonnés
  actuels et les versions de l'app déjà installées continuent de fonctionner sans
  rien faire. Nouvel entitlement `pro`. Les produits God sont rattachés à
  `premium` **et** à `pro` ; les produits Pro à `pro` seulement.
- **T2. Produits.** Les produits existants (`com.wakeapp.pro.monthly`,
  `com.wakeapp.pro.weekly`) deviennent les produits God (seul le nom affiché change
  dans App Store Connect ; un id produit ne se renomme pas). Nouveaux produits Pro :
  `com.wakeapp.tier.pro.monthly`, `com.wakeapp.tier.pro.weekly`. **Tous dans le
  même groupe d'abonnement** : God au niveau 1, Pro au niveau 2, pour que
  l'upgrade et le downgrade soient gérés et proratisés par Apple.
- **T3. Le serveur est la source de vérité du plan.** Fonction SQL
  `_wakeapp_tier(uid)` + RPC `get_my_access()`. Le webhook enregistre le plan à
  partir des `entitlement_ids`. Une annulation ne coupe plus l'accès avant la fin
  de la période payée.
- **T4. Côté client, un seul point d'entrée** : `EntitlementController`
  (ChangeNotifier, enregistré dans `main.dart`) qui expose `AccessTier tier` et
  `bool can(PaidFeature f)`. Le paywall s'ouvre avec une `PaidFeature`, plus avec
  une chaîne `reason`. `isPremiumUser` disparaît.
- **T5. Verrouillage côté client en v1.** ⚠️ Corrigé le 10/10 (relevé L01) : en
  prod `server_free_limits_enforced = **true**`. Les triggers de quota
  habits / tâches / notes (3 / 5 / 50) s'appliquent donc déjà à tout compte non-God,
  Pro compris (`_wakeapp_is_premium` = God). Sans effet pour le nouveau client, où
  ces modules sont fermés hors God ; seule l'erreur `P0001` doit rester gérée
  proprement. Suppression au nettoyage de base (L15), pas avant.
- **T6. Rang et win streak restent gratuits.** Le leaderboard n'est plus payant
  (il ne montre que rang et streak, gratuits) ; il reste caché sur iOS et en carte
  « bientôt » dans la mini-app.
- **T7. On garantit la fin d'un Blackout côté natif** (lot L07), sinon la promesse
  « 30 min max » du gratuit est fausse.
- **T8. Rétrogradation = masquer, jamais supprimer.** Notifications God annulées,
  widgets God retirés, données conservées. Un thème avancé revient au thème par
  défaut si le plan ne le permet plus.
- **T9. Le « mode lancement » disparaît.** `paywall_enabled = false` ne rend plus
  tout le monde premium, et le client n'appelle plus `sync_launch_entitlements`
  (qui faisait un UPDATE à chaque vérification). Les comptes `is_grandfathered`
  restent God via `_wakeapp_tier`.
- **T10. Les anciennes versions ne vendent jamais Pro.** Nouvelle offering
  RevenueCat `tiers` (4 packages), lue via une nouvelle clé
  `revenuecat_tiers_offering_id` que seules les nouvelles versions connaissent.
  L'offering `default` garde uniquement les packages God pour les versions déjà
  installées.

### 3.2 À trancher par Timo

| # | Question | Recommandation |
|---|---|---|
| D1 | Prix Pro et God, et où mettre l'essai gratuit | God = prix actuels (7,99 €/mois, 2,99 €/sem). Pro autour de la moitié. Essai 14 j sur **God seulement** : Apple n'accorde **qu'un seul essai par groupe d'abonnement**, autant qu'il montre l'app complète ; à la fin, l'utilisateur peut redescendre en Pro au lieu de partir. |
| D2 | Utilisateurs gratuits existants qui ont déjà des habits/tâches/notes | Données conservées et masquées + un écran unique d'explication à la mise à jour. |
| D3 | Contenu des « stats avancées » Pro | v1 sur nos propres données Blackout (`ceo_mode_sessions`) : historique semaine/mois/vie, heatmap, sorties anticipées, heures avant le prochain rang. Stats par app (rapport natif iOS) en v2. |
| D4 | Première activation de God | Lancer le choix des modules (écran déjà construit dans l'onboarding actuel) plutôt que poser 4 modules par défaut. |

**Réponses de Timo (09/10/2026) :**

- **D1 Prix** : Pro **5,99 €/mois**, **1,99 €/semaine** ; God **12,99 €/mois**,
  **3,99 €/semaine**. Pas d'annuel. Essai : rien de dit → on garde l'essai 14 jours
  déjà construit, **sur God seulement** (à confirmer par Timo, modifiable sans code
  puisque l'essai se règle dans App Store Connect).
- **D2 Existants** : quasi personne → données masquées, **pas d'écran d'explication**.
- **D3 Stats Pro** : v1 sur les données Blackout.
- **D4 Activation God** : l'utilisateur choisit ses modules (écran existant).
- **D5 Session abandonnée (10/10)** : elle compte pour **rien**, comme si elle
  n'avait pas eu lieu. Heures du rang : sessions terminées seulement (migration
  `20261010_4_rank_hours_completed_only.sql`, aucun rang ne change) ; win streak :
  déjà le cas ; stats (L10) : exclues de toutes les heures et de tous les totaux.
  **Migration appliquée en prod le 10/10.** Quota gratuit (L06) : une session
  abandonnée **consomme** quand même la session gratuite du jour (décision Timo).
- **D6 Autorisation Temps d'écran (10/10, test iPhone)** : aucune carte, tuile ni
  écran qui invite à autoriser. La demande Apple arrive quand l'utilisateur veut
  bloquer pour la première fois, depuis « Bloquer apps et sites » ou depuis
  Blackout. Pas de demande pendant l'onboarding.
- **D7 Menu latéral (10/10)** : l'icône utilisateur ouvre le menu latéral, comme
  avant ; Gratuit/Pro : Paramètres, Widgets, Stats. Stats n'est pas sur l'écran
  principal.
- **D8 Checklist d'entrée (10/10)** : de base = Temps d'écran + une session Blackout
  pour finir ; la partie modules God s'active au passage en God, sans les étapes
  Temps d'écran et Blackout.
- **D9 Un seul écran (10/10)** : l'accueil de base tient sans défilement, Blackout en
  bas ; les cartes « bientôt » en sortent.
- **D10 Exécution (10/10)** : les lots sont exécutés par des agents **Haiku**,
  l'orchestrateur coordonne et revérifie tout. Un lot qui rate deux fois ses gates
  peut repasser en Sonnet, avec l'accord de Timo.
- **D11 Pas de tests (10/10, Timo)** : « les tests c'est moi ». Les lots n'écrivent
  et ne lancent plus de tests, ne font plus de captures ni de builds simulateur.
  Seule vérification : `flutter analyze` (0 erreur, aucun nouveau warning), pour ne
  jamais livrer du code qui ne compile pas. Si une suppression casse la compilation
  d'un test existant, on corrige juste ce qu'il faut pour qu'il compile. Les gates
  « tests » et « captures » des briefs restants sont caduques ; Timo teste sur son
  iPhone et l'orchestrateur le prévient quand les modifications sont fusionnées.
- **D12 Temps d'écran en God (10/10, Timo : « évidemment »)** : Temps d'écran est
  toujours présent dans le Control Center God, non retirable. La checklist God ne
  contient pas la partie Temps d'écran (bloquer sa première app et son premier
  site), déjà faite dans la checklist de base.
- **D13 Publication (16/10, Timo)** : textes légaux de l'app en **tutoiement** (déjà le
  cas depuis L13) ; **pas de « control center »** dans la fiche App Store (sous-titre
  « Block apps. Build focus. » / « Moins d'écran, plus de focus ») ; copyright
  **« 2026 The CEO Company »**. Le responsable du traitement dans les textes légaux
  du site reste « Indy François, entreprise individuelle » (personne juridique).
- **D14 Onboarding (16/10, Timo)** : garder l'écran de choix du thème dans
  l'onboarding de base (L12b) ; ajouter une démo animée de Blackout après celle de
  Temps d'écran (L12c) ; le paywall d'onboarding reste où il était (vérifié :
  une fois par compte, à la première arrivée sur l'accueil, donc après
  l'inscription ; et dans le parcours de permissions Android, inchangé).
- **D15 Onboarding construit (01/11, Timo)** : « trop un tuto et pas l'utilisateur
  qui construit son app » ; ce qui dérange, « le monologue qui présente le menu et
  Blackout ». Les démos Temps d'écran et Blackout quittent l'onboarding de base ;
  l'utilisateur décide (objectif, pièges, thème) et chaque choix se pose dans un
  aperçu fidèle de son accueil, jusqu'au dévoilement. Pas d'étape de choix Blackout
  (« sauf 3 »). Paywall d'onboarding inchangé. Remplace la partie démos de D14.
  Brief : `lots/L19_config_construction.md`.
- **D16 Accès dans la config (20/11, Timo)** : les pièges choisis dans la config sont
  l'occasion de demander l'accès Temps d'écran / la protection Android tout de suite
  (étape `access` après `traps`) ; à la création du compte, les apps choisies sont
  bloquées **15 min par jour chacune**. Remplace D6 pour l'onboarding seulement.
  Brief : `lots/L26_pieges_bloques_15min.md`.
- **D17 Paywall (20/11, Timo)** : « trop long et monochrome » ; une seule page sans
  défilement (SE compris), hiérarchie claire, couleurs d'accent, modèle Opal. Logique
  d'achat inchangée. Brief : `lots/L27_paywall_un_ecran.md`.
- **D18 Blackout héros (20/11, Timo)** : sur l'accueil, Blackout prend toute la place
  libre avec une texture à part, et se lance depuis l'accueil (durée + appui long sur
  « Lancer »). Brief : `lots/L28_blackout_heros_accueil.md`.
- **D19 Finition visuelle (20/11, Timo)** : « sur le principe c'est bon, esthétiquement
  c'est cata » ; objectif réglable et plafonné, nom prérempli à l'inscription, carte
  Blackout et paywall refaits avec un but, des critères et des contraintes, rendus et
  revus avant livraison. Durées de Blackout : tous les quarts d'heure de 15 min à 4 h.
  Brief : `lots/L29_finition_visuelle.md`.
- **D20 Gestes et choix unique (21/11, Timo)** : sur la carte Blackout, un toucher ouvre
  l'écran comme avant et un appui maintenu sur le bouton lance la session ; la carte
  « Bloquer apps et sites » retrouve une taille en harmonie avec le résumé ; les apps à
  bloquer se choisissent une seule fois : sur iPhone, l'étape « pièges » disparaît et
  l'étape d'accès ouvre directement le sélecteur d'Apple (Android garde sa grille, qui
  est le choix) ; bouton principal de l'app refait (plus d'argent qui a l'air
  désactivé). Brief : `lots/L30_gestes_harmonie.md`.
- **D21 Pro d'abord, accueil d'une seule matière (22/11, Timo)** : Pro (3,99 €) est l'offre
  à vendre, God (12,99 €) sert de contraste : le paywall s'ouvre sur Pro et montre les deux
  prix. L'accueil « ne s'accorde pas » : les cartes Temps d'écran partagent désormais une
  seule matière (`HomeCardStyle`), tuiles natives comprises. Brief :
  `lots/L31_harmonie_accueil_pro_d_abord.md`.
- **D22 Blackout dans le thème (22/11, Timo)** : « l'harmonisation j'aime pas » ; le défaut était
  la carte Blackout, étrangère au reste et figée quel que soit le thème. Les anciens blocs
  reviennent à L30 ; Blackout est reconstruite depuis le thème (verre, accent, touche
  principale). Essai 14 j ajouté au Pro mensuel (ASC, 175 pays). Brief :
  `lots/L32_blackout_du_theme.md`.

---

## 4. Contrat technique (figé avant dispatch)

### 4.1 Serveur (lot L01)

```sql
-- billing_subscriptions : nouvelle colonne
tier text check (tier in ('pro','god'))          -- null = pas d'abonnement payant
-- user_entitlements : nouvelle colonne
tier_override text check (tier_override in ('pro','god'))
-- premium_override = true reste lu comme 'god' (comptes fondateur existants)
-- is_grandfathered = true reste lu comme 'god'

_wakeapp_tier(p_user uuid) returns text           -- 'free' | 'pro' | 'god'
  -- max de : abonnement (status active|trialing, OU canceled avec période non échue),
  --          tier_override non expiré, premium_override non expiré (= god),
  --          is_grandfathered (= god)

get_my_access() returns jsonb  security definer   -- RPC, un seul aller-retour
  -- { "tier": "free|pro|god", "source": "subscription|override|grandfathered|none",
  --   "expires_at": timestamptz|null }

-- Webhook : tier = 'god' si 'premium' ∈ entitlement_ids, sinon 'pro' si 'pro' ∈
-- entitlement_ids, sinon repli sur product_id (table de correspondance en dur).
-- CANCELLATION : garder l'accès jusqu'à expiration_at_ms.
-- _wakeapp_is_premium(uid) := _wakeapp_tier(uid) = 'god'  (compat triggers existants)
```

Migrations : `20261010_1_billing_baseline.sql` (reconstruit l'existant, non appliquée
en prod car identique), `20261010_2_access_tiers.sql` (**appliquée le 10/10/2026**),
`20261010_3_lock_is_premium.sql` (ferme `_wakeapp_is_premium` à l'API). Webhook
`super-processor` **v19 déployé le 10/10/2026**. Détail et journal :
`docs/SERVER_ACCESS_TIERS.md`. **Rien n'est appliqué en production sans que Timo
ait vu le SQL et dit oui.**

Précisions apportées par L01 (font partie du contrat) :
- l'expiration de `tier_override` est `premium_override_expires_at` (pas de colonne
  dédiée) ;
- `_wakeapp_access(uuid) → jsonb` est la fonction interne ; elle et `_wakeapp_tier`
  ne sont **pas** appelables depuis l'API (on ne sonde pas le plan d'un autre uuid) ;
- `tier` nul sur un abonnement payant ⇒ repli sur le `product_id` ;
- `PRODUCT_CHANGE` ne fait que **monter** le plan ; une descente attend le `RENEWAL` ;
- les événements hors cycle de vie (`TEST`, `TRANSFER`…) n'écrivent rien ;
  `SUBSCRIPTION_PAUSED` garde l'accès jusqu'à la fin de période.

### 4.2 Client (lot L02)

```dart
// lib/core/access/access_tier.dart
enum AccessTier { free, pro, god }                    // l'ordre compte : free < pro < god
extension on AccessTier { bool atLeast(AccessTier t) => index >= t.index; }

// lib/core/access/paid_feature.dart
enum PaidFeature {
  blackoutUnlimited(AccessTier.pro),
  advancedStats(AccessTier.pro),
  advancedThemes(AccessTier.pro),
  notes(AccessTier.god),
  tasks(AccessTier.god),
  habits(AccessTier.god),
  schedule(AccessTier.god),
  dashboard(AccessTier.god),
  godHomeWidgets(AccessTier.god);
  const PaidFeature(this.requiredTier);
  final AccessTier requiredTier;
}

// lib/core/access/entitlement_controller.dart
class EntitlementController extends ChangeNotifier {
  AccessTier get tier;
  bool can(PaidFeature f);            // tier.atLeast(f.requiredTier)
  Future<void> refresh();             // RPC get_my_access ; cache par uid
  // écoute Purchases.addCustomerInfoUpdateListener + retour au premier plan ;
  // juste après un achat, le tier vient des entitlements RevenueCat actifs
  // (fenêtre de grâce, scopée à l'uid) le temps que le webhook arrive.
}

// lib/core/access/blackout_policy.dart  (lot L06)
// Gratuit : app_configs.blackout_free_daily_sessions (défaut 1),
//           app_configs.blackout_free_max_minutes (défaut 30). Pro/God : aucune limite.

// Paywall (lot L08)
Future<void> showPaywall(BuildContext context, {PaidFeature? feature});
// présélectionne feature.requiredTier ; sans feature, présélectionne God.
```

Clés `app_configs` : **ajout** `blackout_free_daily_sessions`,
`blackout_free_max_minutes`, `pro_themes` (remplace `premium_themes`),
`revenuecat_tiers_offering_id` ; **retrait
côté client** de `focus_free_*`, `ceo_free_weekly_limit`,
`ceo_free_max_duration_minutes`, `habits_free_limit`, `tasks_free_limit`,
`notes_free_limit` (les modules God n'ont plus de quota, ils sont fermés ou ouverts).

### 4.3 Navigation (lots L05 et L11)

- `/home` affiche `BaseHomeScreen` si `tier < god`, le Control Center actuel si
  `tier == god`. La bascule se fait à chaud quand le plan change.
- Une seule table `requiredTierForPath` dans le routeur : `/tasks`, `/habits`,
  `/calendar`, `/notes`, `/dashboard`, `/event-types` → God. Une route God demandée
  sans le plan (lien, notification, widget) redirige vers `/home` puis ouvre le
  paywall sur la bonne `PaidFeature`.
- Nouvelle route `/insights` (stats, lot L10). L'entrée est posée par L05.

### 4.4 Boutiques (lot L03, exécuté par Timo)

Groupe unique, 4 produits : God mensuel 12,99 € / hebdo 3,99 € (produits
existants `com.wakeapp.pro.monthly` / `com.wakeapp.pro.weekly`, renommés à
l'affichage), Pro mensuel 5,99 € / hebdo 1,99 € (`com.wakeapp.tier.pro.monthly` /
`com.wakeapp.tier.pro.weekly`, nouveaux). Essai 14 jours sur les deux produits God.

RevenueCat : entitlements `premium` (= God, produits God) et `pro` (produits Pro
**et** God). Nouvelle offering **`tiers`** avec 4 packages aux identifiants
**`god_monthly`, `god_weekly`, `pro_monthly`, `pro_weekly`** — le client déduit le
plan d'un package de ce préfixe. Clé `app_configs` `revenuecat_tiers_offering_id =
'tiers'`. L'offering `default` ne garde que les packages God (versions installées).

### 4.5 Traductions

`lib/core/providers/language_overrides.dart` contient un bloc vide par lot, en
`'en'` **et** en `'fr'` :

```dart
    // >>> L05 base-home
    // <<< L05
```

Un lot n'écrit **que** dans son bloc (même clés en EN et FR, test
`test/translation_keys_test.dart`). C'est ce qui permet de fusionner les lots
parallèles sans conflit. ⚠️ Ne jamais ajouter de clé en fin de fichier : on tombe
dans la table `'zh'`.

### 4.6 Branches et dossiers

- `~/ceo_os-refonte` : worktree de la branche d'intégration `refonte/3-plans`.
  **C'est le dossier où Timo construit l'app pour son iPhone** ; seul
  l'orchestrateur y travaille (fusions), et jamais pendant que Timo y construit.
- `~/ceo_os-lots` : worktree **partiel** (sans `_HUB/marketing/` ni `marketing/`,
  3,6 Go de moins) où les lots s'exécutent, **un seul à la fois** (décision Timo) :
  1. au départ, le lot vérifie que l'arbre est propre, puis crée sa branche depuis
     la pointe d'intégration : `git checkout -b lot/Lxx-slug refonte/3-plans` ;
  2. il commit sur cette branche, ne pousse pas, ne fusionne pas, et laisse le
     dossier sur sa branche ;
  3. l'orchestrateur revérifie toutes les gates, puis fusionne dans
     `refonte/3-plans` depuis `~/ceo_os-refonte`.

---

## 5. Les lots

| Lot | Titre | Modèle | Vague | Dépend de | Livrable |
|---|---|---|---|---|---|
| L01 | Serveur : modèle de plans (SQL + webhook) | Sonnet | 1 | — | migration `access_tiers`, webhook qui lit les entitlements et corrige l'annulation, RPC `get_my_access` ; état de la prod relevé avant |
| L03 | Runbook boutiques (ASC + RevenueCat + Play) | Haiku | 1 | D1 | `docs/TIERS_STORE_RUNBOOK.md`, puis exécution par Timo |
| L04 | Nettoyage du code mort | Haiku | 1 | — | écrans legacy orphelins (`app_modules`, `biannual_report`, `rewards`), `launcher/`, restes Focus côté Dart ; liste d'appelants validée par Timo avant suppression |
| L02 | Client : fondation des plans | Sonnet | 1b | L04 | `lib/core/access/*`, tous les gates existants migrés vers `PaidFeature`, `isPremiumUser` supprimé, tests |
| L05 | Accueil de base + bascule de forme | Sonnet | 2 | L02 | `/home` = Temps d'écran + Blackout en bas (gratuit/Pro), Control Center (God), bascule à chaud, entrée vers `/insights` |
| L06 | Blackout gratuit : 1 / jour, 30 min | Sonnet | 2 | L02 | fenêtre quotidienne, bug `start_time`, sélecteur verrouillé au-delà de 30 min, tests avec horloge injectée |
| L08 | Paywall 3 plans | Sonnet | 2 | L02 | sélecteur Pro/God, packages filtrés par plan, tableau 3 colonnes, upgrade Pro→God, tests paywall mis à jour |
| L09 | Thèmes avancés (Pro) | Haiku | 2 | L02 | `pro_themes`, verrous dans profil et onboarding, contrôle de la contrainte `theme_preset` en prod |
| L10 | Stats de base + avancées | Sonnet | 2 | L02, D3 | écran `/insights` sur `ceo_mode_sessions`, partie avancée réservée à Pro |
| L07 | Fin de Blackout garantie côté natif | Sonnet | 3 | L06 | iOS : `DeviceActivity` planifie la levée du bouclier ; Android : équivalent |
| L11 | Verrouillage des surfaces God | Sonnet | 3 | L05 | garde de route, notifications God conditionnelles, widgets, points du profil, rétrogradation propre |
| L12 | Onboarding refondu | Sonnet | 3 | L05, L08, D4 | parcours de base court (permission Temps d'écran tôt), checklist first-run par plan, setup God à la 1ʳᵉ activation |
| L13 | Textes, légal, fiche store, notes App Review | Haiku | 3 | L08 | CGU, description, notes de review, « Nouveautés » |
| L14 | Recette intégrale + build TestFlight | Sonnet + Timo | 4 | tous | matrice gratuit / Pro / God / upgrade / downgrade / expiration / restauration, en simulateur et en sandbox |
| L15 | Nettoyage de la base (différé) | Sonnet | après stabilisation | L14 | triggers de quota morts, `focus_sessions`, clés de config retirées |

**Avancement :** L03 ✅ vérifié et fusionné (10/10) · L01 ✅ vérifié et fusionné (10/10) ·
L04 ✅ vérifié et fusionné (10/10), **partiel par décision de Timo** : launcher retiré
(copie dans `_HUB/refonte_3_plans/archive/launcher/`), libellé de profil passé sur
Blackout ; gardés volontairement : `app_modules_screen`, `biannual_report_screen`,
`rewards_screen`, `habit_stats_page` et l'ancienne présentation de
`legacy/screen_time_screen.dart` (« dans le doute, on ne supprime pas »). Ne pas
re-proposer leur suppression sans raison nouvelle. ·
L02 ✅ vérifié et fusionné (10/10) : `lib/core/access/` en place, 29 usages de
`PaidFeature`, plus aucun `isPremiumUser` ; widget `todo` désormais God, leaderboard
libre ; état après L02 : 0 erreur, 15 warnings, 88 infos, **445 tests verts**. ·
L05 ✅ vérifié et fusionné (10/10) : `/home` = `HomeLandingDuties(HomeEntry)` —
`BaseHomeScreen` (hub Temps d'écran + Blackout fixé en bas) en Gratuit/Pro,
Control Center en God, écran neutre tant que le plan n'est pas résolu ; captures
dans `_HUB/refonte_3_plans/captures/` ; **474 tests verts**, plus aucun texte en dur sur l'accueil (test en français). Suites confiées à
L11 (retours, délai maximal, code mort) et L12 (raccourcis, étape first-run). ·
L06 ✅ vérifié et fusionné (10/10) : `BlackoutPolicy` (jour local, session comptée
dès son démarrage), roue verrouillée au-delà de 30 min, refus clair hors ligne,
dates écrites avec leur fuseau (`start_time` est `timestamptz`), `PremiumRepository`
supprimé ; **528 tests verts**. ·
L05b ✅ vérifié et fusionné (10/10) : accueil de base sans défilement (Bloquer,
résumé natif seulement si l'accès est accordé, Rang, Blackout en bas), menu latéral
partagé `SideMenu` (Gratuit/Pro : Paramètres, Widgets, Stats → `/insights` ; God :
idem + modules), autorisation demandée au premier « Bloquer » (refus ⇒ dialogue
« Ouvrir Réglages »), plus de détour par `/screen-time-setup` ; **560 tests verts**. ·
L12a ✅ vérifié et fusionné (10/10) : entrée = Temps d'écran (usage, app, site, rang)
puis Blackout (ouverture, session) ; chapitre God (habits, tâches, événements,
arrivée dashboard) réarmé au passage en God, sans étape Temps d'écran ni Blackout ;
clé `first_run_tier` ; **577 tests verts**. ·
L08 ✅ fusionné (10/10, vérifié par `flutter analyze` seulement — D11) : paywall
Pro | God (présélection par `PaidFeature`, packages `god_*`/`pro_*` de l'offering
`tiers`, essai sur God seulement, « Ton plan actuel », comparatif 3 colonnes),
plein écran d'onboarding via `showPaywall(fullScreen: true)`,
`BillingService.initialize()` appelé au démarrage, `premium_models.dart` et
`premium_gate_dialog.dart` supprimés. Reste : G8 de `GATES.md` vérifie encore
l'ancien runbook (à reprendre en L13). ·
L09 ✅ fusionné (10/10, `flutter analyze` seulement) : `isThemeAvailable`, badge
« Pro » + cadenas + paywall dans le profil, badge dans l'onboarding, retour à
`carbon_system` quand le plan ne permet plus le thème (`ThemeProvider.followPlan`),
`proThemes` fermé par défaut (`royal_violet`, `modern_desert`), cache local hors
ligne. Note : 3 assertions de `test/access/access_config_test.dart` attendent
encore un défaut vide (tests non lancés, D11). ·
L10 ✅ fusionné (10/10, `flutter analyze` seulement) : `/insights` (base : temps
d'écran si accès accordé, rang, série, 7 j Blackout terminé ; avancé Pro/God :
30 j, heures du rang = Blackout terminé + Focus historique, heures avant palier,
8 semaines, carte 12 semaines, sorties anticipées, meilleure heure ; verrouillé
flouté + paywall). Ancien `stats_screen.dart` gardé, plus lié à aucun menu.
**Constat L10 : la prod n'avait jamais appliqué `20260817_rank_criteria_blackout`**
(Bronze exigeait encore une session Focus) → migration
`20261010_5_rank_criteria_blackout_live.sql` **appliquée en prod le 10/10 avec le oui de Timo** (vérifiée : Bronze = 1 session Blackout terminée, heures = sessions terminées). ·
L07 ✅ fusionné (10/10, `flutter analyze` + compilation iOS) : iOS — store nommé
`ceo_blackout` partagé app/extension, activité `ceo_blackout_activity` planifiée
jusqu'à la fin (≥ 15 min), levée par `FocusActivityMonitorExtension.intervalDidEnd`,
annulée par une sortie anticipée ; Android — fin **passive** (le moteur ignore le
bouclier après `endsAt`), pas d'alarme (manifeste hors lot). **Android : la
compilation APK échoue déjà à cause de `flutter_timezone` 1.0.8** (incompatible avec
la chaîne actuelle, préexistant) → à corriger avant toute publication Android, avec
l'alarme de fin. Protocole de vérification iPhone dans le rapport L07 (§7 du
journal de Timo). ·
L11 ✅ fusionné (10/10, `flutter analyze` seulement) : table `requiredFeatureForPath`
(`/tasks`, `/habits`, `/calendar`, `/event-types`, `/notes`, `/dashboard`,
`/biannual-report`, `/app-modules` → God ; redirection `/home?paywall=<feature>`),
`GodSurfaces` branche/coupe les notifications agenda/tâches/habits selon le plan,
widgets God « Disponible avec God », POINTS seulement en God, retours via
`goToScreenTimeHome`, délai max 6 s à la première résolution, D6 sur le résumé
natif God, code mort retiré. ·
L12 ✅ fusionné (10/10, `flutter analyze` seulement) : onboarding de base = intro
narrée → démo Temps d'écran → (Android : permissions) → compte → paywall plein
écran ; aucune demande d'autorisation iOS (D6). Activation God (`GodSetup`, déclenchée
par `FirstRunPage` au passage en God ou au lancement si déjà God sans centre
configuré) = choix des modules avec Temps d'écran fixe et non retirable (D12),
confirmation, démo dashboard, widgets. Étapes mortes et leurs fichiers retirés ;
`setup_completed` = onboarding terminé (plus « centre configuré »). Orphelins gardés
(règle « dans le doute ») : `theme_picker_screen.dart`, `control_center_empty_state.dart`,
route `/screen-time-setup`. **À faire pour Android** : déplacer ses permissions au
premier blocage comme iOS, avec la réparation du build (`flutter_timezone`) et
l'alarme de fin Blackout. **Tests (D11)** : non maintenus depuis le 10/10, plusieurs
attentes sont devenues fausses (first_run, guest_adoption, setup_resume, access_config). ·
L13 ✅ fusionné (10/10, `flutter analyze` seulement) : CGU et confidentialité de
l'app à jour (3 plans, essai God, changements de plan, annulation 24 h, données
Temps d'écran sur l'appareil, Resend pour les codes de connexion), fiche App Store
FR/EN (`_HUB/store/listing_copy.md`), notes de revue
(`docs/store_review_notes_and_disclosures.md`), patchs du site
(`docs/legal_pages_patches.md`), « Hors-ligne » et `SoonTag` traduits. Fichiers
store périmés gardés (règle « dans le doute »), à ne pas coller :
`_HUB/store/review_notes.md`, `subscription_metadata.md`, `app_privacy_labels.md`,
`asc_remaining_checklist.md`, `real_device_test_checklist.md`, `screenshots_checklist.md`,
`CHANGELOG_1.2.0.md`. Ajout : **L16** (≈ 120 textes visibles encore en dur, risque
Apple 2.1a). ·
L16 ✅ fusionné (10/10, `flutter analyze` seulement) : 325 clés L16 (en = fr), connexion,
éditeur de blocage, famille, modèles d'habitudes, tâches, événements, série, profil,
démos ; `SoonTag.label` obligatoire. Reste (→ L16b) : écrans vus en Gratuit
(`ceo_mode_screen`, `rank_screen`, `manage_blocked_item_sheet`, `blocked_token_views`,
`screen_time_hub`) puis God (`calendar_screen`, `habits_screen`, `notes_screen`,
`tasks_screen`, `task_importance_theme`, `dashboard_intro_screen`,
`notification_settings_screen`). Libellés FR plus longs : débordements possibles dans
les démos, à vérifier en recette. ·
L16b ✅ fusionné (10/10, `flutter analyze` seulement) : rang (exigences typées, plus
de logique sur le texte), feuille de blocage, « Selected app/website », tâches
(« À faire », importance), agenda, habitudes, notes, démo du dashboard ; corrigé :
`task_detail_sheet` affichait « tasks overdue » (clés inexistantes). Changements de
libellé anglais : « Sleeping » → « Asleep », limite 0 = « Always blocked ». Reste en
dur, à décider : titre par défaut d'une note « Untitled » (persisté), importance
dans les widgets iOS et 2 démos, quelques dates sans locale, unités « 15m » de
Blackout. **Tout le code de la refonte est fusionné.** ·
L16c ✅ fusionné (16/10, `flutter analyze` seulement) : importance des tâches localisée
(démos, widgets), « À faire » au lieu de « To-Do » en français (app et widget iOS),
dates localisées (stats d'habitude, famille), durées Blackout « 15 min » en français,
« Sans titre » pour une note sans titre (affichage seulement), widget Habitudes
« Fait / À faire », widget Dashboard « Tableau de bord ». Reste cosmétique : « 30m »
dans les durées de tâches en français. ·
L12b ✅ fusionné (16/10, `flutter analyze` seulement) : `SetupStep.themePicker` rétabli,
parcours de base intro → démo Temps d'écran → thème → permissions (Android) ; les
transitions se lisent dans `ControlCenterPath.steps` (plus de second ordre figé) ;
thème enregistré dans `_propagateConfigToHome()` comme avant L12. Trouvé à la
revérification : le thème choisi par un **invité** était perdu à l'inscription (déjà
le cas avant la refonte) ; il passe maintenant par `setPendingOnboardingSetup`
(SharedPreferences, relu à la connexion) et `saveOnboardingSetup` n'écrit plus les
réponses vides. ·
L12c ✅ fusionné (16/10, `flutter analyze` seulement) : `BlackoutDemo` (6 phases :
roue sur 30 min, Démarrer, confirmation, séance 30:00, demande de sortie, cadran
10:00 ; lignes « Tout passe au noir, sauf l'essentiel. » · « Pour en sortir :
attendre. »), canevas 800 pt (écran de réglage plus haut), `SetupStep.blackoutDemo`
entre la démo Temps d'écran et le thème. Revérification : les deux étapes de démo
dupliquaient leur écran ⇒ une seule `DemoIntroStep(demo:)`. Rien n'est noirci dans
l'app pendant une séance (le blocage est celui du système) : seule la ligne le dit. ·
L17 ✅ fusionné (16/10, `flutter analyze` seulement ; Swift relu ligne à ligne, non
compilé) : le hub s'affiche tout de suite (plus d'indicateur ni d'attente réseau,
dernière valeur connue par compte via `UserScopedPrefs`, tirets sinon) ; lectures en
parallèle, `syncNativeState` après l'affichage ; dernier « accordé » retenu par
appareil, `ScreenTimeSetupController` initialisé au lancement (`lazy: false`) ; cadre
Flutter des deux tuiles sous le rapport natif ; extension : Aujourd'hui en `.daily`,
moyenne 7 j sur les jours actifs, libellés et durées en français par l'App Group
(`screen_time_language`), statut d'autorisation observé, plus de « grant access »
(D6). Rang absent = le plus bas (`sleeping`), plus Bronze. Reste hors de notre main :
le temps de calcul de l'extension d'Apple. À reprendre : `insights_screen.dart`
utilise encore le résumé natif sans cadre.
L18 ✅ fusionné (01/11, `flutter analyze` + APK release construit ; testé par Timo
sur Android) : `flutter_timezone` 5.1.1 (`TimezoneInfo.identifier`), APK release
signé clé debug sans `android/key.properties` (Play refuse ces paquets). Bug Android
corrigé : l'étape permissions de l'onboarding poussait `/setup`, refusé sans compte
par le routeur → intro → config → étape permissions → `/setup`, en boucle. L'étape
`SetupStep.permissions` disparaît des deux parcours (parité D6) : le premier « Bloquer
apps et sites » ouvre `/setup?origin=screen-time` (Blackout avait déjà sa demande).
L'écran des permissions n'ouvre plus le paywall : celui de l'onboarding reste à la
première arrivée sur l'accueil, une fois par compte, sur les deux plateformes
(Timo, 01/11 : « on garde le paywall à l'onboarding »). Reste pour Play : écran
d'explication accessibilité exigé par Google (à vérifier), alarme de fin Blackout,
clé d'envoi + AAB, déclarations Play Console, Google Sign-In Android, RevenueCat.
L19 ✅ fusionné (01/11, `flutter analyze` seulement ; exécutant Haiku, relu par
l'orchestrateur) : D15. Parcours de base `intro → goal → traps → themePicker →
reveal`. L'intro finit par « Assez parlé. On construit ton app, {prénom}. » ;
objectif (30 min / 1 h / 2 h sous le temps déclaré, sinon 15 min) ; 8 pièges en
tuiles de couleur (aucun asset) qui volent dans la carte de blocage ; Blackout se
pose à l'étape thème sans ligne ; dévoilement « Voilà ton app » → `_finish()`.
Aperçu `YourAppPreview` construit avec les vrais widgets de l'accueil
(`BaseHomeTopBar`, `ScreenTimeBlockCard`, `PrivateScreenTimeFrame`,
`BlackoutEntryCard`), canevas 390×560. Narrateur borné à 18 % de l'écran (100–210).
Choix gardés dans `ControlCenterSetupStore` (`onboarding.daily_target_minutes.v1`,
`onboarding.traps.v1`, dans `scopedKeys`), local seulement. Accueil : légende
« Objectif : 3 h » sous le résumé ; écran de blocage : « Tes pièges : … » tant que
rien n'est bloqué, et présélection Android. Supprimés : démos d'onboarding
`BlackoutDemo` (1 081 lignes), `demo_intro_step.dart`, `screenTimeDemo` /
`blackoutDemo`, clés mortes. **Ouverts** : prénom absent de l'en-tête (l'accueil réel
n'en a pas) ; tuile Rang absente de l'aperçu ; sur iPhone la légende d'objectif
n'apparaît qu'avec l'accès Temps d'écran (le résumé est masqué avant, D6) ; prénom
et heures non gardés entre deux lancements (reprise à l'intro) ;
`AppThemePreset.subtitle` devenu mort ; tests de l'ancien parcours périmés (D11).
L20 ✅ fusionné (01/11, `flutter analyze` + APK release construit, donc Kotlin
compilé ; exécutant Haiku, corrigé par l'orchestrateur) : audit C1/C2/C3/C6/F1/F2/
F4/F5/G1. Essentiels du Blackout par rôle (`SystemPackages.kt`, en cache) :
WakeApp, lanceurs, composeurs par défaut et système, `com.android.phone` /
`com.android.server.telecom`, écrans d'appel (`InCallService`), SMS par défaut,
horloge (`SHOW_ALARMS`) et propriétaire de la prochaine alarme, calendrier
(`INSERT` événements). **Écartés exprès** : `SENDTO smsto`, `DIAL tel`, `SET_ALARM`
(laissaient passer WhatsApp, les VoIP, peut-être l'app Google). Cache invalidé par
un receveur enregistré par le service (paquets + prochaine alarme ; un receveur de
manifeste ne reçoit plus ces diffusions depuis Android 8). Autorisé = service coché
ET connecté ; `startCeoShield` refuse sinon (`service_disconnected`), session gratuite
non consommée ; notification + bandeau si le service tombe pendant un Blackout.
Superposition supprimée (fenêtre d'accessibilité) ; accès à l'utilisation demandé à
la première limite d'app seulement. `/setup` = écran d'explication Play (ce qui est
lu, à quoi ça sert, sur l'appareil, aide « paramètres restreints »), seul chemin
vers l'accessibilité (premier blocage, Blackout, éditeur) ; revérifie 4 s au retour.
`android_protection_disclosure.dart` et `PermissionReturnCoordinator.kt` supprimés.
Notifications : repli approximatif sans alarme exacte, chaque notification protégée.
**À relire par Timo** : les textes de l'écran d'explication engagent la déclaration
Play. Restent L21 (sélecteur, limites sites, filtre adulte, comptage), L22
(détection, multi-fenêtres, Focus, types d'événements G2), L23 (iOS).
L21 ✅ fusionné (01/11, `flutter analyze` + APK release construit ; exécutant Haiku,
corrigé par l'orchestrateur) : audit B1/B5/D1/D2/D3. Sélecteur : toute app avec une
icône de lancement, préinstallée comprise (exclus : WakeApp, lanceurs, composeur,
Paramètres, via `SystemPackages.pickerExcluded`). Catégories dynamiques
(`ApplicationInfo.category` : social, game, video, audio, news, productivity ;
`category:<clé>` côté Dart, clé nue côté natif ; une app installée plus tard est
couverte ; jamais les essentiels ni les Paramètres) ; `l16_category_entertainment`
retirée (pas d'équivalent Android). Limites rangées par type (`package_limits`,
`website_limits`, `category_limits`). Filtre adulte natif : `assets/adult_domains.txt`
(**208 domaines écrits de mémoire, non vérifiés contre une liste reconnue**) +
termes `porn`/`xvideos`/`xnxx`/`xhamster` + label `xxx`. Limites des apps comptées
par `queryEvents` depuis minuit (`AppUsageClock`, passe toutes les 15 s, app au
premier plan prolongée en direct) ; **correction orchestrateur** : une app au premier
plan sans événement du jour n'est plus comptée depuis minuit (blocage à tort d'une
app à peine ouverte). Notifications natives « Plus que N min » / « Limite atteinte »,
une fois par jour, langue de l'app (`syncScreenTimeLanguage` désormais appelé sur
Android aussi, `language_provider.dart`). Accès à l'utilisation retiré → dernière
décision gardée + carte « Les limites sont en pause ». Navigateurs ajoutés (Vivaldi,
Chrome Bêta/Dev/Canary, Firefox Bêta/Nightly, Tor, Opera GX, Yandex, Ecosia), barre
d'adresse par identifiant de vue, acceptée en bas. Restent : tests Kotlin
`BlockPolicyRepositoryTest` périmés (D11) ; « temps restant » de l'éditeur lu dans les
journaux Dart, pas le compteur natif.
L22 ✅ fusionné (01/11, `flutter analyze` + APK release construit ; exécutant Haiku,
relu par l'orchestrateur) : audit A1/A2/B2/B3/B4/G2/H. Détection sur la fenêtre active
et toutes les autres fenêtres d'app visibles (écran partagé, picture-in-picture) ;
politique en cache relue seulement au changement de préférence observée, de jour ou
à la fin d'un Blackout (deux clés manquaient à l'écouteur : `adult_shield_active`,
`ceo_shield_ends_at`) ; limites et lecture de la politique hors fil principal ; un seul
parcours de l'arbre par navigateur ; `notificationTimeout = 100`. Écran de blocage
FR/EN (langue de l'app), son de l'app recouverte mis en pause (focus audio). Plus de
« Focus Protection » ; clés Focus nommées retirées. Service limité aux événements de
fenêtre (plus de saisie, sélection ni focus). Code mort retiré (`BlockingLogger`,
layouts orphelins, méthodes du canal sans appelant). Temps du jour lu dans le natif
(`getTodayUsage`) pour l'éditeur. **Restent** : `blocking_debug_screen.dart` et sa route
(appel natif retiré, suppression à valider par Timo) ; tests Kotlin qui ne compilent
plus depuis L20 (Focus) ; 73 clés `focus_*` mortes dans les tables de base ;
`persistWebsiteUsage` écrit à chaque évaluation d'un navigateur limité.
Écran de débogage du blocage supprimé (01/11, accord de Timo). ·
L23 ✅ fusionné (01/11, `flutter analyze` ; **Swift relu, non compilé** : la plateforme
iOS 26.2 a été supprimée par erreur de la machine pendant le ménage du disque, à
réinstaller) : l'accueil passe le vrai réglage du bloqueur porno à chaque
synchronisation (`adultShieldEnabled` obligatoire dans le coordinateur, repli
« présence du marqueur » retiré) — il coupait le bloqueur sur iOS **et** Android ;
pauses iOS dans un store `classic_pause`, appliquées et levées par l'extension sur
`classic_rest_activity_*`, retenues pendant un Blackout, au pas de la minute. Clés
de l'App Group écrites deux fois (app et extension, aucun fichier partagé entre les
cibles). ·
Relecture indépendante de L18 à L22 (01/11) : 18 constats → L24a (Flutter) et L24b
(natif Android). ·
L24a ✅ fusionné (01/11, `flutter analyze`) : vol des pièges corrigé (`Positioned`
racine de l'entrée d'overlay ; l'écran entier clignotait), prénom et heures gardés
(`onboarding.name.v1`, `onboarding.declared_hours.v1`, dans `scopedKeys`), reprise
après l'intro seulement si les heures sont connues, `PopScope` (retour système =
étape précédente), carte de blocage « À bloquer » avec les tuiles des pièges tant que
rien n'est bloqué (aperçu et accueil, même état), présélection filtrée aux apps
installées, tuiles sans débordement et contour lisible en sombre, Blackout Android :
accès vérifié avant la confirmation et reprise après l'explication, toucher qui
termine la ligne du narrateur, aide « Déjà activé ? », textes (Paramètres sur
Android, `welcome_line_5` sans négation-correction, `l20_setup_reads`,
`l21_usage_lost_body`). Tests périmés : `guest_adoption_test.dart` (6 clés scopées).
L24b ✅ fusionné (01/11, `flutter analyze` + APK release construit) : fenêtre bloquée
non active (PiP, flottante, autre moitié) couverte sur ses seules limites
(`WindowBlockCovers.kt`, non modale), plein écran seulement pour la fenêtre au premier
plan ; décision « au-dessus de la limite » vidée au changement de jour et recoupée
avec les limites configurées ; sélecteur hors fil principal, icônes 96 px en cache
(`AppIconCache.kt`), `cacheWidth` côté Dart ; temps d'écran Android natif
(`ScreenTimeReport.kt`, `getScreenTimeSummary` : jour + moyenne des jours actifs des 7
derniers, hors lanceurs/WakeApp/interface système, cache 5 min ; tirets sans accès) ;
**Paramètres jamais bloqués** (`com.android.settings`, toutes règles ; politique Play,
parité iOS) ; « coché » / « connecté » exposés au Dart ; `notificationTimeout = 0` +
regroupement 150 ms dans le service ; barre d'adresse jugée dans le cadre de la
fenêtre ; icône de notification monochrome `ic_stat_wakeapp` (natif et Dart), étapes
d'une même limite sous un même identifiant, « protection coupée » dans la langue de
l'app ; écran du filtre adulte sans domaine ; description du service reformulée. ·
L24c ✅ fusionné (01/11, orchestrateur) : les Stats Android lisent les chiffres natifs
(conversion commune `ScreenTimeUsageFigures.fromAndroid`), tirets sans accès.
**Restent** : l'écran d'explication n'utilise pas encore « coché »/« connecté » (aide
affichée au retour sans accès) ; Paramètres OEM autres que `com.android.settings` non
exemptés ; tests périmés (D11) ; compilation iOS de L23 dès la plateforme réinstallée.
L25 ✅ fusionné (20/11, orchestrateur) : à l'étape du thème, l'aperçu se replie à zéro
(hors scène, état gardé) et la liste des thèmes prend tout l'écran ; la carte Blackout
se pose au dévoilement. Build iOS de Timo réussi le 20/11 (plateforme iOS 26.3.1
réinstallée ; cache de modules corrompu par un disque plein supprimé).
L26 ✅ / L27 ✅ / L28 ✅ fusionnés (20/11, exécutants Haiku en parallèle, relus par
l'orchestrateur ; `flutter analyze` + build iOS release réussi, Swift compilé). L26 :
étape `access` après `traps` (iOS : autorisation puis sélecteur d'Apple avec en-tête
« Coche {apps} » ; Android : `/setup?origin=onboarding` autorisé avant compte, puis
accès à l'utilisation), blocages en attente (`onboarding.pending_blocks.v1`, scopés),
réclamés à la première arrivée sur l'accueil à 15 min/jour via `BlockedAppsService`
(factorisé avec l'éditeur). L27 : paywall une page (titre-promesse, Pro | God, 3
avantages colorés, prix côte à côte, frise d'essai en une ligne, bouton dégradé
`#C2410C`), 32 clés `paywall_*` retirées. L28 : `BlackoutHeroCard` remplit l'accueil
(hub en `IntrinsicHeight`), texture propre, pastilles de durée + appui long 1 s,
démarrage partagé `blackout_session_start.dart` ; l'accueil God garde
`BlackoutEntryCard`. **Correction orchestrateur** : le hub se recharge sur
`appDataChanged` et sérialise ses lectures (compteur « protégés » et synchro native
après la réclamation). Tests périmés : `base_home_test`, `paywall_*_test` (D11).
L29 ✅ fusionné (20/11, orchestrateur, Opus) :
- objectif − / + plafonné, nom prérempli ;
- carte Blackout en cadran (aiguille fixe, 4 densités, éclipse) ;
- tuiles de l'accueil en lignes, plus de lueur fantôme sous les pastilles ;
- paywall de nuit avec lever de soleil (accent unique, économie calculée, frise
  d'essai, plein écran avec ciel).

Chaque écran est rendu en PNG sur SE, iPhone 15 et Pro Max (banc `test_visual/`, hors
git), puis relu par une revue de design indépendante. Le badge de rang 3D est hors
lot et reste à refaire. `premium_surface_card.dart` n'est plus utilisé.
Boutiques : état ASC relevé le 20/11 (groupe « WakeApp Pro », mensuel 5,99 € et
annuel 48 €, essai 14 j, rien d'autre) ; plan proposé à Timo (God 12,99 €, Pro 3,99 €).
L30 ✅ fusionné (21/11, orchestrateur, Opus) : D20. Carte Blackout à deux gestes (testés :
toucher, appui relâché, appui complet, règle) ; carte Bloquer à 104 pt comme le résumé ;
iPhone : apps choisies une fois dans le sélecteur d'Apple, mis en français et dans le
sombre de l'app (titre et boutons étaient en anglais en dur) ; `LiquidButton` en touche
pleine (texte clair en Carbon, accent ailleurs) ; paywall sans prix dit pourquoi ;
débordements corrigés (grille Android pendant l'animation, bouton de l'aperçu au
dévoilement). Prix vus par Timo à 5,99 € : prix Apple du God mensuel jusqu'au 22/11
(12,99 € programmé) ; Pro et God hebdo ne se chargent pas tant que leur capture de
review manque (MISSING_METADATA) et que l'offering `tiers` n'existe pas dans RevenueCat.
21/11 : RevenueCat configuré (entitlement `pro` sur les 5 produits, offering `tiers` aux 4
packages `god_monthly`/`god_weekly`/`pro_monthly`/`pro_weekly`, annuel retiré de `default`).
L31 ✅ fusionné (22/11, orchestrateur, Opus) : D21 ; résumé natif limité à cet appareil (le
Mac partagé gonflait la moyenne à 16 h/j). Proposé à Timo : essai 14 j sur Pro mensuel, plus
d'essai sur les hebdos (ASC).
L32 ✅ fusionné (22/11, orchestrateur, Opus) : D22 ; HomeCardStyle retiré ; Pro mensuel avec
essai 14 j en place dans ASC (God hebdo garde le sien).

**Ordre restant (10/10)** : L06 (vérif + fusion) → **L05b** (accueil un seul
écran, menu latéral, D6/D7/D9) → **L12a** (checklist par plan, D8) → L08 → L09 →
L10 → L07 → L11 → L12 (reste de l'onboarding) → L13 → L14.

**Chemin critique :** L04 → L02 → L05 → L11 / L12 → L14.
**En parallèle dès le départ :** L01 et L03 (aucun Dart), plus la création des
produits par Timo, parce que la revue Apple des abonnements prend du temps.

---

## 6. Règles communes à toutes les sessions

**État de départ mesuré (09/10/2026, commit de base de `refonte/3-plans`) :**
`flutter analyze` = 103 problèmes : **0 erreur, 15 warnings, 88 infos** ; `flutter test` =
360 tests verts. Les 15 warnings sont tous des `duplicate_import` (1 dans
`lib/core/repositories/insights_repository.dart:6`, 14 dans
`packages/adaptive_platform_ui/test/`). Recompte : `grep -cE '^(warning|error) '` sur la
sortie (les lignes `warning`/`error` ne sont pas indentées, les `info` le sont).
Un lot ne termine jamais avec une erreur ou un warning en plus.

1. Au démarrage du worktree : `flutter pub get`. Lire ce fichier en entier, puis
   son brief. Charger le skill `clean-build-flutter`.
2. Ne modifier que les fichiers listés dans « Possède » du brief. Besoin d'en
   toucher un autre → s'arrêter et demander.
3. Avant de supprimer un fichier : lister ses appelants, les montrer, attendre l'accord.
4. Aucun SQL en production sans montrer le SQL et obtenir un oui explicite.
5. Traductions uniquement dans le bloc du lot (§4.5).
6. Gates de fin, sorties à l'appui :
   - `flutter analyze` : 0 erreur, aucun nouveau warning sur les fichiers touchés ;
   - `LANG=en_US.UTF-8 flutter test` : tout vert ;
   - les gates propres au lot.
7. Commit sur sa branche, message en français. Pas de push.
8. Rapport final : fichiers touchés, sorties des gates, écarts entre ce plan et le
   code, décisions prises seul (il ne doit pas y en avoir sur le produit), reste à faire.

---

## 7. Pièges

1. **Builds périmés** : Xcode ne recompile pas toujours le Dart. Toujours rebuild
   propre (`flutter clean`) avant de juger un comportement sur device.
2. **CocoaPods** : `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8` avant `pod install`.
3. **`premium_override` masque le paywall** sur les comptes de test (les 4 comptes
   Timo sont en God via override). Pour tester gratuit ou Pro, utiliser un compte
   sans override ou passer `tier_override`.
4. **Sandbox Apple** : un abonnement « mensuel » dure quelques minutes, l'essai se
   consomme une fois par groupe, et l'Apple ID qui paie ≠ le compte WakeApp qui reçoit.
5. **Les tables billing ne sont pas dans les migrations** (§2.3). Toute modif part
   de l'état réel de la prod, relevé d'abord.
6. **`ceo_mode_sessions.start_time`**, pas `started_at`.
7. **`legacy/screen_time_screen.dart` n'est PAS mort** : c'est l'éditeur de blocage réel.
8. **Démos d'onboarding** : `test/module_demos_test.dart` rejoue chaque démo image par
   image et échoue au moindre débordement ; narration plafonnée à 3 lignes.
9. **Device family universelle `"1,2"`** : ne jamais repasser en iPhone seul.
10. **Versions déjà installées** : elles lisent `billing_subscriptions.status` et
    l'offering `default`. Un abonné Pro qui garderait une vieille version verrait
    tout débloqué. Risque accepté : Pro ne se vend que dans la nouvelle version (T10).
12. **Points serveur ouverts, à trancher en recette (L14)** :
    - `BILLING_ISSUE` ⇒ `past_due` ⇒ plus d'accès, même pendant une période de grâce
      Apple ;
    - remboursement : l'accès dure jusqu'à `expiration_at_ms` ; à confirmer en sandbox ;
    - les versions installées coupent l'accès dès `canceled` (comme avant la refonte).
11. **Heures du rang** : tranché par D5 — seules les sessions terminées comptent,
    pour leur `duration_minutes`. Les stats affichent le même chiffre que le rang.

---

## 8. Hors périmètre

- Stats par app via le rapport natif iOS (`ScreenTimeReportExtension`) : v2.
- Verrouillage serveur (RLS / triggers) des modules God : après L15.
- Leaderboard et Offline Together : inchangés.
