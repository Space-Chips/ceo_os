-- Blackout sessions become the source of truth for the win streak.
--
-- `ceo_mode_sessions` had no `completed` column, unlike `focus_sessions`, so
-- the streak had no way to tell a finished session from an abandoned one.
-- The Dart side already knew: CeoModeProvider._endSession({required bool
-- completed}) carries the outcome and simply never persisted it. This column
-- is where it lands.
--
-- The default is FALSE on purpose: a row is inserted when the session STARTS,
-- and a session that is still running has not been completed. It flips to true
-- only when the session reaches its planned end.

alter table public.ceo_mode_sessions
  add column if not exists completed boolean not null default false;

-- Backfill for rows written before the column existed. Their outcome has to be
-- inferred, and the only evidence available is whether the session ran for as
-- long as it was meant to. The 60-second tolerance absorbs the delay between
-- the timer firing and the update landing.
--
-- Rows with no end_time are left FALSE: they were never closed, either because
-- the session is live right now or because the app died mid-session.
update public.ceo_mode_sessions
set completed = true
where end_time is not null
  and completed = false
  and extract(epoch from (end_time - start_time)) >= (duration_minutes * 60) - 60;

-- The streak rebuild scans a user's whole session history on every repair.
create index if not exists ceo_mode_sessions_created_by_end_time_idx
  on public.ceo_mode_sessions (created_by, end_time);
