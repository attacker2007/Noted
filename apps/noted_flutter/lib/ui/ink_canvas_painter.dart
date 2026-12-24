import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:noted_core/noted_core.dart';

import 'package:noted_flutter/theme/noted_theme.dart';

/// Shared geometry helpers for smooth stroke rendering.
void paintNotedStroke(
  Canvas canvas,
  Stroke stroke, {
  required bool isDarkPaper,
}) {
  final points = stroke.points;
  if (points.isEmpty) return;

  final displayArgb = adaptInkColorForDisplay(
    stroke.tool.colorArgb,
    isDarkPaper: isDarkPaper,
    toolKind: stroke.tool.kind,
  );
  final baseColor = Color(displayArgb);
  final strokeColor = baseColor.withOpacity(stroke.tool.opacity);

  if (points.length == 1) {
    final p = points.first;
    final width = computeStrokeWidthPt(
      tool: stroke.tool,
      pressure: stroke.hasRealPressure ? p.pressure : null,
    );
    final dotPaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.fill;
    canvas.drawCircle(Offset(p.x, p.y), width / 2.0, dotPaint);
    return;
  }

  if (stroke.tool.kind == StrokeToolKind.pen && stroke.hasRealPressure) {
    final segPaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (points.length == 2) {
      final a = points[0];
      final b = points[1];
      segPaint.strokeWidth = computeStrokeWidthPt(
        tool: stroke.tool,
        pressure: _averagePressure(a.pressure, b.pressure),
      );
      canvas.drawLine(Offset(a.x, a.y), Offset(b.x, b.y), segPaint);
      return;
    }

    // Smooth midpoint quadratic Bezier segments with per-segment pressure width
    // so curved handwriting never flattens into straight chords.
    var prevMidX = (points[0].x + points[1].x) / 2.0;
    var prevMidY = (points[0].y + points[1].y) / 2.0;
    segPaint.strokeWidth = computeStrokeWidthPt(
      tool: stroke.tool,
      pressure: _averagePressure(points[0].pressure, points[1].pressure),
    );
    canvas.drawLine(
      Offset(points[0].x, points[0].y),
      Offset(prevMidX, prevMidY),
      segPaint,
    );

    final segPath = Path();
    for (var i = 1; i < points.length - 1; i++) {
      final curr = points[i];
      final next = points[i + 1];
      final midX = (curr.x + next.x) / 2.0;
      final midY = (curr.y + next.y) / 2.0;
      segPaint.strokeWidth = computeStrokeWidthPt(
        tool: stroke.tool,
        pressure: curr.pressure ?? _averagePressure(points[i - 1].pressure, next.pressure),
      );
      segPath
        ..reset()
        ..moveTo(prevMidX, prevMidY)
        ..quadraticBezierTo(curr.x, curr.y, midX, midY);
      canvas.drawPath(segPath, segPaint);
      prevMidX = midX;
      prevMidY = midY;
    }

    final last = points.last;
    final prev = points[points.length - 2];
    segPaint.strokeWidth = computeStrokeWidthPt(
      tool: stroke.tool,
      pressure: _averagePressure(prev.pressure, last.pressure),
    );
    canvas.drawLine(
      Offset(prevMidX, prevMidY),
      Offset(last.x, last.y),
      segPaint,
    );
    return;
  }

  final path = Path()..moveTo(points.first.x, points.first.y);
  for (var i = 1; i < points.length - 1; i++) {
    final curr = points[i];
    final next = points[i + 1];
    final midX = (curr.x + next.x) / 2.0;
    final midY = (curr.y + next.y) / 2.0;
    path.quadraticBezierTo(curr.x, curr.y, midX, midY);
  }
  path.lineTo(points.last.x, points.last.y);

  final paint = Paint()
    ..color = strokeColor
    ..style = PaintingStyle.stroke
    ..strokeWidth = stroke.tool.baseWidthPt
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  canvas.drawPath(path, paint);
}

double? _averagePressure(double? a, double? b) {
  if (a != null && b != null) return (a + b) / 2.0;
  return a ?? b;
}

/// Static background layer cached inside a [RepaintBoundary] so active pen moves
/// never re-rasterize committed strokes, guides, or decoded PDF/image pages.
class CommittedCanvasPainter extends CustomPainter {
  CommittedCanvasPainter({
    required this.pageProvider,
    required this.viewportProvider,
    required this.colors,
    required this.isDarkPaper,
    required this.backgroundImageProvider,
    required this.selectedStrokeIdsProvider,
    required this.selectionBoundsProvider,
    required this.isRtl,
    Listenable? repaint,
  }) : super(repaint: repaint);

  final NotePage Function() pageProvider;
  final CanvasViewport Function() viewportProvider;
  final NotedColors colors;
  final bool isDarkPaper;
  final ui.Image? Function() backgroundImageProvider;
  final Set<String> Function() selectedStrokeIdsProvider;
  final SelectionBounds? Function() selectionBoundsProvider;
  final bool isRtl;

  @override
  void paint(Canvas canvas, Size size) {
    final page = pageProvider();
    final viewport = viewportProvider();
    final backgroundImage = backgroundImageProvider();
    final selectedStrokeIds = selectedStrokeIdsProvider();
    final selectionBounds = selectionBoundsProvider();

    canvas.save();
    canvas.translate(viewport.offsetX, viewport.offsetY);
    canvas.scale(viewport.scale, viewport.scale);

    final pageRect = Rect.fromLTWH(
      page.originXPt,
      page.originYPt,
      page.widthPt,
      page.heightPt,
    );
    final paperColor =
        isDarkPaper ? colors.paperSurface : colors.lightPaperSurface;
    final borderColor =
        isDarkPaper ? colors.paperBorder : colors.lightPaperBorder;
    final guideColor =
        isDarkPaper ? colors.paperGuideLine : colors.lightPaperGuideLine;

    final paperFill = Paint()..color = paperColor;
    final paperBorder = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0 / viewport.scale;

    canvas.drawRect(pageRect, paperFill);

    canvas.save();
    canvas.clipRect(pageRect);
    if (backgroundImage != null) {
      final srcRect = Rect.fromLTWH(
        0,
        0,
        backgroundImage.width.toDouble(),
        backgroundImage.height.toDouble(),
      );
      canvas.drawImageRect(
        backgroundImage,
        srcRect,
        pageRect,
        Paint()..filterQuality = FilterQuality.medium,
      );
    } else {
      _paintPageGuides(canvas, page, pageRect, guideColor);
    }

    for (final stroke in page.strokes) {
      if (stroke.tool.kind == StrokeToolKind.highlighter) {
        paintNotedStroke(canvas, stroke, isDarkPaper: isDarkPaper);
      }
    }
    for (final stroke in page.strokes) {
      if (stroke.tool.kind == StrokeToolKind.pen) {
        paintNotedStroke(canvas, stroke, isDarkPaper: isDarkPaper);
      }
    }

    if (selectionBounds != null && selectedStrokeIds.isNotEmpty) {
      final rect = Rect.fromLTRB(
        selectionBounds.minX - 6,
        selectionBounds.minY - 6,
        selectionBounds.maxX + 6,
        selectionBounds.maxY + 6,
      );
      final fill = Paint()
        ..color = colors.selectionAccent.withOpacity(0.08)
        ..style = PaintingStyle.fill;
      final border = Paint()
        ..color = colors.selectionAccent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5 / viewport.scale;
      canvas.drawRect(rect, fill);
      canvas.drawRect(rect, border);
    }

    canvas.restore();
    canvas.drawRect(pageRect, paperBorder);
    canvas.restore();
  }

  void _paintPageGuides(
    Canvas canvas,
    NotePage page,
    Rect pageRect,
    Color guideColor,
  ) {
    final guidePaint = Paint()
      ..color = guideColor
      ..strokeWidth = 0.85;

    final left = pageRect.left;
    final top = pageRect.top;
    final right = pageRect.right;
    final bottom = pageRect.bottom;

    switch (page.background.type) {
      case PageBackgroundType.blank:
      case PageBackgroundType.asset:
        return;

      case PageBackgroundType.ruled:
        const step = 28.0;
        final startY = ((top + (page.isInfinite ? 0.0 : 28.0)) / step).ceil() * step;
        for (var y = startY; y < bottom - (page.isInfinite ? 0.0 : 20.0); y += step) {
          canvas.drawLine(Offset(left, y), Offset(right, y), guidePaint);
        }
        return;

      case PageBackgroundType.ruledMargin:
        const step = 28.0;
        final startY = ((top + (page.isInfinite ? 0.0 : 28.0)) / step).ceil() * step;
        for (var y = startY; y < bottom - (page.isInfinite ? 0.0 : 20.0); y += step) {
          canvas.drawLine(Offset(left, y), Offset(right, y), guidePaint);
        }
        final marginX = isRtl ? right - 72.0 : 72.0;
        if (marginX >= left && marginX <= right) {
          final marginPaint = Paint()
            ..color = guideColor.withOpacity(0.95)
            ..strokeWidth = 1.1;
          canvas.drawLine(
            Offset(marginX, top),
            Offset(marginX, bottom),
            marginPaint,
          );
        }
        return;

      case PageBackgroundType.cornell:
        const step = 28.0;
        final headerY = 76.0;
        final summaryY = bottom - 100.0;
        final cueWidth = (pageRect.width * 0.28).clamp(96.0, 220.0);
        final cueX = isRtl ? right - cueWidth : left + cueWidth;
        final notesLeft = isRtl ? left : cueX;
        final notesRight = isRtl ? cueX : right;
        final startY = ((top + 76.0 + step) / step).ceil() * step;
        for (var y = startY; y < summaryY; y += step) {
          canvas.drawLine(
            Offset(notesLeft, y),
            Offset(notesRight, y),
            guidePaint,
          );
        }
        final dividerPaint = Paint()
          ..color = colors.paperBorder.withOpacity(isDarkPaper ? 0.85 : 0.9)
          ..strokeWidth = 1.15;
        if (headerY > top && headerY < bottom) {
          canvas.drawLine(
            Offset(left, headerY),
            Offset(right, headerY),
            dividerPaint,
          );
        }
        if (summaryY > top && summaryY < bottom) {
          canvas.drawLine(
            Offset(left, summaryY),
            Offset(right, summaryY),
            dividerPaint,
          );
          final cueTop = headerY.clamp(top, summaryY);
          canvas.drawLine(
            Offset(cueX, cueTop),
            Offset(cueX, summaryY),
            dividerPaint,
          );
        }
        return;

      case PageBackgroundType.grid:
        const step = 24.0;
        final startX = (left / step).ceil() * step;
        final startY = (top / step).ceil() * step;
        for (var x = startX; x < right; x += step) {
          canvas.drawLine(Offset(x, top), Offset(x, bottom), guidePaint);
        }
        for (var y = startY; y < bottom; y += step) {
          canvas.drawLine(Offset(left, y), Offset(right, y), guidePaint);
        }
        return;

      case PageBackgroundType.dot:
        const step = 24.0;
        final startX = (left / step).ceil() * step;
        final startY = (top / step).ceil() * step;
        final dotPaint = Paint()..color = guideColor;
        for (var y = startY; y < bottom; y += step) {
          for (var x = startX; x < right; x += step) {
            canvas.drawCircle(Offset(x, y), 1.15, dotPaint);
          }
        }
        return;
    }
  }

  @override
  bool shouldRepaint(covariant CommittedCanvasPainter oldDelegate) {
    return oldDelegate.colors != colors ||
        oldDelegate.isDarkPaper != isDarkPaper ||
        oldDelegate.isRtl != isRtl;
  }
}

/// Lightweight overlay painter redrawn on every pointer move without touching
/// the widget tree or re-rasterizing the committed page.
class ActiveInkPainter extends CustomPainter {
  ActiveInkPainter({
    required this.pageProvider,
    required this.activeDraftProvider,
    required this.viewportProvider,
    required this.colors,
    required this.isDarkPaper,
    required this.activeLassoPolygonProvider,
    required this.activeEraserPositionProvider,
    required this.eraserRadiusPtProvider,
    required this.holdRingAnchorProvider,
    required this.holdRingProgressProvider,
    this.predictedPointsProvider,
    Listenable? repaint,
  }) : super(repaint: repaint);

  final NotePage Function() pageProvider;
  final ActiveStrokeDraft? Function() activeDraftProvider;
  final CanvasViewport Function() viewportProvider;
  final NotedColors colors;
  final bool isDarkPaper;
  final List<CanvasPoint> Function() activeLassoPolygonProvider;
  final CanvasPoint? Function() activeEraserPositionProvider;
  final double Function() eraserRadiusPtProvider;
  final Offset? Function() holdRingAnchorProvider;
  final double Function() holdRingProgressProvider;
  final List<CanvasPoint> Function()? predictedPointsProvider;

  @override
  void paint(Canvas canvas, Size size) {
    final page = pageProvider();
    final viewport = viewportProvider();
    final activeDraft = activeDraftProvider();
    final activeLassoPolygon = activeLassoPolygonProvider();
    final activeEraserPositionPt = activeEraserPositionProvider();
    final eraserRadiusPt = eraserRadiusPtProvider();

    canvas.save();
    canvas.translate(viewport.offsetX, viewport.offsetY);
    canvas.scale(viewport.scale, viewport.scale);

    final pageRect = Rect.fromLTWH(
      page.originXPt,
      page.originYPt,
      page.widthPt,
      page.heightPt,
    );
    canvas.clipRect(pageRect);

    if (activeDraft != null) {
      paintNotedStroke(canvas, activeDraft.toStroke(), isDarkPaper: isDarkPaper);

      // Ephemeral low-latency predicted tail (never committed to NotePage).
      final predicted = predictedPointsProvider?.call();
      if (predicted != null &&
          predicted.isNotEmpty &&
          activeDraft.points.isNotEmpty) {
        final tailStart = activeDraft.points.last;
        final displayArgb = adaptInkColorForDisplay(
          activeDraft.tool.colorArgb,
          isDarkPaper: isDarkPaper,
          toolKind: activeDraft.tool.kind,
        );
        final tailPaint = Paint()
          ..color = Color(displayArgb).withOpacity(activeDraft.tool.opacity)
          ..style = PaintingStyle.stroke
          ..strokeWidth = computeStrokeWidthPt(
            tool: activeDraft.tool,
            pressure: activeDraft.hasRealPressure ? tailStart.pressure : null,
          )
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        final tailPath = Path()..moveTo(tailStart.x, tailStart.y);
        for (final pt in predicted) {
          tailPath.lineTo(pt.x, pt.y);
        }
        canvas.drawPath(tailPath, tailPaint);
      }
    }

    if (activeLassoPolygon.length >= 2) {
      final path = Path()
        ..moveTo(activeLassoPolygon.first.x, activeLassoPolygon.first.y);
      for (var i = 1; i < activeLassoPolygon.length; i++) {
        path.lineTo(activeLassoPolygon[i].x, activeLassoPolygon[i].y);
      }
      final fill = Paint()
        ..color = colors.selectionAccent.withOpacity(0.08)
        ..style = PaintingStyle.fill;
      final stroke = Paint()
        ..color = colors.selectionAccent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5 / viewport.scale
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(path, fill);
      canvas.drawPath(path, stroke);
    }

    if (activeEraserPositionPt != null) {
      final cursor = Paint()
        ..color = colors.eraserCursor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5 / viewport.scale;
      canvas.drawCircle(
        Offset(activeEraserPositionPt.x, activeEraserPositionPt.y),
        eraserRadiusPt,
        cursor,
      );
    }

    canvas.restore();

    // Subtle viewport-space hold progress ring before radial wheel appears.
    final holdAnchor = holdRingAnchorProvider();
    final holdProgress = holdRingProgressProvider();
    if (holdAnchor != null && holdProgress > 0.0) {
      final ringPaint = Paint()
        ..color = colors.selectionAccent.withOpacity(0.72)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round;
      final trackPaint = Paint()
        ..color = colors.subtleDivider.withOpacity(0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0;
      const radius = 18.0;
      final rect = Rect.fromCircle(center: holdAnchor, radius: radius);
      canvas.drawCircle(holdAnchor, radius, trackPaint);
      canvas.drawArc(
        rect,
        -1.5707963267948966,
        holdProgress.clamp(0.0, 1.0) * 6.283185307179586,
        false,
        ringPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant ActiveInkPainter oldDelegate) {
    return oldDelegate.colors != colors ||
        oldDelegate.isDarkPaper != isDarkPaper;
  }
}

/// Backward-compatible single-layer painter retained for direct reuse/tests.
class InkCanvasPainter extends CustomPainter {
  const InkCanvasPainter({
    required this.page,
    required this.activeDraft,
    required this.viewport,
    required this.colors,
    required this.isDarkPaper,
    this.backgroundImage,
    this.selectedStrokeIds = const <String>{},
    this.selectionBounds,
    this.activeLassoPolygon = const <CanvasPoint>[],
    this.activeEraserPositionPt,
    this.eraserRadiusPt = 12.0,
    this.isRtl = false,
  });

  final NotePage page;
  final ActiveStrokeDraft? activeDraft;
  final CanvasViewport viewport;
  final NotedColors colors;
  final bool isDarkPaper;
  final ui.Image? backgroundImage;
  final Set<String> selectedStrokeIds;
  final SelectionBounds? selectionBounds;
  final List<CanvasPoint> activeLassoPolygon;
  final CanvasPoint? activeEraserPositionPt;
  final double eraserRadiusPt;
  final bool isRtl;

  @override
  void paint(Canvas canvas, Size size) {
    CommittedCanvasPainter(
      pageProvider: () => page,
      viewportProvider: () => viewport,
      colors: colors,
      isDarkPaper: isDarkPaper,
      backgroundImageProvider: () => backgroundImage,
      selectedStrokeIdsProvider: () => selectedStrokeIds,
      selectionBoundsProvider: () => selectionBounds,
      isRtl: isRtl,
    ).paint(canvas, size);
    ActiveInkPainter(
      pageProvider: () => page,
      activeDraftProvider: () => activeDraft,
      viewportProvider: () => viewport,
      colors: colors,
      isDarkPaper: isDarkPaper,
      activeLassoPolygonProvider: () => activeLassoPolygon,
      activeEraserPositionProvider: () => activeEraserPositionPt,
      eraserRadiusPtProvider: () => eraserRadiusPt,
      holdRingAnchorProvider: () => null,
      holdRingProgressProvider: () => 0.0,
    ).paint(canvas, size);
  }

  @override
  bool shouldRepaint(covariant InkCanvasPainter oldDelegate) {
    return oldDelegate.page != page ||
        oldDelegate.activeDraft != activeDraft ||
        oldDelegate.viewport != viewport ||
        oldDelegate.colors != colors ||
        oldDelegate.isDarkPaper != isDarkPaper ||
        oldDelegate.backgroundImage != backgroundImage ||
        oldDelegate.selectedStrokeIds != selectedStrokeIds ||
        oldDelegate.selectionBounds != selectionBounds ||
        oldDelegate.activeLassoPolygon != activeLassoPolygon ||
        oldDelegate.activeEraserPositionPt != activeEraserPositionPt ||
        oldDelegate.eraserRadiusPt != eraserRadiusPt ||
        oldDelegate.isRtl != isRtl;
  }
}
