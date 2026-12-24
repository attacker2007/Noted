import 'dart:convert';
import 'dart:io';

import 'package:noted_core/noted_core.dart';

typedef _AsyncTestFn = Future<void> Function();

Future<void> main() async {
  final tests = <String, _AsyncTestFn>{
    'whole-stroke eraser removes hit strokes in a single undo step':
        _testWholeStrokeEraser,
    'partial-stroke eraser splits stroke and preserves nullable sensor data':
        _testPartialStrokeEraser,
    'lasso selects enclosed strokes and supports drag, recolor, scale, duplicate, delete':
        _testLassoSelectionAndTransforms,
    'multi-touch pinch cancels active lasso polygon without stray selection':
        _testMultiTouchCancelsLasso,
    'StylusActionConfig persists bindings, gates unsupported buttons, and inverted stylus erases':
        _testStylusActionConfigAndInvertedEraser,
    'erased and lasso-transformed note survives .noted save/reopen and PDF/PNG export':
        _testSaveReopenAndExportAfterEdits,
    'adaptInkColorForDisplay makes dark ink crisp on dark paper without mutating light mode':
        _testDarkModeInkAdaptation,
    'detectHorizontalPageSwipe handles LTR, RTL, and diagonal drags':
        _testHorizontalPageSwipeDetection,
    'cancelActiveDraft discards uncommitted dot without touching undo history':
        _testCancelActiveDraft,
    'cancelPointer and selectPage prevent stuck multi-touch pan':
        _testCancelPointerAndSelectPageReset,
    'infinite page auto-expands in all 4 directions and round-trips losslessly':
        _testInfinitePageExpansionAndRoundTrip,
    'ruledMargin and cornell layouts export cleanly to PDF and PNG':
        _testNewLayoutsExport,
    'committedRevision tracks strokes, undo/redo, layouts, selection, and page switches':
        _testCommittedRevisionTracking,
  };

  var passed = 0;
  var failed = 0;

  for (final entry in tests.entries) {
    try {
      await entry.value();
      stdout.writeln('PASS: ${entry.key}');
      passed++;
    } catch (error, stackTrace) {
      stderr.writeln('FAIL: ${entry.key}');
      stderr.writeln('  $error');
      stderr.writeln('  ${stackTrace.toString().split('\n').first}');
      failed++;
    }
  }

  stdout.writeln('');
  stdout.writeln('Summary: $passed passed, $failed failed.');
  if (failed > 0) {
    exit(1);
  }
}

NoteDocument _createEmptyNote() {
  final now = DateTime.utc(2026, 12, 22, 16, 0, 0);
  return NoteDocument(
    id: 'note-m5-edit',
    notebookId: 'nb-m5',
    title: 'Editing Test Note',
    createdAtUtc: now,
    updatedAtUtc: now,
    tags: const <String>['m5'],
    pages: <NotePage>[
      NotePage(
        id: 'page-1',
        index: 0,
        widthPt: 595.0,
        heightPt: 842.0,
        background: const PageBackground(type: PageBackgroundType.blank),
        strokes: const <Stroke>[],
      ),
    ],
  );
}

StylusPointerSample _sample({
  required int id,
  required int tUs,
  required double x,
  required double y,
  required StylusPointerPhase phase,
  InputSourceKind kind = InputSourceKind.stylus,
  double? pressure,
}) {
  return StylusPointerSample(
    pointerId: id,
    timestampUs: tUs,
    x: x,
    y: y,
    phase: phase,
    deviceKind: kind,
    pressure: pressure,
  );
}

void _drawLine(
  CanvasEditSession session, {
  required int pointerId,
  required List<(double, double, double?)> pts,
  InputSourceKind kind = InputSourceKind.stylus,
}) {
  for (var i = 0; i < pts.length; i++) {
    final p = pts[i];
    session.handlePointerSample(
      _sample(
        id: pointerId,
        tUs: i * 10000,
        x: p.$1,
        y: p.$2,
        phase: i == 0 ? StylusPointerPhase.down : StylusPointerPhase.move,
        kind: kind,
        pressure: p.$3,
      ),
    );
  }
  final last = pts.last;
  session.handlePointerSample(
    _sample(
      id: pointerId,
      tUs: pts.length * 10000,
      x: last.$1,
      y: last.$2,
      phase: StylusPointerPhase.up,
      kind: kind,
      pressure: last.$3,
    ),
  );
}

Future<void> _testWholeStrokeEraser() async {
  final session = CanvasEditSession(document: _createEmptyNote());
  _drawLine(session, pointerId: 1, pts: <(double, double, double?)>[
    (20, 40, null),
    (120, 40, null),
  ]);
  _drawLine(session, pointerId: 2, pts: <(double, double, double?)>[
    (20, 120, null),
    (120, 120, null),
  ]);
  _expect(session.activePage.strokes.length == 2, '2 initial strokes');

  session.setToolMode(CanvasToolMode.eraser);
  session.setEraserMode(EraserMode.wholeStroke);
  session.setEraserRadiusPt(10.0);

  // Swipe across first line only
  session.handlePointerSample(_sample(
    id: 3,
    tUs: 0,
    x: 60,
    y: 20,
    phase: StylusPointerPhase.down,
  ));
  session.handlePointerSample(_sample(
    id: 3,
    tUs: 10000,
    x: 60,
    y: 60,
    phase: StylusPointerPhase.move,
  ));
  session.handlePointerSample(_sample(
    id: 3,
    tUs: 20000,
    x: 60,
    y: 60,
    phase: StylusPointerPhase.up,
  ));

  _expect(session.activePage.strokes.length == 1, 'only 1 stroke remains');
  _expect(session.activePage.strokes.first.points.first.y == 120.0, 'distant line kept');

  _expect(session.undo(), 'single undo restores erased stroke');
  _expect(session.activePage.strokes.length == 2, 'both strokes restored');
}

Future<void> _testPartialStrokeEraser() async {
  final session = CanvasEditSession(document: _createEmptyNote());
  _drawLine(
    session,
    pointerId: 1,
    pts: <(double, double, double?)>[
      (10, 50, 0.3),
      (30, 50, 0.5),
      (50, 50, 0.7),
      (70, 50, 0.8),
      (90, 50, 0.6),
      (110, 50, 0.4),
    ],
  );
  final originalId = session.activePage.strokes.first.id;

  session.setToolMode(CanvasToolMode.eraser);
  session.setEraserMode(EraserMode.partial);
  session.setEraserRadiusPt(10.0);

  // Erase the middle around x = 60, y = 50 (removes x=50 and x=70)
  session.handlePointerSample(_sample(
    id: 2,
    tUs: 0,
    x: 60,
    y: 50,
    phase: StylusPointerPhase.down,
  ));
  session.handlePointerSample(_sample(
    id: 2,
    tUs: 10000,
    x: 60,
    y: 50,
    phase: StylusPointerPhase.up,
  ));

  final strokes = session.activePage.strokes;
  _expect(strokes.length == 2, 'stroke split into 2 surviving runs');
  _expect(strokes[0].hasRealPressure && strokes[1].hasRealPressure, 'real pressure preserved');
  _expect(strokes[0].points.first.pressure == 0.3, 'left segment pressure kept');
  _expect(strokes[1].points.last.pressure == 0.4, 'right segment pressure kept');
  _expect(strokes[0].points.first.tiltRad == null, 'null tilt stays null');

  _expect(session.undo(), 'undo restores original unsplit stroke');
  _expect(session.activePage.strokes.length == 1, '1 stroke after undo');
  _expect(session.activePage.strokes.first.id == originalId, 'original ID restored');
}

Future<void> _testLassoSelectionAndTransforms() async {
  final session = CanvasEditSession(document: _createEmptyNote());
  // Inside stroke (around 50,50)
  _drawLine(session, pointerId: 1, pts: <(double, double, double?)>[
    (40, 40, null),
    (60, 60, null),
  ]);
  // Outside stroke (around 300,300)
  _drawLine(session, pointerId: 2, pts: <(double, double, double?)>[
    (280, 280, null),
    (320, 320, null),
  ]);

  session.setToolMode(CanvasToolMode.lasso);
  // Draw rectangle lasso enclosing first stroke
  for (final pt in <(double, double, StylusPointerPhase)>[
    (20, 20, StylusPointerPhase.down),
    (90, 20, StylusPointerPhase.move),
    (90, 90, StylusPointerPhase.move),
    (20, 90, StylusPointerPhase.move),
    (20, 20, StylusPointerPhase.up),
  ]) {
    session.handlePointerSample(
      _sample(id: 3, tUs: 0, x: pt.$1, y: pt.$2, phase: pt.$3),
    );
  }

  _expect(session.selectedStrokeIds.length == 1, 'only inner stroke selected');

  // Drag selected stroke by (+50, +30)
  final beforeX = session.activePage.strokes.first.points.first.x;
  final beforeY = session.activePage.strokes.first.points.first.y;
  session.handlePointerSample(_sample(
    id: 4,
    tUs: 0,
    x: 50,
    y: 50,
    phase: StylusPointerPhase.down,
  ));
  session.handlePointerSample(_sample(
    id: 4,
    tUs: 10000,
    x: 75,
    y: 65,
    phase: StylusPointerPhase.move,
  ));
  session.handlePointerSample(_sample(
    id: 4,
    tUs: 20000,
    x: 100,
    y: 80,
    phase: StylusPointerPhase.move,
  ));
  session.handlePointerSample(_sample(
    id: 4,
    tUs: 30000,
    x: 100,
    y: 80,
    phase: StylusPointerPhase.up,
  ));
  _expect(
    (session.activePage.strokes.first.points.first.x - (beforeX + 50)).abs() < 1e-6 &&
        (session.activePage.strokes.first.points.first.y - (beforeY + 30)).abs() < 1e-6,
    'selection dragged cleanly by (+50, +30)',
  );

  // Undo collapses entire multi-move drag into 1 step
  _expect(session.undo(), '1 undo reverts entire drag');
  _expect(
    (session.activePage.strokes.first.points.first.x - beforeX).abs() < 1e-6,
    'drag reverted completely',
  );

  // Re-select and test recolor, scale, duplicate, delete
  for (final pt in <(double, double, StylusPointerPhase)>[
    (20, 20, StylusPointerPhase.down),
    (90, 20, StylusPointerPhase.move),
    (90, 90, StylusPointerPhase.move),
    (20, 90, StylusPointerPhase.move),
    (20, 20, StylusPointerPhase.up),
  ]) {
    session.handlePointerSample(
      _sample(id: 5, tUs: 0, x: pt.$1, y: pt.$2, phase: pt.$3),
    );
  }
  _expect(session.recolorSelection(0xFFB91C1C), 'recolor succeeded');
  _expect(
    session.activePage.strokes.first.tool.colorArgb == 0xFFB91C1C,
    'selected stroke color updated',
  );
  _expect(
    session.activePage.strokes[1].tool.colorArgb != 0xFFB91C1C,
    'unselected stroke untouched',
  );

  final beforeWidth = session.activePage.strokes.first.tool.baseWidthPt;
  _expect(session.scaleSelection(2.0), 'scale succeeded');
  _expect(
    (session.activePage.strokes.first.tool.baseWidthPt - beforeWidth * 2.0).abs() < 1e-6,
    'stroke scaled proportionally',
  );

  _expect(session.duplicateSelection(offsetX: 20, offsetY: 20), 'duplicate succeeded');
  _expect(session.activePage.strokes.length == 3, '3 strokes after duplicate');
  _expect(session.selectedStrokeIds.length == 1, 'duplicate selected');

  _expect(session.deleteSelection(), 'delete succeeded');
  _expect(session.activePage.strokes.length == 2, '2 strokes after deleting duplicate');
}

Future<void> _testMultiTouchCancelsLasso() async {
  final session = CanvasEditSession(document: _createEmptyNote());
  _drawLine(session, pointerId: 1, pts: <(double, double, double?)>[
    (40, 40, null),
    (60, 60, null),
  ]);

  session.setToolMode(CanvasToolMode.lasso);
  session.handlePointerSample(_sample(
    id: 10,
    tUs: 0,
    x: 20,
    y: 20,
    phase: StylusPointerPhase.down,
    kind: InputSourceKind.touch,
  ));
  session.handlePointerSample(_sample(
    id: 10,
    tUs: 5000,
    x: 90,
    y: 20,
    phase: StylusPointerPhase.move,
    kind: InputSourceKind.touch,
  ));
  session.handlePointerSample(_sample(
    id: 11,
    tUs: 8000,
    x: 200,
    y: 200,
    phase: StylusPointerPhase.down,
    kind: InputSourceKind.touch,
  ));

  _expect(session.activeLassoPolygon.isEmpty, 'lasso polygon cleared on 2nd finger');
  _expect(session.isMultiTouchNavigating, 'multi-touch navigation active');

  session.handlePointerSample(_sample(
    id: 10,
    tUs: 12000,
    x: 90,
    y: 20,
    phase: StylusPointerPhase.up,
    kind: InputSourceKind.touch,
  ));
  session.handlePointerSample(_sample(
    id: 11,
    tUs: 16000,
    x: 200,
    y: 200,
    phase: StylusPointerPhase.up,
    kind: InputSourceKind.touch,
  ));
  _expect(!session.hasSelection, 'no accidental selection from pinch');
}

Future<void> _testStylusActionConfigAndInvertedEraser() async {
  final config = StylusActionConfig()
      .withBinding(StylusButton.primary, StylusAction.undo)
      .withBinding(StylusButton.doubleTap, StylusAction.toggleEraser);

  final jsonRoundTrip = StylusActionConfig.fromJson(config.toJson());
  _expect(jsonRoundTrip == config, 'StylusActionConfig JSON round-trip matches');

  final limitedCaps = StylusCapabilities(
    platformName: 'test-raw',
    stylusDistinction: StylusCapabilityStatus.supported,
    pressure: StylusCapabilityStatus.unknown,
    tilt: StylusCapabilityStatus.unknown,
    orientation: StylusCapabilityStatus.unknown,
    hover: StylusCapabilityStatus.supported,
    hardwarePalmRejection: StylusCapabilityStatus.unknown,
    primaryButton: StylusCapabilityStatus.unknown,
    secondaryButton: StylusCapabilityStatus.unsupported,
    pencilDoubleTap: StylusCapabilityStatus.unsupported,
    pencilSqueeze: StylusCapabilityStatus.unsupported,
    predictedPoints: StylusCapabilityStatus.unsupported,
    coalescedPoints: StylusCapabilityStatus.unsupported,
  );
  _expect(
    !config.resolveAction(StylusButton.doubleTap, limitedCaps).isActive,
    'unsupported doubleTap stays inactive',
  );
  _expect(
    !config.resolveAction(StylusButton.primary, limitedCaps).isActive,
    'unknown primary button stays inactive',
  );

  // Direct session action dispatch
  final session = CanvasEditSession(document: _createEmptyNote());
  _drawLine(session, pointerId: 1, pts: <(double, double, double?)>[
    (20, 40, null),
    (100, 40, null),
  ]);
  _expect(session.applyStylusAction(StylusAction.toggleEraser), 'toggleEraser handled');
  _expect(session.toolMode == CanvasToolMode.eraser, 'switched to eraser');
  _expect(session.applyStylusAction(StylusAction.toggleEraser), 'toggle back handled');
  _expect(session.toolMode == CanvasToolMode.pen, 'returned to pen');
  _expect(session.applyStylusAction(StylusAction.lassoSelect), 'lassoSelect handled');
  _expect(session.toolMode == CanvasToolMode.lasso, 'switched to lasso');

  // Inverted stylus erases automatically even while toolMode is pen
  session.setToolMode(CanvasToolMode.pen);
  session.handlePointerSample(_sample(
    id: 2,
    tUs: 0,
    x: 50,
    y: 40,
    phase: StylusPointerPhase.down,
    kind: InputSourceKind.invertedStylus,
  ));
  session.handlePointerSample(_sample(
    id: 2,
    tUs: 10000,
    x: 50,
    y: 40,
    phase: StylusPointerPhase.up,
    kind: InputSourceKind.invertedStylus,
  ));
  _expect(
    session.activePage.strokes.isEmpty,
    'inverted stylus erased stroke while in pen mode',
  );
}

Future<void> _testSaveReopenAndExportAfterEdits() async {
  final session = CanvasEditSession(document: _createEmptyNote());
  _drawLine(session, pointerId: 1, pts: <(double, double, double?)>[
    (20, 60, 0.4),
    (50, 60, 0.6),
    (80, 60, 0.8),
    (110, 60, 0.5),
    (140, 60, 0.3),
  ]);

  // Partial erase middle around x = 80
  session.setToolMode(CanvasToolMode.eraser);
  session.setEraserMode(EraserMode.partial);
  session.setEraserRadiusPt(10.0);
  session.handlePointerSample(_sample(
    id: 2,
    tUs: 0,
    x: 80,
    y: 60,
    phase: StylusPointerPhase.down,
  ));
  session.handlePointerSample(_sample(
    id: 2,
    tUs: 10000,
    x: 80,
    y: 60,
    phase: StylusPointerPhase.up,
  ));
  _expect(session.activePage.strokes.length == 2, 'split into 2 strokes');

  // Save and reopen via .noted archive
  final store = MemoryNoteArchiveStore();
  await store.saveNote(session.document);
  final reopened = await store.loadNote(session.document.id);
  _expect(reopened != null && reopened.note == session.document, 'exact .noted round-trip');

  // Export to PDF and PNG cleanly
  final pdf = const PdfNoteExporter().exportNote(reopened!.note);
  _expect(latin1.decode(pdf.bytes).startsWith('%PDF-1.4\n'), 'PDF exported cleanly');
  final png = const PngNoteExporter(defaultScale: 1.0).exportPage(reopened.note, 0);
  _expect(ImageCodec.isPngBytes(png.bytes), 'PNG exported cleanly');
}

Future<void> _testDarkModeInkAdaptation() async {
  // On light paper, ink stays unchanged.
  _expect(
    adaptInkColorForDisplay(
          0xFF1F2937,
          isDarkPaper: false,
          toolKind: StrokeToolKind.pen,
        ) ==
        0xFF1F2937,
    'light paper preserves graphite ink verbatim',
  );

  // On dark paper, black and graphite adapt to high-luminance off-white.
  final blackAdapted = adaptInkColorForDisplay(
    0xFF000000,
    isDarkPaper: true,
    toolKind: StrokeToolKind.pen,
  );
  final graphiteAdapted = adaptInkColorForDisplay(
    0xFF1F2937,
    isDarkPaper: true,
    toolKind: StrokeToolKind.pen,
  );
  _expect(relativeLuminance(blackAdapted) > 0.8, 'black renders bright on dark paper');
  _expect(relativeLuminance(graphiteAdapted) > 0.8, 'graphite renders bright on dark paper');

  // Dark saturated ink lifts brightness while keeping hue distinct (blue > red).
  final blueAdapted = adaptInkColorForDisplay(
    0xFF2563EB,
    isDarkPaper: true,
    toolKind: StrokeToolKind.pen,
  );
  _expect(
    relativeLuminance(blueAdapted) > relativeLuminance(0xFF2563EB),
    'blue lifted on dark paper',
  );
}

Future<void> _testHorizontalPageSwipeDetection() async {
  _expect(
    detectHorizontalPageSwipe(dx: -120, dy: 10, isRtl: false) ==
        PageSwipeDirection.nextPage,
    'LTR left swipe -> nextPage',
  );
  _expect(
    detectHorizontalPageSwipe(dx: 120, dy: 10, isRtl: false) ==
        PageSwipeDirection.previousPage,
    'LTR right swipe -> previousPage',
  );
  _expect(
    detectHorizontalPageSwipe(dx: 120, dy: 10, isRtl: true) ==
        PageSwipeDirection.nextPage,
    'RTL right swipe -> nextPage',
  );
  _expect(
    detectHorizontalPageSwipe(dx: -120, dy: 10, isRtl: true) ==
        PageSwipeDirection.previousPage,
    'RTL left swipe -> previousPage',
  );
  _expect(
    detectHorizontalPageSwipe(dx: -40, dy: 0, isRtl: false) ==
        PageSwipeDirection.none,
    'short drag ignored',
  );
  _expect(
    detectHorizontalPageSwipe(dx: -100, dy: 90, isRtl: false) ==
        PageSwipeDirection.none,
    'diagonal drag ignored',
  );
}

Future<void> _testCancelActiveDraft() async {
  final session = CanvasEditSession(document: _createEmptyNote());
  session.handlePointerSample(_sample(
    id: 1,
    tUs: 0,
    x: 60,
    y: 60,
    phase: StylusPointerPhase.down,
  ));
  _expect(session.activeDraft != null, 'draft created on down');
  session.cancelActiveDraft();
  _expect(session.activeDraft == null, 'draft discarded by cancelActiveDraft');
  session.handlePointerSample(_sample(
    id: 1,
    tUs: 500000,
    x: 60,
    y: 60,
    phase: StylusPointerPhase.up,
  ));
  _expect(session.activePage.strokes.isEmpty, 'no stray dot committed');
  _expect(!session.canUndo, 'undo stack untouched');
}

Future<void> _testCancelPointerAndSelectPageReset() async {
  final now = DateTime.utc(2026, 12, 23, 1, 0, 0);
  final doc = NoteDocument(
    id: 'note-leak-test',
    notebookId: 'nb-1',
    title: 'Pointer Leak Test',
    createdAtUtc: now,
    updatedAtUtc: now,
    tags: const <String>[],
    pages: <NotePage>[
      NotePage(
        id: 'p1',
        index: 0,
        widthPt: 595.0,
        heightPt: 842.0,
        background: const PageBackground(type: PageBackgroundType.ruled),
        strokes: const <Stroke>[],
      ),
      NotePage(
        id: 'p2',
        index: 1,
        widthPt: 595.0,
        heightPt: 842.0,
        background: const PageBackground(type: PageBackgroundType.ruled),
        strokes: const <Stroke>[],
      ),
    ],
  );
  final session = CanvasEditSession(document: doc);

  // Two pointers land -> multi-touch navigation activates
  session.handlePointerSample(_sample(
    id: 1,
    tUs: 0,
    x: 50,
    y: 50,
    phase: StylusPointerPhase.down,
    kind: InputSourceKind.touch,
  ));
  session.handlePointerSample(_sample(
    id: 2,
    tUs: 1000,
    x: 150,
    y: 50,
    phase: StylusPointerPhase.down,
    kind: InputSourceKind.touch,
  ));
  _expect(session.isMultiTouchNavigating, 'multi-touch nav active');

  // Cancelling both pointers clears stuck nav state
  session.cancelPointer(1);
  _expect(session.isMultiTouchNavigating, 'still nav while pointer 2 active');
  session.cancelPointer(2);
  _expect(!session.isMultiTouchNavigating, 'nav cleared after last cancel');

  // Drawing works immediately after cancelPointer
  _drawLine(session, pointerId: 3, pts: <(double, double, double?)>[
    (20, 20, null),
    (60, 60, null),
  ]);
  _expect(session.activePage.strokes.length == 1, 'stroke committed after cancel');

  // Switching page while pointer is active clears leaked pointers too
  session.handlePointerSample(_sample(
    id: 4,
    tUs: 10000,
    x: 10,
    y: 10,
    phase: StylusPointerPhase.down,
    kind: InputSourceKind.touch,
  ));
  session.handlePointerSample(_sample(
    id: 5,
    tUs: 11000,
    x: 90,
    y: 10,
    phase: StylusPointerPhase.down,
    kind: InputSourceKind.touch,
  ));
  _expect(session.isMultiTouchNavigating, 'multi-touch nav active before flip');
  session.selectPage(1);
  _expect(!session.isMultiTouchNavigating, 'selectPage cleared multi-touch nav');
  _expect(!session.isInteracting, 'selectPage cleared active pointers');
}

Future<void> _testInfinitePageExpansionAndRoundTrip() async {
  final session = CanvasEditSession(document: _createEmptyNote());
  _expect(!session.activePage.isInfinite, 'starts paged');
  _expect(session.setActivePageInfinite(true), 'enabled infinite mode');
  _expect(session.activePage.isInfinite, 'active page is infinite');

  final startRev = session.activeDraftRevision;
  _expect(
    session.expandActivePageToInclude(-50.0, -40.0),
    'expanded left and top',
  );
  _expect(session.activePage.originXPt < 0.0, 'negative originXPt');
  _expect(session.activePage.originYPt < 0.0, 'negative originYPt');

  final prevRight = session.activePage.originXPt + session.activePage.widthPt;
  final prevBottom = session.activePage.originYPt + session.activePage.heightPt;
  _expect(
    session.expandActivePageToInclude(prevRight - 10.0, prevBottom - 10.0),
    'expanded right and bottom',
  );
  _expect(
    session.activePage.originXPt + session.activePage.widthPt > prevRight,
    'right edge grew',
  );
  _expect(
    session.activePage.originYPt + session.activePage.heightPt > prevBottom,
    'bottom edge grew',
  );

  // Draw a stroke in negative coordinate space and confirm O(1) revision bumps
  session.handlePointerSample(_sample(
    id: 1,
    tUs: 0,
    x: -10,
    y: -10,
    phase: StylusPointerPhase.down,
  ));
  session.handlePointerSample(_sample(
    id: 1,
    tUs: 10000,
    x: 40,
    y: 40,
    phase: StylusPointerPhase.move,
  ));
  _expect(session.activeDraftRevision > startRev, 'draft revision incremented');
  session.handlePointerSample(_sample(
    id: 1,
    tUs: 20000,
    x: 40,
    y: 40,
    phase: StylusPointerPhase.up,
  ));

  final store = MemoryNoteArchiveStore();
  await store.saveNote(session.document);
  final loaded = await store.loadNote(session.document.id);
  _expect(loaded != null && loaded.note == session.document, 'infinite round-trip');
  _expect(loaded!.note.pages.first.isInfinite, 'isInfinite persisted');
  _expect(loaded.note.pages.first.originXPt < 0.0, 'originXPt persisted');

  final pdf = const PdfNoteExporter().exportNote(loaded.note);
  _expect(latin1.decode(pdf.bytes).startsWith('%PDF-1.4\n'), 'infinite PDF valid');
  final png = const PngNoteExporter(defaultScale: 0.5).exportPage(loaded.note, 0);
  _expect(ImageCodec.isPngBytes(png.bytes), 'infinite PNG valid');
}

Future<void> _testNewLayoutsExport() async {
  final session = CanvasEditSession(document: _createEmptyNote());
  for (final type in const <PageBackgroundType>[
    PageBackgroundType.ruledMargin,
    PageBackgroundType.cornell,
  ]) {
    _expect(
      session.setActivePageBackground(PageBackground(type: type)),
      'set layout ${type.name}',
    );
    final pdf = const PdfNoteExporter().exportNote(session.document);
    _expect(latin1.decode(pdf.bytes).startsWith('%PDF-1.4\n'), 'PDF for ${type.name}');
    final png = const PngNoteExporter(defaultScale: 0.5).exportPage(session.document, 0);
    _expect(ImageCodec.isPngBytes(png.bytes), 'PNG for ${type.name}');
  }
}

Future<void> _testCommittedRevisionTracking() async {
  final now = DateTime.utc(2026, 12, 23, 1, 0, 0);
  final doc = NoteDocument(
    id: 'note-rev',
    notebookId: 'nb-1',
    title: 'Revision Tracking',
    createdAtUtc: now,
    updatedAtUtc: now,
    tags: const <String>[],
    pages: <NotePage>[
      NotePage(
        id: 'p1',
        index: 0,
        widthPt: 595.0,
        heightPt: 842.0,
        background: const PageBackground(type: PageBackgroundType.blank),
        strokes: const <Stroke>[],
      ),
      NotePage(
        id: 'p2',
        index: 1,
        widthPt: 595.0,
        heightPt: 842.0,
        background: const PageBackground(type: PageBackgroundType.ruled),
        strokes: const <Stroke>[],
      ),
    ],
  );
  final session = CanvasEditSession(document: doc);
  var prev = session.committedRevision;

  void expectBump(String label) {
    _expect(session.committedRevision > prev, 'committedRevision bumped on $label');
    prev = session.committedRevision;
  }

  _drawLine(session, pointerId: 1, pts: <(double, double, double?)>[
    (40, 40, null),
    (60, 60, null),
  ]);
  expectBump('stroke commit');

  _expect(session.undo(), 'undo');
  expectBump('undo');

  _expect(session.redo(), 'redo');
  expectBump('redo');

  _expect(
    session.setActivePageBackground(
      const PageBackground(type: PageBackgroundType.grid),
    ),
    'background change',
  );
  expectBump('setActivePageBackground');

  _expect(session.setActivePageInfinite(true), 'infinite toggle');
  expectBump('setActivePageInfinite');

  // Lasso select stroke and transform
  session.setToolMode(CanvasToolMode.lasso);
  for (final pt in <(double, double, StylusPointerPhase)>[
    (20, 20, StylusPointerPhase.down),
    (90, 20, StylusPointerPhase.move),
    (90, 90, StylusPointerPhase.move),
    (20, 90, StylusPointerPhase.move),
    (20, 20, StylusPointerPhase.up),
  ]) {
    session.handlePointerSample(
      _sample(id: 2, tUs: 0, x: pt.$1, y: pt.$2, phase: pt.$3),
    );
  }
  _expect(session.hasSelection, 'stroke selected');
  expectBump('lasso selection');

  _expect(session.recolorSelection(0xFFB91C1C), 'recolor');
  expectBump('recolorSelection');

  _expect(session.scaleSelection(1.2), 'scale');
  expectBump('scaleSelection');

  _expect(session.duplicateSelection(), 'duplicate');
  expectBump('duplicateSelection');

  _expect(session.deleteSelection(), 'delete');
  expectBump('deleteSelection');

  // Reselect then switch tool to clear selection
  for (final pt in <(double, double, StylusPointerPhase)>[
    (20, 20, StylusPointerPhase.down),
    (90, 20, StylusPointerPhase.move),
    (90, 90, StylusPointerPhase.move),
    (20, 90, StylusPointerPhase.move),
    (20, 20, StylusPointerPhase.up),
  ]) {
    session.handlePointerSample(
      _sample(id: 3, tUs: 0, x: pt.$1, y: pt.$2, phase: pt.$3),
    );
  }
  expectBump('re-select');
  session.clearSelection();
  expectBump('clearSelection');

  session.selectPage(1);
  expectBump('selectPage');
}

void _expect(bool condition, String message) {
  if (!condition) {
    throw StateError('Assertion failed: $message');
  }
}
