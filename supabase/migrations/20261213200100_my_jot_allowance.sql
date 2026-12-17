-- The app's own view of today's allowance, for the person calling. Runs with the caller's
-- rights, so row level security limits it to the caller's rows.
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
  select plan.id, plan.daily_jot_tokens, spent.used, greatest(plan.daily_jot_tokens - spent.used, 0)
  from plan, spent, me
  where me.id is not null;
$$;
revoke execute on function public.my_jot_allowance() from public, anon;
grant execute on function public.my_jot_allowance() to authenticated;
