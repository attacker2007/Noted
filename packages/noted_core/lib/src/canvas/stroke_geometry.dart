import 'dart:math' as math;

import '../models/note_models.dart';
import 'canvas_viewport.dart';

/// Axis-aligned bounding box in page typographic points (`pt`).
class SelectionBounds {
  const SelectionBounds({
    required this.minX,
    required this.minY,
    required this.maxX,
    required this.maxY,
  });

  final double minX;
  final double minY;
  final double maxX;
  final double maxY;

  double get width => maxX - minX;
  double get height => maxY - minY;
  double get centerX => (minX + maxX) / 2.0;
  double get centerY => (minY + maxY) / 2.0;

  bool contains(double x, double y, {double padding = 8.0}) {
    return x >= minX - padding &&
        x <= maxX + padding &&
        y >= minY - padding &&
        y <= maxY + padding;
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is SelectionBounds &&
            minX == other.minX &&
            minY == other.minY &&
            maxX == other.maxX &&
            maxY == other.maxY;
  }

  @override
  int get hashCode => Object.hash(minX, minY, maxX, maxY);
}

/// Shortest Euclidean distance from point `(px, py)` to segment `[(x0, y0), (x1, y1)]`.
double distancePointToSegment(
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
  if (lenSq <= 1e-9) {
    return math.sqrt((px - x0) * (px - x0) + (py - y0) * (py - y0));
  }
  final t = (((px - x0) * dx + (py - y0) * dy) / lenSq).clamp(0.0, 1.0);
  final projX = x0 + t * dx;
  final projY = y0 + t * dy;
  return math.sqrt((px - projX) * (px - projX) + (py - projY) * (py - projY));
}

/// Shortest Euclidean distance between two line segments `[a0, a1]` and `[b0, b1]`.
double distanceSegmentToSegment(
  CanvasPoint a0,
  CanvasPoint a1,
  CanvasPoint b0,
  CanvasPoint b1,
) {
  if (_segmentsIntersect(a0, a1, b0, b1)) {
    return 0.0;
  }
  final d1 = distancePointToSegment(a0.x, a0.y, b0.x, b0.y, b1.x, b1.y);
  final d2 = distancePointToSegment(a1.x, a1.y, b0.x, b0.y, b1.x, b1.y);
  final d3 = distancePointToSegment(b0.x, b0.y, a0.x, a0.y, a1.x, a1.y);
  final d4 = distancePointToSegment(b1.x, b1.y, a0.x, a0.y, a1.x, a1.y);
  return math.min(math.min(d1, d2), math.min(d3, d4));
}

/// True when any point or segment of [stroke] comes within `eraserRadiusPt +
/// stroke.tool.baseWidthPt / 2` of `[segStart, segEnd]`.
bool strokeIntersectsEraserSegment(
  Stroke stroke,
  CanvasPoint segStart,
  CanvasPoint segEnd,
  double eraserRadiusPt,
) {
  final points = stroke.points;
  if (points.isEmpty) return false;

  final hitRadius = eraserRadiusPt + stroke.tool.baseWidthPt / 2.0;
  if (points.length == 1) {
    final p = points.first;
    return distancePointToSegment(
          p.x,
          p.y,
          segStart.x,
          segStart.y,
          segEnd.x,
          segEnd.y,
        ) <=
        hitRadius;
  }

  for (var i = 0; i < points.length - 1; i++) {
    final a = CanvasPoint(points[i].x, points[i].y);
    final b = CanvasPoint(points[i + 1].x, points[i + 1].y);
    if (distanceSegmentToSegment(a, b, segStart, segEnd) <= hitRadius) {
      return true;
    }
  }
  return false;
}

/// Splits [stroke] around the eraser segment `[segStart, segEnd]`, preserving
/// exact sensor metadata (including nullable pressure/tilt/orientation) on all
/// surviving sub-strokes.
///
/// Returns `[stroke]` (exact same instance) when the eraser misses [stroke].
List<Stroke> splitStrokeByEraserSegment(
  Stroke stroke,
  CanvasPoint segStart,
  CanvasPoint segEnd,
  double eraserRadiusPt,
  String Function() nextStrokeId,
) {
  final points = stroke.points;
  if (points.isEmpty) return const <Stroke>[];

  if (!strokeIntersectsEraserSegment(stroke, segStart, segEnd, eraserRadiusPt)) {
    return <Stroke>[stroke];
  }

  final hitRadius = eraserRadiusPt + stroke.tool.baseWidthPt / 2.0;
  if (points.length == 1) {
    return const <Stroke>[];
  }

  final runs = <List<StrokePoint>>[];
  var current = <StrokePoint>[];

  for (var i = 0; i < points.length; i++) {
    final pt = points[i];
    final pointDist = distancePointToSegment(
      pt.x,
      pt.y,
      segStart.x,
      segStart.y,
      segEnd.x,
      segEnd.y,
    );

    if (pointDist <= hitRadius) {
      if (current.length >= 2) {
        runs.add(current);
      }
      current = <StrokePoint>[];
      continue;
    }

    if (current.isNotEmpty) {
      final prev = current.last;
      final segDist = distanceSegmentToSegment(
        CanvasPoint(prev.x, prev.y),
        CanvasPoint(pt.x, pt.y),
        segStart,
        segEnd,
      );
      if (segDist <= hitRadius) {
        if (current.length >= 2) {
          runs.add(current);
        }
        current = <StrokePoint>[pt];
        continue;
      }
    }

    current.add(pt);
  }

  if (current.length >= 2) {
    runs.add(current);
  }

  if (runs.isEmpty) {
    return const <Stroke>[];
  }

  return runs
      .map(
        (run) => Stroke(
          id: runs.length == 1 ? stroke.id : nextStrokeId(),
          layerId: stroke.layerId,
          createdAtUtc: stroke.createdAtUtc,
          tool: stroke.tool,
          inputSource: stroke.inputSource,
          hasRealPressure: stroke.hasRealPressure,
          hasRealTilt: stroke.hasRealTilt,
          points: run,
        ),
      )
      .toList(growable: false);
}

/// Ray-casting point-in-polygon check. Returns `false` if fewer than 3 vertices.
bool pointInPolygon(double px, double py, List<CanvasPoint> polygon) {
  if (polygon.length < 3) return false;
  var inside = false;
  for (var i = 0, j = polygon.length - 1; i < polygon.length; j = i++) {
    final xi = polygon[i].x;
    final yi = polygon[i].y;
    final xj = polygon[j].x;
    final yj = polygon[j].y;

    final intersects = ((yi > py) != (yj > py)) &&
        (px < (xj - xi) * (py - yi) / ((yj - yi) == 0 ? 1e-12 : (yj - yi)) + xi);
    if (intersects) {
      inside = !inside;
    }
  }
  return inside;
}

/// True when at least half of [stroke]'s sample points lie inside [polygon].
bool strokeSelectedByLasso(Stroke stroke, List<CanvasPoint> polygon) {
  final points = stroke.points;
  if (points.isEmpty || polygon.length < 3) return false;
  var insideCount = 0;
  for (final pt in points) {
    if (pointInPolygon(pt.x, pt.y, polygon)) {
      insideCount++;
    }
  }
  return insideCount * 2 >= points.length;
}

/// Computes an axis-aligned bounding box covering all [strokes], expanded by
/// half each stroke's base width.
SelectionBounds? computeSelectionBounds(List<Stroke> strokes) {
  var found = false;
  var minX = double.infinity;
  var minY = double.infinity;
  var maxX = double.negativeInfinity;
  var maxY = double.negativeInfinity;

  for (final stroke in strokes) {
    final halfW = stroke.tool.baseWidthPt / 2.0;
    for (final pt in stroke.points) {
      found = true;
      if (pt.x - halfW < minX) minX = pt.x - halfW;
      if (pt.y - halfW < minY) minY = pt.y - halfW;
      if (pt.x + halfW > maxX) maxX = pt.x + halfW;
      if (pt.y + halfW > maxY) maxY = pt.y + halfW;
    }
  }

  if (!found) return null;
  return SelectionBounds(minX: minX, minY: minY, maxX: maxX, maxY: maxY);
}

/// Translates every point of [stroke] by `(dx, dy)` while preserving all tool
/// and nullable sensor metadata.
Stroke translateStroke(Stroke stroke, double dx, double dy) {
  return Stroke(
    id: stroke.id,
    layerId: stroke.layerId,
    createdAtUtc: stroke.createdAtUtc,
    tool: stroke.tool,
    inputSource: stroke.inputSource,
    hasRealPressure: stroke.hasRealPressure,
    hasRealTilt: stroke.hasRealTilt,
    points: stroke.points
        .map(
          (p) => StrokePoint(
            x: p.x + dx,
            y: p.y + dy,
            tMs: p.tMs,
            pressure: p.pressure,
            tiltRad: p.tiltRad,
            orientationRad: p.orientationRad,
          ),
        )
        .toList(growable: false),
  );
}

/// Scales [stroke] around `(centerX, centerY)` and scales its base width
/// proportionally (clamped to `[0.5, 64.0]` pt).
Stroke scaleStrokeAround(
  Stroke stroke, {
  required double centerX,
  required double centerY,
  required double scaleFactor,
}) {
  final nextWidth = (stroke.tool.baseWidthPt * scaleFactor).clamp(0.5, 64.0);
  return Stroke(
    id: stroke.id,
    layerId: stroke.layerId,
    createdAtUtc: stroke.createdAtUtc,
    tool: StrokeToolConfig(
      kind: stroke.tool.kind,
      colorArgb: stroke.tool.colorArgb,
      baseWidthPt: nextWidth,
      opacity: stroke.tool.opacity,
    ),
    inputSource: stroke.inputSource,
    hasRealPressure: stroke.hasRealPressure,
    hasRealTilt: stroke.hasRealTilt,
    points: stroke.points
        .map(
          (p) => StrokePoint(
            x: centerX + (p.x - centerX) * scaleFactor,
            y: centerY + (p.y - centerY) * scaleFactor,
            tMs: p.tMs,
            pressure: p.pressure,
            tiltRad: p.tiltRad,
            orientationRad: p.orientationRad,
          ),
        )
        .toList(growable: false),
  );
}

/// Returns a copy of [stroke] with its color updated to [newColorArgb].
Stroke recolorStroke(Stroke stroke, int newColorArgb) {
  return Stroke(
    id: stroke.id,
    layerId: stroke.layerId,
    createdAtUtc: stroke.createdAtUtc,
    tool: StrokeToolConfig(
      kind: stroke.tool.kind,
      colorArgb: newColorArgb,
      baseWidthPt: stroke.tool.baseWidthPt,
      opacity: stroke.tool.opacity,
    ),
    inputSource: stroke.inputSource,
    hasRealPressure: stroke.hasRealPressure,
    hasRealTilt: stroke.hasRealTilt,
    points: stroke.points,
  );
}

bool _segmentsIntersect(
  CanvasPoint a0,
  CanvasPoint a1,
  CanvasPoint b0,
  CanvasPoint b1,
) {
  final o1 = _orientation(a0, a1, b0);
  final o2 = _orientation(a0, a1, b1);
  final o3 = _orientation(b0, b1, a0);
  final o4 = _orientation(b0, b1, a1);

  if (o1 != o2 && o3 != o4) return true;
  if (o1 == 0 && _onSegment(a0, b0, a1)) return true;
  if (o2 == 0 && _onSegment(a0, b1, a1)) return true;
  if (o3 == 0 && _onSegment(b0, a0, b1)) return true;
  if (o4 == 0 && _onSegment(b0, a1, b1)) return true;
  return false;
}

int _orientation(CanvasPoint p, CanvasPoint q, CanvasPoint r) {
  final val = (q.y - p.y) * (r.x - q.x) - (q.x - p.x) * (r.y - q.y);
  if (val.abs() < 1e-9) return 0;
  return val > 0 ? 1 : 2;
}

bool _onSegment(CanvasPoint p, CanvasPoint q, CanvasPoint r) {
  return q.x <= math.max(p.x, r.x) + 1e-9 &&
      q.x >= math.min(p.x, r.x) - 1e-9 &&
      q.y <= math.max(p.y, r.y) + 1e-9 &&
      q.y >= math.min(p.y, r.y) - 1e-9;
}
