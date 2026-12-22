import 'dart:typed_data';

import '../archive/noted_archive_codec.dart';
import '../models/note_models.dart';
import 'image_importer.dart';
import 'pdf_exporter.dart';
import 'pdf_importer.dart';
import 'png_exporter.dart';

/// Base exception for archive parsing and validation errors.
class ArchiveFormatException implements Exception {
  const ArchiveFormatException(this.message);

  final String message;

  @override
  String toString() => 'ArchiveFormatException: $message';
}

/// Thrown when an archive's major format version cannot be read by this build.
class UnsupportedArchiveVersionException extends ArchiveFormatException {
  const UnsupportedArchiveVersionException({
    required this.foundVersion,
    required this.supportedMajorVersion,
  }) : super(
          'Unsupported archive version "$foundVersion". '
          'This reader supports major version $supportedMajorVersion.x.',
        );

  final String foundVersion;
  final int supportedMajorVersion;
}

/// Binary output produced by a [NoteExporter].
class ExportedPayload {
  const ExportedPayload({
    required this.bytes,
    required this.formatId,
    required this.fileExtension,
    required this.mimeType,
    required this.suggestedFileName,
  });

  final Uint8List bytes;
  final String formatId;
  final String fileExtension;
  final String mimeType;
  final String suggestedFileName;
}

/// Structured output produced by a [NoteImporter].
class ImportedNoteResult {
  ImportedNoteResult({
    required this.note,
    required Map<String, Uint8List> assets,
    required this.formatVersion,
    List<String> warnings = const <String>[],
  })  : assets = Map<String, Uint8List>.unmodifiable(assets),
        warnings = List<String>.unmodifiable(warnings);

  final NoteDocument note;

  /// Raw preserved asset binaries keyed by `AssetRef.id`.
  final Map<String, Uint8List> assets;
  final String formatVersion;
  final List<String> warnings;
}

/// Modular export boundary. Future exporters (PDF, PNG, etc.) implement this
/// interface and register with [IoFormatRegistry].
abstract class NoteExporter {
  String get formatId;

  String get fileExtension;

  String get mimeType;

  ExportedPayload exportNote(
    NoteDocument note, {
    Map<String, Uint8List> assets = const <String, Uint8List>{},
  });
}

/// Modular import boundary. Future importers (PDF, PNG/JPEG backgrounds, etc.)
/// implement this interface and register with [IoFormatRegistry].
abstract class NoteImporter {
  String get formatId;

  List<String> get supportedExtensions;

  ImportedNoteResult importNote(Uint8List bytes);
}

/// Central registry separating supported import/export formats from core note
/// models and UI code.
class IoFormatRegistry {
  IoFormatRegistry();

  final Map<String, NoteExporter> _exporters = <String, NoteExporter>{};
  final Map<String, NoteImporter> _importersByExtension =
      <String, NoteImporter>{};

  /// Creates a registry containing all formats implemented in `noted_core`:
  /// - Exporters: `.noted` archive, `.pdf`, `.png`
  /// - Importers: `.noted`, `.pdf`, `.png`, `.jpg`, `.jpeg`
  factory IoFormatRegistry.defaultRegistry() {
    final registry = IoFormatRegistry();
    final notedCodec = NotedArchiveCodec();
    registry.registerExporter(notedCodec);
    registry.registerExporter(const PdfNoteExporter());
    registry.registerExporter(const PngNoteExporter());
    registry.registerImporter(notedCodec);
    registry.registerImporter(const PdfNoteImporter());
    registry.registerImporter(const ImageNoteImporter());
    return registry;
  }

  void registerExporter(NoteExporter exporter) {
    _exporters[exporter.formatId] = exporter;
  }

  void registerImporter(NoteImporter importer) {
    for (final ext in importer.supportedExtensions) {
      _importersByExtension[_normalizeExtension(ext)] = importer;
    }
  }

  NoteExporter? exporterFor(String formatId) => _exporters[formatId];

  NoteImporter? importerForExtension(String extension) {
    return _importersByExtension[_normalizeExtension(extension)];
  }

  List<String> get registeredExportFormatIds =>
      List<String>.unmodifiable(_exporters.keys);

  List<String> get registeredImportExtensions =>
      List<String>.unmodifiable(_importersByExtension.keys);

  static String _normalizeExtension(String raw) {
    final trimmed = raw.trim().toLowerCase();
    return trimmed.startsWith('.') ? trimmed.substring(1) : trimmed;
  }
}
