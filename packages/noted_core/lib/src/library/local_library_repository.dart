import 'dart:typed_data';

import '../io/image_importer.dart';
import '../io/io_interfaces.dart';
import '../io/pdf_exporter.dart';
import '../io/pdf_importer.dart';
import '../io/pdf_metadata.dart';
import '../io/png_exporter.dart';
import '../models/note_models.dart';
import '../sample/sample_note_factory.dart';
import '../storage/directory_note_archive_store.dart';
import '../storage/note_archive_store.dart';
import 'directory_library_index_store.dart';
import 'library_index_store.dart';
import 'library_models.dart';

/// Offline-first repository combining a backup-friendly `library.json` index
/// with one self-contained `.noted` v1.0.0 archive per note.
class LocalLibraryRepository {
  LocalLibraryRepository({
    required LibraryIndexStore indexStore,
    required NoteArchiveStore archiveStore,
    IoFormatRegistry? ioRegistry,
    DateTime Function()? clock,
  })  : _indexStore = indexStore,
        _archiveStore = archiveStore,
        _ioRegistry = ioRegistry ?? IoFormatRegistry.defaultRegistry(),
        _clock = clock ?? DateTime.now;

  factory LocalLibraryRepository.memory({
    IoFormatRegistry? ioRegistry,
    DateTime Function()? clock,
  }) {
    return LocalLibraryRepository(
      indexStore: MemoryLibraryIndexStore(),
      archiveStore: MemoryNoteArchiveStore(),
      ioRegistry: ioRegistry,
      clock: clock,
    );
  }

  factory LocalLibraryRepository.directory(
    String rootPath, {
    IoFormatRegistry? ioRegistry,
    DateTime Function()? clock,
  }) {
    final normalized = rootPath.replaceAll(RegExp(r'[\\/]+$'), '');
    return LocalLibraryRepository(
      indexStore: DirectoryLibraryIndexStore(normalized),
      archiveStore: DirectoryNoteArchiveStore('$normalized/notes'),
      ioRegistry: ioRegistry,
      clock: clock,
    );
  }

  final LibraryIndexStore _indexStore;
  final NoteArchiveStore _archiveStore;
  final IoFormatRegistry _ioRegistry;
  final DateTime Function() _clock;

  bool _isInitialized = false;
  List<Notebook> _notebooks = <Notebook>[];
  List<TrashedNoteEntry> _trashedNotes = <TrashedNoteEntry>[];
  final Map<String, NoteDocument> _activeNotesById = <String, NoteDocument>{};
  final Map<String, NoteDocument> _trashedDocumentsById =
      <String, NoteDocument>{};
  final Map<String, Map<String, Uint8List>> _assetsByNoteId =
      <String, Map<String, Uint8List>>{};
  final List<String> _loadWarnings = <String>[];
  int _idSequence = 1;

  bool get isInitialized => _isInitialized;
  List<Notebook> get notebooks => List<Notebook>.unmodifiable(_notebooks);
  List<TrashedNoteEntry> get trashedNotes =>
      List<TrashedNoteEntry>.unmodifiable(_trashedNotes);
  List<String> get loadWarnings => List<String>.unmodifiable(_loadWarnings);

  /// Preserved raw binary assets (PDFs/images) associated with [noteId].
  Map<String, Uint8List> assetsForNote(String noteId) {
    final map = _assetsByNoteId[noteId];
    if (map == null) return const <String, Uint8List>{};
    return Map<String, Uint8List>.unmodifiable(map);
  }

  List<NoteDocument> get allActiveNotes =>
      List<NoteDocument>.unmodifiable(_activeNotesById.values);

  Notebook? notebookById(String id) {
    for (final nb in _notebooks) {
      if (nb.id == id) return nb;
    }
    return null;
  }

  NoteDocument? noteById(String id) => _activeNotesById[id];

  NoteDocument? trashedNoteDocumentById(String id) => _trashedDocumentsById[id];

  List<NoteDocument> notesInNotebook(String notebookId) {
    final nb = notebookById(notebookId);
    if (nb == null) return const <NoteDocument>[];
    final result = <NoteDocument>[];
    for (final noteId in nb.noteIds) {
      final note = _activeNotesById[noteId];
      if (note != null) result.add(note);
    }
    return List<NoteDocument>.unmodifiable(result);
  }

  /// Returns sorted unique tags across all active notes.
  List<String> listAllTags() {
    final seenLower = <String, String>{};
    for (final note in _activeNotesById.values) {
      for (final tag in note.tags) {
        final key = tag.toLowerCase();
        seenLower.putIfAbsent(key, () => tag);
      }
    }
    final tags = seenLower.values.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return List<String>.unmodifiable(tags);
  }

  /// Searches active notes (or trashed notes when [LibrarySearchQuery.includeTrashed]
  /// is true) using case-insensitive matching against title, tags, and parent
  /// notebook title.
  List<NoteDocument> searchNotes(LibrarySearchQuery query) {
    final textFilter = query.text.trim().toLowerCase();
    final tagFilter = query.tag?.trim().toLowerCase();
    final notebookFilter = query.notebookId;

    final source = query.includeTrashed
        ? _trashedDocumentsById.values
        : _activeNotesById.values;

    final matches = <NoteDocument>[];
    for (final note in source) {
      if (notebookFilter != null && note.notebookId != notebookFilter) {
        continue;
      }
      if (tagFilter != null && tagFilter.isNotEmpty) {
        final hasTag = note.tags.any((t) => t.toLowerCase() == tagFilter);
        if (!hasTag) continue;
      }
      if (textFilter.isNotEmpty) {
        final titleMatch = note.title.toLowerCase().contains(textFilter);
        final tagMatch =
            note.tags.any((t) => t.toLowerCase().contains(textFilter));
        final nbTitle = notebookById(note.notebookId)?.title ?? '';
        final nbMatch = nbTitle.toLowerCase().contains(textFilter);
        if (!titleMatch && !tagMatch && !nbMatch) continue;
      }
      matches.add(note);
    }

    matches.sort((a, b) => b.updatedAtUtc.compareTo(a.updatedAtUtc));
    return List<NoteDocument>.unmodifiable(matches);
  }

  /// Loads `library.json` and referenced `.noted` archives from disk/store.
  ///
  /// When no index exists yet and [seedSampleIfEmpty] is true, writes the
  /// initial sample workspace so first launch is immediately usable offline.
  Future<void> initialize({bool seedSampleIfEmpty = true}) async {
    _activeNotesById.clear();
    _trashedDocumentsById.clear();
    _assetsByNoteId.clear();
    _loadWarnings.clear();

    final existing = await _indexStore.loadIndex();
    if (existing == null) {
      if (seedSampleIfEmpty) {
        final seeded = SampleNoteFactory.createSampleWorkspace();
        _notebooks = List<Notebook>.of(seeded.notebooks);
        _trashedNotes = <TrashedNoteEntry>[];
        for (final note in seeded.notes) {
          await _archiveStore.saveNote(note);
          _activeNotesById[note.id] = note;
        }
      } else {
        _notebooks = <Notebook>[];
        _trashedNotes = <TrashedNoteEntry>[];
      }
      await _persistIndex();
      _isInitialized = true;
      return;
    }

    _notebooks = List<Notebook>.of(existing.notebooks);
    _trashedNotes = List<TrashedNoteEntry>.of(existing.trashedNotes);

    for (final nb in _notebooks) {
      for (final noteId in nb.noteIds) {
        try {
          final loaded = await _archiveStore.loadNote(noteId);
          if (loaded == null) {
            _loadWarnings.add('Missing archive for active note "$noteId".');
          } else {
            _activeNotesById[noteId] = loaded.note;
            if (loaded.assets.isNotEmpty) {
              _assetsByNoteId[noteId] = Map<String, Uint8List>.of(loaded.assets);
            }
          }
        } catch (error) {
          _loadWarnings.add('Could not load note "$noteId": $error');
        }
      }
    }

    for (final entry in _trashedNotes) {
      try {
        final loaded = await _archiveStore.loadNote(entry.noteId);
        if (loaded == null) {
          _loadWarnings.add(
            'Missing archive for trashed note "${entry.noteId}".',
          );
        } else {
          _trashedDocumentsById[entry.noteId] = loaded.note;
          if (loaded.assets.isNotEmpty) {
            _assetsByNoteId[entry.noteId] =
                Map<String, Uint8List>.of(loaded.assets);
          }
        }
      } catch (error) {
        _loadWarnings.add(
          'Could not load trashed note "${entry.noteId}": $error',
        );
      }
    }

    _isInitialized = true;
  }

  // ---------------------------------------------------------------------------
  // Notebooks
  // ---------------------------------------------------------------------------

  Future<Notebook> createNotebook(String title) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(title, 'title', 'Notebook title cannot be empty.');
    }
    final now = _nowUtc();
    final notebook = Notebook(
      id: _generateId('nb'),
      title: trimmed,
      createdAtUtc: now,
      updatedAtUtc: now,
      noteIds: const <String>[],
    );
    _notebooks = <Notebook>[..._notebooks, notebook];
    await _persistIndex();
    return notebook;
  }

  Future<Notebook> renameNotebook(String notebookId, String newTitle) async {
    final trimmed = newTitle.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(
        newTitle,
        'newTitle',
        'Notebook title cannot be empty.',
      );
    }
    final index = _requireNotebookIndex(notebookId);
    final updated = _notebooks[index].copyWith(
      title: trimmed,
      updatedAtUtc: _nowUtc(),
    );
    _notebooks = List<Notebook>.of(_notebooks)..[index] = updated;
    await _persistIndex();
    return updated;
  }

  Future<void> reorderNotebooks(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= _notebooks.length) {
      throw RangeError.index(oldIndex, _notebooks, 'oldIndex');
    }
    final target = newIndex.clamp(0, _notebooks.length - 1);
    if (oldIndex == target) return;

    final next = List<Notebook>.of(_notebooks);
    final moved = next.removeAt(oldIndex);
    next.insert(target, moved);
    _notebooks = next;
    await _persistIndex();
  }

  Future<void> deleteNotebook(
    String notebookId, {
    bool moveNotesToTrash = true,
  }) async {
    final index = _requireNotebookIndex(notebookId);
    final removed = _notebooks[index];
    final nextNotebooks = List<Notebook>.of(_notebooks)..removeAt(index);
    final nextTrashed = List<TrashedNoteEntry>.of(_trashedNotes);
    final now = _nowUtc();

    for (final noteId in removed.noteIds) {
      final note = _activeNotesById.remove(noteId);
      if (moveNotesToTrash) {
        if (note != null) {
          _trashedDocumentsById[noteId] = note;
          nextTrashed.add(
            TrashedNoteEntry(
              noteId: note.id,
              originalNotebookId: removed.id,
              title: note.title,
              tags: note.tags,
              deletedAtUtc: now,
              pageCount: note.pages.length,
              strokeCount: note.totalStrokeCount,
            ),
          );
        }
      } else {
        await _archiveStore.deleteNote(noteId);
      }
    }

    _notebooks = nextNotebooks;
    _trashedNotes = nextTrashed;
    await _persistIndex();
  }

  // ---------------------------------------------------------------------------
  // Notes
  // ---------------------------------------------------------------------------

  Future<NoteDocument> createNote({
    required String notebookId,
    required String title,
    PageBackgroundType backgroundType = PageBackgroundType.ruled,
    bool isInfinite = false,
  }) async {
    final nbIndex = _requireNotebookIndex(notebookId);
    final trimmed = title.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(title, 'title', 'Note title cannot be empty.');
    }

    final now = _nowUtc();
    final noteId = _generateId('note');
    final pageId = _generateId('page');
    final note = NoteDocument(
      id: noteId,
      notebookId: notebookId,
      title: trimmed,
      createdAtUtc: now,
      updatedAtUtc: now,
      tags: const <String>[],
      pages: <NotePage>[
        NotePage(
          id: pageId,
          index: 0,
          widthPt: isInfinite ? 840.0 : 595.0,
          heightPt: isInfinite ? 1120.0 : 842.0,
          background: PageBackground(type: backgroundType),
          strokes: const <Stroke>[],
          isInfinite: isInfinite,
        ),
      ],
    );

    await _archiveStore.saveNote(note);
    _activeNotesById[noteId] = note;
    final nb = _notebooks[nbIndex];
    _notebooks = List<Notebook>.of(_notebooks)
      ..[nbIndex] = nb.copyWith(
        updatedAtUtc: now,
        noteIds: <String>[...nb.noteIds, noteId],
      );
    await _persistIndex();
    return note;
  }

  Future<NoteDocument> saveNote(
    NoteDocument note, {
    Map<String, Uint8List>? assets,
  }) async {
    final effectiveAssets = assets ?? _assetsByNoteId[note.id] ?? const <String, Uint8List>{};
    await _archiveStore.saveNote(note, assets: effectiveAssets);
    if (effectiveAssets.isNotEmpty) {
      _assetsByNoteId[note.id] = Map<String, Uint8List>.of(effectiveAssets);
    }
    final isTrashed = _trashedNotes.any((t) => t.noteId == note.id);
    if (isTrashed) {
      _trashedDocumentsById[note.id] = note;
    } else {
      _activeNotesById[note.id] = note;
      final nbIndex = _notebooks.indexWhere((nb) => nb.id == note.notebookId);
      if (nbIndex >= 0) {
        final nb = _notebooks[nbIndex];
        if (!nb.noteIds.contains(note.id)) {
          _notebooks = List<Notebook>.of(_notebooks)
            ..[nbIndex] = nb.copyWith(
              updatedAtUtc: note.updatedAtUtc,
              noteIds: <String>[...nb.noteIds, note.id],
            );
          await _persistIndex();
        }
      }
    }
    return note;
  }

  Future<NoteDocument?> reloadNoteFromArchive(String noteId) async {
    final loaded = await _archiveStore.loadNote(noteId);
    if (loaded == null) return null;
    if (loaded.assets.isNotEmpty) {
      _assetsByNoteId[noteId] = Map<String, Uint8List>.of(loaded.assets);
    } else {
      _assetsByNoteId.remove(noteId);
    }
    if (_trashedNotes.any((t) => t.noteId == noteId)) {
      _trashedDocumentsById[noteId] = loaded.note;
    } else {
      _activeNotesById[noteId] = loaded.note;
    }
    return loaded.note;
  }

  /// Imports an external `.noted`, `.pdf`, `.png`, `.jpg`, or `.jpeg` file into
  /// [notebookId], preserving original PDF/image bytes verbatim inside `.noted`.
  Future<ImportedNoteResult> importExternalFile({
    required String notebookId,
    required String fileName,
    required Uint8List bytes,
    PdfInspectResult? preInspectedPdf,
  }) async {
    final nbIndex = _requireNotebookIndex(notebookId);
    final ext = _extractExtension(fileName);
    final importer = _ioRegistry.importerForExtension(ext);
    if (importer == null) {
      throw ArchiveFormatException(
        'Unsupported import file extension ".$ext".',
      );
    }

    final ImportedNoteResult imported;
    if (importer is PdfNoteImporter) {
      imported = importer.importNote(
        bytes,
        fileName: fileName,
        notebookId: notebookId,
        timestampUtc: _nowUtc(),
        preInspected: preInspectedPdf,
      );
    } else if (importer is ImageNoteImporter) {
      imported = importer.importNote(
        bytes,
        fileName: fileName,
        notebookId: notebookId,
        timestampUtc: _nowUtc(),
      );
    } else {
      imported = importer.importNote(bytes);
    }

    final now = _nowUtc();
    final hasIdCollision = _activeNotesById.containsKey(imported.note.id) ||
        _trashedDocumentsById.containsKey(imported.note.id);
    final finalNoteId =
        hasIdCollision ? _generateId('note') : imported.note.id;

    final storedNote = NoteDocument(
      id: finalNoteId,
      notebookId: notebookId,
      title: imported.note.title,
      createdAtUtc: imported.note.createdAtUtc,
      updatedAtUtc: now,
      tags: imported.note.tags,
      pages: imported.note.pages,
      assets: imported.note.assets,
    );

    await _archiveStore.saveNote(storedNote, assets: imported.assets);
    _activeNotesById[finalNoteId] = storedNote;
    if (imported.assets.isNotEmpty) {
      _assetsByNoteId[finalNoteId] =
          Map<String, Uint8List>.of(imported.assets);
    }

    final nb = _notebooks[nbIndex];
    _notebooks = List<Notebook>.of(_notebooks)
      ..[nbIndex] = nb.copyWith(
        updatedAtUtc: now,
        noteIds: <String>[...nb.noteIds, finalNoteId],
      );
    await _persistIndex();

    return ImportedNoteResult(
      note: storedNote,
      assets: imported.assets,
      formatVersion: imported.formatVersion,
      warnings: imported.warnings,
    );
  }

  /// Appends an imported PNG/JPEG image as a new background page on [noteId].
  Future<NoteDocument> addImagePageToNote({
    required String noteId,
    required String fileName,
    required Uint8List imageBytes,
  }) async {
    final note = _requireActiveNote(noteId);
    const importer = ImageNoteImporter();
    final appended = importer.appendImagePage(
      note: note,
      existingAssets: assetsForNote(noteId),
      imageBytes: imageBytes,
      fileName: fileName,
      timestampUtc: _nowUtc(),
    );
    await _archiveStore.saveNote(appended.note, assets: appended.assets);
    _activeNotesById[noteId] = appended.note;
    _assetsByNoteId[noteId] = Map<String, Uint8List>.of(appended.assets);
    return appended.note;
  }

  /// Exports a note (or a single page when [pageIndex] is set) via
  /// [IoFormatRegistry], passing preserved binary assets and optional
  /// pre-rendered page background images automatically.
  ExportedPayload exportNoteToFormat(
    String noteId,
    String formatId, {
    int? pageIndex,
    double? pngScale,
    Map<int, Uint8List> renderedPageBackgrounds = const <int, Uint8List>{},
  }) {
    final note = _requireActiveNote(noteId);
    final exporter = _ioRegistry.exporterFor(formatId);
    if (exporter == null) {
      throw ArchiveFormatException('Unsupported export format "$formatId".');
    }
    final assets = assetsForNote(noteId);
    if (exporter is PdfNoteExporter) {
      if (pageIndex != null) {
        return exporter.exportPage(
          note,
          pageIndex,
          assets: assets,
          renderedPageBackgrounds: renderedPageBackgrounds,
        );
      }
      return exporter.exportNote(
        note,
        assets: assets,
        renderedPageBackgrounds: renderedPageBackgrounds,
      );
    }
    if (exporter is PngNoteExporter) {
      return exporter.exportPage(
        note,
        pageIndex ?? 0,
        scale: pngScale,
        assets: assets,
        renderedPageBackgrounds: renderedPageBackgrounds,
      );
    }
    return exporter.exportNote(note, assets: assets);
  }

  String _extractExtension(String fileName) {
    final base = fileName.trim().split(RegExp(r'[\\/]')).last;
    final dot = base.lastIndexOf('.');
    if (dot < 0 || dot == base.length - 1) return '';
    return base.substring(dot + 1).toLowerCase();
  }

  Future<NoteDocument> renameNote(String noteId, String newTitle) async {
    final trimmed = newTitle.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(newTitle, 'newTitle', 'Note title cannot be empty.');
    }
    final note = _requireActiveNote(noteId);
    final updated = note.copyWith(
      title: trimmed,
      updatedAtUtc: _nowUtc(),
    );
    await _archiveStore.saveNote(updated, assets: assetsForNote(noteId));
    _activeNotesById[noteId] = updated;
    return updated;
  }

  Future<void> reorderNotesInNotebook(
    String notebookId,
    int oldIndex,
    int newIndex,
  ) async {
    final nbIndex = _requireNotebookIndex(notebookId);
    final nb = _notebooks[nbIndex];
    if (oldIndex < 0 || oldIndex >= nb.noteIds.length) {
      throw RangeError.index(oldIndex, nb.noteIds, 'oldIndex');
    }
    final target = newIndex.clamp(0, nb.noteIds.length - 1);
    if (oldIndex == target) return;

    final nextIds = List<String>.of(nb.noteIds);
    final moved = nextIds.removeAt(oldIndex);
    nextIds.insert(target, moved);

    _notebooks = List<Notebook>.of(_notebooks)
      ..[nbIndex] = nb.copyWith(
        updatedAtUtc: _nowUtc(),
        noteIds: nextIds,
      );
    await _persistIndex();
  }

  Future<NoteDocument> moveNoteToNotebook(
    String noteId,
    String targetNotebookId,
  ) async {
    final note = _requireActiveNote(noteId);
    final targetNbIndex = _requireNotebookIndex(targetNotebookId);
    if (note.notebookId == targetNotebookId) {
      return note;
    }

    final now = _nowUtc();
    final updatedNote = NoteDocument(
      id: note.id,
      notebookId: targetNotebookId,
      title: note.title,
      createdAtUtc: note.createdAtUtc,
      updatedAtUtc: now,
      tags: note.tags,
      pages: note.pages,
      assets: note.assets,
    );

    await _archiveStore.saveNote(updatedNote, assets: assetsForNote(noteId));
    _activeNotesById[noteId] = updatedNote;

    final nextNotebooks = List<Notebook>.of(_notebooks);
    final sourceNbIndex =
        nextNotebooks.indexWhere((nb) => nb.id == note.notebookId);
    if (sourceNbIndex >= 0) {
      final src = nextNotebooks[sourceNbIndex];
      nextNotebooks[sourceNbIndex] = src.copyWith(
        updatedAtUtc: now,
        noteIds: src.noteIds.where((id) => id != noteId).toList(growable: false),
      );
    }
    final dest = nextNotebooks[targetNbIndex];
    nextNotebooks[targetNbIndex] = dest.copyWith(
      updatedAtUtc: now,
      noteIds: <String>[...dest.noteIds.where((id) => id != noteId), noteId],
    );

    _notebooks = nextNotebooks;
    await _persistIndex();
    return updatedNote;
  }

  Future<NoteDocument> setNoteTags(String noteId, List<String> tags) async {
    final note = _requireActiveNote(noteId);
    final normalized = _normalizeTags(tags);
    final updated = note.copyWith(
      tags: normalized,
      updatedAtUtc: _nowUtc(),
    );
    await _archiveStore.saveNote(updated, assets: assetsForNote(noteId));
    _activeNotesById[noteId] = updated;
    return updated;
  }

  Future<NoteDocument> addNoteTag(String noteId, String tag) async {
    final note = _requireActiveNote(noteId);
    return setNoteTags(noteId, <String>[...note.tags, tag]);
  }

  Future<NoteDocument> removeNoteTag(String noteId, String tag) async {
    final note = _requireActiveNote(noteId);
    final target = tag.trim().toLowerCase();
    final filtered = note.tags
        .where((t) => t.toLowerCase() != target)
        .toList(growable: false);
    return setNoteTags(noteId, filtered);
  }

  // ---------------------------------------------------------------------------
  // Pages
  // ---------------------------------------------------------------------------

  Future<NoteDocument> addPage(
    String noteId, {
    PageBackgroundType backgroundType = PageBackgroundType.ruled,
    bool isInfinite = false,
  }) async {
    final note = _requireActiveNote(noteId);
    final newPage = NotePage(
      id: _generateId('page'),
      index: note.pages.length,
      widthPt: isInfinite ? 840.0 : 595.0,
      heightPt: isInfinite ? 1120.0 : 842.0,
      background: PageBackground(type: backgroundType),
      strokes: const <Stroke>[],
      isInfinite: isInfinite,
    );
    final updated = note.copyWith(
      updatedAtUtc: _nowUtc(),
      pages: _reindexPages(<NotePage>[...note.pages, newPage]),
    );
    await _archiveStore.saveNote(updated, assets: assetsForNote(noteId));
    _activeNotesById[noteId] = updated;
    return updated;
  }

  Future<NoteDocument> deletePage(String noteId, int pageIndex) async {
    final note = _requireActiveNote(noteId);
    if (note.pages.length <= 1) {
      throw StateError('Cannot delete the last remaining page of a note.');
    }
    if (pageIndex < 0 || pageIndex >= note.pages.length) {
      throw RangeError.index(pageIndex, note.pages, 'pageIndex');
    }
    final nextPages = List<NotePage>.of(note.pages)..removeAt(pageIndex);
    final updated = note.copyWith(
      updatedAtUtc: _nowUtc(),
      pages: _reindexPages(nextPages),
    );
    await _archiveStore.saveNote(updated, assets: assetsForNote(noteId));
    _activeNotesById[noteId] = updated;
    return updated;
  }

  Future<NoteDocument> reorderPages(
    String noteId,
    int oldIndex,
    int newIndex,
  ) async {
    final note = _requireActiveNote(noteId);
    if (oldIndex < 0 || oldIndex >= note.pages.length) {
      throw RangeError.index(oldIndex, note.pages, 'oldIndex');
    }
    final target = newIndex.clamp(0, note.pages.length - 1);
    if (oldIndex == target) return note;

    final nextPages = List<NotePage>.of(note.pages);
    final moved = nextPages.removeAt(oldIndex);
    nextPages.insert(target, moved);

    final updated = note.copyWith(
      updatedAtUtc: _nowUtc(),
      pages: _reindexPages(nextPages),
    );
    await _archiveStore.saveNote(updated, assets: assetsForNote(noteId));
    _activeNotesById[noteId] = updated;
    return updated;
  }

  // ---------------------------------------------------------------------------
  // Trash & Restore
  // ---------------------------------------------------------------------------

  Future<void> moveNoteToTrash(String noteId) async {
    final note = _requireActiveNote(noteId);
    final now = _nowUtc();

    final nextNotebooks = _notebooks
        .map(
          (nb) => nb.noteIds.contains(noteId)
              ? nb.copyWith(
                  updatedAtUtc: now,
                  noteIds: nb.noteIds
                      .where((id) => id != noteId)
                      .toList(growable: false),
                )
              : nb,
        )
        .toList(growable: false);

    _activeNotesById.remove(noteId);
    _trashedDocumentsById[noteId] = note;
    _notebooks = nextNotebooks;
    _trashedNotes = <TrashedNoteEntry>[
      TrashedNoteEntry(
        noteId: note.id,
        originalNotebookId: note.notebookId,
        title: note.title,
        tags: note.tags,
        deletedAtUtc: now,
        pageCount: note.pages.length,
        strokeCount: note.totalStrokeCount,
      ),
      ..._trashedNotes.where((t) => t.noteId != noteId),
    ];
    await _persistIndex();
  }

  Future<NoteDocument> restoreNoteFromTrash(
    String noteId, {
    String? fallbackNotebookId,
    String restoredNotebookTitle = 'Restored',
  }) async {
    final trashIndex = _trashedNotes.indexWhere((t) => t.noteId == noteId);
    if (trashIndex < 0) {
      throw StateError('Note "$noteId" is not in trash.');
    }
    final entry = _trashedNotes[trashIndex];
    NoteDocument? note = _trashedDocumentsById[noteId];
    if (note == null) {
      final loaded = await _archiveStore.loadNote(noteId);
      note = loaded?.note;
    }
    if (note == null) {
      throw StateError('Archive for trashed note "$noteId" could not be loaded.');
    }

    final now = _nowUtc();
    String targetNotebookId;
    if (notebookById(entry.originalNotebookId) != null) {
      targetNotebookId = entry.originalNotebookId;
    } else if (fallbackNotebookId != null &&
        notebookById(fallbackNotebookId) != null) {
      targetNotebookId = fallbackNotebookId;
    } else if (_notebooks.isNotEmpty) {
      targetNotebookId = _notebooks.first.id;
    } else {
      final created = Notebook(
        id: _generateId('nb'),
        title: restoredNotebookTitle,
        createdAtUtc: now,
        updatedAtUtc: now,
        noteIds: const <String>[],
      );
      _notebooks = <Notebook>[created];
      targetNotebookId = created.id;
    }

    final restoredNote = note.notebookId == targetNotebookId
        ? note.copyWith(updatedAtUtc: now)
        : NoteDocument(
            id: note.id,
            notebookId: targetNotebookId,
            title: note.title,
            createdAtUtc: note.createdAtUtc,
            updatedAtUtc: now,
            tags: note.tags,
            pages: note.pages,
            assets: note.assets,
          );

    await _archiveStore.saveNote(restoredNote, assets: assetsForNote(noteId));
    _trashedDocumentsById.remove(noteId);
    _activeNotesById[noteId] = restoredNote;
    _trashedNotes = List<TrashedNoteEntry>.of(_trashedNotes)
      ..removeAt(trashIndex);

    final targetIndex = _requireNotebookIndex(targetNotebookId);
    final targetNb = _notebooks[targetIndex];
    _notebooks = List<Notebook>.of(_notebooks)
      ..[targetIndex] = targetNb.copyWith(
        updatedAtUtc: now,
        noteIds: <String>[
          ...targetNb.noteIds.where((id) => id != noteId),
          noteId,
        ],
      );
    await _persistIndex();
    return restoredNote;
  }

  Future<void> permanentlyDeleteNote(String noteId) async {
    final now = _nowUtc();
    _activeNotesById.remove(noteId);
    _trashedDocumentsById.remove(noteId);
    _assetsByNoteId.remove(noteId);
    _trashedNotes = _trashedNotes
        .where((entry) => entry.noteId != noteId)
        .toList(growable: false);
    _notebooks = _notebooks
        .map(
          (nb) => nb.noteIds.contains(noteId)
              ? nb.copyWith(
                  updatedAtUtc: now,
                  noteIds: nb.noteIds
                      .where((id) => id != noteId)
                      .toList(growable: false),
                )
              : nb,
        )
        .toList(growable: false);

    await _archiveStore.deleteNote(noteId);
    await _persistIndex();
  }

  Future<void> emptyTrash() async {
    final toDelete = List<TrashedNoteEntry>.of(_trashedNotes);
    for (final entry in toDelete) {
      await _archiveStore.deleteNote(entry.noteId);
      _trashedDocumentsById.remove(entry.noteId);
      _assetsByNoteId.remove(entry.noteId);
    }
    _trashedNotes = <TrashedNoteEntry>[];
    await _persistIndex();
  }

  // ---------------------------------------------------------------------------
  // Internal helpers
  // ---------------------------------------------------------------------------

  Future<void> _persistIndex() async {
    final index = LibraryIndex(
      schemaVersion: libraryIndexSchemaVersion,
      notebooks: _notebooks,
      trashedNotes: _trashedNotes,
      updatedAtUtc: _nowUtc(),
    );
    await _indexStore.saveIndex(index);
  }

  int _requireNotebookIndex(String notebookId) {
    final index = _notebooks.indexWhere((nb) => nb.id == notebookId);
    if (index < 0) {
      throw StateError('Notebook "$notebookId" not found.');
    }
    return index;
  }

  NoteDocument _requireActiveNote(String noteId) {
    final note = _activeNotesById[noteId];
    if (note == null) {
      throw StateError('Active note "$noteId" not found.');
    }
    return note;
  }

  DateTime _nowUtc() => _clock().toUtc();

  String _generateId(String prefix) {
    final stamp = _nowUtc().microsecondsSinceEpoch;
    return '$prefix-$stamp-${_idSequence++}';
  }

  static List<String> _normalizeTags(List<String> rawTags) {
    final seen = <String>{};
    final result = <String>[];
    for (final raw in rawTags) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) continue;
      final key = trimmed.toLowerCase();
      if (seen.add(key)) {
        result.add(trimmed);
      }
    }
    return result;
  }

  static List<NotePage> _reindexPages(List<NotePage> pages) {
    final result = <NotePage>[];
    for (var i = 0; i < pages.length; i++) {
      final p = pages[i];
      result.add(
        NotePage(
          id: p.id,
          index: i,
          widthPt: p.widthPt,
          heightPt: p.heightPt,
          background: p.background,
          strokes: p.strokes,
        ),
      );
    }
    return result;
  }
}
