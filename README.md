# LEVELUP — Flutter

Перенос LEVELUP с React + Vite на Flutter. Интерфейс и пользовательские сценарии сохранены в нативной мобильной структуре.

## Возможности
- Главная панель с обзором дня
- Привычки с отметками выполнения
- Цели с этапами и прогрессом
- Задачи с датой, временем и приоритетом
- **Заметки** (центр нижней панели): текст, фото, голос, локальные напоминания
  - Права и виджет: [PLATFORM_SETUP.md](PLATFORM_SETUP.md)
  - Серверные push (позже): [NOTES_AND_PUSH.md](NOTES_AND_PUSH.md)
- Шесть направлений развития
- Статистика активности
- ИИ-наставник через Cloudflare Worker (OpenAI-compatible)
- Профиль, светлая/тёмная тема
- Локальное сохранение + опциональная синхронизация с Supabase

## Запуск
```bash
flutter create --platforms=android --org com.levelup .
flutter pub get
flutter run
```

С Supabase:
```bash
flutter run \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_ANON_KEY
```

## Android APK
```bash
flutter build apk --release \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_ANON_KEY
```

## ИИ-наставник (Cloudflare)
Приложение вызывает:
`https://throbbing-grass-315c.claudebote8.workers.dev/v1/chat/completions`

Формат — OpenAI Chat Completions. В запрос уходит system-промпт с привычками, целями и задачами пользователя.

## Настройка Supabase
1. Создайте проект в Supabase.
2. Выполните SQL:

```sql
create table if not exists public.levelup_workspaces (
  id text primary key,
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

alter table public.levelup_workspaces enable row level security;

-- Для старта без Auth: разрешаем доступ по id (анонимно).
-- Позже замените на политики с auth.uid().
create policy "anon read/write by id"
  on public.levelup_workspaces
  for all
  using (true)
  with check (true);
```

3. В GitHub Actions добавьте secrets `SUPABASE_URL` и `SUPABASE_ANON_KEY`.
4. Никогда не добавляйте `service_role` key в мобильное приложение.

По умолчанию приложение работает автономно (SharedPreferences). Если заданы `SUPABASE_URL` и `SUPABASE_ANON_KEY`, workspace синхронизируется в таблицу `levelup_workspaces` по стабильному `workspaceId` на устройстве.

## GitHub Actions
Workflow `.github/workflows/flutter-ci.yml` запускается при push и pull request: `flutter analyze`, `flutter test` и сборка release APK с передачей dart-define. APK прикрепляется к успешному запуску как artifact.
