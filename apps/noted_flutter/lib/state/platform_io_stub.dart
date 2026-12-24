import 'dart:typed_data';

String get platformPathSeparator => '/';

String? platformFallbackTempPath() => null;

Future<Uint8List?> platformReadFileBytes(String path) async => null;

Future<void> platformWriteFileBytesIfEmpty(
  String path,
  Uint8List bytes,
) async {}
