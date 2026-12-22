import 'dart:typed_data';

import '../io/io_interfaces.dart';
import '../models/note_models.dart';
import 'note_archive_store.dart';

/// Stub for platforms without `dart:io` file-system access.
class DirectoryNoteArchiveStore implements NoteArchiveStore {
  DirectoryNoteArchiveStore(
    this.directoryPath, {
    IoFormatRegistry? ioRegistry,
  });

  final String directoryPath;

  @override
  Future<SavedArchiveInfo> saveNote(
    NoteDocument note, {
    Map<String, Uint8List> assets = const <String, Uint8List>{},
  }) {
    throw UnsupportedError(
      'DirectoryNoteArchiveStore is unavailable on this runtime platform.',
    );
  }

  @override
  Future<ImportedNoteResult?> loadNote(String noteId) {
    throw UnsupportedError(
      'DirectoryNoteArchiveStore is unavailable on this runtime platform.',
    );
  }

  @override
  Future<List<String>> listSavedNoteIds() {
    throw UnsupportedError(
      'DirectoryNoteArchiveStore is unavailable on this runtime platform.',
    );
  }

  @override
  Future<void> deleteNote(String noteId) {
    throw UnsupportedError(
      'DirectoryNoteArchiveStore is unavailable on this runtime platform.',
    );
  }
}
