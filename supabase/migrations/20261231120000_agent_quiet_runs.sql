-- A run on its schedule that found nothing new: it stays out of the agent's chat and sends no
-- notice, so an agent never repeats the same report or disturbs the person for nothing.
alter table public.agent_runs add column if not exists quiet boolean not null default false;
