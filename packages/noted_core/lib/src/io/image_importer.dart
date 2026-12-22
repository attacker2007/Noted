import 'dart:typed_data';

import '../archive/noted_archive_codec.dart';
import '../models/note_models.dart';
import 'image_codec.dart';
import 'io_interfaces.dart';

const String imageImportFormatId = 'image-import';

/// Imports PNG or JPEG images as proportional page backgrounds while
/// preserving the original binary file verbatim inside `.noted` under `assets/`.
class ImageNoteImporter implements NoteImporter {
  const ImageNoteImporter();

  static const double defaultPageWidthPt = 595.0;

  @override
  String get formatId => imageImportFormatId;

  @override
  List<String> get supportedExtensions => const <String>['png', 'jpg', 'jpeg'];

  @override
  ImportedNoteResult importNote(
    Uint8List bytes, {
    String? fileName,
    String notebookId = 'nb-imported',
    String? noteId,
    DateTime? timestampUtc,
  }) {
    final info = ImageCodec.inspect(bytes);
    final now = (timestampUtc ?? DateTime.now()).toUtc();
    final stamp = now.microsecondsSinceEpoch;
    final resolvedNoteId = noteId ?? 'note-img-$stamp';
    final assetId = 'asset-img-$stamp';
    final pageId = 'page-img-$stamp';
    final archivePath = 'assets/$assetId.${info.extension}';

    final heightPt =
        (defaultPageWidthPt * info.height / info.width).clamp(100.0, 2000.0);

    final ref = AssetRef(
      id: assetId,
      archivePath: archivePath,
      mimeType: info.mimeType,
      byteLength: bytes.length,
      originalFileName: fileName,
    );

    final note = NoteDocument(
      id: resolvedNoteId,
      notebookId: notebookId,
      title: _titleFromFileName(fileName, 'Imported Image'),
      createdAtUtc: now,
      updatedAtUtc: now,
      tags: const <String>['imported'],
      pages: <NotePage>[
        NotePage(
          id: pageId,
          index: 0,
          widthPt: defaultPageWidthPt,
          heightPt: heightPt,
          background: PageBackground(
            type: PageBackgroundType.asset,
            assetId: assetId,
            assetPageIndex: 0,
          ),
          strokes: const <Stroke>[],
        ),
      ],
      assets: <AssetRef>[ref],
    );

    return ImportedNoteResult(
      note: note,
      assets: <String, Uint8List>{assetId: Uint8List.fromList(bytes)},
      formatVersion: notedArchiveFormatVersion,
    );
  }

  /// Appends an imported PNG/JPEG image as a new page on an existing note,
  /// preserving the original image bytes verbatim in `assets/`.
  ({NoteDocument note, Map<String, Uint8List> assets}) appendImagePage({
    required NoteDocument note,
    required Map<String, Uint8List> existingAssets,
    required Uint8List imageBytes,
    String? fileName,
    DateTime? timestampUtc,
  }) {
    final info = ImageCodec.inspect(imageBytes);
    final now = (timestampUtc ?? DateTime.now()).toUtc();
    final stamp = now.microsecondsSinceEpoch;
    final assetId = 'asset-img-$stamp-${note.assets.length}';
    final pageId = 'page-img-$stamp-${note.pages.length}';
    final archivePath = 'assets/$assetId.${info.extension}';
    final heightPt =
        (defaultPageWidthPt * info.height / info.width).clamp(100.0, 2000.0);

    final ref = AssetRef(
      id: assetId,
      archivePath: archivePath,
      mimeType: info.mimeType,
      byteLength: imageBytes.length,
      originalFileName: fileName,
    );

    final page = NotePage(
      id: pageId,
      index: note.pages.length,
      widthPt: defaultPageWidthPt,
      heightPt: heightPt,
      background: PageBackground(
        type: PageBackgroundType.asset,
        assetId: assetId,
        assetPageIndex: 0,
      ),
      strokes: const <Stroke>[],
    );

    final nextAssets = Map<String, Uint8List>.of(existingAssets)
      ..[assetId] = Uint8List.fromList(imageBytes);

    final updatedNote = note.copyWith(
      updatedAtUtc: now,
      pages: <NotePage>[...note.pages, page],
      assets: <AssetRef>[...note.assets, ref],
    );

    return (note: updatedNote, assets: nextAssets);
  }

  static String _titleFromFileName(String? fileName, String fallback) {
    if (fileName == null || fileName.trim().isEmpty) return fallback;
    final base = fileName.trim().split(RegExp(r'[\\/]')).last;
    final dot = base.lastIndexOf('.');
    final trimmed = dot > 0 ? base.substring(0, dot) : base;
    return trimmed.trim().isEmpty ? fallback : trimmed.trim();
  }
}
