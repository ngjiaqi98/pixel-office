-- =====================================================================
--  Pixel Office · Day 59 · 🔑 Name + PIN login
--  Paste ALL of this into Supabase → SQL Editor → New query → Run.
--  Safe to run more than once. (Run setup-desks.sql first if you never did.)
--
--  An account links a username + PIN to your "person" (the secret ID your
--  browser uses for your desk and 🍃). Log in on another browser or phone
--  and you get the same person back: same desk, same points, same character.
--  PINs are never stored — only a scrambled (bcrypt) version.
--  5 wrong PINs in a row lock the account for 15 minutes.
-- =====================================================================

create extension if not exists pgcrypto with schema extensions;

create table if not exists public.accounts (
  username     text primary key check (username ~ '^[a-z0-9_]{3,16}$'),
  pin_hash     text not null,
  owner        text not null unique,
  owner_key    text not null,
  profile      jsonb not null default '{}'::jsonb,       -- name, role, look
  fails        int not null default 0,
  locked_until timestamptz,
  created_at   timestamptz not null default now()
);
alter table public.accounts enable row level security;
revoke all on public.accounts from anon, authenticated;     -- nobody reads it directly, only through the functions below

-- Make an account for the person this browser already is.
create or replace function public.create_account(p_user text, p_pin text, p_owner text, p_key text, p_profile jsonb)
returns text language plpgsql security definer set search_path = public, extensions as $$
begin
  p_user := lower(trim(p_user));
  if p_user !~ '^[a-z0-9_]{3,16}$' then return 'bad-name'; end if;
  if p_pin !~ '^[0-9]{4,6}$' then return 'bad-pin'; end if;
  if length(p_owner) < 8 or length(p_key) < 20 then return 'bad-id'; end if;
  if pg_column_size(p_profile) > 2000 then return 'too-big'; end if;
  -- you can only attach a desk you really own (the desk's secret key must match)
  if exists (select 1 from desks where owner = p_owner and owner_key <> p_key) then return 'bad-id'; end if;
  if exists (select 1 from accounts where username = p_user) then return 'taken'; end if;
  if exists (select 1 from accounts where owner = p_owner) then return 'has-account'; end if;
  insert into accounts (username, pin_hash, owner, owner_key, profile)
  values (p_user, crypt(p_pin, gen_salt('bf')), p_owner, p_key, coalesce(p_profile, '{}'::jsonb));
  return 'ok';
end $$;

-- Log in: right PIN → your person's ID + secret + profile.
create or replace function public.login_account(p_user text, p_pin text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare a public.accounts;
begin
  select * into a from accounts where username = lower(trim(p_user));
  if not found then return jsonb_build_object('status', 'no-account'); end if;
  if a.locked_until is not null and a.locked_until > now() then
    return jsonb_build_object('status', 'locked', 'until', a.locked_until);
  end if;
  if a.pin_hash = crypt(coalesce(p_pin, ''), a.pin_hash) then
    update accounts set fails = 0, locked_until = null where username = a.username;
    return jsonb_build_object('status', 'ok', 'owner', a.owner, 'key', a.owner_key, 'profile', a.profile);
  end if;
  update accounts
     set fails = case when a.fails + 1 >= 5 then 0 else a.fails + 1 end,
         locked_until = case when a.fails + 1 >= 5 then now() + interval '15 minutes' else null end
   where username = a.username;
  return jsonb_build_object('status', 'wrong-pin', 'left', greatest(0, 4 - a.fails));
end $$;

-- Keep your character in sync (only the browser that knows your secret can do this).
create or replace function public.save_account_profile(p_user text, p_key text, p_profile jsonb)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  if pg_column_size(p_profile) > 2000 then return false; end if;
  update accounts set profile = p_profile where username = lower(trim(p_user)) and owner_key = p_key;
  return found;
end $$;

revoke all on function public.create_account(text, text, text, text, jsonb) from public;
revoke all on function public.login_account(text, text) from public;
revoke all on function public.save_account_profile(text, text, jsonb) from public;
grant execute on function public.create_account(text, text, text, text, jsonb) to anon, authenticated;
grant execute on function public.login_account(text, text) to anon, authenticated;
grant execute on function public.save_account_profile(text, text, jsonb) to anon, authenticated;
