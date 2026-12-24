import 'dart:io';
import 'dart:typed_data';

String get platformPathSeparator => Platform.pathSeparator;

String? platformFallbackTempPath() {
  try {
    final sep = Platform.pathSeparator;
    return '${Directory.systemTemp.path}${sep}noted_local_library';
  } catch (_) {
    return null;
  }
}

Future<Uint8List?> platformReadFileBytes(String path) async {
  try {
    final file = File(path);
    if (!file.existsSync()) return null;
    return await file.readAsBytes();
  } catch (_) {
    return null;
  }
}

Future<void> platformWriteFileBytesIfEmpty(
  String path,
  Uint8List bytes,
) async {
  try {
    final target = File(path);
    if (!target.existsSync() || target.lengthSync() == 0) {
      await target.writeAsBytes(bytes, flush: true);
    }
  } catch (_) {
    // Ignore on mobile platforms where the OS picker already persisted bytes.
  }
}
