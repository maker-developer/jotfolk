-- Jotfolk: accounts, plans and Jot's daily allowance.
-- Every table has row level security. People read only their own rows; usage is written
-- only by the server (the `jot` edge function, with the secret key), never by the app.

-- Plans and their daily allowance for Jot, in tokens (input + output, as Gemini counts them).
create table public.plans (
  id text primary key,
  name text not null,
  daily_jot_tokens integer not null check (daily_jot_tokens >= 0),
  created_at timestamptz not null default now()
);
comment on table public.plans is 'Jotfolk plans and their daily Jot allowance. Guests (anonymous sessions) use the guest row.';

insert into public.plans (id, name, daily_jot_tokens) values
  ('guest', 'Guest', 100000),
  ('free', 'Free', 300000),
  ('plus', 'Plus', 3000000);

alter table public.plans enable row level security;
create policy "Plans are readable by signed-in people"
  on public.plans for select to authenticated using (true);
grant select on public.plans to authenticated;

-- One profile per person, made when the account is created.
create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text check (char_length(display_name) <= 80),
  plan_id text not null default 'free' references public.plans (id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
comment on table public.profiles is 'One row per Jotfolk account. plan_id is changed only by the server.';
create index profiles_plan_id_idx on public.profiles (plan_id);

alter table public.profiles enable row level security;
create policy "People read their own profile"
  on public.profiles for select to authenticated using ((select auth.uid()) = id);
create policy "People update their own profile"
  on public.profiles for update to authenticated
  using ((select auth.uid()) = id) with check ((select auth.uid()) = id);
-- Only the display name can be changed from the app; the plan cannot.
grant select on public.profiles to authenticated;
grant update (display_name) on public.profiles to authenticated;

create function public.touch_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

create trigger profiles_touch_updated_at
  before update on public.profiles
  for each row execute function public.touch_updated_at();

create function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id) values (new.id) on conflict (id) do nothing;
  return new;
end;
$$;
revoke execute on function public.handle_new_user() from public, anon, authenticated;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- Jot's usage per person and UTC day.
create table public.jot_usage (
  user_id uuid not null references auth.users (id) on delete cascade,
  day date not null,
  input_tokens bigint not null default 0 check (input_tokens >= 0),
  output_tokens bigint not null default 0 check (output_tokens >= 0),
  requests integer not null default 0 check (requests >= 0),
  updated_at timestamptz not null default now(),
  primary key (user_id, day)
);
comment on table public.jot_usage is 'Tokens Jot used per person and UTC day. Written only by the jot edge function.';

alter table public.jot_usage enable row level security;
create policy "People read their own Jot usage"
  on public.jot_usage for select to authenticated using ((select auth.uid()) = user_id);
grant select on public.jot_usage to authenticated;

-- What a person may still use today. Server only.
create function public.jot_allowance(p_user uuid, p_is_guest boolean)
returns table (plan_id text, daily_limit integer, used bigint, remaining bigint)
language sql
stable
security definer
set search_path = ''
as $$
  with plan as (
    select p.id, p.daily_jot_tokens
    from public.plans p
    where p.id = case
      when p_is_guest then 'guest'
      else coalesce((select pr.plan_id from public.profiles pr where pr.id = p_user), 'free')
    end
  ), spent as (
    select coalesce(sum(u.input_tokens + u.output_tokens), 0)::bigint as used
    from public.jot_usage u
    where u.user_id = p_user and u.day = (now() at time zone 'utc')::date
  )
  select plan.id, plan.daily_jot_tokens, spent.used, greatest(plan.daily_jot_tokens - spent.used, 0)
  from plan, spent;
$$;

-- Adds one answer's tokens to today's row. Server only.
create function public.record_jot_usage(p_user uuid, p_input bigint, p_output bigint)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.jot_usage as u (user_id, day, input_tokens, output_tokens, requests)
  values (p_user, (now() at time zone 'utc')::date, greatest(p_input, 0), greatest(p_output, 0), 1)
  on conflict (user_id, day) do update
    set input_tokens = u.input_tokens + excluded.input_tokens,
        output_tokens = u.output_tokens + excluded.output_tokens,
        requests = u.requests + 1,
        updated_at = now();
$$;

revoke execute on function public.jot_allowance(uuid, boolean) from public, anon, authenticated;
revoke execute on function public.record_jot_usage(uuid, bigint, bigint) from public, anon, authenticated;
grant execute on function public.jot_allowance(uuid, boolean) to service_role;
grant execute on function public.record_jot_usage(uuid, bigint, bigint) to service_role;
