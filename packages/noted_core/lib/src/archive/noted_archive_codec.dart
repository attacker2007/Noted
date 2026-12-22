import 'dart:convert';
import 'dart:typed_data';

import '../io/io_interfaces.dart';
import '../models/note_models.dart';
import 'zip_codec.dart';

const String notedArchiveFormatId = 'noted-archive';
const String notedArchiveFormatVersion = '1.0.0';
const int notedArchiveMajorVersion = 1;
const String notedFileExtension = 'noted';
const String notedMimeType = 'application/vnd.noted.archive+zip';
const String _generatorId = 'noted_core/0.1.0-beta.2';

/// Lossless `.noted` v1.0.0 ZIP-backed archive exporter and importer.
///
/// Preserves editable vector strokes, raw nullable stylus metadata, page
/// structure, and verbatim original binary assets under `assets/`.
class NotedArchiveCodec implements NoteExporter, NoteImporter {
  NotedArchiveCodec({this.encoder = const JsonEncoder.withIndent('  ')});

  final JsonEncoder encoder;

  @override
  String get formatId => notedArchiveFormatId;

  @override
  String get fileExtension => notedFileExtension;

  @override
  String get mimeType => notedMimeType;

  @override
  List<String> get supportedExtensions => const <String>[notedFileExtension];

  @override
  ExportedPayload exportNote(
    NoteDocument note, {
    Map<String, Uint8List> assets = const <String, Uint8List>{},
  }) {
    final entries = <ZipEntry>[];

    final manifestJson = <String, Object?>{
      'format': notedArchiveFormatId,
      'formatVersion': notedArchiveFormatVersion,
      'createdAt': note.createdAtUtc.toIso8601String(),
      'updatedAt': note.updatedAtUtc.toIso8601String(),
      'generator': _generatorId,
      'noteId': note.id,
      'pageIds': note.pages.map((p) => p.id).toList(growable: false),
      'assets': note.assets.map((a) => a.toJson()).toList(growable: false),
      'extensions': const <String, Object?>{},
    };

    entries.add(_jsonEntry('manifest.json', manifestJson));
    entries.add(_jsonEntry('note.json', note.toNoteJson()));

    for (final page in note.pages) {
      entries.add(_jsonEntry('pages/${page.id}.json', page.toStrokesJson()));
    }

    for (final assetRef in note.assets) {
      _validateAssetArchivePath(assetRef.archivePath);
      final bytes = assets[assetRef.id];
      if (bytes == null) {
        throw ArchiveFormatException(
          'Missing binary payload for AssetRef "${assetRef.id}".',
        );
      }
      if (bytes.length != assetRef.byteLength) {
        throw ArchiveFormatException(
          'Asset "${assetRef.id}" byte length mismatch: expected '
          '${assetRef.byteLength}, got ${bytes.length}.',
        );
      }
      entries.add(ZipEntry(name: assetRef.archivePath, data: bytes));
    }

    final archiveBytes = ZipCodec.encode(entries);
    return ExportedPayload(
      bytes: archiveBytes,
      formatId: notedArchiveFormatId,
      fileExtension: notedFileExtension,
      mimeType: notedMimeType,
      suggestedFileName: '${_sanitizeFileName(note.title)}.$notedFileExtension',
    );
  }

  @override
  ImportedNoteResult importNote(Uint8List bytes) {
    final Map<String, Uint8List> rawEntries;
    try {
      rawEntries = ZipCodec.decode(bytes);
    } on FormatException catch (e) {
      throw ArchiveFormatException(e.message);
    }

    final manifest = _readJsonEntry(rawEntries, 'manifest.json');
    final format = _requireString(manifest, 'format');
    if (format != notedArchiveFormatId) {
      throw ArchiveFormatException(
        'Unexpected archive format "$format" (expected "$notedArchiveFormatId").',
      );
    }

    final version = _requireString(manifest, 'formatVersion');
    final semver = _parseSemVer(version);
    if (semver.major != notedArchiveMajorVersion) {
      throw UnsupportedArchiveVersionException(
        foundVersion: version,
        supportedMajorVersion: notedArchiveMajorVersion,
      );
    }

    final warnings = <String>[];
    if (version != notedArchiveFormatVersion) {
      warnings.add(
        'Archive version $version differs from writer version '
        '$notedArchiveFormatVersion; unknown optional fields were ignored.',
      );
    }

    final noteJson = _readJsonEntry(rawEntries, 'note.json');
    final manifestNoteId = _requireString(manifest, 'noteId');
    final noteId = _requireString(noteJson, 'id');
    if (manifestNoteId != noteId) {
      throw ArchiveFormatException(
        'noteId mismatch between manifest.json ("$manifestNoteId") and '
        'note.json ("$noteId").',
      );
    }

    final rawPageDescriptors = noteJson['pages'];
    if (rawPageDescriptors is! List<Object?>) {
      throw const ArchiveFormatException('note.json missing "pages" list.');
    }

    final pages = <NotePage>[];
    for (final rawDescriptor in rawPageDescriptors) {
      final descriptor = _asJsonMap(rawDescriptor, 'note.json -> pages[]');
      final strokesFile = _requireString(descriptor, 'strokesFile');
      final strokesPayload = _readJsonEntry(rawEntries, strokesFile);
      try {
        pages.add(
          NotePage.fromArchiveJson(
            descriptor: descriptor,
            strokesPayload: strokesPayload,
          ),
        );
      } on FormatException catch (e) {
        throw ArchiveFormatException(e.message);
      }
    }

    final assetRefs = <AssetRef>[];
    final loadedAssets = <String, Uint8List>{};
    final rawAssets = manifest['assets'];
    if (rawAssets != null) {
      if (rawAssets is! List<Object?>) {
        throw const ArchiveFormatException(
          'manifest.json "assets" must be a list.',
        );
      }
      for (final rawAsset in rawAssets) {
        final assetMap = _asJsonMap(rawAsset, 'manifest.json -> assets[]');
        final AssetRef ref;
        try {
          ref = AssetRef.fromJson(assetMap);
        } on FormatException catch (e) {
          throw ArchiveFormatException(e.message);
        }
        _validateAssetArchivePath(ref.archivePath);
        final assetBytes = rawEntries[ref.archivePath];
        if (assetBytes == null) {
          throw ArchiveFormatException(
            'Missing asset entry "${ref.archivePath}" referenced in manifest.',
          );
        }
        if (assetBytes.length != ref.byteLength) {
          throw ArchiveFormatException(
            'Asset "${ref.id}" byte length mismatch: manifest declared '
            '${ref.byteLength}, archive contains ${assetBytes.length}.',
          );
        }
        assetRefs.add(ref);
        loadedAssets[ref.id] = assetBytes;
      }
    }

    final tags = <String>[];
    final rawTags = noteJson['tags'];
    if (rawTags is List<Object?>) {
      for (final tag in rawTags) {
        if (tag is String) tags.add(tag);
      }
    }

    final createdAt = _parseUtc(noteJson, 'createdAt');
    final updatedAt = _parseUtc(noteJson, 'updatedAt');

    final note = NoteDocument(
      id: noteId,
      notebookId: _requireString(noteJson, 'notebookId'),
      title: _requireString(noteJson, 'title'),
      createdAtUtc: createdAt,
      updatedAtUtc: updatedAt,
      tags: tags,
      pages: pages,
      assets: assetRefs,
    );

    return ImportedNoteResult(
      note: note,
      assets: loadedAssets,
      formatVersion: version,
      warnings: warnings,
    );
  }

  ZipEntry _jsonEntry(String path, Map<String, Object?> payload) {
    final text = encoder.convert(payload);
    return ZipEntry(name: path, data: Uint8List.fromList(utf8.encode(text)));
  }

  Map<String, Object?> _readJsonEntry(
    Map<String, Uint8List> entries,
    String path,
  ) {
    try {
      ZipCodec.validateEntryPath(path);
    } on FormatException catch (e) {
      throw ArchiveFormatException(e.message);
    }
    final bytes = entries[path];
    if (bytes == null) {
      throw ArchiveFormatException('Missing required archive entry "$path".');
    }
    try {
      final decoded = jsonDecode(utf8.decode(bytes));
      return _asJsonMap(decoded, path);
    } on FormatException catch (e) {
      throw ArchiveFormatException('Invalid JSON in "$path": ${e.message}');
    }
  }

  void _validateAssetArchivePath(String archivePath) {
    try {
      ZipCodec.validateEntryPath(archivePath);
    } on FormatException catch (e) {
      throw ArchiveFormatException(e.message);
    }
    if (!archivePath.startsWith('assets/')) {
      throw ArchiveFormatException(
        'Asset path must reside under "assets/": "$archivePath".',
      );
    }
  }

  static _SemVer _parseSemVer(String raw) {
    final parts = raw.split('.');
    if (parts.length != 3) {
      throw ArchiveFormatException(
        'Invalid formatVersion "$raw" (expected MAJOR.MINOR.PATCH).',
      );
    }
    final major = int.tryParse(parts[0]);
    final minor = int.tryParse(parts[1]);
    final patch = int.tryParse(parts[2]);
    if (major == null || minor == null || patch == null) {
      throw ArchiveFormatException('Invalid SemVer components in "$raw".');
    }
    return _SemVer(major, minor, patch);
  }

  static Map<String, Object?> _asJsonMap(Object? value, String context) {
    if (value is Map<Object?, Object?>) {
      final map = <String, Object?>{};
      value.forEach((key, v) {
        if (key is String) map[key] = v;
      });
      return map;
    }
    throw ArchiveFormatException('Expected JSON object for $context.');
  }

  static String _requireString(Map<String, Object?> map, String key) {
    final value = map[key];
    if (value is String) return value;
    throw ArchiveFormatException('Expected string field "$key".');
  }

  static DateTime _parseUtc(Map<String, Object?> map, String key) {
    final raw = _requireString(map, key);
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) {
      throw ArchiveFormatException('Invalid ISO 8601 date for "$key": "$raw".');
    }
    return parsed.toUtc();
  }

  static String _sanitizeFileName(String title) {
    final cleaned = title
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return cleaned.isEmpty ? 'note' : cleaned;
  }
}

class _SemVer {
  const _SemVer(this.major, this.minor, this.patch);

  final int major;
  final int minor;
  final int patch;
}
