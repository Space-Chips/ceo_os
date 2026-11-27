-- ✅ APPLIED 2026-07-30 via Supabase Management API (app build 1.1 live since 2026-07-29).
--    Verified after apply: anon email dump -> 401 permission denied;
--    select(id,full_name,avatar_url) -> 200 (leaderboard/friends still work).
--
-- Closes the real vulnerability: profiles has a table-wide `GRANT SELECT` to
-- anon/authenticated + an RLS policy USING(true), so ANY holder of the public
-- anon key (embedded in every app binary) could dump every user's email via
-- GET /rest/v1/profiles?select=email.
--
-- Verified live 2026-07-29: an anon-key request returned all 36 users' emails.
--
-- NOTE (important): a column-level `REVOKE SELECT (email)` is a NO-OP while a
-- table-wide `GRANT SELECT` exists — table privilege supersedes column privilege
-- (tested, confirmed). The correct fix is to drop the table-wide SELECT and
-- re-grant every column EXCEPT email. full_name / avatar_url stay readable so
-- the leaderboard and friend labels keep working. service_role (edge functions)
-- and the find_friend_by_email() definer function are unaffected.
--
-- SEQUENCING (critical):
--   1. Ship the app build that (a) reads its own email from auth.currentUser
--      instead of profiles.select(), (b) uses the find_friend_by_email() RPC,
--      (c) drops email from getPublicIdentityLabelsByUserIds.
--   2. Wait until that build is live on the App Store and users have updated.
--   3. THEN run this migration.
-- Running it earlier breaks the currently-installed app for users on the old
-- build (profile won't load, add-friend-by-email fails).

revoke select on public.profiles from anon;
revoke select on public.profiles from authenticated;

grant select (
  id, full_name, avatar_url, setup_completed, deletion_scheduled_at,
  deletion_reason, created_at
) on public.profiles to anon;

grant select (
  id, full_name, avatar_url, setup_completed, deletion_scheduled_at,
  deletion_reason, created_at
) on public.profiles to authenticated;
