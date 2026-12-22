import '../models/note_models.dart';

/// Computes the rendered stroke width in typographic points (`pt`).
///
/// Honest behavior:
/// - Highlighters always render at uniform [StrokeToolConfig.baseWidthPt].
/// - Pens scale width only when a real [pressure] measurement is supplied.
///   When [pressure] is `null`, the uniform [StrokeToolConfig.baseWidthPt] is
///   returned without fabricating pressure variation.
double computeStrokeWidthPt({
  required StrokeToolConfig tool,
  required double? pressure,
}) {
  if (tool.kind == StrokeToolKind.highlighter || pressure == null) {
    return tool.baseWidthPt;
  }
  final clamped = pressure.clamp(0.0, 1.0);
  return tool.baseWidthPt * (0.45 + 0.95 * clamped);
}
