-- 20261010_5_rank_criteria_blackout_live.sql
--
-- CONSTAT (10/10/2026, lot L10 puis vérification de l'orchestrateur sur la prod) :
-- `20260817_rank_criteria_blackout.sql` n'a JAMAIS été appliquée. La prod faisait
-- encore tourner la version Focus (20260726) : Bronze exigeait une session Focus
-- terminée et 7 jours dans l'app, Platinum/Diamond des heures Focus. Focus
-- n'existe plus dans l'app : aucun nouveau compte ne pouvait atteindre Bronze, et
-- l'écran Rang promettait des paliers Blackout que le serveur n'appliquait pas.
--
-- Ce fichier applique la fonction de 20260817 telle quelle, avec la décision D5
-- de Timo (10/10) : une session Blackout abandonnée compte pour rien, donc les
-- minutes Blackout ne somment que les sessions `completed = true`.
--   Awakened 500 j · 500 h | Immortal 365 j · 300 h | Diamond 180 j · 200 h
--   Platinum 90 j · 60 h   | Gold 50 j | Silver 15 j dans l'app · série 10
--   Bronze : une session Blackout (ou Focus historique) terminée
-- Heures = Blackout terminées + historique Focus figé (ajoutés).
--
-- Impact simulé en lecture seule avant écriture : 8 comptes Asleep → Bronze ;
-- 4 comptes plus bas d'un cran à cause d'une série retombée depuis leur dernier
-- calcul (l'ancienne fonction les aurait baissés aussi au prochain rafraîchissement).

begin;

CREATE OR REPLACE FUNCTION public.refresh_user_gamification(p_user uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
AS $function$
declare
  v_completed_tasks int := 0;
  v_completed_habits int := 0;
  v_blackout_minutes int := 0;
  v_blackout_sessions_completed int := 0;
  v_legacy_focus_minutes int := 0;
  v_days_in_app int := 0;
  v_points int := 0;
  v_rank_level int := 0;
  v_rank_name text := 'Asleep';
  v_streak int := 0;
  v_total int := 0;
  v_better int := 0;
  v_percentile int := 0;
begin
  select count(*) into v_completed_tasks
  from public.pareto_tasks
  where created_by = p_user and completed = true;

  select count(*) into v_completed_habits
  from public.habit_completions
  where created_by = p_user and completed = true;

  -- Blackout hours, current era. Completed sessions only (decision D5, Timo,
  -- 10/10/2026): an abandoned session counts for nothing.
  select coalesce(sum(duration_minutes), 0) into v_blackout_minutes
  from public.ceo_mode_sessions
  where created_by = p_user and completed = true;

  -- Blackout hours, frozen Focus era. Added, not replaced.
  select coalesce(sum(duration_minutes), 0) into v_legacy_focus_minutes
  from public.focus_sessions
  where created_by = p_user and completed = true;

  v_blackout_minutes := v_blackout_minutes + v_legacy_focus_minutes;

  -- Bronze counts finished sessions across both eras, so a user who earned it
  -- on Focus before the removal keeps it.
  select
    (select count(*) from public.ceo_mode_sessions
      where created_by = p_user and completed = true)
    + (select count(*) from public.focus_sessions
      where created_by = p_user and completed = true)
  into v_blackout_sessions_completed;

  select coalesce(current_streak, 0) into v_streak
  from public.win_streaks
  where created_by = p_user;

  select greatest(0, (current_date - coalesce(date(created_at), current_date)) + 1)
    into v_days_in_app
  from public.profiles
  where id = p_user;

  v_days_in_app := coalesce(v_days_in_app, 0);

  -- Legacy points, kept only as a secondary display metric.
  v_points := (v_completed_tasks * 5)
    + (v_completed_habits * 3)
    + (v_blackout_minutes / 10)::int
    + (v_streak * 20);

  -- Criteria-based rank (matches what the app shows the user).
  if v_streak >= 500 and v_blackout_minutes >= 30000 then
    v_rank_level := 7; v_rank_name := 'Awakened';
  elsif v_streak >= 365 and v_blackout_minutes >= 18000 then
    v_rank_level := 6; v_rank_name := 'Immortal';
  elsif v_streak >= 180 and v_blackout_minutes >= 12000 then
    v_rank_level := 5; v_rank_name := 'Diamond';
  elsif v_streak >= 90 and v_blackout_minutes >= 3600 then
    v_rank_level := 4; v_rank_name := 'Platinum';
  elsif v_streak >= 50 then
    v_rank_level := 3; v_rank_name := 'Gold';
  elsif v_days_in_app >= 15 and v_streak >= 10 then
    v_rank_level := 2; v_rank_name := 'Silver';
  elsif v_blackout_sessions_completed >= 1 then
    v_rank_level := 1; v_rank_name := 'Bronze';
  else
    v_rank_level := 0; v_rank_name := 'Asleep';
  end if;

  insert into public.user_ranks (created_by, rank_name, rank_level, total_rank_points, win_streak_bonus)
  values (p_user, v_rank_name, v_rank_level, v_points, v_streak)
  on conflict (created_by)
  do update set
    rank_name = excluded.rank_name,
    rank_level = excluded.rank_level,
    total_rank_points = excluded.total_rank_points,
    win_streak_bonus = excluded.win_streak_bonus,
    last_rank_change_date = to_char(now(), 'YYYY-MM-DD');

  insert into public.leaderboard_entries (created_by, rank_level, rank_name, win_streak, last_sync_date)
  values (p_user, v_rank_level, v_rank_name, v_streak, now())
  on conflict (created_by)
  do update set
    rank_level = excluded.rank_level,
    rank_name = excluded.rank_name,
    win_streak = excluded.win_streak,
    last_sync_date = excluded.last_sync_date;

  select count(*) into v_total from public.leaderboard_entries where opted_in = true;

  select count(*) into v_better
  from public.leaderboard_entries
  where opted_in = true and rank_level > v_rank_level;

  if v_total > 0 then
    v_percentile := greatest(1, round(((v_total - v_better)::numeric / v_total::numeric) * 100)::int);
  else
    v_percentile := 0;
  end if;

  update public.leaderboard_entries
  set percentile = v_percentile
  where created_by = p_user;
end;
$function$;

commit;
