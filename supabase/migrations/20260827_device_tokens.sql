-- Device tokens for APNs push.
--
-- Everything WakeApp sends today is a local notification the device schedules
-- for itself, which means the app can only ever say things it already knows.
-- The notifications worth sending most — someone passed you on the leaderboard,
-- your rank changed — are facts the server discovers, so they need a channel
-- from the server to the phone. This table is that channel's address book.

create table if not exists public.device_tokens (
  id uuid primary key default gen_random_uuid(),
  created_by uuid not null references auth.users (id) on delete cascade,

  -- The APNs device token, hex-encoded. Unique across the table rather than per
  -- user: a phone handed to a second account must move with it, not end up
  -- delivering one person's notifications to the other.
  token text not null unique,

  platform text not null default 'ios' check (platform in ('ios', 'android')),

  -- APNs runs two disjoint environments and a token minted in one is rejected
  -- by the other, so the sender has to know which host to call. A debug build
  -- and a TestFlight build of the same app on the same phone differ here.
  environment text not null default 'production'
    check (environment in ('sandbox', 'production')),

  -- Which language to send in. The push is composed server-side, so without
  -- this it would go out in whatever the server assumed.
  locale text not null default 'en',

  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists device_tokens_created_by_idx
  on public.device_tokens (created_by);

alter table public.device_tokens enable row level security;

-- A device token identifies a phone. Read access to someone else's is enough to
-- send them notifications, so the policies are the narrow kind: your own rows,
-- nothing else. The Edge Function reads with the service role and bypasses this.
--
-- Dropped first so the whole file can be re-run. `create policy` has no
-- `if not exists`, and this migration may well be applied by hand from the SQL
-- editor before the CLI ever records it — at which point the next `db push`
-- would replay it.
drop policy if exists device_tokens_select_own on public.device_tokens;
create policy device_tokens_select_own on public.device_tokens
  for select using (auth.uid() = created_by);

drop policy if exists device_tokens_insert_own on public.device_tokens;
create policy device_tokens_insert_own on public.device_tokens
  for insert with check (auth.uid() = created_by);

drop policy if exists device_tokens_update_own on public.device_tokens;
create policy device_tokens_update_own on public.device_tokens
  for update using (auth.uid() = created_by)
  with check (auth.uid() = created_by);

drop policy if exists device_tokens_delete_own on public.device_tokens;
create policy device_tokens_delete_own on public.device_tokens
  for delete using (auth.uid() = created_by);

create or replace function public.touch_device_token()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists device_tokens_touch on public.device_tokens;
create trigger device_tokens_touch
  before update on public.device_tokens
  for each row execute function public.touch_device_token();
