import 'dart:async';

import 'package:flutter/material.dart';
import 'package:noted_core/noted_core.dart';

import 'package:noted_flutter/l10n/app_localizations.dart';
import 'package:noted_flutter/state/workspace_controller.dart';
import 'package:noted_flutter/theme/noted_theme.dart';

/// Persistent tablet sidebar / phone drawer with local search, tag filters,
/// notebook & note organization menus, and Trash/Restore view.
class NotebookSidebar extends StatefulWidget {
  const NotebookSidebar({
    super.key,
    required this.controller,
    this.onNoteSelected,
  });

  final WorkspaceController controller;
  final VoidCallback? onNoteSelected;

  @override
  State<NotebookSidebar> createState() => _NotebookSidebarState();
}

class _NotebookSidebarState extends State<NotebookSidebar> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController =
        TextEditingController(text: widget.controller.searchQuery);
  }

  @override
  void didUpdateWidget(covariant NotebookSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_searchController.text != widget.controller.searchQuery) {
      _searchController.text = widget.controller.searchQuery;
      _searchController.selection = TextSelection.collapsed(
        offset: _searchController.text.length,
      );
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.notedColors;
    final theme = Theme.of(context);
    final controller = widget.controller;

    return Material(
      color: colors.sidebarBackground,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 8, 8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          l10n.appTitle,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          l10n.milestoneBadge,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.mutedText,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: l10n.actionImportFile,
                    onPressed: controller.selectedNotebook == null
                        ? null
                        : () => unawaited(
                              _promptImportFile(context, l10n, controller),
                            ),
                    icon: const Icon(Icons.file_upload_outlined),
                  ),
                  IconButton(
                    tooltip: l10n.toggleThemeTooltip,
                    onPressed: controller.cycleThemeMode,
                    icon: Icon(_themeIcon(controller.themeMode)),
                  ),
                  IconButton(
                    tooltip: l10n.toggleLocaleTooltip,
                    onPressed: controller.toggleLocale,
                    icon: const Icon(Icons.translate_rounded),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: colors.subtleDivider),
            Expanded(
              child: _buildContent(context, l10n, colors, theme),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    AppLocalizations l10n,
    NotedColors colors,
    ThemeData theme,
  ) {
    final controller = widget.controller;

    switch (controller.viewState) {
      case WorkspaceViewState.loading:
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const CircularProgressIndicator(),
                const SizedBox(height: 12),
                Text(
                  l10n.loadingWorkspace,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.mutedText,
                  ),
                ),
              ],
            ),
          ),
        );

      case WorkspaceViewState.error:
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  Icons.error_outline_rounded,
                  color: theme.colorScheme.error,
                  size: 32,
                ),
                const SizedBox(height: 12),
                Text(
                  l10n.errorWorkspace,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 12),
                FilledButton.tonal(
                  onPressed: () => unawaited(controller.loadWorkspace()),
                  child: Text(l10n.retryAction),
                ),
              ],
            ),
          ),
        );

      case WorkspaceViewState.ready:
        final notebooks = controller.notebooks;
        final tags = controller.availableTags;
        final notes = controller.visibleNotes;
        final trashed = controller.trashedNotes;

        return Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: TextField(
                controller: _searchController,
                onChanged: controller.setSearchQuery,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: l10n.searchPlaceholder,
                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                  suffixIcon: controller.searchQuery.isNotEmpty
                      ? IconButton(
                          tooltip: l10n.clearSearchTooltip,
                          icon: const Icon(Icons.close_rounded, size: 16),
                          onPressed: () {
                            _searchController.clear();
                            controller.setSearchQuery('');
                          },
                        )
                      : null,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                ),
              ),
            ),
            if (tags.isNotEmpty)
              SizedBox(
                height: 36,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: ChoiceChip(
                        label: Text(l10n.allTagsFilter),
                        selected: controller.selectedTagFilter == null,
                        onSelected: (_) =>
                            controller.setSelectedTagFilter(null),
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                    for (final tag in tags)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 6),
                        child: ChoiceChip(
                          label: Text('#$tag'),
                          selected: controller.selectedTagFilter == tag,
                          onSelected: (bool selected) => controller
                              .setSelectedTagFilter(selected ? tag : null),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 6),
                children: <Widget>[
                  _SectionHeader(
                    title: l10n.notebooksHeader,
                    tooltip: l10n.newNotebookTooltip,
                    onAdd: () => unawaited(
                      controller.createEmptyNotebook(
                        l10n.newNotebookTitle(
                          controller.nextUntitledNotebookNumber(),
                        ),
                      ),
                    ),
                  ),
                  if (notebooks.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: Text(
                        l10n.emptyNotebooks,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.mutedText,
                        ),
                      ),
                    )
                  else
                    for (var i = 0; i < notebooks.length; i++)
                      _buildNotebookTile(
                        context,
                        notebooks[i],
                        i,
                        notebooks.length,
                        l10n,
                        theme,
                      ),
                  const SizedBox(height: 4),
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.delete_outline_rounded, size: 20),
                    title: Text(l10n.trashLabel),
                    trailing: trashed.isNotEmpty
                        ? Text(
                            '${trashed.length}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.mutedText,
                            ),
                          )
                        : null,
                    selected: controller.showTrashView,
                    selectedTileColor: theme.colorScheme.secondaryContainer,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                    onTap: () =>
                        controller.setShowTrashView(!controller.showTrashView),
                  ),
                  const SizedBox(height: 8),
                  Divider(height: 1, color: colors.subtleDivider),
                  const SizedBox(height: 6),
                  if (controller.showTrashView)
                    _buildTrashSection(context, trashed, l10n, colors, theme)
                  else
                    _buildNotesSection(context, notes, l10n, colors, theme),
                ],
              ),
            ),
          ],
        );
    }
  }

  Widget _buildNotebookTile(
    BuildContext context,
    Notebook notebook,
    int index,
    int totalCount,
    AppLocalizations l10n,
    ThemeData theme,
  ) {
    final controller = widget.controller;
    final selected = !controller.showTrashView &&
        !controller.isFiltering &&
        notebook.id == controller.selectedNotebookId;

    return ListTile(
      dense: true,
      leading: const Icon(Icons.folder_outlined, size: 20),
      title: Text(
        notebook.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      selected: selected,
      selectedTileColor: theme.colorScheme.secondaryContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
      ),
      contentPadding: const EdgeInsetsDirectional.fromSTEB(12, 0, 4, 0),
      onTap: () => controller.selectNotebook(notebook.id),
      trailing: PopupMenuButton<_NotebookMenuAction>(
        tooltip: l10n.actionMoreTooltip,
        icon: const Icon(Icons.more_vert_rounded, size: 18),
        onSelected: (_NotebookMenuAction action) =>
            _handleNotebookAction(context, action, notebook, l10n),
        itemBuilder: (BuildContext _) => <PopupMenuEntry<_NotebookMenuAction>>[
          PopupMenuItem<_NotebookMenuAction>(
            value: _NotebookMenuAction.rename,
            child: Text(l10n.actionRename),
          ),
          if (index > 0)
            PopupMenuItem<_NotebookMenuAction>(
              value: _NotebookMenuAction.moveUp,
              child: Text(l10n.actionMoveUp),
            ),
          if (index < totalCount - 1)
            PopupMenuItem<_NotebookMenuAction>(
              value: _NotebookMenuAction.moveDown,
              child: Text(l10n.actionMoveDown),
            ),
          PopupMenuItem<_NotebookMenuAction>(
            value: _NotebookMenuAction.delete,
            child: Text(l10n.actionDelete),
          ),
        ],
      ),
    );
  }

  Widget _buildNotesSection(
    BuildContext context,
    List<NoteDocument> notes,
    AppLocalizations l10n,
    NotedColors colors,
    ThemeData theme,
  ) {
    final controller = widget.controller;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _SectionHeader(
          title: l10n.notesHeader,
          tooltip: l10n.newNoteTooltip,
          onAdd: controller.selectedNotebook == null
              ? null
              : () {
                  unawaited(
                    controller.createEmptyNote(
                      l10n.newNoteTitle(controller.nextUntitledNoteNumber()),
                    ),
                  );
                  widget.onNoteSelected?.call();
                },
        ),
        if (notes.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text(
              controller.isFiltering
                  ? l10n.noSearchMatches
                  : l10n.emptyNotesInNotebook,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.mutedText,
              ),
            ),
          )
        else
          for (var i = 0; i < notes.length; i++)
            _buildNoteTile(context, notes[i], i, notes.length, l10n, colors, theme),
      ],
    );
  }

  Widget _buildNoteTile(
    BuildContext context,
    NoteDocument note,
    int index,
    int totalCount,
    AppLocalizations l10n,
    NotedColors colors,
    ThemeData theme,
  ) {
    final controller = widget.controller;
    final canReorder = !controller.isFiltering;

    return ListTile(
      leading: const Icon(Icons.description_outlined, size: 20),
      title: Text(
        note.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            l10n.pageAndStrokeMeta(note.pages.length, note.totalStrokeCount),
            style: theme.textTheme.bodySmall?.copyWith(color: colors.mutedText),
          ),
          if (note.tags.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                note.tags.map((t) => '#$t').join(' '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
        ],
      ),
      selected: note.id == controller.selectedNoteId,
      selectedTileColor: theme.colorScheme.primaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      contentPadding: const EdgeInsetsDirectional.fromSTEB(12, 2, 4, 2),
      onTap: () {
        controller.selectNote(note.id);
        widget.onNoteSelected?.call();
      },
      trailing: PopupMenuButton<_NoteMenuAction>(
        tooltip: l10n.actionMoreTooltip,
        icon: const Icon(Icons.more_vert_rounded, size: 18),
        onSelected: (_NoteMenuAction action) =>
            _handleNoteAction(context, action, note, l10n),
        itemBuilder: (BuildContext _) => <PopupMenuEntry<_NoteMenuAction>>[
          PopupMenuItem<_NoteMenuAction>(
            value: _NoteMenuAction.rename,
            child: Text(l10n.actionRename),
          ),
          PopupMenuItem<_NoteMenuAction>(
            value: _NoteMenuAction.editTags,
            child: Text(l10n.actionEditTags),
          ),
          if (canReorder && index > 0)
            PopupMenuItem<_NoteMenuAction>(
              value: _NoteMenuAction.moveUp,
              child: Text(l10n.actionMoveUp),
            ),
          if (canReorder && index < totalCount - 1)
            PopupMenuItem<_NoteMenuAction>(
              value: _NoteMenuAction.moveDown,
              child: Text(l10n.actionMoveDown),
            ),
          if (controller.notebooks.length > 1)
            PopupMenuItem<_NoteMenuAction>(
              value: _NoteMenuAction.moveToNotebook,
              child: Text(l10n.actionMoveToNotebook),
            ),
          PopupMenuItem<_NoteMenuAction>(
            value: _NoteMenuAction.trash,
            child: Text(l10n.actionMoveToTrash),
          ),
        ],
      ),
    );
  }

  Widget _buildTrashSection(
    BuildContext context,
    List<TrashedNoteEntry> trashed,
    AppLocalizations l10n,
    NotedColors colors,
    ThemeData theme,
  ) {
    final controller = widget.controller;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 8, 4),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  l10n.trashLabel,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.mutedText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (trashed.isNotEmpty)
                TextButton(
                  onPressed: () =>
                      _confirmEmptyTrash(context, l10n, controller),
                  child: Text(l10n.emptyTrashAction),
                ),
            ],
          ),
        ),
        if (trashed.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text(
              l10n.trashEmpty,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.mutedText,
              ),
            ),
          )
        else
          for (final entry in trashed)
            ListTile(
              dense: true,
              leading: const Icon(Icons.delete_outline_rounded, size: 18),
              title: Text(
                entry.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                l10n.pageAndStrokeMeta(entry.pageCount, entry.strokeCount),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.mutedText,
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  IconButton(
                    tooltip: l10n.actionRestore,
                    icon: const Icon(Icons.restore_from_trash_rounded, size: 18),
                    onPressed: () => unawaited(
                      controller.restoreNoteFromTrash(
                        entry.noteId,
                        restoredNotebookTitle:
                            l10n.restoredNotebookDefaultName,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: l10n.actionDeletePermanently,
                    icon: const Icon(Icons.delete_forever_outlined, size: 18),
                    onPressed: () => _confirmPermanentDelete(
                      context,
                      entry.noteId,
                      l10n,
                      controller,
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }

  Future<void> _promptImportFile(
    BuildContext context,
    AppLocalizations l10n,
    WorkspaceController controller,
  ) async {
    final fieldController = TextEditingController();
    try {
      final path = await showDialog<String>(
        context: context,
        builder: (BuildContext dialogContext) {
          return AlertDialog(
            title: Text(l10n.dialogImportFileTitle),
            content: TextField(
              controller: fieldController,
              autofocus: true,
              decoration: InputDecoration(labelText: l10n.dialogImportFileHint),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(l10n.dialogCancel),
              ),
              FilledButton(
                onPressed: () =>
                    Navigator.of(dialogContext).pop(fieldController.text),
                child: Text(l10n.dialogImportButton),
              ),
            ],
          );
        },
      );
      if (path != null && path.trim().isNotEmpty) {
        await controller.importFileFromPath(path);
        widget.onNoteSelected?.call();
      }
    } finally {
      fieldController.dispose();
    }
  }

  Future<void> _handleNotebookAction(
    BuildContext context,
    _NotebookMenuAction action,
    Notebook notebook,
    AppLocalizations l10n,
  ) async {
    final controller = widget.controller;
    switch (action) {
      case _NotebookMenuAction.rename:
        final nextTitle = await _showTextDialog(
          context: context,
          title: l10n.dialogRenameNotebookTitle,
          label: l10n.dialogTitleLabel,
          initialValue: notebook.title,
          l10n: l10n,
        );
        if (nextTitle != null && nextTitle.trim().isNotEmpty) {
          await controller.renameNotebook(notebook.id, nextTitle);
        }
        return;

      case _NotebookMenuAction.moveUp:
        await controller.moveNotebookUp(notebook.id);
        return;

      case _NotebookMenuAction.moveDown:
        await controller.moveNotebookDown(notebook.id);
        return;

      case _NotebookMenuAction.delete:
        final confirmed = await _showConfirmDialog(
          context: context,
          title: l10n.actionDelete,
          body: l10n.dialogConfirmDeleteNotebookBody,
          confirmLabel: l10n.actionDelete,
          l10n: l10n,
        );
        if (confirmed) {
          await controller.deleteNotebook(notebook.id);
        }
        return;
    }
  }

  Future<void> _handleNoteAction(
    BuildContext context,
    _NoteMenuAction action,
    NoteDocument note,
    AppLocalizations l10n,
  ) async {
    final controller = widget.controller;
    switch (action) {
      case _NoteMenuAction.rename:
        final nextTitle = await _showTextDialog(
          context: context,
          title: l10n.dialogRenameNoteTitle,
          label: l10n.dialogTitleLabel,
          initialValue: note.title,
          l10n: l10n,
        );
        if (nextTitle != null && nextTitle.trim().isNotEmpty) {
          await controller.renameNote(note.id, nextTitle);
        }
        return;

      case _NoteMenuAction.editTags:
        final raw = await _showTextDialog(
          context: context,
          title: l10n.dialogEditTagsTitle,
          label: l10n.dialogTagsHint,
          initialValue: note.tags.join(', '),
          l10n: l10n,
        );
        if (raw != null) {
          await controller.setNoteTags(note.id, raw.split(','));
        }
        return;

      case _NoteMenuAction.moveUp:
        await controller.moveNoteUp(note.id);
        return;

      case _NoteMenuAction.moveDown:
        await controller.moveNoteDown(note.id);
        return;

      case _NoteMenuAction.moveToNotebook:
        final targetId = await _showMoveNotebookDialog(
          context: context,
          currentNotebookId: note.notebookId,
          notebooks: controller.notebooks,
          l10n: l10n,
        );
        if (targetId != null) {
          await controller.moveNoteToNotebook(note.id, targetId);
        }
        return;

      case _NoteMenuAction.trash:
        await controller.moveNoteToTrash(note.id);
        return;
    }
  }

  Future<void> _confirmPermanentDelete(
    BuildContext context,
    String noteId,
    AppLocalizations l10n,
    WorkspaceController controller,
  ) async {
    final confirmed = await _showConfirmDialog(
      context: context,
      title: l10n.dialogConfirmDeleteTitle,
      body: l10n.dialogConfirmDeleteBody,
      confirmLabel: l10n.actionDeletePermanently,
      l10n: l10n,
    );
    if (confirmed) {
      await controller.permanentlyDeleteNote(noteId);
    }
  }

  Future<void> _confirmEmptyTrash(
    BuildContext context,
    AppLocalizations l10n,
    WorkspaceController controller,
  ) async {
    final confirmed = await _showConfirmDialog(
      context: context,
      title: l10n.emptyTrashAction,
      body: l10n.dialogConfirmEmptyTrashBody,
      confirmLabel: l10n.emptyTrashAction,
      l10n: l10n,
    );
    if (confirmed) {
      await controller.emptyTrash();
    }
  }

  Future<String?> _showTextDialog({
    required BuildContext context,
    required String title,
    required String label,
    required String initialValue,
    required AppLocalizations l10n,
  }) async {
    final fieldController = TextEditingController(text: initialValue);
    try {
      return await showDialog<String>(
        context: context,
        builder: (BuildContext dialogContext) {
          return AlertDialog(
            title: Text(title),
            content: TextField(
              controller: fieldController,
              autofocus: true,
              decoration: InputDecoration(labelText: label),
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
    } finally {
      fieldController.dispose();
    }
  }

  Future<bool> _showConfirmDialog({
    required BuildContext context,
    required String title,
    required String body,
    required String confirmLabel,
    required AppLocalizations l10n,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.dialogCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(confirmLabel),
            ),
          ],
        );
      },
    );
    return result ?? false;
  }

  Future<String?> _showMoveNotebookDialog({
    required BuildContext context,
    required String currentNotebookId,
    required List<Notebook> notebooks,
    required AppLocalizations l10n,
  }) {
    return showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) {
        return SimpleDialog(
          title: Text(l10n.dialogMoveNoteTitle),
          children: <Widget>[
            for (final nb in notebooks)
              if (nb.id != currentNotebookId)
                SimpleDialogOption(
                  onPressed: () => Navigator.of(dialogContext).pop(nb.id),
                  child: Text(nb.title),
                ),
          ],
        );
      },
    );
  }

  IconData _themeIcon(ThemeMode mode) {
    return switch (mode) {
      ThemeMode.system => Icons.brightness_auto_rounded,
      ThemeMode.light => Icons.light_mode_outlined,
      ThemeMode.dark => Icons.dark_mode_outlined,
    };
  }
}

enum _NotebookMenuAction { rename, moveUp, moveDown, delete }

enum _NoteMenuAction {
  rename,
  editTags,
  moveUp,
  moveDown,
  moveToNotebook,
  trash,
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.tooltip,
    required this.onAdd,
  });

  final String title;
  final String tooltip;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final colors = context.notedColors;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 8, 4),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              title,
              style: theme.textTheme.labelMedium?.copyWith(
                color: colors.mutedText,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: tooltip,
            onPressed: onAdd,
            icon: const Icon(Icons.add_rounded, size: 20),
          ),
        ],
      ),
    );
  }
}
