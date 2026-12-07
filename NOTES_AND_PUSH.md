# Заметки + реальные Push-уведомления (полный план)

В код уже добавлен раздел **Заметки**:
- отдельная вкладка (в «Ещё» и в NavigationRail)
- создание / редактирование / закрепление
- поле для напоминания (дата + время)
- заготовки под фото и голос
- сохранение в локальное хранилище + синхронизация в Supabase (`data.notes`)

Ниже — пошаговая инструкция, как довести всё до продакшена: медиа, локальные напоминания, **реальные push через сервер**.

---

## 0. Подготовка проекта

```bash
cd LeVELUP
flutter create --platforms=android,ios --org com.levelup .
flutter pub get
```

### Рекомендуемые зависимости (`pubspec.yaml`)

```yaml
dependencies:
  # уже есть
  shared_preferences: ^2.3.2
  supabase_flutter: ^2.8.0
  http: ^1.2.2
  uuid: ^4.5.1

  # заметки + медиа
  image_picker: ^1.1.2
  path_provider: ^2.1.4
  path: ^1.9.0
  record: ^5.1.2          # голосовые заметки
  just_audio: ^0.9.40     # воспроизведение

  # локальные уведомления (работают без интернета)
  flutter_local_notifications: ^18.0.1
  timezone: ^0.9.4
  flutter_timezone: ^3.0.1

  # виджет на главный экран
  home_widget: ^0.6.0

  # push (Firebase Cloud Messaging)
  firebase_core: ^3.8.0
  firebase_messaging: ^15.1.5
```

После добавления:

```bash
flutter pub get
```

---

## 1. Модель заметки (уже в коде)

```json
{
  "id": "1733...",
  "title": "Идея для проекта",
  "body": "Текст…",
  "pinned": false,
  "reminderAt": "2026-12-08T14:30:00.000Z",
  "photos": ["/data/user/.../note_abc.jpg"],
  "voice": ["/data/user/.../note_abc.m4a"],
  "createdAt": "...",
  "updatedAt": "..."
}
```

Список лежит в `notes` внутри `levelup_workspaces.data` (Supabase) и в SharedPreferences.

---

## 2. Фото и голосовые заметки

### 2.1 Права (Android)

`android/app/src/main/AndroidManifest.xml`:

```xml
<uses-permission android:name="android.permission.CAMERA" />
<uses-permission android:name="android.permission.RECORD_AUDIO" />
<uses-permission android:name="android.permission.READ_MEDIA_IMAGES" />
<!-- для старых Android -->
<uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" android:maxSdkVersion="32" />
```

iOS — `Info.plist`:

```xml
<key>NSCameraUsageDescription</key>
<string>Нужен доступ к камере для фото в заметках</string>
<key>NSPhotoLibraryUsageDescription</key>
<string>Нужен доступ к фото для вложений</string>
<key>NSMicrophoneUsageDescription</key>
<string>Нужен микрофон для голосовых заметок</string>
```

### 2.2 Выбор фото

```dart
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'dart:io';

Future<String?> pickAndSavePhoto() async {
  final x = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85);
  if (x == null) return null;
  final dir = await getApplicationDocumentsDirectory();
  final name = 'note_${DateTime.now().millisecondsSinceEpoch}${p.extension(x.path)}';
  final dest = File(p.join(dir.path, name));
  await File(x.path).copy(dest.path);
  return dest.path;
}
```

В `_noteSheet` вместо `_toast(...)` вызовите `pickAndSavePhoto()` и добавьте путь в `photos`.

### 2.3 Голосовая запись

```dart
import 'package:record/record.dart';

final recorder = AudioRecorder();

Future<String?> startVoiceNote() async {
  if (!await recorder.hasPermission()) return null;
  final dir = await getApplicationDocumentsDirectory();
  final path = p.join(dir.path, 'note_${DateTime.now().millisecondsSinceEpoch}.m4a');
  await recorder.start(const RecordConfig(encoder: AudioEncoder.aacLc), path: path);
  return path; // сохраните путь, остановите позже
}

Future<void> stopVoiceNote() async {
  await recorder.stop();
}
```

Воспроизведение — `just_audio`.

### 2.4 (Опционально) Загрузка в Supabase Storage

1. Создайте bucket `notes-media` (private или public).
2. При сохранении заметки:

```dart
final bytes = await File(localPath).readAsBytes();
final storagePath = '${userId}/${noteId}/${p.basename(localPath)}';
await Supabase.instance.client.storage.from('notes-media').uploadBinary(storagePath, bytes);
final url = Supabase.instance.client.storage.from('notes-media').getPublicUrl(storagePath);
// сохраняйте url вместо локального пути, если нужна синхронизация между устройствами
```

---

## 3. Локальные напоминания (обязательный слой)

Работают даже без интернета и когда приложение закрыто.

### 3.1 Инициализация

В `main.dart` после `WidgetsFlutterBinding.ensureInitialized()`:

```dart
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter_timezone/flutter_timezone.dart';

final fln = FlutterLocalNotificationsPlugin();

Future<void> initLocalNotifications() async {
  tz.initializeTimeZones();
  final name = await FlutterTimezone.getLocalTimezone();
  tz.setLocalLocation(tz.getLocation(name));

  const android = AndroidInitializationSettings('@mipmap/ic_launcher');
  const ios = DarwinInitializationSettings();
  await fln.initialize(
    const InitializationSettings(android: android, iOS: ios),
    onDidReceiveNotificationResponse: (r) {
      // можно открыть конкретную заметку по payload
    },
  );

  // Android 13+
  await fln.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
      ?.requestNotificationsPermission();
}
```

### 3.2 Планирование

```dart
Future<void> scheduleNoteReminder({
  required int id,          // hash от note.id
  required String title,
  required String body,
  required DateTime when,
}) async {
  await fln.zonedSchedule(
    id,
    title.isEmpty ? 'Напоминание' : title,
    body.isEmpty ? 'Открой заметку в LEVELUP' : body,
    tz.TZDateTime.from(when, tz.local),
    const NotificationDetails(
      android: AndroidNotificationDetails(
        'notes_reminders',
        'Напоминания по заметкам',
        channelDescription: 'Напоминания, привязанные к заметкам',
        importance: Importance.high,
        priority: Priority.high,
      ),
      iOS: DarwinNotificationDetails(),
    ),
    androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
    uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
    payload: 'note:$id',
  );
}
```

При сохранении заметки с `reminderAt` вызывайте `scheduleNoteReminder`.  
При удалении / изменении — `fln.cancel(id)`.

**Важно:** на Android 12+ для точных будильников нужно разрешение `SCHEDULE_EXACT_ALARM` / `USE_EXACT_ALARM`.

---

## 4. Реальные Push-уведомления через сервер (FCM + Supabase)

Локальные уведомления не доставят сообщение, если пользователь переустановил приложение, сменил устройство или вы хотите слать push с сервера (например, «друг поделился целью»). Для этого нужен **FCM + сервер**.

### Архитектура

```
[Flutter] ── сохраняет FCM token ──► [Supabase: device_tokens]
[Flutter] ── сохраняет note.reminderAt ──► [levelup_workspaces.data]
                                                      │
                                    cron / Edge Function (каждую минуту)
                                                      │
                                                      ▼
                                         [Firebase Cloud Messaging]
                                                      │
                                                      ▼
                                                 [Устройство]
```

### Шаг 1. Firebase-проект

1. Зайдите на [Firebase Console](https://console.firebase.google.com/) → Create project.
2. Добавьте Android-приложение (`com.levelup.levelup` или ваш package).
3. Скачайте `google-services.json` → положите в `android/app/`.
4. (Опционально) iOS: `GoogleService-Info.plist` → `ios/Runner/`.
5. В Project settings → Service accounts → Generate new private key → JSON-файл (нужен только на сервере).

### Шаг 2. Android-конфиг

`android/settings.gradle` / `build.gradle` — подключите Google services plugin (стандартная инструкция FlutterFire).

`android/app/build.gradle`:

```gradle
apply plugin: 'com.google.gms.google-services'
```

Минимальный SDK ≥ 21.

### Шаг 3. Клиент: получение и сохранение токена

```dart
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

Future<void> initPush() async {
  await Firebase.initializeApp();
  final messaging = FirebaseMessaging.instance;

  await messaging.requestPermission(alert: true, badge: true, sound: true);

  final token = await messaging.getToken();
  if (token != null && supabaseReady && userId != null) {
    await Supabase.instance.client.from('device_tokens').upsert({
      'user_id': userId,
      'token': token,
      'platform': Platform.isIOS ? 'ios' : 'android',
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  // обновление токена
  messaging.onTokenRefresh.listen((t) async {
    // тот же upsert
  });

  // foreground
  FirebaseMessaging.onMessage.listen((m) {
    // показать локальное уведомление через fln
  });
}
```

Вызывайте `initPush()` после логина (когда известен `userId`).

### Шаг 4. Таблица токенов в Supabase

```sql
create table if not exists public.device_tokens (
  user_id text not null,
  token text not null,
  platform text not null default 'android',
  updated_at timestamptz not null default now(),
  primary key (user_id, token)
);

alter table public.device_tokens enable row level security;

create policy "own tokens"
  on public.device_tokens
  for all
  to authenticated
  using (auth.uid()::text = user_id)
  with check (auth.uid()::text = user_id);
```

### Шаг 5. Edge Function для отправки push

Создайте функцию `send-push` (Supabase CLI):

```bash
supabase functions new send-push
```

`supabase/functions/send-push/index.ts` (Deno):

```ts
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const FCM_URL = "https://fcm.googleapis.com/v1/projects/YOUR_PROJECT_ID/messages:send";

Deno.serve(async (req) => {
  const { user_id, title, body, data } = await req.json();

  const supabase = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );

  const { data: tokens } = await supabase
    .from("device_tokens")
    .select("token")
    .eq("user_id", user_id);

  if (!tokens?.length) {
    return new Response(JSON.stringify({ ok: false, reason: "no tokens" }), { status: 200 });
  }

  // Получите access_token Google через service account (JWT)
  const accessToken = await getGoogleAccessToken(); // реализуйте через google-auth или готовый helper

  const results = [];
  for (const { token } of tokens) {
    const res = await fetch(FCM_URL, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${accessToken}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        message: {
          token,
          notification: { title, body },
          data: data ?? {},
          android: { priority: "high" },
          apns: { payload: { aps: { sound: "default" } } },
        },
      }),
    });
    results.push(await res.json());
  }

  return new Response(JSON.stringify({ ok: true, results }), {
    headers: { "Content-Type": "application/json" },
  });
});
```

Секреты:

```bash
supabase secrets set FIREBASE_SERVICE_ACCOUNT='{"type":"service_account",...}'
```

(Или используйте HTTP API FCM Legacy с server key — проще для старта, но deprecated.)

### Шаг 6. Cron для напоминаний по заметкам

Вариант A — **pg_cron** + вызов Edge Function:

```sql
-- псевдокод: раз в минуту выбираем заметки с reminderAt в ближайшие 60 сек
-- и вызываем net.http_post на Edge Function
```

Вариант B — **Cloudflare Worker / внешний cron** (у вас уже есть Worker):

1. Worker каждую минуту:
   - читает из Supabase все workspace, где в `data.notes[]` есть `reminderAt` ≈ now
   - для каждого вызывает `send-push` с `user_id = workspace.id`
2. Чтобы не слать дважды — добавьте в заметку флаг `reminderSent: true` после отправки.

Минимальный Worker-псевдокод:

```js
export default {
  async scheduled(event, env, ctx) {
    const sb = createClient(env.SUPABASE_URL, env.SUPABASE_SERVICE_ROLE);
    const { data: rows } = await sb.from("levelup_workspaces").select("id, data");
    const now = Date.now();
    for (const row of rows ?? []) {
      const notes = row.data?.notes ?? [];
      for (const n of notes) {
        if (!n.reminderAt || n.reminderSent) continue;
        const t = new Date(n.reminderAt).getTime();
        if (t <= now && t > now - 60_000) {
          await fetch(env.SEND_PUSH_URL, {
            method: "POST",
            headers: { "Content-Type": "application/json", Authorization: `Bearer ${env.FN_SECRET}` },
            body: JSON.stringify({
              user_id: row.id,
              title: n.title || "Напоминание",
              body: n.body?.slice(0, 120) || "Открой заметку в LEVELUP",
              data: { noteId: n.id },
            }),
          });
          n.reminderSent = true;
        }
      }
      // upsert обратно
    }
  },
};
```

### Шаг 7. Тестирование push

1. Установите release/debug APK на реальное устройство (эмулятор часто не получает FCM).
2. Войдите в аккаунт → токен должен появиться в `device_tokens`.
3. Вручную вызовите Edge Function:

```bash
curl -X POST 'https://YOUR_PROJECT.supabase.co/functions/v1/send-push' \
  -H "Authorization: Bearer YOUR_ANON_OR_SERVICE_KEY" \
  -H "Content-Type: application/json" \
  -d '{"user_id":"UUID","title":"Тест","body":"Привет из сервера"}'
```

4. Уведомление должно прийти даже если приложение свёрнуто/убито.

---

## 5. Виджет на главный экран (быстрая запись)

Пакет: `home_widget`.

### Android

1. Создайте `android/app/src/main/kotlin/.../NoteWidgetProvider.kt` (или Java).
2. Layout XML с кнопкой / EditText.
3. В Flutter:

```dart
await HomeWidget.saveWidgetData('quick_note', text);
await HomeWidget.updateWidget(name: 'NoteWidgetProvider');
```

4. При нажатии на виджет — deep link / intent открывает приложение на `_noteSheet`.

Документация пакета покрывает оба платформы. На iOS интерактивность ограничена (WidgetKit).

---

## 6. Порядок внедрения (рекомендуемый)

| # | Что | Время | Результат |
|---|-----|-------|-----------|
| 1 | Заметки UI + сохранение (уже сделано) | — | Можно писать текст и ставить reminderAt |
| 2 | `flutter_local_notifications` + timezone | 1–2 ч | Напоминания работают локально |
| 3 | `image_picker` + `path_provider` | 1 ч | Фото в заметках |
| 4 | `record` + `just_audio` | 1–2 ч | Голосовые заметки |
| 5 | Firebase + `firebase_messaging` + таблица `device_tokens` | 2–3 ч | Токены на сервере |
| 6 | Edge Function `send-push` | 2–4 ч | Можно слать push вручную |
| 7 | Cron / Worker по `reminderAt` | 2–3 ч | Автоматические push по напоминаниям |
| 8 | `home_widget` | 3–6 ч | Виджет быстрой записи |
| 9 | Supabase Storage для медиа | 1–2 ч | Медиа между устройствами |

---

## 7. Безопасность

- **Никогда** не кладите Firebase service account / `service_role` key в мобильное приложение.
- RLS на `device_tokens` и `levelup_workspaces` — только свой `user_id`.
- Edge Function принимает запросы только с секретом или от service role.
- Для медиа в Storage — policy «только владелец».

---

## 8. Что уже работает в текущем коде

- Вкладка «Заметки» (Ещё → Заметки, NavigationRail, FAB).
- Создание / редактирование / удаление / закрепление.
- Поле напоминания (дата + время) → пишется в `reminderAt`.
- Кнопки «Фото» и «Голос» — заглушки с подсказкой (подключаются по инструкции выше).
- Данные сохраняются локально и в Supabase вместе с остальным workspace.
- Карточки заметок на главном экране.

Дальше по плану выше вы получаете полноценные локальные + серверные push и медиа.
