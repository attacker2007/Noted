import 'dart:typed_data';

import '../archive/noted_archive_codec.dart';
import '../io/io_interfaces.dart';
import '../models/note_models.dart';

/// Metadata returned after saving a note to a [NoteArchiveStore].
class SavedArchiveInfo {
  const SavedArchiveInfo({
    required this.noteId,
    required this.location,
    required this.byteLength,
    required this.formatVersion,
    required this.savedAtUtc,
  });

  final String noteId;
  final String location;
  final int byteLength;
  final String formatVersion;
  final DateTime savedAtUtc;
}

/// Persistence boundary for saving and reopening `.noted` archives locally.
abstract class NoteArchiveStore {
  Future<SavedArchiveInfo> saveNote(
    NoteDocument note, {
    Map<String, Uint8List> assets = const <String, Uint8List>{},
  });

  Future<ImportedNoteResult?> loadNote(String noteId);

  Future<List<String>> listSavedNoteIds();

  Future<void> deleteNote(String noteId);
}

/// In-memory [NoteArchiveStore] backed by real `.noted` ZIP bytes.
///
/// Useful for deterministic tests and as a fallback when no writable directory
/// is available.
class MemoryNoteArchiveStore implements NoteArchiveStore {
  MemoryNoteArchiveStore({IoFormatRegistry? ioRegistry})
      : _ioRegistry = ioRegistry ?? IoFormatRegistry.defaultRegistry();

  final IoFormatRegistry _ioRegistry;
  final Map<String, Uint8List> _archivesByNoteId = <String, Uint8List>{};

  @override
  Future<SavedArchiveInfo> saveNote(
    NoteDocument note, {
    Map<String, Uint8List> assets = const <String, Uint8List>{},
  }) async {
    final exporter = _requireExporter(_ioRegistry);
    final payload = exporter.exportNote(note, assets: assets);
    _archivesByNoteId[note.id] = payload.bytes;
    return SavedArchiveInfo(
      noteId: note.id,
      location: 'memory://${note.id}.$notedFileExtension',
      byteLength: payload.bytes.length,
      formatVersion: notedArchiveFormatVersion,
      savedAtUtc: DateTime.now().toUtc(),
    );
  }

  @override
  Future<ImportedNoteResult?> loadNote(String noteId) async {
    final bytes = _archivesByNoteId[noteId];
    if (bytes == null) return null;
    final importer = _requireImporter(_ioRegistry);
    return importer.importNote(bytes);
  }

  @override
  Future<List<String>> listSavedNoteIds() async {
    final ids = _archivesByNoteId.keys.toList()..sort();
    return List<String>.unmodifiable(ids);
  }

  @override
  Future<void> deleteNote(String noteId) async {
    _archivesByNoteId.remove(noteId);
  }
}

NoteExporter _requireExporter(IoFormatRegistry registry) {
  final exporter = registry.exporterFor(notedArchiveFormatId);
  if (exporter == null) {
    throw const ArchiveFormatException(
      'Default .noted exporter is not registered.',
    );
  }
  return exporter;
}

NoteImporter _requireImporter(IoFormatRegistry registry) {
  final importer = registry.importerForExtension(notedFileExtension);
  if (importer == null) {
    throw const ArchiveFormatException(
      'Default .noted importer is not registered.',
    );
  }
  return importer;
}
