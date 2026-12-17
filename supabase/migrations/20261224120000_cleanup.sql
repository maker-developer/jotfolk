-- Cleanup and tuning, from the database advisors and a review of what the app still calls.
--
-- - sync_push and sync_push_v2: every build pushes through sync_push_v3 (sharing).
-- - Foreign keys without an index: activity.comment_id, comments.author_id, comments.parent.
-- - sync_records had two read policies, so Postgres ran both on every pull; one policy now.
-- - share_departures gets a primary key: (share_id, seq), seq comes from sync_seq so it is
--   unique, and the key also serves the pull by share, so the old index goes.

drop function if exists public.sync_push(jsonb, text);
drop function if exists public.sync_push_v2(jsonb, text);

create index if not exists activity_comment_idx on public.activity (comment_id);
create index if not exists comments_author_idx on public.comments (author_id);
create index if not exists comments_parent_idx on public.comments (parent);

drop policy "People read their own records" on public.sync_records;
drop policy "Members read shared records" on public.sync_records;
create policy "People read their own and shared records"
  on public.sync_records for select to authenticated
  using (
    user_id = (select auth.uid())
    or (share_id is not null and share_id in (select public.my_member_share_ids()))
  );

alter table public.share_departures add primary key (share_id, seq);
drop index if exists public.share_departures_share_seq_idx;
