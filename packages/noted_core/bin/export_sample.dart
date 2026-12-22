import 'dart:io';

import 'package:noted_core/noted_core.dart';

void main(List<String> args) {
  var outDir = 'scratch';
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--out-dir' && i + 1 < args.length) {
      outDir = args[i + 1];
      i++;
    }
  }

  final dir = Directory(outDir);
  if (!dir.existsSync()) {
    dir.createSync(recursive: true);
  }

  final registry = IoFormatRegistry.defaultRegistry();
  final note = SampleNoteFactory.createSampleNote();

  final pdfExporter = registry.exporterFor(pdfExportFormatId)!;
  final pdfPayload = pdfExporter.exportNote(note);
  final pdfFile = File('${dir.path}${Platform.pathSeparator}${pdfPayload.suggestedFileName}');
  pdfFile.writeAsBytesSync(pdfPayload.bytes);
  stdout.writeln('PDF exported: ${pdfFile.path} (${pdfPayload.bytes.length} bytes)');

  final pngExporter = registry.exporterFor(pngExportFormatId)! as PngNoteExporter;
  final pngPayload = pngExporter.exportPage(note, 0, scale: 1.0);
  final pngFile = File('${dir.path}${Platform.pathSeparator}${pngPayload.suggestedFileName}');
  pngFile.writeAsBytesSync(pngPayload.bytes);
  stdout.writeln('PNG exported: ${pngFile.path} (${pngPayload.bytes.length} bytes)');
}
