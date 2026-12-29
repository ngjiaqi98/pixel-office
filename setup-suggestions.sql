-- =====================================================================
--  Pixel Office · Day 61 · 📮 Suggestion box
--  Paste ALL of this into Supabase → SQL Editor → New query → Run.
--  Safe to run more than once.
--
--  Anyone in the office can post an idea (with their name, or anonymously),
--  👍 vote on ideas, and mark them 👀 planned / ✅ done / ❌ not doing.
--  Only the person who posted an idea can delete it.
--  Anonymous really means anonymous: nobody can read who posted it.
-- =====================================================================

create table if not exists public.suggestions (
  id         bigserial primary key,
  map        text not null,
  name       text not null,                                  -- "Anonymous" when posted anonymously
  text       text not null check (char_length(text) between 1 and 300),
  owner      text not null,                                  -- who posted (never sent back to anyone)
  owner_key  text not null,
  votes      text[] not null default '{}',                   -- owner IDs that voted 👍
  status     text not null default 'open' check (status in ('open', 'planned', 'done', 'no')),
  status_by  text,
  created_at timestamptz not null default now()
);
create index if not exists suggestions_map on public.suggestions (map, created_at desc);
alter table public.suggestions enable row level security;
revoke all on public.suggestions from anon, authenticated;     -- only through the functions below

-- Post an idea (max 5 a day each, so nobody can spam the box).
create or replace function public.add_suggestion(p_map text, p_name text, p_text text, p_owner text, p_key text)
returns bigint language plpgsql security definer set search_path = public as $$
declare new_id bigint;
begin
  p_text := trim(p_text);
  if char_length(p_map) > 80 or char_length(p_text) < 1 or char_length(p_text) > 300
     or length(p_owner) < 8 or length(p_key) < 20 then return -1; end if;
  if (select count(*) from suggestions where owner = p_owner and created_at > now() - interval '1 day') >= 5 then return -2; end if;
  insert into suggestions (map, name, text, owner, owner_key, votes)
  values (p_map, left(coalesce(nullif(trim(p_name), ''), 'Anonymous'), 16), p_text, p_owner, p_key, array[p_owner])
  returning id into new_id;
  return new_id;
end $$;

-- Read one office's ideas. "mine" uses your secret key, so nobody can test who wrote an anonymous one.
create or replace function public.get_suggestions(p_map text, p_owner text, p_key text)
returns table (id bigint, name text, text text, votes int, voted boolean, mine boolean, status text, status_by text, created_at timestamptz)
language sql security definer set search_path = public stable as $$
  select s.id, s.name, s.text, cardinality(s.votes), p_owner = any(s.votes), s.owner_key = p_key, s.status, s.status_by, s.created_at
  from suggestions s where s.map = p_map
  order by s.created_at desc limit 200;
$$;

-- 👍 vote / un-vote
create or replace function public.vote_suggestion(p_map text, p_id bigint, p_owner text)
returns int language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if length(p_owner) < 8 then return -1; end if;
  update suggestions
     set votes = case when p_owner = any(votes) then array_remove(votes, p_owner) else array_append(votes, p_owner) end
   where id = p_id and map = p_map
   returning cardinality(votes) into n;
  return coalesce(n, -1);
end $$;

-- 👀 planned / ✅ done / ❌ not doing / back to open
create or replace function public.set_suggestion_status(p_map text, p_id bigint, p_status text, p_name text)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  if p_status not in ('open', 'planned', 'done', 'no') then return false; end if;
  update suggestions set status = p_status, status_by = case when p_status = 'open' then null else left(p_name, 16) end
   where id = p_id and map = p_map;
  return found;
end $$;

-- 🗑️ delete your own idea
create or replace function public.delete_suggestion(p_map text, p_id bigint, p_key text)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  delete from suggestions where id = p_id and map = p_map and owner_key = p_key;
  return found;
end $$;

revoke all on function public.add_suggestion(text, text, text, text, text) from public;
revoke all on function public.get_suggestions(text, text, text) from public;
revoke all on function public.vote_suggestion(text, bigint, text) from public;
revoke all on function public.set_suggestion_status(text, bigint, text, text) from public;
revoke all on function public.delete_suggestion(text, bigint, text) from public;
grant execute on function public.add_suggestion(text, text, text, text, text) to anon, authenticated;
grant execute on function public.get_suggestions(text, text, text) to anon, authenticated;
grant execute on function public.vote_suggestion(text, bigint, text) to anon, authenticated;
grant execute on function public.set_suggestion_status(text, bigint, text, text) to anon, authenticated;
grant execute on function public.delete_suggestion(text, bigint, text) to anon, authenticated;
