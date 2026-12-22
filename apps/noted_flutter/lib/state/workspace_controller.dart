import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:noted_core/noted_core.dart';
import 'package:path_provider/path_provider.dart';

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
/// theme/locale/paper settings, debounced auto-save, native OS file picking,
/// and the active [CanvasEditSession].
class WorkspaceController extends ChangeNotifier {
  WorkspaceController({
    LocalLibraryRepository? repository,
    String? libraryRootPath,
  })  : _customRepository = repository,
        _libraryRootPath = libraryRootPath {
    _repository = repository ?? LocalLibraryRepository.memory();
    unawaited(loadWorkspace());
  }

  final LocalLibraryRepository? _customRepository;
  String? _libraryRootPath;
  late LocalLibraryRepository _repository;

  WorkspaceViewState _viewState = WorkspaceViewState.loading;
  String? _selectedNotebookId;
  String? _selectedNoteId;
  CanvasEditSession? _activeSession;
  ThemeMode _themeMode = ThemeMode.system;
  Locale _locale = const Locale('en');
  CanvasPaperMode _canvasPaperMode = CanvasPaperMode.followAppTheme;
  bool _keepAssetsOnWhitePaper = true;
  bool _isSidebarOpen = true;
  bool _autoSaveEnabled = true;
  bool _isSaving = false;
  bool _longPressWheelEnabled = true;
  bool _invertedStylusErases = true;
  bool _showStylusProbe = false;
  bool _showTrashView = false;
  String _searchQuery = '';
  String? _selectedTagFilter;
  StylusActionConfig _stylusActionConfig = StylusActionConfig();
  StatusBannerData? _statusBanner;
  Timer? _autoSaveTimer;
  int _untitledNoteCounter = 1;
  int _untitledNotebookCounter = 1;
  bool _disposed = false;

  WorkspaceViewState get viewState => _viewState;
  List<Notebook> get notebooks => _repository.notebooks;
  List<TrashedNoteEntry> get trashedNotes => _repository.trashedNotes;
  List<String> get availableTags => _repository.listAllTags();
  String? get selectedNotebookId => _selectedNotebookId;
  String? get selectedNoteId => _selectedNoteId;
  CanvasEditSession? get activeSession => _activeSession;
  ThemeMode get themeMode => _themeMode;
  Locale get locale => _locale;
  CanvasPaperMode get canvasPaperMode => _canvasPaperMode;
  bool get keepAssetsOnWhitePaper => _keepAssetsOnWhitePaper;
  bool get isSidebarOpen => _isSidebarOpen;
  bool get autoSaveEnabled => _autoSaveEnabled;
  bool get isSaving => _isSaving;
  bool get longPressWheelEnabled => _longPressWheelEnabled;
  bool get invertedStylusErases => _invertedStylusErases;
  bool get showStylusProbe => _showStylusProbe;
  bool get showTrashView => _showTrashView;
  String get searchQuery => _searchQuery;
  String? get selectedTagFilter => _selectedTagFilter;
  StylusActionConfig get stylusActionConfig => _stylusActionConfig;
  StatusBannerData? get statusBanner => _statusBanner;

  bool get isFiltering =>
      _searchQuery.trim().isNotEmpty || _selectedTagFilter != null;

  @override
  void dispose() {
    _disposed = true;
    _autoSaveTimer?.cancel();
    super.dispose();
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<LocalLibraryRepository> _resolveRepository() async {
    final custom = _customRepository;
    if (custom != null) return custom;

    if (_libraryRootPath == null) {
      try {
        final docsDir = await getApplicationDocumentsDirectory();
        final sep = Platform.pathSeparator;
        _libraryRootPath = '${docsDir.path}${sep}noted_library';
      } on MissingPluginException {
        _libraryRootPath = _fallbackTempPath();
      } catch (_) {
        _libraryRootPath = _fallbackTempPath();
      }
    }

    final root = _libraryRootPath;
    if (root == null) {
      return LocalLibraryRepository.memory();
    }
    try {
      return LocalLibraryRepository.directory(root);
    } catch (_) {
      return LocalLibraryRepository.memory();
    }
  }

  static String? _fallbackTempPath() {
    try {
      final sep = Platform.pathSeparator;
      return '${Directory.systemTemp.path}${sep}noted_local_library';
    } catch (_) {
      return null;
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
    _safeNotify();

    try {
      _repository = await _resolveRepository();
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
    _safeNotify();
  }

  void dismissStatusBanner() {
    if (_statusBanner == null) return;
    _statusBanner = null;
    _safeNotify();
  }

  void toggleSidebar() {
    _isSidebarOpen = !_isSidebarOpen;
    _safeNotify();
  }

  void setSidebarOpen(bool open) {
    if (_isSidebarOpen == open) return;
    _isSidebarOpen = open;
    _safeNotify();
  }

  void setAutoSaveEnabled(bool enabled) {
    if (_autoSaveEnabled == enabled) return;
    _autoSaveEnabled = enabled;
    if (enabled && (_activeSession?.isDirty ?? false)) {
      _scheduleAutoSave();
    } else if (!enabled) {
      _autoSaveTimer?.cancel();
    }
    _safeNotify();
  }

  void setCanvasPaperMode(CanvasPaperMode mode) {
    if (_canvasPaperMode == mode) return;
    _canvasPaperMode = mode;
    _safeNotify();
  }

  void setKeepAssetsOnWhitePaper(bool enabled) {
    if (_keepAssetsOnWhitePaper == enabled) return;
    _keepAssetsOnWhitePaper = enabled;
    _safeNotify();
  }

  void setLongPressWheelEnabled(bool enabled) {
    if (_longPressWheelEnabled == enabled) return;
    _longPressWheelEnabled = enabled;
    _safeNotify();
  }

  void setInvertedStylusErases(bool enabled) {
    if (_invertedStylusErases == enabled) return;
    _invertedStylusErases = enabled;
    _activeSession?.setInvertedStylusErases(enabled);
    _safeNotify();
  }

  void setThemeMode(ThemeMode mode) {
    if (_themeMode == mode) return;
    _themeMode = mode;
    _safeNotify();
  }

  void setLocale(Locale locale) {
    if (_locale == locale) return;
    _locale = locale;
    _safeNotify();
  }

  void setSearchQuery(String query) {
    if (_searchQuery == query) return;
    _searchQuery = query;
    if (query.trim().isNotEmpty && _showTrashView) {
      _showTrashView = false;
    }
    _safeNotify();
  }

  void setSelectedTagFilter(String? tag) {
    if (_selectedTagFilter == tag) return;
    _selectedTagFilter = tag;
    if (tag != null && _showTrashView) {
      _showTrashView = false;
    }
    _safeNotify();
  }

  void setShowTrashView(bool value) {
    if (_showTrashView == value) return;
    _showTrashView = value;
    _safeNotify();
  }

  void selectNotebook(String notebookId) {
    unawaited(_flushAutoSaveIfNeeded());
    _showTrashView = false;
    if (_selectedNotebookId == notebookId && !isFiltering) {
      _safeNotify();
      return;
    }
    _selectedNotebookId = notebookId;
    _searchQuery = '';
    _selectedTagFilter = null;
    final notes = _repository.notesInNotebook(notebookId);
    _selectedNoteId = notes.isNotEmpty ? notes.first.id : null;
    _rebuildActiveSession();
    _statusBanner = null;
    _safeNotify();
  }

  void selectNote(String noteId) {
    final note = _repository.noteById(noteId);
    if (note == null) return;
    unawaited(_flushAutoSaveIfNeeded());
    _selectedNoteId = noteId;
    _selectedNotebookId = note.notebookId;
    _showTrashView = false;
    _rebuildActiveSession();
    _statusBanner = null;
    _safeNotify();
  }

  int nextUntitledNotebookNumber() => _untitledNotebookCounter;
  int nextUntitledNoteNumber() => _untitledNoteCounter;

  Future<void> createEmptyNotebook(String title) async {
    await _flushAutoSaveIfNeeded();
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
    await _flushAutoSaveIfNeeded();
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
    await _flushAutoSaveIfNeeded();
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

  Future<void> moveNoteToNotebook(
    String noteId,
    String targetNotebookId,
  ) async {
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
    await _flushAutoSaveIfNeeded();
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
    if (_autoSaveEnabled && (_activeSession?.isDirty ?? false)) {
      _scheduleAutoSave();
    }
    _safeNotify();
  }

  void setToolMode(CanvasToolMode mode) {
    final session = _activeSession;
    if (session == null) return;
    session.setToolMode(mode);
    _safeNotify();
  }

  void setStylusOnlyDraw(bool enabled) {
    final session = _activeSession;
    if (session == null) return;
    session.setStylusOnlyDraw(enabled);
    _safeNotify();
  }

  void setEraserMode(EraserMode mode) {
    final session = _activeSession;
    if (session == null) return;
    session.setEraserMode(mode);
    _safeNotify();
  }

  void setEraserRadiusPt(double radiusPt) {
    final session = _activeSession;
    if (session == null) return;
    session.setEraserRadiusPt(radiusPt);
    _safeNotify();
  }

  void recolorSelection(int colorArgb) {
    final session = _activeSession;
    if (session == null || !session.recolorSelection(colorArgb)) return;
    _scheduleAutoSaveIfEnabled();
    _safeNotify();
  }

  void scaleSelection(double scaleFactor) {
    final session = _activeSession;
    if (session == null || !session.scaleSelection(scaleFactor)) return;
    _scheduleAutoSaveIfEnabled();
    _safeNotify();
  }

  void duplicateSelection() {
    final session = _activeSession;
    if (session == null || !session.duplicateSelection()) return;
    _scheduleAutoSaveIfEnabled();
    _safeNotify();
  }

  void deleteSelection() {
    final session = _activeSession;
    if (session == null || !session.deleteSelection()) return;
    _scheduleAutoSaveIfEnabled();
    _safeNotify();
  }

  void clearSelection() {
    final session = _activeSession;
    if (session == null) return;
    session.clearSelection();
    _safeNotify();
  }

  void setStylusButtonAction(StylusButton button, StylusAction action) {
    _stylusActionConfig = _stylusActionConfig.withBinding(button, action);
    _safeNotify();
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
      _scheduleAutoSaveIfEnabled();
      _safeNotify();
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
    _safeNotify();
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
    _safeNotify();
  }

  void undo() {
    final session = _activeSession;
    if (session == null || !session.undo()) return;
    _scheduleAutoSaveIfEnabled();
    _safeNotify();
  }

  void redo() {
    final session = _activeSession;
    if (session == null || !session.redo()) return;
    _scheduleAutoSaveIfEnabled();
    _safeNotify();
  }

  void cycleThemeMode() {
    _themeMode = switch (_themeMode) {
      ThemeMode.system => ThemeMode.light,
      ThemeMode.light => ThemeMode.dark,
      ThemeMode.dark => ThemeMode.system,
    };
    _safeNotify();
  }

  void toggleLocale() {
    _locale = _locale.languageCode == 'en'
        ? const Locale('ar')
        : const Locale('en');
    _safeNotify();
  }

  void toggleStylusProbe() {
    _showStylusProbe = !_showStylusProbe;
    _safeNotify();
  }

  // ---------------------------------------------------------------------------
  // Auto-save & Manual Save / Reopen
  // ---------------------------------------------------------------------------

  void _scheduleAutoSaveIfEnabled() {
    if (_autoSaveEnabled) {
      _scheduleAutoSave();
    }
  }

  void _scheduleAutoSave() {
    _autoSaveTimer?.cancel();
    _autoSaveTimer = Timer(const Duration(milliseconds: 1200), () {
      unawaited(_flushAutoSaveIfNeeded());
    });
  }

  Future<void> _flushAutoSaveIfNeeded() async {
    _autoSaveTimer?.cancel();
    final session = _activeSession;
    if (session == null || !session.isDirty) return;
    _isSaving = true;
    _safeNotify();
    try {
      await _repository.saveNote(session.document);
      session.markSaved();
    } catch (error) {
      _statusBanner = StatusBannerData(
        kind: StatusBannerKind.error,
        errorMessage: error.toString(),
      );
    } finally {
      _isSaving = false;
      _safeNotify();
    }
  }

  Future<void> saveActiveNoteToArchive() async {
    _autoSaveTimer?.cancel();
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
    _autoSaveTimer?.cancel();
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

  // ---------------------------------------------------------------------------
  // Native OS File Manager Import & Save-As Export
  // ---------------------------------------------------------------------------

  Future<void> exportActiveNoteToPdf() async {
    await _exportActiveWithSaveDialog(formatId: pdfExportFormatId, label: 'PDF');
  }

  Future<void> exportActivePageToPng() async {
    final session = _activeSession;
    if (session == null) return;
    await _exportActiveWithSaveDialog(
      formatId: pngExportFormatId,
      label: 'PNG',
      pageIndex: session.activePageIndex,
    );
  }

  Future<void> exportActiveNoteToArchive() async {
    await _exportActiveWithSaveDialog(
      formatId: notedArchiveFormatId,
      label: '.noted',
    );
  }

  Future<void> _exportActiveWithSaveDialog({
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

      final String? savedPath = await FilePicker.saveFile(
        fileName: payload.suggestedFileName,
        bytes: payload.bytes,
        type: FileType.custom,
        allowedExtensions: <String>[payload.fileExtension],
      );

      // User canceled the native Save dialog.
      if (savedPath == null) {
        return;
      }

      // Desktop saveFile dialogs may return a path without writing bytes.
      try {
        if (!savedPath.startsWith('content://')) {
          final target = File(savedPath);
          if (!target.existsSync() || target.lengthSync() == 0) {
            target.writeAsBytesSync(payload.bytes, flush: true);
          }
        }
      } catch (_) {
        // Ignore on Android/iOS when the picker already persisted the bytes.
      }

      _statusBanner = StatusBannerData(
        kind: StatusBannerKind.exported,
        formatLabel: label,
        byteLength: payload.bytes.length,
        filePath: savedPath,
      );
    });
  }

  /// Opens the native OS file manager to pick `.pdf`, `.png`, `.jpg`, `.jpeg`,
  /// or `.noted`. Canceling exits cleanly without error or crash.
  Future<void> importFileViaPicker() async {
    final nbId = _selectedNotebookId;
    if (nbId == null) return;

    await _runMutation(() async {
      final List<PlatformFile> files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const <String>['pdf', 'png', 'jpg', 'jpeg', 'noted'],
      );
      if (files.isEmpty) {
        // User canceled the picker — clean no-op.
        return;
      }

      final picked = files.first;
      Uint8List? bytes = picked.bytes;
      if (bytes == null && picked.path != null && picked.path!.isNotEmpty) {
        bytes = await File(picked.path!).readAsBytes();
      }
      if (bytes == null && picked.readStream != null) {
        final builder = BytesBuilder(copy: false);
        await for (final chunk in picked.readStream!) {
          builder.add(chunk);
        }
        bytes = builder.takeBytes();
      }

      if (bytes == null || bytes.isEmpty) {
        throw const ArchiveFormatException(
          'Could not read bytes from the selected file.',
        );
      }

      final imported = await _repository.importExternalFile(
        notebookId: nbId,
        fileName: picked.name,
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
    _safeNotify();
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
      eraserMode: previous?.eraserMode ?? EraserMode.wholeStroke,
      eraserRadiusPt: previous?.eraserRadiusPt ?? 12.0,
      stylusOnlyDraw: previous?.stylusOnlyDraw ?? false,
      invertedStylusErases: _invertedStylusErases,
    );
  }
}
