-- Chip Ledger — live sync
--
-- Everything lives in a dedicated `poker` schema so this can sit alongside an
-- unrelated app in the same Supabase project without touching its tables.
--
-- Access model: there are no accounts. Each device signs in anonymously and
-- gets a JWT. Knowing a game's join code is what grants access to that one
-- game: join_game() is the only way to become a member, and every policy below
-- hangs off membership. A stranger with the publishable key and no code can
-- read nothing.

create schema if not exists poker;
grant usage on schema poker to anon, authenticated;

-- ---------------------------------------------------------------- tables ---

create table if not exists poker.games (
  id          uuid primary key default gen_random_uuid(),
  join_code   text not null unique,
  name        text not null,
  status      text not null default 'active' check (status in ('active', 'done')),
  presets     integer[] not null default '{20,50,100}',
  -- The game's own date, set by the device that created it, so a game started
  -- at 1am still belongs to the night before if that is how it was entered.
  played_at   timestamptz not null default now(),
  host_id     uuid not null default auth.uid(),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create table if not exists poker.members (
  game_id     uuid not null references poker.games(id) on delete cascade,
  user_id     uuid not null default auth.uid(),
  device_name text,
  joined_at   timestamptz not null default now(),
  primary key (game_id, user_id)
);

create table if not exists poker.players (
  id            uuid primary key default gen_random_uuid(),
  game_id       uuid not null references poker.games(id) on delete cascade,
  name          text not null,
  -- null until they cash out; 0 is a real result (busted with nothing).
  cashout_cents bigint,
  seat          integer not null default 0,
  created_at    timestamptz not null default now()
);

-- Append-only: two people adding a rebuy at the same moment each insert their
-- own row, so neither can clobber the other. Corrections delete a row rather
-- than editing a running total.
create table if not exists poker.buyins (
  id           uuid primary key default gen_random_uuid(),
  game_id      uuid not null references poker.games(id) on delete cascade,
  player_id    uuid not null references poker.players(id) on delete cascade,
  amount_cents bigint not null check (amount_cents > 0),
  created_at   timestamptz not null default now(),
  created_by   uuid default auth.uid()
);

-- Who did what, for the activity feed. Written by triggers rather than the
-- client so the feed still reflects reality if a client misbehaves.
create table if not exists poker.events (
  id         bigserial primary key,
  game_id    uuid not null references poker.games(id) on delete cascade,
  kind       text not null,
  detail     jsonb not null default '{}'::jsonb,
  actor      uuid default auth.uid(),
  actor_name text,
  at         timestamptz not null default now()
);

create index if not exists players_game_idx on poker.players (game_id);
create index if not exists buyins_game_idx  on poker.buyins  (game_id);
create index if not exists buyins_player_idx on poker.buyins (player_id);
create index if not exists events_game_idx  on poker.events  (game_id, id desc);
create index if not exists members_user_idx on poker.members (user_id);

-- ------------------------------------------------------------ membership ---

-- SECURITY DEFINER so a policy can call it without recursing through
-- members' own RLS.
create or replace function poker.is_member(p_game uuid)
returns boolean
language sql
security definer
stable
set search_path = poker, pg_catalog
as $$
  select exists (
    select 1 from poker.members m
    where m.game_id = p_game and m.user_id = auth.uid()
  );
$$;

-- The only door in. Knowing the code is the credential.
create or replace function poker.join_game(p_code text, p_device text default null)
returns uuid
language plpgsql
security definer
set search_path = poker, pg_catalog
as $$
declare
  v_game uuid;
begin
  if auth.uid() is null then
    raise exception 'not signed in';
  end if;

  select id into v_game from poker.games where join_code = upper(trim(p_code));
  if v_game is null then
    raise exception 'no such game';
  end if;

  insert into poker.members (game_id, user_id, device_name)
  values (v_game, auth.uid(), nullif(trim(coalesce(p_device, '')), ''))
  on conflict (game_id, user_id)
    do update set device_name = coalesce(excluded.device_name, poker.members.device_name);

  return v_game;
end;
$$;

revoke all on function poker.join_game(text, text) from public;
grant execute on function poker.join_game(text, text) to authenticated;

-- Whoever creates a game is its first member.
create or replace function poker.host_joins_own_game()
returns trigger
language plpgsql
security definer
set search_path = poker, pg_catalog
as $$
begin
  insert into poker.members (game_id, user_id)
  values (new.id, new.host_id)
  on conflict do nothing;
  return new;
end;
$$;

drop trigger if exists games_host_joins on poker.games;
create trigger games_host_joins
  after insert on poker.games
  for each row execute function poker.host_joins_own_game();

-- ------------------------------------------------------------- activity ----

create or replace function poker.log_event()
returns trigger
language plpgsql
security definer
set search_path = poker, pg_catalog
as $$
declare
  v_game  uuid;
  v_kind  text;
  v_detail jsonb := '{}'::jsonb;
  v_name  text;
begin
  if tg_table_name = 'buyins' then
    v_game := coalesce(new.game_id, old.game_id);
    select p.name into v_name from poker.players p
      where p.id = coalesce(new.player_id, old.player_id);
    if tg_op = 'INSERT' then
      v_kind := 'buyin';
      v_detail := jsonb_build_object('player', v_name, 'amount', new.amount_cents);
    else
      v_kind := 'buyin_removed';
      v_detail := jsonb_build_object('player', v_name, 'amount', old.amount_cents);
    end if;

  elsif tg_table_name = 'players' then
    v_game := coalesce(new.game_id, old.game_id);
    if tg_op = 'INSERT' then
      v_kind := 'player_added';
      v_detail := jsonb_build_object('player', new.name);
    elsif tg_op = 'DELETE' then
      v_kind := 'player_removed';
      v_detail := jsonb_build_object('player', old.name);
    elsif new.name is distinct from old.name then
      v_kind := 'player_renamed';
      v_detail := jsonb_build_object('player', new.name, 'was', old.name);
    elsif new.cashout_cents is distinct from old.cashout_cents then
      v_kind := 'cashout';
      v_detail := jsonb_build_object('player', new.name, 'amount', new.cashout_cents);
    else
      return coalesce(new, old);
    end if;

  elsif tg_table_name = 'games' then
    v_game := new.id;
    if new.status is distinct from old.status then
      v_kind := 'status';
      v_detail := jsonb_build_object('status', new.status);
    elsif new.name is distinct from old.name then
      v_kind := 'renamed';
      v_detail := jsonb_build_object('name', new.name);
    else
      return new;
    end if;
  else
    return coalesce(new, old);
  end if;

  insert into poker.events (game_id, kind, detail, actor_name)
  values (
    v_game, v_kind, v_detail,
    (select m.device_name from poker.members m
      where m.game_id = v_game and m.user_id = auth.uid())
  );

  return coalesce(new, old);
end;
$$;

drop trigger if exists buyins_log  on poker.buyins;
drop trigger if exists players_log on poker.players;
drop trigger if exists games_log   on poker.games;

create trigger buyins_log  after insert or delete on poker.buyins
  for each row execute function poker.log_event();
create trigger players_log after insert or update or delete on poker.players
  for each row execute function poker.log_event();
create trigger games_log   after update on poker.games
  for each row execute function poker.log_event();

create or replace function poker.touch_game()
returns trigger
language plpgsql
set search_path = poker, pg_catalog
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists games_touch on poker.games;
create trigger games_touch before update on poker.games
  for each row execute function poker.touch_game();

-- ------------------------------------------------------------------ RLS ----

alter table poker.games   enable row level security;
alter table poker.members enable row level security;
alter table poker.players enable row level security;
alter table poker.buyins  enable row level security;
alter table poker.events  enable row level security;

-- A signed-in device may start a game, but only as itself.
drop policy if exists games_insert on poker.games;
create policy games_insert on poker.games
  for insert to authenticated
  with check (host_id = auth.uid());

drop policy if exists games_select on poker.games;
create policy games_select on poker.games
  for select to authenticated
  using (poker.is_member(id));

drop policy if exists games_update on poker.games;
create policy games_update on poker.games
  for update to authenticated
  using (poker.is_member(id))
  with check (poker.is_member(id));

-- Only the host can delete a whole game; cascades take the rest.
drop policy if exists games_delete on poker.games;
create policy games_delete on poker.games
  for delete to authenticated
  using (host_id = auth.uid());

-- Members see who else is in the game they belong to. Joining goes through
-- join_game(); there is deliberately no insert policy.
drop policy if exists members_select on poker.members;
create policy members_select on poker.members
  for select to authenticated
  using (poker.is_member(game_id));

drop policy if exists members_leave on poker.members;
create policy members_leave on poker.members
  for delete to authenticated
  using (user_id = auth.uid());

drop policy if exists players_all on poker.players;
create policy players_all on poker.players
  for all to authenticated
  using (poker.is_member(game_id))
  with check (poker.is_member(game_id));

drop policy if exists buyins_all on poker.buyins;
create policy buyins_all on poker.buyins
  for all to authenticated
  using (poker.is_member(game_id))
  with check (poker.is_member(game_id));

-- The feed is readable by members and written only by the triggers above.
drop policy if exists events_select on poker.events;
create policy events_select on poker.events
  for select to authenticated
  using (poker.is_member(game_id));

grant select, insert, update, delete on poker.games, poker.players, poker.buyins to authenticated;
grant select, delete on poker.members to authenticated;
grant select on poker.events to authenticated;
grant usage on sequence poker.events_id_seq to authenticated;

-- ------------------------------------------------------------- realtime ----

alter publication supabase_realtime add table poker.games;
alter publication supabase_realtime add table poker.players;
alter publication supabase_realtime add table poker.buyins;
alter publication supabase_realtime add table poker.events;

-- Realtime needs the old row to evaluate RLS on delete.
alter table poker.players replica identity full;
alter table poker.buyins  replica identity full;
