import 'dart:convert';

import '../io/io_interfaces.dart';
import 'library_models.dart';

/// Persistence boundary for the local notebook/trash index (`library.json`).
abstract class LibraryIndexStore {
  Future<LibraryIndex?> loadIndex();

  Future<void> saveIndex(LibraryIndex index);
}

/// In-memory [LibraryIndexStore] that round-trips through JSON strings so test
/// fidelity matches disk serialization.
class MemoryLibraryIndexStore implements LibraryIndexStore {
  String? _serialized;

  @override
  Future<LibraryIndex?> loadIndex() async {
    final raw = _serialized;
    if (raw == null) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map<Object?, Object?>) {
      throw const ArchiveFormatException('Invalid JSON object in memory index.');
    }
    final map = <String, Object?>{};
    decoded.forEach((key, value) {
      if (key is String) map[key] = value;
    });
    return LibraryIndex.fromJson(map);
  }

  @override
  Future<void> saveIndex(LibraryIndex index) async {
    _serialized = const JsonEncoder.withIndent('  ').convert(index.toJson());
  }
}
