-- Agents' Home cards get links: the web pages a bulletin points to (each news story, article,
-- video), shown as previews the person swipes through inside the card and taps to read.

alter table public.agent_cards
  -- Up to 10: [{"url": "https://…", "title": "…", "text": "…", "source": "El País", "image": "https://…"}].
  add column links jsonb not null default '[]'::jsonb
    check (jsonb_typeof(links) = 'array' and jsonb_array_length(links) <= 10);
