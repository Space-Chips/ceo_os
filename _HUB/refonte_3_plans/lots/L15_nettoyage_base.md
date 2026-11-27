# L15 — Nettoyage de la base (différé)

Modèle : **Sonnet** · À lancer **après** que la version issue de L14 a tourné en
production sans incident. Dépend de : L14.

## Objectif

Retirer de la base ce que le code n'utilise plus, une fois qu'on est sûr que plus
aucune version active n'en dépend.

## Candidats (à revérifier contre le code et la prod au moment du lot)

- Triggers de quota `trg_*_free_limit` sur `pareto_tasks`, `habits`, `notes` et
  leurs fonctions (`_wakeapp_check_free_limit`, `_wakeapp_check_habits_free_limit`,
  `_wakeapp_free_limit`, `_wakeapp_enforcement_enabled`).
- Clés `app_configs` retirées du client : `focus_free_*`, `ceo_free_*`,
  `habits_free_limit`, `tasks_free_limit`, `notes_free_limit`, `premium_themes`,
  `launch_mode_enabled`, `free_themes`, `server_free_limits_enforced`.
- `sync_launch_entitlements()`.
- Table `focus_sessions` (attention : la fonction de rang et la streak la lisent
  encore comme historique figé — à réécrire avant toute suppression).
- Colonnes `focus_sessions_*` d'`advanced_daily_stats` / `advanced_lifetime_stats`.

## Sécurité à durcir (constat orchestrateur, 10/10)

`refresh_user_gamification(uuid)` est exécutable par `PUBLIC`, `anon` et
`authenticated` pour **n'importe quel** uuid : un visiteur anonyme peut déclencher
le recalcul du rang d'un autre compte. Le recalcul est déterministe (pas de fuite,
pas de corruption), mais c'est une écriture ouverte. À fermer : retirer `PUBLIC` et
`anon`, et refuser `p_user <> auth.uid()` pour `authenticated` (le client ne
l'appelle que pour lui-même, `user_repository.dart`).

## Règles

Chaque suppression : appelants SQL et Dart listés, sauvegarde (`pg_dump` de l'objet)
faite, SQL montré à Timo, oui explicite. Une migration par famille d'objets.
