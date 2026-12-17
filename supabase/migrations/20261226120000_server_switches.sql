-- Jotfolk: switches the server reads, so behaviour can change without a new app or function.
-- Flip one in the dashboard (Table Editor -> server_switches) or with SQL, e.g.
--   update public.server_switches set enabled = true where key = 'jot_daily_limit';
-- Takes effect on the next request.

create table public.server_switches (
  key text primary key,
  enabled boolean not null,
  note text not null default '',
  updated_at timestamptz not null default now()
);
comment on table public.server_switches is 'On/off switches read by the server. Changed only from the dashboard or SQL, never by the app.';

alter table public.server_switches enable row level security;
create policy "Switches are readable by signed-in people"
  on public.server_switches for select to authenticated using (true);
grant select on public.server_switches to authenticated;

insert into public.server_switches (key, enabled, note) values
  ('jot_daily_limit', false, 'On: each plan''s daily assistant allowance applies. Off: no daily limit for anyone (usage is still recorded). Turn on before launch.');

create function public.touch_server_switch()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;
create trigger server_switches_touch before update on public.server_switches
  for each row execute function public.touch_server_switch();

-- Whether the daily limit applies right now. Missing switch: the limit applies (safe default).
create function public.jot_limit_enabled()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select s.enabled from public.server_switches s where s.key = 'jot_daily_limit'), true);
$$;
revoke execute on function public.jot_limit_enabled() from public, anon;
grant execute on function public.jot_limit_enabled() to authenticated, service_role;

-- With the limit off, the plan reads 'unlimited' and nothing runs out; usage still counts.
create or replace function public.jot_allowance(p_user uuid, p_is_guest boolean)
returns table (plan_id text, daily_limit integer, used bigint, remaining bigint)
language sql
stable
security definer
set search_path = ''
as $$
  with plan as (
    select p.id, p.daily_jot_tokens
    from public.plans p
    where p.id = case
      when p_is_guest then 'guest'
      else coalesce((select pr.plan_id from public.profiles pr where pr.id = p_user), 'free')
    end
  ), spent as (
    select coalesce(sum(u.input_tokens + u.output_tokens), 0)::bigint as used
    from public.jot_usage u
    where u.user_id = p_user and u.day = (now() at time zone 'utc')::date
  )
  select
    case when public.jot_limit_enabled() then plan.id else 'unlimited' end,
    case when public.jot_limit_enabled() then plan.daily_jot_tokens else 2147483647 end,
    spent.used,
    case when public.jot_limit_enabled() then greatest(plan.daily_jot_tokens - spent.used, 0) else 2147483647 end
  from plan, spent;
$$;

create or replace function public.my_jot_allowance()
returns table (plan_id text, daily_limit integer, used bigint, remaining bigint)
language sql
stable
security invoker
set search_path = ''
as $$
  with me as (
    select (select auth.uid()) as id,
           coalesce(((select auth.jwt()) ->> 'is_anonymous')::boolean, false) as is_guest
  ), plan as (
    select p.id, p.daily_jot_tokens
    from public.plans p, me
    where p.id = case
      when me.is_guest then 'guest'
      else coalesce((select pr.plan_id from public.profiles pr where pr.id = me.id), 'free')
    end
  ), spent as (
    select coalesce(sum(u.input_tokens + u.output_tokens), 0)::bigint as used
    from public.jot_usage u, me
    where u.user_id = me.id and u.day = (now() at time zone 'utc')::date
  )
  select
    case when public.jot_limit_enabled() then plan.id else 'unlimited' end,
    case when public.jot_limit_enabled() then plan.daily_jot_tokens else 2147483647 end,
    spent.used,
    case when public.jot_limit_enabled() then greatest(plan.daily_jot_tokens - spent.used, 0) else 2147483647 end
  from plan, spent, me
  where me.id is not null;
$$;
