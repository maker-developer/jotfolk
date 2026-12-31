-- Jotfolk: the most an agent may use in a day, picked by the person in its details. At it, the work
-- it's on ends with what's done and what's left, and it doesn't work again until the next day, by
-- itself or asked. It's counted as its details show it: what its runs of the day read and wrote.

alter table public.agents add column daily_tokens bigint
  constraint agents_daily_tokens_check check (daily_tokens is null or daily_tokens between 10000 and 1000000000);
comment on column public.agents.daily_tokens is 'The most tokens it may use in a day, read and written. Null: no limit.';

create or replace function public.agent_json(a public.agents)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'id', a.id, 'name', a.name, 'icon', a.icon, 'instructions', a.instructions, 'schedule', a.schedule,
    'next_run_at', a.next_run_at, 'can_write', a.can_write, 'write_root', a.write_root, 'web', a.web,
    'enabled', a.enabled, 'time_zone', a.time_zone, 'memory', a.memory, 'last_run_at', a.last_run_at, 'created_at', a.created_at,
    'voice', a.voice, 'daily_tokens', a.daily_tokens
  )
$$;

-- What its runs begun today have used, today being the person's. `p_except`: all but that run.
create function public.agent_spent(p_agent uuid, p_except uuid default null)
returns bigint
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  zone text;
  since timestamptz;
begin
  select a.time_zone into zone from public.agents a where a.id = p_agent;
  begin
    since := date_trunc('day', now() at time zone zone) at time zone zone;
  exception when others then
    -- One bad zone mustn't stop everybody's schedules.
    since := date_trunc('day', now() at time zone 'UTC') at time zone 'UTC';
  end;
  return (
    select coalesce(sum(r.input_tokens + r.output_tokens), 0)::bigint from public.agent_runs r
    where r.agent_id = p_agent and r.created_at >= since and r.id is distinct from p_except
  );
end;
$$;

create function public.agent_is_spent(p_agent uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select public.agent_spent(a.id) >= a.daily_tokens from public.agents a where a.id = p_agent and a.daily_tokens is not null), false)
$$;

-- Apart from agent_save, which older apps call without knowing of limits. Null takes it off.
create function public.agent_set_limit(p_id uuid, p_tokens bigint default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_tokens is not null and p_tokens not between 10000 and 1000000000 then
    raise exception 'Pick a limit from the list.' using errcode = '22023';
  end if;
  update public.agents a set daily_tokens = p_tokens, updated_at = now()
  where a.id = p_id and a.owner_id = auth.uid();
  if not found then
    raise exception 'There''s no such agent.' using errcode = 'P0002';
  end if;
end;
$$;

create or replace function public.agent_run(p_agent uuid, p_request text default '', p_trigger text default 'manual')
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  agent public.agents;
  made public.agent_runs;
begin
  select * into agent from public.agents a where a.id = p_agent and a.owner_id = uid;
  if agent.id is null then
    raise exception 'There''s no such agent.' using errcode = 'P0002';
  end if;
  if exists (select 1 from public.agent_runs r where r.agent_id = agent.id and r.status in ('queued', 'running', 'waiting')) then
    raise exception 'This agent is already working. Wait for it to finish, or stop it.' using errcode = '55006';
  end if;
  if (select count(*) from public.agent_runs r where r.owner_id = uid and r.status in ('queued', 'running')) >= 3 then
    raise exception 'Three of your agents are working already. Try again when one finishes.' using errcode = '54000';
  end if;
  if public.agent_is_spent(agent.id) then
    raise exception 'This agent has reached its limit for today. Raise it in its details, or wait until tomorrow.' using errcode = '54000';
  end if;
  insert into public.agent_runs (agent_id, owner_id, trigger, request)
  values (agent.id, uid, case when p_trigger = 'chat' then 'chat' else 'manual' end, left(coalesce(p_request, ''), 12000))
  returning * into made;
  perform public.agents_wake();
  return jsonb_build_object('id', made.id, 'agent_id', made.agent_id, 'status', made.status, 'created_at', made.created_at);
end;
$$;

-- One at its limit lets this time go by: its next one is on another day, or after the person raises it.
create or replace function public.agents_enqueue_due()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  agent public.agents;
  made integer := 0;
begin
  for agent in
    select * from public.agents a where a.enabled and a.next_run_at <= now() for update skip locked
  loop
    if not exists (select 1 from public.agent_runs r where r.agent_id = agent.id and r.status in ('queued', 'running', 'waiting'))
       and not public.agent_is_spent(agent.id) then
      insert into public.agent_runs (agent_id, owner_id, trigger) values (agent.id, agent.owner_id, 'schedule');
      made := made + 1;
    end if;
    update public.agents set next_run_at = public.agent_next_run(agent.schedule, now()) where id = agent.id;
  end loop;
  return made;
end;
$$;

revoke execute on function public.agent_spent(uuid, uuid), public.agent_is_spent(uuid) from public, anon, authenticated;
grant execute on function public.agent_spent(uuid, uuid), public.agent_is_spent(uuid) to service_role;
revoke execute on function public.agent_set_limit(uuid, bigint) from public, anon;
grant execute on function public.agent_set_limit(uuid, bigint) to authenticated;
