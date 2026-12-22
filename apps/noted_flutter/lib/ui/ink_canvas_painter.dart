import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:noted_core/noted_core.dart';

import 'package:noted_flutter/theme/noted_theme.dart';

/// Renders a single [NotePage] background guide (or decoded imported image),
/// committed highlighter and pen strokes (with optional Nebo-style dark-mode
/// ink adaptation), the optional in-progress [ActiveStrokeDraft], and
/// selection/lasso/eraser overlays.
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

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(viewport.offsetX, viewport.offsetY);
    canvas.scale(viewport.scale, viewport.scale);

    final pageRect = Rect.fromLTWH(0, 0, page.widthPt, page.heightPt);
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
        backgroundImage!.width.toDouble(),
        backgroundImage!.height.toDouble(),
      );
      canvas.drawImageRect(
        backgroundImage!,
        srcRect,
        pageRect,
        Paint()..filterQuality = FilterQuality.medium,
      );
    } else {
      _paintPageGuides(canvas, pageRect, guideColor);
    }

    final allStrokes = <Stroke>[
      ...page.strokes,
      if (activeDraft != null) activeDraft!.toStroke(),
    ];

    // Draw highlighter strokes underneath pen ink so text stays crisp.
    for (final stroke in allStrokes) {
      if (stroke.tool.kind == StrokeToolKind.highlighter) {
        _paintStroke(canvas, stroke);
      }
    }
    for (final stroke in allStrokes) {
      if (stroke.tool.kind == StrokeToolKind.pen) {
        _paintStroke(canvas, stroke);
      }
    }

    _paintSelectionOverlays(canvas);
    _paintLassoOverlay(canvas);
    _paintEraserCursor(canvas);

    canvas.restore();
    canvas.drawRect(pageRect, paperBorder);
    canvas.restore();
  }

  void _paintPageGuides(Canvas canvas, Rect pageRect, Color guideColor) {
    final guidePaint = Paint()
      ..color = guideColor
      ..strokeWidth = 0.8;

    switch (page.background.type) {
      case PageBackgroundType.blank:
      case PageBackgroundType.asset:
        return;

      case PageBackgroundType.ruled:
        const step = 28.0;
        for (var y = 64.0; y < pageRect.height - 28.0; y += step) {
          canvas.drawLine(
            Offset(0, y),
            Offset(pageRect.width, y),
            guidePaint,
          );
        }
        return;

      case PageBackgroundType.grid:
        const step = 24.0;
        for (var x = step; x < pageRect.width; x += step) {
          canvas.drawLine(Offset(x, 0), Offset(x, pageRect.height), guidePaint);
        }
        for (var y = step; y < pageRect.height; y += step) {
          canvas.drawLine(Offset(0, y), Offset(pageRect.width, y), guidePaint);
        }
        return;

      case PageBackgroundType.dot:
        const step = 24.0;
        final dotPaint = Paint()..color = guideColor;
        for (var y = step; y < pageRect.height; y += step) {
          for (var x = step; x < pageRect.width; x += step) {
            canvas.drawCircle(Offset(x, y), 1.1, dotPaint);
          }
        }
        return;
    }
  }

  void _paintStroke(Canvas canvas, Stroke stroke) {
    final points = stroke.points;
    if (points.isEmpty) return;

    final displayArgb = adaptInkColorForDisplay(
      stroke.tool.colorArgb,
      isDarkPaper: isDarkPaper,
      toolKind: stroke.tool.kind,
    );
    final baseColor = Color(displayArgb);
    final strokeColor = baseColor.withValues(alpha: stroke.tool.opacity);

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

      for (var i = 0; i < points.length - 1; i++) {
        final a = points[i];
        final b = points[i + 1];
        final pressure = _averagePressure(a.pressure, b.pressure);
        segPaint.strokeWidth = computeStrokeWidthPt(
          tool: stroke.tool,
          pressure: pressure,
        );
        canvas.drawLine(Offset(a.x, a.y), Offset(b.x, b.y), segPaint);
      }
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

  void _paintSelectionOverlays(Canvas canvas) {
    final bounds = selectionBounds;
    if (bounds == null || selectedStrokeIds.isEmpty) return;

    final rect = Rect.fromLTRB(
      bounds.minX - 6,
      bounds.minY - 6,
      bounds.maxX + 6,
      bounds.maxY + 6,
    );
    final fill = Paint()
      ..color = colors.selectionAccent.withValues(alpha: 0.08)
      ..style = PaintingStyle.fill;
    final border = Paint()
      ..color = colors.selectionAccent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 / viewport.scale;

    canvas.drawRect(rect, fill);
    canvas.drawRect(rect, border);
  }

  void _paintLassoOverlay(Canvas canvas) {
    if (activeLassoPolygon.length < 2) return;
    final path = Path()
      ..moveTo(activeLassoPolygon.first.x, activeLassoPolygon.first.y);
    for (var i = 1; i < activeLassoPolygon.length; i++) {
      path.lineTo(activeLassoPolygon[i].x, activeLassoPolygon[i].y);
    }
    final fill = Paint()
      ..color = colors.selectionAccent.withValues(alpha: 0.08)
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

  void _paintEraserCursor(Canvas canvas) {
    final pos = activeEraserPositionPt;
    if (pos == null) return;
    final cursor = Paint()
      ..color = colors.eraserCursor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 / viewport.scale;
    canvas.drawCircle(Offset(pos.x, pos.y), eraserRadiusPt, cursor);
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
        oldDelegate.eraserRadiusPt != eraserRadiusPt;
  }
}
