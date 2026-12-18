-- Short join codes: four digits the server picks, so a code is easy to read
-- out across the table.
--
-- Only 10,000 codes exist, so three things keep that safe enough for a home
-- game:
--   * the server picks every code; a client can neither choose nor change one
--   * join_game allows each device 8 misses per 10 minutes
--   * a code is released once its game has been idle for 2 days, so the
--     codes in use at any moment are few. A member who reopens an old game
--     gets a fresh one from reissue_join_code().

alter table public.games alter column join_code drop not null;
alter table public.games drop constraint if exists games_join_code_format;
alter table public.games add constraint games_join_code_format
  check (join_code is null or join_code ~ '^[0-9]{4}$') not valid;   -- games made before this keep their old code

-- Clients write only these columns; join_code and host_id are server-side.
revoke insert, update on public.games from authenticated;
grant insert (id, name, status, presets, played_at) on public.games to authenticated;
grant update (name, status, presets) on public.games to authenticated;

-- Internal: frees codes of idle games, then picks a free one.
create or replace function public._pick_join_code()
returns text
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
declare
  v_code text;
  i int;
begin
  update public.games g set join_code = null
   where g.join_code is not null
     and g.created_at < now() - interval '2 days'
     and not exists (select 1 from public.events e
                      where e.game_id = g.id and e.at > now() - interval '2 days');

  for i in 1..60 loop
    v_code := lpad(floor(random() * 10000)::int::text, 4, '0');
    if not exists (select 1 from public.games where join_code = v_code) then
      return v_code;
    end if;
  end loop;
  raise exception 'no free join codes';
end;
$$;
revoke execute on function public._pick_join_code() from public, anon, authenticated;

create or replace function public.assign_join_code()
returns trigger
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
begin
  new.join_code := public._pick_join_code();
  return new;
end;
$$;
revoke execute on function public.assign_join_code() from public, anon, authenticated;

drop trigger if exists games_assign_code on public.games;
create trigger games_assign_code before insert on public.games
  for each row execute function public.assign_join_code();

-- A member reopening a game whose code was released gets a new one.
create or replace function public.reissue_join_code(p_game uuid)
returns text
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
declare
  v_code text;
begin
  if auth.uid() is null or not public.is_member(p_game) then
    raise exception 'not a member';
  end if;
  select join_code into v_code from public.games where id = p_game for update;
  if v_code is null then
    v_code := public._pick_join_code();
    update public.games set join_code = v_code where id = p_game;
  end if;
  return v_code;
end;
$$;
revoke execute on function public.reissue_join_code(uuid) from public, anon;
grant execute on function public.reissue_join_code(uuid) to authenticated;

-- Failed join attempts, for the guess limit. Never readable by clients.
create table if not exists public.join_misses (
  user_id uuid not null,
  at      timestamptz not null default now()
);
create index if not exists join_misses_user_at on public.join_misses (user_id, at);
alter table public.join_misses enable row level security;
revoke all on public.join_misses from public, anon, authenticated;

-- A miss now returns null instead of raising, so the miss itself is recorded.
create or replace function public.join_game(p_code text, p_device text default null)
returns uuid
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
declare
  v_game uuid;
  v_code text := regexp_replace(coalesce(p_code, ''), '[^0-9A-Za-z]', '', 'g');
begin
  if auth.uid() is null then
    raise exception 'not signed in';
  end if;

  if (select count(*) from public.join_misses
       where user_id = auth.uid() and at > now() - interval '10 minutes') >= 8 then
    raise exception 'too many attempts';
  end if;

  select id into v_game from public.games where join_code = upper(v_code);
  if v_game is null then
    insert into public.join_misses (user_id) values (auth.uid());
    delete from public.join_misses where at < now() - interval '1 day';
    return null;
  end if;

  insert into public.members (game_id, user_id, device_name)
  values (v_game, auth.uid(), nullif(trim(coalesce(p_device, '')), ''))
  on conflict (game_id, user_id)
    do update set device_name = coalesce(excluded.device_name, public.members.device_name);

  return v_game;
end;
$$;
revoke all on function public.join_game(text, text) from public, anon;
grant execute on function public.join_game(text, text) to authenticated;
