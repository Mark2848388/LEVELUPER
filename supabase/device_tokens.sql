-- FCM-токены устройств для push-уведомлений
create table if not exists public.device_tokens (
  user_id text not null,
  token text not null,
  platform text not null default 'android',
  updated_at timestamptz not null default now(),
  primary key (user_id, token)
);

alter table public.device_tokens enable row level security;

drop policy if exists "own tokens" on public.device_tokens;

create policy "own tokens"
  on public.device_tokens
  for all
  to authenticated
  using (auth.uid()::text = user_id)
  with check (auth.uid()::text = user_id);
