import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'io_interfaces.dart';

/// Page dimensions in typographic points (`pt`, 1/72 inch) extracted from a PDF.
class PdfPageBox {
  const PdfPageBox({
    required this.widthPt,
    required this.heightPt,
  });

  final double widthPt;
  final double heightPt;
}

/// Result of lightweight pure-Dart PDF header & page-box inspection.
class PdfInspectResult {
  PdfInspectResult({
    required this.pageCount,
    required List<PdfPageBox> pageBoxes,
    List<String> warnings = const <String>[],
  })  : pageBoxes = List<PdfPageBox>.unmodifiable(pageBoxes),
        warnings = List<String>.unmodifiable(warnings);

  final int pageCount;
  final List<PdfPageBox> pageBoxes;
  final List<String> warnings;
}

/// Lightweight PDF structure inspector used when importing PDFs without
/// native PDFKit/PdfRenderer dependencies.
class PdfMetadata {
  PdfMetadata._();

  static const double _defaultWidthPt = 595.0;
  static const double _defaultHeightPt = 842.0;

  static final RegExp _pageTypePattern = RegExp(r'/Type\s*/Page(?![sA-Za-z0-9])');
  static final RegExp _pagesTypePattern = RegExp(r'/Type\s*/Pages\b');
  static final RegExp _countPattern = RegExp(r'/Count\s+(\d+)');
  static final RegExp _mediaBoxPattern = RegExp(
    r'/MediaBox\s*\[\s*(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)\s*\]',
  );
  static final RegExp _objPattern = RegExp(
    r'\b\d+\s+\d+\s+obj\b(.*?)\bendobj\b',
    dotAll: true,
  );

  static PdfInspectResult inspect(Uint8List bytes) {
    if (bytes.length < 8) {
      throw const ArchiveFormatException('PDF file is too short.');
    }

    final headerLen = math.min(bytes.length, 1024);
    final headerText = latin1.decode(Uint8List.sublistView(bytes, 0, headerLen));
    if (!headerText.contains('%PDF-')) {
      throw const ArchiveFormatException(
        'Invalid PDF: missing "%PDF-" header signature.',
      );
    }

    final text = latin1.decode(bytes);
    final warnings = <String>[];
    final boxes = <PdfPageBox>[];
    PdfPageBox? fallbackBox;
    int? declaredPagesCount;

    for (final match in _objPattern.allMatches(text)) {
      final body = match.group(1) ?? '';
      final box = _parseMediaBox(body);
      if (_pagesTypePattern.hasMatch(body)) {
        if (box != null) fallbackBox ??= box;
        final countMatch = _countPattern.firstMatch(body);
        if (countMatch != null) {
          final parsed = int.tryParse(countMatch.group(1)!);
          if (parsed != null &&
              parsed > 0 &&
              (declaredPagesCount == null || parsed > declaredPagesCount)) {
            declaredPagesCount = parsed;
          }
        }
      } else if (_pageTypePattern.hasMatch(body)) {
        boxes.add(
          box ??
              fallbackBox ??
              const PdfPageBox(
                widthPt: _defaultWidthPt,
                heightPt: _defaultHeightPt,
              ),
        );
      }
    }

    if (boxes.isNotEmpty) {
      if (declaredPagesCount != null && declaredPagesCount > boxes.length) {
        final padBox = fallbackBox ?? boxes.last;
        warnings.add(
          'Only ${boxes.length} of $declaredPagesCount PDF page objects were '
          'directly readable; remaining pages use fallback dimensions.',
        );
        while (boxes.length < declaredPagesCount) {
          boxes.add(padBox);
        }
      }
      return PdfInspectResult(
        pageCount: boxes.length,
        pageBoxes: boxes,
        warnings: warnings,
      );
    }

    if (declaredPagesCount != null && declaredPagesCount > 0) {
      final box = fallbackBox ??
          const PdfPageBox(
            widthPt: _defaultWidthPt,
            heightPt: _defaultHeightPt,
          );
      warnings.add(
        'PDF page objects appear to be inside compressed object streams; '
        'using fallback dimensions for $declaredPagesCount page(s).',
      );
      return PdfInspectResult(
        pageCount: declaredPagesCount,
        pageBoxes: List<PdfPageBox>.filled(declaredPagesCount, box),
        warnings: warnings,
      );
    }

    // Fallback when a PDF uses compressed xref/object streams with no visible /Count.
    final fallbackPages = _pageTypePattern.allMatches(text).length;
    if (fallbackPages > 0) {
      final box = _parseMediaBox(text) ??
          const PdfPageBox(
            widthPt: _defaultWidthPt,
            heightPt: _defaultHeightPt,
          );
      warnings.add(
        'PDF page dictionaries could not be fully parsed; using fallback page boxes.',
      );
      return PdfInspectResult(
        pageCount: fallbackPages,
        pageBoxes: List<PdfPageBox>.filled(fallbackPages, box),
        warnings: warnings,
      );
    }

    throw const ArchiveFormatException(
      'Invalid or unsupported PDF: could not determine page count.',
    );
  }

  static PdfPageBox? _parseMediaBox(String source) {
    final m = _mediaBoxPattern.firstMatch(source);
    if (m == null) return null;
    final x0 = double.tryParse(m.group(1)!);
    final y0 = double.tryParse(m.group(2)!);
    final x1 = double.tryParse(m.group(3)!);
    final y1 = double.tryParse(m.group(4)!);
    if (x0 == null || y0 == null || x1 == null || y1 == null) return null;
    final width = (x1 - x0).abs();
    final height = (y1 - y0).abs();
    if (width <= 0 || height <= 0) return null;
    return PdfPageBox(widthPt: width, heightPt: height);
  }
}
