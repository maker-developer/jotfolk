-- The rows of a database hang from the database, not from the page that shows it: reading a page
-- (agents, and AIs connected from outside) looked for them under the page and found none. Its
-- templates aren't rows either.
create or replace function public.page_read_as(p_owner uuid, p_id uuid)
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
          where row_page.kind = 'page' and row_page.data ->> 'rowOf' = db_id::text
            and coalesce((row_page.data ->> 'template')::boolean, false) = false
            and public.mcp_readable(row_page, owner, shares)
          limit 500
        ) rows
      ), '[]'::jsonb)
    );
  end if;
  return result;
end;
$$;
