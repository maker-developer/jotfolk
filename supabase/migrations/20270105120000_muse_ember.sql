-- Muse Ember, Meta's, among the models there are to pick (see supabase/functions/_shared/models.ts).
-- It's the one there is without a choice, as soon as the functions have META_API_KEY.
alter table public.profiles drop constraint if exists profiles_ai_model_check;
alter table public.profiles add constraint profiles_ai_model_check
  check (ai_model is null or ai_model in ('ember', 'luna', 'haiku', 'sonnet', 'opus'));
