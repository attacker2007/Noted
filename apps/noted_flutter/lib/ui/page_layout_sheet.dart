import 'dart:async';

import 'package:flutter/material.dart';
import 'package:noted_core/noted_core.dart';

import 'package:noted_flutter/l10n/app_localizations.dart';
import 'package:noted_flutter/state/workspace_controller.dart';
import 'package:noted_flutter/theme/noted_theme.dart';

/// Opens a visual bottom sheet to choose the active page's layout template,
/// switch between Paged and Nebo-style Unlimited canvas modes, apply to all
/// pages, or save the selection as the default for new notes.
Future<void> showPageLayoutSheet({
  required BuildContext context,
  required WorkspaceController controller,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (BuildContext _) {
      return ListenableBuilder(
        listenable: controller,
        builder: (BuildContext ctx, _) {
          return _PageLayoutSheetBody(controller: controller);
        },
      );
    },
  );
}

class _PageLayoutSheetBody extends StatelessWidget {
  const _PageLayoutSheetBody({required this.controller});

  final WorkspaceController controller;

  static const List<PageBackgroundType> _templates = <PageBackgroundType>[
    PageBackgroundType.blank,
    PageBackgroundType.ruled,
    PageBackgroundType.ruledMargin,
    PageBackgroundType.grid,
    PageBackgroundType.dot,
    PageBackgroundType.cornell,
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.notedColors;
    final theme = Theme.of(context);
    final session = controller.activeSession;
    if (session == null) {
      return const SizedBox.shrink();
    }

    final activePage = session.activePage;
    final isAssetPage = activePage.background.type == PageBackgroundType.asset;
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            l10n.pageLayoutSheetTitle,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            l10n.pageLayoutCanvasModeSection,
            style: theme.textTheme.labelLarge?.copyWith(
              color: colors.mutedText,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          SegmentedButton<bool>(
            segments: <ButtonSegment<bool>>[
              ButtonSegment<bool>(
                value: false,
                label: Text(l10n.canvasModePaged),
                icon: const Icon(Icons.description_outlined, size: 18),
              ),
              ButtonSegment<bool>(
                value: true,
                label: Text(l10n.canvasModeUnlimited),
                icon: const Icon(Icons.all_inclusive_rounded, size: 18),
              ),
            ],
            selected: <bool>{activePage.isInfinite},
            onSelectionChanged: (Set<bool> next) {
              controller.setActivePageInfinite(next.first);
            },
          ),
          if (activePage.isInfinite) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              l10n.pageLayoutUnlimitedHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.mutedText,
              ),
            ),
          ],
          const SizedBox(height: 16),
          if (isAssetPage)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.secondaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                l10n.pageLayoutAssetLocked,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSecondaryContainer,
                ),
              ),
            )
          else ...<Widget>[
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 3,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 0.92,
              children: <Widget>[
                for (final type in _templates)
                  _TemplateCard(
                    type: type,
                    label: l10n.pageBackgroundLabel(type),
                    selected: activePage.background.type == type,
                    isRtl: isRtl,
                    onTap: () => controller.setActivePageLayout(type),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                if (session.document.pages.length > 1)
                  OutlinedButton.icon(
                    onPressed: () {
                      controller.setAllPagesLayout(activePage.background.type);
                    },
                    icon: const Icon(Icons.layers_outlined, size: 18),
                    label: Text(l10n.pageLayoutApplyAll),
                  ),
                TextButton.icon(
                  onPressed: () {
                    controller.setDefaultPageBackground(
                      activePage.background.type,
                    );
                    controller.setDefaultIsInfinite(activePage.isInfinite);
                  },
                  icon: const Icon(Icons.bookmark_border_rounded, size: 18),
                  label: Text(l10n.pageLayoutSaveDefault),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () {
              Navigator.of(context).pop();
              unawaited(controller.insertImagePageViaPicker());
            },
            icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
            label: Text(l10n.actionInsertImagePage),
          ),
        ],
      ),
    );
  }
}

class _TemplateCard extends StatelessWidget {
  const _TemplateCard({
    required this.type,
    required this.label,
    required this.selected,
    required this.isRtl,
    required this.onTap,
  });

  final PageBackgroundType type;
  final String label;
  final bool selected;
  final bool isRtl;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.notedColors;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: selected
              ? theme.colorScheme.primaryContainer.withOpacity(0.45)
              : colors.canvasBackdrop,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? theme.colorScheme.primary : colors.subtleDivider,
            width: selected ? 2.0 : 1.0,
          ),
        ),
        child: Column(
          children: <Widget>[
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _MiniLayoutPreviewPainter(
                    type: type,
                    paperColor:
                        isDark ? colors.paperSurface : colors.lightPaperSurface,
                    guideColor: isDark
                        ? colors.paperGuideLine
                        : colors.lightPaperGuideLine,
                    dividerColor: isDark
                        ? colors.paperBorder
                        : colors.lightPaperBorder,
                    isRtl: isRtl,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniLayoutPreviewPainter extends CustomPainter {
  const _MiniLayoutPreviewPainter({
    required this.type,
    required this.paperColor,
    required this.guideColor,
    required this.dividerColor,
    required this.isRtl,
  });

  final PageBackgroundType type;
  final Color paperColor;
  final Color guideColor;
  final Color dividerColor;
  final bool isRtl;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = paperColor);
    final guide = Paint()
      ..color = guideColor
      ..strokeWidth = 1.0;

    switch (type) {
      case PageBackgroundType.blank:
      case PageBackgroundType.asset:
        break;

      case PageBackgroundType.ruled:
        for (var y = size.height * 0.2; y < size.height * 0.9; y += size.height * 0.14) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), guide);
        }

      case PageBackgroundType.ruledMargin:
        for (var y = size.height * 0.2; y < size.height * 0.9; y += size.height * 0.14) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), guide);
        }
        final mx = isRtl ? size.width * 0.78 : size.width * 0.22;
        canvas.drawLine(
          Offset(mx, 0),
          Offset(mx, size.height),
          Paint()
            ..color = dividerColor
            ..strokeWidth = 1.2,
        );

      case PageBackgroundType.grid:
        for (var x = size.width * 0.2; x < size.width; x += size.width * 0.2) {
          canvas.drawLine(Offset(x, 0), Offset(x, size.height), guide);
        }
        for (var y = size.height * 0.2; y < size.height; y += size.height * 0.2) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), guide);
        }

      case PageBackgroundType.dot:
        final dot = Paint()..color = dividerColor;
        for (var y = size.height * 0.2; y < size.height; y += size.height * 0.2) {
          for (var x = size.width * 0.2; x < size.width; x += size.width * 0.2) {
            canvas.drawCircle(Offset(x, y), 1.1, dot);
          }
        }

      case PageBackgroundType.cornell:
        final div = Paint()
          ..color = dividerColor
          ..strokeWidth = 1.2;
        final headerY = size.height * 0.18;
        final summaryY = size.height * 0.76;
        final cueX = isRtl ? size.width * 0.72 : size.width * 0.28;
        canvas.drawLine(Offset(0, headerY), Offset(size.width, headerY), div);
        canvas.drawLine(Offset(0, summaryY), Offset(size.width, summaryY), div);
        canvas.drawLine(Offset(cueX, headerY), Offset(cueX, summaryY), div);
        final nl = isRtl ? 0.0 : cueX;
        final nr = isRtl ? cueX : size.width;
        for (var y = headerY + size.height * 0.14; y < summaryY; y += size.height * 0.14) {
          canvas.drawLine(Offset(nl, y), Offset(nr, y), guide);
        }
    }

    canvas.drawRect(
      rect,
      Paint()
        ..color = dividerColor.withOpacity(0.6)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
  }

  @override
  bool shouldRepaint(covariant _MiniLayoutPreviewPainter oldDelegate) {
    return oldDelegate.type != type ||
        oldDelegate.paperColor != paperColor ||
        oldDelegate.guideColor != guideColor ||
        oldDelegate.dividerColor != dividerColor ||
        oldDelegate.isRtl != isRtl;
  }
}
