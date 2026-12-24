import 'dart:collection';
import 'dart:math' as math;

import '../models/note_models.dart';
import '../stylus/stylus_input.dart';
import 'canvas_viewport.dart';
import 'stroke_geometry.dart';

/// Interactive canvas tool modes.
enum CanvasToolMode {
  pen,
  highlighter,
  eraser,
  lasso,
  navigate,
}

/// Eraser behavior mode.
enum EraserMode {
  wholeStroke,
  partial,
}

/// Snapshot of an in-progress stroke before pointer lift commits it.
class ActiveStrokeDraft {
  ActiveStrokeDraft({
    required this.id,
    required this.layerId,
    required this.tool,
    required this.inputSource,
    required bool hasRealPressure,
    required bool hasRealTilt,
    required List<StrokePoint> points,
    required DateTime startedAtUtc,
    required this.startTimestampUs,
  })  : _hasRealPressure = hasRealPressure,
        _hasRealTilt = hasRealTilt,
        startedAtUtc = startedAtUtc.toUtc(),
        points = List<StrokePoint>.unmodifiable(points);

  ActiveStrokeDraft._backed({
    required this.id,
    required this.layerId,
    required this.tool,
    required this.inputSource,
    required bool hasRealPressure,
    required bool hasRealTilt,
    required List<StrokePoint> backingPoints,
    required DateTime startedAtUtc,
    required this.startTimestampUs,
  })  : _hasRealPressure = hasRealPressure,
        _hasRealTilt = hasRealTilt,
        startedAtUtc = startedAtUtc.toUtc(),
        points = UnmodifiableListView<StrokePoint>(backingPoints);

  final String id;
  final String layerId;
  final StrokeToolConfig tool;
  final InputSourceKind inputSource;
  bool _hasRealPressure = false;
  bool _hasRealTilt = false;
  final List<StrokePoint> points;
  final DateTime startedAtUtc;
  final int startTimestampUs;

  bool get hasRealPressure => _hasRealPressure;
  bool get hasRealTilt => _hasRealTilt;

  Stroke toStroke() {
    return Stroke(
      id: id,
      layerId: layerId,
      createdAtUtc: startedAtUtc,
      tool: tool,
      inputSource: inputSource,
      hasRealPressure: _hasRealPressure,
      hasRealTilt: _hasRealTilt,
      points: List<StrokePoint>.of(points),
    );
  }
}

class _TrackedPointer {
  _TrackedPointer({
    required this.x,
    required this.y,
    required this.kind,
  });

  double x;
  double y;
  InputSourceKind kind;
}

/// Pure-Dart editing controller for a handwriting canvas.
///
/// Consumes normalized [StylusPointerSample] events in viewport pixel space,
/// converts committed ink into page-coordinate (`pt`) [Stroke] objects,
/// preserves unavailable sensor fields strictly as `null`, manages undo/redo,
/// supports whole/partial erasing and lasso selection transforms, and guards
/// against accidental edits during two-finger pan/zoom or navigate mode.
class CanvasEditSession {
  CanvasEditSession({
    required NoteDocument document,
    int activePageIndex = 0,
    CanvasToolMode toolMode = CanvasToolMode.pen,
    StrokeToolConfig penConfig = defaultPenConfig,
    StrokeToolConfig highlighterConfig = defaultHighlighterConfig,
    EraserMode eraserMode = EraserMode.wholeStroke,
    double eraserRadiusPt = 12.0,
    bool stylusOnlyDraw = false,
    bool invertedStylusErases = true,
    CanvasViewport viewport = const CanvasViewport.identity(),
    this.maxHistoryEntries = 100,
    DateTime Function()? clock,
  })  : _document = document,
        _activePageIndex =
            _clampPageIndex(activePageIndex, document.pages.length),
        _toolMode = toolMode,
        _previousDrawTool = toolMode == CanvasToolMode.highlighter
            ? CanvasToolMode.highlighter
            : CanvasToolMode.pen,
        _penConfig = penConfig,
        _highlighterConfig = highlighterConfig,
        _eraserMode = eraserMode,
        _eraserRadiusPt = eraserRadiusPt.clamp(4.0, 48.0),
        _stylusOnlyDraw = stylusOnlyDraw,
        _invertedStylusErases = invertedStylusErases,
        _viewport = viewport,
        _clock = clock ?? DateTime.now;

  static const StrokeToolConfig defaultPenConfig = StrokeToolConfig(
    kind: StrokeToolKind.pen,
    colorArgb: 0xFF1F2937,
    baseWidthPt: 2.2,
    opacity: 1.0,
  );

  static const StrokeToolConfig defaultHighlighterConfig = StrokeToolConfig(
    kind: StrokeToolKind.highlighter,
    colorArgb: 0xFFFDE047,
    baseWidthPt: 14.0,
    opacity: 0.40,
  );

  static const double _minPointDistancePt = 0.25;
  static const double _minLassoPointDistancePt = 1.0;

  final int maxHistoryEntries;
  final DateTime Function() _clock;

  NoteDocument _document;
  int _activePageIndex;
  CanvasToolMode _toolMode;
  CanvasToolMode _previousDrawTool;
  StrokeToolConfig _penConfig;
  StrokeToolConfig _highlighterConfig;
  EraserMode _eraserMode;
  double _eraserRadiusPt;
  bool _stylusOnlyDraw;
  bool _invertedStylusErases;
  CanvasViewport _viewport;
  bool _isDirty = false;
  bool _isMultiTouchNavigating = false;

  final List<NoteDocument> _undoStack = <NoteDocument>[];
  final List<NoteDocument> _redoStack = <NoteDocument>[];
  final Map<int, _TrackedPointer> _activePointers = <int, _TrackedPointer>{};

  // Active pen/highlighter stroke state
  ActiveStrokeDraft? _activeDraft;
  final List<StrokePoint> _activeDraftPoints = <StrokePoint>[];
  int _activeDraftRevision = 0;
  int _committedRevision = 0;
  int? _activeDraftPointerId;

  // Active eraser state
  bool _isErasing = false;
  int? _eraserPointerId;
  bool _eraserUndoPushed = false;
  CanvasPoint? _lastEraserPointPt;
  CanvasPoint? _activeEraserPositionPt;

  // Active lasso / selection state
  final Set<String> _selectedStrokeIds = <String>{};
  List<CanvasPoint> _activeLassoPolygon = <CanvasPoint>[];
  int? _lassoPointerId;
  bool _isDraggingSelection = false;
  bool _selectionDragUndoPushed = false;
  CanvasPoint? _lastSelectionDragPt;

  int _strokeSequence = 1;

  NoteDocument get document => _document;
  int get activePageIndex => _activePageIndex;
  NotePage get activePage => _document.pages[_activePageIndex];
  CanvasToolMode get toolMode => _toolMode;
  StrokeToolConfig get penConfig => _penConfig;
  StrokeToolConfig get highlighterConfig => _highlighterConfig;
  EraserMode get eraserMode => _eraserMode;
  double get eraserRadiusPt => _eraserRadiusPt;
  bool get stylusOnlyDraw => _stylusOnlyDraw;
  bool get invertedStylusErases => _invertedStylusErases;
  CanvasViewport get viewport => _viewport;
  ActiveStrokeDraft? get activeDraft => _activeDraft;
  int get activeDraftRevision => _activeDraftRevision;
  int get committedRevision => _committedRevision;
  bool get isInteracting =>
      _activeDraft != null ||
      _isErasing ||
      _lassoPointerId != null ||
      _activePointers.isNotEmpty;
  CanvasPoint? get activeEraserPositionPt => _activeEraserPositionPt;
  List<CanvasPoint> get activeLassoPolygon =>
      List<CanvasPoint>.unmodifiable(_activeLassoPolygon);
  Set<String> get selectedStrokeIds =>
      Set<String>.unmodifiable(_selectedStrokeIds);
  bool get hasSelection => _selectedStrokeIds.isNotEmpty;
  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;
  bool get isDirty => _isDirty;
  bool get isMultiTouchNavigating => _isMultiTouchNavigating;

  SelectionBounds? get selectionBounds {
    if (_selectedStrokeIds.isEmpty || _document.pages.isEmpty) return null;
    final selected = activePage.strokes
        .where((s) => _selectedStrokeIds.contains(s.id))
        .toList(growable: false);
    return computeSelectionBounds(selected);
  }

  StrokeToolConfig get activeToolConfig {
    return _toolMode == CanvasToolMode.highlighter
        ? _highlighterConfig
        : _penConfig;
  }

  void setToolMode(CanvasToolMode mode) {
    if (_toolMode == mode) return;
    _cancelActiveInteractions();
    if (mode != CanvasToolMode.lasso && _selectedStrokeIds.isNotEmpty) {
      _selectedStrokeIds.clear();
      _committedRevision++;
    }
    if (mode == CanvasToolMode.pen || mode == CanvasToolMode.highlighter) {
      _previousDrawTool = mode;
    }
    _toolMode = mode;
  }

  void setPenConfig(StrokeToolConfig config) {
    assert(config.kind == StrokeToolKind.pen);
    _penConfig = config;
  }

  void setHighlighterConfig(StrokeToolConfig config) {
    assert(config.kind == StrokeToolKind.highlighter);
    _highlighterConfig = config;
  }

  void setEraserMode(EraserMode mode) {
    _eraserMode = mode;
  }

  void setEraserRadiusPt(double radiusPt) {
    _eraserRadiusPt = radiusPt.clamp(4.0, 48.0);
  }

  void setStylusOnlyDraw(bool enabled) {
    if (_stylusOnlyDraw == enabled) return;
    _cancelActiveInteractions();
    _stylusOnlyDraw = enabled;
  }

  void setInvertedStylusErases(bool enabled) {
    _invertedStylusErases = enabled;
  }

  void setViewport(CanvasViewport viewport) {
    _viewport = viewport;
  }

  void selectPage(int index) {
    if (_document.pages.isEmpty) return;
    final clamped = _clampPageIndex(index, _document.pages.length);
    if (_activePageIndex == clamped) return;
    _cancelActiveInteractions();
    _activePointers.clear();
    _isMultiTouchNavigating = false;
    _selectedStrokeIds.clear();
    _activePageIndex = clamped;
    _committedRevision++;
  }

  /// Updates the active page's background template or asset, pushing an undo
  /// snapshot when it actually changes.
  bool setActivePageBackground(PageBackground background) {
    if (_document.pages.isEmpty) return false;
    final current = activePage;
    if (current.background == background) return false;
    _pushUndo(_document);
    _redoStack.clear();
    final updatedPages = List<NotePage>.of(_document.pages);
    updatedPages[_activePageIndex] = current.copyWith(background: background);
    _document = _document.copyWith(
      updatedAtUtc: _clock().toUtc(),
      pages: updatedPages,
    );
    _isDirty = true;
    _committedRevision++;
    return true;
  }

  /// Applies [type] to all non-asset pages in a single undo step.
  bool setAllPagesBackground(PageBackgroundType type) {
    if (_document.pages.isEmpty || type == PageBackgroundType.asset) {
      return false;
    }
    final nextBackground = PageBackground(type: type);
    var changed = false;
    final updatedPages = _document.pages.map((page) {
      if (page.background.type == PageBackgroundType.asset) return page;
      if (page.background == nextBackground) return page;
      changed = true;
      return page.copyWith(background: nextBackground);
    }).toList(growable: false);
    if (!changed) return false;
    _pushUndo(_document);
    _redoStack.clear();
    _document = _document.copyWith(
      updatedAtUtc: _clock().toUtc(),
      pages: updatedPages,
    );
    _isDirty = true;
    _committedRevision++;
    return true;
  }

  /// Toggles Nebo-style auto-expanding unlimited canvas mode for the active page.
  bool setActivePageInfinite(bool isInfinite) {
    if (_document.pages.isEmpty) return false;
    final current = activePage;
    if (current.isInfinite == isInfinite) return false;
    _pushUndo(_document);
    _redoStack.clear();
    final nextWidth =
        isInfinite ? math.max(current.widthPt, 840.0) : current.widthPt;
    final nextHeight =
        isInfinite ? math.max(current.heightPt, 1120.0) : current.heightPt;
    final updatedPages = List<NotePage>.of(_document.pages);
    updatedPages[_activePageIndex] = current.copyWith(
      isInfinite: isInfinite,
      widthPt: nextWidth,
      heightPt: nextHeight,
    );
    _document = _document.copyWith(
      updatedAtUtc: _clock().toUtc(),
      pages: updatedPages,
    );
    _isDirty = true;
    _committedRevision++;
    return true;
  }

  /// Expands the active infinite page in multiples of [expandChunkPt] (default
  /// `432 = 18 * 24` to keep grid/dot/ruled lines aligned) whenever `(xPt, yPt)`
  /// enters [triggerMarginPt] of any edge. Does not push an undo snapshot.
  bool expandActivePageToInclude(
    double xPt,
    double yPt, {
    double triggerMarginPt = 120.0,
    double expandChunkPt = 432.0,
  }) {
    if (_document.pages.isEmpty) return false;
    final page = activePage;
    if (!page.isInfinite || expandChunkPt <= 0) return false;

    var originX = page.originXPt;
    var originY = page.originYPt;
    var width = page.widthPt;
    var height = page.heightPt;
    var expanded = false;

    if (xPt < originX + triggerMarginPt) {
      final deficit = (originX + triggerMarginPt) - xPt;
      final chunks = math.max(1, (deficit / expandChunkPt).ceil());
      final grow = chunks * expandChunkPt;
      originX -= grow;
      width += grow;
      expanded = true;
    }
    if (xPt > originX + width - triggerMarginPt) {
      final deficit = xPt - (originX + width - triggerMarginPt);
      final chunks = math.max(1, (deficit / expandChunkPt).ceil());
      width += chunks * expandChunkPt;
      expanded = true;
    }
    if (yPt < originY + triggerMarginPt) {
      final deficit = (originY + triggerMarginPt) - yPt;
      final chunks = math.max(1, (deficit / expandChunkPt).ceil());
      final grow = chunks * expandChunkPt;
      originY -= grow;
      height += grow;
      expanded = true;
    }
    if (yPt > originY + height - triggerMarginPt) {
      final deficit = yPt - (originY + height - triggerMarginPt);
      final chunks = math.max(1, (deficit / expandChunkPt).ceil());
      height += chunks * expandChunkPt;
      expanded = true;
    }

    if (!expanded) return false;
    final updatedPages = List<NotePage>.of(_document.pages);
    updatedPages[_activePageIndex] = page.copyWith(
      originXPt: originX,
      originYPt: originY,
      widthPt: width,
      heightPt: height,
    );
    _document = _document.copyWith(
      updatedAtUtc: _clock().toUtc(),
      pages: updatedPages,
    );
    _isDirty = true;
    _committedRevision++;
    return true;
  }

  /// Safely cancels and forgets [pointerId], releasing any draft/eraser/lasso
  /// owned by it and clearing multi-touch navigation when no pointers remain.
  void cancelPointer(int pointerId) {
    _activePointers.remove(pointerId);
    if (_activeDraftPointerId == pointerId) {
      _activeDraft = null;
      _activeDraftPoints.clear();
      _activeDraftPointerId = null;
      _activeDraftRevision++;
    }
    if (_eraserPointerId == pointerId) {
      _isErasing = false;
      _eraserPointerId = null;
      _eraserUndoPushed = false;
      _lastEraserPointPt = null;
      _activeEraserPositionPt = null;
    }
    if (_lassoPointerId == pointerId) {
      _isDraggingSelection = false;
      _selectionDragUndoPushed = false;
      _lastSelectionDragPt = null;
      _activeLassoPolygon = <CanvasPoint>[];
      _lassoPointerId = null;
    }
    if (_activePointers.isEmpty) {
      _isMultiTouchNavigating = false;
    }
  }

  void markSaved() {
    _isDirty = false;
  }

  void clearSelection() {
    final hadSelection = _selectedStrokeIds.isNotEmpty;
    _selectedStrokeIds.clear();
    _activeLassoPolygon = <CanvasPoint>[];
    _isDraggingSelection = false;
    if (hadSelection) {
      _committedRevision++;
    }
  }

  /// Discards any in-progress uncommitted stroke draft (e.g., when a
  /// long-press radial shortcut menu opens before pointer lift).
  void cancelActiveDraft() {
    _activeDraft = null;
    _activeDraftPoints.clear();
    _activeDraftPointerId = null;
    _activeDraftRevision++;
  }

  void replaceDocument(
    NoteDocument nextDocument, {
    bool clearHistory = true,
  }) {
    _cancelActiveInteractions();
    _activePointers.clear();
    _isMultiTouchNavigating = false;
    _selectedStrokeIds.clear();
    _document = nextDocument;
    _activePageIndex =
        _clampPageIndex(_activePageIndex, nextDocument.pages.length);
    if (clearHistory) {
      _undoStack.clear();
      _redoStack.clear();
    }
    _isDirty = false;
    _committedRevision++;
  }

  /// Applies a resolved [StylusAction] emitted from a supported pen button.
  ///
  /// Returns `true` when the session handled the action directly.
  bool applyStylusAction(StylusAction action) {
    switch (action) {
      case StylusAction.none:
      case StylusAction.openColorPicker:
        return false;

      case StylusAction.toggleEraser:
        if (_toolMode == CanvasToolMode.eraser) {
          setToolMode(_previousDrawTool);
        } else {
          setToolMode(CanvasToolMode.eraser);
        }
        return true;

      case StylusAction.switchToPreviousTool:
        if (_toolMode == _previousDrawTool) {
          setToolMode(
            _toolMode == CanvasToolMode.pen
                ? CanvasToolMode.highlighter
                : CanvasToolMode.pen,
          );
        } else {
          setToolMode(_previousDrawTool);
        }
        return true;

      case StylusAction.lassoSelect:
        setToolMode(CanvasToolMode.lasso);
        return true;

      case StylusAction.undo:
        return undo();
    }
  }

  /// Processes a single pointer sample whose `(x, y)` coordinates are in
  /// viewport space.
  void handlePointerSample(StylusPointerSample sample) {
    if (sample.phase == StylusPointerPhase.hover) {
      return;
    }

    switch (sample.phase) {
      case StylusPointerPhase.hover:
        return;

      case StylusPointerPhase.down:
        _handlePointerDown(sample);
        return;

      case StylusPointerPhase.move:
        _handlePointerMove(sample);
        return;

      case StylusPointerPhase.up:
        _handlePointerUp(sample);
        return;

      case StylusPointerPhase.cancel:
        _handlePointerCancel(sample);
        return;
    }
  }

  bool undo() {
    if (_undoStack.isEmpty) return false;
    _cancelActiveInteractions();
    _selectedStrokeIds.clear();
    _redoStack.add(_document);
    _document = _undoStack.removeLast();
    _activePageIndex =
        _clampPageIndex(_activePageIndex, _document.pages.length);
    _isDirty = true;
    _committedRevision++;
    return true;
  }

  bool redo() {
    if (_redoStack.isEmpty) return false;
    _cancelActiveInteractions();
    _selectedStrokeIds.clear();
    _undoStack.add(_document);
    _document = _redoStack.removeLast();
    _activePageIndex =
        _clampPageIndex(_activePageIndex, _document.pages.length);
    _isDirty = true;
    _committedRevision++;
    return true;
  }

  // ---------------------------------------------------------------------------
  // Selection transforms
  // ---------------------------------------------------------------------------

  bool recolorSelection(int colorArgb) {
    if (_selectedStrokeIds.isEmpty || _document.pages.isEmpty) return false;
    final currentPage = activePage;
    var changed = false;
    final nextStrokes = currentPage.strokes.map((stroke) {
      if (!_selectedStrokeIds.contains(stroke.id)) return stroke;
      if (stroke.tool.colorArgb == colorArgb) return stroke;
      changed = true;
      return recolorStroke(stroke, colorArgb);
    }).toList(growable: false);

    if (!changed) return false;
    _commitPageStrokes(nextStrokes, pushUndoSnapshot: true);
    return true;
  }

  bool scaleSelection(double scaleFactor) {
    if (_selectedStrokeIds.isEmpty || _document.pages.isEmpty) return false;
    final bounds = selectionBounds;
    if (bounds == null) return false;
    final factor = scaleFactor.clamp(0.25, 4.0);
    if ((factor - 1.0).abs() < 1e-6) return false;

    final nextStrokes = activePage.strokes.map((stroke) {
      if (!_selectedStrokeIds.contains(stroke.id)) return stroke;
      return scaleStrokeAround(
        stroke,
        centerX: bounds.centerX,
        centerY: bounds.centerY,
        scaleFactor: factor,
      );
    }).toList(growable: false);

    _commitPageStrokes(nextStrokes, pushUndoSnapshot: true);
    return true;
  }

  bool duplicateSelection({double offsetX = 18.0, double offsetY = 18.0}) {
    if (_selectedStrokeIds.isEmpty || _document.pages.isEmpty) return false;
    final currentPage = activePage;
    final clones = <Stroke>[];
    final nextSelectedIds = <String>{};

    for (final stroke in currentPage.strokes) {
      if (!_selectedStrokeIds.contains(stroke.id)) continue;
      final moved = translateStroke(stroke, offsetX, offsetY);
      final cloneId = _nextStrokeId();
      final clone = Stroke(
        id: cloneId,
        layerId: moved.layerId,
        createdAtUtc: _clock().toUtc(),
        tool: moved.tool,
        inputSource: moved.inputSource,
        hasRealPressure: moved.hasRealPressure,
        hasRealTilt: moved.hasRealTilt,
        points: moved.points,
      );
      clones.add(clone);
      nextSelectedIds.add(cloneId);
    }

    if (clones.isEmpty) return false;
    _commitPageStrokes(
      <Stroke>[...currentPage.strokes, ...clones],
      pushUndoSnapshot: true,
    );
    _selectedStrokeIds
      ..clear()
      ..addAll(nextSelectedIds);
    return true;
  }

  bool deleteSelection() {
    if (_selectedStrokeIds.isEmpty || _document.pages.isEmpty) return false;
    final currentPage = activePage;
    final remaining = currentPage.strokes
        .where((stroke) => !_selectedStrokeIds.contains(stroke.id))
        .toList(growable: false);
    if (remaining.length == currentPage.strokes.length) return false;

    _commitPageStrokes(remaining, pushUndoSnapshot: true);
    _selectedStrokeIds.clear();
    return true;
  }

  // ---------------------------------------------------------------------------
  // Pointer dispatch
  // ---------------------------------------------------------------------------

  void _handlePointerDown(StylusPointerSample sample) {
    _activePointers[sample.pointerId] = _TrackedPointer(
      x: sample.x,
      y: sample.y,
      kind: sample.deviceKind,
    );

    if (_activePointers.length >= 2) {
      // Cancel any in-progress single-pointer stroke, eraser swipe, or lasso
      // polygon so pinch-zoom/pan never leaves an accidental edit.
      _cancelActiveInteractions();
      _isMultiTouchNavigating = true;
      return;
    }

    if (_isMultiTouchNavigating || _shouldPanForInput(sample.deviceKind)) {
      return;
    }

    if (_document.pages.isEmpty) {
      return;
    }

    final pagePoint = _viewport.viewportToPage(sample.x, sample.y);
    if (activePage.isInfinite) {
      expandActivePageToInclude(pagePoint.x, pagePoint.y);
    }

    final useEraser = _toolMode == CanvasToolMode.eraser ||
        (_invertedStylusErases &&
            sample.deviceKind == InputSourceKind.invertedStylus);
    if (useEraser) {
      _isErasing = true;
      _eraserPointerId = sample.pointerId;
      _eraserUndoPushed = false;
      _lastEraserPointPt = pagePoint;
      _activeEraserPositionPt = pagePoint;
      _applyEraseSegment(pagePoint, pagePoint);
      return;
    }

    if (_toolMode == CanvasToolMode.lasso) {
      final bounds = selectionBounds;
      if (bounds != null && bounds.contains(pagePoint.x, pagePoint.y, padding: 10.0)) {
        _isDraggingSelection = true;
        _lassoPointerId = sample.pointerId;
        _selectionDragUndoPushed = false;
        _lastSelectionDragPt = pagePoint;
      } else {
        _selectedStrokeIds.clear();
        _lassoPointerId = sample.pointerId;
        _activeLassoPolygon = <CanvasPoint>[pagePoint];
      }
      return;
    }

    // Pen or highlighter drawing
    final nowUtc = _clock().toUtc();
    final strokeId = _nextStrokeId();
    final firstPoint = StrokePoint(
      x: pagePoint.x,
      y: pagePoint.y,
      tMs: 0.0,
      pressure: sample.pressure,
      tiltRad: sample.tiltRad,
      orientationRad: sample.orientationRad,
    );

    _activeDraftPointerId = sample.pointerId;
    _activeDraftPoints
      ..clear()
      ..add(firstPoint);
    _activeDraft = ActiveStrokeDraft._backed(
      id: strokeId,
      layerId: 'layer-default',
      tool: activeToolConfig,
      inputSource: sample.deviceKind,
      hasRealPressure: sample.pressure != null,
      hasRealTilt: sample.tiltRad != null,
      backingPoints: _activeDraftPoints,
      startedAtUtc: nowUtc,
      startTimestampUs: sample.timestampUs,
    );
    _activeDraftRevision++;
  }

  void _handlePointerMove(StylusPointerSample sample) {
    final tracked = _activePointers[sample.pointerId];
    if (tracked == null) {
      return;
    }

    if (_activePointers.length >= 2) {
      _cancelActiveInteractions();
      _isMultiTouchNavigating = true;
      _applyMultiTouchTransform(sample, tracked);
      return;
    }

    final dx = sample.x - tracked.x;
    final dy = sample.y - tracked.y;
    tracked.x = sample.x;
    tracked.y = sample.y;
    tracked.kind = sample.deviceKind;

    if (_isMultiTouchNavigating) {
      return;
    }

    if (_shouldPanForInput(sample.deviceKind)) {
      _viewport = _viewport.panBy(dx, dy);
      return;
    }

    final pagePoint = _viewport.viewportToPage(sample.x, sample.y);
    if (activePage.isInfinite) {
      expandActivePageToInclude(pagePoint.x, pagePoint.y);
    }

    if (_isErasing && _eraserPointerId == sample.pointerId) {
      final prev = _lastEraserPointPt ?? pagePoint;
      _lastEraserPointPt = pagePoint;
      _activeEraserPositionPt = pagePoint;
      _applyEraseSegment(prev, pagePoint);
      return;
    }

    if (_lassoPointerId == sample.pointerId) {
      if (_isDraggingSelection) {
        final prev = _lastSelectionDragPt ?? pagePoint;
        _lastSelectionDragPt = pagePoint;
        final moveX = pagePoint.x - prev.x;
        final moveY = pagePoint.y - prev.y;
        if (moveX.abs() > 1e-6 || moveY.abs() > 1e-6) {
          final nextStrokes = activePage.strokes.map((stroke) {
            if (!_selectedStrokeIds.contains(stroke.id)) return stroke;
            return translateStroke(stroke, moveX, moveY);
          }).toList(growable: false);
          _commitPageStrokes(
            nextStrokes,
            pushUndoSnapshot: !_selectionDragUndoPushed,
          );
          _selectionDragUndoPushed = true;
        }
        return;
      }

      if (_activeLassoPolygon.isNotEmpty) {
        final last = _activeLassoPolygon.last;
        final dist = math.sqrt(
          (pagePoint.x - last.x) * (pagePoint.x - last.x) +
              (pagePoint.y - last.y) * (pagePoint.y - last.y),
        );
        if (dist >= _minLassoPointDistancePt) {
          _activeLassoPolygon = <CanvasPoint>[..._activeLassoPolygon, pagePoint];
        }
      }
      return;
    }

    final draft = _activeDraft;
    if (draft == null || _activeDraftPointerId != sample.pointerId) {
      return;
    }

    final last = draft.points.last;
    final dist = math.sqrt(
      (pagePoint.x - last.x) * (pagePoint.x - last.x) +
          (pagePoint.y - last.y) * (pagePoint.y - last.y),
    );
    if (dist < _minPointDistancePt) {
      return;
    }

    final elapsedMs = math.max(
      0.0,
      (sample.timestampUs - draft.startTimestampUs) / 1000.0,
    );
    final nextPoint = StrokePoint(
      x: pagePoint.x,
      y: pagePoint.y,
      tMs: elapsedMs,
      pressure: sample.pressure,
      tiltRad: sample.tiltRad,
      orientationRad: sample.orientationRad,
    );

    _activeDraftPoints.add(nextPoint);
    if (sample.pressure != null) {
      draft._hasRealPressure = true;
    }
    if (sample.tiltRad != null) {
      draft._hasRealTilt = true;
    }
    _activeDraftRevision++;
  }

  void _applyEraseSegment(CanvasPoint startPt, CanvasPoint endPt) {
    final currentPage = activePage;
    var mutated = false;
    final nextStrokes = <Stroke>[];

    for (final stroke in currentPage.strokes) {
      if (_eraserMode == EraserMode.wholeStroke) {
        if (strokeIntersectsEraserSegment(
          stroke,
          startPt,
          endPt,
          _eraserRadiusPt,
        )) {
          mutated = true;
          continue;
        }
        nextStrokes.add(stroke);
      } else {
        final split = splitStrokeByEraserSegment(
          stroke,
          startPt,
          endPt,
          _eraserRadiusPt,
          _nextStrokeId,
        );
        if (split.length != 1 || !identical(split.first, stroke)) {
          mutated = true;
        }
        nextStrokes.addAll(split);
      }
    }

    if (!mutated) return;
    _commitPageStrokes(nextStrokes, pushUndoSnapshot: !_eraserUndoPushed);
    _eraserUndoPushed = true;
  }

  void _applyMultiTouchTransform(
    StylusPointerSample movingSample,
    _TrackedPointer movingTracked,
  ) {
    final ids = _activePointers.keys.take(2).toList(growable: false);
    if (ids.length < 2) return;

    final p1 = _activePointers[ids[0]]!;
    final p2 = _activePointers[ids[1]]!;
    final prevCentroidX = (p1.x + p2.x) / 2.0;
    final prevCentroidY = (p1.y + p2.y) / 2.0;
    final prevDist = math.sqrt(
      (p2.x - p1.x) * (p2.x - p1.x) + (p2.y - p1.y) * (p2.y - p1.y),
    );

    movingTracked.x = movingSample.x;
    movingTracked.y = movingSample.y;
    movingTracked.kind = movingSample.deviceKind;

    final newCentroidX = (p1.x + p2.x) / 2.0;
    final newCentroidY = (p1.y + p2.y) / 2.0;
    final newDist = math.sqrt(
      (p2.x - p1.x) * (p2.x - p1.x) + (p2.y - p1.y) * (p2.y - p1.y),
    );

    var next = _viewport.panBy(
      newCentroidX - prevCentroidX,
      newCentroidY - prevCentroidY,
    );
    if (prevDist > 1.0 && newDist > 1.0) {
      next = next.zoomAround(
        focalViewportX: newCentroidX,
        focalViewportY: newCentroidY,
        scaleFactor: newDist / prevDist,
      );
    }
    _viewport = next;
  }

  void _handlePointerUp(StylusPointerSample sample) {
    _activePointers.remove(sample.pointerId);

    if (_eraserPointerId == sample.pointerId) {
      _isErasing = false;
      _eraserPointerId = null;
      _eraserUndoPushed = false;
      _lastEraserPointPt = null;
      _activeEraserPositionPt = null;
    }

    if (_lassoPointerId == sample.pointerId) {
      if (_isDraggingSelection) {
        _isDraggingSelection = false;
        _selectionDragUndoPushed = false;
        _lastSelectionDragPt = null;
      } else if (!_isMultiTouchNavigating && _activeLassoPolygon.length >= 3) {
        _selectedStrokeIds.clear();
        for (final stroke in activePage.strokes) {
          if (strokeSelectedByLasso(stroke, _activeLassoPolygon)) {
            _selectedStrokeIds.add(stroke.id);
          }
        }
        _committedRevision++;
      } else {
        if (_selectedStrokeIds.isNotEmpty) {
          _committedRevision++;
        }
        _selectedStrokeIds.clear();
      }
      _activeLassoPolygon = <CanvasPoint>[];
      _lassoPointerId = null;
    }

    final draft = _activeDraft;
    if (draft != null &&
        _activeDraftPointerId == sample.pointerId &&
        !_isMultiTouchNavigating) {
      _commitDraft(draft);
    }

    if (_activePointers.isEmpty) {
      _isMultiTouchNavigating = false;
    }
  }

  void _handlePointerCancel(StylusPointerSample sample) {
    cancelPointer(sample.pointerId);
  }

  void _commitDraft(ActiveStrokeDraft draft) {
    final stroke = draft.toStroke();
    _activeDraft = null;
    _activeDraftPoints.clear();
    _activeDraftPointerId = null;
    _activeDraftRevision++;
    _commitPageStrokes(
      <Stroke>[...activePage.strokes, stroke],
      pushUndoSnapshot: true,
    );
  }

  void _commitPageStrokes(
    List<Stroke> strokes, {
    required bool pushUndoSnapshot,
  }) {
    final updatedPage = activePage.copyWith(strokes: strokes);
    final updatedPages = List<NotePage>.of(_document.pages);
    updatedPages[_activePageIndex] = updatedPage;

    if (pushUndoSnapshot) {
      _pushUndo(_document);
      _redoStack.clear();
    }
    _document = _document.copyWith(
      updatedAtUtc: _clock().toUtc(),
      pages: updatedPages,
    );
    _isDirty = true;
    _committedRevision++;
  }

  void _pushUndo(NoteDocument snapshot) {
    _undoStack.add(snapshot);
    while (_undoStack.length > maxHistoryEntries) {
      _undoStack.removeAt(0);
    }
  }

  void _cancelActiveInteractions() {
    _activeDraft = null;
    _activeDraftPoints.clear();
    _activeDraftPointerId = null;
    _activeDraftRevision++;
    _isErasing = false;
    _eraserPointerId = null;
    _eraserUndoPushed = false;
    _lastEraserPointPt = null;
    _activeEraserPositionPt = null;
    _isDraggingSelection = false;
    _selectionDragUndoPushed = false;
    _lastSelectionDragPt = null;
    _activeLassoPolygon = <CanvasPoint>[];
    _lassoPointerId = null;
  }

  bool _shouldPanForInput(InputSourceKind kind) {
    if (_toolMode == CanvasToolMode.navigate) {
      return true;
    }
    return _stylusOnlyDraw && kind == InputSourceKind.touch;
  }

  String _nextStrokeId() {
    return 'stroke-${_clock().toUtc().microsecondsSinceEpoch}-${_strokeSequence++}';
  }

  static int _clampPageIndex(int index, int pageCount) {
    if (pageCount <= 0) return 0;
    return index.clamp(0, pageCount - 1);
  }
}
