import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:noted_core/noted_core.dart';

import 'package:noted_flutter/l10n/app_localizations.dart';
import 'package:noted_flutter/pdf/native_pdf_renderer.dart';
import 'package:noted_flutter/stylus/flutter_pointer_stylus_adapter.dart';
import 'package:noted_flutter/stylus/native_stylus_channel_bridge.dart';
import 'package:noted_flutter/theme/noted_theme.dart';
import 'package:noted_flutter/ui/ink_canvas_painter.dart';
import 'package:noted_flutter/ui/radial_quick_menu.dart';

/// Interactive handwriting canvas bridging raw Flutter pointer input through
/// [FlutterPointerStylusAdapter] into a pure-Dart [CanvasEditSession].
///
/// Features:
/// - Two-layer `RepaintBoundary` rendering so active pen moves repaint zero
///   widgets and never re-rasterize committed strokes.
/// - Native PDF page rasterization via [NativePdfRenderer] with an LRU cache.
/// - Non-persistent swipe-and-release long-press radial wheel with drift
///   tolerance, hold progress ring, and stray-dot cancellation.
/// - RTL-aware swipe + edge-button page flipping for paged canvases.
/// - Nebo-style auto-expanding unlimited canvas support.
class InteractiveNoteCanvas extends StatefulWidget {
  const InteractiveNoteCanvas({
    super.key,
    required this.session,
    required this.stylusAdapter,
    required this.isDarkPaper,
    required this.longPressWheelEnabled,
    required this.onSessionChanged,
    required this.onSampleObserved,
    required this.onAddPage,
    required this.onDeletePage,
    required this.onMovePageEarlier,
    required this.onMovePageLater,
    required this.onImportFile,
    this.onInsertImagePage,
    required this.onSelectColor,
    required this.onSelectTool,
    required this.onRecolorSelection,
    required this.onScaleSelection,
    required this.onDuplicateSelection,
    required this.onDeleteSelection,
    required this.onClearSelection,
    this.onStylusAction,
    this.backgroundAssetId,
    this.backgroundAssetMimeType,
    this.backgroundAssetBytes,
    this.backgroundAssetPageIndex,
    this.quickPickerRequestId = 0,
    this.onPdfRenderAvailabilityChanged,
    this.stylusBridge,
  });

  final CanvasEditSession session;
  final FlutterPointerStylusAdapter stylusAdapter;
  final NativeStylusChannelBridge? stylusBridge;
  final bool isDarkPaper;
  final bool longPressWheelEnabled;
  final VoidCallback onSessionChanged;
  final ValueChanged<StylusPointerSample> onSampleObserved;
  final Future<void> Function() onAddPage;
  final VoidCallback onDeletePage;
  final VoidCallback onMovePageEarlier;
  final VoidCallback onMovePageLater;
  final VoidCallback onImportFile;
  final VoidCallback? onInsertImagePage;
  final ValueChanged<int> onSelectColor;
  final ValueChanged<CanvasToolMode> onSelectTool;
  final ValueChanged<int> onRecolorSelection;
  final ValueChanged<double> onScaleSelection;
  final VoidCallback onDuplicateSelection;
  final VoidCallback onDeleteSelection;
  final VoidCallback onClearSelection;
  final ValueChanged<StylusActionEvent>? onStylusAction;
  final String? backgroundAssetId;
  final String? backgroundAssetMimeType;
  final Uint8List? backgroundAssetBytes;
  final int? backgroundAssetPageIndex;
  final int quickPickerRequestId;
  final ValueChanged<bool>? onPdfRenderAvailabilityChanged;

  @override
  State<InteractiveNoteCanvas> createState() => _InteractiveNoteCanvasState();
}

class _InteractiveNoteCanvasState extends State<InteractiveNoteCanvas> {
  static const int _maxCachedImages = 6;
  static const double _longPressDriftTolerancePx = 16.0;
  static const int _longPressDelayMs = 380;
  static const int _longPressRingDelayMs = 160;
  static const int _strayDotSuppressHoldMs = 220;

  final _LayerNotifier _committedRepaint = _LayerNotifier();
  final _LayerNotifier _activeRepaint = _LayerNotifier();

  String? _fittedKey;
  Size _lastViewportSize = Size.zero;
  double _fitScale = 1.0;
  int _lastCommittedRevision = -1;
  String? _lastPageId;
  bool? _lastIsInfinite;
  TextDirection? _lastDirection;

  // LRU cache of decoded background images / rendered PDF pages
  final LinkedHashMap<String, ui.Image> _imageCache =
      LinkedHashMap<String, ui.Image>();
  String? _activeCacheKey;
  String? _loadingCacheKey;
  ui.Image? _activeBackgroundImage;

  StreamSubscription<StylusActionEvent>? _actionSub;
  StreamSubscription<void>? _palmCancelSub;
  List<CanvasPoint> _predictedPagePoints = const <CanvasPoint>[];

  // Long-press radial menu tracking (swipe-and-release + tap fallback)
  Timer? _longPressTimer;
  Timer? _longPressRingTimer;
  int? _longPressPointerId;
  Offset? _longPressStartPos;
  int? _longPressDownTimeMs;
  double _holdRingProgress = 0.0;
  Offset? _holdRingAnchor;

  Offset? _quickMenuAnchor;
  int? _quickMenuPointerId;
  bool _quickMenuSwipeMode = false;
  int? _quickMenuHoveredIndex;

  // Page swipe tracking
  final Map<int, Offset> _downPositions = <int, Offset>{};
  final Map<int, Offset> _lastPositions = <int, Offset>{};
  bool _multiTouchSwipeCandidate = false;
  double _multiTouchStartCentroidX = 0;
  double _multiTouchStartCentroidY = 0;
  double _multiTouchLastCentroidX = 0;
  double _multiTouchLastCentroidY = 0;
  bool _addingPageAndFlipping = false;

  @override
  void initState() {
    super.initState();
    final page = widget.session.activePage;
    _lastCommittedRevision = widget.session.committedRevision;
    _lastPageId = page.id;
    _lastIsInfinite = page.isInfinite;
    _syncBackgroundImage();
    _actionSub = widget.stylusAdapter.actions.listen((StylusActionEvent event) {
      widget.onStylusAction?.call(event);
    });
    _palmCancelSub = widget.stylusBridge?.palmCancellations.listen((_) {
      if (!mounted) return;
      _cancelLongPressTimer();
      widget.session.cancelActiveDraft();
      _predictedPagePoints = const <CanvasPoint>[];
      _activeRepaint.notify();
    });
  }

  @override
  void didUpdateWidget(covariant InteractiveNoteCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.backgroundAssetId != widget.backgroundAssetId ||
        oldWidget.backgroundAssetMimeType != widget.backgroundAssetMimeType ||
        oldWidget.backgroundAssetBytes != widget.backgroundAssetBytes ||
        oldWidget.backgroundAssetPageIndex != widget.backgroundAssetPageIndex) {
      _syncBackgroundImage();
    }
    if (oldWidget.quickPickerRequestId != widget.quickPickerRequestId) {
      final center = _lastViewportSize == Size.zero
          ? const Offset(200, 200)
          : Offset(_lastViewportSize.width / 2, _lastViewportSize.height / 2);
      setState(() {
        _quickMenuAnchor = center;
        _quickMenuPointerId = null;
        _quickMenuSwipeMode = false;
        _quickMenuHoveredIndex = null;
      });
    }
    final page = widget.session.activePage;
    final sessionChanged = oldWidget.session != widget.session;
    final revisionChanged =
        widget.session.committedRevision != _lastCommittedRevision;
    final pageIdentityChanged =
        _lastPageId != page.id || _lastIsInfinite != page.isInfinite;
    if (sessionChanged ||
        revisionChanged ||
        pageIdentityChanged ||
        oldWidget.isDarkPaper != widget.isDarkPaper) {
      _lastCommittedRevision = widget.session.committedRevision;
      if (pageIdentityChanged) {
        _lastPageId = page.id;
        _lastIsInfinite = page.isInfinite;
        _fittedKey = null;
        if (_lastViewportSize != Size.zero) {
          _ensureFitted(_lastViewportSize);
        }
      }
      _committedRepaint.notify();
      _activeRepaint.notify();
    }
  }

  @override
  void dispose() {
    _cancelLongPressTimer();
    unawaited(_actionSub?.cancel());
    unawaited(_palmCancelSub?.cancel());
    _predictedPagePoints = const <CanvasPoint>[];
    for (final img in _imageCache.values) {
      img.dispose();
    }
    _imageCache.clear();
    _activeBackgroundImage = null;
    _committedRepaint.dispose();
    _activeRepaint.dispose();
    super.dispose();
  }

  void _syncBackgroundImage() {
    final assetId = widget.backgroundAssetId;
    final mime = widget.backgroundAssetMimeType;
    final bytes = widget.backgroundAssetBytes;
    final pageIdx = widget.backgroundAssetPageIndex ?? 0;

    final isImage =
        (mime == 'image/png' || mime == 'image/jpeg') && bytes != null;
    final isPdf = mime == 'application/pdf' && bytes != null;

    if ((!isImage && !isPdf) || assetId == null) {
      if (_activeCacheKey != null || _activeBackgroundImage != null) {
        _activeCacheKey = null;
        _loadingCacheKey = null;
        _activeBackgroundImage = null;
        _committedRepaint.notify();
      }
      return;
    }

    final cacheKey = isPdf ? '$assetId:$pageIdx' : assetId;
    if (_activeCacheKey == cacheKey && _activeBackgroundImage != null) {
      return;
    }
    _activeCacheKey = cacheKey;

    final cached = _imageCache.remove(cacheKey);
    if (cached != null) {
      _imageCache[cacheKey] = cached; // Refresh LRU order
      _activeBackgroundImage = cached;
      _loadingCacheKey = null;
      _committedRepaint.notify();
      return;
    }

    _activeBackgroundImage = null;
    _loadingCacheKey = cacheKey;
    _committedRepaint.notify();

    if (isImage) {
      _decodeAndCache(cacheKey, bytes);
      return;
    }

    unawaited(_renderPdfAndCache(cacheKey, assetId, bytes, pageIdx));
  }

  Future<void> _renderPdfAndCache(
    String cacheKey,
    String assetId,
    Uint8List pdfBytes,
    int pageIndex,
  ) async {
    final pngBytes = await NativePdfRenderer.instance.renderPage(
      assetId: assetId,
      pdfBytes: pdfBytes,
      pageIndex: pageIndex,
      scale: 2.0,
    );
    if (!mounted) return;
    widget.onPdfRenderAvailabilityChanged
        ?.call(NativePdfRenderer.instance.isSupported);
    if (pngBytes == null || pngBytes.isEmpty) {
      if (_loadingCacheKey == cacheKey) {
        _loadingCacheKey = null;
      }
      return;
    }
    _decodeAndCache(cacheKey, pngBytes);
  }

  void _decodeAndCache(String cacheKey, Uint8List imageBytes) {
    ui.decodeImageFromList(imageBytes, (ui.Image image) {
      if (!mounted) {
        image.dispose();
        return;
      }
      final existing = _imageCache.remove(cacheKey);
      existing?.dispose();
      _imageCache[cacheKey] = image;
      while (_imageCache.length > _maxCachedImages) {
        final oldestKey = _imageCache.keys.first;
        final evicted = _imageCache.remove(oldestKey);
        if (evicted != _activeBackgroundImage) {
          evicted?.dispose();
        }
      }
      if (_activeCacheKey == cacheKey) {
        _activeBackgroundImage = image;
        _loadingCacheKey = null;
        _committedRepaint.notify();
      }
    });
  }

  double _minScaleForActivePage() =>
      widget.session.activePage.isInfinite ? 0.15 : CanvasViewport.defaultMinScale;

  void _ensureFitted(Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    _lastViewportSize = size;
    final page = widget.session.activePage;
    final key = '${widget.session.document.id}:${page.id}';
    if (_fittedKey == key) return;
    _fittedKey = key;
    final fit = CanvasViewport.fitPage(
      viewportWidth: size.width,
      viewportHeight: size.height,
      pageWidthPt: page.widthPt,
      pageHeightPt: page.heightPt,
      originXPt: page.originXPt,
      originYPt: page.originYPt,
      minScale: _minScaleForActivePage(),
    );
    _fitScale = fit.scale;
    widget.session.setViewport(fit);
    _committedRepaint.notify();
    _activeRepaint.notify();
  }

  void _fitPageNow() {
    if (_lastViewportSize.width <= 0 || _lastViewportSize.height <= 0) return;
    final page = widget.session.activePage;
    final fit = CanvasViewport.fitPage(
      viewportWidth: _lastViewportSize.width,
      viewportHeight: _lastViewportSize.height,
      pageWidthPt: page.widthPt,
      pageHeightPt: page.heightPt,
      originXPt: page.originXPt,
      originYPt: page.originYPt,
      minScale: _minScaleForActivePage(),
    );
    _fitScale = fit.scale;
    widget.session.setViewport(fit);
    _committedRepaint.notify();
    _activeRepaint.notify();
    setState(() {});
  }

  void _zoomBy(double factor) {
    if (_lastViewportSize.width <= 0 || _lastViewportSize.height <= 0) return;
    final next = widget.session.viewport.zoomAround(
      focalViewportX: _lastViewportSize.width / 2.0,
      focalViewportY: _lastViewportSize.height / 2.0,
      scaleFactor: factor,
    );
    widget.session.setViewport(next);
    _committedRepaint.notify();
    _activeRepaint.notify();
    setState(() {});
  }

  void _cancelLongPressTimer() {
    _longPressTimer?.cancel();
    _longPressTimer = null;
    _longPressRingTimer?.cancel();
    _longPressRingTimer = null;
    _longPressPointerId = null;
    _longPressStartPos = null;
    _longPressDownTimeMs = null;
    if (_holdRingProgress != 0.0 || _holdRingAnchor != null) {
      _holdRingProgress = 0.0;
      _holdRingAnchor = null;
      _activeRepaint.notify();
    }
  }

  void _startLongPressTimers(int pointerId, Offset anchor) {
    _cancelLongPressTimer();
    _longPressPointerId = pointerId;
    _longPressStartPos = anchor;
    _longPressDownTimeMs = DateTime.now().millisecondsSinceEpoch;

    _longPressRingTimer = Timer.periodic(
      const Duration(milliseconds: 24),
      (Timer timer) {
        if (!mounted || _longPressPointerId != pointerId) {
          timer.cancel();
          return;
        }
        final downMs = _longPressDownTimeMs ?? 0;
        final elapsed = DateTime.now().millisecondsSinceEpoch - downMs;
        if (elapsed >= _longPressRingDelayMs) {
          final span = math.max(1, _longPressDelayMs - _longPressRingDelayMs);
          _holdRingAnchor = anchor;
          _holdRingProgress =
              ((elapsed - _longPressRingDelayMs) / span).clamp(0.0, 1.0);
          _activeRepaint.notify();
        }
      },
    );

    _longPressTimer = Timer(const Duration(milliseconds: _longPressDelayMs), () {
      if (!mounted || _longPressPointerId != pointerId) return;
      final activePointer = pointerId;
      _cancelLongPressTimer();
      widget.session.cancelPointer(activePointer);
      _predictedPagePoints = const <CanvasPoint>[];
      widget.stylusBridge?.clearTransientPoints();
      _downPositions.clear();
      _lastPositions.clear();
      _multiTouchSwipeCandidate = false;
      unawaited(HapticFeedback.selectionClick());
      setState(() {
        _quickMenuAnchor = anchor;
        _quickMenuPointerId = activePointer;
        _quickMenuSwipeMode = true;
        _quickMenuHoveredIndex = null;
      });
    });
  }

  void _handlePointerEvent(PointerEvent event) {
    // Active swipe-mode radial menu consumes its own pointer until release.
    if (_quickMenuAnchor != null && _quickMenuSwipeMode) {
      if (_quickMenuPointerId == event.pointer) {
        final center =
            RadialQuickMenu.computeClampedCenter(_quickMenuAnchor!, _lastViewportSize);
        if (event is PointerMoveEvent) {
          final nextHover =
              RadialQuickMenu.hitTestSwipeIndex(event.localPosition, center);
          if (nextHover != _quickMenuHoveredIndex) {
            unawaited(HapticFeedback.selectionClick());
            setState(() {
              _quickMenuHoveredIndex = nextHover;
            });
          }
        } else if (event is PointerUpEvent) {
          final chosen =
              RadialQuickMenu.hitTestSwipeIndex(event.localPosition, center);
          setState(() {
            _quickMenuAnchor = null;
            _quickMenuPointerId = null;
            _quickMenuSwipeMode = false;
            _quickMenuHoveredIndex = null;
          });
          if (chosen != null) {
            RadialQuickMenu.executeAction(
              index: chosen,
              activeToolMode: widget.session.toolMode,
              onSelectColor: widget.onSelectColor,
              onSelectTool: widget.onSelectTool,
              onImport: widget.onImportFile,
              onAddPage: () => unawaited(widget.onAddPage()),
            );
          }
        } else if (event is PointerCancelEvent) {
          setState(() {
            _quickMenuAnchor = null;
            _quickMenuPointerId = null;
            _quickMenuSwipeMode = false;
            _quickMenuHoveredIndex = null;
          });
        }
      }
      return;
    }

    // Tap-mode radial menu (opened via pen button) blocks canvas pointer input
    // until tapped or dismissed.
    if (_quickMenuAnchor != null) {
      return;
    }

    final isStylusEvent = event.kind == PointerDeviceKind.stylus ||
        event.kind == PointerDeviceKind.invertedStylus;
    final bridge = widget.stylusBridge;
    final renderBox = isStylusEvent && bridge != null
        ? context.findRenderObject() as RenderBox?
        : null;

    // Drain native coalesced/historical samples before processing the final move.
    if (isStylusEvent && event is PointerMoveEvent && bridge != null) {
      final coalesced = bridge.drainCoalescedPoints();
      if (coalesced.isNotEmpty && renderBox != null && renderBox.hasSize) {
        final devKind = event.kind == PointerDeviceKind.invertedStylus
            ? InputSourceKind.invertedStylus
            : InputSourceKind.stylus;
        for (final pt in coalesced) {
          final local = renderBox.globalToLocal(Offset(pt.globalX, pt.globalY));
          widget.session.handlePointerSample(
            StylusPointerSample(
              pointerId: event.pointer,
              timestampUs: pt.timestampUs,
              x: local.dx,
              y: local.dy,
              phase: StylusPointerPhase.move,
              deviceKind: devKind,
              pressure: pt.pressure,
              tiltRad: pt.tiltRad,
              orientationRad: pt.orientationRad,
            ),
          );
        }
      }
    }

    final nativeAngles =
        isStylusEvent ? bridge?.latestNativeAngles() : null;
    final sample = widget.stylusAdapter.handlePointerEvent(
      event,
      nativeTiltRad: nativeAngles?.tiltRad,
      nativeOrientationRad: nativeAngles?.orientationRad,
    );

    if (isStylusEvent && event is PointerMoveEvent && bridge != null) {
      final predictedRaw = bridge.currentPredictedPoints;
      if (predictedRaw.isNotEmpty && renderBox != null && renderBox.hasSize) {
        final vp = widget.session.viewport;
        _predictedPagePoints = predictedRaw.map((pt) {
          final local = renderBox.globalToLocal(Offset(pt.globalX, pt.globalY));
          return vp.viewportToPage(local.dx, local.dy);
        }).toList(growable: false);
      } else if (_predictedPagePoints.isNotEmpty) {
        _predictedPagePoints = const <CanvasPoint>[];
      }
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _predictedPagePoints = const <CanvasPoint>[];
      bridge?.clearTransientPoints();
    }

    final beforeStrokeCount = widget.session.activePage.strokes.length;
    final beforeDirty = widget.session.isDirty;
    final beforeSelectionCount = widget.session.selectedStrokeIds.length;
    final beforeViewport = widget.session.viewport;
    final beforePage = widget.session.activePage;
    final isInfinite = beforePage.isInfinite;

    // Long-press & swipe-to-flip tracking
    if (event is PointerDownEvent) {
      _downPositions[event.pointer] = event.localPosition;
      _lastPositions[event.pointer] = event.localPosition;

      if (_downPositions.length >= 2) {
        _cancelLongPressTimer();
        if (!isInfinite && _downPositions.length == 2) {
          final pts = _lastPositions.values.take(2).toList(growable: false);
          _multiTouchStartCentroidX = (pts[0].dx + pts[1].dx) / 2.0;
          _multiTouchStartCentroidY = (pts[0].dy + pts[1].dy) / 2.0;
          _multiTouchLastCentroidX = _multiTouchStartCentroidX;
          _multiTouchLastCentroidY = _multiTouchStartCentroidY;
          _multiTouchSwipeCandidate =
              widget.session.viewport.scale <= _fitScale * 1.4;
        }
      } else if (_downPositions.length == 1 &&
          widget.longPressWheelEnabled &&
          widget.session.toolMode != CanvasToolMode.lasso) {
        _startLongPressTimers(event.pointer, event.localPosition);
      }
    } else if (event is PointerMoveEvent) {
      _lastPositions[event.pointer] = event.localPosition;
      if (_longPressPointerId == event.pointer && _longPressStartPos != null) {
        final dist = (event.localPosition - _longPressStartPos!).distance;
        if (dist > _longPressDriftTolerancePx) {
          _cancelLongPressTimer();
        }
      }
      if (_lastPositions.length >= 2 && _multiTouchSwipeCandidate) {
        final pts = _lastPositions.values.take(2).toList(growable: false);
        _multiTouchLastCentroidX = (pts[0].dx + pts[1].dx) / 2.0;
        _multiTouchLastCentroidY = (pts[0].dy + pts[1].dy) / 2.0;
      }
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      final wasLongPressPointer = _longPressPointerId == event.pointer;
      final startPos = _longPressStartPos ?? _downPositions[event.pointer];
      final downMs = _longPressDownTimeMs;
      if (wasLongPressPointer) {
        _cancelLongPressTimer();
      }
      _downPositions.remove(event.pointer);
      _lastPositions.remove(event.pointer);

      final isRtl = Directionality.of(context) == TextDirection.rtl;

      // Suppress accidental stray dot if the user held still long enough
      // before releasing just prior to the wheel opening.
      if (event is PointerUpEvent &&
          wasLongPressPointer &&
          widget.longPressWheelEnabled &&
          downMs != null &&
          startPos != null) {
        final heldMs = DateTime.now().millisecondsSinceEpoch - downMs;
        final drift = (event.localPosition - startPos).distance;
        if (heldMs >= _strayDotSuppressHoldMs &&
            drift < _longPressDriftTolerancePx) {
          widget.session.cancelPointer(event.pointer);
          _activeRepaint.notify();
          widget.onSampleObserved(sample);
          return;
        }
      }

      if (!isInfinite &&
          event is PointerUpEvent &&
          _multiTouchSwipeCandidate &&
          _downPositions.isEmpty) {
        _multiTouchSwipeCandidate = false;
        final dir = detectHorizontalPageSwipe(
          dx: _multiTouchLastCentroidX - _multiTouchStartCentroidX,
          dy: _multiTouchLastCentroidY - _multiTouchStartCentroidY,
          isRtl: isRtl,
          thresholdPx: 60.0,
          dominanceRatio: 1.35,
        );
        if (_applyPageSwipe(dir)) {
          widget.session.cancelPointer(event.pointer);
          return;
        }
      } else if (!isInfinite &&
          event is PointerUpEvent &&
          startPos != null &&
          _downPositions.isEmpty) {
        final isNavPan = widget.session.toolMode == CanvasToolMode.navigate ||
            (widget.session.stylusOnlyDraw &&
                sample.deviceKind == InputSourceKind.touch);
        if (isNavPan && !widget.session.isMultiTouchNavigating) {
          final delta = event.localPosition - startPos;
          final dir = detectHorizontalPageSwipe(
            dx: delta.dx,
            dy: delta.dy,
            isRtl: isRtl,
            thresholdPx: 60.0,
            dominanceRatio: 1.35,
          );
          if (_applyPageSwipe(dir)) {
            widget.session.cancelPointer(event.pointer);
            return;
          }
        }
      }
    }

    widget.session.handlePointerSample(sample);
    widget.onSampleObserved(sample);

    final afterPage = widget.session.activePage;
    final pageBoundsChanged = afterPage.originXPt != beforePage.originXPt ||
        afterPage.originYPt != beforePage.originYPt ||
        afterPage.widthPt != beforePage.widthPt ||
        afterPage.heightPt != beforePage.heightPt;
    final viewportChanged = widget.session.viewport != beforeViewport;
    final strokeCountChanged = afterPage.strokes.length != beforeStrokeCount;
    final selectionChanged =
        widget.session.selectedStrokeIds.length != beforeSelectionCount;
    final dirtyChanged = widget.session.isDirty != beforeDirty;
    final committedChange =
        strokeCountChanged || dirtyChanged || selectionChanged;
    _lastCommittedRevision = widget.session.committedRevision;

    if (viewportChanged ||
        pageBoundsChanged ||
        strokeCountChanged ||
        selectionChanged ||
        dirtyChanged) {
      _committedRepaint.notify();
    }
    _activeRepaint.notify();

    // Never call setState on every PointerMoveEvent during active drawing.
    // Only rebuild widgets when committed state or zoom scale percentage changes.
    final scaleTextChanged = (widget.session.viewport.scale * 100).round() !=
        (beforeViewport.scale * 100).round();
    if (mounted && (committedChange || scaleTextChanged || pageBoundsChanged)) {
      setState(() {});
    }
    if (committedChange) {
      widget.onSessionChanged();
    }
  }

  bool _applyPageSwipe(PageSwipeDirection direction) {
    final session = widget.session;
    if (session.activePage.isInfinite) return false;
    final pageCount = session.document.pages.length;
    if (direction == PageSwipeDirection.nextPage) {
      if (session.activePageIndex < pageCount - 1) {
        _selectPage(session.activePageIndex + 1);
        return true;
      }
      final isAssetNote =
          session.activePage.background.type == PageBackgroundType.asset;
      if (!isAssetNote && !_addingPageAndFlipping) {
        _addingPageAndFlipping = true;
        unawaited(
          widget.onAddPage().whenComplete(() {
            _addingPageAndFlipping = false;
            if (mounted) {
              _fittedKey = null;
              _ensureFitted(_lastViewportSize);
              setState(() {});
            }
          }),
        );
        return true;
      }
      return false;
    }
    if (direction == PageSwipeDirection.previousPage &&
        session.activePageIndex > 0) {
      _selectPage(session.activePageIndex - 1);
      return true;
    }
    return false;
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      final dy = event.scrollDelta.dy;
      if (dy == 0) return;
      final factor = dy < 0 ? 1.12 : 1.0 / 1.12;
      final next = widget.session.viewport.zoomAround(
        focalViewportX: event.localPosition.dx,
        focalViewportY: event.localPosition.dy,
        scaleFactor: factor,
      );
      widget.session.setViewport(next);
      _committedRepaint.notify();
      _activeRepaint.notify();
      setState(() {});
    }
  }

  void _selectPage(int nextIndex) {
    widget.session.selectPage(nextIndex);
    final page = widget.session.activePage;
    _lastCommittedRevision = widget.session.committedRevision;
    _lastPageId = page.id;
    _lastIsInfinite = page.isInfinite;
    _fittedKey = null;
    _ensureFitted(_lastViewportSize);
    _committedRepaint.notify();
    _activeRepaint.notify();
    setState(() {});
    widget.onSessionChanged();
  }

  Widget _buildFloatingSelectionBar(
    BuildContext context,
    Size viewportSize,
    AppLocalizations l10n,
    NotedColors colors,
    ThemeData theme,
  ) {
    final bounds = widget.session.selectionBounds!;
    final topCenter =
        widget.session.viewport.pageToViewport(bounds.centerX, bounds.minY);
    final bottomCenter =
        widget.session.viewport.pageToViewport(bounds.centerX, bounds.maxY);

    final maxAvailableWidth = math.max(180.0, viewportSize.width - 24.0);
    final effectiveBarWidth = math.min(310.0, maxAvailableWidth);
    const barHeight = 46.0;
    final left = (topCenter.x - effectiveBarWidth / 2)
        .clamp(12.0, math.max(12.0, viewportSize.width - effectiveBarWidth - 12.0))
        .toDouble();
    final preferTop = topCenter.y - barHeight - 16;
    final top = preferTop >= 12.0
        ? preferTop
        : (bottomCenter.y + 16)
            .clamp(12.0, math.max(12.0, viewportSize.height - barHeight - 64))
            .toDouble();

    return Positioned(
      left: left,
      top: top,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxAvailableWidth),
        child: Material(
          elevation: 4,
          color: colors.sidebarBackground,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: colors.subtleDivider),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                for (final colorArgb in NotedInkPalette.penColors)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 4),
                    child: Tooltip(
                      message: l10n.colorSwatchTooltip,
                      child: InkWell(
                        onTap: () => widget.onRecolorSelection(colorArgb),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: Color(
                              adaptInkColorForDisplay(
                                colorArgb,
                                isDarkPaper: widget.isDarkPaper,
                                toolKind: StrokeToolKind.pen,
                              ),
                            ),
                            shape: BoxShape.circle,
                            border: Border.all(color: colors.paperBorder),
                          ),
                        ),
                      ),
                    ),
                  ),
                SizedBox(
                  height: 20,
                  child: VerticalDivider(width: 10, color: colors.subtleDivider),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: l10n.selectionScaleDownTooltip,
                  onPressed: () => widget.onScaleSelection(0.85),
                  icon: const Icon(Icons.zoom_out_map_rounded, size: 18),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: l10n.selectionScaleUpTooltip,
                  onPressed: () => widget.onScaleSelection(1.15),
                  icon: const Icon(Icons.open_in_full_rounded, size: 18),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: l10n.selectionDuplicateTooltip,
                  onPressed: widget.onDuplicateSelection,
                  icon: const Icon(Icons.content_copy_outlined, size: 18),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: l10n.selectionDeleteTooltip,
                  onPressed: widget.onDeleteSelection,
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: theme.colorScheme.error,
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: l10n.selectionClearTooltip,
                  onPressed: widget.onClearSelection,
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEdgeFlipButton({
    required bool isPrevious,
    required bool isAddNext,
    required bool isCompact,
    required AppLocalizations l10n,
    required NotedColors colors,
    required VoidCallback onPressed,
  }) {
    // Material chevron_left_rounded / chevron_right_rounded already have
    // matchTextDirection: true, so do not manually swap them for RTL.
    final icon = isAddNext
        ? Icons.note_add_outlined
        : (isPrevious ? Icons.chevron_left_rounded : Icons.chevron_right_rounded);
    final tooltip = isAddNext
        ? l10n.addAndFlipNextPageTooltip
        : (isPrevious ? l10n.previousPageTooltip : l10n.nextPageTooltip);

    return Material(
      elevation: 2,
      color: colors.sidebarBackground.withOpacity(0.88),
      shape: CircleBorder(
        side: BorderSide(color: colors.subtleDivider),
      ),
      child: IconButton(
        tooltip: tooltip,
        visualDensity: isCompact ? VisualDensity.compact : VisualDensity.standard,
        padding: isCompact ? const EdgeInsets.all(4) : const EdgeInsets.all(8),
        constraints: isCompact
            ? const BoxConstraints(minWidth: 32, minHeight: 32)
            : null,
        onPressed: onPressed,
        icon: Icon(icon, size: isCompact ? 18 : 22),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.notedColors;
    final theme = Theme.of(context);
    final session = widget.session;
    final activePage = session.activePage;
    final isInfinite = activePage.isInfinite;
    final pageCount = session.document.pages.length;
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final currentDirection = Directionality.of(context);
    if (_lastDirection != currentDirection) {
      _lastDirection = currentDirection;
      _committedRepaint.notify();
    }
    final isAssetPage = activePage.background.type == PageBackgroundType.asset;

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final isCompactWidth = size.width < 560;
        _ensureFitted(size);

        return Stack(
          children: <Widget>[
            Positioned.fill(
              child: ClipRect(
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerHover: _handlePointerEvent,
                  onPointerDown: _handlePointerEvent,
                  onPointerMove: _handlePointerEvent,
                  onPointerUp: _handlePointerEvent,
                  onPointerCancel: _handlePointerEvent,
                  onPointerSignal: _handlePointerSignal,
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      RepaintBoundary(
                        child: CustomPaint(
                          size: size,
                          painter: CommittedCanvasPainter(
                            pageProvider: () => widget.session.activePage,
                            viewportProvider: () => widget.session.viewport,
                            colors: colors,
                            isDarkPaper: widget.isDarkPaper,
                            backgroundImageProvider: () =>
                                _activeBackgroundImage,
                            selectedStrokeIdsProvider: () =>
                                widget.session.selectedStrokeIds,
                            selectionBoundsProvider: () =>
                                widget.session.selectionBounds,
                            isRtl: isRtl,
                            repaint: _committedRepaint,
                          ),
                        ),
                      ),
                      CustomPaint(
                        size: size,
                        painter: ActiveInkPainter(
                          pageProvider: () => widget.session.activePage,
                          activeDraftProvider: () => widget.session.activeDraft,
                          viewportProvider: () => widget.session.viewport,
                          colors: colors,
                          isDarkPaper: widget.isDarkPaper,
                          activeLassoPolygonProvider: () =>
                              widget.session.activeLassoPolygon,
                          activeEraserPositionProvider: () =>
                              widget.session.activeEraserPositionPt,
                          eraserRadiusPtProvider: () =>
                              widget.session.eraserRadiusPt,
                          holdRingAnchorProvider: () => _holdRingAnchor,
                          holdRingProgressProvider: () => _holdRingProgress,
                          predictedPointsProvider: () => _predictedPagePoints,
                          repaint: _activeRepaint,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Floating selection action pill directly beside lassoed ink
            if (session.hasSelection && session.selectionBounds != null)
              _buildFloatingSelectionBar(context, size, l10n, colors, theme),

            // Subtle left/right edge page-flip buttons for paged canvases
            if (!isInfinite && session.activePageIndex > 0)
              PositionedDirectional(
                start: isCompactWidth ? 4 : 10,
                top: (size.height - (isCompactWidth ? 36 : 48)) / 2,
                child: _buildEdgeFlipButton(
                  isPrevious: true,
                  isAddNext: false,
                  isCompact: isCompactWidth,
                  l10n: l10n,
                  colors: colors,
                  onPressed: () => _selectPage(session.activePageIndex - 1),
                ),
              ),
            if (!isInfinite &&
                (session.activePageIndex < pageCount - 1 || !isAssetPage))
              PositionedDirectional(
                end: isCompactWidth ? 4 : 10,
                top: (size.height - (isCompactWidth ? 36 : 48)) / 2,
                child: _buildEdgeFlipButton(
                  isPrevious: false,
                  isAddNext: session.activePageIndex == pageCount - 1,
                  isCompact: isCompactWidth,
                  l10n: l10n,
                  colors: colors,
                  onPressed: () => _applyPageSwipe(PageSwipeDirection.nextPage),
                ),
              ),

            // Compact zoom pill
            PositionedDirectional(
              bottom: 12,
              end: 12,
              child: Material(
                elevation: 1,
                color: colors.sidebarBackground,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                  side: BorderSide(color: colors.subtleDivider),
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: isCompactWidth ? 2 : 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: isCompactWidth
                            ? EdgeInsets.zero
                            : const EdgeInsets.all(8),
                        constraints: isCompactWidth
                            ? const BoxConstraints(minWidth: 32, minHeight: 32)
                            : null,
                        tooltip: l10n.zoomOutTooltip,
                        onPressed: () => _zoomBy(1.0 / 1.25),
                        icon: const Icon(Icons.remove_rounded, size: 18),
                      ),
                      TextButton(
                        onPressed: _fitPageNow,
                        style: TextButton.styleFrom(
                          minimumSize: Size(isCompactWidth ? 40 : 52, 32),
                          padding: EdgeInsets.symmetric(
                            horizontal: isCompactWidth ? 4 : 6,
                          ),
                        ),
                        child: Text(
                          '${(session.viewport.scale * 100).round()}%',
                          style: theme.textTheme.labelMedium,
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: isCompactWidth
                            ? EdgeInsets.zero
                            : const EdgeInsets.all(8),
                        constraints: isCompactWidth
                            ? const BoxConstraints(minWidth: 32, minHeight: 32)
                            : null,
                        tooltip: l10n.zoomInTooltip,
                        onPressed: () => _zoomBy(1.25),
                        icon: const Icon(Icons.add_rounded, size: 18),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Bottom-start pill: Unlimited badge OR swipeable page controls
            PositionedDirectional(
              bottom: 12,
              start: 12,
              child: isInfinite
                  ? Material(
                      elevation: 1,
                      color: colors.sidebarBackground,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                        side: BorderSide(color: colors.subtleDivider),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              Icons.all_inclusive_rounded,
                              size: 16,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              l10n.unlimitedCanvasBadge,
                              style: theme.textTheme.labelMedium,
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: l10n.fitCanvasTooltip,
                              onPressed: _fitPageNow,
                              icon: const Icon(
                                Icons.center_focus_strong_outlined,
                                size: 18,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : GestureDetector(
                      onHorizontalDragEnd: (DragEndDetails details) {
                        final v = details.primaryVelocity ?? 0;
                        if (v.abs() < 120) return;
                        final dir = detectHorizontalPageSwipe(
                          dx: v,
                          dy: 0,
                          isRtl: isRtl,
                        );
                        _applyPageSwipe(dir);
                      },
                      child: Material(
                        elevation: 1,
                        color: colors.sidebarBackground,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                          side: BorderSide(color: colors.subtleDivider),
                        ),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: isCompactWidth ? 2 : 6,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                padding: isCompactWidth
                                    ? EdgeInsets.zero
                                    : const EdgeInsets.all(8),
                                constraints: isCompactWidth
                                    ? const BoxConstraints(
                                        minWidth: 32,
                                        minHeight: 32,
                                      )
                                    : null,
                                tooltip: l10n.previousPageTooltip,
                                onPressed: session.activePageIndex > 0
                                    ? () =>
                                        _selectPage(session.activePageIndex - 1)
                                    : null,
                                icon: const Icon(
                                  Icons.chevron_left_rounded,
                                  size: 20,
                                ),
                              ),
                              Text(
                                isCompactWidth
                                    ? l10n.pageIndicatorCompact(
                                        session.activePageIndex + 1,
                                        pageCount,
                                      )
                                    : l10n.pageIndicator(
                                        session.activePageIndex + 1,
                                        pageCount,
                                      ),
                                style: theme.textTheme.labelMedium,
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                padding: isCompactWidth
                                    ? EdgeInsets.zero
                                    : const EdgeInsets.all(8),
                                constraints: isCompactWidth
                                    ? const BoxConstraints(
                                        minWidth: 32,
                                        minHeight: 32,
                                      )
                                    : null,
                                tooltip: l10n.nextPageTooltip,
                                onPressed:
                                    session.activePageIndex < pageCount - 1
                                        ? () => _selectPage(
                                              session.activePageIndex + 1,
                                            )
                                        : null,
                                icon: const Icon(
                                  Icons.chevron_right_rounded,
                                  size: 20,
                                ),
                              ),
                              if (isCompactWidth)
                                PopupMenuButton<_PageMenuAction>(
                                  tooltip: l10n.pageActionsMenuTooltip,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 32,
                                    minHeight: 32,
                                  ),
                                  icon: const Icon(
                                    Icons.more_vert_rounded,
                                    size: 18,
                                  ),
                                  onSelected: (_PageMenuAction action) {
                                    switch (action) {
                                      case _PageMenuAction.addPage:
                                        unawaited(widget.onAddPage());
                                      case _PageMenuAction.insertImagePage:
                                        widget.onInsertImagePage?.call();
                                      case _PageMenuAction.moveEarlier:
                                        widget.onMovePageEarlier();
                                      case _PageMenuAction.moveLater:
                                        widget.onMovePageLater();
                                      case _PageMenuAction.deletePage:
                                        widget.onDeletePage();
                                    }
                                  },
                                  itemBuilder: (BuildContext _) =>
                                      <PopupMenuEntry<_PageMenuAction>>[
                                    PopupMenuItem<_PageMenuAction>(
                                      value: _PageMenuAction.addPage,
                                      child: Text(l10n.addPageTooltip),
                                    ),
                                    if (widget.onInsertImagePage != null)
                                      PopupMenuItem<_PageMenuAction>(
                                        value: _PageMenuAction.insertImagePage,
                                        child: Text(l10n.actionInsertImagePage),
                                      ),
                                    if (pageCount > 1 &&
                                        session.activePageIndex > 0)
                                      PopupMenuItem<_PageMenuAction>(
                                        value: _PageMenuAction.moveEarlier,
                                        child: Text(l10n.movePageEarlierTooltip),
                                      ),
                                    if (pageCount > 1 &&
                                        session.activePageIndex < pageCount - 1)
                                      PopupMenuItem<_PageMenuAction>(
                                        value: _PageMenuAction.moveLater,
                                        child: Text(l10n.movePageLaterTooltip),
                                      ),
                                    if (pageCount > 1)
                                      PopupMenuItem<_PageMenuAction>(
                                        value: _PageMenuAction.deletePage,
                                        child: Text(l10n.deletePageTooltip),
                                      ),
                                  ],
                                )
                              else ...<Widget>[
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: l10n.addPageTooltip,
                                  onPressed: () => unawaited(widget.onAddPage()),
                                  icon: const Icon(
                                    Icons.note_add_outlined,
                                    size: 18,
                                  ),
                                ),
                                if (widget.onInsertImagePage != null)
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: l10n.actionInsertImagePage,
                                    onPressed: widget.onInsertImagePage,
                                    icon: const Icon(
                                      Icons.add_photo_alternate_outlined,
                                      size: 18,
                                    ),
                                  ),
                                if (pageCount > 1) ...<Widget>[
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: l10n.movePageEarlierTooltip,
                                    onPressed: session.activePageIndex > 0
                                        ? widget.onMovePageEarlier
                                        : null,
                                    icon: const Icon(
                                      Icons.arrow_back_rounded,
                                      size: 16,
                                    ),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: l10n.movePageLaterTooltip,
                                    onPressed:
                                        session.activePageIndex < pageCount - 1
                                            ? widget.onMovePageLater
                                            : null,
                                    icon: const Icon(
                                      Icons.arrow_forward_rounded,
                                      size: 16,
                                    ),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: l10n.deletePageTooltip,
                                    onPressed: widget.onDeletePage,
                                    icon: const Icon(
                                      Icons.delete_outline_rounded,
                                      size: 18,
                                    ),
                                  ),
                                ],
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
            ),

            // Non-persistent swipe-and-release radial shortcut wheel
            if (_quickMenuAnchor != null)
              Positioned.fill(
                child: RadialQuickMenu(
                  anchor: _quickMenuAnchor!,
                  viewportSize: size,
                  isDarkPaper: widget.isDarkPaper,
                  activeToolMode: session.toolMode,
                  activeColorArgb: session.activeToolConfig.colorArgb,
                  isSwipeMode: _quickMenuSwipeMode,
                  hoveredIndex: _quickMenuHoveredIndex,
                  onDismiss: () {
                    if (mounted) {
                      setState(() {
                        _quickMenuAnchor = null;
                        _quickMenuPointerId = null;
                        _quickMenuSwipeMode = false;
                        _quickMenuHoveredIndex = null;
                      });
                    }
                  },
                  onSelectColor: widget.onSelectColor,
                  onSelectTool: widget.onSelectTool,
                  onImport: widget.onImportFile,
                  onAddPage: () => unawaited(widget.onAddPage()),
                ),
              ),
          ],
        );
      },
    );
  }
}

enum _PageMenuAction {
  addPage,
  insertImagePage,
  moveEarlier,
  moveLater,
  deletePage,
}

class _LayerNotifier extends ChangeNotifier {
  void notify() {
    notifyListeners();
  }
}
