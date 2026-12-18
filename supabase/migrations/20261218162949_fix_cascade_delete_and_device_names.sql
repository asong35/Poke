-- Deleting a game cascades to players and buyins, whose delete triggers then
-- tried to log an event against a game row that had already gone, failing the
-- foreign key and aborting the whole delete. Skip logging once the game is on
-- its way out; there is nothing left to show the feed to.
create or replace function public.log_event()
returns trigger
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
declare
  v_game   uuid;
  v_kind   text;
  v_detail jsonb := '{}'::jsonb;
  v_name   text;
begin
  if tg_table_name = 'buyins' then
    v_game := coalesce(new.game_id, old.game_id);
    select p.name into v_name from public.players p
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

  if not exists (select 1 from public.games g where g.id = v_game) then
    return coalesce(new, old);
  end if;

  insert into public.events (game_id, kind, detail, actor_name)
  values (
    v_game, v_kind, v_detail,
    (select m.device_name from public.members m
      where m.game_id = v_game and m.user_id = auth.uid())
  );

  return coalesce(new, old);
end;
$$;

revoke execute on function public.log_event() from public, anon, authenticated;

-- A device may name itself, so the activity feed can attribute what it does.
-- The host is auto-joined by trigger with no name, and everyone should be able
-- to correct their label later.
drop policy if exists members_name_self on public.members;
create policy members_name_self on public.members
  for update to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

grant update (device_name) on public.members to authenticated;
