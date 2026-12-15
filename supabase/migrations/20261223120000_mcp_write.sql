-- Jotfolk as an MCP server, the writing side: an AI app with a link that may edit can make a
-- page, add to the end of one, add a to-do and check one off. Nothing here deletes, moves or
-- rewrites what is already there.
--
-- A link only reads unless the person made it to edit (Account → Connect AI). On a shared page
-- it writes only where its owner is an editor or an admin, as in the app. Writes go into
-- sync_records like a device's push (new seq, the share kept) and the live channels are told,
-- so the person's devices show the change at once. See web/src/mcp.js for the Markdown each
-- write is made from.

alter table public.mcp_keys
  add column can_write boolean not null default false,
  -- Writes in the current minute, to keep a runaway app from filling the account.
  add column write_minute timestamptz,
  add column write_count integer not null default 0;

grant select (can_write) on public.mcp_keys to authenticated;

-- Making a link now says whether it may edit; it only reads unless asked.
drop function public.mcp_key_create(text);

create function public.mcp_key_create(p_name text, p_write boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  secret text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  label text := left(trim(coalesce(p_name, '')), 60);
  made uuid;
begin
  if uid is null then
    raise exception 'Sign in to connect an AI app.' using errcode = '42501';
  end if;
  if label = '' then
    raise exception 'Give the link a name.' using errcode = '22023';
  end if;
  if (select count(*) from public.mcp_keys k where k.user_id = uid) >= 10 then
    raise exception 'You have 10 links already. Remove one first.' using errcode = '53400';
  end if;
  insert into public.mcp_keys (user_id, name, key_hash, hint, can_write)
  values (uid, label, encode(sha256(convert_to(secret, 'UTF8')), 'hex'), left(secret, 4), coalesce(p_write, false))
  returning id into made;
  return jsonb_build_object('id', made, 'key', secret);
end;
$$;

revoke execute on function public.mcp_key_create(text, boolean) from public, anon;
grant execute on function public.mcp_key_create(text, boolean) to authenticated;

-- What a link may do, for the tools an app is offered.
create function public.mcp_key_info(p_key text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  owner uuid := public.mcp_owner(p_key);
begin
  return jsonb_build_object('can_write', (
    select k.can_write from public.mcp_keys k
    where k.key_hash = encode(sha256(convert_to(p_key, 'UTF8')), 'hex')
  ));
end;
$$;

-- The owner of a link that may edit, or an error. Counts the write against the minute's limit.
create function public.mcp_writer(p_key text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  owner uuid := public.mcp_owner(p_key);
  link public.mcp_keys;
begin
  select * into link from public.mcp_keys k
  where k.key_hash = encode(sha256(convert_to(p_key, 'UTF8')), 'hex')
  for update;
  if not link.can_write then
    raise exception 'This link can only read. To let this app edit, make a link that can edit in Jotfolk → Account → Connect AI.'
      using errcode = '42501';
  end if;
  if link.write_minute is null or link.write_minute < now() - interval '1 minute' then
    update public.mcp_keys set write_minute = now(), write_count = 1 where id = link.id;
  elsif link.write_count >= 30 then
    raise exception 'Too many changes in a minute. Wait a moment and try again.' using errcode = '53400';
  else
    update public.mcp_keys set write_count = write_count + 1 where id = link.id;
  end if;
  return owner;
end;
$$;

-- Whether the owner may change a record: their own, or one of a share they edit or run.
create function public.mcp_writable(r public.sync_records, p_owner uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select r.user_id = p_owner
    or (r.share_id is not null and exists (
      select 1 from public.share_members m
      where m.share_id = r.share_id and m.user_id = p_owner and m.role in ('editor', 'admin')
    ))
$$;

-- A sort key after `p_key`, as the app's FractionalIndex.key(after:) makes them (base 62,
-- ASCII order), so what is added lands at the end.
create function public.mcp_key_after(p_key text)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  digits constant text := '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz';
  rest text := coalesce(p_key, '');
  prefix text := '';
  d integer;
begin
  loop
    d := case when rest = '' then 0 else greatest(strpos(digits, left(rest, 1)) - 1, 0) end;
    if 62 - d > 1 then
      return prefix || substr(digits, round((d + 62) / 2.0)::integer + 1, 1);
    end if;
    prefix := prefix || 'z';
    rest := substr(rest, 2);
  end loop;
end;
$$;

-- Puts blocks at the end of a page and brings the page's search text and edit time up to
-- date. The caller has checked the page may be written and holds the owner's lock.
-- Each block: {type, text, rich, indent, checked, payload}; rich and payload in base64.
create function public.mcp_put_blocks(p_page public.sync_records, p_blocks jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  allowed constant text[] := array['paragraph', 'heading1', 'heading2', 'heading3', 'bulleted', 'numbered', 'todo',
                                   'toggle', 'quote', 'callout', 'code', 'divider', 'table'];
  stamp double precision := extract(epoch from now());
  last_key text;
  made uuid;
  ids jsonb := '[]'::jsonb;
  b jsonb;
  text_now text;
begin
  if jsonb_typeof(p_blocks) <> 'array' or jsonb_array_length(p_blocks) = 0 then
    raise exception 'Write something to add.' using errcode = '22023';
  end if;
  if jsonb_array_length(p_blocks) > 300 then
    raise exception 'That''s too much at once: add it in parts.' using errcode = '22023';
  end if;

  select max(r.data ->> 'sortKey' collate "C") into last_key
  from public.sync_records r
  where r.kind = 'block' and r.data ->> 'page' = p_page.id::text and not r.deleted;

  for b in select value from jsonb_array_elements(p_blocks) loop
    if not (b ->> 'type' = any(allowed)) or length(coalesce(b ->> 'text', '')) > 20000 then
      raise exception 'A block isn''t one Jotfolk can add.' using errcode = '22023';
    end if;
    last_key := public.mcp_key_after(last_key);
    made := gen_random_uuid();
    insert into public.sync_records (user_id, kind, id, data, deleted, modified_at, device_id, seq, share_id)
    values (p_page.user_id, 'block', made, jsonb_build_object(
              'type', b ->> 'type',
              'sortKey', last_key,
              'indent', least(greatest(coalesce((b ->> 'indent')::integer, 0), 0), 6),
              'rich', coalesce(b ->> 'rich', ''),
              'text', coalesce(b ->> 'text', ''),
              'checked', coalesce((b ->> 'checked')::boolean, false),
              'collapsed', false,
              'payload', coalesce(b ->> 'payload', ''),
              'createdAt', stamp,
              'updatedAt', stamp,
              'page', p_page.id::text,
              'asset', null
            ), false, now(), 'mcp', nextval('public.sync_seq'), p_page.share_id);
    ids := ids || to_jsonb(made);
  end loop;

  select coalesce(string_agg(r.data ->> 'text', E'\n' order by r.data ->> 'sortKey' collate "C", r.id), '')
  into text_now
  from public.sync_records r
  where r.kind = 'block' and r.data ->> 'page' = p_page.id::text and not r.deleted
    and coalesce(r.data ->> 'text', '') <> '';

  update public.sync_records
  set data = data || jsonb_build_object('text', text_now, 'updatedAt', stamp),
      modified_at = now(), device_id = 'mcp', seq = nextval('public.sync_seq'), server_updated_at = now()
  where user_id = p_page.user_id and kind = 'page' and id = p_page.id;
  return ids;
end;
$$;

-- Tells the owner's devices, and everyone in the share, that something changed.
create function public.mcp_notify(p_user uuid, p_share uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform realtime.send(jsonb_build_object('device', 'mcp'), 'changed', 'user:' || p_user::text, true);
  if p_share is not null then
    perform realtime.send(jsonb_build_object('device', 'mcp'), 'changed', 'share:' || p_share::text, true);
  end if;
end;
$$;

-- A page the owner can read and write, for adding to. Errors say why not.
create function public.mcp_target_page(p_owner uuid, p_id uuid)
returns public.sync_records
language plpgsql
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
  if coalesce(target.data ->> 'kind', 'document') = 'database' then
    raise exception 'That page is a database. Add to one of its rows or to another page.' using errcode = '22023';
  end if;
  return target;
end;
$$;

-- Makes a page, at the end of the top level or under `p_parent`, with its blocks.
create function public.mcp_create_page(p_key text, p_title text, p_blocks jsonb, p_parent uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  owner uuid := public.mcp_writer(p_key);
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

-- Adds blocks at the end of a page.
create function public.mcp_append(p_key text, p_page uuid, p_blocks jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  owner uuid := public.mcp_writer(p_key);
  target public.sync_records := public.mcp_target_page(owner, p_page);
  ids jsonb;
begin
  perform pg_advisory_xact_lock(hashtextextended(target.user_id::text, 0));
  ids := public.mcp_put_blocks(target, p_blocks);
  perform public.mcp_notify(target.user_id, target.share_id);
  return jsonb_build_object('page', target.id, 'title', coalesce(target.data ->> 'title', ''), 'blocks', ids);
end;
$$;

-- Checks a to-do off, or opens it again. A repeating to-do is left to the app, which moves it
-- to its next day.
create function public.mcp_set_task(p_key text, p_task uuid, p_done boolean default true)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  owner uuid := public.mcp_writer(p_key);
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

revoke execute on function public.mcp_writer(text) from public, anon, authenticated;
revoke execute on function public.mcp_writable(public.sync_records, uuid) from public, anon, authenticated;
revoke execute on function public.mcp_key_after(text) from public, anon, authenticated;
revoke execute on function public.mcp_put_blocks(public.sync_records, jsonb) from public, anon, authenticated;
revoke execute on function public.mcp_notify(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.mcp_target_page(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.mcp_key_info(text) from public;
grant execute on function public.mcp_key_info(text) to anon, authenticated;
revoke execute on function public.mcp_create_page(text, text, jsonb, uuid) from public;
grant execute on function public.mcp_create_page(text, text, jsonb, uuid) to anon, authenticated;
revoke execute on function public.mcp_append(text, uuid, jsonb) from public;
grant execute on function public.mcp_append(text, uuid, jsonb) to anon, authenticated;
revoke execute on function public.mcp_set_task(text, uuid, boolean) from public;
grant execute on function public.mcp_set_task(text, uuid, boolean) to anon, authenticated;
