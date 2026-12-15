-- Sync numbers never go back.
--
-- Devices pull "what changed after the last seq I saw". On 15 Dec the sequence fell below
-- numbers already handed out, so new changes got old numbers and devices skipped them.
-- This trigger checks every number before it is stored: if it is not above the highest one
-- already used (records and departures), it moves the sequence past that and takes a fresh
-- number, so the change is still seen. A warning goes to the database log when it happens.

create index if not exists sync_records_seq_idx on public.sync_records (seq);
create index if not exists share_departures_seq_idx on public.share_departures (seq);

create function public.sync_seq_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  floor_seq bigint;
begin
  select greatest(
           coalesce((select max(seq) from public.sync_records), 0),
           coalesce((select max(seq) from public.share_departures), 0))
    into floor_seq;
  if new.seq <= floor_seq then
    raise warning 'sync_seq was behind (% <= %); moved it forward', new.seq, floor_seq;
    perform setval('public.sync_seq', greatest(floor_seq, (select last_value from public.sync_seq)));
    new.seq := nextval('public.sync_seq');
  end if;
  return new;
end;
$$;

revoke execute on function public.sync_seq_guard() from public, anon, authenticated;

create trigger sync_records_seq_guard
  before insert or update of seq on public.sync_records
  for each row execute function public.sync_seq_guard();

create trigger share_departures_seq_guard
  before insert on public.share_departures
  for each row execute function public.sync_seq_guard();
