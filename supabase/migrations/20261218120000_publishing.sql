-- Publishing a page to the web.
--
-- A published page has a link with a random name (`slug`) that anyone can open, without an
-- account, to read it. The app makes the page's words and pictures into a piece of HTML and
-- keeps it in the public bucket `published` as `<slug>.html`; the web (a Cloudflare Worker,
-- see /web) shows it in a page of its own, with no scripts. Only the page's owner publishes,
-- updates and stops publishing; once it stops, the link shows that the page isn't published.

create table public.published_pages (
  page uuid not null,
  owner_id uuid not null references auth.users (id) on delete cascade,
  slug text not null unique check (slug ~ '^[0-9a-f]{20}$'),
  title text not null default '' check (char_length(title) <= 300),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (owner_id, page)
);

alter table public.published_pages enable row level security;

create policy "People read their own published pages"
  on public.published_pages for select to authenticated
  using (owner_id = (select auth.uid()));

revoke insert, update, delete on public.published_pages from anon, authenticated;
grant select on public.published_pages to authenticated;

-- The published copies: anyone reads them (that's the point); the owner writes their own.
insert into storage.buckets (id, name, public, file_size_limit)
values ('published', 'published', true, 26214400)
on conflict (id) do nothing;

create policy "Owners add their published pages"
  on storage.objects for insert to authenticated
  with check (bucket_id = 'published' and exists (
    select 1 from public.published_pages p
    where p.slug || '.html' = name and p.owner_id = (select auth.uid())));

create policy "Owners update their published pages"
  on storage.objects for update to authenticated
  using (bucket_id = 'published' and exists (
    select 1 from public.published_pages p
    where p.slug || '.html' = name and p.owner_id = (select auth.uid())));

create policy "Owners see their published pages"
  on storage.objects for select to authenticated
  using (bucket_id = 'published' and exists (
    select 1 from public.published_pages p
    where p.slug || '.html' = name and p.owner_id = (select auth.uid())));

create policy "Owners remove their published pages"
  on storage.objects for delete to authenticated
  using (bucket_id = 'published' and exists (
    select 1 from public.published_pages p
    where p.slug || '.html' = name and p.owner_id = (select auth.uid())));

-- Publishes one of the caller's pages (or notes that it changed). Answers its slug. A page
-- someone shared with the caller isn't theirs to publish.
create function public.publish_page(p_page uuid, p_title text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  result text;
begin
  if uid is null then
    raise exception 'Sign in to publish.' using errcode = '42501';
  end if;
  if exists (select 1 from public.sync_records r where r.kind = 'page' and r.id = p_page and r.user_id <> uid)
     and not exists (select 1 from public.sync_records r where r.kind = 'page' and r.id = p_page and r.user_id = uid) then
    raise exception 'Only the page''s owner can publish it.' using errcode = '42501';
  end if;
  insert into public.published_pages (page, owner_id, slug, title)
  values (p_page, uid, substr(replace(gen_random_uuid()::text, '-', ''), 1, 20), left(coalesce(p_title, ''), 300))
  on conflict (owner_id, page) do update set title = excluded.title, updated_at = now()
  returning slug into result;
  return result;
end;
$$;

-- Stops publishing one of the caller's pages. The app removes the copy first.
create function public.publish_stop(p_page uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.published_pages where owner_id = (select auth.uid()) and page = p_page
$$;

revoke execute on function public.publish_page(uuid, text) from public, anon;
grant execute on function public.publish_page(uuid, text) to authenticated;
revoke execute on function public.publish_stop(uuid) from public, anon;
grant execute on function public.publish_stop(uuid) to authenticated;
