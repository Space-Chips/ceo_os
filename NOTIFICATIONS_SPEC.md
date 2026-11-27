# WakeApp — Spec Notifications

État actuel : `lib/core/services/notification_service.dart` (260 l.) — mono-usage calendrier,
1 seul canal `calendar_events`, `_maxScheduled = 60`, horizon 30 j, résumé 20h.
Cette base ne tient pas la charge visée. À refondre avant d'ajouter la moindre catégorie.

---

## 0. La contrainte qui décide de tout

**iOS ne garde que 64 notifications locales *pending* par app.** Au-delà,
`UNUserNotificationCenter` jette silencieusement les plus lointaines. Le code actuel
consomme déjà 60/64 pour le seul calendrier sur un horizon de 30 jours.

Conséquence : « une tonne de notifications » ne peut pas se faire en *programmant* une tonne.
Il faut **une fenêtre glissante courte + un budget de slots priorisé + un refill**.

Deuxième contrainte : la permission notifications est **one-shot**. Un utilisateur qui coupe
tout ne revient jamais. Le volume perçu doit rester bas même si le nombre de types est élevé.
La résolution de « beaucoup mais pertinent » = **agrégation** (1 digest > 6 notifs) et
**event-driven > scheduled**.

---

## 1. Architecture cible

```
lib/core/notifications/
├── notification_center.dart        # façade unique (remplace NotificationService)
├── notification_scheduler.dart     # budget de slots + fenêtre glissante + refill
├── notification_catalog.dart       # enum NotifKind + métadonnées par type
├── notification_prefs.dart         # toggles par catégorie, quiet hours, cap/jour
├── notification_router.dart        # payload → GoRouter deep link
├── notification_analytics.dart     # delivered / opened / dismissed par kind
└── sources/                        # 1 fichier par domaine
    ├── screen_time_notifs.dart
    ├── focus_notifs.dart
    ├── rank_notifs.dart
    └── agenda_notifs.dart          # calendar + habits + tasks fusionnés
```

### 1.1 Fenêtre glissante
- Horizon **72 h** (pas 30 j). 72 plutôt que 48 : le background refresh iOS est
  opportuniste et non garanti, donc on se donne deux jours de marge si l'app n'est
  pas ouverte. Le coût en slots est nul (3 jours d'agenda ≈ 6-15 notifs).
- Refill à chaque `AppLifecycleState.resumed` + tâche `workmanager` / `BGAppRefreshTask` 1×/jour.
- Un utilisateur qui ouvre l'app tous les jours a donc un flux **illimité** dans le temps
  avec ≤ 40 slots occupés à tout instant.

### 1.2 Budget de slots (plafond 48, marge 16 sous le cap iOS)
| Tier | Slots | Contenu | Règle |
|---|---|---|---|
| P0 | 12 | Blackout imminent, fin de session focus, limite écran atteinte | jamais évincé |
| P1 | 20 | Events J/J+1, habits du jour, streak-at-risk | évincé par P0 |
| P2 | 16 | Digest matin/soir, rapport hebdo, réengagement | évincé en premier |

`scheduler.sync()` = annule tout → recalcule la liste candidate triée par
`(tier, fireDate)` → tronque à 48 → programme. Idempotent, appelable à volonté.

### 1.3 Canaux (Android) / catégories (iOS)
Un canal par groupe = l'utilisateur coupe *un* type sans tout couper.
`blocking` · `focus` · `progression` · `agenda` · `system`
`blocking` et `focus` en `Importance.high` + `interruptionLevel: timeSensitive`
(→ passent le Focus Mode iOS, ce qui est le point même du produit).

### 1.4 Local vs push
Tout est **local** sauf `progression.overtaken` (dépassé au leaderboard), qui est
server-side → APNs/FCM via Supabase Edge Function sur trigger DB.
**Ne pas construire l'infra push pour ce seul cas au premier jet** — le sortir en v2.

---

## 2. Catalogue

Priorité de build : **A → B → C**, puis D. E est du hardening.
« ROI » = valeur rétention / risque d'agacement.

### A. Blocage & temps d'écran (le cœur) — ✅ LIVRÉ

Le domaine réel ne correspondait pas à la spec initiale. Corrections après lecture du code :

- **Le blackout n'est pas planifié.** C'est une session à la demande (`CeoModeProvider`,
  `_sessionEndAt`). Il n'y a donc pas de « blackout dans 10 min » à annoncer — mais il y a
  une fin de session à anticiper.
- **`RestPeriod` n'est pas un blackout**, c'est une *pause du blocage* (`_hasActivePause`).
  L'événement utile est sa fin : le blocage reprend.

| id | Déclencheur | Copy (fr) | Tier | Où |
|---|---|---|---|---|
| `blackoutEnding` | T-5 min avant la fin de session | « Il te reste 5 minutes. » | P0 | Dart |
| `blackoutEnded` | fin de session | « Ton téléphone est déverrouillé. » | P0 | Dart |
| `pauseEnding` | T-5 min avant la fin d'une pause | « Le blocage reprend dans 5 minutes. » | P1 | Dart |
| `limit.warn80` | 80 % de l'allocation quotidienne | « Il te reste 12 minutes aujourd'hui. » | P0 | **Swift** |
| `limit.reached` | limite atteinte | « Instagram est bloqué jusqu'à demain. » | P0 | **Swift** |

**Pourquoi les deux dernières sont en Swift.** Leur déclencheur est l'usage réel qui franchit
un seuil DeviceActivity. Seul iOS le sait, et seule l'extension `FocusActivityMonitor`
l'observe : rien en Dart ne peut prédire l'instant. Elles sont donc postées depuis
`eventDidReachThreshold`, pas programmées.

Le seuil d'alerte se calcule sur le total, pas sur le restant :
`warnAfter = limite × 0,8 − consumed`. Le compteur DeviceActivity repart de zéro à chaque
`startMonitoring`, donc raisonner en « 80 % du restant » donnerait un avertissement bien
trop tardif dès que la journée est entamée.

La copy des deux notifications Swift est traduite côté Dart et recopiée dans l'App Group
(`classic_daily_limit_copy_v1`) : une extension n'a aucun accès à la table de traduction.

#### Écartés de A, et pourquoi

- **`screentime.weekly`** (« −1h47 vs la semaine dernière ») — **impossible en l'état.**
  Les données `DeviceActivityReport` ne sont lisibles que dans la vue SwiftUI de l'extension
  de rapport ; Apple interdit à l'app hôte d'y accéder. Un digest hebdo n'est faisable que
  sur les données propres à l'app (limites tenues, minutes de blackout/focus, série) — c'est
  un autre produit, à re-spécifier.
- **`limit.dayclean`** — reporté. Dart ne lit pas `consumed` (il vit dans l'App Group, écrit
  par Swift), donc la notification serait programmée à l'avance sur une info périmée et
  affirmerait « journée propre » à quelqu'un qui vient d'exploser sa limite. À refaire côté
  Swift, ou à abandonner.

### B. Focus
| id | Déclencheur | Copy | Tier | ROI |
|---|---|---|---|---|
| `focus.ended` | fin de session | « 45 min de focus. +120 XP. » | P0 | ★★★ |
| `focus.abandoned` | session coupée < 5 min, **1 seule fois / jour** | « Session coupée à 4 min. On retente ? » | P2 | ★ |
| `focus.scheduled` | T-5 min d'une session planifiée | « Focus prévu dans 5 min. » | P1 | ★★ |

### C. Rank & progression (le moteur de rétention)
| id | Déclencheur | Copy | Tier | ROI |
|---|---|---|---|---|
| `streak.atRisk` | 20h, jour non validé | « Série de 12 jours. Il te reste 4h. » | P1 | ★★★★ |
| `rank.up` | passage de palier | « Rang 4 → Rang 5. » | P0 | ★★★ |
| `rank.down` | rétrogradation | « Tu redescends au Rang 3. » | P1 | ★★ |
| `rank.overtaken` | *(push, v2)* dépassé au classement | « Marc vient de te passer. » | P1 | ★★★ |

`streak.atRisk` est statistiquement la notification la plus rentable de toute app gamifiée.
Si une seule chose est livrée dans cette spec, c'est celle-là.

### D. Agenda (existant — à fusionner, pas à empiler)
| id | Déclencheur | Tier |
|---|---|---|
| `agenda.morning` | 8h — **1 seule notif** agrégeant events + habits + tâches du jour | P1 |
| `agenda.eventSoon` | T-1h d'un event (existant, à garder) | P1 |
| `agenda.evening` | 20h — résumé de demain (existant) | P2 |
| `habit.due` | heure choisie par habitude, **max 3/jour**, sinon repli sur `agenda.morning` | P1 |

Règle : si ≥ 3 notifs agenda tomberaient dans la même heure → collapse en une seule.

### E. Système
| id | Déclencheur | Note |
|---|---|---|
| `system.permissionLost` | autorisation Screen Time révoquée | critique — l'app ne bloque plus rien |
| `system.reengage` | J+3 sans ouverture, **une seule fois puis jamais** | pas de « tu nous manques » |
| `system.trialEnding` | J-2 fin d'essai | sobre, factuel |

---

## 3. Garde-fous (non négociables)

1. **Zéro notification pendant une session focus ou un blackout**, hors P0 du groupe concerné.
   Interrompre un focus est un auto-goal.
2. **Quiet hours** par défaut 22h–7h, réglables. Rien ne sonne dedans.
3. **Cap global : 5 notifications / jour.** Le scheduler tronque par tier.
4. **Décroissance automatique** : 3 notifications non ouvertes d'affilée sur une même
   catégorie → la catégorie passe en veille + un message in-app propose de la réactiver.
   C'est ce qui permet d'avoir 20 types sans se faire couper.
5. **Aucune notification générique de réengagement** au-delà de `system.reengage`.
6. Chaque notification **deep-link** vers l'écran qui permet d'agir, jamais le home.
7. Onboarding : demander la permission **après** la première valeur délivrée
   (premier blocage posé), pas au lancement. Le taux d'acceptation double.

---

## 4. Instrumentation

Table Supabase `notification_events(user_id, kind, sent_at, opened_at, dismissed_at)`.
Sans ça, impossible de savoir quelle catégorie couper. Métrique de pilotage :
**taux d'ouverture par `kind`** — sous 4 % sur 2 semaines, on supprime le type.

---

## 5. Ordre d'exécution

0. **Ne rien faire avant la validation de la 1.2.0 (24).**
1. ✅ **FAIT** — Scheduler + budget + prefs + router + canaux (socle, sans nouvelle notif).
   `lib/core/notifications/`, l'agenda a migré dessus sans changement fonctionnel.
   Tests : `test/notification_scheduler_test.dart` (7 cas sur `select()`).
   ✅ UI de réglages livrée : `lib/features/notifications/notification_settings_screen.dart`,
   route `/settings/notifications`, entrée depuis Profil › Préférences système.
   Les écritures passent par `NotificationCenter` (jamais `prefs` directement) pour que le
   schedule soit systématiquement reconstruit — couper un canal doit annuler ce qu'il avait
   déjà mis en file.
2. ✅ **FAIT** — Groupe A. 3 types Dart (`sources/blocking_notifications.dart`,
   `test/blocking_notifications_test.dart`) + 2 types Swift
   (`FocusActivityMonitorExtension.swift`, événement 80 % enregistré par `AppDelegate`).
   2 types écartés avec justification ci-dessus. **Non vérifié sur device réel** — les
   seuils DeviceActivity ne se testent pas en simulateur.
3. ✅ **FAIT** — `streak.atRisk` (`sources/progression_notifications.dart`,
   `test/progression_notifications_test.dart`). Rank up/down **écartés du local** :
   `refresh_user_gamification` ne tourne que parce que le client l'appelle, donc le
   changement de rang est toujours découvert alors que l'utilisateur est déjà dans l'app,
   où l'UI l'affiche. Ils rejoignent `rank.overtaken` dans le lot push (étape 7).

   Un jour de série se valide par **une session de focus terminée**
   (`FocusRepository._rebuildWinStreakFromSessions`). Le rappel n'est donc programmé que
   si `currentStreak >= 1` **et** `lastSessionDate != aujourd'hui`. Seul le jour courant
   est programmé : le compte d'un jour futur dépend de la validation d'aujourd'hui, et une
   notif de série qui annonce le mauvais chiffre détruit le seul ressort qui la rend utile.
4. ✅ **FAIT** — Groupe B (`sources/focus_notifications.dart`,
   `test/focus_notifications_test.dart`) : `focusEnded` (P0) + `focusScheduled` (P1).
   `focus.abandoned` écarté — on abandonne en appuyant sur stop **dans** l'app, donc la
   notif tomberait sur quelqu'un qui regarde déjà l'écran ; la retarder en ferait le
   « reviens ! » générique que le garde-fou n°5 interdit.

   Une session planifiée est un `CalendarEvent` de `sourceType == 'focus_plan'`. La source
   agenda les exclut désormais, sinon le même créneau recevait un rappel agenda à T-1h
   **et** un rappel focus à T-5min. Premier morceau du garde-fou de collapse (étape 5).

   `FocusProvider` : toutes les mutations d'état passent par `_setState`, qui relance le
   sync. Sans ce point unique, une pause décalait la fin réelle sans déplacer le rappel.
5. ✅ **FAIT** — Fusion agenda + collapse (`sources/agenda_notifications.dart`,
   `sources/habit_notifications.dart`, `test/agenda_digest_test.dart`).
   `agendaMorning` (8h, événements + tâches échues du jour), `agendaEventCluster`
   (≥3 rappels dans la même heure → un seul), `habitDue` (heure choisie, max 3/jour).

   **Le collapse vit dans la source, pas dans le scheduler** : fusionner suppose de
   composer la copy de remplacement. Le scheduler sait écarter une notification, il ne
   sait pas en écrire une.

   **Les habitudes ne sont pas repliées dans le digest.** Une heure de rappel est un choix
   explicite de l'utilisateur (« étirements à 7h ») ; la déplacer à 8h détruit ce qu'elle
   sert. Ce qui est plafonné, c'est le nombre par jour.
6. Analytics, puis élagage à la data.
7. v2 : push serveur pour `rank.overtaken`.

Ne pas paralléliser. Le socle avant tout ; sinon on réempile des `zonedSchedule` isolés et
le cap iOS revient mordre en silence.
