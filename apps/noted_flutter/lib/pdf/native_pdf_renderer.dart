import 'dart:async';

import 'package:flutter/services.dart';
import 'package:noted_core/noted_core.dart';

/// Platform-channel client for native PDF inspection and rasterization
/// (`android.graphics.pdf.PdfRenderer` on Android, `PDFKit` on iOS).
///
/// Falls back cleanly to `null` whenever no native renderer plugin is present.
class NativePdfRenderer {
  NativePdfRenderer({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'noted/pdf_renderer';

  static final NativePdfRenderer instance = NativePdfRenderer();

  final MethodChannel _channel;
  bool _isSupported = true;

  /// `true` unless the platform returned [MissingPluginException].
  bool get isSupported => _isSupported;

  /// Inspects exact page count and page dimensions via native PDF renderer.
  ///
  /// Returns `null` when unavailable or if inspection fails so callers fall
  /// back to pure-Dart [PdfMetadata.inspect].
  Future<PdfInspectResult?> inspectPdf(Uint8List pdfBytes) async {
    if (!_isSupported || pdfBytes.isEmpty) return null;
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>(
        'inspectPdf',
        <String, Object?>{'pdfBytes': pdfBytes},
      );
      if (raw == null) return null;
      final pageCount = raw['pageCount'];
      final rawBoxes = raw['pageBoxes'];
      if (pageCount is! int || pageCount <= 0) return null;

      final boxes = <PdfPageBox>[];
      if (rawBoxes is List<Object?>) {
        for (final entry in rawBoxes) {
          if (entry is Map<Object?, Object?>) {
            final w = entry['widthPt'];
            final h = entry['heightPt'];
            if (w is num && h is num && w > 0 && h > 0) {
              boxes.add(
                PdfPageBox(widthPt: w.toDouble(), heightPt: h.toDouble()),
              );
            }
          }
        }
      }
      while (boxes.length < pageCount) {
        boxes.add(const PdfPageBox(widthPt: 595.0, heightPt: 842.0));
      }
      if (boxes.length > pageCount) {
        boxes.removeRange(pageCount, boxes.length);
      }

      return PdfInspectResult(pageCount: pageCount, pageBoxes: boxes);
    } on MissingPluginException {
      _isSupported = false;
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Renders a single PDF page (`0`-based [pageIndex]) to opaque white PNG bytes.
  ///
  /// Returns `null` when native rendering is unavailable or fails.
  Future<Uint8List?> renderPage({
    required String assetId,
    required Uint8List pdfBytes,
    required int pageIndex,
    double scale = 2.0,
    double maxDimension = 2048.0,
  }) async {
    if (!_isSupported || pdfBytes.isEmpty || pageIndex < 0) return null;
    try {
      final bytes = await _channel.invokeMethod<Uint8List>(
        'renderPdfPage',
        <String, Object?>{
          'assetId': assetId,
          'pdfBytes': pdfBytes,
          'pageIndex': pageIndex,
          'scale': scale,
          'maxDimension': maxDimension,
        },
      );
      if (bytes == null || bytes.isEmpty) return null;
      return bytes;
    } on MissingPluginException {
      _isSupported = false;
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Exports a note (or a single page when [pageIndex] is set) using native
  /// vector PDF composition (`PDFKit` on iOS) so embedded PDF pages keep crisp
  /// original vector text and graphics underneath vector ink strokes.
  ///
  /// Returns `null` when unavailable (e.g., Android/Desktop/Web) without
  /// disabling [isSupported], so callers fall back cleanly to `PdfNoteExporter`.
  Future<Uint8List?> exportAnnotatedPdf({
    required NoteDocument note,
    required Map<String, Uint8List> assets,
    int? pageIndex,
  }) async {
    if (!_isSupported || note.pages.isEmpty) return null;

    final targetPages = pageIndex != null
        ? (pageIndex >= 0 && pageIndex < note.pages.length
            ? <NotePage>[note.pages[pageIndex]]
            : const <NotePage>[])
        : note.pages;
    if (targetPages.isEmpty) return null;

    final referencedAssetIds = <String>{};
    final serializedPages = <Map<String, Object?>>[];
    for (final page in targetPages) {
      final assetId = page.background.assetId;
      if (page.background.type == PageBackgroundType.asset && assetId != null) {
        referencedAssetIds.add(assetId);
      }
      serializedPages.add(<String, Object?>{
        'widthPt': page.widthPt,
        'heightPt': page.heightPt,
        'originXPt': page.originXPt,
        'originYPt': page.originYPt,
        'backgroundType': page.background.type.name,
        if (assetId != null) 'assetId': assetId,
        if (page.background.assetPageIndex != null)
          'assetPageIndex': page.background.assetPageIndex,
        'strokes': page.strokes
            .map(
              (Stroke stroke) => <String, Object?>{
                'kind': stroke.tool.kind.name,
                'colorArgb': stroke.tool.colorArgb,
                'baseWidthPt': stroke.tool.baseWidthPt,
                'opacity': stroke.tool.opacity,
                'hasRealPressure': stroke.hasRealPressure,
                'points': stroke.points
                    .map(
                      (StrokePoint pt) => <String, Object?>{
                        'x': pt.x,
                        'y': pt.y,
                        if (pt.pressure != null) 'pressure': pt.pressure,
                      },
                    )
                    .toList(growable: false),
              },
            )
            .toList(growable: false),
      });
    }

    final assetRefsById = <String, AssetRef>{
      for (final ref in note.assets) ref.id: ref,
    };
    final serializedAssets = <String, Object?>{};
    for (final assetId in referencedAssetIds) {
      final bytes = assets[assetId];
      final ref = assetRefsById[assetId];
      if (bytes != null && bytes.isNotEmpty && ref != null) {
        serializedAssets[assetId] = <String, Object?>{
          'mimeType': ref.mimeType,
          'bytes': bytes,
        };
      }
    }

    try {
      final result = await _channel.invokeMethod<Uint8List>(
        'exportAnnotatedPdf',
        <String, Object?>{
          'title': note.title,
          'pages': serializedPages,
          'assets': serializedAssets,
        },
      );
      if (result == null || result.isEmpty) return null;
      return result;
    } on MissingPluginException {
      // Do NOT set _isSupported = false: Android implements inspectPdf &
      // renderPdfPage without exportAnnotatedPdf.
      return null;
    } on PlatformException {
      return null;
    } catch (_) {
      return null;
    }
  }
}
