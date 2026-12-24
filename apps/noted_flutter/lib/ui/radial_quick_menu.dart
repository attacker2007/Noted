import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:noted_core/noted_core.dart';

import 'package:noted_flutter/l10n/app_localizations.dart';
import 'package:noted_flutter/theme/noted_theme.dart';

/// Compact circular radial shortcut wheel opened by long-pressing still on the
/// canvas (swipe-and-release mode) or from a stylus button (tap mode).
///
/// Places 8 items symmetrically at 45° intervals around the clamped center:
/// indices 0..3 are ink colors on the upper arc, and indices 4..7 are
/// Pen, Eraser, Import, and Add Page on the lower arc.
class RadialQuickMenu extends StatelessWidget {
  const RadialQuickMenu({
    super.key,
    required this.anchor,
    required this.viewportSize,
    required this.isDarkPaper,
    required this.activeToolMode,
    required this.activeColorArgb,
    required this.onDismiss,
    required this.onSelectColor,
    required this.onSelectTool,
    required this.onImport,
    required this.onAddPage,
    this.isSwipeMode = false,
    this.hoveredIndex,
  });

  final Offset anchor;
  final Size viewportSize;
  final bool isDarkPaper;
  final CanvasToolMode activeToolMode;
  final int activeColorArgb;
  final VoidCallback onDismiss;
  final ValueChanged<int> onSelectColor;
  final ValueChanged<CanvasToolMode> onSelectTool;
  final VoidCallback onImport;
  final VoidCallback onAddPage;
  final bool isSwipeMode;
  final int? hoveredIndex;

  static const int itemCount = 8;
  static const double _radius = 84.0;
  static const double _itemSize = 46.0;
  static const double _edgePadding = 16.0;
  static const double deadZoneRadius = 26.0;

  // Angles spaced 45° apart: upper semicircle (0..3), lower semicircle (4..7).
  static const List<double> _anglesRad = <double>[
    -math.pi * 0.875, // 0: color 0 (top-left)
    -math.pi * 0.625, // 1: color 1 (top-mid-left)
    -math.pi * 0.375, // 2: color 2 (top-mid-right)
    -math.pi * 0.125, // 3: color 3 (top-right)
    math.pi * 0.125,  // 4: Pen (bottom-right)
    math.pi * 0.375,  // 5: Eraser (bottom-mid-right)
    math.pi * 0.625,  // 6: Import (bottom-mid-left)
    math.pi * 0.875,  // 7: Add page (bottom-left)
  ];

  static Offset computeClampedCenter(Offset anchor, Size viewportSize) {
    final minX = _radius + _itemSize / 2 + _edgePadding;
    final maxX = math.max(minX, viewportSize.width - minX);
    final minY = _radius + _itemSize / 2 + _edgePadding;
    final maxY = math.max(minY, viewportSize.height - minY);
    return Offset(anchor.dx.clamp(minX, maxX), anchor.dy.clamp(minY, maxY));
  }

  /// Returns the item index (`0..7`) pointed to by [pointer] relative to
  /// [center], or `null` inside the center [deadZoneRadius].
  static int? hitTestSwipeIndex(Offset pointer, Offset center) {
    final delta = pointer - center;
    if (delta.distance < deadZoneRadius) {
      return null;
    }
    final angle = math.atan2(delta.dy, delta.dx);
    var bestIndex = 0;
    var bestDiff = double.infinity;
    for (var i = 0; i < _anglesRad.length; i++) {
      var diff = (angle - _anglesRad[i]).abs();
      if (diff > math.pi) {
        diff = 2 * math.pi - diff;
      }
      if (diff < bestDiff) {
        bestDiff = diff;
        bestIndex = i;
      }
    }
    return bestIndex;
  }

  static String itemLabel(int index, AppLocalizations l10n) {
    return switch (index) {
      0 || 1 || 2 || 3 => l10n.quickMenuColorLabel,
      4 => l10n.toolPen,
      5 => l10n.toolEraser,
      6 => l10n.quickMenuImport,
      7 => l10n.quickMenuAddPage,
      _ => '',
    };
  }

  static void executeAction({
    required int index,
    required CanvasToolMode activeToolMode,
    required ValueChanged<int> onSelectColor,
    required ValueChanged<CanvasToolMode> onSelectTool,
    required VoidCallback onImport,
    required VoidCallback onAddPage,
  }) {
    final palette = activeToolMode == CanvasToolMode.highlighter
        ? NotedInkPalette.highlighterColors
        : NotedInkPalette.penColors;
    if (index >= 0 && index < palette.length) {
      onSelectColor(palette[index]);
      return;
    }
    switch (index) {
      case 4:
        onSelectTool(CanvasToolMode.pen);
      case 5:
        onSelectTool(CanvasToolMode.eraser);
      case 6:
        onImport();
      case 7:
        onAddPage();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.notedColors;
    final theme = Theme.of(context);
    final center = computeClampedCenter(anchor, viewportSize);
    final cx = center.dx;
    final cy = center.dy;

    final palette = activeToolMode == CanvasToolMode.highlighter
        ? NotedInkPalette.highlighterColors
        : NotedInkPalette.penColors;
    final toolKind = activeToolMode == CanvasToolMode.highlighter
        ? StrokeToolKind.highlighter
        : StrokeToolKind.pen;

    final menuStack = Stack(
      children: <Widget>[
        Positioned.fill(
          child: isSwipeMode
              ? ColoredBox(
                  color: theme.colorScheme.scrim.withOpacity(0.14),
                )
              : GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onDismiss,
                  child: ColoredBox(
                    color: theme.colorScheme.scrim.withOpacity(0.18),
                  ),
                ),
        ),
        if (isSwipeMode && hoveredIndex != null)
          Positioned.fill(
            child: CustomPaint(
              painter: _SwipeRayPainter(
                center: center,
                angleRad: _anglesRad[hoveredIndex!],
                radius: _radius - _itemSize / 2,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
        for (var i = 0; i < palette.length; i++)
          _radialItem(
            cx: cx,
            cy: cy,
            angleRad: _anglesRad[i],
            scale: hoveredIndex == i ? 1.24 : 1.0,
            child: Tooltip(
              message: l10n.colorSwatchTooltip,
              child: Material(
                elevation: hoveredIndex == i ? 6 : 3,
                shape: CircleBorder(
                  side: BorderSide(
                    color: hoveredIndex == i || palette[i] == activeColorArgb
                        ? theme.colorScheme.primary
                        : colors.paperBorder,
                    width: hoveredIndex == i
                        ? 3.5
                        : (palette[i] == activeColorArgb ? 2.5 : 1.5),
                  ),
                ),
                color: Color(
                  adaptInkColorForDisplay(
                    palette[i],
                    isDarkPaper: isDarkPaper,
                    toolKind: toolKind,
                  ),
                ),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: isSwipeMode
                      ? null
                      : () {
                          onSelectColor(palette[i]);
                          onDismiss();
                        },
                  child: const SizedBox(width: _itemSize, height: _itemSize),
                ),
              ),
            ),
          ),
        _radialItem(
          cx: cx,
          cy: cy,
          angleRad: _anglesRad[4],
          scale: hoveredIndex == 4 ? 1.22 : 1.0,
          child: _actionCircle(
            context: context,
            icon: Icons.edit_outlined,
            tooltip: l10n.toolPen,
            selected: activeToolMode == CanvasToolMode.pen,
            hovered: hoveredIndex == 4,
            onTap: isSwipeMode
                ? null
                : () {
                    onSelectTool(CanvasToolMode.pen);
                    onDismiss();
                  },
          ),
        ),
        _radialItem(
          cx: cx,
          cy: cy,
          angleRad: _anglesRad[5],
          scale: hoveredIndex == 5 ? 1.22 : 1.0,
          child: _actionCircle(
            context: context,
            icon: Icons.auto_fix_normal_outlined,
            tooltip: l10n.toolEraser,
            selected: activeToolMode == CanvasToolMode.eraser,
            hovered: hoveredIndex == 5,
            onTap: isSwipeMode
                ? null
                : () {
                    onSelectTool(CanvasToolMode.eraser);
                    onDismiss();
                  },
          ),
        ),
        _radialItem(
          cx: cx,
          cy: cy,
          angleRad: _anglesRad[6],
          scale: hoveredIndex == 6 ? 1.22 : 1.0,
          child: _actionCircle(
            context: context,
            icon: Icons.file_upload_outlined,
            tooltip: l10n.quickMenuImport,
            selected: false,
            hovered: hoveredIndex == 6,
            onTap: isSwipeMode
                ? null
                : () {
                    onDismiss();
                    onImport();
                  },
          ),
        ),
        _radialItem(
          cx: cx,
          cy: cy,
          angleRad: _anglesRad[7],
          scale: hoveredIndex == 7 ? 1.22 : 1.0,
          child: _actionCircle(
            context: context,
            icon: Icons.note_add_outlined,
            tooltip: l10n.quickMenuAddPage,
            selected: false,
            hovered: hoveredIndex == 7,
            onTap: isSwipeMode
                ? null
                : () {
                    onDismiss();
                    onAddPage();
                  },
          ),
        ),
        Positioned(
          left: cx - 30,
          top: cy - 30,
          child: SizedBox(
            width: 60,
            height: 60,
            child: Material(
              elevation: 4,
              color: colors.sidebarBackground,
              shape: CircleBorder(
                side: BorderSide(
                  color: hoveredIndex != null
                      ? theme.colorScheme.primary
                      : colors.subtleDivider,
                ),
              ),
              child: isSwipeMode
                  ? Center(
                      child: hoveredIndex != null
                          ? Padding(
                              padding: const EdgeInsets.all(4),
                              child: Text(
                                itemLabel(hoveredIndex!, l10n),
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                            )
                          : Icon(
                              Icons.close_rounded,
                              size: 20,
                              color: colors.mutedText,
                            ),
                    )
                  : IconButton(
                      tooltip: l10n.quickMenuClose,
                      onPressed: onDismiss,
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
            ),
          ),
        ),
      ],
    );

    if (isSwipeMode) {
      return IgnorePointer(child: menuStack);
    }
    return menuStack;
  }

  Widget _radialItem({
    required double cx,
    required double cy,
    required double angleRad,
    required double scale,
    required Widget child,
  }) {
    final x = cx + math.cos(angleRad) * _radius - _itemSize / 2;
    final y = cy + math.sin(angleRad) * _radius - _itemSize / 2;
    return Positioned(
      left: x,
      top: y,
      child: Transform.scale(scale: scale, child: child),
    );
  }

  Widget _actionCircle({
    required BuildContext context,
    required IconData icon,
    required String tooltip,
    required bool selected,
    required bool hovered,
    required VoidCallback? onTap,
  }) {
    final colors = context.notedColors;
    final theme = Theme.of(context);
    final highlighted = selected || hovered;
    return Tooltip(
      message: tooltip,
      child: Material(
        elevation: hovered ? 6 : 3,
        color: highlighted
            ? theme.colorScheme.primaryContainer
            : colors.sidebarBackground,
        shape: CircleBorder(
          side: BorderSide(
            color: highlighted ? theme.colorScheme.primary : colors.subtleDivider,
            width: hovered ? 2.5 : 1.0,
          ),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: _itemSize,
            height: _itemSize,
            child: Icon(
              icon,
              size: 20,
              color: highlighted
                  ? theme.colorScheme.onPrimaryContainer
                  : theme.colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

class _SwipeRayPainter extends CustomPainter {
  const _SwipeRayPainter({
    required this.center,
    required this.angleRad,
    required this.radius,
    required this.color,
  });

  final Offset center;
  final double angleRad;
  final double radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final target = Offset(
      center.dx + math.cos(angleRad) * radius,
      center.dy + math.sin(angleRad) * radius,
    );
    final paint = Paint()
      ..color = color.withOpacity(0.72)
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(center, target, paint);
  }

  @override
  bool shouldRepaint(covariant _SwipeRayPainter oldDelegate) {
    return oldDelegate.center != center ||
        oldDelegate.angleRad != angleRad ||
        oldDelegate.color != color;
  }
}
