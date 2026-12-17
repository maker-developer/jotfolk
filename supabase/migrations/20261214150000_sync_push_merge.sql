-- Sync without lost edits: sync_push_v2.
--
-- Each pushed record can say which version of it the device last had (`base`, a seq). The
-- server only stores the change if that's still its version; if another device changed the
-- record in between, it answers with its own version instead, and the device merges the two
-- (field by field, text word by word) and pushes the result. Like a git push that's told to
-- pull first.
--
-- - No such record yet: stored.
-- - A deletion: stored (a deleted thing stays deleted; pages go to the trash first anyway).
-- - The stored version came from this same device, or is the base: stored.
-- - The stored version was deleted: "conflict", so the device deletes it too.
-- - No base (older app versions, a device's first sync): the newer change wins, as before.
-- - Otherwise: "conflict", with the server's version.
--
-- Answers one row per record: {kind, id, status: stored | conflict | lost, seq}, plus the
-- server's version (data, deleted, modified_at, device_id) for a conflict.
-- sync_push (the old one) stays for app versions that still call it.

create function public.sync_push_v2(records jsonb, device text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  dev text := left(device, 64);
  r record;
  cur public.sync_records%rowtype;
  status text;
  new_seq bigint;
  stored integer := 0;
  results jsonb := '[]'::jsonb;
begin
  if uid is null then
    raise exception 'Sign in to sync.' using errcode = '42501';
  end if;
  if jsonb_typeof(records) <> 'array' or jsonb_array_length(records) > 500 then
    raise exception 'Send an array of at most 500 records.' using errcode = '22023';
  end if;
  -- One push at a time per person, so seq follows commit order.
  perform pg_advisory_xact_lock(hashtextextended(uid::text, 0));

  for r in
    -- If a batch holds the same record twice, the newer one counts.
    select distinct on (x.kind, x.id)
           x.kind, x.id, coalesce(x.data, '{}'::jsonb) as data, coalesce(x.deleted, false) as deleted,
           x.modified_at, x.base
    from jsonb_to_recordset(records) as x (kind text, id uuid, data jsonb, deleted boolean, modified_at timestamptz, base bigint)
    order by x.kind, x.id, x.modified_at desc
  loop
    if r.kind is null or r.id is null or r.modified_at is null then
      raise exception 'Each record needs kind, id and modified_at.' using errcode = '22023';
    end if;

    select * into cur from public.sync_records s
    where s.user_id = uid and s.kind = r.kind and s.id = r.id
    for update;

    if not found then
      status := 'stored';
    elsif r.deleted then
      status := case when cur.deleted then 'same' else 'stored' end;
    elsif cur.device_id = dev or cur.seq = r.base then
      status := 'stored';
    elsif cur.deleted then
      status := 'conflict';
    elsif r.base is null then
      status := case when cur.modified_at <= r.modified_at then 'stored' else 'lost' end;
    else
      status := 'conflict';
    end if;

    if status = 'stored' then
      insert into public.sync_records as s (user_id, kind, id, data, deleted, modified_at, device_id, seq)
      values (uid, r.kind, r.id, case when r.deleted then '{}'::jsonb else r.data end, r.deleted, r.modified_at, dev,
              nextval('public.sync_seq'))
      on conflict (user_id, kind, id) do update
        set data = excluded.data,
            deleted = excluded.deleted,
            modified_at = excluded.modified_at,
            device_id = excluded.device_id,
            seq = excluded.seq,
            server_updated_at = now()
      returning s.seq into new_seq;
      stored := stored + 1;
      results := results || jsonb_build_object('kind', r.kind, 'id', r.id, 'status', 'stored', 'seq', new_seq);
    elsif status = 'same' then
      results := results || jsonb_build_object('kind', r.kind, 'id', r.id, 'status', 'stored', 'seq', cur.seq);
    elsif status = 'lost' then
      results := results || jsonb_build_object('kind', r.kind, 'id', r.id, 'status', 'lost', 'seq', cur.seq);
    else
      results := results || jsonb_build_object(
        'kind', r.kind, 'id', r.id, 'status', 'conflict', 'seq', cur.seq, 'data', cur.data,
        'deleted', cur.deleted, 'modified_at', cur.modified_at, 'device_id', cur.device_id);
    end if;
  end loop;

  if stored > 0 then
    -- Sent when the transaction commits; a failure here never fails the push.
    perform realtime.send(jsonb_build_object('device', dev), 'changed', 'user:' || uid::text, true);
  end if;
  return results;
end;
$$;

revoke execute on function public.sync_push_v2(jsonb, text) from public, anon;
grant execute on function public.sync_push_v2(jsonb, text) to authenticated;
