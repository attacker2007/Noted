import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:noted_core/noted_core.dart';
import 'package:noted_flutter/pdf/native_pdf_renderer.dart';
import 'package:noted_flutter/state/app_settings.dart';
import 'package:noted_flutter/state/platform_io.dart';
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
  insertedImagePage,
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
    AppSettingsStore? settingsStore,
    String? libraryRootPath,
  })  : _customRepository = repository,
        _customSettingsStore = settingsStore,
        _libraryRootPath = libraryRootPath {
    _repository = repository ?? LocalLibraryRepository.memory();
    _settingsStore = settingsStore ?? MemoryAppSettingsStore();
    unawaited(loadWorkspace());
  }

  final LocalLibraryRepository? _customRepository;
  final AppSettingsStore? _customSettingsStore;
  String? _libraryRootPath;
  late LocalLibraryRepository _repository;
  late AppSettingsStore _settingsStore;

  WorkspaceViewState _viewState = WorkspaceViewState.loading;
  String? _selectedNotebookId;
  String? _selectedNoteId;
  CanvasEditSession? _activeSession;
  AppSettings _settings = AppSettings();
  bool _isSaving = false;
  bool _pendingSaveRequested = false;
  bool _showStylusProbe = false;
  bool _showTrashView = false;
  String _searchQuery = '';
  String? _selectedTagFilter;
  int _quickPickerRequestId = 0;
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
  ThemeMode get themeMode => _settings.themeMode;
  Locale get locale => Locale(_settings.localeCode);
  CanvasPaperMode get canvasPaperMode => _settings.canvasPaperMode;
  bool get keepAssetsOnWhitePaper => _settings.keepAssetsOnWhitePaper;
  bool get isSidebarOpen => _settings.isSidebarOpen;
  bool get autoSaveEnabled => _settings.autoSaveEnabled;
  bool get isSaving => _isSaving;
  bool get longPressWheelEnabled => _settings.longPressWheelEnabled;
  bool get invertedStylusErases => _settings.invertedStylusErases;
  PageBackgroundType get defaultPageBackground =>
      _settings.defaultPageBackground;
  bool get defaultIsInfinite => _settings.defaultIsInfinite;
  int get quickPickerRequestId => _quickPickerRequestId;
  bool get showStylusProbe => _showStylusProbe;
  bool get showTrashView => _showTrashView;
  String get searchQuery => _searchQuery;
  String? get selectedTagFilter => _selectedTagFilter;
  StylusActionConfig get stylusActionConfig => _settings.stylusActionConfig;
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
    if (kIsWeb) return LocalLibraryRepository.memory();

    if (_libraryRootPath == null) {
      try {
        final docsDir = await getApplicationDocumentsDirectory();
        final sep = platformPathSeparator;
        _libraryRootPath = '${docsDir.path}${sep}noted_library';
      } on MissingPluginException {
        _libraryRootPath = platformFallbackTempPath();
      } catch (_) {
        _libraryRootPath = platformFallbackTempPath();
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

  void _persistSettings(AppSettings next) {
    _settings = next;
    unawaited(_settingsStore.saveSettings(next));
  }

  Future<void> flushAllPendingSaves() async {
    _autoSaveTimer?.cancel();
    await _flushAutoSaveIfNeeded(ignoreInteracting: true);
    await _settingsStore.saveSettings(_settings);
  }

  Future<void> loadWorkspace() async {
    _viewState = WorkspaceViewState.loading;
    _safeNotify();

    try {
      _repository = await _resolveRepository();
      if (_customSettingsStore != null) {
        _settingsStore = _customSettingsStore;
      } else if (!kIsWeb && _customRepository == null && _libraryRootPath != null) {
        _settingsStore = DirectoryAppSettingsStore(_libraryRootPath!);
      } else {
        _settingsStore = MemoryAppSettingsStore();
      }
      final loadedSettings = await _settingsStore.loadSettings();
      if (loadedSettings != null) {
        _settings = loadedSettings;
      }

      await _repository.initialize(seedSampleIfEmpty: true);
      final nbs = _repository.notebooks;
      final savedNbId = _settings.lastSelectedNotebookId;
      if (savedNbId != null && _repository.notebookById(savedNbId) != null) {
        _selectedNotebookId = savedNbId;
      } else {
        _selectedNotebookId = nbs.isNotEmpty ? nbs.first.id : null;
      }

      final savedNoteId = _settings.lastSelectedNoteId;
      if (savedNoteId != null && _repository.noteById(savedNoteId) != null) {
        final savedNote = _repository.noteById(savedNoteId)!;
        _selectedNoteId = savedNote.id;
        _selectedNotebookId = savedNote.notebookId;
      } else {
        final notes = _selectedNotebookId != null
            ? _repository.notesInNotebook(_selectedNotebookId!)
            : const <NoteDocument>[];
        _selectedNoteId = notes.isNotEmpty ? notes.first.id : null;
      }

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
    _persistSettings(_settings.copyWith(isSidebarOpen: !_settings.isSidebarOpen));
    _safeNotify();
  }

  void setSidebarOpen(bool open) {
    if (_settings.isSidebarOpen == open) return;
    _persistSettings(_settings.copyWith(isSidebarOpen: open));
    _safeNotify();
  }

  void setAutoSaveEnabled(bool enabled) {
    if (_settings.autoSaveEnabled == enabled) return;
    _persistSettings(_settings.copyWith(autoSaveEnabled: enabled));
    if (enabled && (_activeSession?.isDirty ?? false)) {
      _scheduleAutoSave();
    } else if (!enabled) {
      _autoSaveTimer?.cancel();
    }
    _safeNotify();
  }

  void setCanvasPaperMode(CanvasPaperMode mode) {
    if (_settings.canvasPaperMode == mode) return;
    _persistSettings(_settings.copyWith(canvasPaperMode: mode));
    _safeNotify();
  }

  void setKeepAssetsOnWhitePaper(bool enabled) {
    if (_settings.keepAssetsOnWhitePaper == enabled) return;
    _persistSettings(_settings.copyWith(keepAssetsOnWhitePaper: enabled));
    _safeNotify();
  }

  void setLongPressWheelEnabled(bool enabled) {
    if (_settings.longPressWheelEnabled == enabled) return;
    _persistSettings(_settings.copyWith(longPressWheelEnabled: enabled));
    _safeNotify();
  }

  void setInvertedStylusErases(bool enabled) {
    if (_settings.invertedStylusErases == enabled) return;
    _persistSettings(_settings.copyWith(invertedStylusErases: enabled));
    _activeSession?.setInvertedStylusErases(enabled);
    _safeNotify();
  }

  void setDefaultPageBackground(PageBackgroundType type) {
    if (type == PageBackgroundType.asset) return;
    if (_settings.defaultPageBackground == type) return;
    _persistSettings(_settings.copyWith(defaultPageBackground: type));
    _safeNotify();
  }

  void setDefaultIsInfinite(bool isInfinite) {
    if (_settings.defaultIsInfinite == isInfinite) return;
    _persistSettings(_settings.copyWith(defaultIsInfinite: isInfinite));
    _safeNotify();
  }

  void setThemeMode(ThemeMode mode) {
    if (_settings.themeMode == mode) return;
    _persistSettings(_settings.copyWith(themeMode: mode));
    _safeNotify();
  }

  void setLocale(Locale locale) {
    if (_settings.localeCode == locale.languageCode) return;
    _persistSettings(_settings.copyWith(localeCode: locale.languageCode));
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
    _persistSettings(
      _settings.copyWith(
        lastSelectedNotebookId: _selectedNotebookId,
        lastSelectedNoteId: _selectedNoteId,
      ),
    );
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
    _persistSettings(
      _settings.copyWith(
        lastSelectedNotebookId: _selectedNotebookId,
        lastSelectedNoteId: _selectedNoteId,
      ),
    );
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
      _persistSettings(
        _settings.copyWith(
          lastSelectedNotebookId: created.id,
          lastSelectedNoteId: null,
        ),
      );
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
        _persistSettings(
          _settings.copyWith(
            lastSelectedNotebookId: _selectedNotebookId,
            lastSelectedNoteId: _selectedNoteId,
          ),
        );
        _rebuildActiveSession();
      }
    });
  }

  Future<void> createEmptyNote(
    String title, {
    bool? isInfinite,
    PageBackgroundType? backgroundType,
  }) async {
    final nbId = _selectedNotebookId;
    if (nbId == null) return;
    await _flushAutoSaveIfNeeded();
    await _runMutation(() async {
      final created = await _repository.createNote(
        notebookId: nbId,
        title: title,
        backgroundType: backgroundType ?? _settings.defaultPageBackground,
        isInfinite: isInfinite ?? _settings.defaultIsInfinite,
      );
      _untitledNoteCounter++;
      _showTrashView = false;
      _selectedNoteId = created.id;
      _persistSettings(
        _settings.copyWith(
          lastSelectedNotebookId: _selectedNotebookId,
          lastSelectedNoteId: created.id,
        ),
      );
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
        _persistSettings(
          _settings.copyWith(
            lastSelectedNotebookId: _selectedNotebookId,
            lastSelectedNoteId: _selectedNoteId,
          ),
        );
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
      _persistSettings(
        _settings.copyWith(
          lastSelectedNotebookId: restored.notebookId,
          lastSelectedNoteId: restored.id,
        ),
      );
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
      final currentBg = session.activePage.background.type;
      final nextBg = currentBg == PageBackgroundType.asset
          ? _settings.defaultPageBackground
          : currentBg;
      final updated = await _repository.addPage(
        session.document.id,
        backgroundType: nextBg,
      );
      session.replaceDocument(updated, clearHistory: false);
      session.selectPage(updated.pages.length - 1);
    });
  }

  void setActivePageLayout(PageBackgroundType type) {
    final session = _activeSession;
    if (session == null || type == PageBackgroundType.asset) return;
    if (session.setActivePageBackground(PageBackground(type: type))) {
      _scheduleAutoSaveIfEnabled();
      _safeNotify();
    }
  }

  void setAllPagesLayout(PageBackgroundType type) {
    final session = _activeSession;
    if (session == null || type == PageBackgroundType.asset) return;
    if (session.setAllPagesBackground(type)) {
      _scheduleAutoSaveIfEnabled();
      _safeNotify();
    }
  }

  void setActivePageInfinite(bool isInfinite) {
    final session = _activeSession;
    if (session == null) return;
    if (session.setActivePageInfinite(isInfinite)) {
      _scheduleAutoSaveIfEnabled();
      _safeNotify();
    }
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
    if (_settings.autoSaveEnabled && (_activeSession?.isDirty ?? false)) {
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
    _persistSettings(_settings.copyWith(stylusOnlyDraw: enabled));
    if (session == null) {
      _safeNotify();
      return;
    }
    session.setStylusOnlyDraw(enabled);
    _safeNotify();
  }

  void setEraserMode(EraserMode mode) {
    final session = _activeSession;
    _persistSettings(_settings.copyWith(eraserMode: mode));
    if (session == null) {
      _safeNotify();
      return;
    }
    session.setEraserMode(mode);
    _safeNotify();
  }

  void setEraserRadiusPt(double radiusPt) {
    final session = _activeSession;
    _persistSettings(_settings.copyWith(eraserRadiusPt: radiusPt));
    if (session == null) {
      _safeNotify();
      return;
    }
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
    final nextConfig = _settings.stylusActionConfig.withBinding(button, action);
    _persistSettings(_settings.copyWith(stylusActionConfig: nextConfig));
    _safeNotify();
  }

  void handleStylusActionEvent(
    StylusActionEvent event,
    StylusCapabilities capabilities,
  ) {
    final session = _activeSession;
    if (session == null) return;
    // Live hardware button events are respected even when the driver status
    // was initially `unknown`; only explicitly `unsupported` buttons or `none`
    // bindings are ignored.
    if (capabilities.buttonStatus(event.button) ==
        StylusCapabilityStatus.unsupported) {
      return;
    }
    final action = _settings.stylusActionConfig.bindings[event.button] ??
        StylusAction.none;
    if (action == StylusAction.none) return;
    if (action == StylusAction.openColorPicker) {
      _quickPickerRequestId++;
      _safeNotify();
      return;
    }
    if (session.applyStylusAction(action)) {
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
      _persistSettings(_settings.copyWith(highlighterColorArgb: colorArgb));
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
      _persistSettings(_settings.copyWith(penColorArgb: colorArgb));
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
      _persistSettings(_settings.copyWith(highlighterWidthPt: widthPt));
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
      _persistSettings(_settings.copyWith(penWidthPt: widthPt));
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
    final next = switch (_settings.themeMode) {
      ThemeMode.system => ThemeMode.light,
      ThemeMode.light => ThemeMode.dark,
      ThemeMode.dark => ThemeMode.system,
    };
    _persistSettings(_settings.copyWith(themeMode: next));
    _safeNotify();
  }

  void toggleLocale() {
    final next = _settings.localeCode == 'en' ? 'ar' : 'en';
    _persistSettings(_settings.copyWith(localeCode: next));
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
    if (_settings.autoSaveEnabled) {
      _scheduleAutoSave();
    }
  }

  void _scheduleAutoSave() {
    _autoSaveTimer?.cancel();
    _autoSaveTimer = Timer(const Duration(milliseconds: 1200), () {
      unawaited(_flushAutoSaveIfNeeded());
    });
  }

  Future<void> _flushAutoSaveIfNeeded({bool ignoreInteracting = false}) async {
    _autoSaveTimer?.cancel();
    final session = _activeSession;
    if (session == null || !session.isDirty) return;
    if (!ignoreInteracting && session.isInteracting) {
      _scheduleAutoSave();
      return;
    }
    if (_isSaving) {
      _pendingSaveRequested = true;
      return;
    }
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
      if (_pendingSaveRequested && (_activeSession?.isDirty ?? false)) {
        _pendingSaveRequested = false;
        _scheduleAutoSave();
      } else {
        _pendingSaveRequested = false;
      }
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

  Future<Map<int, Uint8List>> _buildRenderedPageBackgrounds({
    required NoteDocument note,
    required String formatId,
    int? pageIndex,
  }) async {
    if (formatId != pdfExportFormatId && formatId != pngExportFormatId) {
      return const <int, Uint8List>{};
    }

    final assets = _repository.assetsForNote(note.id);
    if (assets.isEmpty) {
      return const <int, Uint8List>{};
    }

    final assetRefsById = <String, AssetRef>{
      for (final ref in note.assets) ref.id: ref,
    };
    final targetIndices = pageIndex != null
        ? <int>[pageIndex]
        : List<int>.generate(note.pages.length, (int i) => i);

    final rendered = <int, Uint8List>{};
    for (final idx in targetIndices) {
      if (idx < 0 || idx >= note.pages.length) continue;
      final page = note.pages[idx];
      if (page.background.type != PageBackgroundType.asset ||
          page.background.assetId == null) {
        continue;
      }
      final ref = assetRefsById[page.background.assetId!];
      final rawBytes = assets[page.background.assetId!];
      if (ref == null || rawBytes == null || rawBytes.isEmpty) continue;

      if (ref.mimeType == 'application/pdf') {
        final pdfPng = await NativePdfRenderer.instance.renderPage(
          assetId: ref.id,
          pdfBytes: rawBytes,
          pageIndex: page.background.assetPageIndex ?? 0,
          scale: 3.0,
          maxDimension: 3072.0,
        );
        if (pdfPng != null && pdfPng.isNotEmpty) {
          rendered[idx] = pdfPng;
        }
      } else if (formatId == pngExportFormatId &&
          ref.mimeType == 'image/jpeg') {
        final transcoded = await _transcodeImageToPng(rawBytes);
        if (transcoded != null && transcoded.isNotEmpty) {
          rendered[idx] = transcoded;
        }
      }
    }
    return rendered;
  }

  Future<Uint8List?> _transcodeImageToPng(Uint8List imageBytes) async {
    ui.Codec? codec;
    ui.Image? image;
    try {
      codec = await ui.instantiateImageCodec(imageBytes);
      final frame = await codec.getNextFrame();
      image = frame.image;
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      return byteData?.buffer.asUint8List();
    } catch (_) {
      return null;
    } finally {
      image?.dispose();
      codec?.dispose();
    }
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

      ExportedPayload? nativePdfPayload;
      if (formatId == pdfExportFormatId) {
        final note = session.document;
        final assets = _repository.assetsForNote(note.id);
        final targetIndices = pageIndex != null
            ? <int>[pageIndex]
            : List<int>.generate(note.pages.length, (int i) => i);
        final assetRefsById = <String, AssetRef>{
          for (final ref in note.assets) ref.id: ref,
        };
        final hasPdfAssetPage = targetIndices.any((int idx) {
          if (idx < 0 || idx >= note.pages.length) return false;
          final page = note.pages[idx];
          if (page.background.type != PageBackgroundType.asset ||
              page.background.assetId == null) {
            return false;
          }
          return assetRefsById[page.background.assetId!]?.mimeType ==
              'application/pdf';
        });
        if (hasPdfAssetPage) {
          final nativeBytes =
              await NativePdfRenderer.instance.exportAnnotatedPdf(
            note: note,
            assets: assets,
            pageIndex: pageIndex,
          );
          if (nativeBytes != null && nativeBytes.isNotEmpty) {
            final cleanName = note.title
                .trim()
                .toLowerCase()
                .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
                .replaceAll(RegExp(r'^-+|-+$'), '');
            final baseName = cleanName.isEmpty ? 'note' : cleanName;
            nativePdfPayload = ExportedPayload(
              bytes: nativeBytes,
              formatId: pdfExportFormatId,
              fileExtension: pdfFileExtension,
              mimeType: pdfMimeType,
              suggestedFileName: pageIndex != null
                  ? '$baseName-page-${pageIndex + 1}.$pdfFileExtension'
                  : '$baseName.$pdfFileExtension',
            );
          }
        }
      }

      final ExportedPayload payload;
      if (nativePdfPayload != null) {
        payload = nativePdfPayload;
      } else {
        final renderedBackgrounds = await _buildRenderedPageBackgrounds(
          note: session.document,
          formatId: formatId,
          pageIndex: pageIndex,
        );
        payload = _repository.exportNoteToFormat(
          session.document.id,
          formatId,
          pageIndex: pageIndex,
          renderedPageBackgrounds: renderedBackgrounds,
        );
      }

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
      if (!kIsWeb && !savedPath.startsWith('content://')) {
        await platformWriteFileBytesIfEmpty(savedPath, payload.bytes);
      }

      _statusBanner = StatusBannerData(
        kind: StatusBannerKind.exported,
        formatLabel: label,
        byteLength: payload.bytes.length,
        filePath: savedPath,
      );
    });
  }

  Future<Uint8List?> _readPlatformFileBytes(PlatformFile picked) async {
    Uint8List? bytes = picked.bytes;
    if (bytes == null &&
        !kIsWeb &&
        picked.path != null &&
        picked.path!.isNotEmpty) {
      bytes = await platformReadFileBytes(picked.path!);
    }
    if (bytes == null && picked.readStream != null) {
      final builder = BytesBuilder(copy: false);
      await for (final chunk in picked.readStream!) {
        builder.add(chunk);
      }
      bytes = builder.takeBytes();
    }
    return bytes;
  }

  /// Opens the native OS file manager to pick `.pdf`, `.png`, `.jpg`, `.jpeg`,
  /// or `.noted`. Canceling exits cleanly without error or crash.
  Future<void> importFileViaPicker() async {
    final nbId = _selectedNotebookId;
    if (nbId == null) return;

    await _runMutation(() async {
      final FilePickerResult? result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const <String>['pdf', 'png', 'jpg', 'jpeg', 'noted'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) {
        // User canceled the picker — clean no-op.
        return;
      }

      final picked = result.files.first;
      final Uint8List? bytes = await _readPlatformFileBytes(picked);
      if (bytes == null || bytes.isEmpty) {
        throw const ArchiveFormatException(
          'Could not read bytes from the selected file.',
        );
      }

      PdfInspectResult? preInspectedPdf;
      if (picked.name.toLowerCase().endsWith('.pdf')) {
        preInspectedPdf = await NativePdfRenderer.instance.inspectPdf(bytes);
      }

      final imported = await _repository.importExternalFile(
        notebookId: nbId,
        fileName: picked.name,
        bytes: bytes,
        preInspectedPdf: preInspectedPdf,
      );
      _showTrashView = false;
      _searchQuery = '';
      _selectedTagFilter = null;
      _selectedNoteId = imported.note.id;
      _persistSettings(
        _settings.copyWith(
          lastSelectedNotebookId: nbId,
          lastSelectedNoteId: imported.note.id,
        ),
      );
      _rebuildActiveSession();
      _statusBanner = StatusBannerData(
        kind: StatusBannerKind.imported,
        title: imported.note.title,
        pageCount: imported.note.pages.length,
      );
    });
  }

  /// Picks a PNG or JPEG image and appends it as a new page on the active note.
  Future<void> insertImagePageViaPicker() async {
    final session = _activeSession;
    if (session == null) return;

    await _runMutation(() async {
      final FilePickerResult? result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const <String>['png', 'jpg', 'jpeg'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) {
        return;
      }

      final picked = result.files.first;
      final Uint8List? bytes = await _readPlatformFileBytes(picked);
      if (bytes == null || bytes.isEmpty) {
        throw const ArchiveFormatException(
          'Could not read bytes from the selected file.',
        );
      }

      await _repository.saveNote(session.document);
      final updated = await _repository.addImagePageToNote(
        noteId: session.document.id,
        fileName: picked.name,
        imageBytes: bytes,
      );
      session.replaceDocument(updated, clearHistory: false);
      session.selectPage(updated.pages.length - 1);
      _statusBanner = StatusBannerData(
        kind: StatusBannerKind.insertedImagePage,
        title: picked.name,
        pageCount: updated.pages.length,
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
      penConfig: previous?.penConfig ??
          StrokeToolConfig(
            kind: StrokeToolKind.pen,
            colorArgb: _settings.penColorArgb,
            baseWidthPt: _settings.penWidthPt,
            opacity: 1.0,
          ),
      highlighterConfig: previous?.highlighterConfig ??
          StrokeToolConfig(
            kind: StrokeToolKind.highlighter,
            colorArgb: _settings.highlighterColorArgb,
            baseWidthPt: _settings.highlighterWidthPt,
            opacity: 0.40,
          ),
      eraserMode: previous?.eraserMode ?? _settings.eraserMode,
      eraserRadiusPt: previous?.eraserRadiusPt ?? _settings.eraserRadiusPt,
      stylusOnlyDraw: previous?.stylusOnlyDraw ?? _settings.stylusOnlyDraw,
      invertedStylusErases: _settings.invertedStylusErases,
    );
  }
}
