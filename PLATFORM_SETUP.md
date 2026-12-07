# Настройка платформ для заметок (фото, голос, напоминания, виджет)

После `flutter create --platforms=android,ios --org com.levelup .` добавьте права.

## Android — `android/app/src/main/AndroidManifest.xml`

Внутрь `<manifest>` (перед `<application>`):

```xml
<uses-permission android:name="android.permission.CAMERA" />
<uses-permission android:name="android.permission.RECORD_AUDIO" />
<uses-permission android:name="android.permission.READ_MEDIA_IMAGES" />
<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
<uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM" />
<uses-permission android:name="android.permission.USE_EXACT_ALARM" />
<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED" />
<uses-permission android:name="android.permission.VIBRATE" />
<!-- старые Android -->
<uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" android:maxSdkVersion="32" />
```

Внутри `<application>` для локальных уведомлений после перезагрузки (по желанию):

```xml
<receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />
<receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
    <intent-filter>
        <action android:name="android.intent.action.BOOT_COMPLETED"/>
        <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
        <action android:name="android.intent.action.QUICKBOOT_POWERON" />
        <action android:name="com.htc.intent.action.QUICKBOOT_POWERON"/>
    </intent-filter>
</receiver>
```

## iOS — `ios/Runner/Info.plist`

```xml
<key>NSCameraUsageDescription</key>
<string>Камера нужна для фото в заметках</string>
<key>NSPhotoLibraryUsageDescription</key>
<string>Галерея нужна для фото в заметках</string>
<key>NSMicrophoneUsageDescription</key>
<string>Микрофон нужен для голосовых заметок</string>
<key>UIBackgroundModes</key>
<array>
  <string>fetch</string>
  <string>remote-notification</string>
</array>
```

## Виджет на главный экран (Android)

1. Пакет `home_widget` уже в `pubspec.yaml`.
2. Создайте App Widget Provider (Kotlin/Java) с именем `NoteWidgetProvider`.
3. Layout с кнопкой «Быстрая заметка» или полем ввода.
4. При тапе открывайте приложение (deep link / intent).
5. В Flutter используйте `lib/home_note_widget.dart`:
   - `readQuickNoteDraft()` при старте — если есть текст с виджета, откройте `_noteSheet` с ним.
   - `clearQuickNoteDraft()` после сохранения.

Подробный native-код: [документация home_widget](https://pub.dev/packages/home_widget).

## Проверка

```bash
flutter pub get
flutter run
```

1. Откройте вкладку **Заметки** (центр нижней панели).
2. Создайте заметку → добавьте фото из галереи / камеры.
3. Запишите голос (нажмите «Голос» → говорите → «Стоп»).
4. Поставьте напоминание на +2 минуты → сверните приложение → должно прийти локальное уведомление.
