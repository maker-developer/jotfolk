-- Forms anyone can answer from a link, without an account.
--
-- The owner of a database turns on a form's public link in the app. The app writes what the
-- form asks (`spec`: title, description and questions, never the database's rows) and gets a
-- link with a random name. The web (see /web) shows the questions at /f/<slug> and sends the
-- answers here. Answers wait in `form_responses` until the owner's app turns each into a row
-- of the database and takes it away. Nobody can read a form's answers but its owner.

create table public.form_links (
  slug text primary key check (slug ~ '^[0-9a-f]{20}$'),
  owner_id uuid not null references auth.users (id) on delete cascade,
  database_page uuid not null,
  view uuid not null,
  spec jsonb not null check (jsonb_typeof(spec) = 'object' and pg_column_size(spec) <= 65536),
  is_open boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (owner_id, view)
);

create table public.form_responses (
  id uuid primary key default gen_random_uuid(),
  slug text not null references public.form_links (slug) on delete cascade,
  answers jsonb not null check (jsonb_typeof(answers) = 'object' and pg_column_size(answers) <= 16384),
  created_at timestamptz not null default now()
);

create index form_responses_slug on public.form_responses (slug, created_at);

alter table public.form_links enable row level security;
alter table public.form_responses enable row level security;

create policy "People read their own form links"
  on public.form_links for select to authenticated
  using (owner_id = (select auth.uid()));

create policy "People read the answers to their forms"
  on public.form_responses for select to authenticated
  using (exists (select 1 from public.form_links l where l.slug = form_responses.slug and l.owner_id = (select auth.uid())));

-- Everything else goes through the functions below.
revoke all on public.form_links, public.form_responses from anon, authenticated;
grant select on public.form_links, public.form_responses to authenticated;

-- Turns on (or updates) the public link of one of the caller's form views. Answers its slug.
-- A database someone shared with the caller isn't theirs to open to everyone.
create function public.form_publish(p_database_page uuid, p_view uuid, p_spec jsonb)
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
    raise exception 'Sign in to share a form.' using errcode = '42501';
  end if;
  if exists (select 1 from public.sync_records r where r.kind = 'page' and r.id = p_database_page and r.user_id <> uid)
     and not exists (select 1 from public.sync_records r where r.kind = 'page' and r.id = p_database_page and r.user_id = uid) then
    raise exception 'Only the database''s owner can share its form.' using errcode = '42501';
  end if;
  insert into public.form_links (slug, owner_id, database_page, view, spec)
  values (substr(replace(gen_random_uuid()::text, '-', ''), 1, 20), uid, p_database_page, p_view, p_spec)
  on conflict (owner_id, view) do update
    set spec = excluded.spec, database_page = excluded.database_page, is_open = true, updated_at = now()
  returning slug into result;
  return result;
end;
$$;

-- Closes a form's link: it stops taking answers. Answers already sent stay for the app.
create function public.form_close(p_view uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.form_links set is_open = false, updated_at = now()
  where owner_id = (select auth.uid()) and view = p_view
$$;

-- What an open form asks, for the web page. Nothing about who made it.
create function public.form_get(p_slug text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select l.spec from public.form_links l where l.slug = p_slug and l.is_open
$$;

-- Keeps one answer to an open form. Anyone with the link may answer; to keep a form from
-- being flooded, it takes at most 30 answers a minute and holds at most 500 waiting.
create function public.form_submit(p_slug text, p_answers jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (select 1 from public.form_links l where l.slug = p_slug and l.is_open) then
    raise exception 'This form isn''t taking answers.' using errcode = 'P0002';
  end if;
  if jsonb_typeof(p_answers) <> 'object' or pg_column_size(p_answers) > 16384 then
    raise exception 'The answer is too long.' using errcode = '22023';
  end if;
  if (select count(*) from public.form_responses r where r.slug = p_slug and r.created_at > now() - interval '1 minute') >= 30
     or (select count(*) from public.form_responses r where r.slug = p_slug) >= 500 then
    raise exception 'This form is busy. Try again in a moment.' using errcode = '53400';
  end if;
  insert into public.form_responses (slug, answers) values (p_slug, p_answers);
end;
$$;

-- The owner's app took these answers into its database: they leave the server.
create function public.form_take(p_ids uuid[])
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.form_responses r
  using public.form_links l
  where r.id = any(p_ids) and l.slug = r.slug and l.owner_id = (select auth.uid())
$$;

revoke execute on function public.form_publish(uuid, uuid, jsonb) from public, anon;
grant execute on function public.form_publish(uuid, uuid, jsonb) to authenticated;
revoke execute on function public.form_close(uuid) from public, anon;
grant execute on function public.form_close(uuid) to authenticated;
revoke execute on function public.form_take(uuid[]) from public, anon;
grant execute on function public.form_take(uuid[]) to authenticated;
revoke execute on function public.form_get(text) from public;
grant execute on function public.form_get(text) to anon, authenticated;
revoke execute on function public.form_submit(text, jsonb) from public;
grant execute on function public.form_submit(text, jsonb) to anon, authenticated;
