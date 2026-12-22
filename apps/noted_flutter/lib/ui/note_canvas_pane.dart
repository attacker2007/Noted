import 'dart:async';

import 'package:flutter/material.dart';
import 'package:noted_core/noted_core.dart';

import 'package:noted_flutter/l10n/app_localizations.dart';
import 'package:noted_flutter/state/workspace_controller.dart';
import 'package:noted_flutter/stylus/flutter_pointer_stylus_adapter.dart';
import 'package:noted_flutter/theme/noted_theme.dart';
import 'package:noted_flutter/ui/interactive_note_canvas.dart';

/// Main note canvas pane with interactive handwriting controls, undo/redo,
/// pan/zoom navigation, page actions, `.noted` archive save/reopen, tag edit
/// shortcut, and collapsible honest stylus probe.
class NoteCanvasPane extends StatefulWidget {
  const NoteCanvasPane({
    super.key,
    required this.controller,
    required this.stylusAdapter,
    required this.showDrawerButton,
  });

  final WorkspaceController controller;
  final FlutterPointerStylusAdapter stylusAdapter;
  final bool showDrawerButton;

  @override
  State<NoteCanvasPane> createState() => _NoteCanvasPaneState();
}

class _NoteCanvasPaneState extends State<NoteCanvasPane> {
  StylusPointerSample? _lastSample;

  void _onSampleObserved(StylusPointerSample sample) {
    if (!widget.controller.showStylusProbe) {
      _lastSample = sample;
      return;
    }
    if (mounted) {
      setState(() {
        _lastSample = sample;
      });
    }
  }

  Future<void> _editActiveNoteTags(
    BuildContext context,
    NoteDocument note,
    AppLocalizations l10n,
  ) async {
    final fieldController = TextEditingController(text: note.tags.join(', '));
    try {
      final raw = await showDialog<String>(
        context: context,
        builder: (BuildContext dialogContext) {
          return AlertDialog(
            title: Text(l10n.dialogEditTagsTitle),
            content: TextField(
              controller: fieldController,
              autofocus: true,
              decoration: InputDecoration(labelText: l10n.dialogTagsHint),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(l10n.dialogCancel),
              ),
              FilledButton(
                onPressed: () =>
                    Navigator.of(dialogContext).pop(fieldController.text),
                child: Text(l10n.dialogSave),
              ),
            ],
          );
        },
      );
      if (raw != null) {
        await widget.controller.setNoteTags(note.id, raw.split(','));
      }
    } finally {
      fieldController.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.notedColors;
    final theme = Theme.of(context);
    final session = widget.controller.activeSession;
    final activeNote = widget.controller.selectedNote;

    final activeAsset = widget.controller.activePageAssetRef;
    final hasPdfBackground = activeAsset?.mimeType == 'application/pdf';

    return Scaffold(
      backgroundColor: colors.canvasBackdrop,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: widget.showDrawerButton
            ? IconButton(
                tooltip: l10n.openSidebarTooltip,
                icon: const Icon(Icons.menu_rounded),
                onPressed: () => Scaffold.of(context).openDrawer(),
              )
            : null,
        title: Row(
          children: <Widget>[
            Flexible(
              child: Text(
                activeNote?.title ?? l10n.appTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (session != null && session.isDirty) ...<Widget>[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: theme.colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  l10n.unsavedChangesBadge,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSecondaryContainer,
                  ),
                ),
              ),
            ],
          ],
        ),
        actions: <Widget>[
          if (activeNote != null)
            IconButton(
              tooltip: l10n.actionEditTags,
              onPressed: () =>
                  unawaited(_editActiveNoteTags(context, activeNote, l10n)),
              icon: const Icon(Icons.label_outline_rounded),
            ),
          if (session != null) ...<Widget>[
            IconButton(
              tooltip: l10n.saveArchiveButton,
              onPressed: () =>
                  unawaited(widget.controller.saveActiveNoteToArchive()),
              icon: const Icon(Icons.save_outlined),
            ),
            IconButton(
              tooltip: l10n.reopenArchiveButton,
              onPressed: () =>
                  unawaited(widget.controller.reopenActiveNoteFromArchive()),
              icon: const Icon(Icons.folder_open_outlined),
            ),
          ],
          IconButton(
            tooltip: l10n.stylusProbeTitle,
            isSelected: widget.controller.showStylusProbe,
            onPressed: widget.controller.toggleStylusProbe,
            icon: const Icon(Icons.tune_outlined),
            selectedIcon: const Icon(Icons.tune_rounded),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          if (session != null) ...<Widget>[
            _CanvasToolbar(
              controller: widget.controller,
              session: session,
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
                          label: Text('#$tag'),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          if (hasPdfBackground)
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
          if (widget.controller.statusBanner != null)
            _StatusBanner(
              data: widget.controller.statusBanner!,
              l10n: l10n,
              colors: colors,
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
                : _buildCanvasArea(context, session, l10n, colors),
          ),
        ],
      ),
    );
  }

  Widget _buildCanvasArea(
    BuildContext context,
    CanvasEditSession session,
    AppLocalizations l10n,
    NotedColors colors,
  ) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final wide = constraints.maxWidth >= 720;
        final activeAsset = widget.controller.activePageAssetRef;
        final canvasWidget = InteractiveNoteCanvas(
          session: session,
          stylusAdapter: widget.stylusAdapter,
          onSessionChanged: widget.controller.handleActiveSessionChanged,
          onSampleObserved: _onSampleObserved,
          onAddPage: () => unawaited(widget.controller.addPageToActiveNote()),
          onDeletePage: () => unawaited(widget.controller.deleteActivePage()),
          onMovePageEarlier: () =>
              unawaited(widget.controller.moveActivePageEarlier()),
          onMovePageLater: () =>
              unawaited(widget.controller.moveActivePageLater()),
          onStylusAction: (StylusActionEvent event) =>
              widget.controller.handleStylusActionEvent(
                event,
                widget.stylusAdapter.capabilities,
              ),
          backgroundAssetId: activeAsset?.id,
          backgroundAssetMimeType: activeAsset?.mimeType,
          backgroundAssetBytes: widget.controller.activePageAssetBytes,
        );

        if (!widget.controller.showStylusProbe) {
          return canvasWidget;
        }

        final probe = _StylusProbePanel(
          controller: widget.controller,
          capabilities: widget.stylusAdapter.capabilities,
          lastSample: _lastSample,
          l10n: l10n,
          colors: colors,
        );

        if (wide) {
          return Row(
            children: <Widget>[
              Expanded(child: canvasWidget),
              VerticalDivider(width: 1, color: colors.subtleDivider),
              SizedBox(width: 290, child: probe),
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

class _CanvasToolbar extends StatelessWidget {
  const _CanvasToolbar({
    required this.controller,
    required this.session,
    required this.l10n,
    required this.colors,
  });

  final WorkspaceController controller;
  final CanvasEditSession session;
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
    final activeConfig = session.activeToolConfig;

    return Container(
      width: double.infinity,
      color: colors.sidebarBackground,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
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
            const SizedBox(width: 8),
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
            const SizedBox(width: 8),
            Tooltip(
              message: l10n.stylusOnlyDrawTooltip,
              child: FilterChip(
                label: Text(l10n.stylusOnlyDrawLabel),
                selected: session.stylusOnlyDraw,
                onSelected: controller.setStylusOnlyDraw,
                visualDensity: VisualDensity.compact,
              ),
            ),
            if (session.toolMode == CanvasToolMode.pen ||
                session.toolMode == CanvasToolMode.highlighter) ...<Widget>[
              const SizedBox(width: 10),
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
                          color: Color(colorArgb),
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
              const SizedBox(width: 6),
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
              const SizedBox(width: 10),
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
            ] else if (session.toolMode == CanvasToolMode.lasso &&
                session.hasSelection) ...<Widget>[
              const SizedBox(width: 10),
              Text(
                l10n.selectionCountLabel(session.selectedStrokeIds.length),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.selectionAccent,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 8),
              for (final colorArgb in NotedInkPalette.penColors)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 4),
                  child: InkWell(
                    onTap: () => controller.recolorSelection(colorArgb),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: Color(colorArgb),
                        shape: BoxShape.circle,
                        border: Border.all(color: colors.paperBorder),
                      ),
                    ),
                  ),
                ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: l10n.selectionScaleDownTooltip,
                onPressed: () => controller.scaleSelection(0.85),
                icon: const Icon(Icons.zoom_out_map_rounded, size: 18),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: l10n.selectionScaleUpTooltip,
                onPressed: () => controller.scaleSelection(1.15),
                icon: const Icon(Icons.open_in_full_rounded, size: 18),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: l10n.selectionDuplicateTooltip,
                onPressed: controller.duplicateSelection,
                icon: const Icon(Icons.content_copy_outlined, size: 18),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: l10n.selectionDeleteTooltip,
                onPressed: controller.deleteSelection,
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: l10n.selectionClearTooltip,
                onPressed: controller.clearSelection,
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
            ],
            const SizedBox(width: 8),
            SizedBox(
              height: 24,
              child: VerticalDivider(width: 1, color: colors.subtleDivider),
            ),
            const SizedBox(width: 8),
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: Tooltip(
                message: l10n.toolExportPdfTooltip,
                child: OutlinedButton.icon(
                  onPressed: () =>
                      unawaited(controller.exportActiveNoteToPdf()),
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                  label: Text(l10n.toolExportPdf),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: Tooltip(
                message: l10n.toolExportPngTooltip,
                child: OutlinedButton.icon(
                  onPressed: () =>
                      unawaited(controller.exportActivePageToPng()),
                  icon: const Icon(Icons.image_outlined, size: 16),
                  label: Text(l10n.toolExportPng),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                ),
              ),
            ),
          ],
        ),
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
  });

  final StatusBannerData data;
  final AppLocalizations l10n;
  final NotedColors colors;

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
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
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
        ],
      ),
    );
  }
}

class _StylusProbePanel extends StatelessWidget {
  const _StylusProbePanel({
    required this.controller,
    required this.capabilities,
    required this.lastSample,
    required this.l10n,
    required this.colors,
  });

  final WorkspaceController controller;
  final StylusCapabilities capabilities;
  final StylusPointerSample? lastSample;
  final AppLocalizations l10n;
  final NotedColors colors;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: colors.sidebarBackground,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text(
            l10n.stylusProbeTitle,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            l10n.lastSampleSectionTitle,
            style: theme.textTheme.labelMedium?.copyWith(
              color: colors.mutedText,
            ),
          ),
          const SizedBox(height: 6),
          if (lastSample == null)
            Text(
              l10n.noPointerSampleYet,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.mutedText,
              ),
            )
          else ...<Widget>[
            Text(
              '${l10n.sampleDeviceLabel(lastSample!.deviceKind)} · ${lastSample!.phase.name}',
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              l10n.sampleCoordsLabel(lastSample!.x, lastSample!.y),
              style: theme.textTheme.bodySmall,
            ),
            Text(
              l10n.samplePressureLabel(lastSample!.pressure),
              style: theme.textTheme.bodySmall,
            ),
            Text(
              l10n.sampleButtonsLabel(lastSample!.pressedButtons),
              style: theme.textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: 16),
          Divider(height: 1, color: colors.subtleDivider),
          const SizedBox(height: 12),
          Text(
            l10n.capabilitiesSectionTitle,
            style: theme.textTheme.labelMedium?.copyWith(
              color: colors.mutedText,
            ),
          ),
          const SizedBox(height: 8),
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
            l10n.penButtonsSectionTitle,
            style: theme.textTheme.labelMedium?.copyWith(
              color: colors.mutedText,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            l10n.penButtonsFallbackNote,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.mutedText,
            ),
          ),
          const SizedBox(height: 8),
          for (final button in StylusButton.values)
            _PenButtonBindingRow(
              button: button,
              selectedAction:
                  controller.stylusActionConfig.bindings[button] ??
                      StylusAction.none,
              status: capabilities.buttonStatus(button),
              l10n: l10n,
              colors: colors,
              onChanged: (StylusAction action) =>
                  controller.setStylusButtonAction(button, action),
            ),
          const SizedBox(height: 16),
          Divider(height: 1, color: colors.subtleDivider),
          const SizedBox(height: 12),
          Text(
            l10n.limitationsSectionTitle,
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
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.mutedText,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PenButtonBindingRow extends StatelessWidget {
  const _PenButtonBindingRow({
    required this.button,
    required this.selectedAction,
    required this.status,
    required this.l10n,
    required this.colors,
    required this.onChanged,
  });

  final StylusButton button;
  final StylusAction selectedAction;
  final StylusCapabilityStatus status;
  final AppLocalizations l10n;
  final NotedColors colors;
  final ValueChanged<StylusAction> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final statusColor = switch (status) {
      StylusCapabilityStatus.supported => colors.statusSupported,
      StylusCapabilityStatus.unsupported => colors.statusUnsupported,
      StylusCapabilityStatus.unknown => colors.statusUnknown,
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  l10n.stylusButtonLabel(button),
                  style: theme.textTheme.bodySmall,
                ),
              ),
              Text(
                l10n.capabilityStatusLabel(status),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: statusColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          DropdownButton<StylusAction>(
            isExpanded: true,
            isDense: true,
            value: selectedAction,
            onChanged: (StylusAction? next) {
              if (next != null) onChanged(next);
            },
            items: <DropdownMenuItem<StylusAction>>[
              for (final action in StylusAction.values)
                DropdownMenuItem<StylusAction>(
                  value: action,
                  child: Text(
                    l10n.stylusActionLabel(action),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
            ],
          ),
        ],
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
