-- 20261010_4_rank_hours_completed_only.sql
--
-- Décision de Timo (10/10/2026) : une session Blackout abandonnée compte pour
-- rien, comme si elle n'avait pas eu lieu. Les heures de Blackout du rang ne
-- somment donc plus que les sessions terminées (`completed = true`), au lieu de
-- toutes les sessions closes (`end_time is not null`), qui créditaient la durée
-- PRÉVUE d'une session abandonnée.
--
-- Définition reprise telle quelle de la prod (pg_get_functiondef, 10/10/2026) ;
-- seule la clause de la somme des minutes `ceo_mode_sessions` change.
-- Impact mesuré avant écriture : 4 sessions abandonnées, 150 minutes retirées au
-- total ; heures max par compte 23 h avant comme après → aucun rang ne change
-- (premier palier horaire : Platinum, 60 h). La win streak ne comptait déjà que
-- les sessions terminées.

begin;

CREATE OR REPLACE FUNCTION public.refresh_user_gamification(p_user uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
AS $function$
declare
  v_completed_tasks int := 0;
  v_completed_habits int := 0;
  v_focus_minutes int := 0;
  v_focus_sessions_completed int := 0;
  v_ceo_minutes int := 0;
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

  select coalesce(sum(duration_minutes), 0) into v_focus_minutes
  from public.focus_sessions
  where created_by = p_user and completed = true;

  select count(*) into v_focus_sessions_completed
  from public.focus_sessions
  where created_by = p_user and completed = true;

  -- CEO Mode hours: finished sessions (end_time set).
  select coalesce(sum(duration_minutes), 0) into v_ceo_minutes
  from public.ceo_mode_sessions
  where created_by = p_user and completed = true;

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
    + (v_focus_minutes / 10)::int
    + (v_streak * 20);

  -- Criteria-based rank (matches what the app shows the user).
  if v_streak >= 500 and v_focus_minutes >= 15000 and v_ceo_minutes >= 15000 then
    v_rank_level := 7; v_rank_name := 'Awakened';
  elsif v_streak >= 365 and v_focus_minutes >= 12000 and v_ceo_minutes >= 6000 then
    v_rank_level := 6; v_rank_name := 'Immortal';
  elsif v_streak >= 180 and v_focus_minutes >= 12000 then
    v_rank_level := 5; v_rank_name := 'Diamond';
  elsif v_streak >= 90 and v_focus_minutes >= 3600 then
    v_rank_level := 4; v_rank_name := 'Platinum';
  elsif v_streak >= 50 then
    v_rank_level := 3; v_rank_name := 'Gold';
  elsif v_days_in_app >= 15 and v_streak >= 10 then
    v_rank_level := 2; v_rank_name := 'Silver';
  elsif v_days_in_app >= 7 and v_focus_sessions_completed >= 1 then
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
