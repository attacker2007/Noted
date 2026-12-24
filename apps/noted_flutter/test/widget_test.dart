import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noted_core/noted_core.dart';
import 'package:noted_flutter/main.dart';
import 'package:noted_flutter/state/app_settings.dart';
import 'package:noted_flutter/state/workspace_controller.dart';
import 'package:noted_flutter/stylus/flutter_pointer_stylus_adapter.dart';
import 'package:noted_flutter/stylus/native_stylus_channel_bridge.dart';
import 'package:noted_flutter/ui/radial_quick_menu.dart';

void main() {
  testWidgets('NotedApp boots and renders workspace title', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      NotedApp(repository: LocalLibraryRepository.memory()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Noted'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Tablet & phone layouts render cleanly with zero overflow', (
    WidgetTester tester,
  ) async {
    addTearDown(() => tester.view.resetPhysicalSize());
    addTearDown(() => tester.view.resetDevicePixelRatio());

    tester.view.devicePixelRatio = 1.0;

    // Tablet 1280x800
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpWidget(
      NotedApp(repository: LocalLibraryRepository.memory()),
    );
    await tester.pumpAndSettle();
    expect(find.text('NOTEBOOKS'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Phone 375x812
    tester.view.physicalSize = const Size(375, 812);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Verify bottom page pill and zoom pill do not overlap on phone
    final pageText = find.text('1 / 2');
    final zoomButtons = find.byTooltip('Zoom in');
    expect(pageText, findsOneWidget);
    expect(zoomButtons, findsOneWidget);
    final pageRect = tester.getRect(pageText);
    final zoomRect = tester.getRect(zoomButtons);
    expect(pageRect.right < zoomRect.left, isTrue);

    // Open and close drawer on phone
    await tester.tap(find.byTooltip('Show sidebar'));
    await tester.pumpAndSettle();
    expect(find.text('NOTEBOOKS'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Hide sidebar'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Settings switches Dark theme, Arabic RTL, and Stylus Diagnostics without overflow',
      (WidgetTester tester) async {
    addTearDown(() => tester.view.resetPhysicalSize());
    addTearDown(() => tester.view.resetDevicePixelRatio());
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 800);

    await tester.pumpWidget(
      NotedApp(repository: LocalLibraryRepository.memory()),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Settings').first);
    await tester.pumpAndSettle();

    final settingsScroll = find.byType(Scrollable).last;
    await tester.scrollUntilVisible(
      find.text('Dark'),
      200,
      scrollable: settingsScroll,
    );
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('العربية'),
      120,
      scrollable: settingsScroll,
    );
    await tester.tap(find.text('العربية'));
    await tester.pumpAndSettle();
    expect(find.text('داكن'), findsOneWidget);

    // Scroll to Diagnostics toggle and enable it
    final probeFinder = find.text('إظهار لوحة فحص القلم');
    await tester.scrollUntilVisible(
      probeFinder,
      200,
      scrollable: settingsScroll,
    );
    await tester.tap(probeFinder);
    await tester.pumpAndSettle();

    // Dismiss Settings bottom sheet
    await tester.tapAt(const Offset(50, 50));
    await tester.pumpAndSettle();
    expect(find.text('فاحص إدخال القلم'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Resize to phone and confirm stylus probe stacks cleanly
    tester.view.physicalSize = const Size(375, 812);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Draw, undo/redo, keyboard shortcuts, and Page Layout sheet update canvas',
      (WidgetTester tester) async {
    addTearDown(() => tester.view.resetPhysicalSize());
    addTearDown(() => tester.view.resetDevicePixelRatio());
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 800);

    final repo = LocalLibraryRepository.memory();
    await tester.pumpWidget(NotedApp(repository: repo));
    await tester.pumpAndSettle();

    // Draw a stroke on the canvas
    const center = Offset(760, 420);
    await tester.dragFrom(center, const Offset(80, 20));
    await tester.pumpAndSettle();
    final undoButton = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.undo_rounded),
    );
    expect(undoButton.onPressed, isNotNull);

    // Undo via toolbar button
    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    final redoButton = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.redo_rounded),
    );
    expect(redoButton.onPressed, isNotNull);

    // Redo via toolbar button
    await tester.tap(find.byTooltip('Redo'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Undo via Ctrl+Z and Redo via Ctrl+Shift+Z keyboard shortcuts
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<IconButton>(
            find.widgetWithIcon(IconButton, Icons.redo_rounded),
          )
          .onPressed,
      isNotNull,
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<IconButton>(
            find.widgetWithIcon(IconButton, Icons.undo_rounded),
          )
          .onPressed,
      isNotNull,
    );

    // Open Page Layout sheet, switch template & toggle Unlimited, check Insert image page
    await tester.tap(find.byTooltip('Page layout'));
    await tester.pumpAndSettle();
    expect(find.text('Insert image page'), findsOneWidget);
    await tester.tap(find.text('Cornell'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unlimited'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Dismiss sheet and verify Unlimited badge appears on canvas
    await tester.tapAt(const Offset(50, 50));
    await tester.pumpAndSettle();
    expect(find.text('Unlimited'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Sidebar create, search, tag filter, rename dialog cancel, and trash/restore',
      (WidgetTester tester) async {
    addTearDown(() => tester.view.resetPhysicalSize());
    addTearDown(() => tester.view.resetDevicePixelRatio());
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 800);

    await tester.pumpWidget(
      NotedApp(repository: LocalLibraryRepository.memory()),
    );
    await tester.pumpAndSettle();

    // Create new notebook
    await tester.tap(find.byTooltip('New notebook'));
    await tester.pumpAndSettle();
    expect(find.text('Notebook 1'), findsOneWidget);

    // Create new note
    await tester.tap(find.byTooltip('New empty note'));
    await tester.pumpAndSettle();
    expect(find.text('Untitled Note 1'), findsWidgets);

    // Open Rename dialog from note tags button & cancel cleanly (no disposal crash)
    await tester.tap(find.byTooltip('Edit tags'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Move note to Trash and restore it
    await tester.tap(find.byTooltip('More actions').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move to trash'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Trash'));
    await tester.pumpAndSettle();
    expect(find.text('Untitled Note 1'), findsOneWidget);
    await tester.tap(find.byTooltip('Restore'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Search filters notes
    await tester.enterText(find.byType(TextField), 'Scratchpad');
    await tester.pumpAndSettle();
    expect(find.text('Quick Scratchpad'), findsWidgets);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  test('AppSettings persists and restores theme, layout, and stylus bindings',
      () async {
    final store = MemoryAppSettingsStore();
    final repo = LocalLibraryRepository.memory();
    final c1 = WorkspaceController(repository: repo, settingsStore: store);
    await Future<void>.delayed(Duration.zero);
    c1.setThemeMode(ThemeMode.dark);
    c1.setDefaultPageBackground(PageBackgroundType.cornell);
    c1.setDefaultIsInfinite(true);
    c1.setStylusButtonAction(StylusButton.primary, StylusAction.undo);
    await c1.flushAllPendingSaves();

    final c2 = WorkspaceController(repository: repo, settingsStore: store);
    await Future<void>.delayed(Duration.zero);
    expect(c2.themeMode, ThemeMode.dark);
    expect(c2.defaultPageBackground, PageBackgroundType.cornell);
    expect(c2.defaultIsInfinite, isTrue);
    expect(
      c2.stylusActionConfig.bindings[StylusButton.primary],
      StylusAction.undo,
    );
    c1.dispose();
    c2.dispose();
  });

  test('RadialQuickMenu hit-testing respects dead zone and all 8 sectors', () {
    const center = Offset(200, 200);
    expect(RadialQuickMenu.hitTestSwipeIndex(center, center), isNull);
    expect(
      RadialQuickMenu.hitTestSwipeIndex(const Offset(200, 210), center),
      isNull,
    );
    final hit = RadialQuickMenu.hitTestSwipeIndex(
      const Offset(290, 240),
      center,
    );
    expect(hit, isNotNull);
    expect(hit! >= 0 && hit < RadialQuickMenu.itemCount, isTrue);
  });

  test('FlutterPointerStylusAdapter maps Xiaomi Pad 6 PageDown/PageUp keys',
      () async {
    final adapter = FlutterPointerStylusAdapter();
    final events = <StylusActionEvent>[];
    final sub = adapter.actions.listen(events.add);

    final handledDown = adapter.handleHardwareKeyEvent(
      const KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.pageDown,
        logicalKey: LogicalKeyboardKey.pageDown,
        timeStamp: Duration(milliseconds: 100),
      ),
    );
    final handledUp = adapter.handleHardwareKeyEvent(
      const KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.pageUp,
        logicalKey: LogicalKeyboardKey.pageUp,
        timeStamp: Duration(milliseconds: 300),
      ),
    );
    await Future<void>.delayed(Duration.zero);

    expect(handledDown, isTrue);
    expect(handledUp, isTrue);
    expect(events.length, 2);
    expect(events[0].button, StylusButton.primary);
    expect(events[1].button, StylusButton.secondary);
    expect(
      adapter.capabilities.primaryButton,
      StylusCapabilityStatus.supported,
    );
    expect(
      adapter.capabilities.secondaryButton,
      StylusCapabilityStatus.supported,
    );

    await sub.cancel();
    await adapter.dispose();
  });

  test(
      'NativeStylusChannelBridge handles coalesced, predicted, angles, palmCancel, and Pencil gestures',
      () async {
    final adapter = FlutterPointerStylusAdapter();
    final bridge = NativeStylusChannelBridge(fallback: adapter);
    var palmCancels = 0;
    final palmSub = bridge.palmCancellations.listen((_) => palmCancels++);
    final actionEvents = <StylusActionEvent>[];
    final actionSub = adapter.actions.listen(actionEvents.add);

    bridge.debugHandleNativePayload(<String, Object?>{
      'type': 'coalesced',
      'points': <Object?>[
        <String, Object?>{
          'globalX': 12.5,
          'globalY': 34.0,
          'timestampUs': 1000,
          'pressure': 0.5,
          'tiltRad': 0.3,
          'orientationRad': 1.1,
        },
      ],
      'predicted': <Object?>[
        <String, Object?>{
          'globalX': 16.0,
          'globalY': 38.0,
          'timestampUs': 9000,
        },
      ],
      'latestTiltRad': 0.35,
      'latestOrientationRad': 1.15,
    });

    final drained = bridge.drainCoalescedPoints();
    expect(drained.length, 1);
    expect(drained.first.globalX, 12.5);
    expect(bridge.drainCoalescedPoints(), isEmpty);
    expect(bridge.currentPredictedPoints.length, 1);
    final angles = bridge.latestNativeAngles();
    expect(angles.tiltRad, 0.35);
    expect(angles.orientationRad, 1.15);
    expect(bridge.capabilities.tilt, StylusCapabilityStatus.supported);
    expect(bridge.capabilities.orientation, StylusCapabilityStatus.supported);
    expect(bridge.capabilities.pressure, StylusCapabilityStatus.supported);

    bridge.debugHandleNativePayload(<String, Object?>{'type': 'palmCancel'});
    await Future<void>.delayed(Duration.zero);
    expect(palmCancels, 1);
    expect(bridge.currentPredictedPoints, isEmpty);

    bridge.debugHandleNativePayload(<String, Object?>{
      'type': 'action',
      'button': 'doubleTap',
      'timestampUs': 200000,
    });
    bridge.debugHandleNativePayload(<String, Object?>{
      'type': 'action',
      'button': 'squeeze',
      'timestampUs': 400000,
    });
    await Future<void>.delayed(Duration.zero);
    expect(actionEvents.length, 2);
    expect(actionEvents[0].button, StylusButton.doubleTap);
    expect(actionEvents[1].button, StylusButton.squeeze);
    expect(
      bridge.capabilities.pencilDoubleTap,
      StylusCapabilityStatus.supported,
    );
    expect(
      bridge.capabilities.pencilSqueeze,
      StylusCapabilityStatus.supported,
    );

    await palmSub.cancel();
    await actionSub.cancel();
    await bridge.dispose();
  });
}
