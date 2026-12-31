-- The model the person picks for Jot and all their agents, by its short name (see
-- supabase/functions/_shared/models.ts). None is the first one there is. The keys are the
-- platform's and live in the functions' secrets, never here.
alter table public.profiles add column if not exists ai_model text
  constraint profiles_ai_model_check check (ai_model is null or ai_model in ('luna', 'haiku', 'sonnet', 'opus'));
comment on column public.profiles.ai_model is 'The model for Jot and the agents, picked in the app''s settings.';
grant update (ai_model) on public.profiles to authenticated;
