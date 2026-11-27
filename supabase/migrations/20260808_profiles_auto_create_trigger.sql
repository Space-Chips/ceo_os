-- Auto-create a public.profiles row for every auth user.
--
-- Regression fixed here: 20260629_profiles_setup_completed.sql introduced the
-- server-side `profiles.setup_completed` gate, but nothing ever created a
-- profiles row for a new sign-up. The app's markSetupCompletedRemote() used a
-- plain UPDATE, which silently touches 0 rows when the row is absent, so the
-- flag never persisted for anyone (verified: profiles empty for all users,
-- setup_completed NULL everywhere). That made `AuthProvider.hasCompletedSetup`
-- rely solely on a device-local flag: reinstalls re-onboarded, and any glitch
-- in that local flag dropped the home menu back to the 4-app default even
-- though the user had configured it.
--
-- The standard Supabase pattern: a SECURITY DEFINER trigger on auth.users that
-- seeds the profiles row. SECURITY DEFINER is required because the insert runs
-- inside the auth signup transaction, not under the new user's RLS context.

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.profiles (id, email, setup_completed)
  values (new.id, new.email, false)
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;

create trigger on_auth_user_created
  after insert on auth.users
  for each row
  execute function public.handle_new_user();

-- Backfill existing accounts that never got a profiles row. Mark setup as
-- completed for anyone who already has an app_settings row (a reliable proxy
-- for "has been through onboarding and configured the menu"), so live users
-- are NOT re-onboarded; brand-new users with no config stay false.
insert into public.profiles (id, email, setup_completed)
select u.id,
       u.email,
       (s.created_by is not null) as setup_completed
from auth.users u
left join public.app_settings s on s.created_by = u.id
where not exists (select 1 from public.profiles p where p.id = u.id)
on conflict (id) do nothing;
