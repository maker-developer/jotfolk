-- Being assigned a row of a shared database becomes activity for that person: their bell in
-- the app, and the live "activity" signal so it shows at once.
--
-- Activity so far always came from a comment. An assignment has none, so `comment_id` may be
-- empty now and the kind says what happened. Older apps skip rows without a comment.

alter table public.activity alter column comment_id drop not null;

alter table public.activity drop constraint activity_kind_check;
alter table public.activity add constraint activity_kind_check
  check (kind in ('mention', 'reply', 'comment', 'assigned'));
alter table public.activity add constraint activity_comment_kinds
  check (kind = 'assigned' or comment_id is not null);

-- Tells people they were given a row of a shared page. `p_row`: the row's page id;
-- `p_row_title`: its title; `p_database_title`: the database it is in, shown under it.
-- Only someone who can edit the share can assign, and only people in it (or its owner) are
-- told; never the caller. A notice not yet seen for the same row is renewed, not repeated.
create function public.assign_notify(p_share uuid, p_row uuid, p_row_title text, p_database_title text, p_people uuid[])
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
  if role is null or role not in ('editor', 'owner') then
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

revoke execute on function public.assign_notify(uuid, uuid, text, text, uuid[]) from public, anon;
grant execute on function public.assign_notify(uuid, uuid, text, text, uuid[]) to authenticated;
