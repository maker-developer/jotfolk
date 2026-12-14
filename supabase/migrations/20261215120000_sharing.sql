-- Sharing: a page (and everything under it) shared with other people, each with a role.
--
-- - shares: one per shared page, owned by the person whose notes it is. Its records stay
--   theirs in sync_records (user_id = owner) and carry the share's id (share_id).
-- - share_members: who else is in it, as viewer, commenter or editor. The owner is not listed
--   here; they always can do everything.
-- - share_invites: emails invited before they have an account; they join when that account
--   signs in (share_claim_invites).
-- - A share can also have a link (link_token) that lets whoever opens it join with link_role.
--
-- Members read the share's records (row level security) and editors write them through
-- sync_push_v3, which writes them as the owner's records, in the owner's order of changes
-- (the owner's lock), so everyone pulling the share by seq sees every change.
-- Everything else goes through the functions below; nobody writes the tables directly.

create table public.shares (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users (id) on delete cascade,
  root_page uuid not null,
  title text not null default '' check (char_length(title) <= 300),
  link_token text unique,
  link_role text check (link_role in ('viewer', 'commenter', 'editor')),
  created_at timestamptz not null default now(),
  unique (owner_id, root_page)
);

create table public.share_members (
  share_id uuid not null references public.shares (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  role text not null check (role in ('viewer', 'commenter', 'editor')),
  added_at timestamptz not null default now(),
  primary key (share_id, user_id)
);

create index share_members_user_idx on public.share_members (user_id);

create table public.share_invites (
  share_id uuid not null references public.shares (id) on delete cascade,
  email text not null check (char_length(email) <= 320),
  role text not null check (role in ('viewer', 'commenter', 'editor')),
  invited_at timestamptz not null default now(),
  primary key (share_id, email)
);

create index share_invites_email_idx on public.share_invites (email);

alter table public.sync_records
  add column share_id uuid references public.shares (id) on delete set null;

create index sync_records_share_seq_idx on public.sync_records (share_id, seq) where share_id is not null;

-- The shares the caller owns or is in. Security definer, so policies can use it without
-- reading share_members through its own policy.
create function public.my_share_ids()
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select s.id from public.shares s where s.owner_id = (select auth.uid())
  union
  select m.share_id from public.share_members m where m.user_id = (select auth.uid())
$$;

-- The shares the caller is a member of (not the owner), optionally only as an editor.
create function public.my_member_share_ids(editors_only boolean default false)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select m.share_id from public.share_members m
  where m.user_id = (select auth.uid()) and (not editors_only or m.role = 'editor')
$$;

revoke execute on function public.my_share_ids() from public, anon;
revoke execute on function public.my_member_share_ids(boolean) from public, anon;
grant execute on function public.my_share_ids() to authenticated;
grant execute on function public.my_member_share_ids(boolean) to authenticated;

alter table public.shares enable row level security;
alter table public.share_members enable row level security;
alter table public.share_invites enable row level security;

create policy "People see the shares they are in"
  on public.shares for select to authenticated
  using (id in (select public.my_share_ids()));

create policy "People see who else is in their shares"
  on public.share_members for select to authenticated
  using (share_id in (select public.my_share_ids()));

create policy "Owners see their invites"
  on public.share_invites for select to authenticated
  using (share_id in (select s.id from public.shares s where s.owner_id = (select auth.uid())));

revoke insert, update, delete on public.shares, public.share_members, public.share_invites from anon, authenticated;
grant select on public.shares, public.share_members, public.share_invites to authenticated;

create policy "Members read shared records"
  on public.sync_records for select to authenticated
  using (share_id is not null and share_id in (select public.my_member_share_ids()));

-- Files of shared pages are in the owner's folder: members read them, editors add to it.
create policy "Members read the files of shared pages"
  on storage.objects for select to authenticated
  using (
    bucket_id = 'user-files'
    and (storage.foldername(name))[1] in (
      select s.owner_id::text from public.shares s where s.id in (select public.my_member_share_ids())
    )
  );

create policy "Editors add files to shared pages"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'user-files'
    and (storage.foldername(name))[1] in (
      select s.owner_id::text from public.shares s where s.id in (select public.my_member_share_ids(true))
    )
  );

-- Live channel of a share, "share:<id>": its people hear its changes and share presence.
create policy "People in a share receive its live channel"
  on realtime.messages for select to authenticated
  using (
    (select realtime.topic()) like 'share:%'
    and substr((select realtime.topic()), 7) in (select id::text from public.my_share_ids() as id)
    and realtime.messages.extension in ('broadcast', 'presence')
  );

create policy "People in a share share their presence"
  on realtime.messages for insert to authenticated
  with check (
    (select realtime.topic()) like 'share:%'
    and substr((select realtime.topic()), 7) in (select id::text from public.my_share_ids() as id)
    and realtime.messages.extension = 'presence'
  );

-- The caller's role in a share: 'owner', a member role, or null.
create function public.share_role(p_share uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when exists (select 1 from public.shares s where s.id = p_share and s.owner_id = (select auth.uid())) then 'owner'
    else (select m.role from public.share_members m where m.share_id = p_share and m.user_id = (select auth.uid()))
  end
$$;

revoke execute on function public.share_role(uuid) from public, anon;
grant execute on function public.share_role(uuid) to authenticated;

-- Starts sharing a page of the caller's (or answers the share it already has).
create function public.share_page(p_root uuid, p_title text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  sid uuid;
begin
  if uid is null then
    raise exception 'Sign in to share.' using errcode = '42501';
  end if;
  insert into public.shares (owner_id, root_page, title)
  values (uid, p_root, left(coalesce(p_title, ''), 300))
  on conflict (owner_id, root_page) do update set title = excluded.title
  returning id into sid;
  return sid;
end;
$$;

-- The shares the caller owns or is in, with the owner's name and the caller's role.
create function public.my_shares()
returns table (id uuid, root_page uuid, title text, owner_id uuid, owner_name text, role text, people integer,
               link_token text, link_role text)
language sql
stable
security definer
set search_path = ''
as $$
  select s.id, s.root_page, s.title, s.owner_id,
         coalesce(nullif(p.display_name, ''), split_part(u.email, '@', 1)) as owner_name,
         case when s.owner_id = (select auth.uid()) then 'owner' else m.role end as role,
         (select count(*)::integer from public.share_members x where x.share_id = s.id) as people,
         case when s.owner_id = (select auth.uid()) then s.link_token end as link_token,
         case when s.owner_id = (select auth.uid()) then s.link_role end as link_role
  from public.shares s
  left join public.share_members m on m.share_id = s.id and m.user_id = (select auth.uid())
  left join public.profiles p on p.id = s.owner_id
  left join auth.users u on u.id = s.owner_id
  where s.owner_id = (select auth.uid()) or m.user_id is not null
  order by s.created_at
$$;

-- Who is in a share: the owner, the members and (for the owner) the pending invites.
create function public.share_people(p_share uuid)
returns table (user_id uuid, name text, email text, role text, pending boolean)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  me text := public.share_role(p_share);
begin
  if me is null then
    raise exception 'This page isn''t shared with you.' using errcode = '42501';
  end if;
  return query
    select s.owner_id, coalesce(nullif(p.display_name, ''), split_part(u.email, '@', 1)), u.email::text, 'owner'::text, false
    from public.shares s
    left join public.profiles p on p.id = s.owner_id
    left join auth.users u on u.id = s.owner_id
    where s.id = p_share
    union all
    select m.user_id, coalesce(nullif(p.display_name, ''), split_part(u.email, '@', 1)), u.email::text, m.role, false
    from public.share_members m
    left join public.profiles p on p.id = m.user_id
    left join auth.users u on u.id = m.user_id
    where m.share_id = p_share
    union all
    select null::uuid, i.email, i.email, i.role, true
    from public.share_invites i
    where i.share_id = p_share and me = 'owner';
end;
$$;

-- Invites someone by email. An account with that email joins at once ('added'); otherwise
-- the invite waits until it signs in ('invited'). Only the owner invites.
create function public.share_invite(p_share uuid, p_email text, p_role text)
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
    return 'added';
  end if;
  insert into public.share_invites (share_id, email, role) values (p_share, mail, p_role)
  on conflict (share_id, email) do update set role = excluded.role, invited_at = now();
  return 'invited';
end;
$$;

-- Changes a member's role (or a pending invite's, by email). Owner only.
create function public.share_set_role(p_share uuid, p_user uuid, p_email text, p_role text)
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
  else
    update public.share_invites set role = p_role where share_id = p_share and email = lower(trim(p_email));
  end if;
end;
$$;

-- Takes someone out of a share (the owner), or leaves it (anyone, for themselves). A pending
-- invite goes by email.
create function public.share_remove(p_share uuid, p_user uuid, p_email text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me text := public.share_role(p_share);
begin
  if p_user is not null and p_user = (select auth.uid()) and me is not null and me <> 'owner' then
    delete from public.share_members where share_id = p_share and user_id = p_user;
    return;
  end if;
  if me is distinct from 'owner' then
    raise exception 'Only the page''s owner can remove people.' using errcode = '42501';
  end if;
  if p_user is not null then
    delete from public.share_members where share_id = p_share and user_id = p_user;
  else
    delete from public.share_invites where share_id = p_share and email = lower(trim(p_email));
  end if;
end;
$$;

-- Turns the share's link on with a role (answers its token), or off (null role).
create function public.share_set_link(p_share uuid, p_role text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  token text;
begin
  if public.share_role(p_share) is distinct from 'owner' then
    raise exception 'Only the page''s owner can change its link.' using errcode = '42501';
  end if;
  if p_role is null then
    update public.shares set link_role = null, link_token = null where id = p_share;
    return null;
  end if;
  if p_role not in ('viewer', 'commenter', 'editor') then
    raise exception 'Unknown role.' using errcode = '22023';
  end if;
  update public.shares
  set link_role = p_role,
      link_token = coalesce(link_token, replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', ''))
  where id = p_share
  returning link_token into token;
  return token;
end;
$$;

-- Joins a share through its link. Answers the share and its page.
create function public.share_join(p_token text)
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
  end if;
  return query select s.id, s.root_page;
end;
$$;

-- Turns invites sent to the caller's email into memberships. Answers how many.
create function public.share_claim_invites()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  mail text;
  claimed integer;
begin
  if uid is null then
    return 0;
  end if;
  select lower(u.email) into mail from auth.users u where u.id = uid;
  if mail is null then
    return 0;
  end if;
  insert into public.share_members (share_id, user_id, role)
  select i.share_id, uid, i.role from public.share_invites i
  join public.shares s on s.id = i.share_id
  where i.email = mail and s.owner_id <> uid
  on conflict on constraint share_members_pkey do nothing;
  get diagnostics claimed = row_count;
  delete from public.share_invites where email = mail;
  return claimed;
end;
$$;

-- Stops sharing: the share goes, and with it its members, invites and link. The pages stay
-- the owner's (their records simply aren't shared any more).
create function public.share_stop(p_share uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if public.share_role(p_share) is distinct from 'owner' then
    raise exception 'Only the page''s owner can stop sharing it.' using errcode = '42501';
  end if;
  delete from public.shares where id = p_share;
end;
$$;

-- sync_push_v2 with sharing. `share`: the share all these records belong to, or null for
-- the caller's own records outside any share.
-- - The owner pushes with their share's id: the records are theirs, now marked as shared (or,
--   with null, no longer shared: a page moved out).
-- - An editor pushes with the share's id: the records are written as the owner's, and only
--   records of that share (or new ones) are taken; others answer 'denied'.
-- - Viewers and commenters can't push to a share.
-- Otherwise as sync_push_v2 (bases, conflicts, the "changed" broadcast, also on the share's
-- channel).
create function public.sync_push_v3(records jsonb, device text, share uuid default null)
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
  end loop;

  if stored > 0 then
    perform realtime.send(jsonb_build_object('device', dev), 'changed', 'user:' || target::text, true);
    if share is not null then
      perform realtime.send(jsonb_build_object('device', dev), 'changed', 'share:' || share::text, true);
    end if;
  end if;
  return results;
end;
$$;

do $$
declare
  f text;
begin
  foreach f in array array[
    'share_page(uuid, text)', 'my_shares()', 'share_people(uuid)', 'share_invite(uuid, text, text)',
    'share_set_role(uuid, uuid, text, text)', 'share_remove(uuid, uuid, text)', 'share_set_link(uuid, text)',
    'share_join(text)', 'share_claim_invites()', 'share_stop(uuid)', 'sync_push_v3(jsonb, text, uuid)'
  ] loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end;
$$;
