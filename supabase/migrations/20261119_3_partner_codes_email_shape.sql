-- Codes partenaires : la forme d'une adresse email est vérifiée aussi
-- strictement par le serveur que par la page (Timo, 19/11/2026 : « ne pas
-- pouvoir enregistrer quelque chose qui n'a pas le format d'une adresse »).
-- Avant : n'importe quoi autour d'un @ et d'un point (« a@b.c » passait).
-- Que le domaine existe est vérifié par la page (DNS) : la base n'en a pas les
-- moyens.

create or replace function public.claim_partner_code(p_code text, p_email text)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_email text := lower(trim(p_email));
  v_code public.partner_codes%rowtype;
  v_used integer;
  v_pending integer;
  v_user uuid;
  v_status text;
begin
  select * into v_code from public.partner_codes where code = lower(trim(p_code));
  if not found then return jsonb_build_object('status', 'unknown'); end if;
  if not v_code.active then return jsonb_build_object('status', 'inactive'); end if;
  if v_code.access_ends_at <= now() then return jsonb_build_object('status', 'expired'); end if;

  select count(*) into v_used from public.partner_redemptions where code_id = v_code.id;
  if v_used >= v_code.max_redemptions then return jsonb_build_object('status', 'full'); end if;

  -- La même forme que la page : lettres, chiffres et . _ % + - avant le @, des
  -- labels séparés par des points après, une extension d'au moins 2 lettres.
  if v_email is null
     or v_email !~ '^[a-z0-9._%+-]+@[a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z]{2,}$'
     or position('..' in v_email) > 0
     or length(v_email) > 254 then
    return jsonb_build_object('status', 'invalid_email');
  end if;

  -- Plafond des emails en attente : trois fois les places, et au moins 200 de
  -- marge pour un petit code.
  select count(*) into v_pending
  from public.partner_pending_grants
  where code_id = v_code.id and applied_at is null;
  if v_pending >= greatest(v_code.max_redemptions * 3, v_code.max_redemptions + 200) then
    return jsonb_build_object('status', 'full');
  end if;

  insert into public.partner_pending_grants (code_id, email)
  values (v_code.id, v_email)
  on conflict (code_id, email) do nothing;

  select u.id into v_user
  from auth.users u
  where lower(u.email) = v_email and u.email_confirmed_at is not null
  limit 1;

  if v_user is not null then
    v_status := public._apply_partner_grant(v_user, v_code.id);
    if v_status in ('ok', 'already') then
      update public.partner_pending_grants
      set applied_at = coalesce(applied_at, now()), user_id = v_user
      where code_id = v_code.id and email = v_email;
    end if;
  end if;

  return jsonb_build_object(
    'status', 'ok',
    'partner_name', v_code.partner_name,
    'access_ends_at', v_code.access_ends_at);
end;
$$;

revoke all on function public.claim_partner_code(text, text) from public, anon, authenticated;
grant execute on function public.claim_partner_code(text, text) to anon, authenticated;
