-- Convert every user-owned table's FK to auth.users to ON DELETE CASCADE so
-- deleting an auth.users row (via the Supabase dashboard admin API, GDPR
-- account deletion, or manual SQL) removes all of that user's data in one
-- atomic step instead of failing with a foreign key violation.
--
-- The billing_webhook_events + family_time_members FKs stay ON DELETE SET
-- NULL (webhook history is kept for accounting; family membership rows keep
-- a null pointer). Only NO ACTION FKs (the default) are converted.
--
-- Idempotent: each block DROPs the existing constraint (which is the current
-- NO ACTION FK) and re-adds it with the same name but CASCADE semantics.

do $$
declare
  target_tables text[] := array[
    'profiles',
    'habits',
    'habit_completions',
    'calendar_events',
    'pareto_tasks',
    'app_settings',
    'user_ranks',
    'win_streaks',
    'focus_sessions',
    'notes',
    'objectives',
    'event_types',
    'leaderboard_entries',
    'friend_connections',
    'weekly_habit_scores',
    'weekly_contracts',
    'blocked_apps',
    'blocked_websites',
    'rest_periods',
    'approved_apps',
    'habit_logs',
    'block_lists'
  ];
  tbl text;
  fk_name text;
  fk_column text;
begin
  foreach tbl in array target_tables loop
    -- The profiles table uses its primary key column `id` as the FK to
    -- auth.users; every other table uses `created_by`.
    if tbl = 'profiles' then
      fk_name := 'profiles_id_fkey';
      fk_column := 'id';
    else
      fk_name := tbl || '_created_by_fkey';
      fk_column := 'created_by';
    end if;

    -- Drop existing constraint if present, then re-add with CASCADE.
    execute format(
      'alter table public.%I drop constraint if exists %I',
      tbl, fk_name
    );
    execute format(
      'alter table public.%I add constraint %I foreign key (%I) references auth.users(id) on delete cascade',
      tbl, fk_name, fk_column
    );
  end loop;
end $$;
