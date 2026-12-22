import 'dart:io';

import 'package:noted_core/noted_core.dart';

typedef _AsyncTestFn = Future<void> Function();

Future<void> main() async {
  final tests = <String, _AsyncTestFn>{
    'pen and highlighter strokes commit cleanly including single-tap dot':
        _testPenAndHighlighterCommit,
    'pressure is preserved only when reported and stays null otherwise':
        _testHonestPressurePreservation,
    'computeStrokeWidthPt leaves unknown pressure and highlighter uniform':
        _testComputeStrokeWidth,
    'undo and redo manage history cleanly and cancel discards drafts':
        _testUndoRedoAndCancel,
    'navigate mode pans viewport without committing strokes':
        _testNavigateModePreventsDrawing,
    'two-finger pinch-zoom cancels in-progress draft and blocks stray marks':
        _testMultiTouchCancelsDraftAndZooms,
    'stylusOnlyDraw routes touch to pan while letting stylus draw':
        _testStylusOnlyDraw,
    'CanvasViewport inverse transforms and focal zoom stay stable':
        _testViewportTransforms,
    'MemoryNoteArchiveStore saves and reopens edited .noted note losslessly':
        _testMemoryStoreSaveReopen,
    'DirectoryNoteArchiveStore atomically saves and reopens .noted file':
        _testDirectoryStoreSaveReopen,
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

NoteDocument _createEmptyNote({String id = 'note-canvas-test'}) {
  final now = DateTime.utc(2026, 12, 22, 14, 0, 0);
  return NoteDocument(
    id: id,
    notebookId: 'nb-test',
    title: 'Canvas Test Note',
    createdAtUtc: now,
    updatedAtUtc: now,
    tags: const <String>['m2-test'],
    pages: <NotePage>[
      NotePage(
        id: 'page-1',
        index: 0,
        widthPt: 595.0,
        heightPt: 842.0,
        background: const PageBackground(type: PageBackgroundType.ruled),
        strokes: const <Stroke>[],
      ),
    ],
  );
}

StylusPointerSample _sample({
  required int pointerId,
  required int timestampUs,
  required double x,
  required double y,
  required StylusPointerPhase phase,
  InputSourceKind kind = InputSourceKind.stylus,
  double? pressure,
  double? tiltRad,
  double? orientationRad,
}) {
  return StylusPointerSample(
    pointerId: pointerId,
    timestampUs: timestampUs,
    x: x,
    y: y,
    phase: phase,
    deviceKind: kind,
    pressure: pressure,
    tiltRad: tiltRad,
    orientationRad: orientationRad,
  );
}

Future<void> _testPenAndHighlighterCommit() async {
  final session = CanvasEditSession(
    document: _createEmptyNote(),
    clock: () => DateTime.utc(2026, 12, 22, 14, 1, 0),
  );

  // Single-tap dot with pen
  session.handlePointerSample(_sample(
    pointerId: 1,
    timestampUs: 0,
    x: 50,
    y: 60,
    phase: StylusPointerPhase.down,
  ));
  _expect(session.activeDraft != null, 'draft active while pen is down');
  session.handlePointerSample(_sample(
    pointerId: 1,
    timestampUs: 16000,
    x: 50,
    y: 60,
    phase: StylusPointerPhase.up,
  ));

  _expect(session.activeDraft == null, 'draft cleared after pen lift');
  _expect(session.activePage.strokes.length == 1, 'one pen dot committed');
  _expect(
    session.activePage.strokes.first.tool.kind == StrokeToolKind.pen,
    'first stroke is pen',
  );
  _expect(session.isDirty, 'session marked dirty after stroke commit');

  // Highlighter multi-point stroke
  session.setToolMode(CanvasToolMode.highlighter);
  session.handlePointerSample(_sample(
    pointerId: 2,
    timestampUs: 100000,
    x: 100,
    y: 120,
    phase: StylusPointerPhase.down,
    kind: InputSourceKind.touch,
  ));
  session.handlePointerSample(_sample(
    pointerId: 2,
    timestampUs: 116000,
    x: 180,
    y: 120,
    phase: StylusPointerPhase.move,
    kind: InputSourceKind.touch,
  ));
  session.handlePointerSample(_sample(
    pointerId: 2,
    timestampUs: 132000,
    x: 180,
    y: 120,
    phase: StylusPointerPhase.up,
    kind: InputSourceKind.touch,
  ));

  _expect(session.activePage.strokes.length == 2, 'two strokes committed');
  final hl = session.activePage.strokes[1];
  _expect(hl.tool.kind == StrokeToolKind.highlighter, 'second stroke is highlighter');
  _expect(hl.points.length == 2, 'highlighter has 2 distinct points');
  _expect(hl.points[1].tMs == 16.0, 'elapsed tMs computed accurately');
}

Future<void> _testHonestPressurePreservation() async {
  final session = CanvasEditSession(document: _createEmptyNote());

  // Stylus stroke with real pressure
  session.handlePointerSample(_sample(
    pointerId: 1,
    timestampUs: 0,
    x: 10,
    y: 20,
    phase: StylusPointerPhase.down,
    kind: InputSourceKind.stylus,
    pressure: 0.35,
  ));
  session.handlePointerSample(_sample(
    pointerId: 1,
    timestampUs: 10000,
    x: 40,
    y: 25,
    phase: StylusPointerPhase.move,
    kind: InputSourceKind.stylus,
    pressure: 0.80,
  ));
  session.handlePointerSample(_sample(
    pointerId: 1,
    timestampUs: 20000,
    x: 40,
    y: 25,
    phase: StylusPointerPhase.up,
    kind: InputSourceKind.stylus,
    pressure: 0.80,
  ));

  // Touch stroke with unavailable sensor data
  session.handlePointerSample(_sample(
    pointerId: 2,
    timestampUs: 50000,
    x: 10,
    y: 60,
    phase: StylusPointerPhase.down,
    kind: InputSourceKind.touch,
  ));
  session.handlePointerSample(_sample(
    pointerId: 2,
    timestampUs: 60000,
    x: 50,
    y: 60,
    phase: StylusPointerPhase.move,
    kind: InputSourceKind.touch,
  ));
  session.handlePointerSample(_sample(
    pointerId: 2,
    timestampUs: 70000,
    x: 50,
    y: 60,
    phase: StylusPointerPhase.up,
    kind: InputSourceKind.touch,
  ));

  final stylusStroke = session.activePage.strokes[0];
  _expect(stylusStroke.hasRealPressure, 'stylus stroke hasRealPressure');
  _expect(!stylusStroke.hasRealTilt, 'stylus stroke tilt remains false');
  _expect(stylusStroke.points[0].pressure == 0.35, 'point 0 pressure preserved');
  _expect(stylusStroke.points[1].pressure == 0.80, 'point 1 pressure preserved');
  _expect(stylusStroke.points[0].tiltRad == null, 'tiltRad remains null');
  _expect(stylusStroke.points[0].orientationRad == null, 'orientation remains null');

  final touchStroke = session.activePage.strokes[1];
  _expect(!touchStroke.hasRealPressure, 'touch stroke hasRealPressure is false');
  _expect(touchStroke.points[0].pressure == null, 'touch pressure remains null');
  _expect(touchStroke.points[1].pressure == null, 'touch pressure remains null');
}

Future<void> _testComputeStrokeWidth() async {
  const pen = CanvasEditSession.defaultPenConfig;
  const highlighter = CanvasEditSession.defaultHighlighterConfig;

  _expect(
    computeStrokeWidthPt(tool: pen, pressure: null) == pen.baseWidthPt,
    'pen with null pressure uses uniform baseWidthPt',
  );
  _expect(
    computeStrokeWidthPt(tool: highlighter, pressure: 0.9) ==
        highlighter.baseWidthPt,
    'highlighter stays uniform even when pressure is present',
  );
  final light = computeStrokeWidthPt(tool: pen, pressure: 0.1);
  final heavy = computeStrokeWidthPt(tool: pen, pressure: 0.9);
  _expect(heavy > light, 'pen width increases with real pressure');
}

Future<void> _testUndoRedoAndCancel() async {
  final session = CanvasEditSession(document: _createEmptyNote());

  _expect(!session.canUndo, 'cannot undo initially');
  _expect(!session.canRedo, 'cannot redo initially');
  _expect(!session.undo(), 'undo on empty stack returns false');
  _expect(!session.redo(), 'redo on empty stack returns false');

  void drawStroke(int id, double x1, double x2) {
    session.handlePointerSample(_sample(
      pointerId: id,
      timestampUs: id * 10000,
      x: x1,
      y: 30,
      phase: StylusPointerPhase.down,
    ));
    session.handlePointerSample(_sample(
      pointerId: id,
      timestampUs: id * 10000 + 5000,
      x: x2,
      y: 30,
      phase: StylusPointerPhase.move,
    ));
    session.handlePointerSample(_sample(
      pointerId: id,
      timestampUs: id * 10000 + 8000,
      x: x2,
      y: 30,
      phase: StylusPointerPhase.up,
    ));
  }

  drawStroke(1, 10, 40);
  drawStroke(2, 50, 90);
  _expect(session.activePage.strokes.length == 2, '2 strokes committed');

  // Cancelled draft must not pollute history
  session.handlePointerSample(_sample(
    pointerId: 3,
    timestampUs: 50000,
    x: 100,
    y: 30,
    phase: StylusPointerPhase.down,
  ));
  session.handlePointerSample(_sample(
    pointerId: 3,
    timestampUs: 55000,
    x: 130,
    y: 30,
    phase: StylusPointerPhase.cancel,
  ));
  _expect(session.activeDraft == null, 'cancelled draft discarded');
  _expect(session.activePage.strokes.length == 2, 'still 2 strokes after cancel');

  _expect(session.undo(), 'first undo succeeds');
  _expect(session.activePage.strokes.length == 1, '1 stroke after undo');
  _expect(session.canRedo, 'redo available after undo');

  _expect(session.redo(), 'redo succeeds');
  _expect(session.activePage.strokes.length == 2, '2 strokes after redo');

  // Drawing after undo clears redo stack
  _expect(session.undo(), 'second undo succeeds');
  drawStroke(4, 150, 190);
  _expect(!session.canRedo, 'new stroke clears redo stack');
  _expect(session.activePage.strokes.length == 2, '2 strokes after branch draw');
}

Future<void> _testNavigateModePreventsDrawing() async {
  final session = CanvasEditSession(
    document: _createEmptyNote(),
    toolMode: CanvasToolMode.navigate,
  );

  session.handlePointerSample(_sample(
    pointerId: 1,
    timestampUs: 0,
    x: 100,
    y: 100,
    phase: StylusPointerPhase.down,
    kind: InputSourceKind.touch,
  ));
  session.handlePointerSample(_sample(
    pointerId: 1,
    timestampUs: 10000,
    x: 145,
    y: 130,
    phase: StylusPointerPhase.move,
    kind: InputSourceKind.touch,
  ));
  session.handlePointerSample(_sample(
    pointerId: 1,
    timestampUs: 20000,
    x: 145,
    y: 130,
    phase: StylusPointerPhase.up,
    kind: InputSourceKind.touch,
  ));

  _expect(session.activePage.strokes.isEmpty, 'no stroke drawn in navigate mode');
  _expect(session.viewport.offsetX == 45.0, 'viewport panned in X');
  _expect(session.viewport.offsetY == 30.0, 'viewport panned in Y');
}

Future<void> _testMultiTouchCancelsDraftAndZooms() async {
  final session = CanvasEditSession(
    document: _createEmptyNote(),
    toolMode: CanvasToolMode.pen,
  );

  // First finger lands -> starts temporary draft
  session.handlePointerSample(_sample(
    pointerId: 10,
    timestampUs: 0,
    x: 100,
    y: 100,
    phase: StylusPointerPhase.down,
    kind: InputSourceKind.touch,
  ));
  _expect(session.activeDraft != null, 'single finger starts draft');

  // Second finger lands -> cancels draft & activates multi-touch navigation
  session.handlePointerSample(_sample(
    pointerId: 11,
    timestampUs: 4000,
    x: 200,
    y: 100,
    phase: StylusPointerPhase.down,
    kind: InputSourceKind.touch,
  ));
  _expect(session.activeDraft == null, 'second finger cancels in-progress draft');
  _expect(session.isMultiTouchNavigating, 'multi-touch navigation active');

  // Spread fingers apart to zoom 2x
  session.handlePointerSample(_sample(
    pointerId: 11,
    timestampUs: 12000,
    x: 300,
    y: 100,
    phase: StylusPointerPhase.move,
    kind: InputSourceKind.touch,
  ));
  _expect(session.viewport.scale > 1.9, 'pinch increased viewport scale');

  // Lift first finger, drag leftover second finger -> must NOT draw
  session.handlePointerSample(_sample(
    pointerId: 10,
    timestampUs: 20000,
    x: 100,
    y: 100,
    phase: StylusPointerPhase.up,
    kind: InputSourceKind.touch,
  ));
  session.handlePointerSample(_sample(
    pointerId: 11,
    timestampUs: 24000,
    x: 320,
    y: 120,
    phase: StylusPointerPhase.move,
    kind: InputSourceKind.touch,
  ));
  session.handlePointerSample(_sample(
    pointerId: 11,
    timestampUs: 28000,
    x: 320,
    y: 120,
    phase: StylusPointerPhase.up,
    kind: InputSourceKind.touch,
  ));

  _expect(
    session.activePage.strokes.isEmpty,
    'multi-touch pinch/pan committed zero accidental strokes',
  );
  _expect(
    !session.isMultiTouchNavigating,
    'multi-touch flag resets once all fingers lift',
  );
}

Future<void> _testStylusOnlyDraw() async {
  final session = CanvasEditSession(
    document: _createEmptyNote(),
    stylusOnlyDraw: true,
  );

  // Touch input should pan instead of drawing
  session.handlePointerSample(_sample(
    pointerId: 1,
    timestampUs: 0,
    x: 80,
    y: 80,
    phase: StylusPointerPhase.down,
    kind: InputSourceKind.touch,
  ));
  session.handlePointerSample(_sample(
    pointerId: 1,
    timestampUs: 10000,
    x: 120,
    y: 100,
    phase: StylusPointerPhase.move,
    kind: InputSourceKind.touch,
  ));
  session.handlePointerSample(_sample(
    pointerId: 1,
    timestampUs: 20000,
    x: 120,
    y: 100,
    phase: StylusPointerPhase.up,
    kind: InputSourceKind.touch,
  ));
  _expect(session.activePage.strokes.isEmpty, 'touch did not draw in stylusOnly mode');
  _expect(session.viewport.offsetX == 40.0, 'touch panned viewport X');
  _expect(session.viewport.offsetY == 20.0, 'touch panned viewport Y');

  // Stylus input should still draw cleanly
  session.handlePointerSample(_sample(
    pointerId: 2,
    timestampUs: 30000,
    x: 100,
    y: 100,
    phase: StylusPointerPhase.down,
    kind: InputSourceKind.stylus,
    pressure: 0.5,
  ));
  session.handlePointerSample(_sample(
    pointerId: 2,
    timestampUs: 40000,
    x: 150,
    y: 120,
    phase: StylusPointerPhase.move,
    kind: InputSourceKind.stylus,
    pressure: 0.6,
  ));
  session.handlePointerSample(_sample(
    pointerId: 2,
    timestampUs: 50000,
    x: 150,
    y: 120,
    phase: StylusPointerPhase.up,
    kind: InputSourceKind.stylus,
    pressure: 0.6,
  ));
  _expect(session.activePage.strokes.length == 1, 'stylus committed stroke');
}

Future<void> _testViewportTransforms() async {
  const vp = CanvasViewport(scale: 1.5, offsetX: 32.0, offsetY: -18.0);
  const screen = CanvasPoint(212.0, 132.0);
  final page = vp.viewportToPage(screen.x, screen.y);
  final roundTrip = vp.pageToViewport(page.x, page.y);

  _expect((roundTrip.x - screen.x).abs() < 1e-9, 'round-trip X matches');
  _expect((roundTrip.y - screen.y).abs() < 1e-9, 'round-trip Y matches');

  final zoomed = vp.zoomAround(
    focalViewportX: screen.x,
    focalViewportY: screen.y,
    scaleFactor: 2.0,
  );
  final pageAfter = zoomed.viewportToPage(screen.x, screen.y);
  _expect((pageAfter.x - page.x).abs() < 1e-9, 'focal page X unchanged');
  _expect((pageAfter.y - page.y).abs() < 1e-9, 'focal page Y unchanged');
}

Future<void> _testMemoryStoreSaveReopen() async {
  final store = MemoryNoteArchiveStore();
  final session = CanvasEditSession(document: _createEmptyNote(id: 'note-mem-1'));

  // Draw pen stroke (with real pressure), draw touch highlighter (null pressure), undo, redraw
  session.handlePointerSample(_sample(
    pointerId: 1,
    timestampUs: 0,
    x: 20,
    y: 20,
    phase: StylusPointerPhase.down,
    kind: InputSourceKind.stylus,
    pressure: 0.42,
  ));
  session.handlePointerSample(_sample(
    pointerId: 1,
    timestampUs: 10000,
    x: 80,
    y: 40,
    phase: StylusPointerPhase.move,
    kind: InputSourceKind.stylus,
    pressure: 0.77,
  ));
  session.handlePointerSample(_sample(
    pointerId: 1,
    timestampUs: 20000,
    x: 80,
    y: 40,
    phase: StylusPointerPhase.up,
    kind: InputSourceKind.stylus,
    pressure: 0.77,
  ));

  session.setToolMode(CanvasToolMode.highlighter);
  session.handlePointerSample(_sample(
    pointerId: 2,
    timestampUs: 30000,
    x: 20,
    y: 30,
    phase: StylusPointerPhase.down,
    kind: InputSourceKind.touch,
  ));
  session.handlePointerSample(_sample(
    pointerId: 2,
    timestampUs: 40000,
    x: 100,
    y: 30,
    phase: StylusPointerPhase.move,
    kind: InputSourceKind.touch,
  ));
  session.handlePointerSample(_sample(
    pointerId: 2,
    timestampUs: 50000,
    x: 100,
    y: 30,
    phase: StylusPointerPhase.up,
    kind: InputSourceKind.touch,
  ));

  final savedInfo = await store.saveNote(session.document);
  session.markSaved();
  _expect(!session.isDirty, 'isDirty false after markSaved');
  _expect(savedInfo.byteLength > 0, 'saved archive has bytes');

  final loaded = await store.loadNote('note-mem-1');
  _expect(loaded != null, 'saved note reloaded from memory store');
  final reopenedSession = CanvasEditSession(document: loaded!.note);
  _expect(
    reopenedSession.document == session.document,
    'reopened document matches saved document exactly',
  );
  _expect(
    reopenedSession.activePage.strokes[1].points.first.pressure == null,
    'null pressure preserved across save/reopen',
  );
}

Future<void> _testDirectoryStoreSaveReopen() async {
  final tempDir = Directory.systemTemp.createTempSync('noted_m2_store_test_');
  try {
    final store = DirectoryNoteArchiveStore(tempDir.path);
    final session =
        CanvasEditSession(document: _createEmptyNote(id: 'note_disk_01'));

    session.handlePointerSample(_sample(
      pointerId: 1,
      timestampUs: 0,
      x: 50,
      y: 75,
      phase: StylusPointerPhase.down,
      kind: InputSourceKind.stylus,
      pressure: 0.61,
    ));
    session.handlePointerSample(_sample(
      pointerId: 1,
      timestampUs: 16000,
      x: 140,
      y: 95,
      phase: StylusPointerPhase.move,
      kind: InputSourceKind.stylus,
      pressure: 0.44,
    ));
    session.handlePointerSample(_sample(
      pointerId: 1,
      timestampUs: 24000,
      x: 140,
      y: 95,
      phase: StylusPointerPhase.up,
      kind: InputSourceKind.stylus,
      pressure: 0.44,
    ));

    final info = await store.saveNote(session.document);
    _expect(File(info.location).existsSync(), 'saved .noted file exists on disk');
    final ids = await store.listSavedNoteIds();
    _expect(ids.length == 1 && ids.first == 'note_disk_01', 'listed saved note id');

    final loaded = await store.loadNote('note_disk_01');
    _expect(loaded != null, 'reloaded .noted file from disk');
    _expect(
      loaded!.note == session.document,
      'disk save/reopen preserves exact NoteDocument',
    );

    await store.deleteNote('note_disk_01');
    _expect(
      await store.loadNote('note_disk_01') == null,
      'deleted note returns null on load',
    );
  } finally {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  }
}

void _expect(bool condition, String message) {
  if (!condition) {
    throw StateError('Assertion failed: $message');
  }
}
