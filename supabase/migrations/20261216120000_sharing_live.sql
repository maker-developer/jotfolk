-- Sharing, part two: what leaves a shared page, and telling people at once.
--
-- 1. share_departures: when a record leaves a shared page (its owner moves a page out of it,
--    or into another shared page), the people in it must drop their copy. The record itself is
--    no longer theirs to read, so the departure is kept here, in the same order of changes
--    (seq) as the records.
-- 2. share_feed: one list per shared page, records and departures together, oldest first, so
--    a member pulls both with one request. A departure reads as a deletion.
-- 3. The people a change of sharing concerns hear of it on their account's live channel
--    ("shares"), so the app fetches the list again at once instead of now and then.

create table public.share_departures (
  share_id uuid not null references public.shares (id) on delete cascade,
  kind text not null,
  id uuid not null,
  seq bigint not null,
  departed_at timestamptz not null default now()
);

create index share_departures_share_seq_idx on public.share_departures (share_id, seq);

alter table public.share_departures enable row level security;

create policy "Members read what left their shares"
  on public.share_departures for select to authenticated
  using (share_id in (select public.my_member_share_ids()));

revoke insert, update, delete on public.share_departures from anon, authenticated;
grant select on public.share_departures to authenticated;

create view public.share_feed with (security_invoker = true) as
  select r.kind, r.id, r.data, r.deleted, r.modified_at, r.device_id, r.seq, r.share_id
  from public.sync_records r
  where r.share_id is not null
  union all
  select d.kind, d.id, '{}'::jsonb, true, d.departed_at, null::text, d.seq, d.share_id
  from public.share_departures d;

revoke all on public.share_feed from anon;
grant select on public.share_feed to authenticated;

-- Tells someone their shared pages changed (added, removed, another role, stopped).
create function public.share_notify(p_user uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  select realtime.send(jsonb_build_object('at', now()), 'shares', 'user:' || p_user::text, true)
$$;

revoke execute on function public.share_notify(uuid) from public, anon, authenticated;

-- Everyone in a share, the owner too.
create function public.share_everyone(p_share uuid)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select s.owner_id from public.shares s where s.id = p_share
  union
  select m.user_id from public.share_members m where m.share_id = p_share
$$;

revoke execute on function public.share_everyone(uuid) from public, anon, authenticated;

create or replace function public.share_invite(p_share uuid, p_email text, p_role text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  mail text := lower(trim(p_email));
  invitee uuid;
begin
  if public.share_role(p_share) is distinct from 'owner' then
    raise exception 'Only the page''s owner can invite people.' using errcode = '42501';
  end if;
  if p_role not in ('viewer', 'commenter', 'editor') then
    raise exception 'Unknown role.' using errcode = '22023';
  end if;
  if mail !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    raise exception 'That email doesn''t look right.' using errcode = '22023';
  end if;
  select u.id into invitee from auth.users u where lower(u.email) = mail limit 1;
  if invitee = (select auth.uid()) then
    raise exception 'That''s you.' using errcode = '22023';
  end if;
  if invitee is not null then
    insert into public.share_members (share_id, user_id, role) values (p_share, invitee, p_role)
    on conflict (share_id, user_id) do update set role = excluded.role;
    perform public.share_notify(invitee);
    return 'added';
  end if;
  insert into public.share_invites (share_id, email, role) values (p_share, mail, p_role)
  on conflict (share_id, email) do update set role = excluded.role, invited_at = now();
  return 'invited';
end;
$$;

create or replace function public.share_set_role(p_share uuid, p_user uuid, p_email text, p_role text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if public.share_role(p_share) is distinct from 'owner' then
    raise exception 'Only the page''s owner can change roles.' using errcode = '42501';
  end if;
  if p_role not in ('viewer', 'commenter', 'editor') then
    raise exception 'Unknown role.' using errcode = '22023';
  end if;
  if p_user is not null then
    update public.share_members set role = p_role where share_id = p_share and user_id = p_user;
    perform public.share_notify(p_user);
  else
    update public.share_invites set role = p_role where share_id = p_share and email = lower(trim(p_email));
  end if;
end;
$$;

create or replace function public.share_remove(p_share uuid, p_user uuid, p_email text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me text := public.share_role(p_share);
  owner uuid;
begin
  if p_user is not null and p_user = (select auth.uid()) and me is not null and me <> 'owner' then
    delete from public.share_members where share_id = p_share and user_id = p_user;
    select s.owner_id into owner from public.shares s where s.id = p_share;
    perform public.share_notify(owner);
    return;
  end if;
  if me is distinct from 'owner' then
    raise exception 'Only the page''s owner can remove people.' using errcode = '42501';
  end if;
  if p_user is not null then
    delete from public.share_members where share_id = p_share and user_id = p_user;
    perform public.share_notify(p_user);
  else
    delete from public.share_invites where share_id = p_share and email = lower(trim(p_email));
  end if;
end;
$$;

create or replace function public.share_join(p_token text)
returns table (share_id uuid, root_page uuid)
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  s public.shares%rowtype;
begin
  if uid is null then
    raise exception 'Sign in to open shared pages.' using errcode = '42501';
  end if;
  select * into s from public.shares x where x.link_token = p_token and x.link_role is not null;
  if not found then
    raise exception 'This link no longer works. Ask for a new one.' using errcode = 'P0002';
  end if;
  if s.owner_id <> uid then
    -- Joining again never lowers a role someone already has.
    insert into public.share_members (share_id, user_id, role) values (s.id, uid, s.link_role)
    on conflict on constraint share_members_pkey do nothing;
    perform public.share_notify(s.owner_id);
  end if;
  return query select s.id, s.root_page;
end;
$$;

create or replace function public.share_stop(p_share uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  person uuid;
begin
  if public.share_role(p_share) is distinct from 'owner' then
    raise exception 'Only the page''s owner can stop sharing it.' using errcode = '42501';
  end if;
  for person in select m.user_id from public.share_members m where m.share_id = p_share loop
    perform public.share_notify(person);
  end loop;
  delete from public.shares where id = p_share;
end;
$$;

-- sync_push_v3, now also noting what leaves a shared page (see share_departures).
create or replace function public.sync_push_v3(records jsonb, device text, share uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  target uuid;
  dev text := left(device, 64);
  r record;
  cur public.sync_records%rowtype;
  status text;
  new_seq bigint;
  stored integer := 0;
  results jsonb := '[]'::jsonb;
  left_shares uuid[] := '{}';
  gone uuid;
begin
  if uid is null then
    raise exception 'Sign in to sync.' using errcode = '42501';
  end if;
  if jsonb_typeof(records) <> 'array' or jsonb_array_length(records) > 500 then
    raise exception 'Send an array of at most 500 records.' using errcode = '22023';
  end if;
  target := uid;
  if share is not null then
    select s.owner_id into target from public.shares s where s.id = share;
    if not found then
      raise exception 'This page isn''t shared any more.' using errcode = 'P0002';
    end if;
    if target <> uid and not exists (
      select 1 from public.share_members m where m.share_id = share and m.user_id = uid and m.role = 'editor'
    ) then
      raise exception 'You can only view this page.' using errcode = '42501';
    end if;
  end if;
  -- One push at a time per owner, so seq follows commit order for everyone reading these.
  perform pg_advisory_xact_lock(hashtextextended(target::text, 0));

  for r in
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
    where s.user_id = target and s.kind = r.kind and s.id = r.id
    for update;

    if target <> uid and (r.kind = 'conversation' or (found and cur.share_id is distinct from share)) then
      status := 'denied';
    elsif not found then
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
      -- Leaving a shared page: its people drop their copy.
      if cur.id is not null and cur.share_id is not null and cur.share_id is distinct from share then
        insert into public.share_departures (share_id, kind, id, seq)
        values (cur.share_id, r.kind, r.id, nextval('public.sync_seq'));
        if not cur.share_id = any(left_shares) then
          left_shares := left_shares || cur.share_id;
        end if;
      end if;
      insert into public.sync_records as s (user_id, kind, id, data, deleted, modified_at, device_id, seq, share_id)
      values (target, r.kind, r.id, case when r.deleted then '{}'::jsonb else r.data end, r.deleted, r.modified_at, dev,
              nextval('public.sync_seq'), share)
      on conflict (user_id, kind, id) do update
        set data = excluded.data,
            deleted = excluded.deleted,
            modified_at = excluded.modified_at,
            device_id = excluded.device_id,
            seq = excluded.seq,
            share_id = excluded.share_id,
            server_updated_at = now()
      returning s.seq into new_seq;
      stored := stored + 1;
      results := results || jsonb_build_object('kind', r.kind, 'id', r.id, 'status', 'stored', 'seq', new_seq);
    elsif status = 'same' then
      results := results || jsonb_build_object('kind', r.kind, 'id', r.id, 'status', 'stored', 'seq', cur.seq);
    elsif status = 'lost' or status = 'denied' then
      results := results || jsonb_build_object('kind', r.kind, 'id', r.id, 'status', status, 'seq', cur.seq);
    else
      results := results || jsonb_build_object(
        'kind', r.kind, 'id', r.id, 'status', 'conflict', 'seq', cur.seq, 'data', cur.data,
        'deleted', cur.deleted, 'modified_at', cur.modified_at, 'device_id', cur.device_id);
    end if;
    cur := null;
  end loop;

  if stored > 0 then
    perform realtime.send(jsonb_build_object('device', dev), 'changed', 'user:' || target::text, true);
    if share is not null then
      perform realtime.send(jsonb_build_object('device', dev), 'changed', 'share:' || share::text, true);
    end if;
    foreach gone in array left_shares loop
      perform realtime.send(jsonb_build_object('device', dev), 'changed', 'share:' || gone::text, true);
    end loop;
  end if;
  return results;
end;
$$;
