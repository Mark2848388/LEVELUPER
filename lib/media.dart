import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

final _picker = ImagePicker();
final _recorder = AudioRecorder();

/// Сохраняет фото из галереи или камеры в documents и возвращает путь.
Future<String?> pickAndSavePhoto({bool fromCamera = false}) async {
  try {
    final x = await _picker.pickImage(
      source: fromCamera ? ImageSource.camera : ImageSource.gallery,
      imageQuality: 85,
      maxWidth: 1920,
    );
    if (x == null) return null;
    final dir = await getApplicationDocumentsDirectory();
    final notesDir = Directory(p.join(dir.path, 'notes_media'));
    if (!await notesDir.exists()) await notesDir.create(recursive: true);
    final name = 'photo_${DateTime.now().millisecondsSinceEpoch}${p.extension(x.path).isEmpty ? '.jpg' : p.extension(x.path)}';
    final dest = File(p.join(notesDir.path, name));
    await File(x.path).copy(dest.path);
    return dest.path;
  } catch (e) {
    debugPrint('pickAndSavePhoto failed: $e');
    return null;
  }
}

bool _recording = false;
String? _currentVoicePath;

bool get isRecordingVoice => _recording;

/// Начинает запись голосовой заметки. Возвращает путь будущего файла.
Future<String?> startVoiceRecording() async {
  try {
    if (!await _recorder.hasPermission()) return null;
    if (_recording) await stopVoiceRecording();
    final dir = await getApplicationDocumentsDirectory();
    final notesDir = Directory(p.join(dir.path, 'notes_media'));
    if (!await notesDir.exists()) await notesDir.create(recursive: true);
    final path = p.join(notesDir.path, 'voice_${DateTime.now().millisecondsSinceEpoch}.m4a');
    await _recorder.start(const RecordConfig(encoder: AudioEncoder.aacLc), path: path);
    _recording = true;
    _currentVoicePath = path;
    return path;
  } catch (e) {
    debugPrint('startVoiceRecording failed: $e');
    _recording = false;
    _currentVoicePath = null;
    return null;
  }
}

/// Останавливает запись. Возвращает путь к файлу или null, если запись не удалась.
Future<String?> stopVoiceRecording() async {
  try {
    if (!_recording) return null;
    final path = await _recorder.stop();
    _recording = false;
    final result = path ?? _currentVoicePath;
    _currentVoicePath = null;
    if (result != null && await File(result).exists()) {
      final len = await File(result).length();
      if (len < 200) {
        // слишком короткая запись
        await File(result).delete();
        return null;
      }
      return result;
    }
    return null;
  } catch (e) {
    debugPrint('stopVoiceRecording failed: $e');
    _recording = false;
    _currentVoicePath = null;
    return null;
  }
}

Future<void> deleteMediaFile(String path) async {
  try {
    final f = File(path);
    if (await f.exists()) await f.delete();
  } catch (_) {}
}
