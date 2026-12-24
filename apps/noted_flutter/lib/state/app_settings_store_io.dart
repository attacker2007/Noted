import 'dart:convert';
import 'dart:io';

import 'package:noted_flutter/state/app_settings.dart';

/// File-system [AppSettingsStore] writing `<directoryPath>/settings.json`
/// atomically via a temporary file and rename.
class DirectoryAppSettingsStore implements AppSettingsStore {
  DirectoryAppSettingsStore(this.directoryPath);

  final String directoryPath;

  static const String settingsFileName = 'settings.json';
  Future<void> _pendingWrite = Future<void>.value();

  @override
  Future<AppSettings?> loadSettings() async {
    final file = File(_settingsPath());
    if (!file.existsSync()) return null;
    try {
      final raw = await file.readAsString(encoding: utf8);
      final decoded = jsonDecode(raw);
      if (decoded is! Map<Object?, Object?>) return null;
      final map = <String, Object?>{};
      decoded.forEach((key, value) {
        if (key is String) map[key] = value;
      });
      return AppSettings.fromJson(map);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> saveSettings(AppSettings settings) {
    final encoded =
        const JsonEncoder.withIndent('  ').convert(settings.toJson());
    final next = _pendingWrite.then((_) async {
      final dir = Directory(directoryPath);
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      final target = File(_settingsPath());
      final temp = File('${target.path}.tmp');
      await temp.writeAsString(encoded, encoding: utf8, flush: true);
      if (target.existsSync()) {
        target.deleteSync();
      }
      await temp.rename(target.path);
    });
    _pendingWrite = next.then<void>((_) {}, onError: (_) {});
    return next;
  }

  String _settingsPath() {
    final sep = Platform.pathSeparator;
    final trimmed = directoryPath.replaceAll(RegExp(r'[\\/]+$'), '');
    return '$trimmed$sep$settingsFileName';
  }
}
