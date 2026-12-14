-- Live sync: each account has a private Realtime channel, "user:<id>". Only that account's
-- signed-in devices can join it (row level security on realtime.messages, checked by
-- Realtime when a device joins).
--
-- - Broadcast "changed": sent by the server itself (sync_push, below) whenever a device's
--   changes are stored, so the account's other devices pull at once instead of waiting.
--   Devices can't send broadcasts on it, only receive them.
-- - Presence: each open device says which page it shows, so the others can show
--   "also open on your iPad". Nothing of it is stored.

create policy "Devices of an account receive its live channel"
  on realtime.messages for select
  to authenticated
  using (
    (select realtime.topic()) = 'user:' || (select auth.uid())::text
    and realtime.messages.extension in ('broadcast', 'presence')
  );

create policy "Devices of an account share their presence"
  on realtime.messages for insert
  to authenticated
  with check (
    (select realtime.topic()) = 'user:' || (select auth.uid())::text
    and realtime.messages.extension = 'presence'
  );

-- sync_push, as before, plus the "changed" broadcast once the batch is stored.
create or replace function public.sync_push(records jsonb, device text)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  stored integer;
begin
  if uid is null then
    raise exception 'Sign in to sync.' using errcode = '42501';
  end if;
  if jsonb_typeof(records) <> 'array' or jsonb_array_length(records) > 500 then
    raise exception 'Send an array of at most 500 records.' using errcode = '22023';
  end if;
  -- One push at a time per person, so seq follows commit order.
  perform pg_advisory_xact_lock(hashtextextended(uid::text, 0));

  insert into public.sync_records as s (user_id, kind, id, data, deleted, modified_at, device_id, seq)
  select uid, r.kind, r.id, r.data, r.deleted, r.modified_at, left(device, 64), nextval('public.sync_seq')
  from (
    -- If a batch holds the same record twice, the newer one counts.
    select distinct on (x.kind, x.id)
           x.kind, x.id, coalesce(x.data, '{}'::jsonb) as data, coalesce(x.deleted, false) as deleted,
           x.modified_at
    from jsonb_to_recordset(records) as x (kind text, id uuid, data jsonb, deleted boolean, modified_at timestamptz)
    order by x.kind, x.id, x.modified_at desc
  ) as r
  on conflict (user_id, kind, id) do update
    set data = excluded.data,
        deleted = excluded.deleted,
        modified_at = excluded.modified_at,
        device_id = excluded.device_id,
        seq = excluded.seq,
        server_updated_at = now()
    where s.modified_at <= excluded.modified_at;

  get diagnostics stored = row_count;
  if stored > 0 then
    -- Sent when the transaction commits; a failure here never fails the push.
    perform realtime.send(jsonb_build_object('device', left(device, 64)), 'changed', 'user:' || uid::text, true);
  end if;
  return stored;
end;
$$;
