import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:noted_core/noted_core.dart';

import 'package:noted_flutter/l10n/app_localizations.dart';
import 'package:noted_flutter/stylus/flutter_pointer_stylus_adapter.dart';
import 'package:noted_flutter/theme/noted_theme.dart';
import 'package:noted_flutter/ui/ink_canvas_painter.dart';

/// Interactive handwriting canvas bridging raw Flutter pointer input through
/// [FlutterPointerStylusAdapter] into a pure-Dart [CanvasEditSession].
class InteractiveNoteCanvas extends StatefulWidget {
  const InteractiveNoteCanvas({
    super.key,
    required this.session,
    required this.stylusAdapter,
    required this.onSessionChanged,
    required this.onSampleObserved,
    required this.onAddPage,
    required this.onDeletePage,
    required this.onMovePageEarlier,
    required this.onMovePageLater,
    this.onStylusAction,
    this.backgroundAssetId,
    this.backgroundAssetMimeType,
    this.backgroundAssetBytes,
  });

  final CanvasEditSession session;
  final FlutterPointerStylusAdapter stylusAdapter;
  final VoidCallback onSessionChanged;
  final ValueChanged<StylusPointerSample> onSampleObserved;
  final VoidCallback onAddPage;
  final VoidCallback onDeletePage;
  final VoidCallback onMovePageEarlier;
  final VoidCallback onMovePageLater;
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
  String? _decodedAssetId;
  ui.Image? _decodedBackgroundImage;
  StreamSubscription<StylusActionEvent>? _actionSub;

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

  void _handlePointerEvent(PointerEvent event) {
    final sample = widget.stylusAdapter.handlePointerEvent(event);
    final beforeStrokeCount = widget.session.activePage.strokes.length;
    final beforeDirty = widget.session.isDirty;
    final beforeSelectionCount = widget.session.selectedStrokeIds.length;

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

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.notedColors;
    final theme = Theme.of(context);
    final session = widget.session;
    final pageCount = session.document.pages.length;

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
            PositionedDirectional(
              bottom: 12,
              start: 12,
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
                        icon: const Icon(Icons.chevron_right_rounded, size: 20),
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
                          icon: const Icon(Icons.arrow_back_rounded, size: 16),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: l10n.movePageLaterTooltip,
                          onPressed: session.activePageIndex < pageCount - 1
                              ? widget.onMovePageLater
                              : null,
                          icon:
                              const Icon(Icons.arrow_forward_rounded, size: 16),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: l10n.deletePageTooltip,
                          onPressed: widget.onDeletePage,
                          icon: const Icon(Icons.delete_outline_rounded, size: 18),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
