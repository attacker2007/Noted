import 'dart:typed_data';

/// Raw RFC-1951 DEFLATE is unavailable without `dart:io`; ZIP writer falls back
/// to STORE (method 0).
const bool isDeflateSupported = false;

Uint8List? deflateRaw(Uint8List input) => null;

Uint8List inflateRaw(Uint8List compressed) {
  throw UnsupportedError(
    'DEFLATE decompression is unavailable on this runtime platform.',
  );
}
