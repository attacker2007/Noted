import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:noted_core/noted_core.dart';

typedef _AsyncTestFn = Future<void> Function();

Future<void> main() async {
  final tests = <String, _AsyncTestFn>{
    'PdfNoteExporter produces valid multi-page and single-page PDF 1.4':
        _testPdfExport,
    'PngNoteExporter rasterizes strokes cleanly and encodes valid PNG':
        _testPngExport,
    'ImageNoteImporter imports PNG and JPEG preserving original bytes':
        _testImageImport,
    'PdfNoteImporter inspects page count and MediaBox and preserves original PDF':
        _testPdfImport,
    'PdfNoteExporter embeds PNG background XObject under vector strokes':
        _testPdfExportWithImageBackground,
    'LocalLibraryRepository preserves imported assets across disk reload & exports':
        _testRepositoryAssetLifecycle,
    'renderedPageBackgrounds embeds rasterized PDF backgrounds in PDF and PNG exports':
        _testRenderedPageBackgroundsExport,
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

Uint8List _makeSolidPng({
  required int width,
  required int height,
  required int r,
  required int g,
  required int b,
  int a = 255,
}) {
  final rgba = Uint8List(width * height * 4);
  for (var i = 0; i < width * height; i++) {
    final idx = i * 4;
    rgba[idx] = r;
    rgba[idx + 1] = g;
    rgba[idx + 2] = b;
    rgba[idx + 3] = a;
  }
  return ImageCodec.encodePng(
    RawRgbaImage(width: width, height: height, rgba: rgba),
  );
}

/// Minimal valid JPEG header carrying a baseline SOF0 frame with target size.
Uint8List _makeMinimalJpegHeader({
  required int width,
  required int height,
  int components = 3,
}) {
  final b = BytesBuilder(copy: false)
    ..add(const <int>[0xFF, 0xD8]) // SOI
    ..add(const <int>[0xFF, 0xC0]) // SOF0
    ..add(const <int>[0x00, 0x11]) // length = 17
    ..add(const <int>[0x08]) // 8-bit precision
    ..add(<int>[(height >> 8) & 0xFF, height & 0xFF])
    ..add(<int>[(width >> 8) & 0xFF, width & 0xFF])
    ..add(<int>[components])
    ..add(const <int>[1, 0x11, 0, 2, 0x11, 1, 3, 0x11, 1])
    ..add(const <int>[0xFF, 0xD9]); // EOI
  return b.takeBytes();
}

Future<void> _testPdfExport() async {
  const exporter = PdfNoteExporter();
  final note = SampleNoteFactory.createSampleNote();

  final full = exporter.exportNote(note);
  _expect(full.formatId == pdfExportFormatId, 'pdf formatId');
  _expect(full.fileExtension == 'pdf', 'pdf extension');
  _expect(full.mimeType == 'application/pdf', 'pdf mimeType');

  final text = latin1.decode(full.bytes);
  _expect(text.startsWith('%PDF-1.4\n'), 'PDF header');
  _expect(text.contains('xref\n'), 'PDF xref table');
  _expect(text.trimRight().endsWith('%%EOF'), 'PDF EOF marker');
  _expect(
    RegExp(r'/Type\s*/Page(?![sA-Za-z0-9])').allMatches(text).length == 2,
    'full export has 2 pages',
  );
  _expect(text.contains('/ExtGState'), 'highlighter opacity ExtGState present');

  final single = exporter.exportPage(note, 1);
  final singleText = latin1.decode(single.bytes);
  _expect(
    RegExp(r'/Type\s*/Page(?![sA-Za-z0-9])').allMatches(singleText).length == 1,
    'single page export has 1 page',
  );
}

Future<void> _testPngExport() async {
  const exporter = PngNoteExporter(defaultScale: 1.0);
  final note = SampleNoteFactory.createSampleNote();

  final page1 = exporter.exportPage(note, 0, scale: 1.0);
  _expect(page1.formatId == pngExportFormatId, 'png formatId');
  _expect(ImageCodec.isPngBytes(page1.bytes), 'valid PNG signature');

  final decoded = ImageCodec.decodePng(page1.bytes);
  _expect(decoded.width == 595 && decoded.height == 842, 'exact A4 1x dimensions');

  // Verify non-white pixels exist where sample stroke crosses (96, 136).
  var nonWhitePixels = 0;
  for (var y = 130; y <= 150; y++) {
    for (var x = 70; x <= 130; x++) {
      final idx = (y * decoded.width + x) * 4;
      if (decoded.rgba[idx] < 250 ||
          decoded.rgba[idx + 1] < 250 ||
          decoded.rgba[idx + 2] < 250) {
        nonWhitePixels++;
      }
    }
  }
  _expect(nonWhitePixels > 20, 'rendered stroke pixels present in PNG');

  final allPages = exporter.exportAllPages(note, scale: 0.5);
  _expect(allPages.length == 2, 'exported both pages as PNG');
}

Future<void> _testImageImport() async {
  const importer = ImageNoteImporter();
  final pngBytes = _makeSolidPng(width: 200, height: 100, r: 240, g: 248, b: 255);
  final pngResult = importer.importNote(pngBytes, fileName: 'diagram.png');
  _expect(pngResult.note.title == 'diagram', 'title derived from filename');
  _expect(pngResult.note.assets.length == 1, 'PNG asset ref attached');
  _expect(
    pngResult.note.pages.first.widthPt == 595.0 &&
        (pngResult.note.pages.first.heightPt - 297.5).abs() < 0.01,
    'proportional page height computed from PNG dimensions',
  );
  final restoredPng = pngResult.assets[pngResult.note.assets.first.id]!;
  _expect(_bytesEqual(restoredPng, pngBytes), 'original PNG bytes preserved verbatim');

  final jpgBytes = _makeMinimalJpegHeader(width: 800, height: 600);
  final jpgResult = importer.importNote(jpgBytes, fileName: 'photo.jpg');
  _expect(jpgResult.note.assets.first.mimeType == 'image/jpeg', 'JPEG mimeType');
  _expect(
    (jpgResult.note.pages.first.heightPt - (595.0 * 600 / 800)).abs() < 0.01,
    'proportional page height computed from JPEG dimensions',
  );
  _expect(
    _bytesEqual(jpgResult.assets[jpgResult.note.assets.first.id]!, jpgBytes),
    'original JPEG bytes preserved verbatim',
  );

  var rejected = false;
  try {
    importer.importNote(Uint8List.fromList(utf8.encode('not an image')));
  } on ArchiveFormatException {
    rejected = true;
  }
  _expect(rejected, 'invalid image bytes rejected');
}

Future<void> _testPdfImport() async {
  const pdfExporter = PdfNoteExporter();
  const pdfImporter = PdfNoteImporter();

  final samplePdf = pdfExporter.exportNote(SampleNoteFactory.createSampleNote());
  final imported = pdfImporter.importNote(
    samplePdf.bytes,
    fileName: 'lecture-slides.pdf',
  );

  _expect(imported.note.title == 'lecture-slides', 'PDF title derived');
  _expect(imported.note.pages.length == 2, 'PDF import created 2 pages');
  _expect(
    imported.note.pages.first.widthPt == 595.0 &&
        imported.note.pages.first.heightPt == 842.0,
    'PDF MediaBox dimensions extracted',
  );
  _expect(
    imported.note.pages.every((p) => p.background.type == PageBackgroundType.asset),
    'pages linked to asset background',
  );
  _expect(
    imported.warnings.isNotEmpty,
    'honest warning emitted about native PDF rendering',
  );
  final assetId = imported.note.assets.first.id;
  _expect(
    _bytesEqual(imported.assets[assetId]!, samplePdf.bytes),
    'original PDF bytes preserved verbatim',
  );

  var rejected = false;
  try {
    pdfImporter.importNote(Uint8List.fromList(utf8.encode('plain text')));
  } on ArchiveFormatException {
    rejected = true;
  }
  _expect(rejected, 'non-PDF bytes rejected');
}

Future<void> _testPdfExportWithImageBackground() async {
  const imgImporter = ImageNoteImporter();
  const pdfExporter = PdfNoteExporter();
  final bgPng = _makeSolidPng(width: 40, height: 30, r: 220, g: 240, b: 255);
  final imported = imgImporter.importNote(bgPng, fileName: 'bg.png');

  final pdf = pdfExporter.exportNote(imported.note, assets: imported.assets);
  final text = latin1.decode(pdf.bytes);
  _expect(text.contains('/Subtype /Image'), 'embedded XObject image present');
  _expect(text.contains('/Im0 Do'), 'image draw operator present');
}

Future<void> _testRepositoryAssetLifecycle() async {
  final dir = Directory.systemTemp.createTempSync('noted_m4_repo_test_');
  try {
    final repo = LocalLibraryRepository.directory(dir.path);
    await repo.initialize(seedSampleIfEmpty: false);
    final nb = await repo.createNotebook('Imports');

    // Import PNG
    final pngBytes = _makeSolidPng(width: 100, height: 50, r: 255, g: 245, b: 200);
    final imgImported = await repo.importExternalFile(
      notebookId: nb.id,
      fileName: 'sticky.png',
      bytes: pngBytes,
    );

    // Annotate with a real stylus stroke & save
    final session = CanvasEditSession(document: imgImported.note);
    session.handlePointerSample(StylusPointerSample(
      pointerId: 1,
      timestampUs: 0,
      x: 20,
      y: 20,
      phase: StylusPointerPhase.down,
      deviceKind: InputSourceKind.stylus,
      pressure: 0.5,
    ));
    session.handlePointerSample(StylusPointerSample(
      pointerId: 1,
      timestampUs: 10000,
      x: 80,
      y: 40,
      phase: StylusPointerPhase.move,
      deviceKind: InputSourceKind.stylus,
      pressure: 0.7,
    ));
    session.handlePointerSample(StylusPointerSample(
      pointerId: 1,
      timestampUs: 20000,
      x: 80,
      y: 40,
      phase: StylusPointerPhase.up,
      deviceKind: InputSourceKind.stylus,
      pressure: 0.7,
    ));
    await repo.saveNote(session.document);

    // Import PDF into same notebook
    final pdfBytes =
        const PdfNoteExporter().exportNote(SampleNoteFactory.createSampleNote()).bytes;
    final pdfImported = await repo.importExternalFile(
      notebookId: nb.id,
      fileName: 'notes.pdf',
      bytes: pdfBytes,
    );

    // Reload fresh repository from disk
    final reloaded = LocalLibraryRepository.directory(dir.path);
    await reloaded.initialize(seedSampleIfEmpty: false);
    _expect(reloaded.loadWarnings.isEmpty, 'zero load warnings after reload');

    final reloadedImgAssets = reloaded.assetsForNote(imgImported.note.id);
    final imgAssetId = imgImported.note.assets.first.id;
    _expect(
      _bytesEqual(reloadedImgAssets[imgAssetId]!, pngBytes),
      'PNG asset survived edit + save + reload verbatim',
    );
    _expect(
      reloaded.noteById(imgImported.note.id)!.totalStrokeCount == 1,
      'handwriting stroke persisted alongside PNG asset',
    );

    final reloadedPdfAssets = reloaded.assetsForNote(pdfImported.note.id);
    final pdfAssetId = pdfImported.note.assets.first.id;
    _expect(
      _bytesEqual(reloadedPdfAssets[pdfAssetId]!, pdfBytes),
      'PDF asset survived reload verbatim',
    );

    // Export annotated PNG-backed note to PDF and PNG
    final exportedPdf =
        reloaded.exportNoteToFormat(imgImported.note.id, pdfExportFormatId);
    _expect(
      latin1.decode(exportedPdf.bytes).contains('/Subtype /Image'),
      'exported PDF includes PNG background XObject',
    );

    final exportedPng = reloaded.exportNoteToFormat(
      imgImported.note.id,
      pngExportFormatId,
      pageIndex: 0,
      pngScale: 0.5,
    );
    _expect(
      ImageCodec.isPngBytes(exportedPng.bytes),
      'exported PNG is valid',
    );
  } finally {
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  }
}

Future<void> _testRenderedPageBackgroundsExport() async {
  const pdfExporter = PdfNoteExporter();
  const pdfImporter = PdfNoteImporter();
  final basePdf = pdfExporter.exportNote(SampleNoteFactory.createSampleNote());
  final imported = pdfImporter.importNote(basePdf.bytes, fileName: 'slides.pdf');

  // Distinct blue rasterized page background supplied for page 0 only.
  final renderedPage0 =
      _makeSolidPng(width: 24, height: 34, r: 40, g: 120, b: 220);
  final renderedMap = <int, Uint8List>{0: renderedPage0};

  final exportedPdf = pdfExporter.exportNote(
    imported.note,
    assets: imported.assets,
    renderedPageBackgrounds: renderedMap,
  );
  final pdfText = latin1.decode(exportedPdf.bytes);
  _expect(
    pdfText.contains('/XObject << /Im0'),
    'PDF export embeds rasterized background XObject',
  );

  final exportedSinglePdf = pdfExporter.exportPage(
    imported.note,
    0,
    assets: imported.assets,
    renderedPageBackgrounds: renderedMap,
  );
  _expect(
    latin1.decode(exportedSinglePdf.bytes).contains('/XObject << /Im0'),
    'single-page PDF export embeds rasterized background XObject',
  );

  final exportedPng = const PngNoteExporter(defaultScale: 0.25).exportPage(
    imported.note,
    0,
    assets: imported.assets,
    renderedPageBackgrounds: renderedMap,
  );
  final decoded = ImageCodec.decodePng(exportedPng.bytes);
  final idx = ((decoded.height ~/ 2) * decoded.width + (decoded.width ~/ 2)) * 4;
  _expect(
    decoded.rgba[idx] == 40 &&
        decoded.rgba[idx + 1] == 120 &&
        decoded.rgba[idx + 2] == 220,
    'PNG export composites renderedPageBackgrounds pixels',
  );
}

void _expect(bool condition, String message) {
  if (!condition) {
    throw StateError('Assertion failed: $message');
  }
}

bool _bytesEqual(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
