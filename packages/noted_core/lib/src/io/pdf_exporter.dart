import 'dart:convert';
import 'dart:typed_data';

import '../archive/zlib_codec.dart';
import '../canvas/stroke_width.dart';
import '../models/note_models.dart';
import 'image_codec.dart';
import 'io_interfaces.dart';

const String pdfExportFormatId = 'pdf';
const String pdfFileExtension = 'pdf';
const String pdfMimeType = 'application/pdf';

/// Pure-Dart PDF 1.4 vector exporter.
///
/// Renders page templates (`ruled`, `ruledMargin`, `cornell`, `grid`, `dot`,
/// `blank`), embedded PNG/JPEG image page backgrounds as PDF XObjects,
/// optional pre-rendered page backgrounds (`renderedPageBackgrounds`, e.g.
/// rasterized PDF pages from native `PdfRenderer`/`PDFKit`), highlighter
/// strokes with alpha via `ExtGState`, and pen strokes (variable-width segments
/// only when real stylus pressure is recorded).
///
/// Limitation: does not merge arbitrary external PDF vector content streams;
/// notes backed by imported PDF assets preserve the original PDF verbatim
/// inside `.noted` archives and embed rasterized page backgrounds when
/// provided via `renderedPageBackgrounds`.
class PdfNoteExporter implements NoteExporter {
  const PdfNoteExporter();

  @override
  String get formatId => pdfExportFormatId;

  @override
  String get fileExtension => pdfFileExtension;

  @override
  String get mimeType => pdfMimeType;

  @override
  ExportedPayload exportNote(
    NoteDocument note, {
    Map<String, Uint8List> assets = const <String, Uint8List>{},
    Map<int, Uint8List> renderedPageBackgrounds = const <int, Uint8List>{},
  }) {
    if (note.pages.isEmpty) {
      throw const ArchiveFormatException('Cannot export a note with no pages.');
    }
    final bytes = _buildPdfDocument(
      title: note.title,
      pages: note.pages,
      pageIndices: List<int>.generate(note.pages.length, (i) => i),
      assets: assets,
      renderedPageBackgrounds: renderedPageBackgrounds,
    );
    return ExportedPayload(
      bytes: bytes,
      formatId: pdfExportFormatId,
      fileExtension: pdfFileExtension,
      mimeType: pdfMimeType,
      suggestedFileName: '${_sanitizeFileName(note.title)}.$pdfFileExtension',
    );
  }

  /// Exports a single page (0-based [pageIndex]) as a 1-page PDF document.
  ExportedPayload exportPage(
    NoteDocument note,
    int pageIndex, {
    Map<String, Uint8List> assets = const <String, Uint8List>{},
    Map<int, Uint8List> renderedPageBackgrounds = const <int, Uint8List>{},
  }) {
    if (pageIndex < 0 || pageIndex >= note.pages.length) {
      throw RangeError.index(pageIndex, note.pages, 'pageIndex');
    }
    final page = note.pages[pageIndex];
    final bytes = _buildPdfDocument(
      title: '${note.title} - Page ${pageIndex + 1}',
      pages: <NotePage>[page],
      pageIndices: <int>[pageIndex],
      assets: assets,
      renderedPageBackgrounds: renderedPageBackgrounds,
    );
    return ExportedPayload(
      bytes: bytes,
      formatId: pdfExportFormatId,
      fileExtension: pdfFileExtension,
      mimeType: pdfMimeType,
      suggestedFileName:
          '${_sanitizeFileName(note.title)}-page-${pageIndex + 1}.$pdfFileExtension',
    );
  }

  Uint8List _buildPdfDocument({
    required String title,
    required List<NotePage> pages,
    required List<int> pageIndices,
    required Map<String, Uint8List> assets,
    required Map<int, Uint8List> renderedPageBackgrounds,
  }) {
    final objects = <_PdfObject>[];
    int reserveObject() {
      objects.add(_PdfObject());
      return objects.length; // 1-based PDF object number
    }

    final catalogId = reserveObject(); // 1
    final pagesId = reserveObject(); // 2
    final infoId = reserveObject(); // 3

    final pageIds = <int>[];
    for (var i = 0; i < pages.length; i++) {
      final page = pages[i];
      final origIndex = pageIndices[i];
      final pageId = reserveObject();
      final contentId = reserveObject();
      pageIds.add(pageId);

      // Collect unique opacities for ExtGState resources
      final alphaByName = <String, double>{};
      final nameByOpacity = <int, String>{};
      String registerOpacity(double opacity) {
        final key = (opacity.clamp(0.0, 1.0) * 1000).round();
        final existing = nameByOpacity[key];
        if (existing != null) return existing;
        final name = 'GS${nameByOpacity.length}';
        nameByOpacity[key] = name;
        alphaByName[name] = key / 1000.0;
        return name;
      }

      registerOpacity(1.0);

      // Optional embedded PNG/JPEG background XObject (prefer pre-rendered
      // page image when supplied, e.g. rasterized PDF pages).
      int? imageObjId;
      if (page.background.type == PageBackgroundType.asset) {
        final preRendered = renderedPageBackgrounds[origIndex];
        final bgBytes = preRendered ??
            (page.background.assetId != null
                ? assets[page.background.assetId!]
                : null);
        if (bgBytes != null) {
          imageObjId = _tryEmbedImageXObject(
            reserveObject: reserveObject,
            objects: objects,
            imageBytes: bgBytes,
          );
        }
      }

      final streamBuffer = StringBuffer();
      _writePageBackground(
        buffer: streamBuffer,
        page: page,
        hasImageXObject: imageObjId != null,
      );

      // Draw highlighter strokes underneath pen ink
      for (final stroke in page.strokes) {
        if (stroke.tool.kind == StrokeToolKind.highlighter) {
          final gsName = registerOpacity(stroke.tool.opacity);
          _writeStroke(
            buffer: streamBuffer,
            originXPt: page.originXPt,
            originYPt: page.originYPt,
            pageHeightPt: page.heightPt,
            stroke: stroke,
            gsName: gsName,
          );
        }
      }

      // Draw pen strokes on top
      for (final stroke in page.strokes) {
        if (stroke.tool.kind == StrokeToolKind.pen) {
          final gsName = registerOpacity(stroke.tool.opacity);
          _writeStroke(
            buffer: streamBuffer,
            originXPt: page.originXPt,
            originYPt: page.originYPt,
            pageHeightPt: page.heightPt,
            stroke: stroke,
            gsName: gsName,
          );
        }
      }

      final contentBytes = Uint8List.fromList(ascii.encode(streamBuffer.toString()));
      objects[contentId - 1].setStream(
        '<< /Length ${contentBytes.length} >>',
        contentBytes,
      );

      final extGStateEntries = alphaByName.entries
          .map(
            (e) =>
                '/${e.key} << /Type /ExtGState /ca ${_fmt(e.value)} /CA ${_fmt(e.value)} >>',
          )
          .join(' ');
      final xObjectResource =
          imageObjId != null ? ' /XObject << /Im0 $imageObjId 0 R >>' : '';

      objects[pageId - 1].setDict(
        '<< /Type /Page /Parent $pagesId 0 R '
        '/MediaBox [0 0 ${_fmt(page.widthPt)} ${_fmt(page.heightPt)}] '
        '/Resources << /ExtGState << $extGStateEntries >>$xObjectResource >> '
        '/Contents $contentId 0 R >>',
      );
    }

    objects[catalogId - 1].setDict(
      '<< /Type /Catalog /Pages $pagesId 0 R >>',
    );
    final kids = pageIds.map((id) => '$id 0 R').join(' ');
    objects[pagesId - 1].setDict(
      '<< /Type /Pages /Kids [ $kids ] /Count ${pageIds.length} >>',
    );
    objects[infoId - 1].setDict(
      '<< /Title (${_escapePdfString(title)}) /Producer (Noted) >>',
    );

    return _serializePdf(objects: objects, catalogId: catalogId, infoId: infoId);
  }

  int? _tryEmbedImageXObject({
    required int Function() reserveObject,
    required List<_PdfObject> objects,
    required Uint8List imageBytes,
  }) {
    if (ImageCodec.isJpegBytes(imageBytes)) {
      try {
        final info = ImageCodec.inspect(imageBytes);
        final colorSpace = switch (info.colorComponents) {
          1 => '/DeviceGray',
          4 => '/DeviceCMYK',
          _ => '/DeviceRGB',
        };
        final objId = reserveObject();
        objects[objId - 1].setStream(
          '<< /Type /XObject /Subtype /Image '
          '/Width ${info.width} /Height ${info.height} '
          '/ColorSpace $colorSpace /BitsPerComponent 8 '
          '/Filter /DCTDecode /Length ${imageBytes.length} >>',
          imageBytes,
        );
        return objId;
      } catch (_) {
        return null;
      }
    }

    if (ImageCodec.isPngBytes(imageBytes) && isZlibSupported) {
      try {
        final decoded = ImageCodec.decodePng(imageBytes);
        final pixelCount = decoded.width * decoded.height;
        final rgb = Uint8List(pixelCount * 3);
        for (var i = 0; i < pixelCount; i++) {
          final src = i * 4;
          final dst = i * 3;
          final a = decoded.rgba[src + 3] / 255.0;
          rgb[dst] = (decoded.rgba[src] * a + 255.0 * (1.0 - a)).round().clamp(0, 255);
          rgb[dst + 1] =
              (decoded.rgba[src + 1] * a + 255.0 * (1.0 - a)).round().clamp(0, 255);
          rgb[dst + 2] =
              (decoded.rgba[src + 2] * a + 255.0 * (1.0 - a)).round().clamp(0, 255);
        }
        final compressed = zlibEncode(rgb);
        final objId = reserveObject();
        objects[objId - 1].setStream(
          '<< /Type /XObject /Subtype /Image '
          '/Width ${decoded.width} /Height ${decoded.height} '
          '/ColorSpace /DeviceRGB /BitsPerComponent 8 '
          '/Filter /FlateDecode /Length ${compressed.length} >>',
          compressed,
        );
        return objId;
      } catch (_) {
        return null;
      }
    }

    return null;
  }

  void _writePageBackground({
    required StringBuffer buffer,
    required NotePage page,
    required bool hasImageXObject,
  }) {
    final w = page.widthPt;
    final h = page.heightPt;
    buffer.writeln('1 1 1 rg 0 0 ${_fmt(w)} ${_fmt(h)} re f');

    if (hasImageXObject) {
      buffer.writeln('q ${_fmt(w)} 0 0 ${_fmt(h)} 0 0 cm /Im0 Do Q');
      return;
    }

    if (page.background.type == PageBackgroundType.blank ||
        page.background.type == PageBackgroundType.asset) {
      return;
    }

    final ox = page.originXPt;
    final oy = page.originYPt;
    buffer.writeln('q 0.86 0.88 0.92 RG 0.7 w');
    switch (page.background.type) {
      case PageBackgroundType.ruled:
        const step = 28.0;
        final startY = ((oy + 28.0) / step).ceil() * step;
        for (var wy = startY; wy < oy + h - 20.0; wy += step) {
          final py = h - (wy - oy);
          buffer.writeln('0 ${_fmt(py)} m ${_fmt(w)} ${_fmt(py)} l S');
        }

      case PageBackgroundType.ruledMargin:
        const step = 28.0;
        final startY = ((oy + 28.0) / step).ceil() * step;
        for (var wy = startY; wy < oy + h - 20.0; wy += step) {
          final py = h - (wy - oy);
          buffer.writeln('0 ${_fmt(py)} m ${_fmt(w)} ${_fmt(py)} l S');
        }
        final marginX = (72.0 - ox).clamp(0.0, w);
        buffer.writeln('0.90 0.62 0.62 RG 0.9 w');
        buffer.writeln('${_fmt(marginX)} 0 m ${_fmt(marginX)} ${_fmt(h)} l S');

      case PageBackgroundType.cornell:
        const step = 28.0;
        final headerY = 76.0 - oy;
        final summaryY = h - 100.0;
        final cueX = (w * 0.28).clamp(96.0, 220.0);
        final startY = ((oy + 76.0 + step) / step).ceil() * step;
        for (var wy = startY; wy < oy + summaryY; wy += step) {
          final py = h - (wy - oy);
          buffer.writeln('${_fmt(cueX)} ${_fmt(py)} m ${_fmt(w)} ${_fmt(py)} l S');
        }
        buffer.writeln('0.70 0.75 0.83 RG 1.0 w');
        if (headerY > 0 && headerY < h) {
          final pHeader = h - headerY;
          buffer.writeln('0 ${_fmt(pHeader)} m ${_fmt(w)} ${_fmt(pHeader)} l S');
        }
        if (summaryY > 0 && summaryY < h) {
          final pSummary = h - summaryY;
          buffer.writeln('0 ${_fmt(pSummary)} m ${_fmt(w)} ${_fmt(pSummary)} l S');
          buffer.writeln(
            '${_fmt(cueX)} ${_fmt(pSummary)} m ${_fmt(cueX)} ${_fmt(h - headerY.clamp(0.0, h))} l S',
          );
        }

      case PageBackgroundType.grid:
        const step = 24.0;
        final startX = (ox / step).ceil() * step;
        final startY = (oy / step).ceil() * step;
        for (var wx = startX; wx < ox + w; wx += step) {
          final px = wx - ox;
          buffer.writeln('${_fmt(px)} 0 m ${_fmt(px)} ${_fmt(h)} l S');
        }
        for (var wy = startY; wy < oy + h; wy += step) {
          final py = h - (wy - oy);
          buffer.writeln('0 ${_fmt(py)} m ${_fmt(w)} ${_fmt(py)} l S');
        }

      case PageBackgroundType.dot:
        const step = 24.0;
        final startX = (ox / step).ceil() * step;
        final startY = (oy / step).ceil() * step;
        buffer.writeln('0.80 0.83 0.88 rg');
        for (var wy = startY; wy < oy + h; wy += step) {
          final py = h - (wy - oy);
          for (var wx = startX; wx < ox + w; wx += step) {
            final px = wx - ox;
            buffer.writeln('${_fmt(px - 0.9)} ${_fmt(py - 0.9)} 1.8 1.8 re f');
          }
        }

      case PageBackgroundType.blank:
      case PageBackgroundType.asset:
        break;
    }
    buffer.writeln('Q');
  }

  void _writeStroke({
    required StringBuffer buffer,
    required double originXPt,
    required double originYPt,
    required double pageHeightPt,
    required Stroke stroke,
    required String gsName,
  }) {
    final points = stroke.points;
    if (points.isEmpty) return;

    final color = stroke.tool.colorArgb;
    final r = ((color >> 16) & 0xFF) / 255.0;
    final g = ((color >> 8) & 0xFF) / 255.0;
    final b = (color & 0xFF) / 255.0;

    buffer.writeln('q /$gsName gs 1 J 1 j');
    buffer.writeln('${_fmt(r)} ${_fmt(g)} ${_fmt(b)} RG');
    buffer.writeln('${_fmt(r)} ${_fmt(g)} ${_fmt(b)} rg');

    if (points.length == 1) {
      final p = points.first;
      final width = computeStrokeWidthPt(
        tool: stroke.tool,
        pressure: stroke.hasRealPressure ? p.pressure : null,
      );
      final px = p.x - originXPt;
      final py = pageHeightPt - (p.y - originYPt);
      buffer.writeln('${_fmt(width)} w');
      buffer.writeln('${_fmt(px)} ${_fmt(py)} m ${_fmt(px)} ${_fmt(py)} l S');
      buffer.writeln('Q');
      return;
    }

    if (stroke.tool.kind == StrokeToolKind.pen && stroke.hasRealPressure) {
      for (var i = 0; i < points.length - 1; i++) {
        final a = points[i];
        final bPt = points[i + 1];
        final avgP = (a.pressure != null && bPt.pressure != null)
            ? (a.pressure! + bPt.pressure!) / 2.0
            : (a.pressure ?? bPt.pressure);
        final width = computeStrokeWidthPt(tool: stroke.tool, pressure: avgP);
        buffer.writeln('${_fmt(width)} w');
        buffer.writeln(
          '${_fmt(a.x - originXPt)} ${_fmt(pageHeightPt - (a.y - originYPt))} m '
          '${_fmt(bPt.x - originXPt)} ${_fmt(pageHeightPt - (bPt.y - originYPt))} l S',
        );
      }
      buffer.writeln('Q');
      return;
    }

    buffer.writeln('${_fmt(stroke.tool.baseWidthPt)} w');
    buffer.write(
      '${_fmt(points.first.x - originXPt)} ${_fmt(pageHeightPt - (points.first.y - originYPt))} m',
    );
    for (var i = 1; i < points.length; i++) {
      buffer.write(
        ' ${_fmt(points[i].x - originXPt)} ${_fmt(pageHeightPt - (points[i].y - originYPt))} l',
      );
    }
    buffer.writeln(' S');
    buffer.writeln('Q');
  }

  Uint8List _serializePdf({
    required List<_PdfObject> objects,
    required int catalogId,
    required int infoId,
  }) {
    final out = BytesBuilder(copy: false);
    // Binary comment marker signals binary-safe PDF readers.
    out.add(latin1.encode('%PDF-1.4\n%\u00E2\u00E3\u00CF\u00D3\n'));

    final offsets = List<int>.filled(objects.length + 1, 0);
    for (var i = 0; i < objects.length; i++) {
      final objNum = i + 1;
      offsets[objNum] = out.length;
      final obj = objects[i];
      out.add(ascii.encode('$objNum 0 obj\n${obj.dict}\n'));
      final stream = obj.streamBytes;
      if (stream != null) {
        out.add(ascii.encode('stream\n'));
        out.add(stream);
        out.add(ascii.encode('\nendstream\n'));
      }
      out.add(ascii.encode('endobj\n'));
    }

    final xrefOffset = out.length;
    out.add(ascii.encode('xref\n0 ${objects.length + 1}\n'));
    out.add(ascii.encode('0000000000 65535 f \n'));
    for (var objNum = 1; objNum <= objects.length; objNum++) {
      final padded = offsets[objNum].toString().padLeft(10, '0');
      out.add(ascii.encode('$padded 00000 n \n'));
    }

    out.add(
      ascii.encode(
        'trailer\n<< /Size ${objects.length + 1} /Root $catalogId 0 R '
        '/Info $infoId 0 R >>\nstartxref\n$xrefOffset\n%%EOF\n',
      ),
    );
    return out.takeBytes();
  }

  static String _fmt(double value) {
    final fixed = value.toStringAsFixed(3);
    if (!fixed.contains('.')) return fixed;
    return fixed
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  static String _escapePdfString(String raw) {
    return raw
        .replaceAll(r'\', r'\\')
        .replaceAll('(', r'\(')
        .replaceAll(')', r'\)')
        .replaceAll(RegExp(r'[\r\n]'), ' ');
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

class _PdfObject {
  String dict = '';
  Uint8List? streamBytes;

  void setDict(String value) {
    dict = value;
    streamBytes = null;
  }

  void setStream(String headerDict, Uint8List bytes) {
    dict = headerDict;
    streamBytes = bytes;
  }
}
