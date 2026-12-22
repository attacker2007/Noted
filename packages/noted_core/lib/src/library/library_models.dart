import '../io/io_interfaces.dart';
import '../models/note_models.dart';

const int libraryIndexSchemaVersion = 1;

/// Lightweight metadata entry for a soft-deleted note kept in Trash.
///
/// The underlying `.noted` archive remains untouched until permanently deleted.
class TrashedNoteEntry {
  TrashedNoteEntry({
    required this.noteId,
    required this.originalNotebookId,
    required this.title,
    required List<String> tags,
    required DateTime deletedAtUtc,
    required this.pageCount,
    required this.strokeCount,
  })  : tags = List<String>.unmodifiable(tags),
        deletedAtUtc = deletedAtUtc.toUtc();

  final String noteId;
  final String originalNotebookId;
  final String title;
  final List<String> tags;
  final DateTime deletedAtUtc;
  final int pageCount;
  final int strokeCount;

  Map<String, Object?> toJson() => <String, Object?>{
        'noteId': noteId,
        'originalNotebookId': originalNotebookId,
        'title': title,
        'tags': tags,
        'deletedAt': deletedAtUtc.toIso8601String(),
        'pageCount': pageCount,
        'strokeCount': strokeCount,
      };

  factory TrashedNoteEntry.fromJson(Map<String, Object?> json) {
    final rawTags = json['tags'];
    final tags = <String>[];
    if (rawTags is List<Object?>) {
      for (final item in rawTags) {
        if (item is String) tags.add(item);
      }
    }
    final deletedAtRaw = _requireString(json, 'deletedAt');
    final deletedAt = DateTime.tryParse(deletedAtRaw);
    if (deletedAt == null) {
      throw ArchiveFormatException(
        'Invalid ISO 8601 deletedAt timestamp: "$deletedAtRaw".',
      );
    }
    return TrashedNoteEntry(
      noteId: _requireString(json, 'noteId'),
      originalNotebookId: _requireString(json, 'originalNotebookId'),
      title: _requireString(json, 'title'),
      tags: tags,
      deletedAtUtc: deletedAt.toUtc(),
      pageCount: _requireInt(json, 'pageCount'),
      strokeCount: _requireInt(json, 'strokeCount'),
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is TrashedNoteEntry &&
            noteId == other.noteId &&
            originalNotebookId == other.originalNotebookId &&
            title == other.title &&
            _listEquals(tags, other.tags) &&
            deletedAtUtc == other.deletedAtUtc &&
            pageCount == other.pageCount &&
            strokeCount == other.strokeCount;
  }

  @override
  int get hashCode => Object.hash(
        noteId,
        originalNotebookId,
        title,
        Object.hashAll(tags),
        deletedAtUtc,
        pageCount,
        strokeCount,
      );
}

/// Top-level local library index stored in `library.json` alongside `.noted`
/// archive files under `notes/`.
class LibraryIndex {
  LibraryIndex({
    required this.schemaVersion,
    required List<Notebook> notebooks,
    required List<TrashedNoteEntry> trashedNotes,
    required DateTime updatedAtUtc,
  })  : notebooks = List<Notebook>.unmodifiable(notebooks),
        trashedNotes = List<TrashedNoteEntry>.unmodifiable(trashedNotes),
        updatedAtUtc = updatedAtUtc.toUtc();

  final int schemaVersion;
  final List<Notebook> notebooks;
  final List<TrashedNoteEntry> trashedNotes;
  final DateTime updatedAtUtc;

  Map<String, Object?> toJson() => <String, Object?>{
        'schemaVersion': schemaVersion,
        'updatedAt': updatedAtUtc.toIso8601String(),
        'notebooks': notebooks.map((nb) => nb.toJson()).toList(growable: false),
        'trashedNotes':
            trashedNotes.map((t) => t.toJson()).toList(growable: false),
      };

  factory LibraryIndex.fromJson(Map<String, Object?> json) {
    final version = _requireInt(json, 'schemaVersion');
    if (version != libraryIndexSchemaVersion) {
      throw ArchiveFormatException(
        'Unsupported library index schema version $version '
        '(supported: $libraryIndexSchemaVersion).',
      );
    }

    final updatedAtRaw = _requireString(json, 'updatedAt');
    final updatedAt = DateTime.tryParse(updatedAtRaw);
    if (updatedAt == null) {
      throw ArchiveFormatException(
        'Invalid ISO 8601 updatedAt timestamp: "$updatedAtRaw".',
      );
    }

    final rawNotebooks = json['notebooks'];
    if (rawNotebooks is! List<Object?>) {
      throw const ArchiveFormatException('library.json missing "notebooks" list.');
    }
    final notebooks = <Notebook>[];
    for (final rawNb in rawNotebooks) {
      if (rawNb is! Map<Object?, Object?>) {
        throw const ArchiveFormatException('Invalid notebook entry in library.json.');
      }
      final map = _stringKeyMap(rawNb);
      try {
        notebooks.add(Notebook.fromJson(map));
      } on FormatException catch (e) {
        throw ArchiveFormatException(e.message);
      }
    }

    final trashed = <TrashedNoteEntry>[];
    final rawTrashed = json['trashedNotes'];
    if (rawTrashed != null) {
      if (rawTrashed is! List<Object?>) {
        throw const ArchiveFormatException(
          'library.json "trashedNotes" must be a list.',
        );
      }
      for (final rawEntry in rawTrashed) {
        if (rawEntry is! Map<Object?, Object?>) {
          throw const ArchiveFormatException(
            'Invalid trashed note entry in library.json.',
          );
        }
        trashed.add(TrashedNoteEntry.fromJson(_stringKeyMap(rawEntry)));
      }
    }

    return LibraryIndex(
      schemaVersion: version,
      notebooks: notebooks,
      trashedNotes: trashed,
      updatedAtUtc: updatedAt.toUtc(),
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is LibraryIndex &&
            schemaVersion == other.schemaVersion &&
            _listEquals(notebooks, other.notebooks) &&
            _listEquals(trashedNotes, other.trashedNotes) &&
            updatedAtUtc == other.updatedAtUtc;
  }

  @override
  int get hashCode => Object.hash(
        schemaVersion,
        Object.hashAll(notebooks),
        Object.hashAll(trashedNotes),
        updatedAtUtc,
      );
}

/// Filter parameters for offline local library search.
class LibrarySearchQuery {
  const LibrarySearchQuery({
    this.text = '',
    this.tag,
    this.notebookId,
    this.includeTrashed = false,
  });

  final String text;
  final String? tag;
  final String? notebookId;
  final bool includeTrashed;
}

Map<String, Object?> _stringKeyMap(Map<Object?, Object?> raw) {
  final result = <String, Object?>{};
  raw.forEach((key, value) {
    if (key is String) result[key] = value;
  });
  return result;
}

String _requireString(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is String) return value;
  throw ArchiveFormatException('Expected string field "$key".');
}

int _requireInt(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is int) return value;
  throw ArchiveFormatException('Expected integer field "$key".');
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
