import 'dart:io';

import 'package:noted_core/noted_core.dart';

void main(List<String> args) {
  String? outputPath;
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--out' && i + 1 < args.length) {
      outputPath = args[i + 1];
      i++;
    }
  }

  final registry = IoFormatRegistry.defaultRegistry();
  final exporter = registry.exporterFor(notedArchiveFormatId);
  final importer = registry.importerForExtension(notedFileExtension);
  if (exporter == null || importer == null) {
    stderr.writeln('ERROR: Default .noted archive codec is not registered.');
    exit(1);
  }

  final sample = SampleNoteFactory.createSampleNote();
  final exported = exporter.exportNote(sample);

  if (outputPath != null) {
    final file = File(outputPath);
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(exported.bytes);
    stdout.writeln('Wrote archive to: ${file.path}');
  }

  final imported = importer.importNote(exported.bytes);
  if (imported.note != sample) {
    stderr.writeln('ERROR: Round-trip mismatch between exported and imported note.');
    exit(2);
  }

  stdout.writeln('Format: ${exported.formatId} v${imported.formatVersion}');
  stdout.writeln('Suggested filename: ${exported.suggestedFileName}');
  stdout.writeln('Archive size: ${exported.bytes.length} bytes');
  stdout.writeln('Pages preserved: ${imported.note.pages.length}');
  stdout.writeln('Strokes preserved: ${imported.note.totalStrokeCount}');
  stdout.writeln('Round-trip equality: PASS');
}
