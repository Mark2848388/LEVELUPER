import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

/// Имя Android App Widget Provider (нужно совпадать с native-классом).
const kNoteWidgetName = 'NoteWidgetProvider';
const kNoteWidgetAndroidName = 'NoteWidgetProvider';

/// Сохраняет текст быстрой заметки из виджета и обновляет UI виджета.
Future<void> saveQuickNoteFromWidget(String text) async {
  try {
    await HomeWidget.saveWidgetData<String>('quick_note_draft', text);
    await HomeWidget.updateWidget(
      name: kNoteWidgetName,
      androidName: kNoteWidgetAndroidName,
    );
  } catch (e) {
    debugPrint('saveQuickNoteFromWidget: $e');
  }
}

/// Читает черновик, который пользователь мог ввести на виджете.
Future<String?> readQuickNoteDraft() async {
  try {
    return await HomeWidget.getWidgetData<String>('quick_note_draft');
  } catch (e) {
    debugPrint('readQuickNoteDraft: $e');
    return null;
  }
}

Future<void> clearQuickNoteDraft() async {
  try {
    await HomeWidget.saveWidgetData<String>('quick_note_draft', '');
    await HomeWidget.updateWidget(
      name: kNoteWidgetName,
      androidName: kNoteWidgetAndroidName,
    );
  } catch (_) {}
}
