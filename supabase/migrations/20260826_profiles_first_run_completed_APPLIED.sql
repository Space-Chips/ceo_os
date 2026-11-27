-- APPLIED 2026-08-26, by hand, through the dashboard SQL editor. Named the way
-- 20260730_revoke_profiles_email_APPLIED.sql is: the CLI's migration history
-- never saw this one, so a later `supabase db push` would offer to run it again.
--
-- DO NOT re-run the backfill below as it stands. It was correct exactly once:
-- on the day it ran, every row in `profiles` was an account that predated the
-- flag. Run again later it would sweep up everyone who has signed up since and
-- hide the guide from people who have never seen it. Anyone needing to replay
-- this against another environment should bound it, e.g.
--   and created_at < '2026-08-26'
--
-- Server-side "guided first run completed" flag on profiles.
--
-- The guide's memory lived only in device-local SharedPreferences, so a user
-- reconnecting on a NEW device was walked through the whole thing again even
-- though their account was fully set up. This mirrors `setup_completed`
-- (20260629): the control-center configuration already followed the user
-- across devices, the guide had nothing equivalent.

alter table public.profiles
  add column if not exists first_run_completed boolean not null default false;

-- Backfill: everyone who already has an account has been through the app, so
-- shipping this must not put the guide back in front of them. New sign-ups
-- keep the default (false) and are guided once.
update public.profiles
  set first_run_completed = true
  where first_run_completed = false;

-- RLS: the existing owner select/update policies on public.profiles already
-- cover this column (users read/update only their own row); no new policy.
