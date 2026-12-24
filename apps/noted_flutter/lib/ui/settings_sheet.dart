import 'package:flutter/material.dart';
import 'package:noted_core/noted_core.dart';

import 'package:noted_flutter/l10n/app_localizations.dart';
import 'package:noted_flutter/state/workspace_controller.dart';
import 'package:noted_flutter/theme/noted_theme.dart';

/// Opens a clean, well-organized Settings bottom sheet for writing input,
/// auto-save, paper/dark-mode ink, theme, language, pen buttons, and
/// diagnostics.
Future<void> showNotedSettingsSheet({
  required BuildContext context,
  required WorkspaceController controller,
  required StylusCapabilities capabilities,
  ValueNotifier<StylusCapabilities>? capabilitiesListenable,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (BuildContext sheetContext) {
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        minChildSize: 0.45,
        maxChildSize: 0.92,
        builder: (BuildContext _, ScrollController scrollController) {
          return ListenableBuilder(
            listenable: controller,
            builder: (BuildContext ctx, _) {
              if (capabilitiesListenable == null) {
                return _SettingsSheetBody(
                  controller: controller,
                  capabilities: capabilities,
                  scrollController: scrollController,
                );
              }
              return ValueListenableBuilder<StylusCapabilities>(
                valueListenable: capabilitiesListenable,
                builder: (BuildContext _, StylusCapabilities liveCaps, __) {
                  return _SettingsSheetBody(
                    controller: controller,
                    capabilities: liveCaps,
                    scrollController: scrollController,
                  );
                },
              );
            },
          );
        },
      );
    },
  );
}

class _SettingsSheetBody extends StatelessWidget {
  const _SettingsSheetBody({
    required this.controller,
    required this.capabilities,
    required this.scrollController,
  });

  final WorkspaceController controller;
  final StylusCapabilities capabilities;
  final ScrollController scrollController;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.notedColors;
    final theme = Theme.of(context);
    final session = controller.activeSession;

    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      children: <Widget>[
        Text(
          l10n.settingsTitle,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 16),

        // Writing & Input
        _SectionHeading(label: l10n.settingsWritingSection),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.stylusOnlyDrawLabel),
          subtitle: Text(l10n.stylusOnlyDrawTooltip),
          value: session?.stylusOnlyDraw ?? false,
          onChanged: session == null ? null : controller.setStylusOnlyDraw,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.autoSaveTitle),
          subtitle: Text(l10n.autoSaveSubtitle),
          value: controller.autoSaveEnabled,
          onChanged: controller.setAutoSaveEnabled,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.longPressWheelTitle),
          subtitle: Text(l10n.longPressWheelSubtitle),
          value: controller.longPressWheelEnabled,
          onChanged: controller.setLongPressWheelEnabled,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.invertedStylusTitle),
          subtitle: Text(l10n.invertedStylusSubtitle),
          value: controller.invertedStylusErases,
          onChanged: controller.setInvertedStylusErases,
        ),

        const Divider(height: 28),

        // Paper & Dark Mode
        _SectionHeading(label: l10n.settingsPaperSection),
        const SizedBox(height: 8),
        SegmentedButton<CanvasPaperMode>(
          segments: <ButtonSegment<CanvasPaperMode>>[
            ButtonSegment<CanvasPaperMode>(
              value: CanvasPaperMode.followAppTheme,
              label: Text(l10n.paperModeFollowTheme),
              icon: const Icon(Icons.auto_awesome_outlined, size: 18),
            ),
            ButtonSegment<CanvasPaperMode>(
              value: CanvasPaperMode.alwaysWhitePaper,
              label: Text(l10n.paperModeAlwaysWhite),
              icon: const Icon(Icons.description_outlined, size: 18),
            ),
          ],
          selected: <CanvasPaperMode>{controller.canvasPaperMode},
          onSelectionChanged: (Set<CanvasPaperMode> next) {
            controller.setCanvasPaperMode(next.first);
          },
        ),
        const SizedBox(height: 6),
        Text(
          l10n.paperModeSubtitle,
          style: theme.textTheme.bodySmall?.copyWith(color: colors.mutedText),
        ),
        const SizedBox(height: 6),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.keepAssetsWhiteTitle),
          subtitle: Text(l10n.keepAssetsWhiteSubtitle),
          value: controller.keepAssetsOnWhitePaper,
          onChanged: controller.setKeepAssetsOnWhitePaper,
        ),
        const SizedBox(height: 8),
        Text(
          l10n.defaultCanvasModeTitle,
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 6),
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
          selected: <bool>{controller.defaultIsInfinite},
          onSelectionChanged: (Set<bool> next) {
            controller.setDefaultIsInfinite(next.first);
          },
        ),
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                l10n.defaultLayoutTitle,
                style: theme.textTheme.bodyMedium,
              ),
            ),
            const SizedBox(width: 12),
            DropdownButton<PageBackgroundType>(
              value: controller.defaultPageBackground,
              onChanged: (PageBackgroundType? next) {
                if (next != null) controller.setDefaultPageBackground(next);
              },
              items: <DropdownMenuItem<PageBackgroundType>>[
                for (final type in const <PageBackgroundType>[
                  PageBackgroundType.blank,
                  PageBackgroundType.ruled,
                  PageBackgroundType.ruledMargin,
                  PageBackgroundType.grid,
                  PageBackgroundType.dot,
                  PageBackgroundType.cornell,
                ])
                  DropdownMenuItem<PageBackgroundType>(
                    value: type,
                    child: Text(
                      l10n.pageBackgroundLabel(type),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ],
        ),

        const Divider(height: 28),

        // Appearance & Language
        _SectionHeading(label: l10n.settingsAppearanceSection),
        const SizedBox(height: 8),
        SegmentedButton<ThemeMode>(
          segments: <ButtonSegment<ThemeMode>>[
            ButtonSegment<ThemeMode>(
              value: ThemeMode.system,
              label: Text(l10n.themeSystem),
            ),
            ButtonSegment<ThemeMode>(
              value: ThemeMode.light,
              label: Text(l10n.themeLight),
            ),
            ButtonSegment<ThemeMode>(
              value: ThemeMode.dark,
              label: Text(l10n.themeDark),
            ),
          ],
          selected: <ThemeMode>{controller.themeMode},
          onSelectionChanged: (Set<ThemeMode> next) {
            controller.setThemeMode(next.first);
          },
        ),
        const SizedBox(height: 12),
        SegmentedButton<String>(
          segments: const <ButtonSegment<String>>[
            ButtonSegment<String>(value: 'en', label: Text('English')),
            ButtonSegment<String>(value: 'ar', label: Text('العربية')),
          ],
          selected: <String>{controller.locale.languageCode},
          onSelectionChanged: (Set<String> next) {
            controller.setLocale(Locale(next.first));
          },
        ),

        const Divider(height: 28),

        // Pen Button Actions
        _SectionHeading(label: l10n.penButtonsSectionTitle),
        const SizedBox(height: 4),
        Text(
          l10n.penButtonsFallbackNote,
          style: theme.textTheme.bodySmall?.copyWith(color: colors.mutedText),
        ),
        const SizedBox(height: 10),
        for (final button in StylusButton.values)
          _SettingsPenButtonRow(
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

        const Divider(height: 28),

        // Diagnostics
        _SectionHeading(label: l10n.settingsDiagnosticsSection),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.showStylusProbeTitle),
          value: controller.showStylusProbe,
          onChanged: (bool next) {
            if (next != controller.showStylusProbe) {
              controller.toggleStylusProbe();
            }
          },
        ),
      ],
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.notedColors;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        label,
        style: theme.textTheme.labelLarge?.copyWith(
          color: colors.mutedText,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _SettingsPenButtonRow extends StatelessWidget {
  const _SettingsPenButtonRow({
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
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: <Widget>[
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  l10n.stylusButtonLabel(button),
                  style: theme.textTheme.bodyMedium,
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
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 3,
            child: DropdownButton<StylusAction>(
              isExpanded: true,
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
          ),
        ],
      ),
    );
  }
}
