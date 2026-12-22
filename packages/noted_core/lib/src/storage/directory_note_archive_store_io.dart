import 'dart:io';
import 'dart:typed_data';

import '../archive/noted_archive_codec.dart';
import '../io/io_interfaces.dart';
import '../models/note_models.dart';
import 'note_archive_store.dart';

/// File-system [NoteArchiveStore] storing one atomic `<noteId>.noted` archive
/// per note inside [directoryPath].
class DirectoryNoteArchiveStore implements NoteArchiveStore {
  DirectoryNoteArchiveStore(
    this.directoryPath, {
    IoFormatRegistry? ioRegistry,
  }) : _ioRegistry = ioRegistry ?? IoFormatRegistry.defaultRegistry();

  final String directoryPath;
  final IoFormatRegistry _ioRegistry;

  static final RegExp _safeIdPattern = RegExp(r'^[a-zA-Z0-9_-]+$');

  @override
  Future<SavedArchiveInfo> saveNote(
    NoteDocument note, {
    Map<String, Uint8List> assets = const <String, Uint8List>{},
  }) async {
    final safeId = _validateNoteId(note.id);
    final exporter = _ioRegistry.exporterFor(notedArchiveFormatId);
    if (exporter == null) {
      throw const ArchiveFormatException(
        'Default .noted exporter is not registered.',
      );
    }

    final payload = exporter.exportNote(note, assets: assets);
    final dir = Directory(directoryPath);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }

    final targetFile = File(_archivePathFor(safeId));
    final tempFile = File('${targetFile.path}.tmp');
    tempFile.writeAsBytesSync(payload.bytes, flush: true);
    if (targetFile.existsSync()) {
      targetFile.deleteSync();
    }
    tempFile.renameSync(targetFile.path);

    return SavedArchiveInfo(
      noteId: safeId,
      location: targetFile.path,
      byteLength: payload.bytes.length,
      formatVersion: notedArchiveFormatVersion,
      savedAtUtc: DateTime.now().toUtc(),
    );
  }

  @override
  Future<ImportedNoteResult?> loadNote(String noteId) async {
    final safeId = _validateNoteId(noteId);
    final file = File(_archivePathFor(safeId));
    if (!file.existsSync()) {
      return null;
    }

    final importer = _ioRegistry.importerForExtension(notedFileExtension);
    if (importer == null) {
      throw const ArchiveFormatException(
        'Default .noted importer is not registered.',
      );
    }

    final bytes = file.readAsBytesSync();
    return importer.importNote(bytes);
  }

  @override
  Future<List<String>> listSavedNoteIds() async {
    final dir = Directory(directoryPath);
    if (!dir.existsSync()) {
      return const <String>[];
    }

    const suffix = '.$notedFileExtension';
    final ids = <String>[];
    for (final entity in dir.listSync(followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (name.endsWith(suffix)) {
        ids.add(name.substring(0, name.length - suffix.length));
      }
    }
    ids.sort();
    return List<String>.unmodifiable(ids);
  }

  @override
  Future<void> deleteNote(String noteId) async {
    final safeId = _validateNoteId(noteId);
    final file = File(_archivePathFor(safeId));
    if (file.existsSync()) {
      file.deleteSync();
    }
  }

  String _archivePathFor(String safeId) {
    final sep = Platform.pathSeparator;
    final trimmed = directoryPath.endsWith(sep)
        ? directoryPath.substring(0, directoryPath.length - sep.length)
        : directoryPath;
    return '$trimmed$sep$safeId.$notedFileExtension';
  }

  String _validateNoteId(String rawId) {
    if (!_safeIdPattern.hasMatch(rawId)) {
      throw ArchiveFormatException(
        'Invalid note ID "$rawId" for local archive storage.',
      );
    }
    return rawId;
  }
}
