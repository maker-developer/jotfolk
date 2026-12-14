-- Comments and mentions.
--
-- A comment belongs to a page (and, optionally, to one block of it, with the words it was
-- about), and can answer another comment (a thread). It lives on the server only: comments
-- are a conversation between people, read from the page's owner and the people it's shared
-- with. Whoever can comment (owner, commenters, editors) writes through comment_add; viewers
-- only read.
--
-- Mentions (@Lucía) and answers become activity for the person concerned: their bell in the
-- app, and a live signal ("activity") so it shows at once. Every change to a page's comments is
-- announced on the page's channel ("comments": share:<id>, or the owner's own user:<id>).

create table public.comments (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users (id) on delete cascade,
  share_id uuid references public.shares (id) on delete set null,
  page uuid not null,
  block uuid,
  quote text not null default '' check (char_length(quote) <= 500),
  parent uuid references public.comments (id) on delete cascade,
  author_id uuid references auth.users (id) on delete set null,
  author_name text not null default '',
  body text not null default '' check (char_length(body) <= 5000),
  mentions uuid[] not null default '{}',
  resolved_at timestamptz,
  created_at timestamptz not null default now(),
  edited_at timestamptz,
  deleted boolean not null default false
);

create index comments_page_idx on public.comments (owner_id, page, created_at);
create index comments_share_idx on public.comments (share_id) where share_id is not null;

create table public.activity (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  kind text not null check (kind in ('mention', 'reply', 'comment')),
  comment_id uuid not null references public.comments (id) on delete cascade,
  page uuid not null,
  page_title text not null default '',
  actor_name text not null default '',
  excerpt text not null default '',
  created_at timestamptz not null default now(),
  read_at timestamptz
);

create index activity_user_idx on public.activity (user_id, created_at desc);

alter table public.comments enable row level security;
alter table public.activity enable row level security;

create policy "People read the comments of pages they have"
  on public.comments for select to authenticated
  using (owner_id = (select auth.uid()) or share_id in (select public.my_share_ids()));

create policy "People read their own activity"
  on public.activity for select to authenticated
  using (user_id = (select auth.uid()));

revoke insert, update, delete on public.comments, public.activity from anon, authenticated;
grant select on public.comments, public.activity to authenticated;

-- The name people see for someone.
create function public.person_name(p_user uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(nullif(p.display_name, ''), split_part(u.email, '@', 1), '')
  from auth.users u left join public.profiles p on p.id = u.id
  where u.id = p_user
$$;

revoke execute on function public.person_name(uuid) from public, anon, authenticated;

-- Announces a change to a page's comments on the page's channel.
create function public.comments_changed(p_owner uuid, p_share uuid, p_page uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  select realtime.send(jsonb_build_object('page', p_page), 'comments',
                       case when p_share is null then 'user:' || p_owner::text else 'share:' || p_share::text end, true)
$$;

revoke execute on function public.comments_changed(uuid, uuid, uuid) from public, anon, authenticated;

-- Adds a comment to a page (of `p_share`, or one of the caller's own with null), or an answer
-- to one (`p_parent`). `p_mentions`: the people it names; only those who can see the page count.
create function public.comment_add(p_share uuid, p_page uuid, p_page_title text, p_block uuid, p_quote text,
                                   p_parent uuid, p_body text, p_mentions uuid[])
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  owner uuid := uid;
  role text;
  me text;
  cid uuid;
  parent_row public.comments%rowtype;
  told uuid[] := '{}';
  person uuid;
  excerpt text := left(regexp_replace(trim(coalesce(p_body, '')), '\s+', ' ', 'g'), 140);
begin
  if uid is null then
    raise exception 'Sign in to comment.' using errcode = '42501';
  end if;
  if char_length(trim(coalesce(p_body, ''))) = 0 then
    raise exception 'Write something first.' using errcode = '22023';
  end if;
  if p_share is not null then
    role := public.share_role(p_share);
    if role is null or role = 'viewer' then
      raise exception 'You can only view this page.' using errcode = '42501';
    end if;
    select s.owner_id into owner from public.shares s where s.id = p_share;
  end if;
  if p_parent is not null then
    select * into parent_row from public.comments c where c.id = p_parent and c.owner_id = owner and c.page = p_page;
    if not found then
      raise exception 'That comment is gone.' using errcode = 'P0002';
    end if;
  end if;
  me := public.person_name(uid);
  insert into public.comments (owner_id, share_id, page, block, quote, parent, author_id, author_name, body, mentions)
  values (owner, p_share, p_page, case when p_parent is null then p_block end,
          case when p_parent is null then left(coalesce(p_quote, ''), 500) else '' end,
          p_parent, uid, me, left(p_body, 5000), '{}')
  returning id into cid;

  -- Who's told: the people named (who can see the page), the one answered, the page's owner.
  foreach person in array coalesce(p_mentions, '{}') loop
    if person <> uid and not person = any(told)
       and (person = owner or (p_share is not null and exists (
         select 1 from public.share_members m where m.share_id = p_share and m.user_id = person))) then
      insert into public.activity (user_id, kind, comment_id, page, page_title, actor_name, excerpt)
      values (person, 'mention', cid, p_page, left(coalesce(p_page_title, ''), 300), me, excerpt);
      told := told || person;
    end if;
  end loop;
  update public.comments set mentions = told where id = cid;
  if p_parent is not null and parent_row.author_id is not null and parent_row.author_id <> uid
     and not parent_row.author_id = any(told) then
    insert into public.activity (user_id, kind, comment_id, page, page_title, actor_name, excerpt)
    values (parent_row.author_id, 'reply', cid, p_page, left(coalesce(p_page_title, ''), 300), me, excerpt);
    told := told || parent_row.author_id;
  end if;
  if owner <> uid and not owner = any(told) then
    insert into public.activity (user_id, kind, comment_id, page, page_title, actor_name, excerpt)
    values (owner, 'comment', cid, p_page, left(coalesce(p_page_title, ''), 300), me, excerpt);
    told := told || owner;
  end if;
  foreach person in array told loop
    perform realtime.send(jsonb_build_object('comment', cid), 'activity', 'user:' || person::text, true);
  end loop;
  perform public.comments_changed(owner, p_share, p_page);
  return cid;
end;
$$;

-- Changes the words of one's own comment.
create function public.comment_edit(p_comment uuid, p_body text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  c public.comments%rowtype;
begin
  select * into c from public.comments x where x.id = p_comment;
  if not found or c.deleted or c.author_id is distinct from auth.uid() then
    raise exception 'Only its author can change a comment.' using errcode = '42501';
  end if;
  if char_length(trim(coalesce(p_body, ''))) = 0 then
    raise exception 'Write something first.' using errcode = '22023';
  end if;
  update public.comments set body = left(p_body, 5000), edited_at = now() where id = p_comment;
  perform public.comments_changed(c.owner_id, c.share_id, c.page);
end;
$$;

-- Removes a comment: its author, or the page's owner. A thread's first comment keeps its place
-- (marked deleted) while it has answers.
create function public.comment_delete(p_comment uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  c public.comments%rowtype;
begin
  select * into c from public.comments x where x.id = p_comment;
  if not found then
    return;
  end if;
  if c.author_id is distinct from auth.uid() and c.owner_id <> auth.uid() then
    raise exception 'Only its author or the page''s owner can delete a comment.' using errcode = '42501';
  end if;
  if exists (select 1 from public.comments x where x.parent = p_comment) then
    update public.comments set deleted = true, body = '', mentions = '{}' where id = p_comment;
    delete from public.activity where comment_id = p_comment;
  else
    delete from public.comments where id = p_comment;
  end if;
  perform public.comments_changed(c.owner_id, c.share_id, c.page);
end;
$$;

-- Marks a thread resolved (or open again). Anyone who can comment on the page.
create function public.comment_resolve(p_comment uuid, p_resolved boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  c public.comments%rowtype;
  role text;
begin
  select * into c from public.comments x where x.id = p_comment and x.parent is null;
  if not found then
    raise exception 'That comment is gone.' using errcode = 'P0002';
  end if;
  if c.owner_id <> auth.uid() then
    role := case when c.share_id is null then null else public.share_role(c.share_id) end;
    if role is null or role = 'viewer' then
      raise exception 'You can only view this page.' using errcode = '42501';
    end if;
  end if;
  update public.comments set resolved_at = case when p_resolved then now() end where id = p_comment;
  perform public.comments_changed(c.owner_id, c.share_id, c.page);
end;
$$;

-- Marks activity as seen: these, or all of the caller's with null.
create function public.activity_read(p_ids uuid[])
returns void
language sql
security definer
set search_path = ''
as $$
  update public.activity set read_at = now()
  where user_id = (select auth.uid()) and read_at is null and (p_ids is null or id = any(p_ids))
$$;

do $$
declare
  f text;
begin
  foreach f in array array[
    'comment_add(uuid, uuid, text, uuid, text, uuid, text, uuid[])', 'comment_edit(uuid, text)',
    'comment_delete(uuid)', 'comment_resolve(uuid, boolean)', 'activity_read(uuid[])'
  ] loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end;
$$;
