import 'dart:math' as math;

import '../models/note_models.dart';

/// User preference for how the writing sheet responds to app Dark Mode.
enum CanvasPaperMode {
  followAppTheme,
  alwaysWhitePaper,
}

/// Direction detected from a horizontal page-switch swipe gesture.
enum PageSwipeDirection {
  none,
  nextPage,
  previousPage,
}

/// Computes the WCAG relative luminance (`0.0` black .. `1.0` white) of an
/// ARGB color integer.
double relativeLuminance(int colorArgb) {
  double linearize(int channel) {
    final s = channel / 255.0;
    return s <= 0.03928 ? s / 12.92 : math.pow((s + 0.055) / 1.055, 2.4).toDouble();
  }

  final r = linearize((colorArgb >> 16) & 0xFF);
  final g = linearize((colorArgb >> 8) & 0xFF);
  final b = linearize(colorArgb & 0xFF);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

/// Adapts ink color strictly for **on-screen display** on dark paper (Nebo-style)
/// without mutating the underlying stored `.noted` / exported PDF/PNG color.
int adaptInkColorForDisplay(
  int colorArgb, {
  required bool isDarkPaper,
  required StrokeToolKind toolKind,
}) {
  if (!isDarkPaper) return colorArgb;

  final a = (colorArgb >> 24) & 0xFF;
  final r = (colorArgb >> 16) & 0xFF;
  final g = (colorArgb >> 8) & 0xFF;
  final b = colorArgb & 0xFF;
  final lum = relativeLuminance(colorArgb);

  final maxC = math.max(r, math.max(g, b));
  final minC = math.min(r, math.min(g, b));
  final chroma = maxC - minC;

  if (toolKind == StrokeToolKind.pen) {
    // Near-black / dark neutral ink (black, graphite, dark gray) -> crisp white.
    if (lum < 0.18 && chroma < 45) {
      return (a << 24) | 0x00F3F4F6;
    }
    // Dark saturated colors (dark blue, crimson, forest green) -> lift brightness
    // while keeping hue recognizable on dark paper.
    if (lum < 0.28) {
      final nr = (r + (255 - r) * 0.45).round().clamp(0, 255);
      final ng = (g + (255 - g) * 0.45).round().clamp(0, 255);
      final nb = (b + (255 - b) * 0.45).round().clamp(0, 255);
      return (a << 24) | (nr << 16) | (ng << 8) | nb;
    }
    return colorArgb;
  }

  // Highlighters are generally bright already; gently lift very dark ones.
  if (lum < 0.22) {
    final nr = (r + (255 - r) * 0.35).round().clamp(0, 255);
    final ng = (g + (255 - g) * 0.35).round().clamp(0, 255);
    final nb = (b + (255 - b) * 0.35).round().clamp(0, 255);
    return (a << 24) | (nr << 16) | (ng << 8) | nb;
  }
  return colorArgb;
}

/// Classifies a completed drag delta as a horizontal page-switch swipe,
/// respecting RTL layout direction.
PageSwipeDirection detectHorizontalPageSwipe({
  required double dx,
  required double dy,
  required bool isRtl,
  double thresholdPx = 72.0,
  double dominanceRatio = 1.7,
}) {
  if (dx.abs() < thresholdPx) {
    return PageSwipeDirection.none;
  }
  if (dx.abs() < dy.abs() * dominanceRatio) {
    return PageSwipeDirection.none;
  }
  final swipedLeft = dx < 0;
  if (isRtl) {
    return swipedLeft
        ? PageSwipeDirection.previousPage
        : PageSwipeDirection.nextPage;
  }
  return swipedLeft
      ? PageSwipeDirection.nextPage
      : PageSwipeDirection.previousPage;
}
