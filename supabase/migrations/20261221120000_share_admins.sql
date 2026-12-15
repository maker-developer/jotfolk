-- Team spaces with an admin: a shared page's owner can make people admins, who look after
-- the space with them.
--
-- Roles, from least to most: viewer, commenter, editor, admin, and the owner (not listed in
-- share_members; there is one per share, the person whose notes it is).
-- - Admins edit like editors, and manage the people: invite, change roles, remove, and the
--   share's link. They see pending invites and the link.
-- - Only the owner makes or unmakes admins, removes an admin, or stops sharing. Nobody
--   changes the owner.
-- - A link never makes admins.

alter table public.share_members drop constraint share_members_role_check;
alter table public.share_members add constraint share_members_role_check
  check (role in ('viewer', 'commenter', 'editor', 'admin'));
alter table public.share_invites drop constraint share_invites_role_check;
alter table public.share_invites add constraint share_invites_role_check
  check (role in ('viewer', 'commenter', 'editor', 'admin'));

-- Whether the caller looks after this share's people: its owner or an admin.
create function public.share_manages(p_share uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(public.share_role(p_share) in ('owner', 'admin'), false)
$$;

revoke execute on function public.share_manages(uuid) from public, anon;
grant execute on function public.share_manages(uuid) to authenticated;

-- Editors now include admins (records and files of shared pages).
create or replace function public.my_member_share_ids(editors_only boolean default false)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select m.share_id from public.share_members m
  where m.user_id = (select auth.uid()) and (not editors_only or m.role in ('editor', 'admin'))
$$;

-- As before; admins also get the link.
create or replace function public.my_shares()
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
         case when s.owner_id = (select auth.uid()) or m.role = 'admin' then s.link_token end as link_token,
         case when s.owner_id = (select auth.uid()) or m.role = 'admin' then s.link_role end as link_role
  from public.shares s
  left join public.share_members m on m.share_id = s.id and m.user_id = (select auth.uid())
  left join public.profiles p on p.id = s.owner_id
  left join auth.users u on u.id = s.owner_id
  where s.owner_id = (select auth.uid()) or m.user_id is not null
  order by s.created_at
$$;

-- As before; admins also see the pending invites.
create or replace function public.share_people(p_share uuid)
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
    where i.share_id = p_share and me in ('owner', 'admin');
end;
$$;

-- The owner and admins invite; only the owner invites as admin, or invites an admin again.
create or replace function public.share_invite(p_share uuid, p_email text, p_role text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  me text := public.share_role(p_share);
  mail text := lower(trim(p_email));
  invitee uuid;
begin
  if me is null or me not in ('owner', 'admin') then
    raise exception 'Only the page''s owner and admins can invite people.' using errcode = '42501';
  end if;
  if p_role not in ('viewer', 'commenter', 'editor', 'admin') then
    raise exception 'Unknown role.' using errcode = '22023';
  end if;
  if p_role = 'admin' and me <> 'owner' then
    raise exception 'Only the page''s owner can make admins.' using errcode = '42501';
  end if;
  if mail !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    raise exception 'That email doesn''t look right.' using errcode = '22023';
  end if;
  select u.id into invitee from auth.users u where lower(u.email) = mail limit 1;
  if invitee = (select auth.uid()) then
    raise exception 'That''s you.' using errcode = '22023';
  end if;
  if invitee is not null then
    if exists (select 1 from public.shares s where s.id = p_share and s.owner_id = invitee) then
      raise exception 'They own this page.' using errcode = '22023';
    end if;
    if me <> 'owner' and exists (
      select 1 from public.share_members m where m.share_id = p_share and m.user_id = invitee and m.role = 'admin'
    ) then
      raise exception 'Only the page''s owner can make or change admins.' using errcode = '42501';
    end if;
    insert into public.share_members (share_id, user_id, role) values (p_share, invitee, p_role)
    on conflict (share_id, user_id) do update set role = excluded.role;
    perform public.share_notify(invitee);
    return 'added';
  end if;
  if me <> 'owner' and exists (
    select 1 from public.share_invites i where i.share_id = p_share and i.email = mail and i.role = 'admin'
  ) then
    raise exception 'Only the page''s owner can make or change admins.' using errcode = '42501';
  end if;
  insert into public.share_invites (share_id, email, role) values (p_share, mail, p_role)
  on conflict (share_id, email) do update set role = excluded.role, invited_at = now();
  return 'invited';
end;
$$;

-- The owner and admins change roles; only the owner makes, changes or unmakes admins.
create or replace function public.share_set_role(p_share uuid, p_user uuid, p_email text, p_role text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me text := public.share_role(p_share);
  was text;
begin
  if me is null or me not in ('owner', 'admin') then
    raise exception 'Only the page''s owner and admins can change roles.' using errcode = '42501';
  end if;
  if p_role not in ('viewer', 'commenter', 'editor', 'admin') then
    raise exception 'Unknown role.' using errcode = '22023';
  end if;
  if p_user is not null then
    select m.role into was from public.share_members m where m.share_id = p_share and m.user_id = p_user;
  else
    select i.role into was from public.share_invites i where i.share_id = p_share and i.email = lower(trim(p_email));
  end if;
  if me <> 'owner' and (p_role = 'admin' or was = 'admin') then
    raise exception 'Only the page''s owner can make or change admins.' using errcode = '42501';
  end if;
  if p_user is not null then
    update public.share_members set role = p_role where share_id = p_share and user_id = p_user;
    perform public.share_notify(p_user);
  else
    update public.share_invites set role = p_role where share_id = p_share and email = lower(trim(p_email));
  end if;
end;
$$;

-- Anyone leaves; the owner and admins remove people; only the owner removes an admin.
create or replace function public.share_remove(p_share uuid, p_user uuid, p_email text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me text := public.share_role(p_share);
  owner uuid;
  was text;
begin
  if p_user is not null and p_user = (select auth.uid()) and me is not null and me <> 'owner' then
    delete from public.share_members where share_id = p_share and user_id = p_user;
    select s.owner_id into owner from public.shares s where s.id = p_share;
    perform public.share_notify(owner);
    return;
  end if;
  if me is null or me not in ('owner', 'admin') then
    raise exception 'Only the page''s owner and admins can remove people.' using errcode = '42501';
  end if;
  if p_user is not null then
    select m.role into was from public.share_members m where m.share_id = p_share and m.user_id = p_user;
  else
    select i.role into was from public.share_invites i where i.share_id = p_share and i.email = lower(trim(p_email));
  end if;
  if me <> 'owner' and was = 'admin' then
    raise exception 'Only the page''s owner can remove an admin.' using errcode = '42501';
  end if;
  if p_user is not null then
    delete from public.share_members where share_id = p_share and user_id = p_user;
    perform public.share_notify(p_user);
  else
    delete from public.share_invites where share_id = p_share and email = lower(trim(p_email));
  end if;
end;
$$;

-- The owner and admins turn the link on or off. A link never makes admins.
create or replace function public.share_set_link(p_share uuid, p_role text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  token text;
begin
  if not public.share_manages(p_share) then
    raise exception 'Only the page''s owner and admins can change its link.' using errcode = '42501';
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

-- Admins tell people what they're assigned, like editors.
create or replace function public.assign_notify(p_share uuid, p_row uuid, p_row_title text, p_database_title text, p_people uuid[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  role text;
  owner uuid;
  me text;
  person uuid;
  told uuid[] := '{}';
begin
  if uid is null then
    raise exception 'Sign in to share.' using errcode = '42501';
  end if;
  role := public.share_role(p_share);
  if role is null or role not in ('editor', 'admin', 'owner') then
    raise exception 'You can only view this page.' using errcode = '42501';
  end if;
  select s.owner_id into owner from public.shares s where s.id = p_share;
  me := public.person_name(uid);
  foreach person in array coalesce(p_people, '{}') loop
    continue when person = uid or person = any(told) or cardinality(told) >= 20;
    continue when not (person = owner or exists (
      select 1 from public.share_members m where m.share_id = p_share and m.user_id = person));
    update public.activity a
      set created_at = now(), actor_name = me,
          page_title = left(coalesce(p_row_title, ''), 300), excerpt = left(coalesce(p_database_title, ''), 140)
      where a.user_id = person and a.kind = 'assigned' and a.page = p_row and a.read_at is null;
    if not found then
      insert into public.activity (user_id, kind, comment_id, page, page_title, actor_name, excerpt)
      values (person, 'assigned', null, p_row, left(coalesce(p_row_title, ''), 300), me,
              left(coalesce(p_database_title, ''), 140));
    end if;
    told := told || person;
    perform realtime.send(jsonb_build_object('row', p_row), 'activity', 'user:' || person::text, true);
  end loop;
end;
$$;


-- Admins write shared records, like editors.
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
      select 1 from public.share_members m where m.share_id = share and m.user_id = uid and m.role in ('editor', 'admin')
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
