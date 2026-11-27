# L06 — Blackout gratuit : 1 session par jour, 30 minutes max

Modèle : **Sonnet** · Vague 2 · Dépend de : L02 · Bloque : L07.

## Avant tout

1. `flutter pub get`, état de départ `flutter analyze` + `LANG=en_US.UTF-8 flutter test`.
2. Lis `_HUB/refonte_3_plans/PLAN.md` (§1, §2.4, §4.2, §7 piège 6).
3. Charge le skill `clean-build-flutter`.

## Objectif

Gratuit : **une** session Blackout par jour calendaire local, **30 minutes** au
plus. Pro et God : aucune limite. La limite se voit **avant** que l'utilisateur
tente de démarrer : durées verrouillées dans le sélecteur, bouton qui annonce la
prochaine session.

## État actuel (vérifié le 09/10/2026)

- `canStartCeoSession` (dans `premium_repository.dart` ou ce que L02 en a laissé —
  vérifie) : fenêtre **hebdomadaire**, durée max `0` = illimitée, filtre sur
  `started_at` alors que la colonne est **`start_time`** → erreur avalée, compte = 0,
  la limite ne se déclenche jamais. `_dayStartIso` existe mais n'est pas appelé.
- Sélecteur : `CupertinoPicker` 15, 30, 45, 60, 75, 90, 120, 150, 180, 210, 240
  (`lib/features/ceo_mode/ceo_mode_screen.dart:63-75`, :612-653). Défaut 30
  (`ceo_mode_provider.dart:85`). Rien n'est verrouillé.
- Le widget iOS ouvre `ceoos:///ceo-mode?start=1&duration=120` ; l'écran borne la
  durée à 15-240 (`ceo_mode_screen.dart:113-130`).
- Insertion de la session : `lib/core/repositories/ceo_mode_repository.dart:26-32`.

## À construire

1. **`lib/core/access/blackout_policy.dart`** — logique pure, horloge injectée :
   ```dart
   BlackoutAllowance evaluate({
     required AccessTier tier,
     required int sessionsStartedToday,
     required AccessConfig config,     // blackout_free_daily_sessions, blackout_free_max_minutes
   });
   // → maxMinutes (null = illimité), canStartNow, nextAvailableAt (minuit local si épuisé)
   ```
   Une session **démarrée** compte, qu'elle soit terminée ou abandonnée.
2. **Compte du jour** dans `ceo_mode_repository.dart` : sessions dont `start_time`
   est entre minuit local et maintenant (convertis les bornes locales en UTC pour la
   requête). Une erreur réseau ne doit **pas** donner une session gratuite de plus :
   en cas d'échec, refuse le démarrage avec un message d'erreur clair (pas le paywall).
3. **Provider / écran** :
   - durées au-delà de `maxMinutes` affichées avec un cadenas ; les choisir ouvre
     `showPaywall(context, feature: PaidFeature.blackoutUnlimited)` ;
   - session du jour déjà utilisée : le bouton de démarrage devient « Prochaine
     session demain » + un lien « Illimité avec Pro » qui ouvre le paywall ;
   - deep link du widget : durée ramenée à `maxMinutes` pour le gratuit ;
   - vérification refaite au moment du démarrage (la valeur affichée peut être périmée).
4. **Supprimer** `canStartCeoSession`, les champs `ceoModeFreeWeeklyLimit` /
   `ceoModeFreeMinutesLimit` et la lecture de `ceo_free_weekly_limit` /
   `ceo_free_max_duration_minutes`. Si `premium_repository.dart` est alors vide,
   supprime le fichier (liste ses appelants avant).

## Possède

`lib/core/access/blackout_policy.dart` (nouveau), `lib/core/access/access_config.dart`
(retrait des anciennes clés CEO seulement), `lib/core/repositories/ceo_mode_repository.dart`,
`lib/core/providers/ceo_mode_provider.dart`, `lib/features/ceo_mode/ceo_mode_screen.dart`,
`lib/core/repositories/premium_repository.dart`, `test/blackout_policy_test.dart`
(nouveau), `test/ceo_mode_picker_test.dart` (nouveau), bloc de traduction `L06`.

## Ne touche pas

Le code natif et `screen_time_service.dart` (L07), la carte Blackout de l'accueil
(L05), le paywall (L08).

## Gates de fin

- [ ] `test/blackout_policy_test.dart`, au minimum :
  - gratuit, 0 session aujourd'hui ⇒ peut démarrer, max 30 ;
  - gratuit, 1 session à 23:59 la veille ⇒ peut démarrer aujourd'hui à 00:01 ;
  - gratuit, 1 session aujourd'hui à 00:01 ⇒ ne peut pas, `nextAvailableAt` = minuit suivant ;
  - gratuit, session abandonnée aujourd'hui ⇒ compte quand même ;
  - pro et god ⇒ illimité quelle que soit l'heure ou le compte ;
  - valeurs de config différentes (2 sessions, 45 min) respectées.
- [ ] `test/ceo_mode_picker_test.dart` : en gratuit, 45 min et plus portent un cadenas ; en pro, aucun.
- [ ] `grep -rn "started_at" lib/core/repositories/ceo_mode_repository.dart lib/core/access/` → aucun résultat.
- [ ] `grep -rn "canStartCeoSession\|ceoModeFreeWeeklyLimit\|ceo_free_weekly_limit" lib/` → aucun résultat.
- [ ] `flutter analyze` : 0 erreur, aucun nouveau warning sur les fichiers touchés.
- [ ] `LANG=en_US.UTF-8 flutter test` : tout vert.
- [ ] Commit sur ta branche, message en français.

## Rapport final

Fichiers touchés, comportement exact en cas d'erreur réseau, sorties des gates.
