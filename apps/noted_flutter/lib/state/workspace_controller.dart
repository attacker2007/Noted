import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:noted_core/noted_core.dart';

enum WorkspaceViewState {
  loading,
  ready,
  error,
}

enum StatusBannerKind {
  saved,
  reopened,
  exported,
  imported,
  trashed,
  restored,
  deletedPermanently,
  notFound,
  error,
}

class StatusBannerData {
  const StatusBannerData({
    required this.kind,
    this.formatVersion,
    this.formatLabel,
    this.byteLength,
    this.filePath,
    this.title,
    this.pageCount,
    this.strokeCount,
    this.errorMessage,
  });

  final StatusBannerKind kind;
  final String? formatVersion;
  final String? formatLabel;
  final int? byteLength;
  final String? filePath;
  final String? title;
  final int? pageCount;
  final int? strokeCount;
  final String? errorMessage;
}

/// Offline-first workspace controller backed by [LocalLibraryRepository].
///
/// Manages persistent notebooks, notes, pages, tags, local search, Trash/Restore,
/// theme/locale settings, and the active [CanvasEditSession].
class WorkspaceController extends ChangeNotifier {
  WorkspaceController({
    LocalLibraryRepository? repository,
    String? libraryRootPath,
  })  : _libraryRootPath = libraryRootPath ?? _defaultLibraryRootPath(),
        _repository =
            repository ?? _createDefaultRepository(libraryRootPath) {
    unawaited(loadWorkspace());
  }

  final String? _libraryRootPath;
  final LocalLibraryRepository _repository;

  WorkspaceViewState _viewState = WorkspaceViewState.loading;
  String? _selectedNotebookId;
  String? _selectedNoteId;
  CanvasEditSession? _activeSession;
  ThemeMode _themeMode = ThemeMode.system;
  Locale _locale = const Locale('en');
  bool _showStylusProbe = false;
  bool _showTrashView = false;
  String _searchQuery = '';
  String? _selectedTagFilter;
  StylusActionConfig _stylusActionConfig = StylusActionConfig();
  StatusBannerData? _statusBanner;
  int _untitledNoteCounter = 1;
  int _untitledNotebookCounter = 1;

  WorkspaceViewState get viewState => _viewState;
  List<Notebook> get notebooks => _repository.notebooks;
  List<TrashedNoteEntry> get trashedNotes => _repository.trashedNotes;
  List<String> get availableTags => _repository.listAllTags();
  String? get selectedNotebookId => _selectedNotebookId;
  String? get selectedNoteId => _selectedNoteId;
  CanvasEditSession? get activeSession => _activeSession;
  ThemeMode get themeMode => _themeMode;
  Locale get locale => _locale;
  bool get showStylusProbe => _showStylusProbe;
  bool get showTrashView => _showTrashView;
  String get searchQuery => _searchQuery;
  String? get selectedTagFilter => _selectedTagFilter;
  StylusActionConfig get stylusActionConfig => _stylusActionConfig;
  StatusBannerData? get statusBanner => _statusBanner;

  bool get isFiltering =>
      _searchQuery.trim().isNotEmpty || _selectedTagFilter != null;

  static String? _defaultLibraryRootPath() {
    try {
      final sep = Platform.pathSeparator;
      return '${Directory.systemTemp.path}${sep}noted_local_library';
    } catch (_) {
      return null;
    }
  }

  static LocalLibraryRepository _createDefaultRepository(String? customRoot) {
    final root = customRoot ?? _defaultLibraryRootPath();
    if (root == null) {
      return LocalLibraryRepository.memory();
    }
    try {
      return LocalLibraryRepository.directory(root);
    } catch (_) {
      return LocalLibraryRepository.memory();
    }
  }

  AssetRef? get activePageAssetRef {
    final session = _activeSession;
    if (session == null) return null;
    final bg = session.activePage.background;
    if (bg.type != PageBackgroundType.asset || bg.assetId == null) {
      return null;
    }
    for (final ref in session.document.assets) {
      if (ref.id == bg.assetId) return ref;
    }
    return null;
  }

  Uint8List? get activePageAssetBytes {
    final session = _activeSession;
    final ref = activePageAssetRef;
    if (session == null || ref == null) return null;
    return _repository.assetsForNote(session.document.id)[ref.id];
  }

  Notebook? get selectedNotebook {
    final id = _selectedNotebookId;
    if (id == null) return null;
    return _repository.notebookById(id);
  }

  NoteDocument? get selectedNote {
    final id = _selectedNoteId;
    if (id == null) return null;
    return _repository.noteById(id);
  }

  List<NoteDocument> get visibleNotes {
    if (isFiltering) {
      return _repository.searchNotes(
        LibrarySearchQuery(
          text: _searchQuery,
          tag: _selectedTagFilter,
        ),
      );
    }
    final nbId = _selectedNotebookId;
    if (nbId == null) return const <NoteDocument>[];
    return _repository.notesInNotebook(nbId);
  }

  Future<void> loadWorkspace() async {
    _viewState = WorkspaceViewState.loading;
    notifyListeners();

    try {
      await _repository.initialize(seedSampleIfEmpty: true);
      final nbs = _repository.notebooks;
      _selectedNotebookId = nbs.isNotEmpty ? nbs.first.id : null;
      final notes = _selectedNotebookId != null
          ? _repository.notesInNotebook(_selectedNotebookId!)
          : const <NoteDocument>[];
      _selectedNoteId = notes.isNotEmpty ? notes.first.id : null;
      _rebuildActiveSession();
      _statusBanner = null;
      _viewState = WorkspaceViewState.ready;
    } catch (error) {
      _viewState = WorkspaceViewState.error;
      _statusBanner = StatusBannerData(
        kind: StatusBannerKind.error,
        errorMessage: error.toString(),
      );
    }
    notifyListeners();
  }

  void setSearchQuery(String query) {
    if (_searchQuery == query) return;
    _searchQuery = query;
    if (query.trim().isNotEmpty && _showTrashView) {
      _showTrashView = false;
    }
    notifyListeners();
  }

  void setSelectedTagFilter(String? tag) {
    if (_selectedTagFilter == tag) return;
    _selectedTagFilter = tag;
    if (tag != null && _showTrashView) {
      _showTrashView = false;
    }
    notifyListeners();
  }

  void setShowTrashView(bool value) {
    if (_showTrashView == value) return;
    _showTrashView = value;
    notifyListeners();
  }

  void selectNotebook(String notebookId) {
    _showTrashView = false;
    if (_selectedNotebookId == notebookId && !isFiltering) {
      notifyListeners();
      return;
    }
    _selectedNotebookId = notebookId;
    _searchQuery = '';
    _selectedTagFilter = null;
    final notes = _repository.notesInNotebook(notebookId);
    _selectedNoteId = notes.isNotEmpty ? notes.first.id : null;
    _rebuildActiveSession();
    _statusBanner = null;
    notifyListeners();
  }

  void selectNote(String noteId) {
    final note = _repository.noteById(noteId);
    if (note == null) return;
    _selectedNoteId = noteId;
    _selectedNotebookId = note.notebookId;
    _showTrashView = false;
    _rebuildActiveSession();
    _statusBanner = null;
    notifyListeners();
  }

  int nextUntitledNotebookNumber() => _untitledNotebookCounter;
  int nextUntitledNoteNumber() => _untitledNoteCounter;

  Future<void> createEmptyNotebook(String title) async {
    await _runMutation(() async {
      final created = await _repository.createNotebook(title);
      _untitledNotebookCounter++;
      _showTrashView = false;
      _selectedNotebookId = created.id;
      _selectedNoteId = null;
      _activeSession = null;
    });
  }

  Future<void> renameNotebook(String notebookId, String newTitle) async {
    await _runMutation(() async {
      await _repository.renameNotebook(notebookId, newTitle);
    });
  }

  Future<void> moveNotebookUp(String notebookId) async {
    final index = notebooks.indexWhere((nb) => nb.id == notebookId);
    if (index <= 0) return;
    await _runMutation(() async {
      await _repository.reorderNotebooks(index, index - 1);
    });
  }

  Future<void> moveNotebookDown(String notebookId) async {
    final index = notebooks.indexWhere((nb) => nb.id == notebookId);
    if (index < 0 || index >= notebooks.length - 1) return;
    await _runMutation(() async {
      await _repository.reorderNotebooks(index, index + 1);
    });
  }

  Future<void> deleteNotebook(String notebookId) async {
    await _runMutation(() async {
      await _repository.deleteNotebook(notebookId, moveNotesToTrash: true);
      if (_selectedNotebookId == notebookId) {
        final remaining = _repository.notebooks;
        _selectedNotebookId = remaining.isNotEmpty ? remaining.first.id : null;
        final notes = _selectedNotebookId != null
            ? _repository.notesInNotebook(_selectedNotebookId!)
            : const <NoteDocument>[];
        _selectedNoteId = notes.isNotEmpty ? notes.first.id : null;
        _rebuildActiveSession();
      }
    });
  }

  Future<void> createEmptyNote(String title) async {
    final nbId = _selectedNotebookId;
    if (nbId == null) return;
    await _runMutation(() async {
      final created = await _repository.createNote(
        notebookId: nbId,
        title: title,
      );
      _untitledNoteCounter++;
      _showTrashView = false;
      _selectedNoteId = created.id;
      _rebuildActiveSession();
    });
  }

  Future<void> renameNote(String noteId, String newTitle) async {
    await _runMutation(() async {
      final updated = await _repository.renameNote(noteId, newTitle);
      if (_activeSession?.document.id == noteId) {
        _activeSession!.replaceDocument(updated, clearHistory: false);
      }
    });
  }

  Future<void> moveNoteUp(String noteId) async {
    final note = _repository.noteById(noteId);
    if (note == null) return;
    final nb = _repository.notebookById(note.notebookId);
    if (nb == null) return;
    final index = nb.noteIds.indexOf(noteId);
    if (index <= 0) return;
    await _runMutation(() async {
      await _repository.reorderNotesInNotebook(nb.id, index, index - 1);
    });
  }

  Future<void> moveNoteDown(String noteId) async {
    final note = _repository.noteById(noteId);
    if (note == null) return;
    final nb = _repository.notebookById(note.notebookId);
    if (nb == null) return;
    final index = nb.noteIds.indexOf(noteId);
    if (index < 0 || index >= nb.noteIds.length - 1) return;
    await _runMutation(() async {
      await _repository.reorderNotesInNotebook(nb.id, index, index + 1);
    });
  }

  Future<void> moveNoteToNotebook(String noteId, String targetNotebookId) async {
    await _runMutation(() async {
      final updated =
          await _repository.moveNoteToNotebook(noteId, targetNotebookId);
      if (_selectedNoteId == noteId) {
        _selectedNotebookId = targetNotebookId;
        _activeSession?.replaceDocument(updated, clearHistory: false);
      }
    });
  }

  Future<void> setNoteTags(String noteId, List<String> tags) async {
    await _runMutation(() async {
      final updated = await _repository.setNoteTags(noteId, tags);
      if (_activeSession?.document.id == noteId) {
        _activeSession!.replaceDocument(updated, clearHistory: false);
      }
    });
  }

  Future<void> moveNoteToTrash(String noteId) async {
    await _runMutation(() async {
      await _repository.moveNoteToTrash(noteId);
      if (_selectedNoteId == noteId) {
        final notes = visibleNotes;
        _selectedNoteId = notes.isNotEmpty ? notes.first.id : null;
        _rebuildActiveSession();
      }
      _statusBanner = const StatusBannerData(kind: StatusBannerKind.trashed);
    });
  }

  Future<void> restoreNoteFromTrash(
    String noteId, {
    required String restoredNotebookTitle,
  }) async {
    await _runMutation(() async {
      final restored = await _repository.restoreNoteFromTrash(
        noteId,
        restoredNotebookTitle: restoredNotebookTitle,
      );
      _selectedNotebookId = restored.notebookId;
      _selectedNoteId = restored.id;
      _showTrashView = false;
      _rebuildActiveSession();
      _statusBanner = const StatusBannerData(kind: StatusBannerKind.restored);
    });
  }

  Future<void> permanentlyDeleteNote(String noteId) async {
    await _runMutation(() async {
      await _repository.permanentlyDeleteNote(noteId);
      if (_selectedNoteId == noteId) {
        _selectedNoteId = null;
        _activeSession = null;
      }
      _statusBanner =
          const StatusBannerData(kind: StatusBannerKind.deletedPermanently);
    });
  }

  Future<void> emptyTrash() async {
    await _runMutation(() async {
      await _repository.emptyTrash();
      _statusBanner =
          const StatusBannerData(kind: StatusBannerKind.deletedPermanently);
    });
  }

  // ---------------------------------------------------------------------------
  // Pages
  // ---------------------------------------------------------------------------

  Future<void> addPageToActiveNote() async {
    final session = _activeSession;
    if (session == null) return;
    await _runMutation(() async {
      await _repository.saveNote(session.document);
      final updated = await _repository.addPage(session.document.id);
      session.replaceDocument(updated, clearHistory: false);
      session.selectPage(updated.pages.length - 1);
    });
  }

  Future<void> deleteActivePage() async {
    final session = _activeSession;
    if (session == null || session.document.pages.length <= 1) return;
    await _runMutation(() async {
      await _repository.saveNote(session.document);
      final targetIndex = session.activePageIndex;
      final updated =
          await _repository.deletePage(session.document.id, targetIndex);
      session.replaceDocument(updated, clearHistory: false);
      final nextIndex = targetIndex >= updated.pages.length
          ? updated.pages.length - 1
          : targetIndex;
      session.selectPage(nextIndex);
    });
  }

  Future<void> moveActivePageEarlier() async {
    final session = _activeSession;
    if (session == null || session.activePageIndex <= 0) return;
    await _runMutation(() async {
      await _repository.saveNote(session.document);
      final currentIndex = session.activePageIndex;
      final updated = await _repository.reorderPages(
        session.document.id,
        currentIndex,
        currentIndex - 1,
      );
      session.replaceDocument(updated, clearHistory: false);
      session.selectPage(currentIndex - 1);
    });
  }

  Future<void> moveActivePageLater() async {
    final session = _activeSession;
    if (session == null ||
        session.activePageIndex >= session.document.pages.length - 1) {
      return;
    }
    await _runMutation(() async {
      await _repository.saveNote(session.document);
      final currentIndex = session.activePageIndex;
      final updated = await _repository.reorderPages(
        session.document.id,
        currentIndex,
        currentIndex + 1,
      );
      session.replaceDocument(updated, clearHistory: false);
      session.selectPage(currentIndex + 1);
    });
  }

  // ---------------------------------------------------------------------------
  // Canvas & Tool controls
  // ---------------------------------------------------------------------------

  void handleActiveSessionChanged() {
    notifyListeners();
  }

  void setToolMode(CanvasToolMode mode) {
    final session = _activeSession;
    if (session == null) return;
    session.setToolMode(mode);
    notifyListeners();
  }

  void setStylusOnlyDraw(bool enabled) {
    final session = _activeSession;
    if (session == null) return;
    session.setStylusOnlyDraw(enabled);
    notifyListeners();
  }

  void setEraserMode(EraserMode mode) {
    final session = _activeSession;
    if (session == null) return;
    session.setEraserMode(mode);
    notifyListeners();
  }

  void setEraserRadiusPt(double radiusPt) {
    final session = _activeSession;
    if (session == null) return;
    session.setEraserRadiusPt(radiusPt);
    notifyListeners();
  }

  void recolorSelection(int colorArgb) {
    final session = _activeSession;
    if (session == null || !session.recolorSelection(colorArgb)) return;
    notifyListeners();
  }

  void scaleSelection(double scaleFactor) {
    final session = _activeSession;
    if (session == null || !session.scaleSelection(scaleFactor)) return;
    notifyListeners();
  }

  void duplicateSelection() {
    final session = _activeSession;
    if (session == null || !session.duplicateSelection()) return;
    notifyListeners();
  }

  void deleteSelection() {
    final session = _activeSession;
    if (session == null || !session.deleteSelection()) return;
    notifyListeners();
  }

  void clearSelection() {
    final session = _activeSession;
    if (session == null) return;
    session.clearSelection();
    notifyListeners();
  }

  void setStylusButtonAction(StylusButton button, StylusAction action) {
    _stylusActionConfig = _stylusActionConfig.withBinding(button, action);
    notifyListeners();
  }

  void handleStylusActionEvent(
    StylusActionEvent event,
    StylusCapabilities capabilities,
  ) {
    final session = _activeSession;
    if (session == null) return;
    final resolution = _stylusActionConfig.resolveAction(
      event.button,
      capabilities,
    );
    final resolved = resolution.resolvedAction;
    if (resolved == null) return;
    if (session.applyStylusAction(resolved)) {
      notifyListeners();
    }
  }

  void setActiveColor(int colorArgb) {
    final session = _activeSession;
    if (session == null) return;
    if (session.toolMode == CanvasToolMode.highlighter) {
      final current = session.highlighterConfig;
      session.setHighlighterConfig(
        StrokeToolConfig(
          kind: current.kind,
          colorArgb: colorArgb,
          baseWidthPt: current.baseWidthPt,
          opacity: current.opacity,
        ),
      );
    } else {
      final current = session.penConfig;
      session.setPenConfig(
        StrokeToolConfig(
          kind: current.kind,
          colorArgb: colorArgb,
          baseWidthPt: current.baseWidthPt,
          opacity: current.opacity,
        ),
      );
    }
    notifyListeners();
  }

  void setActiveWidthPt(double widthPt) {
    final session = _activeSession;
    if (session == null) return;
    if (session.toolMode == CanvasToolMode.highlighter) {
      final current = session.highlighterConfig;
      session.setHighlighterConfig(
        StrokeToolConfig(
          kind: current.kind,
          colorArgb: current.colorArgb,
          baseWidthPt: widthPt,
          opacity: current.opacity,
        ),
      );
    } else {
      final current = session.penConfig;
      session.setPenConfig(
        StrokeToolConfig(
          kind: current.kind,
          colorArgb: current.colorArgb,
          baseWidthPt: widthPt,
          opacity: current.opacity,
        ),
      );
    }
    notifyListeners();
  }

  void undo() {
    final session = _activeSession;
    if (session == null || !session.undo()) return;
    notifyListeners();
  }

  void redo() {
    final session = _activeSession;
    if (session == null || !session.redo()) return;
    notifyListeners();
  }

  void cycleThemeMode() {
    _themeMode = switch (_themeMode) {
      ThemeMode.system => ThemeMode.light,
      ThemeMode.light => ThemeMode.dark,
      ThemeMode.dark => ThemeMode.system,
    };
    notifyListeners();
  }

  void toggleLocale() {
    _locale = _locale.languageCode == 'en'
        ? const Locale('ar')
        : const Locale('en');
    notifyListeners();
  }

  void toggleStylusProbe() {
    _showStylusProbe = !_showStylusProbe;
    notifyListeners();
  }

  Future<void> saveActiveNoteToArchive() async {
    final session = _activeSession;
    if (session == null) return;

    await _runMutation(() async {
      await _repository.saveNote(session.document);
      session.markSaved();
      _statusBanner = StatusBannerData(
        kind: StatusBannerKind.saved,
        formatVersion: notedArchiveFormatVersion,
        pageCount: session.document.pages.length,
        strokeCount: session.document.totalStrokeCount,
      );
    });
  }

  Future<void> reopenActiveNoteFromArchive() async {
    final noteId = _selectedNoteId;
    final session = _activeSession;
    if (noteId == null || session == null) return;

    await _runMutation(() async {
      final loaded = await _repository.reloadNoteFromArchive(noteId);
      if (loaded == null) {
        _statusBanner = const StatusBannerData(kind: StatusBannerKind.notFound);
      } else {
        session.replaceDocument(loaded);
        _statusBanner = StatusBannerData(
          kind: StatusBannerKind.reopened,
          formatVersion: notedArchiveFormatVersion,
          pageCount: loaded.pages.length,
          strokeCount: loaded.totalStrokeCount,
        );
      }
    });
  }

  Future<void> exportActiveNoteToPdf() async {
    await _exportActive(formatId: pdfExportFormatId, label: 'PDF');
  }

  Future<void> exportActivePageToPng() async {
    final session = _activeSession;
    if (session == null) return;
    await _exportActive(
      formatId: pngExportFormatId,
      label: 'PNG',
      pageIndex: session.activePageIndex,
    );
  }

  Future<void> _exportActive({
    required String formatId,
    required String label,
    int? pageIndex,
  }) async {
    final session = _activeSession;
    if (session == null) return;
    await _runMutation(() async {
      await _repository.saveNote(session.document);
      session.markSaved();
      final payload = _repository.exportNoteToFormat(
        session.document.id,
        formatId,
        pageIndex: pageIndex,
      );
      String destination = payload.suggestedFileName;
      final root = _libraryRootPath;
      if (root != null) {
        final sep = Platform.pathSeparator;
        final exportDir = Directory('$root${sep}exports');
        if (!exportDir.existsSync()) {
          exportDir.createSync(recursive: true);
        }
        final outFile = File('${exportDir.path}$sep${payload.suggestedFileName}');
        outFile.writeAsBytesSync(payload.bytes, flush: true);
        destination = outFile.path;
      }
      _statusBanner = StatusBannerData(
        kind: StatusBannerKind.exported,
        formatLabel: label,
        byteLength: payload.bytes.length,
        filePath: destination,
      );
    });
  }

  Future<void> importFileFromPath(String rawPath) async {
    final trimmed = rawPath.trim().replaceAll('"', '');
    final nbId = _selectedNotebookId;
    if (trimmed.isEmpty || nbId == null) return;

    await _runMutation(() async {
      final file = File(trimmed);
      final bytes = await file.readAsBytes();
      final fileName = file.uri.pathSegments.isNotEmpty
          ? file.uri.pathSegments.last
          : trimmed;
      final imported = await _repository.importExternalFile(
        notebookId: nbId,
        fileName: fileName,
        bytes: bytes,
      );
      _showTrashView = false;
      _searchQuery = '';
      _selectedTagFilter = null;
      _selectedNoteId = imported.note.id;
      _rebuildActiveSession();
      _statusBanner = StatusBannerData(
        kind: StatusBannerKind.imported,
        title: imported.note.title,
        pageCount: imported.note.pages.length,
      );
    });
  }

  Future<void> _runMutation(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      _statusBanner = StatusBannerData(
        kind: StatusBannerKind.error,
        errorMessage: error.toString(),
      );
    }
    notifyListeners();
  }

  void _rebuildActiveSession() {
    final note = selectedNote;
    if (note == null) {
      _activeSession = null;
      return;
    }
    final previous = _activeSession;
    _activeSession = CanvasEditSession(
      document: note,
      toolMode: previous?.toolMode ?? CanvasToolMode.pen,
      penConfig: previous?.penConfig ?? CanvasEditSession.defaultPenConfig,
      highlighterConfig: previous?.highlighterConfig ??
          CanvasEditSession.defaultHighlighterConfig,
      stylusOnlyDraw: previous?.stylusOnlyDraw ?? false,
    );
  }
}
