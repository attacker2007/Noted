import 'package:noted_flutter/state/app_settings.dart';

/// Web/non-IO fallback delegating to an in-memory [AppSettingsStore].
class DirectoryAppSettingsStore implements AppSettingsStore {
  DirectoryAppSettingsStore(this.directoryPath);

  final String directoryPath;
  final MemoryAppSettingsStore _delegate = MemoryAppSettingsStore();

  @override
  Future<AppSettings?> loadSettings() => _delegate.loadSettings();

  @override
  Future<void> saveSettings(AppSettings settings) =>
      _delegate.saveSettings(settings);
}
