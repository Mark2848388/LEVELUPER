-- Workspace JSON used by the current Flutter application.
-- Each authenticated user can only read/write their own row.
create table if not exists public.levelup_workspaces (
  id uuid primary key references auth.users(id) on delete cascade,
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

create index if not exists levelup_workspaces_updated_at_idx
  on public.levelup_workspaces (updated_at desc);

alter table public.levelup_workspaces enable row level security;
revoke all on table public.levelup_workspaces from anon;
grant select, insert, update, delete on table public.levelup_workspaces to authenticated;

drop policy if exists "Users can read their own workspace" on public.levelup_workspaces;
drop policy if exists "Users can create their own workspace" on public.levelup_workspaces;
drop policy if exists "Users can update their own workspace" on public.levelup_workspaces;
drop policy if exists "Users can delete their own workspace" on public.levelup_workspaces;

create policy "Users can read their own workspace"
  on public.levelup_workspaces for select to authenticated
  using ((select auth.uid()) = id);
create policy "Users can create their own workspace"
  on public.levelup_workspaces for insert to authenticated
  with check ((select auth.uid()) = id);
create policy "Users can update their own workspace"
  on public.levelup_workspaces for update to authenticated
  using ((select auth.uid()) = id)
  with check ((select auth.uid()) = id);
create policy "Users can delete their own workspace"
  on public.levelup_workspaces for delete to authenticated
  using ((select auth.uid()) = id);
