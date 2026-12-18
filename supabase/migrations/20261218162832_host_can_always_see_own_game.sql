-- A game's own host can always see it, regardless of membership bookkeeping.
--
-- Without this, "insert ... returning" fails: RETURNING is evaluated while the
-- statement runs, but the AFTER INSERT trigger that records the host as a
-- member has not fired yet, so is_member() is still false and the row the
-- creator just wrote is invisible to them.
drop policy if exists games_select on public.games;
create policy games_select on public.games
  for select to authenticated
  using (host_id = auth.uid() or public.is_member(id));

drop function if exists public.whoami();
