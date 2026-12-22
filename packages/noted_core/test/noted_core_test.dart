import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:noted_core/noted_core.dart';

typedef _TestFn = void Function();

void main() {
  final tests = <String, _TestFn>{
    'sample note lossless .noted round-trip preserves nullable stylus metadata':
        _testSampleRoundTrip,
    'binary assets are preserved byte-for-byte in assets/':
        _testAssetRoundTrip,
    'ZIP CRC-32 corruption is rejected on import': _testCorruptedZipRejected,
    'ZIP path traversal entry is rejected': _testPathTraversalRejected,
    'unsupported archive major version throws UnsupportedArchiveVersionException':
        _testUnsupportedMajorVersion,
    'forward-compatible minor version with unknown fields imports cleanly':
        _testForwardCompatibleMinorVersion,
    'default IoFormatRegistry registers only implemented formats':
        _testDefaultRegistryHonesty,
    'StylusActionConfig does not activate unsupported or unknown buttons':
        _testStylusActionResolutionHonesty,
  };

  var passed = 0;
  var failed = 0;

  for (final entry in tests.entries) {
    try {
      entry.value();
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

void _testSampleRoundTrip() {
  final codec = NotedArchiveCodec();
  final original = SampleNoteFactory.createSampleNote();

  final exported = codec.exportNote(original);
  _expect(exported.formatId == notedArchiveFormatId, 'formatId');
  _expect(exported.fileExtension == notedFileExtension, 'fileExtension');
  _expect(exported.bytes.isNotEmpty, 'archive bytes must be non-empty');

  final imported = codec.importNote(exported.bytes);
  _expect(imported.formatVersion == notedArchiveFormatVersion, 'version');
  _expect(imported.warnings.isEmpty, 'expected no warnings');
  _expect(imported.note == original, 'note equality after round-trip');

  final touchStroke = imported.note.pages.first.strokes[1];
  _expect(!touchStroke.hasRealPressure, 'touch stroke hasRealPressure');
  _expect(
    touchStroke.points.first.pressure == null,
    'touch stroke pressure must stay null',
  );
  _expect(
    touchStroke.points.first.tiltRad == null,
    'touch stroke tiltRad must stay null',
  );
  _expect(
    touchStroke.points.first.orientationRad == null,
    'touch stroke orientationRad must stay null',
  );
}

void _testAssetRoundTrip() {
  final codec = NotedArchiveCodec();
  final payload = Uint8List.fromList(<int>[
    0x25, 0x50, 0x44, 0x46, 0x2D, 0x31, 0x2E, 0x37, 0x0A, 0x00, 0xFF, 0x42,
  ]);
  final ref = AssetRef(
    id: 'asset-pdf-001',
    archivePath: 'assets/asset-pdf-001.pdf',
    mimeType: 'application/pdf',
    byteLength: payload.length,
    originalFileName: 'lecture.pdf',
  );

  final baseNote = SampleNoteFactory.createSampleNote();
  final noteWithAsset = baseNote.copyWith(
    assets: <AssetRef>[ref],
    pages: <NotePage>[
      NotePage(
        id: 'page-asset-001',
        index: 0,
        widthPt: 595.0,
        heightPt: 842.0,
        background: const PageBackground(
          type: PageBackgroundType.asset,
          assetId: 'asset-pdf-001',
          assetPageIndex: 0,
        ),
        strokes: baseNote.pages.first.strokes,
      ),
    ],
  );

  final exported = codec.exportNote(
    noteWithAsset,
    assets: <String, Uint8List>{ref.id: payload},
  );
  final imported = codec.importNote(exported.bytes);

  _expect(imported.note == noteWithAsset, 'note with asset equality');
  final restored = imported.assets[ref.id];
  _expect(restored != null, 'asset payload must be restored');
  _expect(_bytesEqual(restored!, payload), 'asset bytes must match verbatim');
}

void _testCorruptedZipRejected() {
  final codec = NotedArchiveCodec();
  final exported = codec.exportNote(SampleNoteFactory.createSampleNote());
  final corrupted = Uint8List.fromList(exported.bytes);
  // Flip a byte inside the first local entry payload.
  corrupted[45] ^= 0xFF;

  _expectThrows<ArchiveFormatException>(
    () => codec.importNote(corrupted),
    'corrupted archive must throw ArchiveFormatException',
  );
}

void _testPathTraversalRejected() {
  final evilEntry = ZipEntry(
    name: '../evil.json',
    data: Uint8List.fromList(utf8.encode('{}')),
  );
  _expectThrows<FormatException>(
    () => ZipCodec.encode(<ZipEntry>[evilEntry]),
    'encoding traversal path must throw FormatException',
  );
}

void _testUnsupportedMajorVersion() {
  final codec = NotedArchiveCodec();
  final exported = codec.exportNote(SampleNoteFactory.createSampleNote());
  final entries = ZipCodec.decode(exported.bytes);

  final manifest = jsonDecode(utf8.decode(entries['manifest.json']!))
      as Map<String, Object?>;
  manifest['formatVersion'] = '2.0.0';
  entries['manifest.json'] =
      Uint8List.fromList(utf8.encode(jsonEncode(manifest)));

  final patched = ZipCodec.encode(
    entries.entries
        .map((e) => ZipEntry(name: e.key, data: e.value))
        .toList(growable: false),
  );

  _expectThrows<UnsupportedArchiveVersionException>(
    () => codec.importNote(patched),
    'major version 2.0.0 must throw UnsupportedArchiveVersionException',
  );
}

void _testForwardCompatibleMinorVersion() {
  final codec = NotedArchiveCodec();
  final original = SampleNoteFactory.createSampleNote();
  final exported = codec.exportNote(original);
  final entries = ZipCodec.decode(exported.bytes);

  final manifest = jsonDecode(utf8.decode(entries['manifest.json']!))
      as Map<String, Object?>;
  manifest['formatVersion'] = '1.2.0';
  manifest['futureField'] = 'ignored-by-v1-0';
  entries['manifest.json'] =
      Uint8List.fromList(utf8.encode(jsonEncode(manifest)));

  final noteJson =
      jsonDecode(utf8.decode(entries['note.json']!)) as Map<String, Object?>;
  noteJson['futureOptionalMetadata'] = <String, Object?>{'ok': true};
  entries['note.json'] = Uint8List.fromList(utf8.encode(jsonEncode(noteJson)));

  final patched = ZipCodec.encode(
    entries.entries
        .map((e) => ZipEntry(name: e.key, data: e.value))
        .toList(growable: false),
  );

  final imported = codec.importNote(patched);
  _expect(imported.formatVersion == '1.2.0', 'minor version preserved');
  _expect(imported.note == original, 'core note fields preserved');
  _expect(imported.warnings.isNotEmpty, 'version drift warning expected');
}

void _testDefaultRegistryHonesty() {
  final registry = IoFormatRegistry.defaultRegistry();
  _expect(
    registry.exporterFor(notedArchiveFormatId) != null,
    'noted-archive exporter registered',
  );
  _expect(
    registry.exporterFor(pdfExportFormatId) != null,
    'pdf exporter registered',
  );
  _expect(
    registry.exporterFor(pngExportFormatId) != null,
    'png exporter registered',
  );
  _expect(
    registry.registeredExportFormatIds.length == 3,
    'exact set of 3 implemented exporters',
  );

  for (final ext in <String>['noted', 'pdf', 'png', 'jpg', 'jpeg']) {
    _expect(
      registry.importerForExtension(ext) != null,
      '.$ext importer registered',
    );
  }
  _expect(
    registry.registeredImportExtensions.length == 5,
    'exact set of 5 implemented import extensions',
  );

  _expect(registry.exporterFor('svg') == null, 'svg export not implemented');
  _expect(registry.exporterFor('docx') == null, 'docx export not implemented');
  _expect(
    registry.importerForExtension('svg') == null,
    'svg import not implemented',
  );
}

void _testStylusActionResolutionHonesty() {
  final capabilities = StylusCapabilities(
    platformName: 'test-platform',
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
  final config = StylusActionConfig();

  final doubleTap = config.resolveAction(StylusButton.doubleTap, capabilities);
  _expect(!doubleTap.isActive, 'unsupported button must not activate');
  _expect(doubleTap.resolvedAction == null, 'resolvedAction must be null');

  final primary = config.resolveAction(StylusButton.primary, capabilities);
  _expect(!primary.isActive, 'unknown button must not claim active support');

  final eraserEnd = config.resolveAction(StylusButton.eraserEnd, capabilities);
  _expect(eraserEnd.isActive, 'supported stylus distinction activates eraser');
  _expect(
    eraserEnd.resolvedAction == StylusAction.toggleEraser,
    'eraserEnd resolves to toggleEraser',
  );
}

void _expect(bool condition, String message) {
  if (!condition) {
    throw StateError('Assertion failed: $message');
  }
}

void _expectThrows<T extends Object>(void Function() body, String message) {
  try {
    body();
  } on T {
    return;
  } catch (e) {
    throw StateError('$message (caught unexpected ${e.runtimeType}: $e)');
  }
  throw StateError('$message (nothing thrown)');
}

bool _bytesEqual(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
