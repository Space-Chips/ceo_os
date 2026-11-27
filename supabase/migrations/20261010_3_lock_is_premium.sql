-- 20261010_3_lock_is_premium.sql
--
-- _wakeapp_is_premium(uuid) accepte n'importe quel uuid et reste exécutable par
-- anon et authenticated : avec l'UUID d'un compte, n'importe qui pouvait savoir
-- s'il est God. _wakeapp_access et _wakeapp_tier sont déjà fermées pour cette
-- raison (20261010_2_access_tiers.sql) ; celle-ci avait gardé ses anciens droits.
--
-- Vérifié en prod le 10/10/2026 avant d'écrire ce fichier :
--   • seuls les triggers de quota l'appellent, via _wakeapp_check_free_limit et
--     _wakeapp_check_habits_free_limit, toutes deux SECURITY DEFINER : elles
--     s'exécutent en tant que propriétaire et n'ont pas besoin de ce droit ;
--   • aucune policy RLS ne la référence ;
--   • le client Flutter ne l'appelle pas.

begin;

revoke all on function public._wakeapp_is_premium(uuid) from public, anon, authenticated;
grant execute on function public._wakeapp_is_premium(uuid) to service_role;

commit;
