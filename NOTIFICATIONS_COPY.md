# Toutes les notifications de WakeApp

Recensement exhaustif de la copie envoyée à l'utilisateur, pour relecture et
test. Les variables sont remplacées par **X** et **Y**.

- 11 notifications : **9 planifiées côté Dart**, **2 postées côté Swift**
  (extension `FocusActivityMonitor`, déclenchées par l'usage réel).
- Copie source : `lib/core/providers/language_overrides.dart` (clés `notif_*`).
- Assemblage : `lib/core/notifications/sources/*.dart`.
- Catalogue (canal, priorité, route au tap) : `lib/core/notifications/notification_catalog.dart`.

Les titres marqués *(donnée utilisateur)* ne sont pas de la copie : c'est le nom
de l'habitude ou de l'événement saisi par l'utilisateur.

**Trois notifications changent de formulation d'un jour à l'autre** (§ Rotation).
Une phrase unique lue soixante fois cesse d'être lue ; les trois concernées sont
justement celles qui se répètent le plus.

---

## Canal « Blocage » (`blocking`)

Ce canal ignore les heures silencieuses et la limite quotidienne : c'est l'app
qui fait son travail, pas du bruit.

### 1. Blackout terminé — `blackoutEnded` · P0
Déclencheur : à l'instant de fin de session. Seule notification de l'app qui
arrive sur une réussite. Tap → `/ceo-mode`.

**Variante « durée tenue »** (cas courant) :

| | FR | EN |
|---|---|---|
| Titre | Blackout terminé | Blackout over |
| Corps | X tenues. Ton téléphone est déverrouillé. | X held. Your phone is unlocked. |

**Variante normale** (durée de session inconnue, ou < 1 min) :

| | FR | EN |
|---|---|---|
| Titre | Blackout terminé | Blackout over |
| Corps | Ton téléphone est déverrouillé. | Your phone is unlocked. |

> X est une durée formatée, trois formes selon la longueur de session
> (15 min → 4 h) : `X min` (ex. `45 min`) · `X h` (ex. `2 h`) · `X h Y`
> (ex. `2 h 30`, Y sur deux chiffres).

> **Rien ne sonne pendant la session.** Un préavis à 5 minutes existait ; il a
> été supprimé. Annoncer à quelqu'un en concentration profonde qu'elle se
> termine interrompt exactement ce que la session protège — l'app ferait à
> l'utilisateur ce qu'elle existe pour empêcher les autres apps de faire.

### 2. Fin de pause — `pauseEnding` · P1
Déclencheur : 5 min avant la fin d'une plage de repos, donc avant que le blocage
reprenne. Tap → `/screen-time-manager/blocking`.

| | FR | EN |
|---|---|---|
| Titre | Fin de pause | Pause ending |
| Corps | Le blocage reprend dans X minutes. | Blocking resumes in X minutes. |

> X = 5.

### 3. Limite d'écran bientôt atteinte — *(Swift)* · time-sensitive
Déclencheur : seuil DeviceActivity franchi par l'usage réel. Impossible à
prédire depuis Dart, donc postée par l'extension. Tap →
`/screen-time-manager/blocking`.

| | FR | EN |
|---|---|---|
| Titre | Limite bientôt atteinte | Limit almost reached |
| Corps | Il te reste X minutes sur Y aujourd'hui. | X minutes left on Y today. |

> X = minutes restantes. Y = nom de l'app ou du site. Si inconnu :
> **« Cette app »** / *« This app »*.
> Le titre portait auparavant le nom de l'app seul — on offrait la ligne la plus
> lue de l'écran verrouillé à la marque qu'on cherche à limiter.

### 4. Limite d'écran atteinte — *(Swift)* · time-sensitive
Tap → `/screen-time-manager/blocking`.

| | FR | EN |
|---|---|---|
| Titre | Limite atteinte | Limit reached |
| Corps | X est bloqué jusqu'à demain. | X is blocked until tomorrow. |

> X = nom de l'app ou du site. Si inconnu : **« Cette app »** / *« This app »*.

---

## Canal « Progression » (`progression`)

### 5. Série en danger — `streakAtRisk` · P1 · **rotation**
Déclencheur : 20 h 00, s'il y a une série ≥ 1 jour et que la journée n'a pas
encore été validée par une session. Une seule journée planifiée à la fois — le
compte de demain dépend d'aujourd'hui, et un chiffre faux détruit le seul
ressort de cette notif. Tap → `/ceo-mode`.

| | FR | EN |
|---|---|---|
| Titre | Série de X jours | X-day streak |
| Corps *(1)* | Il te reste Y heures pour la garder. Une session suffit. | You have Y hours left to keep it. One session is enough. |
| Corps *(2)* | Y heures avant le retour à zéro. Une session la tient. | Y hours before it goes back to zero. One session holds it. |
| Corps *(3)* | Rien de validé aujourd'hui. Il te reste Y heures. | Nothing logged today. Y hours left to fix that. |

> X = jours de série en cours. Y = 4 (de 20 h à minuit).

### 6. Activation — `activationNudge` · P1
**Nouveau.** La seule notification destinée à quelqu'un qui n'a jamais utilisé le
produit. Trois envois, puis silence définitif. S'arrête pour de bon dès la
première session terminée — lue sur les totaux et non sur la série courante,
pour ne jamais dire « zéro session » à quelqu'un qui en a fait dix le mois
dernier. Si la lecture échoue, elle se tait. Tap → `/ceo-mode`.

**J+1, 19 h**

| | FR | EN |
|---|---|---|
| Titre | Zéro session | Zero sessions |
| Corps | Tu as construit ton centre hier. Il n'a encore rien bloqué. Quinze minutes suffisent pour commencer. | You built your center yesterday. It has not blocked anything yet. Fifteen minutes is enough to start. |

**J+3, 19 h**

| | FR | EN |
|---|---|---|
| Titre | 3 jours, 0 session | 3 days, 0 sessions |
| Corps | Ton téléphone a gagné trois jours d'affilée. Une session renverse ça. | Your phone has won three days in a row. One session turns that around. |

**J+7, 19 h**

| | FR | EN |
|---|---|---|
| Titre | Dernier rappel | Last reminder |
| Corps | Une semaine, et pas une seule session. J'arrête de te le demander après celui-ci. | A week, and not one session. I will stop asking after this one. |

> Espacées et non consécutives : J+2 serait le même silence que l'utilisateur a
> choisi la veille, et un rappel qui arrive avant que rien ait pu changer se lit
> comme du harcèlement. La promesse du J+7 est tenue — un test le vérifie.

---

## Canal « Agenda » (`agenda`)

### 7. Résumé du matin — `agendaMorning` · P1
Déclencheur : 8 h 00, s'il y a au moins un événement ou une tâche ce jour-là.
Tap → `/dashboard`.

**Titre — variante « premier créneau nommé »** (dès qu'il y a un événement horaire) :

| | FR | EN |
|---|---|---|
| Titre | X · Y | X · Y |

> X = heure du premier événement horaire (ex. `09:30`).
> Y = titre de cet événement *(donnée utilisateur)*.

**Titre — variante repli** (journée faite uniquement d'événements toute-la-journée
et/ou de tâches) :

| | FR | EN |
|---|---|---|
| Titre | Aujourd'hui | Today |

**Corps** — les morceaux présents, joints par ` · ` :

| Cas | FR | EN |
|---|---|---|
| 1 événement | 1 événement | 1 event |
| X événements | X événements | X events |
| 1 tâche | 1 tâche | 1 task |
| X tâches | X tâches | X tasks |

> Exemples : `1 événement · 3 tâches` — `2 événements` — `X tâches`.

### 8. Événement dans 1 heure — `agendaEventSoon` · P1
Déclencheur : 1 h avant chaque événement horaire (les événements
toute-la-journée n'en ont pas). Tap → `/calendar`.

| | FR | EN |
|---|---|---|
| Titre | *(donnée utilisateur : titre de l'événement)* | idem |
| Corps | Dans 1 heure · X | Starts in 1 hour · X |

> X = heure de début (ex. `14:00`). Événement sans heure :
> **« Toute la journée »** / *« All day »*.

### 9. Rafale d'événements — `agendaEventCluster` · P1
Déclencheur : à partir de **3** rappels d'événements dans la même heure
d'horloge, ils fusionnent en une seule notification. Tap → `/calendar`.

| | FR | EN |
|---|---|---|
| Titre | X événements arrivent | X events coming up |
| Corps | • Titre 1<br>• Titre 2<br>• Titre 3 | idem |

> X = nombre d'événements fusionnés (≥ 3). Le corps liste les titres
> *(donnée utilisateur)*, un par ligne, préfixés de `• `.

### 10. Résumé de la veille — `agendaEveningSummary` · P2
Déclencheur : 20 h 00 la veille d'une journée qui contient des événements.
Premier candidat à sauter quand la limite quotidienne mord. Tap → `/calendar`.

| | FR | EN |
|---|---|---|
| Titre (1 événement) | Demain : 1 événement | Tomorrow: 1 event |
| Titre (X événements) | Demain : X événements | Tomorrow: X events |
| Corps | • 09:00  Titre 1<br>• 14:30  Titre 2 | idem |

> Un événement par ligne : `• ` + heure + deux espaces + titre
> *(donnée utilisateur)*. Sans heure : **« Toute la journée »** / *« All day »*.

### 11. Habitude à valider — `habitDue` · P1 · **rotation**
Déclencheur : à l'heure de rappel choisie sur l'habitude. **Maximum 3 par jour**,
les plus matinales gagnent — les autres sont couvertes par le résumé du matin.
Tap → `/habits`.

| | FR | EN |
|---|---|---|
| Titre | *(donnée utilisateur : nom de l'habitude)* | idem |

**Sans objectif chiffré**

| | FR | EN |
|---|---|---|
| Corps *(1)* | À valider avant ce soir. | Due before tonight. |
| Corps *(2)* | Toujours ouverte. Ce soir, c'est la limite. | Still open. Tonight is the deadline. |
| Corps *(3)* | Pas encore validée aujourd'hui. | Not logged yet today. |

**Avec objectif chiffré**

| | FR | EN |
|---|---|---|
| Corps *(1)* | X à valider avant ce soir. | X to log before tonight. |
| Corps *(2)* | X, avant ce soir. | X, before tonight. |
| Corps *(3)* | X encore à valider aujourd'hui. | X still to log today. |

> X = objectif + unité, ex. `30 minutes`, `10 pages`. La variante chiffrée
> n'apparaît que si l'habitude est de type `amount`, avec une valeur > 0 et une
> unité renseignée.

---

## Rotation

`rotatedKey()` dans `notification_scheduler.dart`. Trois clés tournent, chacune
sur trois formulations : `notif_streak_at_risk_body`, `notif_habit_due_body`,
`notif_habit_due_body_target`.

La variante est choisie **par la date**, pas au hasard. Le schedule est
reconstruit à chaque passage de l'app au premier plan ; si la formulation
bougeait avec l'horloge, une notification déjà posée sur l'écran verrouillé se
reformulerait sous les yeux du lecteur. Un décalage dérivé de la clé évite que
deux notifications d'un même jour avancent dans leurs variantes au même pas.

Pour tester les trois formulations : décaler la date de l'appareil d'un jour.

---

## Copie hors notification

Libellés de l'écran de réglages et noms de canaux Android / threads iOS. Ne
partent jamais en notification.

### Noms de canaux

| Clé | FR | EN |
|---|---|---|
| `notif_channel_blocking` | Blocage | Blocking |
| `notif_channel_blocking_desc` | Blackouts, limites d'écran et applications bloquées | Blackouts, screen limits and apps being blocked |
| `notif_channel_progression` | Progression | Progression |
| `notif_channel_progression_desc` | Séries, rangs et classement | Streaks, ranks and leaderboard |
| `notif_channel_agenda` | Agenda | Agenda |
| `notif_channel_agenda_desc` | Événements, habitudes et résumés du jour | Events, habits and daily summaries |

### Écran de réglages

| Clé | FR | EN |
|---|---|---|
| `notif_settings_title` | Notifications | Notifications |
| `notif_settings_entry` | Notifications | Notifications |
| `notif_settings_categories` | Catégories | Categories |
| `notif_settings_quiet_hours` | Heures silencieuses | Quiet hours |
| `notif_settings_quiet_from` | De | From |
| `notif_settings_quiet_to` | Jusqu'à | Until |
| `notif_settings_quiet_hint` | Rien ne sonne entre ces heures, sauf le blocage. | Nothing rings between these hours, except blocking. |
| `notif_settings_daily_cap` | Limite quotidienne | Daily limit |
| `notif_settings_cap_value` | X notifications par jour | X notifications per day |
| `notif_settings_cap_hint` | Au-delà, les moins importantes sont écartées pour la journée. | Above this count, the least important ones are dropped for the day. |
| `notif_settings_priority_note` | Une fin de blackout ou une limite d'écran atteinte passe toujours : c'est l'app qui fait son travail, pas du bruit. | A blackout ending or a screen limit being reached always gets through: those are the app doing its job, not noise. |
| `notif_settings_permission_off_title` | Notifications désactivées | Notifications are off |
| `notif_settings_permission_off_body` | iOS bloque toutes les notifications de WakeApp. Rien ci-dessous n'a d'effet tant qu'elles ne sont pas réactivées. | iOS is blocking every notification from WakeApp. Nothing below has any effect until you turn them back on. |
| `notif_settings_permission_off_action` | Activer | Turn on |

---

## Récapitulatif pour le test

| # | Notification | Canal | Tier | Comment la déclencher |
|---|---|---|---|---|
| 1 | Blackout terminé | blocking | P0 | Laisser une session aller au bout |
| 2 | Fin de pause | blocking | P1 | Créer une plage de repos qui finit dans > 5 min |
| 3 | Limite bientôt atteinte | blocking | *(Swift)* | Utiliser une app limitée jusqu'au seuil d'alerte |
| 4 | Limite atteinte | blocking | *(Swift)* | Épuiser la limite quotidienne d'une app |
| 5 | Série en danger | progression | P1 | Série ≥ 1 j, aucune session avant 20 h |
| 6 | Activation | progression | P1 | Compte neuf, aucune session ; J+1 / J+3 / J+7 à 19 h |
| 7 | Résumé du matin | agenda | P1 | ≥ 1 événement ou tâche du jour, attendre 8 h |
| 8 | Événement dans 1 h | agenda | P1 | Créer un événement horaire dans > 1 h |
| 9 | Rafale d'événements | agenda | P1 | Créer 3 événements dans la même heure |
| 10 | Résumé de la veille | agenda | P2 | Événements pour demain, attendre 20 h |
| 11 | Habitude à valider | agenda | P1 | Heure de rappel sur une habitude |

**Règles transverses**
- **P0** : jamais évincé, jamais silencié par les heures silencieuses ni la
  limite quotidienne.
- **P1** : pertinence dans la journée.
- **P2** : digests, premiers à sauter.
- Limite quotidienne : au-delà du plafond, les moins prioritaires sont écartées.
  Ordre de survie en P1 : reprise du blocage → activation → série → résumé du
  jour → habitudes → événements individuels.
- Fenêtre glissante de 72 h, 48 créneaux max (iOS n'en garde que 64).
