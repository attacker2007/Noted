import 'dart:math' as math;

/// Immutable 2D coordinate used by [CanvasViewport] transforms.
class CanvasPoint {
  const CanvasPoint(this.x, this.y);

  final double x;
  final double y;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is CanvasPoint && x == other.x && y == other.y;
  }

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() => 'CanvasPoint($x, $y)';
}

/// Immutable pan-and-zoom transform mapping between viewport pixels and page
/// typographic points (`pt`, 1/72 inch).
class CanvasViewport {
  const CanvasViewport({
    required this.scale,
    required this.offsetX,
    required this.offsetY,
    this.minScale = defaultMinScale,
    this.maxScale = defaultMaxScale,
  }) : assert(scale > 0, 'scale must be positive');

  const CanvasViewport.identity()
      : scale = 1.0,
        offsetX = 0.0,
        offsetY = 0.0,
        minScale = defaultMinScale,
        maxScale = defaultMaxScale;

  static const double defaultMinScale = 0.4;
  static const double defaultMaxScale = 5.0;

  final double scale;
  final double offsetX;
  final double offsetY;
  final double minScale;
  final double maxScale;

  /// Converts a viewport-space coordinate into page coordinates (`pt`).
  CanvasPoint viewportToPage(double vx, double vy) {
    return CanvasPoint((vx - offsetX) / scale, (vy - offsetY) / scale);
  }

  /// Converts a page coordinate (`pt`) into viewport space.
  CanvasPoint pageToViewport(double px, double py) {
    return CanvasPoint(px * scale + offsetX, py * scale + offsetY);
  }

  /// Translates the viewport by the given pixel delta.
  CanvasViewport panBy(double dx, double dy) {
    return CanvasViewport(
      scale: scale,
      offsetX: offsetX + dx,
      offsetY: offsetY + dy,
      minScale: minScale,
      maxScale: maxScale,
    );
  }

  /// Zooms by [scaleFactor] while keeping the page point beneath
  /// ([focalViewportX], [focalViewportY]) fixed on screen.
  CanvasViewport zoomAround({
    required double focalViewportX,
    required double focalViewportY,
    required double scaleFactor,
  }) {
    if (!scaleFactor.isFinite || scaleFactor <= 0) {
      return this;
    }
    final nextScale = (scale * scaleFactor).clamp(minScale, maxScale);
    if (nextScale == scale) {
      return this;
    }
    final anchor = viewportToPage(focalViewportX, focalViewportY);
    final nextOffsetX = focalViewportX - anchor.x * nextScale;
    final nextOffsetY = focalViewportY - anchor.y * nextScale;
    return CanvasViewport(
      scale: nextScale,
      offsetX: nextOffsetX,
      offsetY: nextOffsetY,
      minScale: minScale,
      maxScale: maxScale,
    );
  }

  /// Returns a centered viewport fitting the full page within the given
  /// viewport bounds while respecting [minScale] and [maxScale].
  static CanvasViewport fitPage({
    required double viewportWidth,
    required double viewportHeight,
    required double pageWidthPt,
    required double pageHeightPt,
    double originXPt = 0.0,
    double originYPt = 0.0,
    double padding = 24.0,
    double minScale = defaultMinScale,
    double maxScale = defaultMaxScale,
  }) {
    if (viewportWidth <= 0 ||
        viewportHeight <= 0 ||
        pageWidthPt <= 0 ||
        pageHeightPt <= 0) {
      return const CanvasViewport.identity();
    }
    final availableW = math.max(1.0, viewportWidth - padding * 2);
    final availableH = math.max(1.0, viewportHeight - padding * 2);
    final rawScale = math.min(availableW / pageWidthPt, availableH / pageHeightPt);
    final clampedScale = rawScale.clamp(minScale, maxScale);
    final offsetX =
        (viewportWidth - pageWidthPt * clampedScale) / 2.0 - originXPt * clampedScale;
    final offsetY =
        (viewportHeight - pageHeightPt * clampedScale) / 2.0 - originYPt * clampedScale;
    return CanvasViewport(
      scale: clampedScale,
      offsetX: offsetX,
      offsetY: offsetY,
      minScale: minScale,
      maxScale: maxScale,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is CanvasViewport &&
            scale == other.scale &&
            offsetX == other.offsetX &&
            offsetY == other.offsetY &&
            minScale == other.minScale &&
            maxScale == other.maxScale;
  }

  @override
  int get hashCode => Object.hash(scale, offsetX, offsetY, minScale, maxScale);
}
