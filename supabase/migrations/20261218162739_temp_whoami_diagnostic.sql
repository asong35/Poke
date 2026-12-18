-- Temporary: used to confirm auth.uid() resolves correctly inside a request
-- while diagnosing an RLS failure. Dropped by the next migration. Kept here
-- only so this history matches what was applied to the project.
create or replace function public.whoami()
returns jsonb
language sql
stable
as $$
  select jsonb_build_object(
    'auth_uid', auth.uid(),
    'auth_role', auth.role(),
    'current_user', current_user,
    'jwt_sub', current_setting('request.jwt.claims', true)::jsonb ->> 'sub'
  );
$$;
grant execute on function public.whoami() to authenticated;
