-- Each agent's own card on Home: what its task leaves to glance at (a short summary, a few
-- figures, a list of what's pending), kept current by the agent each time it works, without
-- making a page for it. One card per agent; the agent replaces it whole (set_home_card) or
-- takes it away (clear_home_card). Only the agents function writes cards; the person reads
-- theirs and may take one off Home (the agent puts it back the next time it sets it).

create table public.agent_cards (
  agent_id uuid primary key references public.agents (id) on delete cascade,
  owner_id uuid not null references auth.users (id) on delete cascade,
  title text not null check (char_length(title) between 1 and 80),
  -- A few sentences, light Markdown.
  body text not null default '' check (char_length(body) <= 1200),
  -- Up to 4 figures: [{"label": "Pendientes", "value": "3", "note": "+1"}].
  figures jsonb not null default '[]'::jsonb check (jsonb_typeof(figures) = 'array' and jsonb_array_length(figures) <= 4),
  -- Up to 8 lines: [{"text": "Llamar al banco", "detail": "hoy", "done": false}].
  items jsonb not null default '[]'::jsonb check (jsonb_typeof(items) = 'array' and jsonb_array_length(items) <= 8),
  -- A page the card opens, when its content lives in one.
  page uuid,
  run_id uuid references public.agent_runs (id) on delete set null,
  updated_at timestamptz not null default now()
);
create index agent_cards_owner on public.agent_cards (owner_id, updated_at desc);

alter table public.agent_cards enable row level security;
create policy "People read their agents' cards" on public.agent_cards for select to authenticated
  using (owner_id = (select auth.uid()));
create policy "People take their agents' cards off Home" on public.agent_cards for delete to authenticated
  using (owner_id = (select auth.uid()));

revoke all on public.agent_cards from anon, authenticated;
grant select, delete on public.agent_cards to authenticated;
grant all on public.agent_cards to service_role;
