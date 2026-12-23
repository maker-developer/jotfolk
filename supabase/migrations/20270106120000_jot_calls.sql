-- Jotfolk: calls with Jot, a beta. Ten minutes a day in all, adding up everyone's calls, while it's
-- being tried. The server that carries the call (functions/calls) counts them; the app only reads.
--
-- Turn the beta off:   update public.server_switches set enabled = false where key = 'jot_calls';
-- Its seconds a day are in public.call_day_seconds().

create table public.jot_calls (
  user_id uuid not null references auth.users (id) on delete cascade,
  day date not null,
  seconds integer not null default 0 check (seconds >= 0),
  calls integer not null default 0,
  updated_at timestamptz not null default now(),
  primary key (user_id, day)
);
comment on table public.jot_calls is 'Seconds each person has talked with Jot, by day. Written only by the server.';

alter table public.jot_calls enable row level security;
create policy "People see their own calls"
  on public.jot_calls for select to authenticated using ((select auth.uid()) = user_id);
revoke all on public.jot_calls from anon, authenticated;
grant select on public.jot_calls to authenticated;
grant select, insert, update, delete on public.jot_calls to service_role;

insert into public.server_switches (key, enabled, note) values
  ('jot_calls', true, 'On: people can call Jot (beta), up to call_day_seconds() a day adding up everyone. Off, or missing: no calls.')
on conflict (key) do nothing;

-- What the whole beta may talk in a day.
create function public.call_day_seconds()
returns integer language sql immutable set search_path = '' as $$ select 600; $$;

-- The beta's day, where it's being tried.
create function public.call_today()
returns date language sql stable set search_path = '' as $$ select (now() at time zone 'America/New_York')::date; $$;

-- Whether calls are on, and what's left of today for everyone.
create function public.call_allowance()
returns table (enabled boolean, day_limit integer, remaining integer)
language sql
stable
security definer
set search_path = ''
as $$
  select
    coalesce((select s.enabled from public.server_switches s where s.key = 'jot_calls'), false),
    public.call_day_seconds(),
    greatest(public.call_day_seconds() - coalesce((select sum(c.seconds) from public.jot_calls c where c.day = public.call_today()), 0), 0)::integer;
$$;

-- Adds seconds talked, and says what's left. `p_new`: it's the start of a call.
create function public.call_add(p_user uuid, p_seconds integer, p_new boolean)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.jot_calls as c (user_id, day, seconds, calls)
  values (p_user, public.call_today(), least(greatest(p_seconds, 0), 600), case when p_new then 1 else 0 end)
  on conflict (user_id, day) do update
    set seconds = c.seconds + excluded.seconds, calls = c.calls + excluded.calls, updated_at = now();
  return (select a.remaining from public.call_allowance() a);
end;
$$;

revoke execute on function public.call_day_seconds(), public.call_today(), public.call_allowance(), public.call_add(uuid, integer, boolean) from public, anon, authenticated;
grant execute on function public.call_day_seconds(), public.call_today(), public.call_allowance(), public.call_add(uuid, integer, boolean) to service_role;
