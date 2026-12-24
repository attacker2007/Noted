import 'dart:math' as math;
import 'dart:typed_data';

import '../canvas/stroke_width.dart';
import '../models/note_models.dart';
import 'image_codec.dart';
import 'io_interfaces.dart';

const String pngExportFormatId = 'png';
const String pngFileExtension = 'png';
const String pngMimeType = 'image/png';

/// Pure-Dart PNG raster exporter for note pages.
///
/// Renders white paper, page background guides (`ruled`, `grid`, `dot`),
/// optional PNG image backgrounds, highlighter strokes with per-stroke coverage
/// compositing (so overlapping segments never double-darken), and anti-aliased
/// pen strokes (pressure-modulated only when real pressure is present).
class PngNoteExporter implements NoteExporter {
  const PngNoteExporter({this.defaultScale = 2.0});

  final double defaultScale;

  @override
  String get formatId => pngExportFormatId;

  @override
  String get fileExtension => pngFileExtension;

  @override
  String get mimeType => pngMimeType;

  @override
  ExportedPayload exportNote(
    NoteDocument note, {
    Map<String, Uint8List> assets = const <String, Uint8List>{},
    Map<int, Uint8List> renderedPageBackgrounds = const <int, Uint8List>{},
  }) {
    return exportPage(
      note,
      0,
      assets: assets,
      renderedPageBackgrounds: renderedPageBackgrounds,
    );
  }

  /// Exports a single page (0-based [pageIndex]) to an 8-bit RGBA PNG.
  ExportedPayload exportPage(
    NoteDocument note,
    int pageIndex, {
    double? scale,
    Map<String, Uint8List> assets = const <String, Uint8List>{},
    Map<int, Uint8List> renderedPageBackgrounds = const <int, Uint8List>{},
  }) {
    if (pageIndex < 0 || pageIndex >= note.pages.length) {
      throw RangeError.index(pageIndex, note.pages, 'pageIndex');
    }
    var effectiveScale = (scale ?? defaultScale).clamp(0.5, 4.0);
    final page = note.pages[pageIndex];
    const maxDimensionPx = 4096.0;
    final maxSidePt = math.max(page.widthPt, page.heightPt);
    if (maxSidePt * effectiveScale > maxDimensionPx && maxSidePt > 0) {
      effectiveScale = (maxDimensionPx / maxSidePt).clamp(0.1, effectiveScale);
    }
    final width = math.max(1, (page.widthPt * effectiveScale).round());
    final height = math.max(1, (page.heightPt * effectiveScale).round());

    final rgba = Uint8List(width * height * 4);
    rgba.fillRange(0, rgba.length, 255); // Opaque white paper

    // Composite pre-rendered or PNG background asset if present.
    var drewAssetBackground = false;
    if (page.background.type == PageBackgroundType.asset) {
      final bgBytes = renderedPageBackgrounds[pageIndex] ??
          (page.background.assetId != null
              ? assets[page.background.assetId!]
              : null);
      if (bgBytes != null && ImageCodec.isPngBytes(bgBytes)) {
        try {
          final bg = ImageCodec.decodePng(bgBytes);
          _blitScaledRgba(rgba, width, height, bg);
          drewAssetBackground = true;
        } catch (_) {
          // Leave white paper if background asset cannot be decoded here.
        }
      }
    }

    if (!drewAssetBackground) {
      _drawPageGuides(rgba, width, height, page, effectiveScale);
    }

    // Highlighter strokes underneath pen ink (single-pass per-stroke alpha).
    for (final stroke in page.strokes) {
      if (stroke.tool.kind == StrokeToolKind.highlighter) {
        _drawHighlighterStroke(
          rgba,
          width,
          height,
          stroke,
          effectiveScale,
          page.originXPt,
          page.originYPt,
        );
      }
    }

    // Pen strokes on top.
    for (final stroke in page.strokes) {
      if (stroke.tool.kind == StrokeToolKind.pen) {
        _drawPenStroke(
          rgba,
          width,
          height,
          stroke,
          effectiveScale,
          page.originXPt,
          page.originYPt,
        );
      }
    }

    final pngBytes = ImageCodec.encodePng(
      RawRgbaImage(width: width, height: height, rgba: rgba),
    );
    return ExportedPayload(
      bytes: pngBytes,
      formatId: pngExportFormatId,
      fileExtension: pngFileExtension,
      mimeType: pngMimeType,
      suggestedFileName:
          '${_sanitizeFileName(note.title)}-page-${pageIndex + 1}.$pngFileExtension',
    );
  }

  /// Exports every page of [note] as separate PNG payloads.
  List<ExportedPayload> exportAllPages(
    NoteDocument note, {
    double? scale,
    Map<String, Uint8List> assets = const <String, Uint8List>{},
    Map<int, Uint8List> renderedPageBackgrounds = const <int, Uint8List>{},
  }) {
    final results = <ExportedPayload>[];
    for (var i = 0; i < note.pages.length; i++) {
      results.add(
        exportPage(
          note,
          i,
          scale: scale,
          assets: assets,
          renderedPageBackgrounds: renderedPageBackgrounds,
        ),
      );
    }
    return List<ExportedPayload>.unmodifiable(results);
  }

  void _blitScaledRgba(
    Uint8List dst,
    int dstW,
    int dstH,
    RawRgbaImage src,
  ) {
    for (var y = 0; y < dstH; y++) {
      final sy = ((y * src.height) ~/ dstH).clamp(0, src.height - 1);
      for (var x = 0; x < dstW; x++) {
        final sx = ((x * src.width) ~/ dstW).clamp(0, src.width - 1);
        final sIdx = (sy * src.width + sx) * 4;
        final dIdx = (y * dstW + x) * 4;
        final alpha = src.rgba[sIdx + 3] / 255.0;
        _blendPixel(
          dst,
          dIdx,
          src.rgba[sIdx],
          src.rgba[sIdx + 1],
          src.rgba[sIdx + 2],
          alpha,
        );
      }
    }
  }

  void _drawPageGuides(
    Uint8List rgba,
    int width,
    int height,
    NotePage page,
    double scale,
  ) {
    const gr = 220;
    const gg = 225;
    const gb = 235;
    final lineThickness = math.max(1, (0.75 * scale).round());

    final ox = page.originXPt;
    final oy = page.originYPt;

    switch (page.background.type) {
      case PageBackgroundType.blank:
      case PageBackgroundType.asset:
        return;

      case PageBackgroundType.ruled:
        const step = 28.0;
        final startY = ((oy + 28.0) / step).ceil() * step;
        for (var wy = startY; wy < oy + page.heightPt - 20.0; wy += step) {
          final py = ((wy - oy) * scale).round();
          for (var t = 0; t < lineThickness; t++) {
            final row = py + t;
            if (row < 0 || row >= height) continue;
            for (var x = 0; x < width; x++) {
              _setRgb(rgba, (row * width + x) * 4, gr, gg, gb);
            }
          }
        }

      case PageBackgroundType.ruledMargin:
        const step = 28.0;
        final startY = ((oy + 28.0) / step).ceil() * step;
        for (var wy = startY; wy < oy + page.heightPt - 20.0; wy += step) {
          final py = ((wy - oy) * scale).round();
          for (var t = 0; t < lineThickness; t++) {
            final row = py + t;
            if (row < 0 || row >= height) continue;
            for (var x = 0; x < width; x++) {
              _setRgb(rgba, (row * width + x) * 4, gr, gg, gb);
            }
          }
        }
        final marginCol = ((72.0 - ox) * scale).round();
        for (var t = 0; t < lineThickness; t++) {
          final col = marginCol + t;
          if (col < 0 || col >= width) continue;
          for (var y = 0; y < height; y++) {
            _setRgb(rgba, (y * width + col) * 4, 230, 158, 158);
          }
        }

      case PageBackgroundType.cornell:
        const step = 28.0;
        final headerY = 76.0 - oy;
        final summaryY = page.heightPt - 100.0;
        final cueX = (page.widthPt * 0.28).clamp(96.0, 220.0);
        final cueCol = (cueX * scale).round().clamp(0, width - 1);
        final startY = ((oy + 76.0 + step) / step).ceil() * step;
        for (var wy = startY; wy < oy + summaryY; wy += step) {
          final py = ((wy - oy) * scale).round();
          for (var t = 0; t < lineThickness; t++) {
            final row = py + t;
            if (row < 0 || row >= height) continue;
            for (var x = cueCol; x < width; x++) {
              _setRgb(rgba, (row * width + x) * 4, gr, gg, gb);
            }
          }
        }
        final headerRow = (headerY * scale).round();
        final summaryRow = (summaryY * scale).round();
        if (headerRow >= 0 && headerRow < height) {
          for (var t = 0; t < lineThickness; t++) {
            final row = headerRow + t;
            if (row < 0 || row >= height) continue;
            for (var x = 0; x < width; x++) {
              _setRgb(rgba, (row * width + x) * 4, 178, 191, 212);
            }
          }
        }
        if (summaryRow >= 0 && summaryRow < height) {
          for (var t = 0; t < lineThickness; t++) {
            final row = summaryRow + t;
            if (row < 0 || row >= height) continue;
            for (var x = 0; x < width; x++) {
              _setRgb(rgba, (row * width + x) * 4, 178, 191, 212);
            }
          }
        }
        final yStart = math.max(0, headerRow);
        final yEnd = math.min(height, summaryRow);
        for (var t = 0; t < lineThickness; t++) {
          final col = cueCol + t;
          if (col < 0 || col >= width) continue;
          for (var y = yStart; y < yEnd; y++) {
            _setRgb(rgba, (y * width + col) * 4, 178, 191, 212);
          }
        }

      case PageBackgroundType.grid:
        const step = 24.0;
        final startX = (ox / step).ceil() * step;
        final startY = (oy / step).ceil() * step;
        for (var wx = startX; wx < ox + page.widthPt; wx += step) {
          final px = ((wx - ox) * scale).round();
          for (var t = 0; t < lineThickness; t++) {
            final col = px + t;
            if (col < 0 || col >= width) continue;
            for (var y = 0; y < height; y++) {
              _setRgb(rgba, (y * width + col) * 4, gr, gg, gb);
            }
          }
        }
        for (var wy = startY; wy < oy + page.heightPt; wy += step) {
          final py = ((wy - oy) * scale).round();
          for (var t = 0; t < lineThickness; t++) {
            final row = py + t;
            if (row < 0 || row >= height) continue;
            for (var x = 0; x < width; x++) {
              _setRgb(rgba, (row * width + x) * 4, gr, gg, gb);
            }
          }
        }

      case PageBackgroundType.dot:
        const step = 24.0;
        final startX = (ox / step).ceil() * step;
        final startY = (oy / step).ceil() * step;
        final radius = math.max(1.0, 1.0 * scale);
        for (var wy = startY; wy < oy + page.heightPt; wy += step) {
          for (var wx = startX; wx < ox + page.widthPt; wx += step) {
            _drawDisc(
              rgba,
              width,
              height,
              (wx - ox) * scale,
              (wy - oy) * scale,
              radius,
              gr,
              gg,
              gb,
              1.0,
            );
          }
        }
    }
  }

  void _drawHighlighterStroke(
    Uint8List rgba,
    int width,
    int height,
    Stroke stroke,
    double scale,
    double originXPt,
    double originYPt,
  ) {
    final points = stroke.points;
    if (points.isEmpty) return;

    final radius = (stroke.tool.baseWidthPt * scale) / 2.0;
    final pad = radius.ceil() + 2;

    var minX = width.toDouble();
    var minY = height.toDouble();
    var maxX = 0.0;
    var maxY = 0.0;
    for (final p in points) {
      final sx = (p.x - originXPt) * scale;
      final sy = (p.y - originYPt) * scale;
      if (sx < minX) minX = sx;
      if (sy < minY) minY = sy;
      if (sx > maxX) maxX = sx;
      if (sy > maxY) maxY = sy;
    }

    final bx0 = math.max(0, minX.floor() - pad);
    final by0 = math.max(0, minY.floor() - pad);
    final bx1 = math.min(width - 1, maxX.ceil() + pad);
    final by1 = math.min(height - 1, maxY.ceil() + pad);
    if (bx0 > bx1 || by0 > by1) return;

    final bw = bx1 - bx0 + 1;
    final bh = by1 - by0 + 1;
    final coverage = Float32List(bw * bh);

    if (points.length == 1) {
      _stampCoverageSegment(
        coverage,
        bx0,
        by0,
        bw,
        bh,
        (points.first.x - originXPt) * scale,
        (points.first.y - originYPt) * scale,
        (points.first.x - originXPt) * scale,
        (points.first.y - originYPt) * scale,
        radius,
      );
    } else {
      for (var i = 0; i < points.length - 1; i++) {
        final a = points[i];
        final b = points[i + 1];
        _stampCoverageSegment(
          coverage,
          bx0,
          by0,
          bw,
          bh,
          (a.x - originXPt) * scale,
          (a.y - originYPt) * scale,
          (b.x - originXPt) * scale,
          (b.y - originYPt) * scale,
          radius,
        );
      }
    }

    final color = stroke.tool.colorArgb;
    final r = (color >> 16) & 0xFF;
    final g = (color >> 8) & 0xFF;
    final b = color & 0xFF;
    final baseAlpha = stroke.tool.opacity.clamp(0.0, 1.0);

    for (var ly = 0; ly < bh; ly++) {
      final y = by0 + ly;
      for (var lx = 0; lx < bw; lx++) {
        final cov = coverage[ly * bw + lx];
        if (cov <= 0.0) continue;
        final x = bx0 + lx;
        _blendPixel(rgba, (y * width + x) * 4, r, g, b, cov * baseAlpha);
      }
    }
  }

  void _drawPenStroke(
    Uint8List rgba,
    int width,
    int height,
    Stroke stroke,
    double scale,
    double originXPt,
    double originYPt,
  ) {
    final points = stroke.points;
    if (points.isEmpty) return;

    final color = stroke.tool.colorArgb;
    final r = (color >> 16) & 0xFF;
    final g = (color >> 8) & 0xFF;
    final b = color & 0xFF;
    final opacity = stroke.tool.opacity.clamp(0.0, 1.0);

    if (points.length == 1) {
      final p = points.first;
      final wPt = computeStrokeWidthPt(
        tool: stroke.tool,
        pressure: stroke.hasRealPressure ? p.pressure : null,
      );
      _drawDisc(
        rgba,
        width,
        height,
        (p.x - originXPt) * scale,
        (p.y - originYPt) * scale,
        (wPt * scale) / 2.0,
        r,
        g,
        b,
        opacity,
      );
      return;
    }

    for (var i = 0; i < points.length - 1; i++) {
      final a = points[i];
      final bPt = points[i + 1];
      final avgP = stroke.hasRealPressure
          ? ((a.pressure != null && bPt.pressure != null)
              ? (a.pressure! + bPt.pressure!) / 2.0
              : (a.pressure ?? bPt.pressure))
          : null;
      final wPt = computeStrokeWidthPt(tool: stroke.tool, pressure: avgP);
      _drawSegment(
        rgba,
        width,
        height,
        (a.x - originXPt) * scale,
        (a.y - originYPt) * scale,
        (bPt.x - originXPt) * scale,
        (bPt.y - originYPt) * scale,
        (wPt * scale) / 2.0,
        r,
        g,
        b,
        opacity,
      );
    }
  }

  void _drawDisc(
    Uint8List rgba,
    int width,
    int height,
    double cx,
    double cy,
    double radius,
    int r,
    int g,
    int b,
    double opacity,
  ) {
    _drawSegment(rgba, width, height, cx, cy, cx, cy, radius, r, g, b, opacity);
  }

  void _drawSegment(
    Uint8List rgba,
    int width,
    int height,
    double x0,
    double y0,
    double x1,
    double y1,
    double radius,
    int r,
    int g,
    int b,
    double opacity,
  ) {
    const aa = 0.75;
    final pad = (radius + aa).ceil();
    final minX = math.max(0, math.min(x0, x1).floor() - pad);
    final maxX = math.min(width - 1, math.max(x0, x1).ceil() + pad);
    final minY = math.max(0, math.min(y0, y1).floor() - pad);
    final maxY = math.min(height - 1, math.max(y0, y1).ceil() + pad);

    for (var y = minY; y <= maxY; y++) {
      for (var x = minX; x <= maxX; x++) {
        final dist = _distanceToSegment(x + 0.5, y + 0.5, x0, y0, x1, y1);
        final cov = ((radius + aa - dist) / (aa * 2)).clamp(0.0, 1.0);
        if (cov <= 0.0) continue;
        _blendPixel(rgba, (y * width + x) * 4, r, g, b, cov * opacity);
      }
    }
  }

  void _stampCoverageSegment(
    Float32List coverage,
    int bx0,
    int by0,
    int bw,
    int bh,
    double x0,
    double y0,
    double x1,
    double y1,
    double radius,
  ) {
    const aa = 0.75;
    final pad = (radius + aa).ceil();
    final minX = math.max(bx0, math.min(x0, x1).floor() - pad);
    final maxX = math.min(bx0 + bw - 1, math.max(x0, x1).ceil() + pad);
    final minY = math.max(by0, math.min(y0, y1).floor() - pad);
    final maxY = math.min(by0 + bh - 1, math.max(y0, y1).ceil() + pad);

    for (var y = minY; y <= maxY; y++) {
      final ly = y - by0;
      for (var x = minX; x <= maxX; x++) {
        final dist = _distanceToSegment(x + 0.5, y + 0.5, x0, y0, x1, y1);
        final cov = ((radius + aa - dist) / (aa * 2)).clamp(0.0, 1.0);
        final idx = ly * bw + (x - bx0);
        if (cov > coverage[idx]) {
          coverage[idx] = cov;
        }
      }
    }
  }

  double _distanceToSegment(
    double px,
    double py,
    double x0,
    double y0,
    double x1,
    double y1,
  ) {
    final dx = x1 - x0;
    final dy = y1 - y0;
    final lenSq = dx * dx + dy * dy;
    if (lenSq <= 1e-6) {
      return math.sqrt((px - x0) * (px - x0) + (py - y0) * (py - y0));
    }
    final t = (((px - x0) * dx + (py - y0) * dy) / lenSq).clamp(0.0, 1.0);
    final projX = x0 + t * dx;
    final projY = y0 + t * dy;
    return math.sqrt((px - projX) * (px - projX) + (py - projY) * (py - projY));
  }

  void _setRgb(Uint8List rgba, int idx, int r, int g, int b) {
    rgba[idx] = r;
    rgba[idx + 1] = g;
    rgba[idx + 2] = b;
    rgba[idx + 3] = 255;
  }

  void _blendPixel(
    Uint8List rgba,
    int idx,
    int sr,
    int sg,
    int sb,
    double alpha,
  ) {
    final a = alpha.clamp(0.0, 1.0);
    final inv = 1.0 - a;
    rgba[idx] = (sr * a + rgba[idx] * inv).round().clamp(0, 255);
    rgba[idx + 1] = (sg * a + rgba[idx + 1] * inv).round().clamp(0, 255);
    rgba[idx + 2] = (sb * a + rgba[idx + 2] * inv).round().clamp(0, 255);
    rgba[idx + 3] = 255;
  }

  static String _sanitizeFileName(String title) {
    final cleaned = title
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return cleaned.isEmpty ? 'note' : cleaned;
  }
}
