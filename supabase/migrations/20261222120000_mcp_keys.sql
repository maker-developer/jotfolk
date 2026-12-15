-- Jotfolk as an MCP server: other AI apps (Claude, ChatGPT, …) read a person's pages through
-- a private link the person makes in the app (Account → Connect AI).
--
-- The link is https://<web>/mcp/<key>. The key is shown once, when it is made; only its
-- SHA-256 is kept here, so a copy of this table opens nothing. The web (see /web, `mcp.js`)
-- calls the read functions below with the key and the publishable key: it never holds a
-- service key, and each function answers only what the key's owner can already read in the
-- app (their own records and those of pages shared with them). Revoking a key closes its
-- link at once.

create table public.mcp_keys (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  name text not null check (char_length(name) between 1 and 60),
  key_hash text not null unique check (key_hash ~ '^[0-9a-f]{64}$'),
  -- The first characters of the key, so the app can tell links apart without the key.
  hint text not null check (hint ~ '^[0-9a-f]{4}$'),
  created_at timestamptz not null default now(),
  last_used_at timestamptz
);

create index mcp_keys_user on public.mcp_keys (user_id, created_at);

alter table public.mcp_keys enable row level security;

create policy "People see their own AI links"
  on public.mcp_keys for select to authenticated
  using (user_id = (select auth.uid()));

-- The app lists links without ever reading a hash; everything else goes through functions.
revoke all on public.mcp_keys from anon, authenticated;
grant select (id, name, hint, created_at, last_used_at) on public.mcp_keys to authenticated;

-- What the reads look up: a page's blocks, its subpages, a row's values.
create index sync_records_block_page on public.sync_records ((data ->> 'page')) where kind = 'block';
create index sync_records_page_parent on public.sync_records ((data ->> 'parent')) where kind = 'page';
create index sync_records_page_row_of on public.sync_records ((data ->> 'rowOf')) where kind = 'page';
create index sync_records_value_row on public.sync_records ((data ->> 'row')) where kind = 'value';

-- Makes a link for the caller. Answers its id and the key, the only time the key is seen.
-- At most 10 links a person.
create function public.mcp_key_create(p_name text)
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
  insert into public.mcp_keys (user_id, name, key_hash, hint)
  values (uid, label, encode(sha256(convert_to(secret, 'UTF8')), 'hex'), left(secret, 4))
  returning id into made;
  return jsonb_build_object('id', made, 'key', secret);
end;
$$;

-- Closes one of the caller's links.
create function public.mcp_key_revoke(p_id uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.mcp_keys where id = p_id and user_id = (select auth.uid())
$$;

-- The owner of a key, or an error. Notes when the key was last used (once a minute at most).
-- Only the functions below call it.
create function public.mcp_owner(p_key text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  hashed text := encode(sha256(convert_to(coalesce(p_key, ''), 'UTF8')), 'hex');
  found_id uuid;
  owner uuid;
  used timestamptz;
begin
  select k.id, k.user_id, k.last_used_at into found_id, owner, used
  from public.mcp_keys k where k.key_hash = hashed;
  if owner is null then
    raise exception 'This link doesn''t open Jotfolk anymore.' using errcode = '28000';
  end if;
  if used is null or used < now() - interval '1 minute' then
    update public.mcp_keys set last_used_at = now() where id = found_id;
  end if;
  return owner;
end;
$$;

-- The shares whose pages the owner reads besides their own.
create function public.mcp_shares(p_owner uuid)
returns uuid[]
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(array_agg(m.share_id), '{}') from public.share_members m where m.user_id = p_owner
$$;

-- Whether a record is one the reads show: live, the owner's or in one of their shares, and
-- not a page in the trash or a template. Plain SQL, so Postgres folds it into each query and
-- keeps using the indexes.
create function public.mcp_readable(r public.sync_records, p_owner uuid, p_shares uuid[])
returns boolean
language sql
immutable
set search_path = ''
as $$
  select not r.deleted
    and (r.user_id = p_owner or r.share_id = any(p_shares))
    and not (r.kind = 'page' and (coalesce(jsonb_typeof(r.data -> 'trashedAt') = 'number', false)
                                  or coalesce((r.data ->> 'template')::boolean, false)))
$$;

-- A page as the reads list it: no body, a short piece of its text.
create function public.mcp_page_summary(r public.sync_records)
returns jsonb
language sql
immutable
set search_path = ''
as $$
  select jsonb_build_object(
    'id', r.id,
    'title', coalesce(r.data ->> 'title', ''),
    'icon', r.data -> 'icon',
    'kind', coalesce(r.data ->> 'kind', 'document'),
    'parent', r.data -> 'parent',
    'rowOf', r.data -> 'rowOf',
    'favorite', coalesce((r.data ->> 'favorite')::boolean, false),
    'updatedAt', r.data -> 'updatedAt',
    'shared', r.share_id is not null,
    'snippet', left(regexp_replace(coalesce(r.data ->> 'text', ''), '\s+', ' ', 'g'), 240)
  )
$$;

-- Pages whose title or text has every word of the query, titles first, then the newest.
create function public.mcp_search(p_key text, p_query text, p_limit integer default 20)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  owner uuid := public.mcp_owner(p_key);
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

-- The pages edited last, newest first. Database rows only when asked.
create function public.mcp_recent(p_key text, p_limit integer default 20, p_rows boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  owner uuid := public.mcp_owner(p_key);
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

-- One page whole: its record, the pages above it, its blocks, its subpages, and, for a
-- database, its properties and rows with their values. Null when the key's owner can't read it.
create function public.mcp_page(p_key text, p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  owner uuid := public.mcp_owner(p_key);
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

-- To-dos not done yet, across every page the owner can read, with their page; dated ones
-- first, by day. The web reads each one's due day from its payload.
create function public.mcp_tasks(p_key text, p_limit integer default 100)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  owner uuid := public.mcp_owner(p_key);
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

revoke execute on function public.mcp_key_create(text) from public, anon;
grant execute on function public.mcp_key_create(text) to authenticated;
revoke execute on function public.mcp_key_revoke(uuid) from public, anon;
grant execute on function public.mcp_key_revoke(uuid) to authenticated;
revoke execute on function public.mcp_owner(text) from public, anon, authenticated;
revoke execute on function public.mcp_shares(uuid) from public, anon, authenticated;
revoke execute on function public.mcp_page_summary(public.sync_records) from public, anon, authenticated;
revoke execute on function public.mcp_readable(public.sync_records, uuid, uuid[]) from public, anon, authenticated;
revoke execute on function public.mcp_search(text, text, integer) from public;
grant execute on function public.mcp_search(text, text, integer) to anon, authenticated;
revoke execute on function public.mcp_recent(text, integer, boolean) from public;
grant execute on function public.mcp_recent(text, integer, boolean) to anon, authenticated;
revoke execute on function public.mcp_page(text, uuid) from public;
grant execute on function public.mcp_page(text, uuid) to anon, authenticated;
revoke execute on function public.mcp_tasks(text, integer) from public;
grant execute on function public.mcp_tasks(text, integer) to anon, authenticated;
