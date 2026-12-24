import 'dart:async';

import 'package:flutter/material.dart';
import 'package:noted_core/noted_core.dart';

import 'package:noted_flutter/l10n/app_localizations.dart';
import 'package:noted_flutter/state/workspace_controller.dart';
import 'package:noted_flutter/stylus/flutter_pointer_stylus_adapter.dart';
import 'package:noted_flutter/stylus/native_stylus_channel_bridge.dart';
import 'package:noted_flutter/theme/noted_theme.dart';
import 'package:noted_flutter/ui/interactive_note_canvas.dart';
import 'package:noted_flutter/ui/page_layout_sheet.dart';
import 'package:noted_flutter/ui/settings_sheet.dart';
import 'package:noted_flutter/ui/text_prompt_dialog.dart';

/// Main note canvas pane with streamlined top bar (sidebar toggle, Stylus-only
/// quick toggle, Save-As export menu, Tags, Settings), clean drawing toolbar,
/// dismissible status banner, and optional stylus diagnostics panel.
class NoteCanvasPane extends StatefulWidget {
  const NoteCanvasPane({
    super.key,
    required this.controller,
    required this.stylusAdapter,
    required this.isTabletLayout,
    this.stylusBridge,
  });

  final WorkspaceController controller;
  final FlutterPointerStylusAdapter stylusAdapter;
  final NativeStylusChannelBridge? stylusBridge;
  final bool isTabletLayout;

  @override
  State<NoteCanvasPane> createState() => _NoteCanvasPaneState();
}

class _NoteCanvasPaneState extends State<NoteCanvasPane> {
  final GlobalKey _canvasKey = GlobalKey();
  final ValueNotifier<StylusPointerSample?> _lastSampleNotifier =
      ValueNotifier<StylusPointerSample?>(null);
  int _lastSampleUpdateMs = 0;
  bool _nativePdfSupported = true;

  @override
  void dispose() {
    _lastSampleNotifier.dispose();
    super.dispose();
  }

  void _onSampleObserved(StylusPointerSample sample) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final isBoundary = sample.phase == StylusPointerPhase.down ||
        sample.phase == StylusPointerPhase.up ||
        sample.phase == StylusPointerPhase.cancel;
    if (!widget.controller.showStylusProbe) {
      _lastSampleNotifier.value = sample;
      _lastSampleUpdateMs = nowMs;
      return;
    }
    if (isBoundary || nowMs - _lastSampleUpdateMs >= 60) {
      _lastSampleUpdateMs = nowMs;
      _lastSampleNotifier.value = sample;
    }
  }

  Future<void> _editActiveNoteTags(
    BuildContext context,
    NoteDocument note,
    AppLocalizations l10n,
  ) async {
    final raw = await showTextPromptDialog(
      context: context,
      title: l10n.dialogEditTagsTitle,
      label: l10n.dialogTagsHint,
      initialValue: note.tags.join(', '),
      confirmLabel: l10n.dialogSave,
      cancelLabel: l10n.dialogCancel,
    );
    if (raw != null) {
      await widget.controller.setNoteTags(note.id, raw.split(','));
    }
  }

  bool _computeIsDarkPaper(BuildContext context, CanvasEditSession? session) {
    final isAppDark = Theme.of(context).brightness == Brightness.dark;
    if (!isAppDark) return false;
    if (widget.controller.canvasPaperMode == CanvasPaperMode.alwaysWhitePaper) {
      return false;
    }
    final isAssetPage =
        session?.activePage.background.type == PageBackgroundType.asset;
    if (isAssetPage && widget.controller.keepAssetsOnWhitePaper) {
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.notedColors;
    final theme = Theme.of(context);
    final controller = widget.controller;
    final session = controller.activeSession;
    final activeNote = controller.selectedNote;

    final activeAsset = controller.activePageAssetRef;
    final hasPdfBackground = activeAsset?.mimeType == 'application/pdf';
    final isDarkPaper = _computeIsDarkPaper(context, session);
    final showSidebarButton =
        !widget.isTabletLayout || !controller.isSidebarOpen;
    final isCompactBar =
        !widget.isTabletLayout || MediaQuery.sizeOf(context).width < 520;
    final actionPadding =
        isCompactBar ? const EdgeInsets.all(4) : const EdgeInsets.all(8);
    final actionConstraints = isCompactBar
        ? const BoxConstraints(minWidth: 34, minHeight: 34)
        : null;
    final actionDensity =
        isCompactBar ? VisualDensity.compact : VisualDensity.standard;

    return Scaffold(
      backgroundColor: colors.canvasBackdrop,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        titleSpacing: isCompactBar ? 0 : null,
        leadingWidth: isCompactBar ? 42 : null,
        leading: showSidebarButton
            ? IconButton(
                visualDensity: actionDensity,
                padding: actionPadding,
                constraints: actionConstraints,
                tooltip: l10n.openSidebarTooltip,
                icon: const Icon(Icons.menu_rounded),
                onPressed: widget.isTabletLayout
                    ? controller.toggleSidebar
                    : () => Scaffold.of(context).openDrawer(),
              )
            : null,
        title: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                activeNote?.title ?? l10n.appTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (session != null) ...<Widget>[
              const SizedBox(width: 6),
              _SaveStateBadge(
                isSaving: controller.isSaving,
                isDirty: session.isDirty,
                compact: isCompactBar,
                l10n: l10n,
              ),
            ],
          ],
        ),
        actions: <Widget>[
          if (session != null)
            IconButton(
              visualDensity: actionDensity,
              padding: actionPadding,
              constraints: actionConstraints,
              tooltip: l10n.pageLayoutTooltip,
              onPressed: () => unawaited(
                showPageLayoutSheet(
                  context: context,
                  controller: controller,
                ),
              ),
              icon: Icon(
                session.activePage.isInfinite
                    ? Icons.all_inclusive_rounded
                    : Icons.grid_view_outlined,
              ),
            ),
          if (session != null)
            IconButton(
              visualDensity: actionDensity,
              padding: actionPadding,
              constraints: actionConstraints,
              tooltip: l10n.stylusOnlyDrawTooltip,
              isSelected: session.stylusOnlyDraw,
              onPressed: () =>
                  controller.setStylusOnlyDraw(!session.stylusOnlyDraw),
              icon: const Icon(Icons.draw_outlined),
              selectedIcon: Icon(
                Icons.draw_rounded,
                color: theme.colorScheme.primary,
              ),
            ),
          if (activeNote != null)
            IconButton(
              visualDensity: actionDensity,
              padding: actionPadding,
              constraints: actionConstraints,
              tooltip: l10n.actionEditTags,
              onPressed: () =>
                  unawaited(_editActiveNoteTags(context, activeNote, l10n)),
              icon: const Icon(Icons.label_outline_rounded),
            ),
          if (session != null)
            PopupMenuButton<_ExportAction>(
              tooltip: l10n.exportMenuTooltip,
              padding: actionPadding,
              constraints: actionConstraints,
              icon: const Icon(Icons.ios_share_rounded),
              onSelected: (_ExportAction action) {
                switch (action) {
                  case _ExportAction.pdf:
                    unawaited(controller.exportActiveNoteToPdf());
                  case _ExportAction.png:
                    unawaited(controller.exportActivePageToPng());
                  case _ExportAction.noted:
                    unawaited(controller.exportActiveNoteToArchive());
                  case _ExportAction.saveLocal:
                    unawaited(controller.saveActiveNoteToArchive());
                  case _ExportAction.reopenLocal:
                    unawaited(controller.reopenActiveNoteFromArchive());
                }
              },
              itemBuilder: (BuildContext _) => <PopupMenuEntry<_ExportAction>>[
                PopupMenuItem<_ExportAction>(
                  value: _ExportAction.pdf,
                  child: Text(l10n.toolExportPdf),
                ),
                PopupMenuItem<_ExportAction>(
                  value: _ExportAction.png,
                  child: Text(l10n.toolExportPng),
                ),
                PopupMenuItem<_ExportAction>(
                  value: _ExportAction.noted,
                  child: Text(l10n.exportBackupNoted),
                ),
                const PopupMenuDivider(),
                PopupMenuItem<_ExportAction>(
                  value: _ExportAction.saveLocal,
                  child: Text(l10n.saveArchiveButton),
                ),
                PopupMenuItem<_ExportAction>(
                  value: _ExportAction.reopenLocal,
                  child: Text(l10n.reopenArchiveButton),
                ),
              ],
            ),
          IconButton(
            visualDensity: actionDensity,
            padding: actionPadding,
            constraints: actionConstraints,
            tooltip: l10n.settingsTooltip,
            onPressed: () => unawaited(
              showNotedSettingsSheet(
                context: context,
                controller: controller,
                capabilities: widget.stylusAdapter.capabilities,
                capabilitiesListenable:
                    widget.stylusAdapter.capabilitiesNotifier,
              ),
            ),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          if (session != null) ...<Widget>[
            _CanvasToolbar(
              controller: controller,
              session: session,
              isDarkPaper: isDarkPaper,
              l10n: l10n,
              colors: colors,
            ),
            Divider(height: 1, color: colors.subtleDivider),
          ],
          if (activeNote != null && activeNote.tags.isNotEmpty)
            Container(
              width: double.infinity,
              color: colors.sidebarBackground,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: <Widget>[
                    for (final tag in activeNote.tags)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 6),
                        child: Chip(
                          label: Text(
                            '#$tag',
                            textDirection: TextDirection.ltr,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          if (hasPdfBackground && !_nativePdfSupported)
            Container(
              width: double.infinity,
              color: theme.colorScheme.secondaryContainer,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.info_outline_rounded,
                    color: theme.colorScheme.onSecondaryContainer,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.pdfBackgroundNotice,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSecondaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (controller.statusBanner != null)
            _StatusBanner(
              data: controller.statusBanner!,
              l10n: l10n,
              colors: colors,
              onDismiss: controller.dismissStatusBanner,
            ),
          Expanded(
            child: session == null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        l10n.noNoteSelected,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: colors.mutedText,
                        ),
                      ),
                    ),
                  )
                : _buildCanvasArea(
                    context,
                    session,
                    isDarkPaper,
                    l10n,
                    colors,
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildCanvasArea(
    BuildContext context,
    CanvasEditSession session,
    bool isDarkPaper,
    AppLocalizations l10n,
    NotedColors colors,
  ) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final wide = constraints.maxWidth >= 720;
        final activeAsset = widget.controller.activePageAssetRef;
        final canvasWidget = InteractiveNoteCanvas(
          key: _canvasKey,
          session: session,
          stylusAdapter: widget.stylusAdapter,
          stylusBridge: widget.stylusBridge,
          isDarkPaper: isDarkPaper,
          longPressWheelEnabled: widget.controller.longPressWheelEnabled,
          onSessionChanged: widget.controller.handleActiveSessionChanged,
          onSampleObserved: _onSampleObserved,
          onAddPage: () => widget.controller.addPageToActiveNote(),
          onDeletePage: () => unawaited(widget.controller.deleteActivePage()),
          onMovePageEarlier: () =>
              unawaited(widget.controller.moveActivePageEarlier()),
          onMovePageLater: () =>
              unawaited(widget.controller.moveActivePageLater()),
          onImportFile: () =>
              unawaited(widget.controller.importFileViaPicker()),
          onInsertImagePage: () =>
              unawaited(widget.controller.insertImagePageViaPicker()),
          onSelectColor: widget.controller.setActiveColor,
          onSelectTool: widget.controller.setToolMode,
          onRecolorSelection: widget.controller.recolorSelection,
          onScaleSelection: widget.controller.scaleSelection,
          onDuplicateSelection: widget.controller.duplicateSelection,
          onDeleteSelection: widget.controller.deleteSelection,
          onClearSelection: widget.controller.clearSelection,
          onStylusAction: (StylusActionEvent event) =>
              widget.controller.handleStylusActionEvent(
                event,
                widget.stylusAdapter.capabilities,
              ),
          backgroundAssetId: activeAsset?.id,
          backgroundAssetMimeType: activeAsset?.mimeType,
          backgroundAssetBytes: widget.controller.activePageAssetBytes,
          backgroundAssetPageIndex: session.activePage.background.assetPageIndex,
          quickPickerRequestId: widget.controller.quickPickerRequestId,
          onPdfRenderAvailabilityChanged: (bool supported) {
            if (mounted && _nativePdfSupported != supported) {
              setState(() {
                _nativePdfSupported = supported;
              });
            }
          },
        );

        if (!widget.controller.showStylusProbe) {
          return canvasWidget;
        }

        final probe = _StylusProbePanel(
          capabilitiesListenable: widget.stylusAdapter.capabilitiesNotifier,
          lastSampleListenable: _lastSampleNotifier,
          lastButtonDebugListenable: widget.stylusAdapter.lastButtonEventDebug,
          onClose: widget.controller.toggleStylusProbe,
          l10n: l10n,
          colors: colors,
        );

        if (wide) {
          return Row(
            children: <Widget>[
              Expanded(child: canvasWidget),
              VerticalDivider(width: 1, color: colors.subtleDivider),
              SizedBox(width: 280, child: probe),
            ],
          );
        }

        return Column(
          children: <Widget>[
            Expanded(flex: 3, child: canvasWidget),
            Divider(height: 1, color: colors.subtleDivider),
            Expanded(flex: 2, child: probe),
          ],
        );
      },
    );
  }
}

enum _ExportAction { pdf, png, noted, saveLocal, reopenLocal }

class _SaveStateBadge extends StatelessWidget {
  const _SaveStateBadge({
    required this.isSaving,
    required this.isDirty,
    required this.l10n,
    this.compact = false,
  });

  final bool isSaving;
  final bool isDirty;
  final bool compact;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.notedColors;

    final String text;
    final Color bg;
    final Color fg;

    if (isSaving) {
      text = l10n.savingBadge;
      bg = theme.colorScheme.secondaryContainer;
      fg = theme.colorScheme.onSecondaryContainer;
    } else if (isDirty) {
      text = l10n.unsavedChangesBadge;
      bg = theme.colorScheme.tertiaryContainer;
      fg = theme.colorScheme.onTertiaryContainer;
    } else {
      text = l10n.savedBadge;
      bg = colors.statusSuccessSurface;
      fg = colors.statusSuccessForeground;
    }

    if (compact) {
      return Tooltip(
        message: text,
        child: Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: fg,
            shape: BoxShape.circle,
            border: Border.all(color: bg, width: 2),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: theme.textTheme.labelSmall?.copyWith(color: fg),
      ),
    );
  }
}

class _CanvasToolbar extends StatelessWidget {
  const _CanvasToolbar({
    required this.controller,
    required this.session,
    required this.isDarkPaper,
    required this.l10n,
    required this.colors,
  });

  final WorkspaceController controller;
  final CanvasEditSession session;
  final bool isDarkPaper;
  final AppLocalizations l10n;
  final NotedColors colors;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isHighlighter = session.toolMode == CanvasToolMode.highlighter;
    final palette = isHighlighter
        ? NotedInkPalette.highlighterColors
        : NotedInkPalette.penColors;
    final widths = isHighlighter
        ? NotedInkPalette.highlighterWidthsPt
        : NotedInkPalette.penWidthsPt;
    final toolKind =
        isHighlighter ? StrokeToolKind.highlighter : StrokeToolKind.pen;
    final activeConfig = session.activeToolConfig;

    return Container(
      width: double.infinity,
      color: colors.sidebarBackground,
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Stack(
        children: <Widget>[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsetsDirectional.fromSTEB(10, 0, 24, 0),
            child: Row(
          children: <Widget>[
            _ModeButton(
              icon: Icons.edit_outlined,
              label: l10n.toolPen,
              selected: session.toolMode == CanvasToolMode.pen,
              onPressed: () => controller.setToolMode(CanvasToolMode.pen),
            ),
            const SizedBox(width: 6),
            _ModeButton(
              icon: Icons.highlight_outlined,
              label: l10n.toolHighlighter,
              selected: session.toolMode == CanvasToolMode.highlighter,
              onPressed: () =>
                  controller.setToolMode(CanvasToolMode.highlighter),
            ),
            const SizedBox(width: 6),
            _ModeButton(
              icon: Icons.auto_fix_normal_outlined,
              label: l10n.toolEraser,
              selected: session.toolMode == CanvasToolMode.eraser,
              onPressed: () => controller.setToolMode(CanvasToolMode.eraser),
            ),
            const SizedBox(width: 6),
            _ModeButton(
              icon: Icons.select_all_outlined,
              label: l10n.toolLasso,
              selected: session.toolMode == CanvasToolMode.lasso,
              onPressed: () => controller.setToolMode(CanvasToolMode.lasso),
            ),
            const SizedBox(width: 6),
            _ModeButton(
              icon: Icons.pan_tool_outlined,
              label: l10n.toolNavigate,
              selected: session.toolMode == CanvasToolMode.navigate,
              onPressed: () => controller.setToolMode(CanvasToolMode.navigate),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 24,
              child: VerticalDivider(width: 1, color: colors.subtleDivider),
            ),
            const SizedBox(width: 6),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: l10n.toolUndo,
              onPressed: session.canUndo ? controller.undo : null,
              icon: const Icon(Icons.undo_rounded, size: 20),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: l10n.toolRedo,
              onPressed: session.canRedo ? controller.redo : null,
              icon: const Icon(Icons.redo_rounded, size: 20),
            ),
            if (session.toolMode == CanvasToolMode.pen ||
                session.toolMode == CanvasToolMode.highlighter) ...<Widget>[
              const SizedBox(width: 8),
              for (final colorArgb in palette)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: Tooltip(
                    message: l10n.colorSwatchTooltip,
                    child: InkWell(
                      onTap: () => controller.setActiveColor(colorArgb),
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: Color(
                            adaptInkColorForDisplay(
                              colorArgb,
                              isDarkPaper: isDarkPaper,
                              toolKind: toolKind,
                            ),
                          ),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: activeConfig.colorArgb == colorArgb
                                ? theme.colorScheme.primary
                                : colors.paperBorder,
                            width: activeConfig.colorArgb == colorArgb ? 2.5 : 1,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(width: 4),
              for (final w in widths)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ChoiceChip(
                    label: Text(l10n.widthLabel(w)),
                    selected: (activeConfig.baseWidthPt - w).abs() < 0.05,
                    onSelected: (_) => controller.setActiveWidthPt(w),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
            ] else if (session.toolMode == CanvasToolMode.eraser) ...<Widget>[
              const SizedBox(width: 8),
              ChoiceChip(
                label: Text(l10n.eraserWholeStroke),
                selected: session.eraserMode == EraserMode.wholeStroke,
                onSelected: (_) =>
                    controller.setEraserMode(EraserMode.wholeStroke),
                visualDensity: VisualDensity.compact,
              ),
              const SizedBox(width: 6),
              ChoiceChip(
                label: Text(l10n.eraserPartial),
                selected: session.eraserMode == EraserMode.partial,
                onSelected: (_) => controller.setEraserMode(EraserMode.partial),
                visualDensity: VisualDensity.compact,
              ),
              const SizedBox(width: 8),
              for (final r in const <double>[8.0, 14.0, 24.0])
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ChoiceChip(
                    label: Text(l10n.eraserRadiusLabel(r)),
                    selected: (session.eraserRadiusPt - r).abs() < 0.5,
                    onSelected: (_) => controller.setEraserRadiusPt(r),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
            ],
          ],
        ),
      ),
          PositionedDirectional(
            top: 0,
            bottom: 0,
            end: 0,
            width: 24,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: AlignmentDirectional.centerStart,
                    end: AlignmentDirectional.centerEnd,
                    colors: <Color>[
                      colors.sidebarBackground.withOpacity(0.0),
                      colors.sidebarBackground,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeButton extends StatelessWidget {
  const _ModeButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    if (selected) {
      return FilledButton.tonalIcon(
        onPressed: onPressed,
        icon: Icon(icon, size: 16),
        label: Text(label),
        style: FilledButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 10),
        ),
      );
    }
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 16),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 10),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    required this.data,
    required this.l10n,
    required this.colors,
    required this.onDismiss,
  });

  final StatusBannerData data;
  final AppLocalizations l10n;
  final NotedColors colors;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isError = data.kind == StatusBannerKind.error ||
        data.kind == StatusBannerKind.notFound;
    final bg = isError
        ? theme.colorScheme.errorContainer
        : colors.statusSuccessSurface;
    final fg = isError
        ? theme.colorScheme.onErrorContainer
        : colors.statusSuccessForeground;

    final text = switch (data.kind) {
      StatusBannerKind.saved => l10n.savedArchiveSummary(
          data.formatVersion ?? '',
          data.pageCount ?? 0,
          data.strokeCount ?? 0,
        ),
      StatusBannerKind.reopened => l10n.reopenedArchiveSummary(
          data.formatVersion ?? '',
          data.pageCount ?? 0,
          data.strokeCount ?? 0,
        ),
      StatusBannerKind.exported => l10n.exportedFileSummary(
          data.formatLabel ?? '',
          data.byteLength ?? 0,
          data.filePath ?? '',
        ),
      StatusBannerKind.imported => l10n.importedFileSummary(
          data.title ?? '',
          data.pageCount ?? 0,
        ),
      StatusBannerKind.insertedImagePage => l10n.insertedImagePageSummary(
          data.title ?? '',
        ),
      StatusBannerKind.trashed => l10n.statusMovedToTrash,
      StatusBannerKind.restored => l10n.statusRestoredFromTrash,
      StatusBannerKind.deletedPermanently => l10n.statusDeletedPermanently,
      StatusBannerKind.notFound => l10n.noSavedArchiveYet,
      StatusBannerKind.error =>
        '${l10n.archiveActionFailedPrefix} ${data.errorMessage ?? ''}',
    };

    return Container(
      width: double.infinity,
      color: bg,
      padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 4, 6),
      child: Row(
        children: <Widget>[
          Icon(
            isError
                ? Icons.error_outline_rounded
                : Icons.check_circle_outline_rounded,
            color: fg,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(color: fg),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: l10n.dismissTooltip,
            onPressed: onDismiss,
            icon: Icon(Icons.close_rounded, size: 16, color: fg),
          ),
        ],
      ),
    );
  }
}

class _StylusProbePanel extends StatelessWidget {
  const _StylusProbePanel({
    required this.capabilitiesListenable,
    required this.lastSampleListenable,
    required this.lastButtonDebugListenable,
    required this.onClose,
    required this.l10n,
    required this.colors,
  });

  final ValueNotifier<StylusCapabilities> capabilitiesListenable;
  final ValueNotifier<StylusPointerSample?> lastSampleListenable;
  final ValueNotifier<String?> lastButtonDebugListenable;
  final VoidCallback onClose;
  final AppLocalizations l10n;
  final NotedColors colors;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final startAlign = isRtl ? TextAlign.right : TextAlign.left;
    return Material(
      color: colors.sidebarBackground,
      child: DefaultTextStyle.merge(
        textAlign: startAlign,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  l10n.stylusProbeTitle,
                  textAlign: startAlign,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: l10n.closeProbeTooltip,
                onPressed: onClose,
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            l10n.lastSampleSectionTitle,
            textAlign: startAlign,
            style: theme.textTheme.labelMedium?.copyWith(
              color: colors.mutedText,
            ),
          ),
          const SizedBox(height: 6),
          ValueListenableBuilder<StylusPointerSample?>(
            valueListenable: lastSampleListenable,
            builder: (BuildContext _, StylusPointerSample? lastSample, __) {
              if (lastSample == null) {
                return Text(
                  l10n.noPointerSampleYet,
                  textAlign: startAlign,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.mutedText,
                  ),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    '${l10n.sampleDeviceLabel(lastSample.deviceKind)} · ${lastSample.phase.name}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    l10n.sampleCoordsLabel(lastSample.x, lastSample.y),
                    style: theme.textTheme.bodySmall,
                  ),
                  Text(
                    l10n.samplePressureLabel(lastSample.pressure),
                    style: theme.textTheme.bodySmall,
                  ),
                  Text(
                    l10n.sampleTiltLabel(lastSample.tiltRad),
                    style: theme.textTheme.bodySmall,
                  ),
                  Text(
                    l10n.sampleOrientationLabel(lastSample.orientationRad),
                    style: theme.textTheme.bodySmall,
                  ),
                  Text(
                    l10n.sampleButtonsLabel(lastSample.pressedButtons),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 6),
          ValueListenableBuilder<String?>(
            valueListenable: lastButtonDebugListenable,
            builder: (BuildContext _, String? debugText, __) {
              return Text(
                '${l10n.lastButtonEventLabel} ${debugText ?? l10n.noButtonEventYet}',
                textAlign: startAlign,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: debugText != null
                      ? colors.statusSupported
                      : colors.mutedText,
                ),
              );
            },
          ),
          const SizedBox(height: 16),
          Divider(height: 1, color: colors.subtleDivider),
          const SizedBox(height: 12),
          Text(
            l10n.capabilitiesSectionTitle,
            textAlign: startAlign,
            style: theme.textTheme.labelMedium?.copyWith(
              color: colors.mutedText,
            ),
          ),
          const SizedBox(height: 8),
          ValueListenableBuilder<StylusCapabilities>(
            valueListenable: capabilitiesListenable,
            builder: (BuildContext _, StylusCapabilities capabilities, __) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _CapabilityRow(
                    label: l10n.capStylusDistinction,
                    status: capabilities.stylusDistinction,
                    l10n: l10n,
                    colors: colors,
                  ),
                  _CapabilityRow(
                    label: l10n.capHover,
                    status: capabilities.hover,
                    l10n: l10n,
                    colors: colors,
                  ),
                  _CapabilityRow(
                    label: l10n.capPressure,
                    status: capabilities.pressure,
                    l10n: l10n,
                    colors: colors,
                  ),
                  _CapabilityRow(
                    label: l10n.capTilt,
                    status: capabilities.tilt,
                    l10n: l10n,
                    colors: colors,
                  ),
                  _CapabilityRow(
                    label: l10n.capPalmRejection,
                    status: capabilities.hardwarePalmRejection,
                    l10n: l10n,
                    colors: colors,
                  ),
                  _CapabilityRow(
                    label: l10n.capPrimaryButton,
                    status: capabilities.primaryButton,
                    l10n: l10n,
                    colors: colors,
                  ),
                  _CapabilityRow(
                    label: l10n.capSecondaryButton,
                    status: capabilities.secondaryButton,
                    l10n: l10n,
                    colors: colors,
                  ),
                  _CapabilityRow(
                    label: l10n.capPencilGestures,
                    status: capabilities.pencilDoubleTap,
                    l10n: l10n,
                    colors: colors,
                  ),
                  _CapabilityRow(
                    label: l10n.capPredictedPoints,
                    status: capabilities.predictedPoints,
                    l10n: l10n,
                    colors: colors,
                  ),
                  const SizedBox(height: 16),
                  Divider(height: 1, color: colors.subtleDivider),
                  const SizedBox(height: 12),
                  Text(
                    l10n.limitationsSectionTitle,
                    textAlign: startAlign,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.mutedText,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final limitation in capabilities.limitations)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        '• ${l10n.limitationLabel(limitation)}',
                        textAlign: startAlign,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.mutedText,
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          ],
        ),
      ),
    );
  }
}

class _CapabilityRow extends StatelessWidget {
  const _CapabilityRow({
    required this.label,
    required this.status,
    required this.l10n,
    required this.colors,
  });

  final String label;
  final StylusCapabilityStatus status;
  final AppLocalizations l10n;
  final NotedColors colors;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final statusColor = switch (status) {
      StylusCapabilityStatus.supported => colors.statusSupported,
      StylusCapabilityStatus.unsupported => colors.statusUnsupported,
      StylusCapabilityStatus.unknown => colors.statusUnknown,
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Text(label, style: theme.textTheme.bodySmall),
          ),
          const SizedBox(width: 8),
          Text(
            l10n.capabilityStatusLabel(status),
            style: theme.textTheme.labelSmall?.copyWith(
              color: statusColor,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
