-- Agents: helpers that work on the server on their own, with a task in the person's words.
--
-- A person makes an agent (in the app, usually by asking Jot in the chat): a name, its task,
-- when it works (by hand, every hour, every day or on some days at a time) and what it may
-- change. Each time it works is a run. The Edge Function `agents` carries the runs forward a
-- few steps at a time with OpenAI's Responses API: pg_cron wakes it every minute, and the app
-- wakes it at once when a run starts or gets an answer. A run keeps where it got to (the last
-- response at OpenAI and what it is waiting for), so it can work for as long as it needs
-- although each wake lasts at most a couple of minutes.
--
-- What an agent reads and writes goes through the same functions as the MCP links, by owner
-- (the *_as functions below, which only the server calls); writes land in sync_records like a
-- device's push and the live channels are told, so the person's devices show them at once.
-- Every change a run makes is noted with what it replaced, so the run can be undone.

create extension if not exists pg_cron;
create extension if not exists pg_net;

-- MARK: - Reading and writing pages by owner

-- The MCP functions, by owner instead of by link: the links' functions below now check the
-- link and hand its owner to these. Only the server calls them.
create function public.page_search_as(p_owner uuid, p_query text, p_limit integer default 20)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  owner uuid := p_owner;
  shares uuid[] := public.mcp_shares(owner);
  words text[] := array(
    select '%' || replace(replace(replace(w, '\', '\\'), '%', '\%'), '_', '\_') || '%'
    from regexp_split_to_table(lower(trim(coalesce(p_query, ''))), '\s+') as w
    where w <> ''
    limit 8
  );
begin
  return coalesce((
    select jsonb_agg(public.mcp_page_summary(p.rec) order by p.title_hit desc, p.edited desc nulls last)
    from (
      select r as rec,
             (select bool_and(lower(r.data ->> 'title') like w) from unnest(words) as w) as title_hit,
             (r.data ->> 'updatedAt')::double precision as edited
      from public.sync_records r
      where r.kind = 'page' and public.mcp_readable(r, owner, shares)
        and cardinality(words) > 0
        and (select bool_and(lower(coalesce(r.data ->> 'title', '') || ' ' || coalesce(r.data ->> 'text', '')) like w)
             from unnest(words) as w)
      order by title_hit desc, edited desc nulls last
      limit least(greatest(coalesce(p_limit, 20), 1), 50)
    ) p
  ), '[]'::jsonb);
end;
$$;

create function public.page_recent_as(p_owner uuid, p_limit integer default 20, p_rows boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  owner uuid := p_owner;
  shares uuid[] := public.mcp_shares(owner);
begin
  return coalesce((
    select jsonb_agg(public.mcp_page_summary(p.rec) order by p.edited desc nulls last)
    from (
      select r as rec, (r.data ->> 'updatedAt')::double precision as edited
      from public.sync_records r
      where r.kind = 'page' and public.mcp_readable(r, owner, shares) and (p_rows or coalesce(r.data ->> 'kind', 'document') <> 'row')
      order by edited desc nulls last
      limit least(greatest(coalesce(p_limit, 20), 1), 100)
    ) p
  ), '[]'::jsonb);
end;
$$;

create function public.page_read_as(p_owner uuid, p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  owner uuid := p_owner;
  shares uuid[] := public.mcp_shares(owner);
  target public.sync_records;
  db_id uuid;
  result jsonb;
begin
  select * into target from public.sync_records r
  where r.kind = 'page' and r.id = p_id and public.mcp_readable(r, owner, shares) limit 1;
  if target.id is null then
    return null;
  end if;

  result := jsonb_build_object(
    'page', public.mcp_page_summary(target) || jsonb_build_object('createdAt', target.data -> 'createdAt'),
    'path', coalesce((
      with recursive up(id, depth) as (
        select (target.data ->> 'parent')::uuid, 1 where target.data ->> 'parent' is not null
        union all
        select (r.data ->> 'parent')::uuid, up.depth + 1
        from up join public.sync_records r on r.kind = 'page' and r.id = up.id and public.mcp_readable(r, owner, shares)
        where r.data ->> 'parent' is not null and up.depth < 20
      )
      select jsonb_agg(jsonb_build_object('id', r.id, 'title', coalesce(r.data ->> 'title', '')) order by up.depth desc)
      from up join public.sync_records r on r.kind = 'page' and r.id = up.id and public.mcp_readable(r, owner, shares)
    ), '[]'::jsonb),
    'blocks', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', r.id,
               'type', r.data ->> 'type',
               'text', coalesce(r.data ->> 'text', ''),
               'indent', coalesce((r.data ->> 'indent')::integer, 0),
               'checked', coalesce((r.data ->> 'checked')::boolean, false),
               'payload', r.data -> 'payload',
               'asset', r.data -> 'asset'
             ) order by r.data ->> 'sortKey' collate "C", r.id)
      from public.sync_records r
      where r.kind = 'block' and r.data ->> 'page' = p_id::text and public.mcp_readable(r, owner, shares)
    ), '[]'::jsonb),
    'children', coalesce((
      select jsonb_agg(public.mcp_page_summary(r) order by r.data ->> 'sortKey' collate "C", r.id)
      from public.sync_records r
      where r.kind = 'page' and r.data ->> 'parent' = p_id::text and public.mcp_readable(r, owner, shares)
        and coalesce(r.data ->> 'kind', 'document') <> 'row'
    ), '[]'::jsonb)
  );

  if coalesce(target.data ->> 'kind', 'document') = 'database' then
    select r.id into db_id from public.sync_records r
    where r.kind = 'database' and r.data ->> 'host' = p_id::text and public.mcp_readable(r, owner, shares) limit 1;
    result := result || jsonb_build_object(
      'properties', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'id', r.id, 'name', coalesce(r.data ->> 'name', ''), 'type', r.data ->> 'type', 'config', r.data -> 'config'
               ) order by r.data ->> 'sortKey' collate "C", r.id)
        from public.sync_records r
        where r.kind = 'property' and r.data ->> 'database' = db_id::text and public.mcp_readable(r, owner, shares)
      ), '[]'::jsonb),
      'rows', coalesce((
        select jsonb_agg(row_json order by sort_key collate "C", row_id)
        from (
          select row_page.id as row_id, row_page.data ->> 'sortKey' as sort_key,
                 jsonb_build_object(
                   'id', row_page.id,
                   'title', coalesce(row_page.data ->> 'title', ''),
                   'updatedAt', row_page.data -> 'updatedAt',
                   'values', coalesce((
                     select jsonb_agg(jsonb_build_object(
                              'property', v.data -> 'property', 'text', v.data -> 'text', 'number', v.data -> 'number',
                              'date', v.data -> 'date', 'dateEnd', v.data -> 'dateEnd', 'bool', v.data -> 'bool',
                              'options', v.data -> 'options', 'related', v.data -> 'related', 'url', v.data -> 'url'))
                     from public.sync_records v
                     where v.kind = 'value' and v.data ->> 'row' = row_page.id::text and public.mcp_readable(v, owner, shares)
                   ), '[]'::jsonb)
                 ) as row_json
          from public.sync_records row_page
          where row_page.kind = 'page' and row_page.data ->> 'rowOf' = p_id::text
            and public.mcp_readable(row_page, owner, shares)
          limit 500
        ) rows
      ), '[]'::jsonb)
    );
  end if;
  return result;
end;
$$;

create function public.tasks_open_as(p_owner uuid, p_limit integer default 100)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  owner uuid := p_owner;
  shares uuid[] := public.mcp_shares(owner);
begin
  return coalesce((
    select jsonb_agg(t.item order by t.edited desc nulls last)
    from (
      select jsonb_build_object(
               'id', b.id,
               'text', coalesce(b.data ->> 'text', ''),
               'payload', b.data -> 'payload',
               'page', p.id,
               'pageTitle', coalesce(p.data ->> 'title', '')
             ) as item,
             (b.data ->> 'updatedAt')::double precision as edited
      from public.sync_records b
      join public.sync_records p on p.kind = 'page' and p.id = (b.data ->> 'page')::uuid
                                    and public.mcp_readable(p, owner, shares)
      where b.kind = 'block' and b.data ->> 'type' = 'todo' and public.mcp_readable(b, owner, shares)
        and not coalesce((b.data ->> 'checked')::boolean, false)
        and coalesce(b.data ->> 'text', '') <> ''
      order by edited desc nulls last
      limit least(greatest(coalesce(p_limit, 100), 1), 300)
    ) t
  ), '[]'::jsonb);
end;
$$;

create function public.page_create_as(p_owner uuid, p_title text, p_blocks jsonb, p_parent uuid default null)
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
    perform public.mcp_put_blocks(page, p_blocks);
  end if;
  perform public.mcp_notify(target_user, target_share);
  return jsonb_build_object('id', made, 'title', title, 'shared', target_share is not null);
end;
$$;

create function public.page_append_as(p_owner uuid, p_page uuid, p_blocks jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  owner uuid := p_owner;
  target public.sync_records := public.mcp_target_page(owner, p_page);
  ids jsonb;
begin
  perform pg_advisory_xact_lock(hashtextextended(target.user_id::text, 0));
  ids := public.mcp_put_blocks(target, p_blocks);
  perform public.mcp_notify(target.user_id, target.share_id);
  return jsonb_build_object('page', target.id, 'title', coalesce(target.data ->> 'title', ''), 'blocks', ids);
end;
$$;

create function public.task_set_as(p_owner uuid, p_task uuid, p_done boolean default true)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  owner uuid := p_owner;
  shares uuid[] := public.mcp_shares(owner);
  task public.sync_records;
  page public.sync_records;
  extras jsonb;
begin
  select * into task from public.sync_records b
  where b.kind = 'block' and b.id = p_task and b.data ->> 'type' = 'todo' and public.mcp_readable(b, owner, shares) limit 1;
  if task.id is null then
    raise exception 'There''s no to-do with that id. Use one from open_tasks.' using errcode = 'P0002';
  end if;
  select * into page from public.sync_records r
  where r.kind = 'page' and r.id = (task.data ->> 'page')::uuid and public.mcp_readable(r, owner, shares) limit 1;
  if page.id is null then
    raise exception 'That to-do''s page is in the trash.' using errcode = 'P0002';
  end if;
  if not public.mcp_writable(task, owner) then
    raise exception 'This page is shared with you to view only.' using errcode = '42501';
  end if;
  begin
    extras := convert_from(decode(nullif(task.data ->> 'payload', ''), 'base64'), 'UTF8')::jsonb;
  exception when others then
    extras := null;
  end;
  if p_done and extras ? 'repeat' then
    raise exception 'This to-do repeats. Check it off in Jotfolk, which moves it to its next day.' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(task.user_id::text, 0));
  update public.sync_records
  set data = data || jsonb_build_object('checked', coalesce(p_done, true), 'updatedAt', extract(epoch from now())),
      modified_at = now(), device_id = 'mcp', seq = nextval('public.sync_seq'), server_updated_at = now()
  where user_id = task.user_id and kind = 'block' and id = task.id;
  perform public.mcp_notify(task.user_id, task.share_id);
  return jsonb_build_object('id', task.id, 'text', coalesce(task.data ->> 'text', ''), 'done', coalesce(p_done, true),
                            'page', page.id, 'pageTitle', coalesce(page.data ->> 'title', ''));
end;
$$;

-- The links' functions: check the link (and, to write, that it may and isn't going too fast),
-- then do the same as the owner's.
create or replace function public.mcp_search(p_key text, p_query text, p_limit integer default 20)
returns jsonb language sql security definer set search_path = ''
as $$ select public.page_search_as(public.mcp_owner(p_key), p_query, p_limit) $$;

create or replace function public.mcp_recent(p_key text, p_limit integer default 20, p_rows boolean default false)
returns jsonb language sql security definer set search_path = ''
as $$ select public.page_recent_as(public.mcp_owner(p_key), p_limit, p_rows) $$;

create or replace function public.mcp_page(p_key text, p_id uuid)
returns jsonb language sql security definer set search_path = ''
as $$ select public.page_read_as(public.mcp_owner(p_key), p_id) $$;

create or replace function public.mcp_tasks(p_key text, p_limit integer default 100)
returns jsonb language sql security definer set search_path = ''
as $$ select public.tasks_open_as(public.mcp_owner(p_key), p_limit) $$;

create or replace function public.mcp_create_page(p_key text, p_title text, p_blocks jsonb, p_parent uuid default null)
returns jsonb language sql security definer set search_path = ''
as $$ select public.page_create_as(public.mcp_writer(p_key), p_title, p_blocks, p_parent) $$;

create or replace function public.mcp_append(p_key text, p_page uuid, p_blocks jsonb)
returns jsonb language sql security definer set search_path = ''
as $$ select public.page_append_as(public.mcp_writer(p_key), p_page, p_blocks) $$;

create or replace function public.mcp_set_task(p_key text, p_task uuid, p_done boolean default true)
returns jsonb language sql security definer set search_path = ''
as $$ select public.task_set_as(public.mcp_writer(p_key), p_task, p_done) $$;

-- A page's search text and edit time brought up to date, and a new seq so devices fetch it.
create function public.page_refresh_as(p_user uuid, p_page uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  text_now text;
begin
  select coalesce(string_agg(r.data ->> 'text', E'\n' order by r.data ->> 'sortKey' collate "C", r.id), '')
  into text_now
  from public.sync_records r
  where r.kind = 'block' and r.data ->> 'page' = p_page::text and not r.deleted
    and coalesce(r.data ->> 'text', '') <> '';
  update public.sync_records
  set data = data || jsonb_build_object('text', text_now, 'updatedAt', extract(epoch from now())),
      modified_at = now(), device_id = 'agent', seq = nextval('public.sync_seq'), server_updated_at = now()
  where user_id = p_user and kind = 'page' and id = p_page;
end;
$$;

-- Writes a page's words anew: its text blocks go (pictures, files, drawings and links to
-- other pages stay) and the new ones follow. Answers which blocks went and which came, so
-- it can be undone.
create function public.page_replace_as(p_owner uuid, p_page uuid, p_blocks jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  written constant text[] := array['paragraph', 'heading1', 'heading2', 'heading3', 'bulleted', 'numbered', 'todo',
                                   'toggle', 'quote', 'callout', 'code', 'divider', 'table', 'equation'];
  target public.sync_records := public.mcp_target_page(p_owner, p_page);
  removed jsonb;
  added jsonb;
begin
  perform pg_advisory_xact_lock(hashtextextended(target.user_id::text, 0));
  with gone as (
    update public.sync_records r
    set deleted = true, modified_at = now(), device_id = 'agent', seq = nextval('public.sync_seq'), server_updated_at = now()
    where r.user_id = target.user_id and r.kind = 'block' and r.data ->> 'page' = p_page::text and not r.deleted
      and r.data ->> 'type' = any(written)
    returning r.id
  )
  select coalesce(jsonb_agg(to_jsonb(id)), '[]'::jsonb) into removed from gone;
  added := public.mcp_put_blocks(target, p_blocks);
  perform public.mcp_notify(target.user_id, target.share_id);
  return jsonb_build_object('page', target.id, 'user', target.user_id, 'title', coalesce(target.data ->> 'title', ''),
                            'removed', removed, 'added', added);
end;
$$;

-- Gives a page another title. Answers the one before.
create function public.page_rename_as(p_owner uuid, p_page uuid, p_title text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  target public.sync_records := public.mcp_target_page(p_owner, p_page);
  title text := left(trim(coalesce(p_title, '')), 200);
begin
  if title = '' then
    raise exception 'Give the page a title.' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(target.user_id::text, 0));
  update public.sync_records
  set data = data || jsonb_build_object('title', title, 'updatedAt', extract(epoch from now())),
      modified_at = now(), device_id = 'agent', seq = nextval('public.sync_seq'), server_updated_at = now()
  where user_id = target.user_id and kind = 'page' and id = target.id;
  perform public.mcp_notify(target.user_id, target.share_id);
  return jsonb_build_object('page', target.id, 'user', target.user_id, 'before', coalesce(target.data ->> 'title', ''), 'title', title);
end;
$$;

-- Whether a page is `p_root` or lies under it.
create function public.page_is_under(p_page uuid, p_root uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  with recursive up(id, depth) as (
    select p_page, 0
    union all
    select (r.data ->> 'parent')::uuid, up.depth + 1
    from up join public.sync_records r on r.kind = 'page' and r.id = up.id and not r.deleted
    where r.data ->> 'parent' is not null and up.depth < 30
  )
  select exists (select 1 from up where id = p_root)
$$;

-- MARK: - Agents

create table public.agents (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users (id) on delete cascade,
  name text not null check (char_length(name) between 1 and 80),
  -- A Glyphfolk icon's name, as pages use.
  icon text check (icon is null or char_length(icon) <= 80),
  instructions text not null check (char_length(instructions) between 1 and 8000),
  -- Null: only when asked. Else {"every": "hour" | "day" | "week", "at": "HH:MM",
  -- "days": [1-7, Monday first], "tz": "Europe/Madrid"}.
  schedule jsonb,
  next_run_at timestamptz,
  can_write boolean not null default true,
  -- Where it may write: under this page only (it may still read everything), or anywhere.
  write_root uuid,
  web boolean not null default true,
  enabled boolean not null default true,
  -- The person's time zone, for the agent's sense of today (an IANA name).
  time_zone text not null default 'UTC' check (char_length(time_zone) <= 64),
  -- What it learned to keep between runs, in its own words: a few short notes.
  memory jsonb not null default '[]'::jsonb check (jsonb_typeof(memory) = 'array'),
  last_run_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index agents_owner on public.agents (owner_id, created_at);
create index agents_due on public.agents (next_run_at) where enabled and next_run_at is not null;

create table public.agent_runs (
  id uuid primary key default gen_random_uuid(),
  agent_id uuid not null references public.agents (id) on delete cascade,
  owner_id uuid not null references auth.users (id) on delete cascade,
  trigger text not null check (trigger in ('manual', 'schedule', 'chat')),
  -- What was asked of this run besides the agent's task, if anything.
  request text not null default '' check (char_length(request) <= 4000),
  status text not null default 'queued' check (status in ('queued', 'running', 'waiting', 'done', 'failed', 'stopped')),
  -- Where the work got to, for the function: the last response, what it waits for.
  state jsonb not null default '{}'::jsonb,
  steps integer not null default 0,
  input_tokens bigint not null default 0,
  output_tokens bigint not null default 0,
  summary text,
  error text,
  lease_until timestamptz,
  created_at timestamptz not null default now(),
  started_at timestamptz,
  finished_at timestamptz,
  updated_at timestamptz not null default now()
);
create index agent_runs_agent on public.agent_runs (agent_id, created_at desc);
create index agent_runs_active on public.agent_runs (created_at) where status in ('queued', 'running');

-- What a run did, step by step, for the person to follow. The app words each kind and tool.
create table public.agent_steps (
  id bigint generated always as identity primary key,
  run_id uuid not null references public.agent_runs (id) on delete cascade,
  owner_id uuid not null references auth.users (id) on delete cascade,
  kind text not null check (kind in ('thinking', 'tool', 'message', 'question', 'answer', 'error', 'done', 'undone')),
  tool text,
  -- What the step was about: a page's title, a search, a short result.
  subject text,
  detail text,
  failed boolean not null default false,
  created_at timestamptz not null default now()
);
create index agent_steps_run on public.agent_steps (run_id, id);

-- Every change a run made, with what it replaced, to undo the run.
create table public.agent_changes (
  id bigint generated always as identity primary key,
  run_id uuid not null references public.agent_runs (id) on delete cascade,
  owner_id uuid not null references auth.users (id) on delete cascade,
  kind text not null check (kind in ('created_page', 'added_blocks', 'replaced_blocks', 'renamed_page', 'set_task')),
  -- Whose records they are (the share's owner, on a shared page).
  record_user uuid not null,
  page uuid not null,
  data jsonb not null default '{}'::jsonb,
  undone boolean not null default false,
  created_at timestamptz not null default now()
);
create index agent_changes_run on public.agent_changes (run_id, id);

alter table public.agents enable row level security;
alter table public.agent_runs enable row level security;
alter table public.agent_steps enable row level security;
alter table public.agent_changes enable row level security;

create policy "People read their own agents" on public.agents for select to authenticated
  using (owner_id = (select auth.uid()));
create policy "People read their agents' runs" on public.agent_runs for select to authenticated
  using (owner_id = (select auth.uid()));
create policy "People read their agents' steps" on public.agent_steps for select to authenticated
  using (owner_id = (select auth.uid()));
create policy "People read their agents' changes" on public.agent_changes for select to authenticated
  using (owner_id = (select auth.uid()));

revoke all on public.agents, public.agent_runs, public.agent_steps, public.agent_changes from anon, authenticated;
grant select on public.agents, public.agent_steps, public.agent_changes to authenticated;
-- The run's working state is the function's, not the app's.
grant select (id, agent_id, owner_id, trigger, request, status, steps, input_tokens, output_tokens, summary, error,
              created_at, started_at, finished_at, updated_at) on public.agent_runs to authenticated;

-- To pause every agent, add the row ('agents', false) to public.server_switches (when that
-- table exists): runs then wait. No row, or no table: agents work.

-- When an agent works next after `p_after`, by its schedule; null when only by hand.
create function public.agent_next_run(p_schedule jsonb, p_after timestamptz)
returns timestamptz
language plpgsql
stable
set search_path = ''
as $$
declare
  every text := p_schedule ->> 'every';
  tz text := coalesce(nullif(p_schedule ->> 'tz', ''), 'UTC');
  at_time time;
  days integer[];
  local_day date;
  candidate timestamptz;
begin
  if p_schedule is null or every is null then
    return null;
  end if;
  if every = 'hour' then
    return date_trunc('hour', p_after) + interval '1 hour';
  end if;
  begin
    perform now() at time zone tz;
  exception when others then
    tz := 'UTC';
  end;
  at_time := coalesce(nullif(p_schedule ->> 'at', '')::time, time '09:00');
  days := array(select jsonb_array_elements_text(coalesce(p_schedule -> 'days', '[]'::jsonb))::integer);
  local_day := (p_after at time zone tz)::date;
  for d in 0..8 loop
    candidate := ((local_day + d) + at_time) at time zone tz;
    if candidate > p_after
       and (every = 'day' or cardinality(days) = 0 or extract(isodow from local_day + d)::integer = any(days)) then
      return candidate;
    end if;
  end loop;
  return null;
end;
$$;

-- Wakes the agents function, when there is work and agents are on.
create function public.agents_wake()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  target text;
  secret text;
  on_ boolean;
begin
  -- Read by name: the switches table may not exist on every project.
  if to_regclass('public.server_switches') is not null then
    execute 'select coalesce((select s.enabled from public.server_switches s where s.key = ''agents''), true)' into on_;
    if not on_ then
      return;
    end if;
  end if;
  if not exists (select 1 from public.agent_runs r where r.status in ('queued', 'running'))
     and not exists (select 1 from public.agents a where a.enabled and a.next_run_at <= now()) then
    return;
  end if;
  select decrypted_secret into target from vault.decrypted_secrets where name = 'agents_url';
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'agents_tick_secret';
  if target is null or secret is null then
    return;
  end if;
  perform net.http_post(
    url := target,
    body := '{}'::jsonb,
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-agents-tick', secret),
    timeout_milliseconds := 5000
  );
end;
$$;

-- The secret the function checks wakes against. Only the server reads it.
create function public.agents_tick_secret()
returns text
language sql
security definer
set search_path = ''
as $$ select decrypted_secret from vault.decrypted_secrets where name = 'agents_tick_secret' $$;

-- An agent as the app shows it.
create function public.agent_json(a public.agents)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'id', a.id, 'name', a.name, 'icon', a.icon, 'instructions', a.instructions, 'schedule', a.schedule,
    'next_run_at', a.next_run_at, 'can_write', a.can_write, 'write_root', a.write_root, 'web', a.web,
    'enabled', a.enabled, 'time_zone', a.time_zone, 'memory', a.memory, 'last_run_at', a.last_run_at, 'created_at', a.created_at
  )
$$;

-- Makes an agent (no id) or changes one of the caller's. Answers it.
create function public.agent_save(
  p_id uuid, p_name text, p_instructions text, p_icon text default null, p_schedule jsonb default null,
  p_can_write boolean default true, p_write_root uuid default null, p_web boolean default true, p_enabled boolean default true,
  p_time_zone text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  v_name text := left(trim(coalesce(p_name, '')), 80);
  v_task text := trim(coalesce(p_instructions, ''));
  v_schedule jsonb := case when p_schedule is null or p_schedule = 'null'::jsonb then null else p_schedule end;
  v_zone text := coalesce(nullif(trim(coalesce(p_time_zone, '')), ''), 'UTC');
  saved public.agents;
begin
  begin
    perform now() at time zone v_zone;
  exception when others then
    v_zone := 'UTC';
  end;
  if v_schedule is not null and not v_schedule ? 'tz' then
    v_schedule := v_schedule || jsonb_build_object('tz', v_zone);
  end if;
  if uid is null then
    raise exception 'Sign in to make agents.' using errcode = '42501';
  end if;
  if v_name = '' then
    raise exception 'Give the agent a name.' using errcode = '22023';
  end if;
  if v_task = '' or char_length(v_task) > 8000 then
    raise exception 'Say what the agent does, in up to 8000 characters.' using errcode = '22023';
  end if;
  if v_schedule is not null then
    if jsonb_typeof(v_schedule) <> 'object' or not (v_schedule ->> 'every' = any(array['hour', 'day', 'week'])) then
      raise exception 'A schedule is every hour, every day or on some days of the week.' using errcode = '22023';
    end if;
    if v_schedule ? 'at' and not (v_schedule ->> 'at' ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$') then
      raise exception 'Give the time as HH:MM.' using errcode = '22023';
    end if;
    if v_schedule ->> 'every' = 'week' and (jsonb_typeof(v_schedule -> 'days') <> 'array'
        or jsonb_array_length(v_schedule -> 'days') = 0
        or exists (select 1 from jsonb_array_elements_text(v_schedule -> 'days') d where d !~ '^[1-7]$')) then
      raise exception 'Give the days of the week as numbers, 1 for Monday to 7 for Sunday.' using errcode = '22023';
    end if;
  end if;
  if p_write_root is not null and not exists (
    select 1 from public.sync_records r
    where r.kind = 'page' and r.id = p_write_root and not r.deleted and public.mcp_writable(r, uid)
  ) then
    raise exception 'The agent can only work in a project you can edit.' using errcode = '42501';
  end if;

  if p_id is null then
    if (select count(*) from public.agents a where a.owner_id = uid) >= 30 then
      raise exception 'You have 30 agents, the most there can be. Remove one to make another.' using errcode = '54000';
    end if;
    insert into public.agents (owner_id, name, icon, instructions, schedule, next_run_at, can_write, write_root, web, enabled, time_zone)
    values (uid, v_name, nullif(trim(coalesce(p_icon, '')), ''), v_task, v_schedule, public.agent_next_run(v_schedule, now()),
            coalesce(p_can_write, true), p_write_root, coalesce(p_web, true), coalesce(p_enabled, true), v_zone)
    returning * into saved;
  else
    update public.agents a
    set name = v_name, icon = nullif(trim(coalesce(p_icon, '')), ''), instructions = v_task,
        schedule = v_schedule, next_run_at = public.agent_next_run(v_schedule, now()),
        can_write = coalesce(p_can_write, true), write_root = p_write_root, web = coalesce(p_web, true),
        enabled = coalesce(p_enabled, true), time_zone = v_zone, updated_at = now()
    where a.id = p_id and a.owner_id = uid
    returning * into saved;
    if saved.id is null then
      raise exception 'There''s no such agent.' using errcode = 'P0002';
    end if;
  end if;
  return public.agent_json(saved);
end;
$$;

create function public.agent_delete(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.agents a where a.id = p_id and a.owner_id = auth.uid();
end;
$$;

-- Sets an agent to work now, with something more to do this time if given. Answers the run.
create function public.agent_run(p_agent uuid, p_request text default '', p_trigger text default 'manual')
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
  values (agent.id, uid, case when p_trigger = 'chat' then 'chat' else 'manual' end, left(coalesce(p_request, ''), 4000))
  returning * into made;
  perform public.agents_wake();
  return jsonb_build_object('id', made.id, 'agent_id', made.agent_id, 'status', made.status, 'created_at', made.created_at);
end;
$$;

-- Stops a run where it is: what it already changed stays (undo it apart).
create function public.agent_stop(p_run uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.agent_runs r
  set status = 'stopped', finished_at = now(), lease_until = null, updated_at = now()
  where r.id = p_run and r.owner_id = auth.uid() and r.status in ('queued', 'running', 'waiting');
end;
$$;

-- Answers the question a run is waiting on; it goes on at once.
create function public.agent_answer(p_run uuid, p_text text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  answer text := left(trim(coalesce(p_text, '')), 4000);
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
  insert into public.agent_steps (run_id, owner_id, kind, detail) values (p_run, uid, 'answer', answer);
  perform public.agents_wake();
end;
$$;

-- Undoes what a run changed, newest first: the pages it made go to the trash, what it added
-- goes, what it rewrote or renamed comes back, the to-dos it checked open again.
create function public.agent_undo(p_run uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  change public.agent_changes;
  stamp double precision := extract(epoch from now());
  touched jsonb := '{}'::jsonb;
  n integer := 0;
  key text;
begin
  if not exists (select 1 from public.agent_runs r where r.id = p_run and r.owner_id = uid) then
    raise exception 'There''s no such run.' using errcode = 'P0002';
  end if;
  if exists (select 1 from public.agent_runs r where r.id = p_run and r.status in ('queued', 'running', 'waiting')) then
    raise exception 'Stop the run before undoing it.' using errcode = '55006';
  end if;
  for change in
    select * from public.agent_changes c where c.run_id = p_run and not c.undone order by c.id desc
  loop
    perform pg_advisory_xact_lock(hashtextextended(change.record_user::text, 0));
    case change.kind
      when 'created_page' then
        update public.sync_records
        set data = data || jsonb_build_object('trashedAt', stamp, 'updatedAt', stamp),
            modified_at = now(), device_id = 'agent', seq = nextval('public.sync_seq'), server_updated_at = now()
        where user_id = change.record_user and kind = 'page' and id = change.page;
      when 'added_blocks' then
        update public.sync_records
        set deleted = true, modified_at = now(), device_id = 'agent', seq = nextval('public.sync_seq'), server_updated_at = now()
        where user_id = change.record_user and kind = 'block'
          and id in (select (jsonb_array_elements_text(change.data -> 'blocks'))::uuid);
      when 'replaced_blocks' then
        update public.sync_records
        set deleted = true, modified_at = now(), device_id = 'agent', seq = nextval('public.sync_seq'), server_updated_at = now()
        where user_id = change.record_user and kind = 'block'
          and id in (select (jsonb_array_elements_text(change.data -> 'added'))::uuid);
        update public.sync_records
        set deleted = false, modified_at = now(), device_id = 'agent', seq = nextval('public.sync_seq'), server_updated_at = now()
        where user_id = change.record_user and kind = 'block'
          and id in (select (jsonb_array_elements_text(change.data -> 'removed'))::uuid);
      when 'renamed_page' then
        update public.sync_records
        set data = data || jsonb_build_object('title', change.data ->> 'before', 'updatedAt', stamp),
            modified_at = now(), device_id = 'agent', seq = nextval('public.sync_seq'), server_updated_at = now()
        where user_id = change.record_user and kind = 'page' and id = change.page;
      when 'set_task' then
        update public.sync_records
        set data = data || jsonb_build_object('checked', coalesce((change.data ->> 'before')::boolean, false), 'updatedAt', stamp),
            modified_at = now(), device_id = 'agent', seq = nextval('public.sync_seq'), server_updated_at = now()
        where user_id = change.record_user and kind = 'block' and id = (change.data ->> 'task')::uuid;
    end case;
    if change.kind in ('added_blocks', 'replaced_blocks', 'set_task') then
      touched := touched || jsonb_build_object(change.page::text, change.record_user);
    end if;
    update public.agent_changes set undone = true where id = change.id;
    n := n + 1;
  end loop;

  for key in select jsonb_object_keys(touched) loop
    perform public.page_refresh_as((touched ->> key)::uuid, key::uuid);
  end loop;
  for key in select distinct c.record_user::text from public.agent_changes c where c.run_id = p_run loop
    perform public.mcp_notify(key::uuid, null);
  end loop;
  for key in
    select distinct r.share_id::text from public.agent_changes c
    join public.sync_records r on r.kind = 'page' and r.id = c.page and r.user_id = c.record_user
    where c.run_id = p_run and r.share_id is not null
  loop
    perform public.mcp_notify(uid, key::uuid);
  end loop;
  if n > 0 then
    insert into public.agent_steps (run_id, owner_id, kind, subject) values (p_run, uid, 'undone', n::text);
  end if;
  return n;
end;
$$;

-- For the function: makes runs for the agents whose time came, and sets their next time.
create function public.agents_enqueue_due()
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
    if not exists (select 1 from public.agent_runs r where r.agent_id = agent.id and r.status in ('queued', 'running', 'waiting')) then
      insert into public.agent_runs (agent_id, owner_id, trigger) values (agent.id, agent.owner_id, 'schedule');
      made := made + 1;
    end if;
    update public.agents set next_run_at = public.agent_next_run(agent.schedule, now()) where id = agent.id;
  end loop;
  return made;
end;
$$;

-- For the function: takes runs to carry forward for `p_seconds`, oldest first, which no other
-- wake holds.
create function public.agents_lease(p_limit integer, p_seconds integer)
returns setof public.agent_runs
language sql
security definer
set search_path = ''
as $$
  with picked as (
    select r.id from public.agent_runs r
    where r.status in ('queued', 'running') and (r.lease_until is null or r.lease_until < now())
    order by r.created_at
    limit least(greatest(coalesce(p_limit, 4), 1), 10)
    for update skip locked
  )
  update public.agent_runs r
  set lease_until = now() + make_interval(secs => p_seconds), status = 'running',
      started_at = coalesce(r.started_at, now()), updated_at = now()
  from picked where r.id = picked.id
  returning r.*
$$;

-- The function's own: who calls what.
revoke execute on function public.page_search_as(uuid, text, integer) from public, anon, authenticated;
revoke execute on function public.page_recent_as(uuid, integer, boolean) from public, anon, authenticated;
revoke execute on function public.page_read_as(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.tasks_open_as(uuid, integer) from public, anon, authenticated;
revoke execute on function public.page_create_as(uuid, text, jsonb, uuid) from public, anon, authenticated;
revoke execute on function public.page_append_as(uuid, uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.task_set_as(uuid, uuid, boolean) from public, anon, authenticated;
revoke execute on function public.page_refresh_as(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.page_replace_as(uuid, uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.page_rename_as(uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.page_is_under(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.agents_wake() from public, anon, authenticated;
revoke execute on function public.agents_tick_secret() from public, anon, authenticated;
revoke execute on function public.agent_json(public.agents) from public, anon, authenticated;
revoke execute on function public.agents_enqueue_due() from public, anon, authenticated;
revoke execute on function public.agents_lease(integer, integer) from public, anon, authenticated;
grant execute on function public.page_search_as(uuid, text, integer), public.page_recent_as(uuid, integer, boolean),
  public.page_read_as(uuid, uuid), public.tasks_open_as(uuid, integer), public.page_create_as(uuid, text, jsonb, uuid),
  public.page_append_as(uuid, uuid, jsonb), public.task_set_as(uuid, uuid, boolean), public.page_replace_as(uuid, uuid, jsonb),
  public.page_rename_as(uuid, uuid, text), public.page_is_under(uuid, uuid), public.agents_tick_secret(),
  public.agents_enqueue_due(), public.agents_lease(integer, integer) to service_role;

revoke execute on function public.agent_next_run(jsonb, timestamptz) from public, anon;
revoke execute on function public.agent_save(uuid, text, text, text, jsonb, boolean, uuid, boolean, boolean, text) from public, anon;
revoke execute on function public.agent_delete(uuid) from public, anon;
revoke execute on function public.agent_run(uuid, text, text) from public, anon;
revoke execute on function public.agent_stop(uuid) from public, anon;
revoke execute on function public.agent_answer(uuid, text) from public, anon;
revoke execute on function public.agent_undo(uuid) from public, anon;
grant execute on function public.agent_next_run(jsonb, timestamptz), public.agent_save(uuid, text, text, text, jsonb, boolean, uuid, boolean, boolean, text),
  public.agent_delete(uuid), public.agent_run(uuid, text, text), public.agent_stop(uuid), public.agent_answer(uuid, text),
  public.agent_undo(uuid) to authenticated;

-- The function's address and the secret its wakes carry, kept in the vault. (A local stack
-- points agents_url at its own function in the dashboard.)
do $$
begin
  if not exists (select 1 from vault.secrets where name = 'agents_tick_secret') then
    perform vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'agents_tick_secret', 'Wakes the agents function.');
  end if;
  if not exists (select 1 from vault.secrets where name = 'agents_url') then
    perform vault.create_secret('https://xpwcibtudsdzpactqxzl.supabase.co/functions/v1/agents', 'agents_url', 'Where the agents function lives.');
  end if;
end;
$$;

-- Every minute, if there is work: runs whose time came, runs under way.
select cron.schedule('agents-tick', '* * * * *', 'select public.agents_wake()');
