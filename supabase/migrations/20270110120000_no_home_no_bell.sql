-- Jotfolk: Home, its widgets and the bell are gone from the app, and with them what the server kept
-- only for them: the agents' cards and everyone's activity. Comments stay in their pages, and a
-- project shared with someone is simply among theirs.
--
-- This erases both tables for good. Put the `agents` function of the same change up first: the one
-- before it still writes cards.

-- Adds a comment to a page (of `p_share`, or one of the caller's own with null), or an answer
-- to one (`p_parent`). `p_page_title` was for the bell: apps still send it.
create or replace function public.comment_add(p_share uuid, p_page uuid, p_page_title text, p_block uuid, p_quote text,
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
  named uuid[] := '{}';
  person uuid;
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

  -- The people it names who can see the page; nobody else counts.
  foreach person in array coalesce(p_mentions, '{}') loop
    if person <> uid and not person = any(named)
       and (person = owner or (p_share is not null and exists (
         select 1 from public.share_members m where m.share_id = p_share and m.user_id = person))) then
      named := named || person;
    end if;
  end loop;
  update public.comments set mentions = named where id = cid;
  perform public.comments_changed(owner, p_share, p_page);
  return cid;
end;
$$;

-- Removes a comment: its author, or the page's owner. A thread's first comment keeps its place
-- (marked deleted) while it has answers.
create or replace function public.comment_delete(p_comment uuid)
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
  else
    delete from public.comments where id = p_comment;
  end if;
  perform public.comments_changed(c.owner_id, c.share_id, c.page);
end;
$$;

drop function public.assign_notify(uuid, uuid, text, text, uuid[]);
drop function public.activity_read(uuid[]);
drop table public.activity;
drop table public.agent_cards;
