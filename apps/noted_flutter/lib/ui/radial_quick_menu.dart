import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:noted_core/noted_core.dart';

import 'package:noted_flutter/l10n/app_localizations.dart';
import 'package:noted_flutter/theme/noted_theme.dart';

/// Compact circular radial shortcut wheel opened by long-pressing still on the
/// canvas. Offers instant access to ink colors, drawing tools, import, and add
/// page without reaching across the tablet screen.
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

  static const double _radius = 78.0;
  static const double _itemSize = 44.0;
  static const double _edgePadding = 16.0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.notedColors;
    final theme = Theme.of(context);

    final minX = _radius + _itemSize / 2 + _edgePadding;
    final maxX = math.max(minX, viewportSize.width - minX);
    final minY = _radius + _itemSize / 2 + _edgePadding;
    final maxY = math.max(minY, viewportSize.height - minY);
    final cx = anchor.dx.clamp(minX, maxX);
    final cy = anchor.dy.clamp(minY, maxY);

    final palette = activeToolMode == CanvasToolMode.highlighter
        ? NotedInkPalette.highlighterColors
        : NotedInkPalette.penColors;
    final toolKind = activeToolMode == CanvasToolMode.highlighter
        ? StrokeToolKind.highlighter
        : StrokeToolKind.pen;

    final entries = <Widget>[
      // Top arc: 4 quick ink color swatches
      for (var i = 0; i < palette.length; i++)
        _radialItem(
          cx: cx,
          cy: cy,
          angleRad: -math.pi * 0.85 + i * (math.pi * 0.7 / 3),
          child: Tooltip(
            message: l10n.colorSwatchTooltip,
            child: Material(
              elevation: 3,
              shape: CircleBorder(
                side: BorderSide(
                  color: palette[i] == activeColorArgb
                      ? theme.colorScheme.primary
                      : colors.paperBorder,
                  width: palette[i] == activeColorArgb ? 3 : 1.5,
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
                onTap: () {
                  onSelectColor(palette[i]);
                  onDismiss();
                },
                child: const SizedBox(width: _itemSize, height: _itemSize),
              ),
            ),
          ),
        ),
      // Bottom arc: Pen, Eraser, Import, Add Page
      _radialItem(
        cx: cx,
        cy: cy,
        angleRad: math.pi * 0.15,
        child: _actionCircle(
          context: context,
          icon: Icons.edit_outlined,
          tooltip: l10n.toolPen,
          selected: activeToolMode == CanvasToolMode.pen,
          onTap: () {
            onSelectTool(CanvasToolMode.pen);
            onDismiss();
          },
        ),
      ),
      _radialItem(
        cx: cx,
        cy: cy,
        angleRad: math.pi * 0.38,
        child: _actionCircle(
          context: context,
          icon: Icons.auto_fix_normal_outlined,
          tooltip: l10n.toolEraser,
          selected: activeToolMode == CanvasToolMode.eraser,
          onTap: () {
            onSelectTool(CanvasToolMode.eraser);
            onDismiss();
          },
        ),
      ),
      _radialItem(
        cx: cx,
        cy: cy,
        angleRad: math.pi * 0.62,
        child: _actionCircle(
          context: context,
          icon: Icons.file_upload_outlined,
          tooltip: l10n.quickMenuImport,
          selected: false,
          onTap: () {
            onDismiss();
            onImport();
          },
        ),
      ),
      _radialItem(
        cx: cx,
        cy: cy,
        angleRad: math.pi * 0.85,
        child: _actionCircle(
          context: context,
          icon: Icons.note_add_outlined,
          tooltip: l10n.quickMenuAddPage,
          selected: false,
          onTap: () {
            onDismiss();
            onAddPage();
          },
        ),
      ),
    ];

    return Stack(
      children: <Widget>[
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onDismiss,
            child: ColoredBox(
              color: theme.colorScheme.scrim.withValues(alpha: 0.18),
            ),
          ),
        ),
        ...entries,
        Positioned(
          left: cx - 22,
          top: cy - 22,
          child: Material(
            elevation: 4,
            color: colors.sidebarBackground,
            shape: CircleBorder(
              side: BorderSide(color: colors.subtleDivider),
            ),
            child: IconButton(
              tooltip: l10n.quickMenuClose,
              onPressed: onDismiss,
              icon: const Icon(Icons.close_rounded, size: 20),
            ),
          ),
        ),
      ],
    );
  }

  Widget _radialItem({
    required double cx,
    required double cy,
    required double angleRad,
    required Widget child,
  }) {
    final x = cx + math.cos(angleRad) * _radius - _itemSize / 2;
    final y = cy + math.sin(angleRad) * _radius - _itemSize / 2;
    return Positioned(left: x, top: y, child: child);
  }

  Widget _actionCircle({
    required BuildContext context,
    required IconData icon,
    required String tooltip,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final colors = context.notedColors;
    final theme = Theme.of(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        elevation: 3,
        color: selected
            ? theme.colorScheme.primaryContainer
            : colors.sidebarBackground,
        shape: CircleBorder(
          side: BorderSide(
            color: selected ? theme.colorScheme.primary : colors.subtleDivider,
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
              color: selected
                  ? theme.colorScheme.onPrimaryContainer
                  : theme.colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}
