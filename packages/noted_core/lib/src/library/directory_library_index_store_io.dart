import 'dart:convert';
import 'dart:io';

import '../io/io_interfaces.dart';
import 'library_index_store.dart';
import 'library_models.dart';

/// File-system [LibraryIndexStore] storing `<directoryPath>/library.json` via
/// atomic temp-file write + replace.
class DirectoryLibraryIndexStore implements LibraryIndexStore {
  DirectoryLibraryIndexStore(this.directoryPath);

  final String directoryPath;

  static const String indexFileName = 'library.json';

  @override
  Future<LibraryIndex?> loadIndex() async {
    final file = File(_indexFilePath());
    if (!file.existsSync()) {
      return null;
    }
    try {
      final raw = file.readAsStringSync(encoding: utf8);
      final decoded = jsonDecode(raw);
      if (decoded is! Map<Object?, Object?>) {
        throw const ArchiveFormatException(
          'library.json root must be a JSON object.',
        );
      }
      final map = <String, Object?>{};
      decoded.forEach((key, value) {
        if (key is String) map[key] = value;
      });
      return LibraryIndex.fromJson(map);
    } on FormatException catch (e) {
      throw ArchiveFormatException('Invalid library.json: ${e.message}');
    }
  }

  @override
  Future<void> saveIndex(LibraryIndex index) async {
    final dir = Directory(directoryPath);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }

    final encoded = const JsonEncoder.withIndent('  ').convert(index.toJson());
    final targetFile = File(_indexFilePath());
    final tempFile = File('${targetFile.path}.tmp');
    tempFile.writeAsStringSync(encoded, encoding: utf8, flush: true);
    if (targetFile.existsSync()) {
      targetFile.deleteSync();
    }
    tempFile.renameSync(targetFile.path);
  }

  String _indexFilePath() {
    final sep = Platform.pathSeparator;
    final trimmed = directoryPath.endsWith(sep)
        ? directoryPath.substring(0, directoryPath.length - sep.length)
        : directoryPath;
    return '$trimmed$sep$indexFileName';
  }
}
