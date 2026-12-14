-- Provisional, for development: a developer account can reset today's Jot usage by typing
-- /reset to Jot. Only accounts marked as developers (by hand, on the server) can; for
-- everyone else the call is refused. Remove before launch.

alter table public.profiles add column is_developer boolean not null default false;
comment on column public.profiles.is_developer is 'Set by hand on the server. Developer accounts can reset their Jot usage (provisional).';

create function public.dev_reset_my_jot_usage()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'Sign in first.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.profiles where id = uid and is_developer) then
    raise exception 'Only developer accounts can reset their usage.' using errcode = '42501';
  end if;
  delete from public.jot_usage where user_id = uid and day = (now() at time zone 'utc')::date;
  return true;
end;
$$;

revoke execute on function public.dev_reset_my_jot_usage() from public, anon;
grant execute on function public.dev_reset_my_jot_usage() to authenticated;
