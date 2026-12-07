-- Данные каждого пользователя хранятся в строке с id = auth.uid().
create table if not exists public.levelup_workspaces (
  id text primary key,
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

alter table public.levelup_workspaces enable row level security;

-- Старая открытая политика: любой мог читать и менять чужие данные.
drop policy if exists "anon read/write by id" on public.levelup_workspaces;
drop policy if exists "own workspace" on public.levelup_workspaces;

create policy "own workspace"
  on public.levelup_workspaces
  for all
  to authenticated
  using (auth.uid()::text = id)
  with check (auth.uid()::text = id);
