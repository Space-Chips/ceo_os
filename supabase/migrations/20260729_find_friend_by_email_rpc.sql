-- Privacy hardening: replace the client-side "search all profiles by email"
-- lookup (which required the profiles.email column to be publicly readable)
-- with a SECURITY DEFINER RPC that only does an EXACT match and returns just
-- the id + full_name. No enumeration, no email ever leaves the server.
--
-- This must be deployed BEFORE the app build that calls it. It is purely
-- additive and safe to run against the live DB (the current app does not call
-- it, so nothing breaks).

create or replace function public.find_friend_by_email(p_email text)
returns table (id uuid, full_name text)
language sql
security definer
set search_path = public
as $$
  select p.id, p.full_name
  from public.profiles p
  where lower(p.email) = lower(trim(p_email))
  limit 1;
$$;

-- Only logged-in users may call it; never anon.
revoke all on function public.find_friend_by_email(text) from public;
revoke all on function public.find_friend_by_email(text) from anon;
grant execute on function public.find_friend_by_email(text) to authenticated;
