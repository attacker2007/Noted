/// Input device kind captured with a stroke.
enum InputSourceKind {
  stylus,
  invertedStylus,
  touch,
  mouse,
  unknown;

  static InputSourceKind fromJsonValue(String value) {
    return InputSourceKind.values.firstWhere(
      (kind) => kind.name == value,
      orElse: () => InputSourceKind.unknown,
    );
  }
}

/// Supported vector stroke tool types in archive format v1.0.0.
enum StrokeToolKind {
  pen,
  highlighter,
  eraserPath;

  static StrokeToolKind fromJsonValue(String value) {
    return StrokeToolKind.values.firstWhere(
      (kind) => kind.name == value,
      orElse: () => throw FormatException('Unknown stroke tool kind: $value'),
    );
  }
}

/// Supported page background template types in archive format v1.0.0.
enum PageBackgroundType {
  blank,
  ruled,
  ruledMargin,
  grid,
  dot,
  cornell,
  asset;

  static PageBackgroundType fromJsonValue(String value) {
    return PageBackgroundType.values.firstWhere(
      (type) => type.name == value,
      orElse: () =>
          throw FormatException('Unknown page background type: $value'),
    );
  }
}

/// Single sampled point in a handwriting stroke.
///
/// Coordinates are in typographic points (`pt`, 1/72 inch). Sensor fields
/// ([pressure], [tiltRad], [orientationRad]) remain `null` when unavailable
/// rather than storing fabricated values.
class StrokePoint {
  const StrokePoint({
    required this.x,
    required this.y,
    required this.tMs,
    this.pressure,
    this.tiltRad,
    this.orientationRad,
  });

  final double x;
  final double y;
  final double tMs;
  final double? pressure;
  final double? tiltRad;
  final double? orientationRad;

  Map<String, Object?> toJson() {
    final map = <String, Object?>{
      'x': x,
      'y': y,
      'tMs': tMs,
    };
    if (pressure != null) map['pressure'] = pressure;
    if (tiltRad != null) map['tiltRad'] = tiltRad;
    if (orientationRad != null) map['orientationRad'] = orientationRad;
    return map;
  }

  factory StrokePoint.fromJson(Map<String, Object?> json) {
    return StrokePoint(
      x: _readDouble(json, 'x'),
      y: _readDouble(json, 'y'),
      tMs: _readDouble(json, 'tMs'),
      pressure: _readNullableDouble(json, 'pressure'),
      tiltRad: _readNullableDouble(json, 'tiltRad'),
      orientationRad: _readNullableDouble(json, 'orientationRad'),
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is StrokePoint &&
            x == other.x &&
            y == other.y &&
            tMs == other.tMs &&
            pressure == other.pressure &&
            tiltRad == other.tiltRad &&
            orientationRad == other.orientationRad;
  }

  @override
  int get hashCode =>
      Object.hash(x, y, tMs, pressure, tiltRad, orientationRad);
}

/// Tool appearance settings bound to a [Stroke].
class StrokeToolConfig {
  const StrokeToolConfig({
    required this.kind,
    required this.colorArgb,
    required this.baseWidthPt,
    required this.opacity,
  });

  final StrokeToolKind kind;
  final int colorArgb;
  final double baseWidthPt;
  final double opacity;

  Map<String, Object?> toJson() => <String, Object?>{
        'kind': kind.name,
        'colorArgb': colorArgb,
        'baseWidthPt': baseWidthPt,
        'opacity': opacity,
      };

  factory StrokeToolConfig.fromJson(Map<String, Object?> json) {
    return StrokeToolConfig(
      kind: StrokeToolKind.fromJsonValue(_readString(json, 'kind')),
      colorArgb: _readInt(json, 'colorArgb'),
      baseWidthPt: _readDouble(json, 'baseWidthPt'),
      opacity: _readDouble(json, 'opacity'),
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is StrokeToolConfig &&
            kind == other.kind &&
            colorArgb == other.colorArgb &&
            baseWidthPt == other.baseWidthPt &&
            opacity == other.opacity;
  }

  @override
  int get hashCode => Object.hash(kind, colorArgb, baseWidthPt, opacity);
}

/// Editable vector handwriting stroke.
class Stroke {
  Stroke({
    required this.id,
    required this.layerId,
    required DateTime createdAtUtc,
    required this.tool,
    required this.inputSource,
    required this.hasRealPressure,
    required this.hasRealTilt,
    required List<StrokePoint> points,
  })  : createdAtUtc = createdAtUtc.toUtc(),
        points = List<StrokePoint>.unmodifiable(points);

  final String id;
  final String layerId;
  final DateTime createdAtUtc;
  final StrokeToolConfig tool;
  final InputSourceKind inputSource;
  final bool hasRealPressure;
  final bool hasRealTilt;
  final List<StrokePoint> points;

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'layerId': layerId,
        'createdAt': createdAtUtc.toIso8601String(),
        'tool': tool.toJson(),
        'inputSource': inputSource.name,
        'hasRealPressure': hasRealPressure,
        'hasRealTilt': hasRealTilt,
        'points': points.map((p) => p.toJson()).toList(growable: false),
      };

  factory Stroke.fromJson(Map<String, Object?> json) {
    final rawPoints = _readList(json, 'points');
    return Stroke(
      id: _readString(json, 'id'),
      layerId: _readString(json, 'layerId'),
      createdAtUtc: _readUtcDateTime(json, 'createdAt'),
      tool: StrokeToolConfig.fromJson(_readMap(json, 'tool')),
      inputSource: InputSourceKind.fromJsonValue(_readString(json, 'inputSource')),
      hasRealPressure: _readBool(json, 'hasRealPressure'),
      hasRealTilt: _readBool(json, 'hasRealTilt'),
      points: rawPoints
          .map((item) => StrokePoint.fromJson(_asJsonMap(item, 'points[]')))
          .toList(growable: false),
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is Stroke &&
            id == other.id &&
            layerId == other.layerId &&
            createdAtUtc == other.createdAtUtc &&
            tool == other.tool &&
            inputSource == other.inputSource &&
            hasRealPressure == other.hasRealPressure &&
            hasRealTilt == other.hasRealTilt &&
            _listEquals(points, other.points);
  }

  @override
  int get hashCode => Object.hash(
        id,
        layerId,
        createdAtUtc,
        tool,
        inputSource,
        hasRealPressure,
        hasRealTilt,
        Object.hashAll(points),
      );
}

/// Page background definition (template or future preserved binary asset).
class PageBackground {
  const PageBackground({
    required this.type,
    this.assetId,
    this.assetPageIndex,
  });

  final PageBackgroundType type;
  final String? assetId;
  final int? assetPageIndex;

  Map<String, Object?> toJson() => <String, Object?>{
        'type': type.name,
        'assetId': assetId,
        'assetPageIndex': assetPageIndex,
      };

  factory PageBackground.fromJson(Map<String, Object?> json) {
    return PageBackground(
      type: PageBackgroundType.fromJsonValue(_readString(json, 'type')),
      assetId: _readNullableString(json, 'assetId'),
      assetPageIndex: _readNullableInt(json, 'assetPageIndex'),
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is PageBackground &&
            type == other.type &&
            assetId == other.assetId &&
            assetPageIndex == other.assetPageIndex;
  }

  @override
  int get hashCode => Object.hash(type, assetId, assetPageIndex);
}

/// Single page inside a [NoteDocument].
class NotePage {
  NotePage({
    required this.id,
    required this.index,
    required this.widthPt,
    required this.heightPt,
    required this.background,
    required List<Stroke> strokes,
    this.isInfinite = false,
    this.originXPt = 0.0,
    this.originYPt = 0.0,
  }) : strokes = List<Stroke>.unmodifiable(strokes);

  final String id;
  final int index;
  final double widthPt;
  final double heightPt;
  final PageBackground background;
  final List<Stroke> strokes;
  final bool isInfinite;
  final double originXPt;
  final double originYPt;

  NotePage copyWith({
    double? widthPt,
    double? heightPt,
    PageBackground? background,
    List<Stroke>? strokes,
    bool? isInfinite,
    double? originXPt,
    double? originYPt,
  }) {
    return NotePage(
      id: id,
      index: index,
      widthPt: widthPt ?? this.widthPt,
      heightPt: heightPt ?? this.heightPt,
      background: background ?? this.background,
      strokes: strokes ?? this.strokes,
      isInfinite: isInfinite ?? this.isInfinite,
      originXPt: originXPt ?? this.originXPt,
      originYPt: originYPt ?? this.originYPt,
    );
  }

  Map<String, Object?> toDescriptorJson() => <String, Object?>{
        'id': id,
        'index': index,
        'widthPt': widthPt,
        'heightPt': heightPt,
        'background': background.toJson(),
        'strokesFile': 'pages/$id.json',
        if (isInfinite) 'isInfinite': true,
        if (originXPt != 0.0) 'originXPt': originXPt,
        if (originYPt != 0.0) 'originYPt': originYPt,
      };

  Map<String, Object?> toStrokesJson() => <String, Object?>{
        'pageId': id,
        'coordinateUnit': 'pt',
        'strokes': strokes.map((s) => s.toJson()).toList(growable: false),
      };

  factory NotePage.fromArchiveJson({
    required Map<String, Object?> descriptor,
    required Map<String, Object?> strokesPayload,
  }) {
    final id = _readString(descriptor, 'id');
    final payloadPageId = _readString(strokesPayload, 'pageId');
    if (payloadPageId != id) {
      throw FormatException(
        'Page ID mismatch: descriptor "$id" vs strokes file "$payloadPageId".',
      );
    }
    final rawStrokes = _readList(strokesPayload, 'strokes');
    final isInfiniteRaw = descriptor['isInfinite'];
    final isInfinite = isInfiniteRaw is bool ? isInfiniteRaw : false;
    final originXPt = _readNullableDouble(descriptor, 'originXPt') ?? 0.0;
    final originYPt = _readNullableDouble(descriptor, 'originYPt') ?? 0.0;
    return NotePage(
      id: id,
      index: _readInt(descriptor, 'index'),
      widthPt: _readDouble(descriptor, 'widthPt'),
      heightPt: _readDouble(descriptor, 'heightPt'),
      background: PageBackground.fromJson(_readMap(descriptor, 'background')),
      strokes: rawStrokes
          .map((item) => Stroke.fromJson(_asJsonMap(item, 'strokes[]')))
          .toList(growable: false),
      isInfinite: isInfinite,
      originXPt: originXPt,
      originYPt: originYPt,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is NotePage &&
            id == other.id &&
            index == other.index &&
            widthPt == other.widthPt &&
            heightPt == other.heightPt &&
            background == other.background &&
            isInfinite == other.isInfinite &&
            originXPt == other.originXPt &&
            originYPt == other.originYPt &&
            _listEquals(strokes, other.strokes);
  }

  @override
  int get hashCode => Object.hash(
        id,
        index,
        widthPt,
        heightPt,
        background,
        isInfinite,
        originXPt,
        originYPt,
        Object.hashAll(strokes),
      );
}

/// Reference to a raw binary asset preserved verbatim inside a `.noted` archive.
class AssetRef {
  const AssetRef({
    required this.id,
    required this.archivePath,
    required this.mimeType,
    required this.byteLength,
    this.originalFileName,
  });

  final String id;
  final String archivePath;
  final String mimeType;
  final int byteLength;
  final String? originalFileName;

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'archivePath': archivePath,
        'mimeType': mimeType,
        'byteLength': byteLength,
        if (originalFileName != null) 'originalFileName': originalFileName,
      };

  factory AssetRef.fromJson(Map<String, Object?> json) {
    return AssetRef(
      id: _readString(json, 'id'),
      archivePath: _readString(json, 'archivePath'),
      mimeType: _readString(json, 'mimeType'),
      byteLength: _readInt(json, 'byteLength'),
      originalFileName: _readNullableString(json, 'originalFileName'),
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is AssetRef &&
            id == other.id &&
            archivePath == other.archivePath &&
            mimeType == other.mimeType &&
            byteLength == other.byteLength &&
            originalFileName == other.originalFileName;
  }

  @override
  int get hashCode =>
      Object.hash(id, archivePath, mimeType, byteLength, originalFileName);
}

/// Top-level editable note document.
class NoteDocument {
  NoteDocument({
    required this.id,
    required this.notebookId,
    required this.title,
    required DateTime createdAtUtc,
    required DateTime updatedAtUtc,
    required List<String> tags,
    required List<NotePage> pages,
    List<AssetRef> assets = const <AssetRef>[],
  })  : createdAtUtc = createdAtUtc.toUtc(),
        updatedAtUtc = updatedAtUtc.toUtc(),
        tags = List<String>.unmodifiable(tags),
        pages = List<NotePage>.unmodifiable(pages),
        assets = List<AssetRef>.unmodifiable(assets);

  final String id;
  final String notebookId;
  final String title;
  final DateTime createdAtUtc;
  final DateTime updatedAtUtc;
  final List<String> tags;
  final List<NotePage> pages;
  final List<AssetRef> assets;

  int get totalStrokeCount =>
      pages.fold<int>(0, (sum, page) => sum + page.strokes.length);

  Map<String, Object?> toNoteJson() => <String, Object?>{
        'id': id,
        'notebookId': notebookId,
        'title': title,
        'createdAt': createdAtUtc.toIso8601String(),
        'updatedAt': updatedAtUtc.toIso8601String(),
        'tags': tags,
        'pages': pages.map((p) => p.toDescriptorJson()).toList(growable: false),
      };

  NoteDocument copyWith({
    String? title,
    DateTime? updatedAtUtc,
    List<String>? tags,
    List<NotePage>? pages,
    List<AssetRef>? assets,
  }) {
    return NoteDocument(
      id: id,
      notebookId: notebookId,
      title: title ?? this.title,
      createdAtUtc: createdAtUtc,
      updatedAtUtc: updatedAtUtc ?? this.updatedAtUtc,
      tags: tags ?? this.tags,
      pages: pages ?? this.pages,
      assets: assets ?? this.assets,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is NoteDocument &&
            id == other.id &&
            notebookId == other.notebookId &&
            title == other.title &&
            createdAtUtc == other.createdAtUtc &&
            updatedAtUtc == other.updatedAtUtc &&
            _listEquals(tags, other.tags) &&
            _listEquals(pages, other.pages) &&
            _listEquals(assets, other.assets);
  }

  @override
  int get hashCode => Object.hash(
        id,
        notebookId,
        title,
        createdAtUtc,
        updatedAtUtc,
        Object.hashAll(tags),
        Object.hashAll(pages),
        Object.hashAll(assets),
      );
}

/// Logical notebook grouping notes.
class Notebook {
  Notebook({
    required this.id,
    required this.title,
    required DateTime createdAtUtc,
    required DateTime updatedAtUtc,
    required List<String> noteIds,
  })  : createdAtUtc = createdAtUtc.toUtc(),
        updatedAtUtc = updatedAtUtc.toUtc(),
        noteIds = List<String>.unmodifiable(noteIds);

  final String id;
  final String title;
  final DateTime createdAtUtc;
  final DateTime updatedAtUtc;
  final List<String> noteIds;

  Notebook copyWith({
    String? title,
    DateTime? updatedAtUtc,
    List<String>? noteIds,
  }) {
    return Notebook(
      id: id,
      title: title ?? this.title,
      createdAtUtc: createdAtUtc,
      updatedAtUtc: updatedAtUtc ?? this.updatedAtUtc,
      noteIds: noteIds ?? this.noteIds,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'title': title,
        'createdAt': createdAtUtc.toIso8601String(),
        'updatedAt': updatedAtUtc.toIso8601String(),
        'noteIds': noteIds,
      };

  factory Notebook.fromJson(Map<String, Object?> json) {
    final rawNoteIds = _readList(json, 'noteIds');
    final noteIds = <String>[];
    for (final item in rawNoteIds) {
      if (item is String) {
        noteIds.add(item);
      } else {
        throw const FormatException('Expected string inside "noteIds".');
      }
    }
    return Notebook(
      id: _readString(json, 'id'),
      title: _readString(json, 'title'),
      createdAtUtc: _readUtcDateTime(json, 'createdAt'),
      updatedAtUtc: _readUtcDateTime(json, 'updatedAt'),
      noteIds: noteIds,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is Notebook &&
            id == other.id &&
            title == other.title &&
            createdAtUtc == other.createdAtUtc &&
            updatedAtUtc == other.updatedAtUtc &&
            _listEquals(noteIds, other.noteIds);
  }

  @override
  int get hashCode => Object.hash(
        id,
        title,
        createdAtUtc,
        updatedAtUtc,
        Object.hashAll(noteIds),
      );
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

Map<String, Object?> _asJsonMap(Object? value, String context) {
  if (value is Map<Object?, Object?>) {
    final result = <String, Object?>{};
    value.forEach((key, v) {
      if (key is String) result[key] = v;
    });
    return result;
  }
  throw FormatException('Expected JSON object for $context.');
}

Map<String, Object?> _readMap(Map<String, Object?> map, String key) {
  return _asJsonMap(map[key], key);
}

List<Object?> _readList(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is List<Object?>) return value;
  throw FormatException('Expected JSON list for "$key".');
}

String _readString(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is String) return value;
  throw FormatException('Expected string for "$key".');
}

String? _readNullableString(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value == null) return null;
  if (value is String) return value;
  throw FormatException('Expected nullable string for "$key".');
}

int _readInt(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is int) return value;
  throw FormatException('Expected integer for "$key".');
}

int? _readNullableInt(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value == null) return null;
  if (value is int) return value;
  throw FormatException('Expected nullable integer for "$key".');
}

double _readDouble(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is num) return value.toDouble();
  throw FormatException('Expected number for "$key".');
}

double? _readNullableDouble(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value == null) return null;
  if (value is num) return value.toDouble();
  throw FormatException('Expected nullable number for "$key".');
}

bool _readBool(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is bool) return value;
  throw FormatException('Expected boolean for "$key".');
}

DateTime _readUtcDateTime(Map<String, Object?> map, String key) {
  final raw = _readString(map, key);
  final parsed = DateTime.tryParse(raw);
  if (parsed == null) {
    throw FormatException('Invalid ISO 8601 timestamp for "$key": "$raw".');
  }
  return parsed.toUtc();
}
