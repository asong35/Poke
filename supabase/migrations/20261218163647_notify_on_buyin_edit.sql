-- The app lets you correct a buy-in's amount in place. The log trigger only
-- fired on insert and delete, so an edit produced no event and, now that
-- events drives every refresh, no other screen would ever see it.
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
    elsif tg_op = 'UPDATE' then
      if new.amount_cents is not distinct from old.amount_cents then
        return new;
      end if;
      v_kind := 'buyin_changed';
      v_detail := jsonb_build_object('player', v_name, 'amount', new.amount_cents, 'was', old.amount_cents);
    else
      if v_name is null then
        return old;
      end if;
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
    elsif new.presets is distinct from old.presets then
      v_kind := 'presets';
      v_detail := jsonb_build_object('presets', to_jsonb(new.presets));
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

drop trigger if exists buyins_log on public.buyins;
create trigger buyins_log after insert or update or delete on public.buyins
  for each row execute function public.log_event();
