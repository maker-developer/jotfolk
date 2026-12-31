-- Closing what was left open.
--
-- Supabase gives anon and authenticated every privilege on a new table. Row level security held
-- everywhere but in one place: people may update their own row of `profiles`, and with the whole
-- table granted that included `plan_id` and `is_developer`, which only the server sets.

revoke insert, update, delete, truncate, references, trigger on all tables in schema public from anon, authenticated;
revoke select on all tables in schema public from anon;

-- What the app writes by itself; everything else goes through functions.
grant update (display_name, ai_model) on public.profiles to authenticated;
grant delete on public.agent_cards to authenticated;

-- A new table starts closed: its migration says who may do what.
alter default privileges for role postgres in schema public revoke all on tables from anon, authenticated;

-- Jotfolk has no guests, and AI is paid for by the platform: a session without an account can't
-- have agents work.
create function public.refuse_guests()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if exists (select 1 from auth.users u where u.id = new.owner_id and u.is_anonymous) then
    raise exception 'Sign in first.' using errcode = '42501';
  end if;
  return new;
end;
$$;
revoke execute on function public.refuse_guests() from public, anon, authenticated;
create trigger agents_refuse_guests before insert on public.agents for each row execute function public.refuse_guests();
create trigger agent_runs_refuse_guests before insert on public.agent_runs for each row execute function public.refuse_guests();

-- Closing an account walks these tables by owner.
create index if not exists agent_cards_run on public.agent_cards (run_id);
create index if not exists agent_changes_owner on public.agent_changes (owner_id);
create index if not exists agent_runs_owner on public.agent_runs (owner_id);
create index if not exists agent_steps_owner on public.agent_steps (owner_id);

-- The agents' clock leaves a line every minute: three days of them are enough.
select cron.schedule('cron-log-cleanup', '17 4 * * *', $$delete from cron.job_run_details where end_time < now() - interval '3 days'$$);

-- From when Jotfolk was being made: developer accounts put their own count back to zero. The app
-- no longer asks for it.
drop function if exists public.dev_reset_my_jot_usage();
