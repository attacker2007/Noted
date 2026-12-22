import 'dart:typed_data';

const bool isZlibSupported = false;

Uint8List zlibEncode(Uint8List input) {
  throw UnsupportedError('Zlib compression is unavailable on this platform.');
}

Uint8List zlibDecode(Uint8List compressed) {
  throw UnsupportedError(
    'Zlib decompression is unavailable on this platform.',
  );
}
