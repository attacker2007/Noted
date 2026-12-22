import 'dart:io';
import 'dart:typed_data';

/// True when raw RFC-1951 DEFLATE compression/decompression is available.
const bool isDeflateSupported = true;

final ZLibCodec _rawDeflate = ZLibCodec(raw: true, level: 6);

Uint8List? deflateRaw(Uint8List input) {
  return Uint8List.fromList(_rawDeflate.encode(input));
}

Uint8List inflateRaw(Uint8List compressed) {
  return Uint8List.fromList(_rawDeflate.decode(compressed));
}
