-- More of what the chat can do, for agents too: move a page to the trash, move it under
-- another page, change a to-do's words or due day, and see a project's pages as a tree.
-- Like the first tools, they act as the person, only the server calls them, and each change
-- is noted with what it replaced so a run can still be undone.

alter table public.agent_changes drop constraint if exists agent_changes_kind_check;
alter table public.agent_changes add constraint agent_changes_kind_check
  check (kind in ('created_page', 'added_blocks', 'replaced_blocks', 'renamed_page', 'set_task',
                  'trashed_page', 'moved_page', 'edited_task'));

-- A page the person may change, databases included (unlike mcp_target_page, which is for
-- writing blocks).
create function public.agent_target_page(p_owner uuid, p_id uuid)
returns public.sync_records
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  shares uuid[] := public.mcp_shares(p_owner);
  target public.sync_records;
begin
  select * into target from public.sync_records r
  where r.kind = 'page' and r.id = p_id and public.mcp_readable(r, p_owner, shares) limit 1;
  if target.id is null then
    raise exception 'There''s no page with that id, or it was moved to the trash.' using errcode = 'P0002';
  end if;
  if not public.mcp_writable(target, p_owner) then
    raise exception 'This page is shared with you to view only.' using errcode = '42501';
  end if;
  return target;
end;
$$;

-- Moves a page (and so what's under it) to the trash. Answers what it was, for undo.
create function public.page_trash_as(p_owner uuid, p_page uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  target public.sync_records := public.agent_target_page(p_owner, p_page);
  stamp double precision := extract(epoch from now());
begin
  perform pg_advisory_xact_lock(hashtextextended(target.user_id::text, 0));
  update public.sync_records
  set data = data || jsonb_build_object('trashedAt', stamp, 'updatedAt', stamp),
      modified_at = now(), device_id = 'agent', seq = nextval('public.sync_seq'), server_updated_at = now()
  where user_id = target.user_id and kind = 'page' and id = target.id;
  perform public.mcp_notify(target.user_id, target.share_id);
  return jsonb_build_object('page', target.id, 'user', target.user_id, 'title', coalesce(target.data ->> 'title', ''));
end;
$$;

-- Puts a page under another (or at the top level with no parent). Refuses to put a page
-- under itself or one of its own subpages, or across people's records. Answers the parent
-- before, for undo.
create function public.page_move_as(p_owner uuid, p_page uuid, p_parent uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  target public.sync_records := public.agent_target_page(p_owner, p_page);
  parent public.sync_records;
begin
  if coalesce(target.data ->> 'rowOf', '') <> '' then
    raise exception 'That page is a row of a database: it stays in its database.' using errcode = '22023';
  end if;
  if p_parent is not null then
    parent := public.agent_target_page(p_owner, p_parent);
    if parent.user_id <> target.user_id then
      raise exception 'A page can''t move between your pages and a shared project.' using errcode = '22023';
    end if;
    if public.page_is_under(p_parent, p_page) then
      raise exception 'A page can''t go under itself or one of its own subpages.' using errcode = '22023';
    end if;
  elsif target.share_id is not null then
    raise exception 'A page of a shared project stays inside it. Give a page of the project to move it under.' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(target.user_id::text, 0));
  update public.sync_records
  set data = data || jsonb_build_object('parent', p_parent, 'updatedAt', extract(epoch from now())),
      modified_at = now(), device_id = 'agent', seq = nextval('public.sync_seq'), server_updated_at = now()
  where user_id = target.user_id and kind = 'page' and id = target.id;
  perform public.mcp_notify(target.user_id, target.share_id);
  return jsonb_build_object('page', target.id, 'user', target.user_id, 'title', coalesce(target.data ->> 'title', ''),
                            'before', target.data -> 'parent',
                            'parentTitle', coalesce(parent.data ->> 'title', ''));
end;
$$;

-- Changes a to-do's words, its due day, or both (an empty due day takes it away). Answers
-- what it was, for undo.
create function public.task_update_as(p_owner uuid, p_task uuid, p_text text default null, p_due text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  shares uuid[] := public.mcp_shares(p_owner);
  task public.sync_records;
  extras jsonb;
  words text := nullif(left(trim(coalesce(p_text, '')), 2000), '');
  payload text;
begin
  select * into task from public.sync_records b
  where b.kind = 'block' and b.id = p_task and b.data ->> 'type' = 'todo' and public.mcp_readable(b, p_owner, shares) limit 1;
  if task.id is null then
    raise exception 'There''s no to-do with that id. Use one from open_tasks.' using errcode = 'P0002';
  end if;
  if not public.mcp_writable(task, p_owner) then
    raise exception 'This page is shared with you to view only.' using errcode = '42501';
  end if;
  if words is null and p_due is null then
    raise exception 'Give the new words, the due day, or both.' using errcode = '22023';
  end if;
  begin
    extras := convert_from(decode(nullif(task.data ->> 'payload', ''), 'base64'), 'UTF8')::jsonb;
  exception when others then
    extras := null;
  end;
  extras := coalesce(extras, '{}'::jsonb);
  if p_due is not null then
    if p_due = '' then
      extras := extras - 'due';
    else
      extras := extras || jsonb_build_object('due', p_due);
    end if;
  end if;
  payload := case when extras = '{}'::jsonb then '' else replace(encode(convert_to(extras::text, 'UTF8'), 'base64'), E'\n', '') end;

  perform pg_advisory_xact_lock(hashtextextended(task.user_id::text, 0));
  update public.sync_records
  set data = data
        || jsonb_build_object('payload', payload, 'updatedAt', extract(epoch from now()))
        -- New words drop the old formatting, which belonged to the old words.
        || case when words is null then '{}'::jsonb else jsonb_build_object('text', words, 'rich', '') end,
      modified_at = now(), device_id = 'agent', seq = nextval('public.sync_seq'), server_updated_at = now()
  where user_id = task.user_id and kind = 'block' and id = task.id;
  perform public.mcp_notify(task.user_id, task.share_id);
  return jsonb_build_object('id', task.id, 'page', (task.data ->> 'page')::uuid, 'user', task.user_id,
                            'text', coalesce(words, task.data ->> 'text', ''), 'due', extras ->> 'due',
                            'before', jsonb_build_object('text', task.data -> 'text', 'rich', task.data -> 'rich', 'payload', task.data -> 'payload'));
end;
$$;

-- A project's pages as a tree, a few levels deep (or the person's top-level pages, with no
-- root): ids, titles, kinds and how deep each sits.
create function public.page_tree_as(p_owner uuid, p_root uuid default null, p_depth integer default 3)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with recursive shares as (select public.mcp_shares(p_owner) as ids),
  tree(id, title, kind, parent, depth, path) as (
    select r.id, coalesce(r.data ->> 'title', ''), coalesce(r.data ->> 'kind', 'document'), r.data ->> 'parent', 0,
           array[coalesce(r.data ->> 'sortKey', '') || r.id::text]
    from public.sync_records r, shares
    where r.kind = 'page' and public.mcp_readable(r, p_owner, shares.ids)
      and coalesce(r.data ->> 'rowOf', '') = ''
      and (case when p_root is null then coalesce(r.data ->> 'parent', '') = '' and r.user_id = p_owner
                else r.id = p_root end)
    union all
    select c.id, coalesce(c.data ->> 'title', ''), coalesce(c.data ->> 'kind', 'document'), c.data ->> 'parent', t.depth + 1,
           t.path || (coalesce(c.data ->> 'sortKey', '') || c.id::text)
    from tree t
    join public.sync_records c on c.kind = 'page' and c.data ->> 'parent' = t.id::text
    cross join shares
    where public.mcp_readable(c, p_owner, shares.ids) and coalesce(c.data ->> 'rowOf', '') = ''
      and t.depth < least(greatest(coalesce(p_depth, 3), 1), 6)
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'title', title, 'kind', kind, 'parent', parent, 'depth', depth)
                            order by path collate "C"), '[]'::jsonb)
  from (select * from tree order by path collate "C" limit 400) t
$$;

-- Undo learns the new changes: a page put in the trash comes back, a moved page goes back
-- under its parent, an edited to-do gets its words and day back.
create or replace function public.agent_undo(p_run uuid)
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
      when 'trashed_page' then
        update public.sync_records
        set data = data || jsonb_build_object('trashedAt', null, 'updatedAt', stamp),
            modified_at = now(), device_id = 'agent', seq = nextval('public.sync_seq'), server_updated_at = now()
        where user_id = change.record_user and kind = 'page' and id = change.page;
      when 'moved_page' then
        update public.sync_records
        set data = data || jsonb_build_object('parent', change.data -> 'before', 'updatedAt', stamp),
            modified_at = now(), device_id = 'agent', seq = nextval('public.sync_seq'), server_updated_at = now()
        where user_id = change.record_user and kind = 'page' and id = change.page;
      when 'edited_task' then
        update public.sync_records
        set data = data || jsonb_strip_nulls(jsonb_build_object(
                     'text', change.data -> 'before' -> 'text',
                     'rich', change.data -> 'before' -> 'rich',
                     'payload', change.data -> 'before' -> 'payload'))
                   || jsonb_build_object('updatedAt', stamp),
            modified_at = now(), device_id = 'agent', seq = nextval('public.sync_seq'), server_updated_at = now()
        where user_id = change.record_user and kind = 'block' and id = (change.data ->> 'task')::uuid;
    end case;
    if change.kind in ('added_blocks', 'replaced_blocks', 'set_task', 'edited_task') then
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

revoke execute on function public.agent_target_page(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.page_trash_as(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.page_move_as(uuid, uuid, uuid) from public, anon, authenticated;
revoke execute on function public.task_update_as(uuid, uuid, text, text) from public, anon, authenticated;
revoke execute on function public.page_tree_as(uuid, uuid, integer) from public, anon, authenticated;
grant execute on function public.page_trash_as(uuid, uuid), public.page_move_as(uuid, uuid, uuid),
  public.task_update_as(uuid, uuid, text, text), public.page_tree_as(uuid, uuid, integer) to service_role;
