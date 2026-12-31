-- Pictures an agent puts among a page's words with the app closed. The block says which of the
-- account's files it is, in its payload ({"file": "<account>/<sha-256>"}); the app puts the picture
-- there when it next opens (JotfolkData's AwaitedPictures.swift). A slide's go in the slide, which
-- needed nothing here.
--
-- mcp_put_blocks, as before, and it also takes picture blocks.
create or replace function public.mcp_put_blocks(p_page public.sync_records, p_blocks jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  allowed constant text[] := array['paragraph', 'heading1', 'heading2', 'heading3', 'bulleted', 'numbered', 'todo',
                                   'toggle', 'quote', 'callout', 'code', 'divider', 'table', 'equation', 'tableOfContents',
                                   'paper', 'deck', 'slide', 'image'];
  stamp double precision := extract(epoch from now());
  last_key text;
  is_deck boolean;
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

  select max(r.data ->> 'sortKey' collate "C"), coalesce(bool_or(r.data ->> 'type' = 'deck'), false) into last_key, is_deck
  from public.sync_records r
  where r.kind = 'block' and r.data ->> 'page' = p_page.id::text and not r.deleted;

  for b in select value from jsonb_array_elements(p_blocks) loop
    if not (b ->> 'type' = any(allowed)) or length(coalesce(b ->> 'text', '')) > 20000 or length(coalesce(b ->> 'payload', '')) > 400000 then
      raise exception 'A block isn''t one Jotfolk can add.' using errcode = '22023';
    end if;
    if is_deck and b ->> 'type' <> 'slide' then
      raise exception 'That page is a presentation: words can''t be added among its slides. Its slides are changed in the app.' using errcode = '22023';
    end if;
    if b ->> 'type' = 'deck' then is_deck := true; end if;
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

  -- A page wears the face of what it is, unless it was given another.
  update public.sync_records
  set data = data || jsonb_build_object('text', text_now, 'updatedAt', stamp)
        || case when coalesce(data ->> 'icon', '') <> '' then '{}'::jsonb
                when p_blocks -> 0 ->> 'type' = 'paper' then jsonb_build_object('icon', 'paper-sheet')
                when p_blocks -> 0 ->> 'type' = 'deck' then jsonb_build_object('icon', 'slides')
                else '{}'::jsonb end,
      modified_at = now(), device_id = 'mcp', seq = nextval('public.sync_seq'), server_updated_at = now()
  where user_id = p_page.user_id and kind = 'page' and id = p_page.id;
  return ids;
end;
$$;
revoke execute on function public.mcp_put_blocks(public.sync_records, jsonb) from public, anon, authenticated;
