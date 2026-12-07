create table if not exists public.levelup_workspaces (
  id text primary key,
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

alter table public.levelup_workspaces enable row level security;

drop policy if exists "anon read/write by id" on public.levelup_workspaces;

create policy "anon read/write by id"
  on public.levelup_workspaces
  for all
  using (true)
  with check (true);
