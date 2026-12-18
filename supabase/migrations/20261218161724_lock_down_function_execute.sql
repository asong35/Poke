-- Supabase grants EXECUTE on public functions to anon/authenticated by
-- default, and "revoke ... from public" does not undo an explicit role grant.
-- Strip those down to only what each caller actually needs.

-- Trigger functions: never called directly. Triggers fire regardless of
-- EXECUTE, which is only checked when the trigger is created.
revoke execute on function public.log_event()           from public, anon, authenticated;
revoke execute on function public.host_joins_own_game() from public, anon, authenticated;
revoke execute on function public.touch_game()          from public, anon, authenticated;

-- Needed by RLS policies, which evaluate as the querying role, so
-- authenticated must keep it. It only ever reports whether *you* are a
-- member, so that is not a leak. anon has no business calling it.
revoke execute on function public.is_member(uuid) from public, anon;

-- The front door stays open to signed-in devices only. It already refuses
-- when auth.uid() is null, but there is no reason to expose it to anon.
revoke execute on function public.join_game(text, text) from public, anon;
