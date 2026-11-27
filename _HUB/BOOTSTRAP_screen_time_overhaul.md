# Bootstrap — refonte Temps d'écran (suppression Focus + refonte rank/streak/gratuit)

**Comment utiliser ce fichier.** Il contient des prompts à copier-coller tels quels
dans un nouveau chat, dans l'ordre. Le **Prompt 0** se colle en premier et une seule
fois. Les Prompts 1 à 6 se collent **un par un**, chacun après validation du
précédent. Ne pas coller plusieurs prompts d'un coup.

Les sections « Faits établis » et « Pièges » sont là pour que la nouvelle session
n'ait pas à re-découvrir le terrain — elles ont été vérifiées dans le code le
11/08/2026.

---

## A. Faits établis (vérifiés dans le code, ne pas re-deviner)

### A.1 Le rang est calculé côté serveur, pas en Dart

`lib/core/repositories/user_repository.dart:270` →
```dart
await _focusRepository.getOrRepairWinStreak();
await _client.rpc('refresh_user_gamification', params: {'p_user': _currentUserId});
```

`refresh_user_gamification` est une **fonction Postgres** qui écrit `user_ranks`.
**Elle n'existe nulle part dans le repo.** Les fichiers `supabase_*.sql` à la racine
sont des scripts de mise à jour ponctuels, pas la source de vérité.

➡️ **Conséquence : aucune modification de rang n'est possible en Dart seul.** La
première chose à faire est de récupérer la définition actuelle de cette fonction
depuis Supabase.

Ce que `rank_screen.dart` appelle `_tiers` est **uniquement de l'affichage** — une
liste en dur qui décrit les paliers. La modifier ne change aucun rang réel.

### A.2 La win streak est calculée en Dart, à partir des sessions Focus

- `lib/core/repositories/focus_repository.dart`
  - `_refreshWinStreakForSession({completed, endTime})` — mise à jour incrémentale
    après chaque session Focus (ligne ~193).
  - `getOrRepairWinStreak()` — reconstruction complète depuis l'historique
    `focus_sessions` (ligne ~330-390), écrit dans `win_streaks`.
- Table `win_streaks`, colonnes utilisées : `created_by`, `current_streak`,
  `longest_streak`, `total_completed_sessions`, `total_failed_sessions`,
  `last_session_date`. Conflit sur `created_by`.

➡️ La streak lit **`focus_sessions`**. C'est ce qui doit basculer sur
`ceo_mode_sessions`.

### A.3 Les sessions Blackout

- Table **`ceo_mode_sessions`**.
- Écriture : `lib/core/repositories/ceo_mode_repository.dart`
  - insert (ligne ~25) : `created_by`, `active: true`, `start_time`,
    `duration_minutes`, `approved_apps_count`
  - update fin (ligne ~47) : `active: false`, `end_time`
- ⚠️ **Il n'y a pas de colonne `completed`** sur `ceo_mode_sessions`, contrairement à
  `focus_sessions`. La streak actuelle distingue `completed`/`failed` — il faudra
  décider comment (voir Prompt 3).
- Démarrage : `lib/core/providers/ceo_mode_provider.dart:180` appelle
  `canStartCeoSession(...)`.

### A.4 Les limites gratuites

`lib/core/repositories/premium_repository.dart` :
- `canStartFocusSession(int minutes)` (ligne ~191) — lit `focus_free_max_duration_minutes`
  et `focus_free_daily_limit`, compte les lignes de `focus_sessions` du jour.
- `canStartCeoSession(int minutes)` (ligne ~218) — lit `ceo_free_max_duration_minutes`
  (défaut **0 = pas de limite de durée**) et `ceo_free_weekly_limit` (défaut 1),
  compte les lignes de `ceo_mode_sessions` **de la semaine**.

Modèle : `lib/core/models/premium_models.dart` — `ceoModeFreeWeeklyLimit`,
`ceoModeFreeMinutesLimit`.

Les valeurs viennent de la table **`app_configs`** (clés `ceo_free_weekly_limit`,
`ceo_free_max_duration_minutes`), avec des `fallback` en dur dans le Dart.

➡️ Passer à « 1 session/jour de 30 min max » = changer **hebdomadaire → quotidien**
(changement de logique, pas juste de valeur) + activer la limite de durée.

### A.5 Inventaire Focus (à supprimer)

Fichiers dédiés :
```
lib/features/focus/                      (tout le dossier, 8 fichiers)
lib/core/providers/focus_provider.dart
lib/core/repositories/focus_repository.dart   ⚠️ contient AUSSI la win streak
lib/core/services/focus_service.dart          ⚠️ sert AUSSI au blocage/permissions
lib/core/notifications/sources/focus_notifications.dart
```

Fichiers qui **importent** du Focus et devront être touchés :
```
lib/core/notifications/sources/agenda_notifications.dart
lib/core/providers/ceo_mode_provider.dart
lib/core/providers/launcher_provider.dart
lib/core/providers/theme_provider.dart
lib/core/repositories/feature_repository.dart
lib/core/repositories/user_repository.dart
lib/core/router/app_router.dart
lib/core/services/classic_blocking_coordinator.dart
lib/core/services/database_debug_service.dart
lib/core/services/home_widget_service.dart
lib/core/utils/android_protection_disclosure.dart
lib/features/debug/blocking_debug_screen.dart
lib/features/home/home_screen.dart
lib/features/launcher/launcher_screen.dart
lib/features/legacy/screen_time_screen.dart
lib/features/legacy/win_streak_screen.dart
lib/features/notifications/notification_settings_screen.dart
lib/features/profile/profile_screen.dart
lib/features/rank/rank_screen.dart
lib/features/screen_time_manager/screen_time_manager_screen.dart
```

⚠️ **`focus_service.dart` et `focus_repository.dart` ne sont PAS purement Focus.**
- `FocusService` porte les permissions Screen Time (`getProtectionStatus`,
  `requestPermissions`, `openSystemSettings`) utilisées par
  `screen_time_setup_controller.dart` — **à conserver**, éventuellement à renommer.
- `FocusRepository` porte toute la logique de win streak — **à conserver**, la partie
  sessions Focus à retirer.

Autres surfaces :
- Route `/focus` dans `lib/core/router/app_router.dart`.
- `/focus` dans l'allowlist `_allowedExternalNavPaths` de `lib/main.dart`.
- `sourceType: 'focus_plan'` dans `lib/features/calendar/add_event_sheet.dart`.
- Table `focus_sessions` lue par `insights_repository.dart` (lignes 74, 176, 306, 308)
  et `premium_repository.dart:205`.
- Colonnes `focus_sessions_completed`, `focus_sessions_broken` dans les tables
  `advanced_daily_stats` / `advanced_lifetime_stats`.
- Clés de traduction `focus*` dans `lib/core/providers/language_overrides.dart` et
  `language_provider.dart`.
- Démo d'onboarding : `lib/features/control_center_setup/widgets/module_demos.dart`
  reproduit l'écran manager, **carte Mode Focus incluse** (`_focusEntryCard`).

### A.6 Grille de rangs actuelle (affichage, `rank_screen.dart`)

| Rang | Exigences actuelles |
|---|---|
| Awakened | 500 day streak · 250h Focus · 250h CEO |
| Immortal | 365 day streak · 200h Focus · 100h CEO |
| Diamond | 180 day streak · 200h Focus |
| Platinum | 90 day streak · 60h Focus |
| Gold | 50 day streak |
| Silver | 15 days in app · 10 day streak |
| Bronze | Starting rank |
| Sleeping | Start your first streak |

---

## B. Décisions déjà prises par Timo (ne pas les rouvrir)

1. **Le mode Focus est supprimé.**
2. **Gratuit : 1 session Blackout par jour, 30 minutes maximum.**
3. **La win streak = nombre de jours consécutifs avec une session Blackout.**
4. **Les rangs reposent sur la win streak et les heures de Blackout.**
   Les **valeurs de streak ne changent pas** (500 / 365 / 180 / 90 / 50 / 10).
5. Les heures Focus deviennent des heures Blackout, **additionnées** aux heures CEO
   existantes (CEO mode = Blackout, c'est la même chose sous deux noms).

### Grille proposée (à confirmer au Prompt 1, une seule décision ouverte)

| Rang | Streak (inchangé) | Heures Blackout |
|---|---|---|
| Awakened | 500 jours | 500 h (250 Focus + 250 CEO) |
| Immortal | 365 jours | 300 h (200 Focus + 100 CEO) |
| Diamond | 180 jours | 200 h (200 Focus + 0) |
| Platinum | 90 jours | 60 h (60 Focus + 0) |
| Gold | 50 jours | — |
| Silver | 15 jours dans l'app · 10 jours de streak | — |
| Bronze | rang de départ | — |
| Sleeping | avant la première streak | — |

**Pourquoi ça tient la contrainte « rapide au début, dur ensuite »** : les deux
premières promotions (Bronze→Silver, Silver→Gold) n'exigent **aucune heure**, donc
elles tombent vite. La contrainte horaire n'apparaît qu'à Platinum, où elle devient
structurante : à 30 min/jour en gratuit, 60 h = 120 jours, soit plus que les 90 jours
de streak exigés. Les heures deviennent alors le facteur limitant — et l'abonnement,
qui lève le plafond de durée, prend sa valeur exactement là.

**Seule décision ouverte** : additionner Focus + CEO (proposition ci-dessus) ou
prendre le maximum des deux. À trancher au Prompt 1.

---

## C. PROMPT 0 — bootstrap (à coller en premier, une seule fois)

```
Contexte : app Flutter WakeApp / CEO OS, dossier ~/ceo_os. Backend Supabase.

Chantier : refonte de la partie Temps d'écran en quatre volets :
1. supprimer entièrement le mode Focus ;
2. limiter le gratuit à 1 session Blackout par jour, 30 minutes maximum ;
3. faire reposer la win streak sur les jours consécutifs avec session Blackout ;
4. faire reposer les rangs sur la win streak et les heures de Blackout.

Lis d'abord ~/ceo_os/_HUB/BOOTSTRAP_screen_time_overhaul.md EN ENTIER. Il contient
un inventaire du code déjà vérifié, les décisions déjà prises, et les pièges. Ne
re-découvre pas ce qui y est écrit.

Méthode imposée, sans exception :
- Un palier à la fois. Tu ne commences pas le suivant sans mon accord.
- Avant toute suppression, tu produis la liste des appelants et tu me la montres.
- Après chaque palier : `flutter analyze lib/ test/` (zéro erreur, zéro nouveau
  warning sur les fichiers touchés) et `flutter test` (tout au vert). Tu me donnes
  les deux résultats.
- Tu ne modifies aucun fichier Supabase en production sans me montrer le SQL d'abord.
- Tu ne changes pas de valeurs de gamification sans me le dire explicitement.
- Si tu découvres un écart entre le document et le code réel, tu t'arrêtes et tu me
  le signales — le code fait foi, le document peut être périmé.

Contraintes du projet (~/.claude/CLAUDE.md s'applique) : philosophie clean-build,
on déconstruit et on reconstruit proprement plutôt que d'empiler des patchs.

Ne commence rien. Réponds seulement : « Document lu », puis liste en 10 lignes
maximum ce que tu as compris du chantier et ce que tu identifies comme le risque
principal. J'enverrai ensuite le Prompt 1.
```

---

## D. PROMPT 1 — récupérer la vérité serveur (aucun code)

```
Palier 1 : établir la vérité serveur. Aucune modification de code dans ce palier.

Le rang est calculé par la fonction Postgres `refresh_user_gamification(p_user)`,
appelée en RPC depuis lib/core/repositories/user_repository.dart:277. Cette fonction
n'est pas dans le repo. Sans sa définition, toute modification de rang est une
supposition.

Fais ceci :
1. Récupère la définition SQL actuelle de `refresh_user_gamification` depuis
   Supabase. Si tu n'as pas d'accès direct, donne-moi la requête exacte à exécuter
   dans le SQL editor de Supabase pour te la fournir, par exemple :
   SELECT pg_get_functiondef(p.oid) FROM pg_proc p
   JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE p.proname = 'refresh_user_gamification';
2. Récupère de la même façon la définition de toute autre fonction, vue ou trigger
   qui écrit dans `user_ranks`, `win_streaks` ou `leaderboard_entries`.
3. Donne-moi le schéma réel des tables `ceo_mode_sessions`, `focus_sessions`,
   `win_streaks`, `user_ranks` et la ligne de `app_configs` en production
   (colonnes + types).

Puis, à partir de ces éléments seulement, réponds à ces trois questions :
a) Où exactement sont codés les seuils de rang aujourd'hui — dans la fonction SQL,
   dans une table de configuration, ou en dur ailleurs ?
b) La fonction lit-elle les heures depuis `focus_sessions`, `ceo_mode_sessions`, ou
   une table agrégée ?
c) Y a-t-il des utilisateurs en production dont le rang dépend d'heures Focus qui
   vont disparaître ? Combien ?

Enfin, tranche avec moi la seule décision ouverte de la section B du document :
additionner les heures Focus et CEO, ou prendre le maximum des deux. Donne-moi ta
recommandation avec son raisonnement chiffré.

Ne modifie rien. Rends-moi ces réponses et attends le Prompt 2.
```

---

## E. PROMPT 2 — limite gratuite : 1 Blackout / jour, 30 min

```
Palier 2 : la limite gratuite. C'est le palier le plus isolé, on le fait en premier
pour livrer quelque chose de vérifiable sans toucher au reste.

Objectif : en gratuit, 1 session Blackout par jour maximum, 30 minutes maximum par
session. Premium : inchangé, illimité.

Fichiers concernés (vérifiés) :
- lib/core/repositories/premium_repository.dart → canStartCeoSession (ligne ~218)
- lib/core/models/premium_models.dart → ceoModeFreeWeeklyLimit, ceoModeFreeMinutesLimit
- table app_configs, clés ceo_free_weekly_limit et ceo_free_max_duration_minutes
- appelant unique : lib/core/providers/ceo_mode_provider.dart:180

Attention, ce n'est pas qu'un changement de valeur :
- la limite actuelle est HEBDOMADAIRE (compte les lignes de ceo_mode_sessions depuis
  le début de semaine). Elle doit devenir QUOTIDIENNE.
- ceo_free_max_duration_minutes vaut 0 aujourd'hui, ce qui est un sentinel
  signifiant « pas de limite de durée ». Il faut passer à 30 et vérifier que le
  garde `limit > 0` ne neutralise pas le contrôle.
- renomme ce qui doit l'être : un champ qui s'appelle `Weekly` et qui compte par jour
  est un piège pour la suite.

Fais aussi :
- le message de paywall correspondant (reason) doit être cohérent avec « par jour »,
  pas « par semaine ». Vérifie où `reason: 'ceo_mode_weekly'` est consommé côté UI
  avant de le renommer.
- des tests unitaires sur la logique de limite, avec une horloge injectée si
  nécessaire. Je veux qu'une session à 23h59 et une à 00h01 comptent comme deux
  jours différents.

Montre-moi le SQL de mise à jour d'app_configs avant de l'appliquer.
Puis : flutter analyze + flutter test, et tu me donnes les résultats.
```

---

## F. PROMPT 3 — la win streak passe sur Blackout

```
Palier 3 : la win streak compte les jours consécutifs avec une session Blackout, plus
les sessions Focus.

Fichier principal : lib/core/repositories/focus_repository.dart
- _refreshWinStreakForSession({completed, endTime}) — mise à jour incrémentale
- getOrRepairWinStreak() — reconstruction complète depuis l'historique

Les deux lisent aujourd'hui `focus_sessions`. Elles doivent lire `ceo_mode_sessions`.

Point à trancher AVANT de coder, et tu me demandes : `ceo_mode_sessions` n'a pas de
colonne `completed`, contrairement à `focus_sessions`. La streak actuelle distingue
sessions réussies et échouées (total_completed_sessions / total_failed_sessions).
Propose-moi une règle explicite — par exemple : une session compte si elle a un
end_time et une durée effective d'au moins X minutes — et dis-moi si ça demande une
migration de schéma.

Ensuite :
- migre la logique, en gardant la table `win_streaks` et ses colonnes.
- la reconstruction doit rester idempotente (elle n'écrit que si quelque chose a
  changé — ce comportement existe déjà, ne le casse pas).
- écris des tests sur le calcul de streak : jours consécutifs, trou d'un jour,
  session d'hier seulement, deux sessions le même jour (ne doit compter qu'une fois),
  session de la veille à cheval sur minuit.
- décide et dis-moi ce qui arrive aux streaks existantes, qui ont été bâties sur des
  sessions Focus : conservées telles quelles, ou recalculées à zéro sur les sessions
  Blackout. Ne tranche pas seul, c'est visible par les utilisateurs.

flutter analyze + flutter test, résultats à l'appui.
```

---

## G. PROMPT 4 — les rangs

```
Palier 4 : les rangs reposent sur la win streak et les heures de Blackout.

Tu as récupéré au Palier 1 la définition de refresh_user_gamification. C'est là que
se joue l'essentiel — pas dans le Dart.

Grille cible (les valeurs de streak ne changent pas) :
  Awakened  500 jours · 500 h Blackout
  Immortal  365 jours · 300 h Blackout
  Diamond   180 jours · 200 h Blackout
  Platinum   90 jours ·  60 h Blackout
  Gold       50 jours
  Silver     15 jours dans l'app · 10 jours de streak
  Bronze     rang de départ
  Sleeping   avant la première streak

(Si nous avons retenu « maximum » plutôt que « somme » au Palier 1, applique la
grille corrigée en conséquence.)

À faire :
1. Réécris refresh_user_gamification pour lire les heures depuis ceo_mode_sessions
   au lieu de focus_sessions. Montre-moi le SQL complet AVANT de l'appliquer, avec
   la version actuelle en regard, pour que je voie exactement ce qui change.
2. Mets à jour la liste d'affichage _tiers dans lib/features/rank/rank_screen.dart —
   rappel : c'est de l'affichage pur, ça ne change aucun rang réel, mais ça doit
   correspondre exactement à la fonction SQL, sinon on ment à l'utilisateur.
3. Vérifie et corrige toute autre surface qui affiche des exigences de rang ou des
   heures Focus (leaderboard, profil, stats, notifications de progression :
   lib/core/notifications/sources/progression_notifications.dart).
4. Dis-moi combien d'utilisateurs en production changent de rang après la bascule, et
   dans quel sens. Un utilisateur qui perd un rang du jour au lendemain doit être une
   décision consciente, pas une surprise.

Ne rien appliquer en production avant mon accord explicite sur le SQL.
```

---

## H. PROMPT 5 — suppression du mode Focus

```
Palier 5 : supprimer le mode Focus. On le fait en dernier parce que les paliers 3 et
4 devaient d'abord cesser de dépendre de ses données.

Avant toute suppression, produis-moi la liste des appelants de chaque symbole que tu
comptes retirer, et montre-la moi. Je veux voir la liste avant que tu supprimes.

Deux pièges identifiés, à ne pas rater :
- lib/core/services/focus_service.dart n'est PAS que du Focus. Il porte les
  permissions Screen Time (getProtectionStatus, requestPermissions,
  openSystemSettings) utilisées par screen_time_setup_controller.dart. À CONSERVER.
  Renomme-le si le nom devient trompeur, mais ne le supprime pas.
- lib/core/repositories/focus_repository.dart porte toute la win streak (migrée au
  palier 3). À CONSERVER. Retire seulement ce qui concerne les sessions Focus.

À supprimer :
- lib/features/focus/ (le dossier entier)
- lib/core/providers/focus_provider.dart
- lib/core/notifications/sources/focus_notifications.dart
- la route '/focus' dans lib/core/router/app_router.dart
- l'entrée '/focus' dans _allowedExternalNavPaths de lib/main.dart
- la carte Mode Focus de l'écran manager Temps d'écran
  (lib/features/screen_time_manager/screen_time_manager_screen.dart, _focusEntryCard)

À traiter au cas par cas, en me disant ce que tu proposes pour chacun :
- le sourceType 'focus_plan' dans lib/features/calendar/add_event_sheet.dart
  (des événements existants en production le portent)
- la table focus_sessions et ses lectures dans insights_repository.dart
  (lignes 74, 176, 306, 308) et premium_repository.dart:205
- les colonnes focus_sessions_completed / focus_sessions_broken des tables
  advanced_daily_stats et advanced_lifetime_stats
- les clés de traduction focus* dans language_overrides.dart et language_provider.dart

⚠️ Ne supprime AUCUNE table ni colonne Supabase dans ce palier. On arrête le code
d'abord, on nettoie la base plus tard, quand on est sûrs.

flutter analyze + flutter test après suppression, résultats à l'appui.
```

---

## I. PROMPT 6 — l'onboarding et les démos

```
Palier 6 : mettre l'onboarding en accord avec la nouvelle réalité.

lib/features/control_center_setup/widgets/module_demos.dart contient une démo
animée du module Temps d'écran qui reproduit fidèlement l'écran manager réel,
carte Mode Focus comprise (_focusEntryCard dans _ScreenTimeScreen). Cette carte
n'existera plus.

À faire :
1. Retire _focusEntryCard de la démo et le SizedBox(height: 14) qui le suit.
2. Vérifie que le canvas tient toujours (viewport 820 pt, la démo faisait 722 pt
   avec la carte Focus qui en occupait 168). Ajuste si l'écran paraît vide.
3. Le fichier test/module_demos_test.dart rejoue chaque démo image par image et
   échoue au moindre débordement. Il doit rester vert.
4. Vérifie les autres surfaces d'onboarding qui mentionnent Focus, notamment
   lib/features/first_run/ et le narrateur du control center setup.

Attention : ces démos suivent une règle stricte — elles reproduisent l'écran réel
métrique par métrique sur un canvas de 390 pt, et le texte du narrateur est plafonné
à 3 lignes par démo (assert dans DemoStage). Ne réinvente pas d'écran, ne rajoute pas
de lignes de narration.

flutter analyze + flutter test, résultats à l'appui.
```

---

## J. Pièges (à relire avant chaque palier)

1. **Le rang est du SQL, pas du Dart.** Modifier `rank_screen._tiers` ne change aucun
   rang réel — c'est un tableau d'affichage. Le vrai calcul est dans
   `refresh_user_gamification`.
2. **`focus_repository.dart` n'est pas jetable** : il contient toute la win streak.
3. **`focus_service.dart` n'est pas jetable** : il porte les permissions Screen Time
   du flux d'autorisation.
4. **La limite CEO est hebdomadaire aujourd'hui**, pas quotidienne. Changer la valeur
   sans changer la fenêtre ne donnera pas le comportement voulu.
5. **`ceo_free_max_duration_minutes = 0` signifie « pas de limite »**, pas « zéro
   minute ». Le garde `limit > 0` neutralise le contrôle tant que la valeur est 0.
6. **`ceo_mode_sessions` n'a pas de colonne `completed`.** La logique de streak en
   dépend aujourd'hui.
7. **Des utilisateurs en production ont un rang et une streak bâtis sur des sessions
   Focus.** Toute bascule les affecte. Ce n'est pas un détail technique.
8. **Ne pas supprimer de tables Supabase dans le même mouvement que le code.** Le
   code d'abord, la base ensuite, une fois la nouvelle version stabilisée.
