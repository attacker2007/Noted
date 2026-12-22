import 'package:flutter/material.dart';

import 'package:noted_flutter/state/workspace_controller.dart';
import 'package:noted_flutter/stylus/flutter_pointer_stylus_adapter.dart';
import 'package:noted_flutter/theme/noted_theme.dart';
import 'package:noted_flutter/ui/note_canvas_pane.dart';
import 'package:noted_flutter/ui/notebook_sidebar.dart';

/// Tablet-first, phone-responsive shell.
///
/// Uses a collapsible persistent sidebar on widths >= `720.0` logical pixels
/// and collapses the notebook list into a [Drawer] on narrow phone screens.
class AppShell extends StatelessWidget {
  const AppShell({
    super.key,
    required this.controller,
    required this.stylusAdapter,
  });

  static const double tabletBreakpoint = 720.0;

  final WorkspaceController controller;
  final FlutterPointerStylusAdapter stylusAdapter;

  @override
  Widget build(BuildContext context) {
    final colors = context.notedColors;

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final isTablet = constraints.maxWidth >= tabletBreakpoint;

        if (isTablet) {
          return Row(
            children: <Widget>[
              if (controller.isSidebarOpen) ...<Widget>[
                SizedBox(
                  width: 272,
                  child: NotebookSidebar(
                    controller: controller,
                    capabilities: stylusAdapter.capabilities,
                    onCloseSidebar: controller.toggleSidebar,
                  ),
                ),
                VerticalDivider(width: 1, color: colors.subtleDivider),
              ],
              Expanded(
                child: NoteCanvasPane(
                  controller: controller,
                  stylusAdapter: stylusAdapter,
                  isTabletLayout: true,
                ),
              ),
            ],
          );
        }

        return Scaffold(
          drawer: Drawer(
            child: Builder(
              builder: (BuildContext drawerContext) {
                return NotebookSidebar(
                  controller: controller,
                  capabilities: stylusAdapter.capabilities,
                  onNoteSelected: () => Navigator.of(drawerContext).pop(),
                  onCloseSidebar: () => Navigator.of(drawerContext).pop(),
                );
              },
            ),
          ),
          body: NoteCanvasPane(
            controller: controller,
            stylusAdapter: stylusAdapter,
            isTabletLayout: false,
          ),
        );
      },
    );
  }
}
