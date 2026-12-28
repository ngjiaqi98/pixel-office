-- =====================================================================
--  Pixel Office · Days 25, 26, 39, 40 + 41 · desks, decorations, saved boards, room chat, team lock, sticky notes
--  Paste ALL of this into Supabase → SQL Editor → New query → Run.
--  Safe to run more than once (also fine if you already ran the Day 25 one).
-- =====================================================================

-- 1. The table: one row per claimed desk.
create table if not exists public.desks (
  map        text not null,                 -- which office map (each map has its own desks)
  desk       text not null,                 -- the chair's position, like "17,6"
  owner      text not null,                 -- a random public ID for the person
  owner_key  text not null,                 -- a SECRET only the owner's browser knows
  name       text not null check (char_length(name) between 1 and 16),
  note       text not null default '' check (char_length(note) <= 60),
  updated_at timestamptz not null default now(),
  primary key (map, desk),                  -- one person per desk
  unique (map, owner)                       -- one desk per person
);
-- NEW ON DAY 26: what's on your desk (plants, mugs…) and your wall colour
alter table public.desks add column if not exists decor jsonb not null default '{}'::jsonb;

-- 2. Security: everyone may READ desks (but never the secret key).
--    Nobody may write to the table directly — only through the functions below,
--    which check your secret key, so nobody can steal or change your desk.
alter table public.desks enable row level security;
revoke all on public.desks from anon, authenticated;
grant select (map, desk, owner, name, note, decor, updated_at) on public.desks to anon, authenticated;
drop policy if exists "anyone can see desks" on public.desks;
create policy "anyone can see desks" on public.desks for select using (true);

-- 3. Claim a desk (only if it's free or already yours). Moves you if you had another one.
create or replace function public.claim_desk(p_map text, p_desk text, p_owner text, p_key text, p_name text)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  if char_length(p_key) < 20 or char_length(p_owner) > 40 or char_length(p_desk) > 12 then return false; end if;
  if exists (select 1 from desks where map = p_map and desk = p_desk and owner <> p_owner) then return false; end if;
  if exists (select 1 from desks where map = p_map and owner = p_owner and owner_key <> p_key) then return false; end if;
  delete from desks where map = p_map and owner = p_owner and desk <> p_desk;
  insert into desks (map, desk, owner, owner_key, name)
    values (p_map, p_desk, p_owner, p_key, left(trim(p_name), 16))
    on conflict (map, desk) do update set name = excluded.name, updated_at = now();
  return true;
end $$;

-- 4. Change your desk note, like "Back at 2pm 🍜".
create or replace function public.set_desk_note(p_map text, p_owner text, p_key text, p_note text)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  update desks set note = left(trim(p_note), 60), updated_at = now()
    where map = p_map and owner = p_owner and owner_key = p_key;
  return found;
end $$;

-- 5. NEW ON DAY 26: save your decorations (kept small, so nobody can stuff in huge data).
create or replace function public.set_desk_decor(p_map text, p_owner text, p_key text, p_decor jsonb)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  if jsonb_typeof(p_decor) <> 'object' or pg_column_size(p_decor) > 4000 then return false; end if;   -- DAY 41: room for sticky notes + plant
  update desks set decor = p_decor, updated_at = now()
    where map = p_map and owner = p_owner and owner_key = p_key;
  return found;
end $$;

-- 6. Give your desk back.
create or replace function public.release_desk(p_map text, p_owner text, p_key text)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  delete from desks where map = p_map and owner = p_owner and owner_key = p_key;
  return found;
end $$;

revoke all on function public.claim_desk(text, text, text, text, text) from public;
revoke all on function public.set_desk_note(text, text, text, text) from public;
revoke all on function public.set_desk_decor(text, text, text, jsonb) from public;
revoke all on function public.release_desk(text, text, text) from public;
grant execute on function public.claim_desk(text, text, text, text, text) to anon, authenticated;
grant execute on function public.set_desk_note(text, text, text, text) to anon, authenticated;
grant execute on function public.set_desk_decor(text, text, text, jsonb) to anon, authenticated;
grant execute on function public.release_desk(text, text, text) to anon, authenticated;

-- =====================================================================
--  NEW ON DAY 39: saved whiteboards + room chat history
-- =====================================================================

-- 7. Whiteboards: one row per board, holding all its lines.
create table if not exists public.boards (
  map        text not null,
  board      text not null check (char_length(board) <= 12),   -- like "52,1"
  segs       jsonb not null default '[]'::jsonb,               -- the lines
  updated_at timestamptz not null default now(),
  primary key (map, board)
);
alter table public.boards enable row level security;
revoke all on public.boards from anon, authenticated;
grant select on public.boards to anon, authenticated;
drop policy if exists "anyone can see boards" on public.boards;
create policy "anyone can see boards" on public.boards for select using (true);

-- Save a board (anyone in the office may draw, so anyone may save — but never anything huge).
create or replace function public.save_board(p_map text, p_board text, p_segs jsonb)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  if char_length(p_map) > 80 or char_length(p_board) > 12 or jsonb_typeof(p_segs) <> 'array'
     or pg_column_size(p_segs) > 500000 then return false; end if;
  insert into boards (map, board, segs) values (p_map, p_board, p_segs)
    on conflict (map, board) do update set segs = excluded.segs, updated_at = now();
  return true;
end $$;

-- 8. Room chat: only messages said INSIDE a room. Kept for 7 days, then deleted.
create table if not exists public.room_chat (
  id         bigserial primary key,
  map        text not null,
  room       text not null check (char_length(room) <= 40),
  name       text not null check (char_length(name) between 1 and 16),
  text       text not null check (char_length(text) between 1 and 120),
  created_at timestamptz not null default now()
);
create index if not exists room_chat_recent on public.room_chat (map, room, created_at desc);
alter table public.room_chat enable row level security;
revoke all on public.room_chat from anon, authenticated;
grant select on public.room_chat to anon, authenticated;
drop policy if exists "anyone can see room chat" on public.room_chat;
create policy "anyone can see room chat" on public.room_chat for select using (true);

create or replace function public.add_room_chat(p_map text, p_room text, p_name text, p_text text)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  if char_length(p_map) > 80 or char_length(p_room) > 40
     or char_length(trim(p_name)) not between 1 and 16 or char_length(trim(p_text)) not between 1 and 120 then return false; end if;
  insert into room_chat (map, room, name, text) values (p_map, p_room, trim(p_name), trim(p_text));
  delete from room_chat where created_at < now() - interval '7 days';   -- tidy up old messages
  return true;
end $$;

revoke all on function public.save_board(text, text, jsonb) from public;
revoke all on function public.add_room_chat(text, text, text, text) from public;
grant execute on function public.save_board(text, text, jsonb) to anon, authenticated;
grant execute on function public.add_room_chat(text, text, text, text) to anon, authenticated;

-- =====================================================================
--  NEW ON DAY 40: 🔐 team offices — lock the saved data
--  A team office's "map" name contains a secret scrambled from the team code.
--  So instead of letting anyone read the tables, you may only read ONE office's
--  rows, and only if you already know its (secret) name.
-- =====================================================================
revoke select on public.desks from anon, authenticated;
revoke select (map, desk, owner, name, note, decor, updated_at) on public.desks from anon, authenticated;   -- the Day 25 column grants too
revoke select on public.boards from anon, authenticated;
revoke select on public.room_chat from anon, authenticated;

create or replace function public.get_desks(p_map text)
returns table (desk text, owner text, name text, note text, decor jsonb)
language sql security definer set search_path = public stable as $$
  select desk, owner, name, note, decor from desks where map = p_map;
$$;

create or replace function public.get_boards(p_map text)
returns table (board text, segs jsonb)
language sql security definer set search_path = public stable as $$
  select board, segs from boards where map = p_map;
$$;

create or replace function public.get_room_chat(p_map text, p_room text)
returns table (name text, text text, created_at timestamptz)
language sql security definer set search_path = public stable as $$
  select name, text, created_at from room_chat
  where map = p_map and room = p_room and created_at > now() - interval '7 days'
  order by created_at desc limit 20;
$$;

revoke all on function public.get_desks(text) from public;
revoke all on function public.get_boards(text) from public;
revoke all on function public.get_room_chat(text, text) from public;
grant execute on function public.get_desks(text) to anon, authenticated;
grant execute on function public.get_boards(text) to anon, authenticated;
grant execute on function public.get_room_chat(text, text) to anon, authenticated;
