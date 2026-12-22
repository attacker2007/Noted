import '../models/note_models.dart';

/// Deterministic sample fixtures for Milestone 1 verification and app shell seeding.
class SampleNoteFactory {
  SampleNoteFactory._();

  static final DateTime _baseTimeUtc = DateTime.utc(2026, 12, 22, 13, 30, 0);

  /// Creates a 2-page A4 sample note preserving both real stylus sensor values
  /// and nullable fields when captured from a non-pressure source.
  static NoteDocument createSampleNote({
    String id = 'note-sample-001',
    String notebookId = 'nb-getting-started',
    String title = 'Sample Handwriting Note',
  }) {
    final page1 = NotePage(
      id: 'page-001',
      index: 0,
      widthPt: 595.0,
      heightPt: 842.0,
      background: const PageBackground(type: PageBackgroundType.ruled),
      strokes: <Stroke>[
        Stroke(
          id: 'stroke-001',
          layerId: 'layer-default',
          createdAtUtc: _baseTimeUtc.add(const Duration(seconds: 10)),
          tool: const StrokeToolConfig(
            kind: StrokeToolKind.pen,
            colorArgb: 0xFF1F2937,
            baseWidthPt: 2.2,
            opacity: 1.0,
          ),
          inputSource: InputSourceKind.stylus,
          hasRealPressure: true,
          hasRealTilt: true,
          points: const <StrokePoint>[
            StrokePoint(
              x: 72.0,
              y: 140.0,
              tMs: 0.0,
              pressure: 0.35,
              tiltRad: 0.32,
              orientationRad: 1.15,
            ),
            StrokePoint(
              x: 96.5,
              y: 136.0,
              tMs: 12.5,
              pressure: 0.68,
              tiltRad: 0.34,
              orientationRad: 1.12,
            ),
            StrokePoint(
              x: 128.0,
              y: 144.5,
              tMs: 25.0,
              pressure: 0.52,
              tiltRad: 0.30,
              orientationRad: 1.10,
            ),
          ],
        ),
        Stroke(
          id: 'stroke-002',
          layerId: 'layer-default',
          createdAtUtc: _baseTimeUtc.add(const Duration(seconds: 25)),
          tool: const StrokeToolConfig(
            kind: StrokeToolKind.highlighter,
            colorArgb: 0xFFFDE047,
            baseWidthPt: 14.0,
            opacity: 0.45,
          ),
          inputSource: InputSourceKind.touch,
          hasRealPressure: false,
          hasRealTilt: false,
          points: const <StrokePoint>[
            StrokePoint(x: 68.0, y: 142.0, tMs: 0.0),
            StrokePoint(x: 136.0, y: 142.0, tMs: 42.0),
          ],
        ),
      ],
    );

    final page2 = NotePage(
      id: 'page-002',
      index: 1,
      widthPt: 595.0,
      heightPt: 842.0,
      background: const PageBackground(type: PageBackgroundType.dot),
      strokes: <Stroke>[
        Stroke(
          id: 'stroke-003',
          layerId: 'layer-default',
          createdAtUtc: _baseTimeUtc.add(const Duration(minutes: 2)),
          tool: const StrokeToolConfig(
            kind: StrokeToolKind.pen,
            colorArgb: 0xFF2563EB,
            baseWidthPt: 1.8,
            opacity: 1.0,
          ),
          inputSource: InputSourceKind.stylus,
          hasRealPressure: true,
          hasRealTilt: false,
          points: const <StrokePoint>[
            StrokePoint(x: 84.0, y: 210.0, tMs: 0.0, pressure: 0.40),
            StrokePoint(x: 140.0, y: 210.0, tMs: 18.0, pressure: 0.58),
            StrokePoint(x: 196.0, y: 210.0, tMs: 36.0, pressure: 0.25),
          ],
        ),
      ],
    );

    return NoteDocument(
      id: id,
      notebookId: notebookId,
      title: title,
      createdAtUtc: _baseTimeUtc,
      updatedAtUtc: _baseTimeUtc.add(const Duration(minutes: 3)),
      tags: const <String>['sample', 'milestone-1'],
      pages: <NotePage>[page1, page2],
    );
  }

  /// Creates an initial notebook collection for the Milestone 1 app shell.
  static ({List<Notebook> notebooks, List<NoteDocument> notes})
      createSampleWorkspace() {
    final sampleNote = createSampleNote();
    final emptyNote = NoteDocument(
      id: 'note-blank-002',
      notebookId: 'nb-getting-started',
      title: 'Quick Scratchpad',
      createdAtUtc: _baseTimeUtc.add(const Duration(minutes: 5)),
      updatedAtUtc: _baseTimeUtc.add(const Duration(minutes: 5)),
      tags: const <String>[],
      pages: <NotePage>[
        NotePage(
          id: 'page-blank-001',
          index: 0,
          widthPt: 595.0,
          heightPt: 842.0,
          background: const PageBackground(type: PageBackgroundType.blank),
          strokes: const <Stroke>[],
        ),
      ],
    );

    final notebooks = <Notebook>[
      Notebook(
        id: 'nb-getting-started',
        title: 'Getting Started',
        createdAtUtc: _baseTimeUtc,
        updatedAtUtc: _baseTimeUtc.add(const Duration(minutes: 5)),
        noteIds: <String>[sampleNote.id, emptyNote.id],
      ),
      Notebook(
        id: 'nb-archive-lab',
        title: 'Archive Experiments',
        createdAtUtc: _baseTimeUtc,
        updatedAtUtc: _baseTimeUtc,
        noteIds: const <String>[],
      ),
    ];

    return (
      notebooks: notebooks,
      notes: <NoteDocument>[sampleNote, emptyNote],
    );
  }
}
