-- Jotfolk: every agent can be called, each with a voice of its own, and does in the app all that
-- Jot does. An hour of calls a day for each account, adding up Jot's and all its agents'.

-- How they sound on a call: the voice's id, as its maker names it (functions/calls/relay.ts has the
-- list). None is the one it was born with, which the app works out.
alter table public.agents add column voice text constraint agents_voice_check check (voice is null or voice ~ '^[a-z]{2,24}$');
alter table public.profiles add column jot_voice text constraint profiles_jot_voice_check check (jot_voice is null or jot_voice ~ '^[a-z]{2,24}$');
comment on column public.profiles.jot_voice is 'How Jot sounds on a call, picked in its details.';
grant update (jot_voice) on public.profiles to authenticated;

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
    'voice', a.voice
  )
$$;

-- Apart from agent_save, which older apps call without knowing of voices.
create function public.agent_set_voice(p_id uuid, p_voice text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.agents a set voice = nullif(trim(coalesce(p_voice, '')), ''), updated_at = now()
  where a.id = p_id and a.owner_id = auth.uid();
  if not found then
    raise exception 'There''s no such agent.' using errcode = 'P0002';
  end if;
end;
$$;

-- What was said on calls with an agent: a line in its thread, on every device, and something the
-- agent knows the next time it works.
create table public.agent_calls (
  id uuid primary key default gen_random_uuid(),
  agent_id uuid not null references public.agents (id) on delete cascade,
  owner_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  seconds integer not null check (seconds between 0 and 7200),
  lines jsonb not null check (jsonb_typeof(lines) = 'array' and octet_length(lines::text) <= 200000),
  created_at timestamptz not null default now()
);
create index agent_calls_agent on public.agent_calls (agent_id, created_at desc);
create index agent_calls_owner on public.agent_calls (owner_id);
comment on table public.agent_calls is 'Calls with an agent: [{"me": bool, "text"}]. Written by the app when a call ends.';

alter table public.agent_calls enable row level security;
create policy "People read their agents' calls" on public.agent_calls for select to authenticated
  using (owner_id = (select auth.uid()));
create policy "People keep their agents' calls" on public.agent_calls for insert to authenticated
  with check (owner_id = (select auth.uid()) and exists (select 1 from public.agents a where a.id = agent_id and a.owner_id = (select auth.uid())));
revoke all on public.agent_calls from anon, authenticated;
grant select, insert (id, agent_id, seconds, lines) on public.agent_calls to authenticated;
grant select, insert, update, delete on public.agent_calls to service_role;

-- More room: a long voice note and the names of the files that go with it, and what the app brings
-- back, which can be the pages of a document or a website.
alter table public.agent_runs drop constraint agent_runs_request_check;
alter table public.agent_runs add constraint agent_runs_request_check check (char_length(request) <= 12000);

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
  insert into public.agent_runs (agent_id, owner_id, trigger, request)
  values (agent.id, uid, case when p_trigger = 'chat' then 'chat' else 'manual' end, left(coalesce(p_request, ''), 12000))
  returning * into made;
  perform public.agents_wake();
  return jsonb_build_object('id', made.id, 'agent_id', made.agent_id, 'status', made.status, 'created_at', made.created_at);
end;
$$;

create or replace function public.agent_answer(p_run uuid, p_text text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  -- What the app brings back carries its mark.
  is_app boolean := left(coalesce(p_text, ''), 5) = U&'\27E6app\27E7';
  answer text := left(trim(coalesce(p_text, '')), case when is_app then 40000 else 4000 end);
begin
  if answer = '' then
    raise exception 'Write an answer.' using errcode = '22023';
  end if;
  update public.agent_runs r
  set state = r.state || jsonb_build_object('answer', answer), status = 'queued', updated_at = now()
  where r.id = p_run and r.owner_id = uid and r.status = 'waiting';
  if not found then
    raise exception 'This run isn''t waiting for an answer.' using errcode = '55000';
  end if;
  -- The steps are what the person sees: of a long page the app read, a little is enough.
  insert into public.agent_steps (run_id, owner_id, kind, detail)
  values (p_run, uid, 'answer', case when is_app and char_length(answer) > 14000 then left(answer, 400) else answer end);
  perform public.agents_wake();
end;
$$;

-- An hour a day for each account.
create or replace function public.call_day_seconds()
returns integer language sql immutable set search_path = '' as $$ select 3600; $$;

-- Whether calls are on, and what's left of today for this person.
drop function public.call_allowance();
create function public.call_allowance(p_user uuid default null)
returns table (enabled boolean, day_limit integer, remaining integer)
language sql
stable
security definer
set search_path = ''
as $$
  select
    coalesce((select s.enabled from public.server_switches s where s.key = 'jot_calls'), false),
    public.call_day_seconds(),
    greatest(public.call_day_seconds() - coalesce((select c.seconds from public.jot_calls c where c.user_id = p_user and c.day = public.call_today()), 0), 0)::integer;
$$;

create or replace function public.call_add(p_user uuid, p_seconds integer, p_new boolean)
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
  return (select a.remaining from public.call_allowance(p_user) a);
end;
$$;

update public.server_switches set note = 'On: people can call Jot and their agents (beta), up to call_day_seconds() a day each account. Off, or missing: no calls.' where key = 'jot_calls';

revoke execute on function public.call_allowance(uuid) from public, anon, authenticated;
grant execute on function public.call_allowance(uuid) to service_role;
revoke execute on function public.agent_set_voice(uuid, text) from public, anon;
grant execute on function public.agent_set_voice(uuid, text) to authenticated;
