import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:noted_core/noted_core.dart';

import 'package:noted_flutter/l10n/app_localizations.dart';
import 'package:noted_flutter/stylus/flutter_pointer_stylus_adapter.dart';
import 'package:noted_flutter/theme/noted_theme.dart';
import 'package:noted_flutter/ui/ink_canvas_painter.dart';
import 'package:noted_flutter/ui/radial_quick_menu.dart';

/// Interactive handwriting canvas bridging raw Flutter pointer input through
/// [FlutterPointerStylusAdapter] into a pure-Dart [CanvasEditSession].
///
/// Supports dark-mode smart ink, swipe-to-switch-pages, a floating selection
/// action bar, and a stationary long-press radial quick menu.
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
  });

  final CanvasEditSession session;
  final FlutterPointerStylusAdapter stylusAdapter;
  final bool isDarkPaper;
  final bool longPressWheelEnabled;
  final VoidCallback onSessionChanged;
  final ValueChanged<StylusPointerSample> onSampleObserved;
  final VoidCallback onAddPage;
  final VoidCallback onDeletePage;
  final VoidCallback onMovePageEarlier;
  final VoidCallback onMovePageLater;
  final VoidCallback onImportFile;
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

  @override
  State<InteractiveNoteCanvas> createState() => _InteractiveNoteCanvasState();
}

class _InteractiveNoteCanvasState extends State<InteractiveNoteCanvas> {
  String? _fittedKey;
  Size _lastViewportSize = Size.zero;
  double _fitScale = 1.0;
  String? _decodedAssetId;
  ui.Image? _decodedBackgroundImage;
  StreamSubscription<StylusActionEvent>? _actionSub;

  // Long-press radial menu tracking
  Timer? _longPressTimer;
  int? _longPressPointerId;
  Offset? _longPressStartPos;
  Offset? _quickMenuAnchor;

  // Page swipe tracking (single-pointer nav/stylus-only touch or 2-finger)
  final Map<int, Offset> _downPositions = <int, Offset>{};
  final Map<int, Offset> _lastPositions = <int, Offset>{};
  bool _multiTouchSwipeCandidate = false;
  double _multiTouchStartCentroidX = 0;
  double _multiTouchStartCentroidY = 0;
  double _multiTouchLastCentroidX = 0;
  double _multiTouchLastCentroidY = 0;

  @override
  void initState() {
    super.initState();
    _syncBackgroundImage();
    _actionSub = widget.stylusAdapter.actions.listen((StylusActionEvent event) {
      widget.onStylusAction?.call(event);
    });
  }

  @override
  void didUpdateWidget(covariant InteractiveNoteCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.backgroundAssetId != widget.backgroundAssetId ||
        oldWidget.backgroundAssetMimeType != widget.backgroundAssetMimeType ||
        oldWidget.backgroundAssetBytes != widget.backgroundAssetBytes) {
      _syncBackgroundImage();
    }
  }

  @override
  void dispose() {
    _cancelLongPressTimer();
    unawaited(_actionSub?.cancel());
    _decodedBackgroundImage?.dispose();
    super.dispose();
  }

  void _syncBackgroundImage() {
    final assetId = widget.backgroundAssetId;
    final mime = widget.backgroundAssetMimeType;
    final bytes = widget.backgroundAssetBytes;
    final isRenderableImage =
        (mime == 'image/png' || mime == 'image/jpeg') && bytes != null;

    if (!isRenderableImage || assetId == null) {
      if (_decodedBackgroundImage != null || _decodedAssetId != null) {
        _decodedBackgroundImage?.dispose();
        _decodedBackgroundImage = null;
        _decodedAssetId = null;
      }
      return;
    }

    if (_decodedAssetId == assetId) return;
    _decodedAssetId = assetId;
    ui.decodeImageFromList(bytes, (ui.Image image) {
      if (!mounted || _decodedAssetId != assetId) {
        image.dispose();
        return;
      }
      _decodedBackgroundImage?.dispose();
      setState(() {
        _decodedBackgroundImage = image;
      });
    });
  }

  void _ensureFitted(Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    _lastViewportSize = size;
    final key =
        '${widget.session.document.id}:${widget.session.activePage.id}';
    if (_fittedKey == key) return;
    _fittedKey = key;
    final fit = CanvasViewport.fitPage(
      viewportWidth: size.width,
      viewportHeight: size.height,
      pageWidthPt: widget.session.activePage.widthPt,
      pageHeightPt: widget.session.activePage.heightPt,
    );
    _fitScale = fit.scale;
    widget.session.setViewport(fit);
  }

  void _fitPageNow() {
    if (_lastViewportSize.width <= 0 || _lastViewportSize.height <= 0) return;
    final fit = CanvasViewport.fitPage(
      viewportWidth: _lastViewportSize.width,
      viewportHeight: _lastViewportSize.height,
      pageWidthPt: widget.session.activePage.widthPt,
      pageHeightPt: widget.session.activePage.heightPt,
    );
    _fitScale = fit.scale;
    setState(() {
      widget.session.setViewport(fit);
    });
  }

  void _zoomBy(double factor) {
    if (_lastViewportSize.width <= 0 || _lastViewportSize.height <= 0) return;
    final next = widget.session.viewport.zoomAround(
      focalViewportX: _lastViewportSize.width / 2.0,
      focalViewportY: _lastViewportSize.height / 2.0,
      scaleFactor: factor,
    );
    setState(() {
      widget.session.setViewport(next);
    });
  }

  void _cancelLongPressTimer() {
    _longPressTimer?.cancel();
    _longPressTimer = null;
    _longPressPointerId = null;
    _longPressStartPos = null;
  }

  void _handlePointerEvent(PointerEvent event) {
    if (_quickMenuAnchor != null) {
      return;
    }

    final sample = widget.stylusAdapter.handlePointerEvent(event);
    final beforeStrokeCount = widget.session.activePage.strokes.length;
    final beforeDirty = widget.session.isDirty;
    final beforeSelectionCount = widget.session.selectedStrokeIds.length;

    // Long-press quick menu tracking
    if (event is PointerDownEvent) {
      _downPositions[event.pointer] = event.localPosition;
      _lastPositions[event.pointer] = event.localPosition;

      if (_downPositions.length == 2) {
        _cancelLongPressTimer();
        final pts = _lastPositions.values.take(2).toList(growable: false);
        _multiTouchStartCentroidX = (pts[0].dx + pts[1].dx) / 2.0;
        _multiTouchStartCentroidY = (pts[0].dy + pts[1].dy) / 2.0;
        _multiTouchLastCentroidX = _multiTouchStartCentroidX;
        _multiTouchLastCentroidY = _multiTouchStartCentroidY;
        _multiTouchSwipeCandidate =
            widget.session.viewport.scale <= _fitScale * 1.25;
      } else if (_downPositions.length == 1 &&
          widget.longPressWheelEnabled &&
          widget.session.toolMode != CanvasToolMode.lasso) {
        _cancelLongPressTimer();
        _longPressPointerId = event.pointer;
        _longPressStartPos = event.localPosition;
        final anchor = event.localPosition;
        _longPressTimer = Timer(const Duration(milliseconds: 450), () {
          if (!mounted) return;
          widget.session.cancelActiveDraft();
          setState(() {
            _quickMenuAnchor = anchor;
          });
          _cancelLongPressTimer();
        });
      }
    } else if (event is PointerMoveEvent) {
      _lastPositions[event.pointer] = event.localPosition;
      if (_longPressPointerId == event.pointer && _longPressStartPos != null) {
        final dist = (event.localPosition - _longPressStartPos!).distance;
        if (dist > 8.0) {
          _cancelLongPressTimer();
        }
      }
      if (_lastPositions.length >= 2 && _multiTouchSwipeCandidate) {
        final pts = _lastPositions.values.take(2).toList(growable: false);
        _multiTouchLastCentroidX = (pts[0].dx + pts[1].dx) / 2.0;
        _multiTouchLastCentroidY = (pts[0].dy + pts[1].dy) / 2.0;
      }
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      if (_longPressPointerId == event.pointer) {
        _cancelLongPressTimer();
      }
      final startPos = _downPositions.remove(event.pointer);
      _lastPositions.remove(event.pointer);

      final isRtl = Directionality.of(context) == TextDirection.rtl;

      if (event is PointerUpEvent &&
          _multiTouchSwipeCandidate &&
          _downPositions.isEmpty) {
        _multiTouchSwipeCandidate = false;
        final dir = detectHorizontalPageSwipe(
          dx: _multiTouchLastCentroidX - _multiTouchStartCentroidX,
          dy: _multiTouchLastCentroidY - _multiTouchStartCentroidY,
          isRtl: isRtl,
        );
        if (_applyPageSwipe(dir)) {
          return;
        }
      } else if (event is PointerUpEvent &&
          startPos != null &&
          _downPositions.isEmpty) {
        final isNavPan =
            widget.session.toolMode == CanvasToolMode.navigate ||
                (widget.session.stylusOnlyDraw &&
                    sample.deviceKind == InputSourceKind.touch);
        if (isNavPan && !widget.session.isMultiTouchNavigating) {
          final delta = event.localPosition - startPos;
          final dir = detectHorizontalPageSwipe(
            dx: delta.dx,
            dy: delta.dy,
            isRtl: isRtl,
          );
          if (_applyPageSwipe(dir)) {
            return;
          }
        }
      }
    }

    widget.session.handlePointerSample(sample);
    widget.onSampleObserved(sample);

    final committedChange =
        widget.session.activePage.strokes.length != beforeStrokeCount ||
            widget.session.isDirty != beforeDirty ||
            widget.session.selectedStrokeIds.length != beforeSelectionCount;

    if (mounted) {
      setState(() {});
    }
    if (committedChange) {
      widget.onSessionChanged();
    }
  }

  bool _applyPageSwipe(PageSwipeDirection direction) {
    final session = widget.session;
    if (direction == PageSwipeDirection.nextPage &&
        session.activePageIndex < session.document.pages.length - 1) {
      _selectPage(session.activePageIndex + 1);
      return true;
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
      setState(() {
        widget.session.setViewport(next);
      });
    }
  }

  void _selectPage(int nextIndex) {
    widget.session.selectPage(nextIndex);
    _fittedKey = null;
    _ensureFitted(_lastViewportSize);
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

    const barWidth = 310.0;
    const barHeight = 46.0;
    final left = (topCenter.x - barWidth / 2)
        .clamp(12.0, math.max(12.0, viewportSize.width - barWidth - 12.0))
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
      child: Material(
        elevation: 4,
        color: colors.sidebarBackground,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: colors.subtleDivider),
        ),
        child: Padding(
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.notedColors;
    final theme = Theme.of(context);
    final session = widget.session;
    final pageCount = session.document.pages.length;
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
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
                  child: CustomPaint(
                    size: size,
                    painter: InkCanvasPainter(
                      page: session.activePage,
                      activeDraft: session.activeDraft,
                      viewport: session.viewport,
                      colors: colors,
                      isDarkPaper: widget.isDarkPaper,
                      backgroundImage: _decodedBackgroundImage,
                      selectedStrokeIds: session.selectedStrokeIds,
                      selectionBounds: session.selectionBounds,
                      activeLassoPolygon: session.activeLassoPolygon,
                      activeEraserPositionPt: session.activeEraserPositionPt,
                      eraserRadiusPt: session.eraserRadiusPt,
                    ),
                  ),
                ),
              ),
            ),

            // Floating selection action pill directly beside lassoed ink
            if (session.hasSelection && session.selectionBounds != null)
              _buildFloatingSelectionBar(context, size, l10n, colors, theme),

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
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: l10n.zoomOutTooltip,
                        onPressed: () => _zoomBy(1.0 / 1.25),
                        icon: const Icon(Icons.remove_rounded, size: 18),
                      ),
                      TextButton(
                        onPressed: _fitPageNow,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(52, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        child: Text(
                          '${(session.viewport.scale * 100).round()}%',
                          style: theme.textTheme.labelMedium,
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: l10n.zoomInTooltip,
                        onPressed: () => _zoomBy(1.25),
                        icon: const Icon(Icons.add_rounded, size: 18),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Compact swipeable page pill
            PositionedDirectional(
              bottom: 12,
              start: 12,
              child: GestureDetector(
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
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: l10n.previousPageTooltip,
                          onPressed: session.activePageIndex > 0
                              ? () => _selectPage(session.activePageIndex - 1)
                              : null,
                          icon: const Icon(Icons.chevron_left_rounded, size: 20),
                        ),
                        Text(
                          l10n.pageIndicator(
                            session.activePageIndex + 1,
                            pageCount,
                          ),
                          style: theme.textTheme.labelMedium,
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: l10n.nextPageTooltip,
                          onPressed: session.activePageIndex < pageCount - 1
                              ? () => _selectPage(session.activePageIndex + 1)
                              : null,
                          icon:
                              const Icon(Icons.chevron_right_rounded, size: 20),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: l10n.addPageTooltip,
                          onPressed: widget.onAddPage,
                          icon: const Icon(Icons.note_add_outlined, size: 18),
                        ),
                        if (pageCount > 1) ...<Widget>[
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: l10n.movePageEarlierTooltip,
                            onPressed: session.activePageIndex > 0
                                ? widget.onMovePageEarlier
                                : null,
                            icon:
                                const Icon(Icons.arrow_back_rounded, size: 16),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: l10n.movePageLaterTooltip,
                            onPressed: session.activePageIndex < pageCount - 1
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
                    ),
                  ),
                ),
              ),
            ),

            // Long-press radial shortcut wheel
            if (_quickMenuAnchor != null)
              Positioned.fill(
                child: RadialQuickMenu(
                  anchor: _quickMenuAnchor!,
                  viewportSize: size,
                  isDarkPaper: widget.isDarkPaper,
                  activeToolMode: session.toolMode,
                  activeColorArgb: session.activeToolConfig.colorArgb,
                  onDismiss: () {
                    if (mounted) {
                      setState(() {
                        _quickMenuAnchor = null;
                      });
                    }
                  },
                  onSelectColor: widget.onSelectColor,
                  onSelectTool: widget.onSelectTool,
                  onImport: widget.onImportFile,
                  onAddPage: widget.onAddPage,
                ),
              ),
          ],
        );
      },
    );
  }
}
