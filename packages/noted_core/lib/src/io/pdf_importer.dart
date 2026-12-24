import 'dart:typed_data';

import '../archive/noted_archive_codec.dart';
import '../models/note_models.dart';
import 'io_interfaces.dart';
import 'pdf_metadata.dart';

const String pdfImportFormatId = 'pdf-import';

/// Imports a PDF document into a multi-page [NoteDocument] with one page per
/// PDF page while preserving the original PDF bytes verbatim under `assets/`.
///
/// Limitation: pure-Dart inspection extracts page count and `/MediaBox` sizes
/// when readable; visual rendering of embedded PDF pages in the app UI requires
/// native platform PDFKit/PdfRenderer support.
class PdfNoteImporter implements NoteImporter {
  const PdfNoteImporter();

  @override
  String get formatId => pdfImportFormatId;

  @override
  List<String> get supportedExtensions => const <String>['pdf'];

  @override
  ImportedNoteResult importNote(
    Uint8List bytes, {
    String? fileName,
    String notebookId = 'nb-imported',
    String? noteId,
    DateTime? timestampUtc,
    PdfInspectResult? preInspected,
  }) {
    final inspected = preInspected ?? PdfMetadata.inspect(bytes);
    final now = (timestampUtc ?? DateTime.now()).toUtc();
    final stamp = now.microsecondsSinceEpoch;
    final resolvedNoteId = noteId ?? 'note-pdf-$stamp';
    final assetId = 'asset-pdf-$stamp';
    final archivePath = 'assets/$assetId.pdf';

    final ref = AssetRef(
      id: assetId,
      archivePath: archivePath,
      mimeType: 'application/pdf',
      byteLength: bytes.length,
      originalFileName: fileName,
    );

    final pages = <NotePage>[];
    for (var i = 0; i < inspected.pageCount; i++) {
      final box = inspected.pageBoxes[i];
      pages.add(
        NotePage(
          id: 'page-pdf-$stamp-$i',
          index: i,
          widthPt: box.widthPt,
          heightPt: box.heightPt,
          background: PageBackground(
            type: PageBackgroundType.asset,
            assetId: assetId,
            assetPageIndex: i,
          ),
          strokes: const <Stroke>[],
        ),
      );
    }

    final note = NoteDocument(
      id: resolvedNoteId,
      notebookId: notebookId,
      title: _titleFromFileName(fileName, 'Imported PDF'),
      createdAtUtc: now,
      updatedAtUtc: now,
      tags: const <String>['imported', 'pdf'],
      pages: pages,
      assets: <AssetRef>[ref],
    );

    final warnings = <String>[
      ...inspected.warnings,
      if (preInspected == null)
        'Original PDF bytes are preserved verbatim inside .noted; visual '
            'rendering of PDF page contents requires native PDFKit/PdfRenderer.',
    ];

    return ImportedNoteResult(
      note: note,
      assets: <String, Uint8List>{assetId: Uint8List.fromList(bytes)},
      formatVersion: notedArchiveFormatVersion,
      warnings: warnings,
    );
  }

  static String _titleFromFileName(String? fileName, String fallback) {
    if (fileName == null || fileName.trim().isEmpty) return fallback;
    final base = fileName.trim().split(RegExp(r'[\\/]')).last;
    final dot = base.lastIndexOf('.');
    final trimmed = dot > 0 ? base.substring(0, dot) : base;
    return trimmed.trim().isEmpty ? fallback : trimmed.trim();
  }
}
