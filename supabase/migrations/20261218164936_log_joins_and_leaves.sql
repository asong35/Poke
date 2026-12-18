-- Tell everyone in a game when a phone joins or leaves it, so the device
-- count and activity feed on every other screen update straight away.
create or replace function public.log_membership()
returns trigger
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
declare
  v_game uuid := coalesce(new.game_id, old.game_id);
begin
  -- Cascade from a deleted game: nothing left to tell.
  if not exists (select 1 from public.games g where g.id = v_game) then
    return coalesce(new, old);
  end if;

  if tg_op = 'INSERT' then
    -- The host is added automatically when the game is created.
    if exists (select 1 from public.games g where g.id = v_game and g.host_id = new.user_id) then
      return new;
    end if;
    insert into public.events (game_id, kind, detail, actor, actor_name)
    values (v_game, 'joined', jsonb_build_object('name', new.device_name), new.user_id, new.device_name);
    return new;
  end if;

  insert into public.events (game_id, kind, detail, actor, actor_name)
  values (v_game, 'left', jsonb_build_object('name', old.device_name), old.user_id, old.device_name);
  return old;
end;
$$;

revoke execute on function public.log_membership() from public, anon, authenticated;

drop trigger if exists members_log on public.members;
create trigger members_log after insert or delete on public.members
  for each row execute function public.log_membership();
