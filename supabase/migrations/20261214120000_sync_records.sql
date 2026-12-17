-- Sync: every synced thing of a person (a page, a block, a canvas, a conversation...) is one
-- record here, its fields as JSON. Devices push changes through sync_push() and pull what
-- changed after the last `seq` they saw.
--
-- Conflicts: the newer change wins, record by record (`modified_at`, the time the change was
-- made on the device). Pages merge block by block, so edits to different paragraphs on two
-- devices both stay.
--
-- People can read their own records (RLS). Writes go only through sync_push(), which takes a
-- per-person lock so `seq` grows in commit order: a device that pulled up to some `seq`
-- never misses a record committed later with a smaller one.

create sequence public.sync_seq;

create table public.sync_records (
  user_id uuid not null references auth.users (id) on delete cascade,
  kind text not null check (kind in (
    'page', 'block', 'canvas', 'database', 'property', 'value', 'view', 'asset', 'annotation', 'conversation'
  )),
  id uuid not null,
  data jsonb not null default '{}'::jsonb,
  deleted boolean not null default false,
  modified_at timestamptz not null,
  device_id text,
  seq bigint not null,
  server_updated_at timestamptz not null default now(),
  primary key (user_id, kind, id)
);

create index sync_records_user_seq_idx on public.sync_records (user_id, seq);

alter table public.sync_records enable row level security;

create policy "People read their own records"
  on public.sync_records for select
  to authenticated
  using (user_id = (select auth.uid()));

revoke insert, update, delete on public.sync_records from anon, authenticated;
grant select on public.sync_records to authenticated;

-- Saves a batch of changes from a device. Each record: {kind, id, data, deleted, modified_at}.
-- A record only replaces the stored one if it is at least as new. Answers how many were
-- stored. At most 500 records a call.
create function public.sync_push(records jsonb, device text)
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
  return stored;
end;
$$;

revoke execute on function public.sync_push(jsonb, text) from public, anon;
grant execute on function public.sync_push(jsonb, text) to authenticated;

-- Files (drawings, images, PDFs) live in a private bucket, one folder per person, each file
-- named after its SHA-256, so the same file is stored once.
insert into storage.buckets (id, name, public, file_size_limit)
values ('user-files', 'user-files', false, 52428800)
on conflict (id) do nothing;

create policy "People read their own files"
  on storage.objects for select
  to authenticated
  using (bucket_id = 'user-files' and (storage.foldername(name))[1] = (select auth.uid()::text));

create policy "People add their own files"
  on storage.objects for insert
  to authenticated
  with check (bucket_id = 'user-files' and (storage.foldername(name))[1] = (select auth.uid()::text));
