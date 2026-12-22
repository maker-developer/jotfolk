-- Agents are seen working: each one is a cursor that goes to the exact place in the app where
-- its run is (a page, a block, a day of the calendar, Home...). A step says its place, a new
-- kind of step says where the agent is going before it does the work, and the person's devices
-- are told on their live channel as it happens.
--
-- An agent's look, the shape and color of its cursor, is kept in agents.icon as
-- "cursor/<shape>/<color>" ("cursor/drop/blue"). Icons from before stay as they are.
--
-- Everything here only adds: apps from before ignore the new kind of step and the new event.

-- Apps read whether a run was quiet; the column came without the right to read it.
grant select (quiet) on public.agent_runs to authenticated;

alter table public.agent_steps
  -- {"in": "chat" | "home" | "projects" | "calendar" | "page" | "database" | "web", and what it
  -- needs of "page", "block", "row", "day", "url", "end"}. What was written also says its last
  -- block ("last") and up to 40 of them ("blocks"). Read by JotfolkCore's AgentPlace.
  add column if not exists place jsonb check (place is null or jsonb_typeof(place) = 'object');

alter table public.agent_steps drop constraint if exists agent_steps_kind_check;
alter table public.agent_steps add constraint agent_steps_kind_check
  check (kind in ('thinking', 'tool', 'message', 'question', 'answer', 'error', 'done', 'undone', 'going'));

-- MARK: - What was written, by its blocks

-- page_create_as, as before, and it also answers the ids of the page's new blocks, in order.
create or replace function public.page_create_as(p_owner uuid, p_title text, p_blocks jsonb, p_parent uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  owner uuid := p_owner;
  parent public.sync_records;
  target_user uuid := owner;
  target_share uuid;
  stamp double precision := extract(epoch from now());
  title text := left(trim(coalesce(p_title, '')), 200);
  sort_key text;
  made uuid := gen_random_uuid();
  page public.sync_records;
  ids jsonb := '[]'::jsonb;
begin
  if p_parent is not null then
    parent := public.mcp_target_page(owner, p_parent);
    target_user := parent.user_id;
    target_share := parent.share_id;
  end if;
  perform pg_advisory_xact_lock(hashtextextended(target_user::text, 0));

  select max(r.data ->> 'sortKey' collate "C") into sort_key
  from public.sync_records r
  where r.kind = 'page' and not r.deleted and coalesce(r.data ->> 'kind', 'document') <> 'row'
    and (case when p_parent is null
              then r.user_id = owner and r.share_id is null and r.data ->> 'parent' is null
              else r.data ->> 'parent' = p_parent::text end);

  insert into public.sync_records (user_id, kind, id, data, deleted, modified_at, device_id, seq, share_id)
  values (target_user, 'page', made, jsonb_build_object(
            'title', title, 'icon', null, 'kind', 'document', 'sortKey', public.mcp_key_after(sort_key),
            'style', 'sans', 'favorite', false, 'template', false, 'text', '', 'cover', null,
            'createdAt', stamp, 'updatedAt', stamp, 'trashedAt', null,
            'parent', p_parent::text, 'rowOf', null
          ), false, now(), 'mcp', nextval('public.sync_seq'), target_share)
  returning * into page;

  if p_blocks is not null and jsonb_typeof(p_blocks) = 'array' and jsonb_array_length(p_blocks) > 0 then
    ids := public.mcp_put_blocks(page, p_blocks);
  end if;
  perform public.mcp_notify(target_user, target_share);
  return jsonb_build_object('id', made, 'title', title, 'shared', target_share is not null, 'blocks', ids);
end;
$$;

-- MARK: - Telling the person's devices

-- Tells a person's devices what one of their agents is doing: "agent" on their live channel.
-- It carries ids, the kind and tool of the step, its place and the run's status, never words
-- (subject, detail, request and summary stay in their tables). The work matters more than the
-- news of it: whatever fails here is left in the log, and the write goes on.
create or replace function public.agent_tell(p_run uuid, p_step bigint, p_kind text, p_tool text, p_place jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  run public.agent_runs;
begin
  select * into run from public.agent_runs r where r.id = p_run;
  if run.id is null then
    return;
  end if;
  perform realtime.send(
    jsonb_build_object('agent', run.agent_id, 'run', run.id, 'step', p_step, 'kind', p_kind, 'tool', p_tool,
                       'place', p_place, 'status', run.status),
    'agent', 'user:' || run.owner_id::text, true);
exception when others then
  raise warning 'agent_tell: %', sqlerrm;
end;
$$;

create or replace function public.agent_step_told()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.agent_tell(new.run_id, new.id, new.kind, new.tool, new.place);
  return null;
end;
$$;

create or replace function public.agent_status_told()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.agent_tell(new.id, null, null, null, null);
  return null;
end;
$$;

revoke execute on function public.agent_tell(uuid, bigint, text, text, jsonb) from public, anon, authenticated;
revoke execute on function public.agent_step_told() from public, anon, authenticated;
revoke execute on function public.agent_status_told() from public, anon, authenticated;

drop trigger if exists agent_steps_told on public.agent_steps;
create trigger agent_steps_told
  after insert on public.agent_steps
  for each row execute function public.agent_step_told();

drop trigger if exists agent_runs_status_told on public.agent_runs;
create trigger agent_runs_status_told
  after update of status on public.agent_runs
  for each row when (old.status is distinct from new.status)
  execute function public.agent_status_told();
